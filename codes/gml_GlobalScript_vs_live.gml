// One chart mount: staging -> ready -> playing -> results. No song-list row,
// download marker, media cache entry, or installed chart folder is created.
function vs_live_session()
{
    return variable_global_exists("vs_live_run") ? global.vs_live_run : undefined;
}

function vs_live_room_run()
{
    var run = vs_live_session();
    if (run == undefined || run.phase != "playing" && run.phase != "results") return undefined;
    return is_struct(run.song) && global.song_id_last == -1 && global.ch_load == run.song.chart_id ? run : undefined;
}

function vs_live_use_gamemaker_audio()
{
    return vs_live_room_run() == undefined && csm_use_gamemaker_audio();
}

function vs_live_block_reason()
{
    if (global.op_use_gamemaker_audio) return "Download Play requires the Custom audio engine. Change it in Settings.";
    if (!csm_custom_audio_ready())
        return "Download Play requires the current Reaver Engine with Custom audio active.";
    if (!csm_vfs_image_ready())
        return "The Download Play image decoder is missing or incompatible. Reinstall VS Online.";
    return "";
}

function vs_live_current_song()
{
    if (vs_course_active()) return vs_course_song();
    var run = vs_live_room_run();
    return run == undefined ? global.song_list[global.song_id_last] : run.song;
}

// LoadSong uses the base BPM from info.json on disk. The catalog can send
// a different display BPM for BACKSTAGE. Keep it out of hold-tick timing.
function vs_live_info_bpm(_info)
{
    return vs_csm_bpm_real(struct_get_fallback(_info, "bpm_display", "120"));
}

function vs_live_gameplay_bpm()
{
    var run = vs_live_room_run();
    if (run != undefined) return run.playbackBpm;
    var song = global.song_shatter ? global.shatter_list[global.song_id_last] : vs_live_current_song();
    return vs_csm_bpm_real(song.bpm_display);
}

function vs_live_score_target(_songIndex, _diff)
{
    var run = vs_live_room_run();
    if (run == undefined || !run.ranked || _songIndex != -1 || run.diff != _diff) return undefined;
    return { chartId: "community/" + run.cid, difficulty: run.diff, sha256: run.sha };
}

// Keep these symbols for the script table in existing patched game data.
// The transfer path does not call them.
function vs_live_chart_valid(_chart)
{
    return vs_csm_bounded_chart_valid(_chart);
}

function vs_live_mods_valid(_lines)
{
    return vs_csm_mods_valid(_lines);
}

function vs_live_song_row(_data, _slot)
{
    var row = getGenericSong(-1);
    row.song_id = -1;
    row.chart_id = _data.chartId;
    row.chart_path = "";
    row.chart_load_dir = "";
    row.is_custom = true;
    row.vs_live = true;
    row.name = vs_utf8_fix_string(_data.name);
    row.formatted_name = vs_utf8_fix_string(_data.formattedName);
    if (row.formatted_name == "") row.formatted_name = row.name;
    row.artist = vs_utf8_fix_string(_data.artist);
    row.bpm_display = string(_data.bpmDisplay);
    if (!(vs_csm_safe_real(row.bpm_display, -1) > 0)) row.bpm_display = string(max(1, _data.bpm));
    if (!(vs_csm_safe_real(row.bpm_display, -1) > 0)) row.bpm_display = "120";
    // The Custom path never reads this value, but a stock fallthrough must
    // not hand -1 to precise_audio_load_sound.
    row.audio_id = music_chart_desparola;
    row.jacket = song_generic;
    row.jacket_artist = vs_utf8_fix_string(struct_get_fallback(_data, "jacketArtist", ""));
    row.has_encore = _slot == 3 ? "1.0" : false;
    if (_data.backstage) row.enc_data = { hide_backstage: false, jacket_designer: row.jacket_artist, formatted_name: row.formatted_name };
    var key = string(_slot + 1);
    variable_struct_set(row, "difficulty_display_" + key, string(_data.difficultyDisplay));
    variable_struct_set(row, "difficulty_constant_" + key, real(_data.difficultyConstant));
    variable_struct_set(row, "note_designer_" + key, vs_utf8_fix_string(_data.noteDesigner));
    return row;
}

function vs_live_difficulty_slot(_diff)
{
    return array_get_index(["OPENING", "MIDDLE", "FINALE", "ENCORE", "PRELUDE"], string_upper(vs_online_diff_api(_diff)));
}

function vs_live_confirm_slots(_info, _slot_count)
{
    var slots = [];
    if (!is_struct(_info) || !is_array(struct_get_fallback(_info, "charts", undefined))) return slots;
    for (var i = 0; i < array_length(_info.charts); i++)
    {
        var chart = _info.charts[i];
        if (!is_struct(chart)) continue;
        var slot = vs_live_difficulty_slot(struct_get_fallback(chart, "difficulty", ""));
        if (slot >= 0 && slot < _slot_count && !array_contains(slots, slot)) array_push(slots, slot);
    }
    array_sort(slots, true);
    return slots;
}

// Worldcross and solo Download Play both give the stock panel a song row.
// The menu does not need the chart files or a song-list entry to display it.
function vs_live_confirm_song(_info, _row, _slots)
{
    _row.name = vs_utf8_fix_string(struct_get_fallback(_info, "name", _row.name));
    _row.formatted_name = vs_utf8_fix_string(struct_get_fallback(_info, "formattedName", _row.name));
    _row.artist = vs_utf8_fix_string(struct_get_fallback(_info, "artist", _row.artist));
    _row.jacket_artist = vs_utf8_fix_string(struct_get_fallback(_info, "jacketArtist", _row.jacket_artist));
    _row.has_encore = array_contains(_slots, 3) ? "1.0" : false;
    var enc = struct_get_fallback(_info, "encData", undefined);
    if (is_struct(enc))
    {
        _row.enc_data = struct_copy(struct_get_fallback(_row, "enc_data", {}));
        _row.enc_data.hide_backstage = struct_get_fallback(enc, "hideBackstage", false);
        var enc_name = vs_utf8_fix_string(struct_get_fallback(enc, "name", ""));
        if (enc_name != "") _row.enc_data.name = enc_name;
    }
    _row.vs_confirm_slot_count = array_contains(_slots, 4) ? 5 : 4;
    _row.allowed_difficulties = _slots;
    for (var i = 0; i < array_length(_info.charts); i++)
    {
        var chart = _info.charts[i];
        if (!is_struct(chart)) continue;
        var slot = vs_live_difficulty_slot(struct_get_fallback(chart, "difficulty", ""));
        if (!array_contains(_slots, slot)) continue;
        var key = string(slot + 1);
        variable_struct_set(_row, "difficulty_display_" + key, string(struct_get_fallback(chart, "difficultyDisplay", "")));
        variable_struct_set(_row, "difficulty_constant_" + key, struct_get_fallback(chart, "difficultyConstant", 0));
        variable_struct_set(_row, "note_designer_" + key, vs_utf8_fix_string(struct_get_fallback(chart, "noteDesigner", "")));
    }
    return _row;
}

function vs_live_fetch(_id, _cid, _diff, _revision, _origin, _context, _done)
{
    if (vs_live_difficulty_slot(_diff) < 0 || !is_string(_revision) || _revision == "") return false;
    var path = "/api/v1/songs/" + vs_online_url_encode(_id) + "/live";
    var expected = { id: _id, chartId: _cid, difficulty: _diff, revision: _revision };
    return vs_live_mount(path, expected, _origin, _context, _done);
}

// Every mount checks song access. Round mounts also check membership.
function vs_live_mount(_path, _expected, _origin, _context, _done)
{
    if (vs_live_block_reason() != "" || vs_live_session() != undefined || vs_story_busy()) return false;
    var path = _path;
    if (is_struct(_expected))
        path += "?difficulty=" + string_lower(_expected.difficulty)
            + "&revision=" + vs_online_url_encode(_expected.revision) + "&mount=1";
    if (_origin == "script") path += "&mode=script";
    path += (string_pos("?", path) > 0 ? "&" : "?") + "archive=1";
    var run = { sid: "", cid: "", diff: "", slot: -1, revision: "", origin: _origin,
        expected: _expected, ranked: _origin == "menu" || _origin == "wp",
        context: _context, done: _done, phase: "staging", audio_name: "",
        duration: 0, playbackBpm: 120, chart: undefined, jacket: -1, record: undefined,
        song: undefined, sha: "", noteCount: 0, install: false, restart: false, failedLaunch: false, returnRoom: room };
    vs_mount_begin(run, _path, vs_live_session, vs_live_stage, vs_live_finish_fetch);
    global.vs_live_run = run;
    vs_songstore_log("Download Play: mount requested origin=" + string(_origin) + " pinned=" + string(is_struct(_expected)));
    vs_live_get(run, path, vs_live_fetch_done);
    return true;
}

// Shared Download Play transfer. The consumer owns the sealed CSM source.
function vs_live_request_wanted()
{
    return self.mountSession() == self && account == vs_online_player_id() && server == vs_online_server_url();
}

function vs_live_get(_run, _path, _done)
{
    vs_http_request_path(_path, true, "GET", { Accept: "application/json" }, "", method(_run, _done), true, "", 90000,
        method(_run, vs_live_request_wanted));
}

function vs_mount_begin(_run, _path, _session, _stage, _finish)
{
    _run.path = _path;
    _run.account = vs_online_player_id();
    _run.server = vs_online_server_url();
    _run.source = new CsmMemoryChartSource();
    _run.recipient = "";
    _run.cursor = 0;
    _run.chunkOffset = 0;
    _run.chunkBuffer = -1;
    _run.received = 0;
    _run.manifest = undefined;
    _run.mountSession = _session;
    _run.mountStage = _stage;
    _run.mountFinish = _finish;
}

function vs_mount_release(_run)
{
    vs_archive_release(_run);
    var pending = struct_get_fallback(_run, "chunkBuffer", -1);
    if (pending >= 0 && buffer_exists(pending)) buffer_delete(pending);
    _run.chunkBuffer = -1;
    _run.manifest = undefined;
    var source = struct_get_fallback(_run, "source", undefined);
    if (is_struct(source)) source.close();
    _run.source = undefined;
}

function vs_live_finish_fetch(_run, _why)
{
    vs_songstore_log("Download Play: staging finished origin=" + string(_run.origin) + " ok=" + string(_why == "") + " files=" + string(_run.cursor));
    vs_archive_release(_run);
    if (_why == "") _run.phase = "ready";
    else vs_live_discard();
    var done = _run.done;
    _run.done = undefined;
    done(_run, _why);
}

function vs_live_http_why(_data, _fallback)
{
    var why = is_struct(_data) ? string(struct_get_fallback(_data, "message", _fallback)) : _fallback;
    // Older servers still send the former feature name in error messages.
    return string_replace_all(why, "Play Once", "Download Play");
}

function vs_live_fetch_done(_ok, _data, _status)
{
    var run = self;
    if (vs_live_session() != run) return;
    if (!_ok) vs_songstore_log("Download Play: manifest HTTP failure status=" + string(_status));
    if (!_ok) { vs_live_finish_fetch(run, vs_live_http_why(_data, "Could not fetch the Download Play song.")); return; }
    if (!is_struct(_data)) { vs_live_finish_fetch(run, "Invalid song response."); return; }
    // Blind stock rounds return a local pin instead of a folder manifest.
    if (run.origin == "tournament" && struct_get_fallback(_data, "source", "") == "stock")
    {
        var stock_error = vs_tournament_wp_stock_error(_data);
        vs_live_finish_fetch(run, stock_error);
        if (vs_live_session() == run) vs_live_discard();
        return;
    }
    run.sid = struct_get_fallback(_data, "id", "");
    run.cid = struct_get_fallback(_data, "chartId", "");
    run.revision = struct_get_fallback(_data, "revision", "");
    run.diff = struct_get_fallback(_data, "difficulty", "");
    run.slot = vs_live_difficulty_slot(run.diff);
    var expected = run.expected;
    if (!is_string(run.sid) || run.sid == "" || !is_string(run.cid) || run.cid == ""
        || !is_string(run.revision) || string_length(run.revision) != 64 || run.slot < 0
        || (is_struct(expected) && (run.sid != expected.id || run.cid != expected.chartId
            || run.revision != expected.revision || run.diff != expected.difficulty)))
    {
        vs_songstore_log("Download Play: revision or chart pin mismatch");
        vs_live_finish_fetch(run, "Song revision does not match.");
        return;
    }
    run.batchQuery = "&difficulty=" + string_lower(run.diff) + (run.origin == "script" ? "&mode=script" : "");
    vs_mount_manifest(run, _data);
}

function vs_mount_manifest(run, _data)
{
    if (!struct_exists(_data, "mountCount"))
    {
        run.mountFinish(run, "This server needs the Download Play folder update.");
        return;
    }
    if (!(_data.mountCount >= 1 && _data.mountCount <= 4096 && floor(_data.mountCount) == _data.mountCount))
    {
        run.mountFinish(run, "Invalid Download Play folder manifest.");
        return;
    }
    var why = "Invalid Download Play folder manifest.";
    try { why = vs_live_check_manifest(_data); }
    catch (_e) { vs_csm_play_log("Download Play manifest: " + string(_e)); }
    if (why != "") { run.mountFinish(run, why); return; }
    vs_songstore_log("Download Play: manifest verified files=" + string(_data.mountCount) + " bytes=" + string(_data.mountBytes));
    var archive_version = struct_get_fallback(_data, "archiveVersion", 0);
    if (archive_version != 0)
    {
        if (archive_version != 1 || !vs_archive_begin(run, struct_get_fallback(_data, "recipientEncoding", "") == "hex"))
        {
            run.mountFinish(run, "Update VS Online and install vsol_archive.dll to play this folder.");
            return;
        }
    }
    vs_songstore_log("Download Play: archive=" + string(archive_version) + " recipientChars=" + string(string_length(run.recipient)));
    run.manifest = _data;
    vs_live_fetch_files(run);
}

function vs_live_transfer_progress(_run)
{
    if (!is_struct(_run.manifest) || _run.manifest.mountBytes <= 0) return 0;
    return clamp(_run.received / _run.manifest.mountBytes, 0, 1);
}

function vs_live_transfer_label(_run)
{
    if (!is_struct(_run.manifest)) return "Preparing Download Play...";
    return "Downloading Download Play: " + string(floor(100 * vs_live_transfer_progress(_run))) + "%";
}

function vs_live_fetch_files(_run)
{
    var request = _run.path + "/files?revision=" + vs_online_url_encode(_run.revision) + "&cursor=" + string(_run.cursor)
        + "&offset=" + string(_run.chunkOffset) + "&size=" + string(_run.manifest.entries[_run.cursor].size);
    request += _run.batchQuery;
    if (_run.recipient != "") request += "&archive=1&recipient=" + vs_online_url_encode(_run.recipient);
    vs_live_get(_run, request, vs_live_files_done);
}

function vs_live_files_done(_ok, _data, _status)
{
    var run = self;
    if (run.mountSession() != run) return;
    if (!_ok) vs_songstore_log("Download Play: file HTTP failure status=" + string(_status) + " index=" + string(run.cursor));
    if (!_ok) { run.mountFinish(run, vs_live_http_why(_data, "Could not fetch the Download Play files.")); return; }
    var why = "Invalid Download Play folder response.";
    try { why = vs_live_mount_batch(run, _data); }
    catch (_e) { vs_csm_play_log("Download Play folder: " + string(_e)); }
    if (why != "") vs_songstore_log("Download Play: batch rejected index=" + string(run.cursor));
    if (why != "") { run.mountFinish(run, why); return; }
    if (run.cursor < run.manifest.mountCount) { vs_live_fetch_files(run); return; }
    why = "Could not open the Download Play folder.";
    try { if (run.source.seal()) why = run.mountStage(run, run.manifest); }
    catch (_e) { vs_csm_play_log("Download Play stage: " + string(_e)); }
    run.manifest = undefined;
    run.mountFinish(run, why);
}

function vs_live_check_manifest(_data)
{
    var entries = struct_get_fallback(_data, "entries", undefined);
    if (!is_array(entries) || array_length(entries) != _data.mountCount)
        return "This server needs the Download Play transfer update.";
    var names = {};
    var dirs = {};
    var total = 0;
    for (var i = 0; i < array_length(_data.entries); i++)
    {
        var file = _data.entries[i];
        var name = csm_chart_relpath(file.name);
        if (name == undefined || name != file.name || !is_string(file.sha256) || string_length(file.sha256) != 64
            || !(file.size >= 0 && file.size <= 67108864 && floor(file.size) == file.size))
            return "Invalid Download Play file entry.";
        var key = string_lower(name);
        if (struct_exists(names, key) || struct_exists(dirs, key)) return "Conflicting Download Play file entry: " + name;
        variable_struct_set(names, key, true);
        var parent = vs_songstore_parent(key);
        while (parent != "")
        {
            var leaf = string_delete(parent, string_length(parent), 1);
            if (struct_exists(names, leaf)) return "Conflicting Download Play file entry: " + name;
            variable_struct_set(dirs, leaf, true);
            parent = vs_songstore_parent(leaf);
        }
        total += file.size;
        if (total > 268435456) return "The folder exceeds the Download Play memory limit.";
    }
    if (!vs_integrity_distribution({files:entries,distributionDigest:struct_get_fallback(_data,"distributionDigest","")}))
    {
        vs_songstore_log("Download Play: distribution digest mismatch");
        return "Download Play resource manifest mismatch.";
    }
    _data.mountBytes = total;
    return "";
}

// The DLL owns a single ephemeral recipient for the current staging run.
function vs_archive_begin(_run, _hex)
{
    var dll = program_directory + "vsol_archive.dll";
    if (os_type != os_windows || !file_exists(dll)) return false;
    static api = undefined;
    var keybuf = buffer_create(32, buffer_fixed, 1);
    if (!buffer_exists(keybuf)) return false;
    try
    {
        if (!is_struct(api)) api = {
            startKey: external_define(dll, "vsol_begin", dll_cdecl, ty_real, 1, ty_real),
            unpack: external_define(dll, "vsol_open", dll_cdecl, ty_real, 2, ty_real, ty_real)
        };
        _run.archiveApi = api;
        if (external_call(api.startKey, real(int64(buffer_get_address(keybuf)))) == 1)
        {
            // Hex needs no special URL handling. Older servers still require padded base64.
            if (_hex)
            {
                var digits = "0123456789abcdef";
                var encoded = "";
                for (var i = 0; i < 32; i++)
                {
                    var b = buffer_peek(keybuf, i, buffer_u8);
                    encoded += string_char_at(digits, (b >> 4) + 1) + string_char_at(digits, (b & 15) + 1);
                }
                _run.recipient = encoded;
            }
            else _run.recipient = buffer_base64_encode(keybuf, 0, 32);
        }
    }
    catch (_err) { _run.recipient = ""; }
    buffer_delete(keybuf);
    return _run.recipient != "";
}

function vs_archive_release(_run)
{
    if (struct_get_fallback(_run, "recipient", "") == "") return;
    external_call(_run.archiveApi.startKey, 0);
    _run.recipient = "";
}

function vs_live_mount_batch(_run, _data)
{
    if (struct_get_fallback(_run, "recipient", "") == "")
        return vs_live_read_batch(_run, _data, -1, 0);
    var why = "Protected Download Play archive failed verification.";
    var payload = struct_get_fallback(_data, "archive", "");
    if (!is_string(payload) || payload == "" || string_byte_length(payload) > 12582912) return why;
    var packed = buffer_base64_decode(payload);
    if (!buffer_exists(packed)) return why;
    try
    {
        var length_out = external_call(_run.archiveApi.unpack, real(int64(buffer_get_address(packed))), buffer_get_size(packed));
        if (length_out >= 0 && length_out <= 8388608)
            why = vs_live_read_batch(_run, _data, packed, length_out);
    }
    catch (_err) { why = "Invalid protected Download Play batch."; }
    buffer_delete(packed);
    return why;
}

function vs_live_read_batch(_run, _data, _packed, _length)
{
    if (!is_struct(_data) || _data.revision != _run.revision || _data.cursor != _run.cursor
        || _data.offset != _run.chunkOffset || !is_array(_data.files)) return "Invalid Download Play transfer cursor.";
    var count = array_length(_data.files);
    if (count < 1 || count > 64) return "Invalid Download Play folder response.";
    var budget = 8388608;
    for (var i = 0; i < count; i++)
    {
        if (_run.cursor >= _run.manifest.mountCount) return "Invalid Download Play folder response.";
        var file = _data.files[i];
        var want = _run.manifest.entries[_run.cursor];
        if (!is_struct(file) || file.name != want.name || file.size != want.size || file.sha256 != want.sha256
            || file.offset != _run.chunkOffset || (_packed < 0 && !is_string(file.bytes))) return "Invalid Download Play file entry.";
        var bytes = min(budget, want.size - _run.chunkOffset);
        if (want.size == 0)
        {
            if ((_packed < 0 && file.bytes != "") || want.sha256 != "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
                return "Download Play file failed verification: " + want.name;
        }
        else
        {
            if (bytes <= 0 || (_packed < 0 ? string_byte_length(file.bytes) != ceil(bytes / 3) * 4 : 8388608 - budget + bytes > _length))
                return "Invalid Download Play file chunk: " + want.name;
            var part = _packed < 0 ? buffer_base64_decode(file.bytes) : buffer_create(bytes, buffer_fixed, 1);
            if (!buffer_exists(part)) return "Invalid Download Play file chunk: " + want.name;
            if (_packed >= 0) buffer_copy(_packed, 8388608 - budget, bytes, part, 0);
            if (buffer_get_size(part) != bytes)
            {
                buffer_delete(part);
                return "Invalid Download Play file chunk: " + want.name;
            }
            if (bytes == want.size) _run.chunkBuffer = part;
            else
            {
                if (_run.chunkBuffer < 0) _run.chunkBuffer = buffer_create(want.size, buffer_fixed, 1);
                if (!buffer_exists(_run.chunkBuffer)) { buffer_delete(part); return "Not enough memory for this folder."; }
                buffer_copy(part, 0, bytes, _run.chunkBuffer, _run.chunkOffset);
                buffer_delete(part);
            }
        }
        budget -= bytes;
        _run.received += bytes;
        _run.chunkOffset += bytes;
        if (_run.chunkOffset < want.size)
        {
            if (i + 1 != count) return "Unexpected entry after a partial Download Play file.";
            break;
        }
        var buf = _run.chunkBuffer;
        if (want.size > 0 && string_lower(replay_hash_buffer(buf, want.size)) != want.sha256)
            return "Download Play file failed verification: " + want.name;
        if (!_run.source.add(want.name, buf, want.size, want.sha256)) return "Conflicting Download Play file entry: " + want.name;
        _run.chunkBuffer = -1;
        _run.chunkOffset = 0;
        _run.cursor++;
    }
    if (_packed >= 0 && 8388608 - budget != _length) return "Invalid protected batch length.";
    return _run.cursor == _data.next && _run.chunkOffset == _data.nextOffset ? "" : "Invalid Download Play transfer cursor.";
}

function vs_live_stage(_run, _data)
{
    // The server pins the chart and audio. Read song metadata and modifiers
    // from the verified folder, just as the installed chart reader does.
    var entry = struct_get_fallback(_data, "entry", undefined);
    if (!is_struct(entry)) return "The server did not supply playback metadata.";
    var source = _run.source;
    var info = csm_chart_read_json(source, "info.json");
    if (info == undefined) return "Download Play could not read the song info.";
    _run.playbackBpm = vs_live_info_bpm(info);
    var chartName = struct_get_fallback(entry, "chart", "");
    var audioName = struct_get_fallback(entry, "audio", "");
    _run.chart = load_text_chart("", _run.diff, source, chartName, false);
    if (array_length(_run.chart.notes) == 0) return "CSM could not load a playable chart.";
    var mods = vs_csm_read_text_mods(source, _run.diff);
    if (mods.error != "") return mods.error;
    _run.chart.mods = mods.mods;
    var why = vs_live_prepare_audio(_run, audioName);
    if (why != "") return why;
    _run.chart_name = chartName;
    _run.sha = source.sha256(chartName);
    _run.gameplay_digest = struct_get_fallback(_data,"gameplayDigest","");
    _run.noteCount = _data.noteCount;
    _run.song = vs_live_song_row(_data, _run.slot);
    var enc = _run.slot == 3 ? struct_get_fallback(info, "enc_data", undefined) : undefined;
    var art = is_struct(enc) && struct_get_fallback(enc, "jacket", "") != "" ? enc : info;
    var jacketName = struct_get_fallback(entry, "jacket", "");
    var cover = undefined;
    if (is_string(jacketName) && jacketName != "" && source.exists(jacketName))
        cover = vs_csm_add_jacket_sprite(source, jacketName, struct_get_fallback(art, "jacket_animated", false));
    if (!vs_csm_asset_ok_sprite(cover) && art != info) cover = vs_csm_song_jacket(source, art);
    if (!vs_csm_asset_ok_sprite(cover)) cover = vs_csm_song_jacket(source, info);
    if (cover != undefined)
    {
        _run.jacket = cover;
        _run.song.jacket = cover;
    }
    _run.install = _run.origin == "menu" && _data.canInstall == true;
    if (_run.origin == "menu")
        vs_online_get_my_chart_score("community/" + _run.cid, _run.diff, _run.sha, method(_run, vs_live_record_ready));
    return "";
}

function vs_live_record_ready(_ok, _data, _status)
{
    var run = self;
    if (vs_live_session() != run || run.phase == "results" || !_ok || !is_struct(_data)
        || !struct_get_fallback(_data, "found", false) || struct_get_fallback(_data, "sha256", "") != run.gameplay_digest) return;
    run.record = _data;
}

function vs_live_results_record()
{
    var row = vs_csm_hs_empty_row();
    var run = vs_live_room_run();
    var old = struct_get_fallback(run, "record", undefined);
    if (is_struct(old)) variable_struct_set(row, "score", max(0, vs_http_num(struct_get_fallback(old, "score", 0), 0)));
    return row;
}

function vs_live_prepare_audio(_run, _name)
{
    var why = vs_live_block_reason();
    if (why != "") return why;
    if (_run.source.file_size(_name) <= 0) return "The soundtrack is missing or empty.";
    _run.audio_name = _name;
    return "";
}

function vs_live_install_safe(_cid)
{
    if (vs_dlmgr_downloaded(_cid) || vs_csm_find_song(_cid) != undefined) return false;
    return vs_csm_search_load_dir(_cid) == "";
}

// Song select and the multiplayer StartGame packet both read the profile gauge
// before they call start_song. Download Play needs the same reset: start_song
// falls back to global.decrypt_mode, and a left-over COURSE gauge starts from
// global.current_course_health, which is zero outside a course.
function vs_live_profile_gauge()
{
    if (!variable_global_exists("profile_file") || global.profile_file == undefined) return global.decrypt_styles[0];
    ini_open(global.profile_file);
    var saved = ini_read_real("profile", "decrypt_mode", 0);
    ini_close();
    if (!(saved >= 0 && saved < array_length(global.selectable_decrypt_styles) && saved == floor(saved))) saved = 0;
    return global.decrypt_styles[global.selectable_decrypt_styles[saved]];
}

// Gauges that read course-only state. Stock course mode leaves COURSE in
// global.decrypt_mode, so a course run must not capture it as its restore value.
// An unusable value is treated the same way: replace it with the profile gauge.
function vs_live_gauge_is_course(_style)
{
    if (!is_struct(_style)) return true;
    var name = string(struct_get_fallback(_style, "name", ""));
    return name == "COURSE" || name == "SHOWDOWN";
}

function vs_live_gauge_name(_style)
{
    return is_struct(_style) ? string(struct_get_fallback(_style, "name", "?")) : "?";
}

function vs_live_course_health_label()
{
    return variable_global_exists("current_course_health") ? string(global.current_course_health) : "unset";
}

function vs_live_start(_run, _options)
{
    if (_run == undefined || _run != vs_live_session() || _run.phase != "ready" || _run.audio_name == "" || vs_live_block_reason() != "") return false;
    _run.phase = "playing";
    _options.song = _run.song;
    _run.introMask = struct_get_fallback(_options, "intro_mask", undefined);
    var style = struct_get_fallback(_options, "decrypt_style", global.decrypt_mode);
    var gauge = _run.origin != "replay" && vs_live_gauge_is_course(style) ? vs_live_profile_gauge() : style;
    _options.decrypt_style = gauge;
    _options.gameplay_room = scene_gameplay;
    if (_run.origin == "menu" || _run.origin == "script")
        vs_songstore_log("Download Play gauge inherited=" + vs_live_gauge_name(style)
            + " courseHealth=" + vs_live_course_health_label() + " course=" + string(vs_course_active())
            + " using=" + vs_live_gauge_name(gauge));
    global.started_song = false;
    start_song(-1, _run.slot, _options);
    if (global.started_song) return true;
    vs_live_discard();
    return false;
}

function vs_live_chart(_cid, _diff)
{
    var run = vs_live_room_run();
    if (run == undefined || run.phase != "playing" || run.song.chart_id != _cid || run.diff != _diff) return undefined;
    // Binding modifiers adds runtime fields. Give each retry its own copy.
    return { notes: run.chart.notes, mods: run.chart.mods == undefined ? undefined : variable_clone(run.chart.mods) };
}

function vs_live_start_audio(_run)
{
    if (_run.audio_name == "" || vs_live_block_reason() != "") return false;
    var buf = _run.source.read_buffer(_run.audio_name);
    if (!buffer_exists(buf)) return false;
    var duration = 0;
    var vfsVersion = csm_audio_vfs_version();
    vs_csm_play_log("Download Play audio VFS load file=" + _run.audio_name + " version=" + string(vfsVersion));
    try
    {
        precise_audio_set_volume(global.op_music_volume);
        duration = precise_audio_load_sound(buf, vfsVersion);
    }
    catch (_e) { vs_csm_play_log("Download Play: Custom audio load failed: " + string(_e)); }
    buffer_delete(buf);
    if (!(duration > 0 && duration <= 600))
    {
        vs_csm_play_log("Download Play audio VFS load rejected duration=" + string(duration));
        return false;
    }
    _run.duration = duration;
    vs_csm_play_log("Download Play audio VFS loaded file=" + _run.audio_name + " duration=" + string(duration));
    return true;
}

function vs_live_drop_media(_run)
{
    if (_run.audio_name != "")
    {
        csm_audio_release();
        _run.audio_name = "";
    }
    _run.chart = undefined;
    var source = struct_get_fallback(_run, "source", undefined);
    if (is_struct(source) && csm_chart_active(_run.cid) == source) csm_chart_clear_source();
    vs_mount_release(_run);
}

function vs_live_discard()
{
    var run = vs_live_session();
    if (run == undefined) return;
    vs_songstore_log("Download Play: releasing session origin=" + string(run.origin) + " phase=" + string(run.phase));
    vs_archive_release(run);
    global.vs_live_run = undefined;
    vs_live_drop_media(run);
    var jacket = struct_get_fallback(run, "jacket", -1);
    if (sprite_exists(jacket))
    {
        if (variable_global_exists("loadjacket") && global.loadjacket == jacket) global.loadjacket = song_generic;
        sprite_delete(jacket);
    }
}

function vs_live_results_ready()
{
    var run = vs_live_room_run();
    if (run == undefined) return;
    vs_live_drop_media(run);
    run.phase = "results";
    vs_csm_play_log("Download Play results: " + run.cid + " / " + run.diff);
}

function vs_live_tick()
{
    var run = vs_live_session();
    if (run == undefined) return;
    if (run.phase == "staging" || run.phase == "ready")
    {
        var why = run.account == vs_online_player_id() && run.server == vs_online_server_url()
            ? vs_live_block_reason() : "Download Play account or server changed.";
        if (why != "")
        {
            if (run.phase == "staging") vs_live_finish_fetch(run, why);
            else
            {
                vs_live_discard();
                if ((run.origin == "wp" || run.origin == "blind") && vs_online_is_custom())
                {
                    vs_lobby_dl_unready();
                    vs_lobby_dl_fail(why);
                }
            }
            return;
        }
    }
    if (run.origin == "replay" && run.phase == "staging"
        && (room != run.returnRoom || !instance_exists(run.context) || !vs_online_is_account())) {
        vs_live_discard();
        return;
    }
    if (run.origin == "menu")
    {
        if (run.phase == "staging" && !instance_exists(vs_downloader_browser)) vs_live_discard();
        if ((run.phase == "playing" || run.phase == "results") && room == run.returnRoom
            && instance_exists(o_newmenu_main) && !instance_exists(o_transitionsong))
        {
            // start_song schedules a room change; the browser closes first.
            if (run.phase == "playing" && run.chart != undefined && !run.failedLaunch) return;
            var offer = run.phase == "results" && run.install && vs_live_install_safe(run.cid)
                ? { id: run.sid, chartId: run.cid, kind: 0, name: run.song.name, revision: run.revision } : undefined;
            vs_live_discard();
            o_newmenu_main.is_active = false;
            vs_dlbr_open_from_menu();
            if (instance_exists(vs_downloader_browser)) vs_downloader_browser.live_offer = offer;
        }
    }
    else if (run.origin == "wp")
    {
        if ((run.phase == "ready" || run.phase == "staging") && (!vs_online_is_custom()
            || run.context != vs_live_wp_pin(vs_live_wp_head())))
        {
            vs_live_discard();
            return;
        }
        if ((run.phase == "playing" || run.phase == "results") && room == scene_multiplayer_lobby
            && !instance_exists(o_transitionsong) && run.chart == undefined) vs_live_discard();
    }
    else if (run.origin == "blind") vs_blind_live_tick(run);
    else if (run.origin == "tournament") vs_tournament_wp_live_tick(run);
}

function vs_live_cleanup()
{
    var run = vs_live_room_run();
    if (run == undefined) return;
    if (run.restart) { run.restart = false; return; }
    if (run.origin == "replay") vs_live_discard();
    else vs_live_drop_media(run);
}

function vs_gameplay_mark_restart(_reason)
{
    if (instance_exists(cc)) replay_restart();
    var run = vs_live_room_run();
    if (run == undefined || run.phase != "playing") return;
    run.restart = true;
    vs_csm_play_log("Download Play restart: " + _reason + " (" + run.cid + " / " + run.diff + ")");
}

function vs_live_fail_launch(_run)
{
    if (_run.failedLaunch) return;
    _run.failedLaunch = true;
    vs_live_drop_media(_run);
    var why = "Download Play could not load the chart or its audio.";
    vs_csm_play_log(why);
    if ((_run.origin == "wp" || _run.origin == "blind") && vs_online_is_custom())
    {
        send_packet(ReportScorePacket, { score_: 0, flag: 1 });
        vs_lobby_dl_fail(why);
    }
    if (_run.origin == "replay") {
        replay_clear_playback();
        replay_context_exit();
        replay_toast(why);
        vs_live_discard();
    }
    room_goto(_run.returnRoom);
}

function vs_live_run_duration(_fallbackAudio)
{
    var run = vs_live_room_run();
    return run == undefined ? audio_sound_length(_fallbackAudio) : run.duration;
}

// Keep the stock results policy for official songs and shatters. For custom
// songs use the attempt count, not the separate chart-stats or catalog count.
function vs_custom_song_results(_song)
{
    return !global.song_shatter && struct_get_fallback(_song, "is_custom", false);
}

function vs_results_play_note_count()
{
    if (vs_custom_song_results(vs_live_current_song())) return global.notecount;
    return LoadSongDataNoteCount(global.ch_load, global.df_load);
}

function vs_results_play_duration()
{
    var song = vs_live_current_song();
    return vs_live_run_duration(vs_custom_song_results(song) ? global.loadaudio : song.audio_id);
}
