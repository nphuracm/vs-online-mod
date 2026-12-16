function replay_hash_buffer(_buf, _bytes) {
    if (!buffer_exists(_buf) || _bytes < 0 || _bytes > buffer_get_size(_buf)) return "";
    if (!variable_global_exists("replay_vfs_hash")) {
        global.replay_vfs_hash = -1;
        var _dll = program_directory + "replay_vfs.dll";
        if (file_exists(_dll)) global.replay_vfs_hash = external_define(_dll, "replay_sha256_buffer",
            dll_cdecl, ty_string, 2, ty_real, ty_real);
    }
    if (global.replay_vfs_hash < 0) return "";
    return external_call(global.replay_vfs_hash, replay_buffer_address(_buf), _bytes);
}

function replay_hash_resource(_source, _name) {
    var _buf = _source.read_buffer(_name);
    if (!buffer_exists(_buf)) return "";
    var _bytes = buffer_get_size(_buf);
    if (_bytes == 1) _bytes = _source.file_size(_name);
    var _hash = replay_hash_buffer(_buf, _bytes);
    buffer_delete(_buf);
    return _hash;
}

function replay_chart_identity(_entry, _diff, _live = undefined, _source = undefined) {
    var _chart = "";
    if (is_struct(_live)) {
        _source = _live.source;
        _chart = _live.chart_name;
    } else if (!is_struct(_source) && vs_stock_row(_entry)) {
        var _file = vs_csm_official_vsb_path(_entry.chart_id, _diff);
        if (_file == "") return undefined;
        var _buf = buffer_load(_file);
        if (!buffer_exists(_buf)) return undefined;
        var _hash = replay_hash_buffer(_buf, buffer_get_size(_buf));
        buffer_delete(_buf);
        return {chart: _hash, mods: "", chart_file: filename_name(_file), mods_file: ""};
    } else {
        if (!is_struct(_source)) {
            if (!is_struct(_entry)) return undefined;
            _source = new CsmDiskChartSource(vs_online_song_load_dir(_entry));
        }
        if (_source.kind != "disk" || _source.root == "") return undefined;
        var _picked = vs_csm_pick_diff_file(_source.root, _diff);
        if (!is_struct(_picked)) return undefined;
        _diff = _picked.diff;
        _chart = filename_name(_picked.path);
    }
    var _mods = csm_chart_mod_name(_source, _diff);
    return {
        chart: replay_hash_resource(_source, _chart),
        mods: _mods == undefined ? "" : replay_hash_resource(_source, _mods),
        chart_file: filename_name(_chart),
        mods_file: _mods == undefined ? "" : filename_name(_mods)
    };
}

function replay_identity_error(_identity) {
    if (!is_struct(_identity)) return "Chart file not found.";
    if (_identity.chart == "" || (_identity.mods_file != "" && _identity.mods == ""))
        return "Cannot hash chart resources. Check replay_vfs.dll.";
    return "";
}

function replay_collect_chart(_meta) {
    var _song = _meta.song;
    var _live = vs_live_room_run();
    var _entry = variable_global_exists("currentSongInfo") ? global.currentSongInfo : undefined;
    if (!is_struct(_entry) || _entry.chart_id != _song.chart_id) _entry = getSongEntry(_song.chart_id);
    var _identity = replay_chart_identity(_entry, _song.difficulty, _live, csm_chart_active(_song.chart_id));
    global.replay_last_error = replay_identity_error(_identity);
    if (global.replay_last_error != "") return false;
    _meta.sha256.chart = _identity.chart;
    _meta.sha256.mods = _identity.mods;
    _meta.sha256.chart_file = _identity.chart_file;
    _meta.sha256.mods_file = _identity.mods_file;
    if (is_struct(_live)) {
        _meta.download_play = {id: _live.sid, revision: _live.revision};
        if (!vs_replay_pin_valid(_meta.download_play)) {
            global.replay_last_error = "Invalid Download Play identity.";
            return false;
        }
    }
    return true;
}

function replay_check_chart(_m, _entry, _live = undefined) {
    var _identity = replay_chart_identity(_entry, _m.song.difficulty, _live);
    var _why = replay_identity_error(_identity);
    if (_why != "") return _why;
    if (_m.sha256.chart != _identity.chart) return "Chart hash mismatch: " + _identity.chart_file;
    if (_m.sha256.mods != _identity.mods || (_m.sha256.mods_file != "") != (_identity.mods_file != ""))
        return "Chart modifier hash mismatch.";
    return "";
}
