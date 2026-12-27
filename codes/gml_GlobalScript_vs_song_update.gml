// The installer owns one transaction at a time. Unchanged files stay in
// place; all replacements are verified before any original is moved.
function vs_song_update_manifest(_files)
{
    if (!is_array(_files)) return undefined;
    var manifest = {};
    var dirs = {};
    for (var i = 0; i < array_length(_files); i++)
    {
        var file = _files[i];
        if (!is_struct(file) || !is_string(struct_get_fallback(file, "name", undefined))) return undefined;
        if (vs_songstore_skip_file(file.name)) continue;
        var key = string_lower(file.name);
        if (!vs_song_update_windows_name(key) || !is_string(file.sha256) || string_length(file.sha256) != 64
            || struct_exists(manifest, key) || struct_exists(dirs, key)) return undefined;
        var dir = vs_songstore_parent(key);
        while (dir != "")
        {
            var parent = string_delete(dir, string_length(dir), 1);
            if (struct_exists(manifest, parent)) return undefined;
            variable_struct_set(dirs, parent, true);
            dir = vs_songstore_parent(parent);
        }
        variable_struct_set(manifest, key, { name: file.name, url: file.url, sha256: string_lower(file.sha256) });
    }
    return manifest;
}

function vs_song_update_windows_name(_name)
{
    if (!is_string(_name) || csm_chart_relpath(_name) != _name || string_pos(chr(34), _name) > 0
        || string_pos("<", _name) > 0 || string_pos(">", _name) > 0 || string_pos("|", _name) > 0) return false;
    var parts = string_split(_name, "/");
    for (var i = 0; i < array_length(parts); i++)
    {
        var part = parts[i];
        if (string_ends_with(part, ".") || string_ends_with(part, " ")) return false;
        for (var j = 1; j <= string_length(part); j++)
            if (ord(string_char_at(part, j)) < 32) return false;
        var dot = string_pos(".", part);
        var stem = string_trim(dot == 0 ? part : string_copy(part, 1, dot - 1));
        if (array_contains(["con", "prn", "aux", "nul", "conin$", "conout$"], stem)) return false;
        if (string_length(stem) == 4 && (string_starts_with(stem, "com") || string_starts_with(stem, "lpt"))
            && string_pos(string_char_at(stem, 4), "0123456789¹²³") > 0) return false;
    }
    return true;
}

function vs_song_update_scan(_root, _manifest = undefined)
{
    var files = {};
    var dirs = [""];
    var visited = 0;
    if (!directory_exists(_root)) return { files: files, dirs: dirs };
    for (var i = 0; i < array_length(dirs); i++)
    {
        var dir = dirs[i];
        var kids = vs_songstore_list_names(_root + dir, true);
        for (var j = 0; j < array_length(kids); j++)
        {
            var name = dir + kids[j];
            if (++visited > 16384 || csm_chart_relpath(name) != name) return undefined;
            var key = string_lower(name);
            if (directory_exists(_root + name)) array_push(dirs, name + "/");
            else if (!vs_songstore_skip_file(name))
            {
                if (struct_exists(files, key)) return undefined;
                // The update indicator needs only names. The installer needs all
                // hashes, including extras, to detect local edits and races.
                var sha = "";
                if (_manifest == undefined || struct_exists(_manifest, key))
                    sha = vs_song_update_hash(_root + name);
                variable_struct_set(files, key, { name: name, sha256: sha });
            }
        }
    }
    return { files: files, dirs: dirs };
}

function vs_song_update_hash(_path)
{
    return file_exists(_path) ? string_lower(vs_integrity_file(_path)) : "";
}

function vs_song_update_copy_exists(_root, _chart)
{
    if (directory_exists(_root) && array_length(vs_songstore_list_names(_root, true)) > 0) return true;
    var dir = vs_csm_load_dir_from_id(_chart);
    return is_string(dir) && dir != "" && directory_exists(dir);
}

function vs_song_update_start(_st, _detail)
{
    var cid = _st.chartId;
    if (!is_string(cid) || !vs_song_update_windows_name(string_lower(cid)) || string_pos("/", cid) > 0
        || array_contains([".vsolbak", ".vsol-stage"], string_lower(cid)))
        return "Invalid song folder name.";
    if (_detail.chartId != cid) return "The server returned a different song.";
    var root = vs_csm_save_songs_root() + cid + "/";
    var previous = vs_csm_read_json_file(root + ".vs_download.json");
    var tracked = is_struct(previous) && struct_get_fallback(previous, "serverId", "") == _st.serverId;
    if (vs_song_update_copy_exists(root, cid) && !tracked)
        return "Local song left unchanged. Use Download Play or move it before installing.";
    var manifest = vs_song_update_manifest(_detail.files);
    if (!is_struct(manifest) || !struct_exists(manifest, "info.json")) return "Invalid song file manifest.";
    var before = vs_song_update_scan(root);
    if (before == undefined) return "Could not read the local song folder safely.";
    var saved = is_struct(previous) ? struct_get_fallback(previous, "files", {}) : {};
    if (!is_struct(saved)) saved = {};
    var txid = string(get_timer()) + "-" + string(irandom(999999));
    var stage = vs_csm_save_songs_root() + ".vsol-stage/" + cid + "/" + txid + "/";
    var backup = vs_csm_save_songs_root() + ".vsolbak/" + cid + "/" + txid + "/";
    while (directory_exists(stage) || directory_exists(backup))
    {
        stage = string_delete(stage, string_length(stage), 1) + "x/";
        backup = string_delete(backup, string_length(backup), 1) + "x/";
    }
    _st.update = { before: before, root: root, stage: stage, backup: backup, saved: saved, previous: previous,
        manifest: manifest, revision: struct_get_fallback(_detail, "liveRevision", ""), recover: false };
    var keys = struct_get_names(manifest);
    for (var i = 0; i < array_length(keys); i++)
    {
        var key = keys[i];
        var file = variable_struct_get(manifest, key);
        var old = variable_struct_get(before.files, key);
        if (is_struct(old) && old.sha256 == file.sha256) continue;
        if (!is_string(file.url) || file.url == "") return "No download URL for " + file.name;
        array_push(_st.need, { name: file.name, url: file.url, sha256: file.sha256, localPath: stage + "next/" + file.name });
    }
    return "";
}

function vs_song_update_move(_from, _to, _sha)
{
    if (file_exists(_to) || directory_exists(_to) || vs_song_update_hash(_from) != _sha) return false;
    vs_songstore_ensure_dir(vs_songstore_parent(_to));
    file_rename(_from, _to);
    return !file_exists(_from) && vs_song_update_hash(_to) == _sha;
}

function vs_song_update_commit(_st)
{
    var job = _st.update;
    var actual = vs_song_update_scan(job.root);
    if (actual == undefined || struct_names_count(actual.files) != struct_names_count(job.before.files))
        return "Local files changed while downloading. Try Update again.";
    var keys = struct_get_names(actual.files);
    var remove = [];
    var add = [];
    var removedDirs = [];
    var existingDirs = {};
    for (var i = 0; i < array_length(actual.dirs); i++)
        variable_struct_set(existingDirs, string_lower(job.root + actual.dirs[i]), true);
    var count = 0;
    for (var i = 0; i < array_length(keys); i++)
    {
        var key = keys[i];
        var old = variable_struct_get(actual.files, key);
        var before = variable_struct_get(job.before.files, key);
        if (!is_struct(before) || old.sha256 == "" || before.name != old.name || before.sha256 != old.sha256)
            return "Local files changed while downloading. Try Update again.";
        var file = variable_struct_get(job.manifest, key);
        if (is_struct(file) && old.sha256 == file.sha256) continue;
        var preserve = old.sha256 != variable_struct_get(job.saved, key);
        var dest = (preserve ? job.backup : job.stage + "old/") + old.name + (preserve ? ".vsolbak" : "");
        array_push(remove, { src: job.root + old.name, dst: dest, sha: old.sha256 });
        if (preserve) count++;
    }
    keys = struct_get_names(job.manifest);
    var baseline = {};
    for (var i = 0; i < array_length(keys); i++)
    {
        var key = keys[i];
        var file = variable_struct_get(job.manifest, key);
        variable_struct_set(baseline, key, file.sha256);
        var old = variable_struct_get(actual.files, key);
        if (is_struct(old) && old.sha256 == file.sha256) continue;
        var src = job.stage + "next/" + file.name;
        if (vs_song_update_hash(src) != file.sha256) return "Staged file failed verification: " + file.name;
        var dst = job.root + (is_struct(old) ? old.name : file.name);
        // Publish the main library marker only after chart files are in place.
        if (key != "info.json") array_push(add, { src: src, dst: dst, sha: file.sha256 });
    }
    var info = variable_struct_get(job.manifest, "info.json");
    var oldInfo = variable_struct_get(actual.files, "info.json");
    if (!is_struct(oldInfo) || oldInfo.sha256 != info.sha256)
        array_push(add, { src: job.stage + "next/" + info.name,
            dst: job.root + (is_struct(oldInfo) ? oldInfo.name : info.name), sha: info.sha256 });

    var marker = job.stage + ".vs_download.json";
    vs_songstore_ensure_dir(job.stage);
    var fd = file_text_open_write(marker);
    if (fd < 0) return "Could not stage the installed manifest.";
    var meta = { chartId: _st.chartId, serverId: _st.serverId, name: _st.name, revision: job.revision, files: baseline,
        downloadedAt: is_struct(job.previous) ? struct_get_fallback(job.previous, "downloadedAt", date_current_datetime()) : date_current_datetime(),
        updatedAt: date_current_datetime() };
    file_text_write_string(fd, json_stringify(meta));
    file_text_close(fd);
    var markerSha = vs_song_update_hash(marker);
    var written = vs_csm_read_json_file(marker);
    if (markerSha == "" || !is_struct(written) || !is_struct(written.files)
        || struct_names_count(written.files) != array_length(keys)) return "Could not stage the installed manifest.";
    var oldMarker = job.root + ".vs_download.json";
    var oldSha = vs_song_update_hash(oldMarker);
    if (oldSha != "") array_push(remove, { src: oldMarker, dst: job.stage + "old/.vs_download.json", sha: oldSha });
    array_push(add, { src: marker, dst: oldMarker, sha: markerSha });

    var moved = [];
    var placed = [];
    var why = "";
    job.recover = true;
    try
    {
        for (var i = 0; i < array_length(remove); i++)
        {
            var op = remove[i];
            array_push(moved, op);
            if (!vs_song_update_move(op.src, op.dst, op.sha)) throw "Could not move " + filename_name(op.src);
        }
        // A newer revision can replace a directory with a file. Only remove
        // empty directories at those paths, never an unrelated directory.
        var dirs = actual.dirs;
        for (var i = array_length(dirs) - 1; i > 0; i--)
        {
            var dir = dirs[i];
            var parent = string_lower(dir);
            var conflict = false;
            while (parent != "")
            {
                var name = string_delete(parent, string_length(parent), 1);
                if (struct_exists(job.manifest, name)) { conflict = true; break; }
                parent = vs_songstore_parent(name);
            }
            if (!conflict) continue;
            array_push(removedDirs, job.root + dir);
            if (array_length(vs_songstore_list_names(job.root + dir, true)) > 0) throw "A local directory blocks the update: " + dir;
            directory_destroy(job.root + dir);
            if (directory_exists(job.root + dir)) throw "A local directory blocks the update: " + dir;
        }
        for (var i = 0; i < array_length(add); i++)
        {
            var op = add[i];
            array_push(placed, op);
            if (!vs_song_update_move(op.src, op.dst, op.sha)) throw "Could not install " + filename_name(op.dst);
        }
    }
    catch (_e) { why = is_string(_e) ? _e : "Could not apply the song update."; }
    if (why != "")
    {
        var rollbackFailed = false;
        for (var i = array_length(placed) - 1; i >= 0; i--)
        {
            var op = placed[i];
            if (!file_exists(op.src) && !vs_song_update_move(op.dst, op.src, op.sha)) rollbackFailed = true;
            // A placed child may have created a directory over an old file.
            var dir = vs_songstore_parent(op.dst);
            while (string_starts_with(dir, job.root) && !struct_exists(existingDirs, string_lower(dir)))
            {
                if (array_length(vs_songstore_list_names(dir, true)) > 0) break;
                directory_destroy(dir);
                if (directory_exists(dir)) break;
                dir = vs_songstore_parent(string_delete(dir, string_length(dir), 1));
            }
        }
        for (var i = 0; i < array_length(removedDirs); i++) vs_songstore_ensure_dir(removedDirs[i]);
        for (var i = array_length(moved) - 1; i >= 0; i--)
        {
            var op = moved[i];
            if (vs_song_update_hash(op.src) != op.sha && !vs_song_update_move(op.dst, op.src, op.sha)) rollbackFailed = true;
        }
        job.recover = rollbackFailed;
        if (!job.recover && count > 0) vs_songstore_destroy_dir(job.backup);
        return job.recover ? why + ". Recovery files kept in Custom Songs/.vsol-stage and .vsolbak." : why;
    }
    job.recover = false;
    _st.backups = count;
    _st.backupPath = count > 0 ? job.backup : "";
    return "";
}

function vs_song_update_notice(_count)
{
    return "Saved " + string(_count) + " local .vsolbak file" + (_count == 1 ? "" : "s") + " in Custom Songs/.vsolbak.";
}
