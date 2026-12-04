// One RAM session: staging -> ready -> playing -> results. No song-list row,
// download marker, media cache entry, or chart folder is created by this path.
function vs_live_session()
{
    return variable_global_exists("vs_live_run") ? global.vs_live_run : undefined;
}

function vs_live_audio_api()
{
    if (!variable_global_exists("vs_live_native_api"))
    {
        var dll = program_directory + "vividstasis_optimization.dll";
        try
        {
            global.vs_live_native_api = {
                available: external_define(dll, "vs_live_audio_available", dll_cdecl, ty_real, 0),
                probe: external_define(dll, "vs_live_audio_probe", dll_cdecl, ty_real, 2, ty_string, ty_real),
                play: external_define(dll, "vs_live_audio_play", dll_cdecl, ty_real, 2, ty_string, ty_real),
                release: external_define(dll, "vs_live_audio_release", dll_cdecl, ty_real, 0),
                layout: external_define(dll, "vs_live_pcm_layout", dll_cdecl, ty_real, 2, ty_string, ty_real),
                decode: external_define(dll, "vs_live_pcm_decode", dll_cdecl, ty_real, 4, ty_string, ty_real, ty_string, ty_real)
            };
        }
        catch (_e)
        {
            global.vs_live_native_api = undefined;
            vs_csm_play_log("Play Once: could not bind audio exports: " + string(_e));
        }
    }
    return global.vs_live_native_api;
}

function vs_live_audio_error()
{
    return "Update VS Online's audio DLL and relaunch.";
}

function vs_live_prefers_custom(_api)
{
    if (global.op_use_gamemaker_audio) return false;
    try { return external_call(_api.available) == 1; } catch (_e) { return false; }
}

function vs_live_room_run()
{
    var run = vs_live_session();
    if (run == undefined || run.phase != "playing" && run.phase != "results") return undefined;
    return is_struct(run.song) && global.song_id_last == -1 && global.ch_load == run.song.chart_id ? run : undefined;
}

// Use the staged backend for this run only. Do not change the audio setting
// when Custom is selected but its device cannot play the downloaded track.
function vs_live_use_gamemaker_audio()
{
    var run = vs_live_room_run();
    return run == undefined ? global.op_use_gamemaker_audio : run.backend == "gm";
}

function vs_live_current_song()
{
    var run = vs_live_room_run();
    return run == undefined ? global.song_list[global.song_id_last] : run.song;
}

function vs_live_score_target(_songIndex, _diff)
{
    var run = vs_live_room_run();
    if (run == undefined || _songIndex != -1 || run.diff != _diff) return undefined;
    return { chartId: "community/" + run.cid, difficulty: run.diff, sha1: run.sha };
}

function vs_live_chart_valid(_chart)
{
    var notes = _chart.notes;
    if (array_length(notes) > 60000) return false;
    var hits = 0;
    for (var i = 0; i < array_length(notes); ++i)
    {
        var n = notes[i];
        if (!(n.time >= -60000 && n.time <= 660000) || n.type != floor(n.type) || n.lane != floor(n.lane)) return false;
        switch (n.type)
        {
            case 0: case 2: case 6:
                if (n.lane < 0 || n.lane >= 4) return false;
                hits++;
                if (n.type == 2)
                {
                    var hold = vs_csm_note_extra_get(n.extra, 1, -1);
                    if (!(hold >= n.time && hold <= 660000)) return false;
                }
                break;
            case 1: case 7: case 8:
                if (n.lane < 0 || n.lane >= 3) return false;
                hits++;
                break;
            case 3:
                var bpm = real(vs_csm_note_extra_get(n.extra, 1, 0));
                if (!(bpm > 0 && bpm <= 2000)) return false;
                break;
        }
    }
    return hits > 0;
}

// Mounted .vsm uses the same object, proxy and MPF grammar as installed
// charts. Bound range expansion before invoking the shared parser.
function vs_live_mods_valid(_lines)
{
    var expanded = 0;
    var proxyCount = 0;
    var highestProxy = -1;
    var mpf = false;
    try
    {
        for (var i = 0; i < array_length(_lines); i++)
        {
            var line = string_trim(_lines[i]);
            if (line == "") continue;
            if (line == "mpf") { mpf = true; continue; }
            if (string_starts_with(line, "!"))
            {
                var header = string_split(string_delete(line, 1, 1), ":");
                if (array_length(header) != 2) return false;
                var key = string_trim(header[0]);
                var value = string_trim(header[1]);
                if (key == "obj")
                {
                    var obj = asset_get_index(value);
                    if (!object_exists(obj) || (obj != obj_base_gimmick && !object_is_ancestor(obj, obj_base_gimmick))) return false;
                }
                if (key == "proxies")
                {
                    proxyCount = real(value);
                    if (!(proxyCount >= 0 && proxyCount <= 256 && proxyCount == floor(proxyCount))) return false;
                }
                continue;
            }
            var fields = string_split(line, ",");
            if (mpf)
            {
                if (array_length(fields) != 3 || fields[2] == "" || real(fields[1]) < real(fields[0])) return false;
                continue;
            }
            if (array_length(fields) != 7) return false;
            var beats = string_split(fields[0], ":");
            var first = real(beats[0]);
            var last = array_length(beats) > 1 ? real(beats[1]) : first;
            var increment = array_length(beats) > 2 ? real(beats[2]) : 1;
            if (!(increment > 0 && first >= -10000 && last <= 25000 && last >= first && first + increment > first)) return false;
            expanded += 1 + floor((last - first) / increment);
            if (expanded > 12000) return false;
            var proxy = real(fields[6]);
            if (proxy != floor(proxy) || proxy >= 256) return false;
            highestProxy = max(highestProxy, proxy);
            if (!(real(fields[1]) >= 0)) return false;
            if (fields[3] != "_" && real(fields[3]) != real(fields[3])) return false;
            if (fields[4] != "_" && real(fields[4]) != real(fields[4])) return false;
        }
    }
    catch (_e) { return false; }
    return highestProxy < proxyCount;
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
    row.audio_id = -1; // Custom engine takes the buffer, not a GameMaker sound asset.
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

function vs_live_fetch(_id, _cid, _diff, _revision, _origin, _context, _done)
{
    if (vs_live_session() != undefined || _revision == "") return false;
    var slot = array_get_index(["OPENING", "MIDDLE", "FINALE", "ENCORE", "PRELUDE"], _diff);
    if (slot < 0) return false;
    var run = { sid: _id, cid: _cid, diff: _diff, slot: slot, revision: _revision, origin: _origin,
        context: _context, done: _done, phase: "staging", backend: "", audio: -1, gmSound: -1,
        duration: 0, chart: undefined, modLines: [], source: new CsmMemoryChartSource(vs_live_decode_sprite), cursor: 0, chunkOffset: 0, chunkBuffer: -1, received: 0,
        manifest: undefined, jacket: -1, record: undefined,
        song: undefined, sha: "", noteCount: 0, install: false, restart: false, failedLaunch: false, returnRoom: room };
    global.vs_live_run = run;
    var request = "/api/v1/songs/" + vs_online_url_encode(_id) + "/live?difficulty=" + string_lower(_diff)
        + "&revision=" + vs_online_url_encode(_revision) + "&mount=1";
    vs_online_get_catalog_json(request, method(run, vs_live_fetch_done), 90000);
    return true;
}

function vs_live_finish_fetch(_run, _why)
{
    if (_why == "") _run.phase = "ready";
    else vs_live_discard();
    var done = _run.done;
    _run.done = undefined;
    done(_run, _why);
}

function vs_live_http_why(_data, _fallback)
{
    return is_struct(_data) ? string(struct_get_fallback(_data, "message", _fallback)) : _fallback;
}

function vs_live_fetch_done(_ok, _data, _status)
{
    var run = self;
    if (vs_live_session() != run) return;
    if (!_ok) { vs_live_finish_fetch(run, vs_live_http_why(_data, "Could not fetch the Play Once song.")); return; }
    if (!is_struct(_data) || struct_get_fallback(_data, "id", "") != run.sid
        || struct_get_fallback(_data, "chartId", "") != run.cid
        || struct_get_fallback(_data, "revision", "") != run.revision
        || struct_get_fallback(_data, "difficulty", "") != run.diff)
    {
        vs_live_finish_fetch(run, "Song revision does not match.");
        return;
    }
    if (!struct_exists(_data, "mountCount") || !is_struct(struct_get_fallback(_data, "entry", undefined)))
    {
        vs_live_finish_fetch(run, "This server needs the Play Once folder update.");
        return;
    }
    if (!(_data.mountCount >= 1 && _data.mountCount <= 4096 && floor(_data.mountCount) == _data.mountCount))
    {
        vs_live_finish_fetch(run, "Invalid Play Once folder manifest.");
        return;
    }
    var why = "Invalid Play Once folder manifest.";
    try { why = vs_live_check_manifest(_data); }
    catch (_e) { vs_csm_play_log("Play Once manifest: " + string(_e)); }
    if (why != "") { vs_live_finish_fetch(run, why); return; }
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
    if (!is_struct(_run.manifest)) return "Preparing Play Once...";
    return "Downloading Play Once: " + string(floor(100 * vs_live_transfer_progress(_run))) + "%";
}

function vs_live_fetch_files(_run)
{
    var request = "/api/v1/songs/" + vs_online_url_encode(_run.sid) + "/live/files?revision="
        + vs_online_url_encode(_run.revision) + "&cursor=" + string(_run.cursor)
        + "&offset=" + string(_run.chunkOffset) + "&size=" + string(_run.manifest.entries[_run.cursor].size);
    vs_online_get_catalog_json(request, method(_run, vs_live_files_done), 90000);
}

function vs_live_files_done(_ok, _data, _status)
{
    var run = self;
    if (vs_live_session() != run) return;
    if (!_ok) { vs_live_finish_fetch(run, vs_live_http_why(_data, "Could not fetch the Play Once files.")); return; }
    var why = "Invalid Play Once folder response.";
    try { why = vs_live_mount_batch(run, _data); }
    catch (_e) { vs_csm_play_log("Play Once folder: " + string(_e)); }
    if (why != "") { vs_live_finish_fetch(run, why); return; }
    if (run.cursor < run.manifest.mountCount) { vs_live_fetch_files(run); return; }
    why = "Could not open the Play Once chart.";
    try { if (run.source.seal()) why = vs_live_stage(run, run.manifest); }
    catch (_e) { vs_csm_play_log("Play Once stage: " + string(_e)); }
    run.manifest = undefined;
    vs_live_finish_fetch(run, why);
}

function vs_live_check_manifest(_data)
{
    var entries = struct_get_fallback(_data, "entries", undefined);
    if (!is_array(entries) || array_length(entries) != _data.mountCount)
        return "This server needs the Play Once transfer update.";
    var names = {};
    var dirs = {};
    var total = 0;
    var chart = -1, audio = -1;
    for (var i = 0; i < array_length(_data.entries); i++)
    {
        var file = _data.entries[i];
        var name = csm_chart_relpath(file.name);
        if (name == undefined || name != file.name || !is_string(file.sha1) || string_length(file.sha1) != 40
            || !(file.size >= 0 && file.size <= 67108864 && floor(file.size) == file.size))
            return "Invalid Play Once file entry.";
        var key = string_lower(name);
        if (struct_exists(names, key) || struct_exists(dirs, key)) return "Conflicting Play Once file entry: " + name;
        variable_struct_set(names, key, true);
        var parent = vs_songstore_parent(key);
        while (parent != "")
        {
            var leaf = string_delete(parent, string_length(parent), 1);
            if (struct_exists(names, leaf)) return "Conflicting Play Once file entry: " + name;
            variable_struct_set(dirs, leaf, true);
            parent = vs_songstore_parent(leaf);
        }
        total += file.size;
        if (total > 268435456) return "The song folder exceeds the Play Once memory limit.";
        if (name == _data.entry.chart) chart = file.size;
        if (name == _data.entry.audio) audio = file.size;
    }
    if (chart <= 0 || chart > 2097152) return "Invalid Play Once chart file.";
    if (audio <= 0 || audio > 12582912) return "Invalid Play Once soundtrack.";
    _data.mountBytes = total;
    return "";
}

function vs_live_mount_batch(_run, _data)
{
    if (!is_struct(_data) || _data.revision != _run.revision || _data.cursor != _run.cursor
        || _data.offset != _run.chunkOffset || !is_array(_data.files)) return "Invalid Play Once transfer cursor.";
    var count = array_length(_data.files);
    if (count < 1 || count > 64) return "Invalid Play Once folder response.";
    var budget = 8388608;
    for (var i = 0; i < count; i++)
    {
        if (_run.cursor >= _run.manifest.mountCount) return "Invalid Play Once folder response.";
        var file = _data.files[i];
        var want = _run.manifest.entries[_run.cursor];
        if (!is_struct(file) || file.name != want.name || file.size != want.size || file.sha1 != want.sha1
            || file.offset != _run.chunkOffset || !is_string(file.bytes)) return "Invalid Play Once file entry.";
        var bytes = min(budget, want.size - _run.chunkOffset);
        if (want.size == 0)
        {
            if (file.bytes != "" || want.sha1 != "da39a3ee5e6b4b0d3255bfef95601890afd80709")
                return "Play Once file failed verification: " + want.name;
        }
        else
        {
            if (bytes <= 0 || string_byte_length(file.bytes) != ceil(bytes / 3) * 4)
                return "Invalid Play Once file chunk: " + want.name;
            var part = buffer_base64_decode(file.bytes);
            if (!buffer_exists(part)) return "Invalid Play Once file chunk: " + want.name;
            if (buffer_get_size(part) != bytes)
            {
                buffer_delete(part);
                return "Invalid Play Once file chunk: " + want.name;
            }
            if (bytes == want.size) _run.chunkBuffer = part;
            else
            {
                if (_run.chunkBuffer < 0) _run.chunkBuffer = buffer_create(want.size, buffer_fixed, 1);
                if (!buffer_exists(_run.chunkBuffer)) { buffer_delete(part); return "Not enough memory for this chart."; }
                buffer_copy(part, 0, bytes, _run.chunkBuffer, _run.chunkOffset);
                buffer_delete(part);
            }
        }
        budget -= bytes;
        _run.received += bytes;
        _run.chunkOffset += bytes;
        if (_run.chunkOffset < want.size)
        {
            if (i + 1 != count) return "Unexpected entry after a partial Play Once file.";
            break;
        }
        var buf = _run.chunkBuffer;
        if (want.size > 0 && string_lower(buffer_sha1(buf, 0, want.size)) != want.sha1)
            return "Play Once file failed verification: " + want.name;
        if (!_run.source.add(want.name, buf, want.size, want.sha1)) return "Conflicting Play Once file entry: " + want.name;
        _run.chunkBuffer = -1;
        _run.chunkOffset = 0;
        _run.cursor++;
    }
    return _run.cursor == _data.next && _run.chunkOffset == _data.nextOffset ? "" : "Invalid Play Once transfer cursor.";
}

function vs_live_stage(_run, _data)
{
    var source = _run.source;
    var chartName = _data.entry.chart;
    var audioName = _data.entry.audio;
    var chartSize = source.file_size(chartName);
    var audioSize = source.file_size(audioName);
    if (chartSize <= 0 || chartSize > 2097152) return "Invalid Play Once chart file.";
    if (audioSize <= 0 || audioSize > 12582912) return "Invalid Play Once soundtrack.";
    _run.chart = load_text_chart("", _run.diff, source, chartName, false);
    if (!vs_live_chart_valid(_run.chart)) return "Invalid Play Once chart data.";
    var mods = csm_chart_mod_name(source, _run.diff);
    if (mods != undefined && source.file_size(mods) > 2097152) return "Play Once modifier file exceeds the memory limit.";
    var lines = csm_chart_mod_lines(source, _run.diff);
    if (lines != undefined)
    {
        if (!vs_live_mods_valid(lines)) return "Invalid Play Once modifier data.";
        _run.modLines = lines;
    }
    _run.audio = source.read_buffer(audioName);
    if (_run.audio < 0) return "Not enough memory for this track.";
    var why = vs_live_prepare_audio(_run);
    if (why != "") return why;
    _run.sha = source.sha1(chartName);
    _run.noteCount = _data.noteCount;
    _run.song = vs_live_song_row(_data, _run.slot);
    _run.song.audio_id = _run.gmSound;
    var cover = struct_get_fallback(_data.entry, "jacket", "");
    if (cover != "")
    {
        _run.jacket = source.load_sprite(cover, 1, false, true, 0, 0);
        if (sprite_exists(_run.jacket)) _run.song.jacket = _run.jacket;
    }
    _run.install = (_data.canInstall == true);
    if (_run.origin == "menu")
        vs_online_get_my_chart_score("community/" + _run.cid, _run.diff, _run.sha, method(_run, vs_live_record_ready));
    return "";
}

function vs_live_record_ready(_ok, _data, _status)
{
    var run = self;
    if (vs_live_session() != run || run.phase == "results" || !_ok || !is_struct(_data)
        || !struct_get_fallback(_data, "found", false) || struct_get_fallback(_data, "sha1", "") != run.sha) return;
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

function vs_live_prepare_audio(_run)
{
    var api = vs_live_audio_api();
    if (api == undefined) return vs_live_audio_error();
    var addr = string(buffer_get_address(_run.audio));
    var bytes = buffer_get_size(_run.audio);
    if (vs_live_prefers_custom(api))
    {
        _run.duration = external_call(api.probe, addr, bytes);
        if (_run.duration > 0)
        {
            _run.backend = "custom";
            return "";
        }
    }
    var layout;
    try { layout = external_call(api.layout, addr, bytes); }
    catch (_e)
    {
        vs_csm_play_log("Play Once: PCM entry unavailable: " + string(_e));
        return vs_live_audio_error();
    }
    var frames = floor(layout / 65536);
    var rate = layout - frames * 65536;
    if (!(rate >= 8000 && rate <= 48000 && floor(rate) == rate && frames > 0 && frames <= rate * 600))
        return "Play Once could not decode this Ogg Vorbis track.";

    var capacity = frames * 4;
    var pcm = buffer_create(capacity, buffer_fixed, 1);
    if (!buffer_exists(pcm)) return "Not enough memory for this track.";
    // The runner counts GML writes, not writes through buffer_get_address().
    // Mark the full range used before the native decoder fills it.
    buffer_seek(pcm, buffer_seek_start, capacity - 1);
    buffer_write(pcm, buffer_u8, 0);
    buffer_seek(pcm, buffer_seek_start, 0);
    var snd = -1;
    try
    {
        if (external_call(api.decode, addr, bytes, string(buffer_get_address(pcm)), capacity) == capacity)
            snd = audio_create_buffer_sound(pcm, buffer_s16, rate, 0, capacity, audio_stereo);
    }
    catch (_e) { vs_csm_play_log("Play Once: GameMaker audio preparation failed: " + string(_e)); }
    if (snd == undefined || snd == -1)
    {
        buffer_delete(pcm);
        return "Play Once could not create a GameMaker sound.";
    }
    buffer_delete(_run.audio);
    _run.audio = pcm;
    _run.gmSound = snd;
    _run.backend = "gm";
    _run.duration = frames / rate;
    return "";
}

function vs_live_install_safe(_cid)
{
    if (vs_dlmgr_downloaded(_cid) || vs_csm_find_song(_cid) != undefined) return false;
    return vs_csm_search_load_dir(_cid) == "";
}

function vs_live_start(_run, _options)
{
    if (_run == undefined || _run.phase != "ready" || _run.backend == "" || _run.audio < 0) return false;
    _run.phase = "playing";
    _options.song = _run.song;
    _options.gameplay_room = scene_gameplay;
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
    var mods = undefined;
    if (array_length(run.modLines) > 0) mods = vs_csm_parse_mod_lines(run.modLines);
    return { notes: run.chart.notes, mods: mods };
}

function vs_live_start_audio(_run)
{
    var api = vs_live_audio_api();
    if (api == undefined || _run.backend != "custom" || _run.audio < 0) return false;
    precise_audio_set_volume(global.op_music_volume);
    return external_call(api.play, string(buffer_get_address(_run.audio)), buffer_get_size(_run.audio)) > 0;
}

function vs_live_drop_media(_run)
{
    if (_run.audio >= 0)
    {
        var reopen = false;
        if (_run.backend == "gm")
        {
            audio_stop_sound(_run.gmSound);
            audio_free_buffer_sound(_run.gmSound);
            _run.gmSound = -1;
        }
        else if (_run.backend == "custom")
        {
            reopen = external_call(vs_live_audio_api().release) == 1;
        }
        buffer_delete(_run.audio);
        _run.audio = -1;
        if (reopen && !global.op_use_gamemaker_audio) precise_audio_init_device();
    }
    var pending = struct_get_fallback(_run, "chunkBuffer", -1);
    if (pending >= 0 && buffer_exists(pending)) buffer_delete(pending);
    _run.chunkBuffer = -1;
    _run.manifest = undefined;
    _run.chart = undefined;
    _run.modLines = [];
    var source = struct_get_fallback(_run, "source", undefined);
    if (is_struct(source))
    {
        if (csm_chart_active(_run.cid) == source) csm_chart_clear_source();
        source.close();
        _run.source = undefined;
    }
}

function vs_live_discard()
{
    var run = vs_live_session();
    if (run == undefined) return;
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
}

function vs_live_tick()
{
    var run = vs_live_session();
    if (run == undefined) return;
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
    else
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
}

function vs_live_cleanup()
{
    var run = vs_live_room_run();
    if (run == undefined) return;
    if (run.restart) { run.restart = false; return; }
    vs_live_drop_media(run);
}

function vs_live_mark_restart()
{
    var run = vs_live_room_run();
    if (run != undefined) run.restart = true;
}

function vs_live_fail_launch(_run)
{
    _run.failedLaunch = true;
    vs_live_drop_media(_run);
    vs_csm_play_log("Play Once: " + _run.backend + " audio start failed");
    room_goto(_run.returnRoom);
}

function vs_live_run_duration(_fallbackAudio)
{
    var run = vs_live_room_run();
    return run == undefined ? audio_sound_length(_fallbackAudio) : run.duration;
}
