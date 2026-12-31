// Compare the resolved installed folder with the full published manifest.
// Ignore VSOL bookkeeping, not optional playback files.
function vs_local_manifest_matches(dir, _files)
{
    if (dir == "" || !is_array(_files) || array_length(_files) == 0 || array_length(_files) > 4096) return false;
    var expected = {};
    for (var i = 0; i < array_length(_files); ++i)
    {
        var f = _files[i];
        var rel = vs_songstore_safe_relpath(f.name);
        if (rel == "") return false;
        if (vs_songstore_skip_file(rel)) continue;
        var key = string_lower(rel);
        if (struct_exists(expected, key)) return false;
        var full = dir + rel;
        if (!file_exists(full) || string_lower(vs_integrity_file(full)) != f.sha256) return false;
        variable_struct_set(expected, key, true);
    }
    // Extra local files can change a chart, even if every server file matches.
    // Compare the directory tree without assuming which extensions affect play.
    return array_length(struct_get_names(expected)) > 0 && vs_local_manifest_no_extra(dir, expected);
}

function vs_local_manifest_no_extra(_dir, _expected)
{
    var dirs = [""];
    var visited = 0;
    for (var i = 0; i < array_length(dirs); ++i)
    {
        var rel = dirs[i];
        var kids = vs_songstore_list_names(_dir + rel, true);
        for (var j = 0; j < array_length(kids); j++)
        {
            var leaf = rel + kids[j];
            if (++visited > 4096 || string_length(leaf) > 512) return false;
            var full = _dir + leaf;
            if (directory_exists(full)) array_push(dirs, leaf + "/");
            else if (file_exists(full) && !vs_songstore_skip_file(leaf) && !struct_exists(_expected, string_lower(leaf))) return false;
        }
    }
    return true;
}

function vs_integrity_write_hash(_b, _hash) {
    if (!is_string(_hash) || string_length(_hash) != 64) throw "Invalid SHA-256";
    for (var _i = 1; _i <= 64; _i += 2) {
        var _a = string_pos(string_char_at(_hash, _i), "0123456789abcdef") - 1;
        var _z = string_pos(string_char_at(_hash, _i+1), "0123456789abcdef") - 1;
        if (_a < 0 || _z < 0) throw "Invalid SHA-256";
        buffer_write(_b, buffer_u8, _a * 16 + _z);
    }
}

function vs_integrity_read_hash(_b) {
    var _hex = "0123456789abcdef", _hash = "";
    repeat (32) {
        var _v = buffer_read(_b, buffer_u8);
        _hash += string_char_at(_hex, 1+(_v div 16)) + string_char_at(_hex, 1+(_v mod 16));
    }
    return _hash;
}

function vs_integrity_compare(_a, _b) {
    var _n = min(string_byte_length(_a),string_byte_length(_b));
    for (var _i = 1; _i <= _n; _i++) {
        var _d = string_byte_at(_a,_i)-string_byte_at(_b,_i);
        if (_d != 0) return _d;
    }
    return string_byte_length(_a)-string_byte_length(_b);
}

function vs_integrity_digest(_files, _domain = "VSOL/gameplay") {
    var _keys = variable_struct_get_names(_files);
    if (array_length(_keys) == 0 || array_length(_keys) > 4096) return "";
    array_sort(_keys, vs_integrity_compare);
    var _buf = buffer_create(512,buffer_grow,1);
    var _hash = "";
    try {
        buffer_write(_buf,buffer_string,_domain);
        buffer_write(_buf,buffer_u8,1);
        buffer_write(_buf,buffer_u32,array_length(_keys));
        for (var _i = 0; _i < array_length(_keys); _i++) {
            var _key = _keys[_i];
            buffer_write(_buf,buffer_u32,string_byte_length(_key));
            buffer_write(_buf,buffer_text,_key);
            vs_integrity_write_hash(_buf,variable_struct_get(_files,_key));
        }
        _hash = replay_hash_buffer(_buf,buffer_tell(_buf));
    } catch (_e) { show_debug_message("Integrity: " + string(_e)); }
    buffer_delete(_buf);
    return _hash;
}

function vs_integrity_string(_text) {
    var _b=buffer_create(string_byte_length(_text)+1,buffer_fixed,1);
    buffer_write(_b,buffer_text,_text);
    var _hash=replay_hash_buffer(_b,buffer_tell(_b));
    buffer_delete(_b);
    return _hash;
}

function vs_integrity_prefetch(_entry,_dir,_asset) {
    if (!variable_global_exists("vs_audio_sources") || !replay_ext2_ensure() || external_call(global.replay_ext_version)<11) return;
    var _name = struct_get_fallback(global.vs_audio_sources,string(_asset),undefined);
    if (!is_string(_name) || !is_string(_dir) || _dir == "") return;
    var _source = new CsmDiskChartSource(_dir);
    var _path = _source.full_path(_name);
    if (!is_string(_path) || filename_drive(_path)=="") return;
    if (!variable_global_exists("vs_hash_prepare")) {
        var _dll = program_directory+"ReplayModDependcies.dll";
        global.vs_hash_prepare = external_define(_dll,"vs_hash_prepare",dll_cdecl,ty_real,1,ty_string);
        global.vs_hash_take = external_define(_dll,"vs_hash_take",dll_cdecl,ty_string,1,ty_string);
    }
    external_call(global.vs_hash_prepare,_path);
}

function vs_integrity_file(_path) {
    if (!is_string(_path) || _path == "" || !file_exists(_path)) return "";
    if (!variable_global_exists("vs_hash_file")) {
        global.vs_hash_file = -1;
        var _dll = program_directory + "ReplayModDependcies.dll";
        if (file_exists(_dll)) global.vs_hash_file = external_define(_dll,"sha256_file",dll_cdecl,ty_string,1,ty_string);
    }
    if (global.vs_hash_file >= 0 && filename_drive(_path) != "") {
        var _sha = variable_global_exists("vs_hash_take") ? external_call(global.vs_hash_take,_path) : "";
        if (_sha == "") _sha = external_call(global.vs_hash_file,_path);
        if (_sha != "") return _sha;
    }
    return vs_stock_file_sha256(_path);
}

function vs_integrity_wad() {
    for (var _i=1; _i<parameter_count(); _i++)
        if (string_lower(parameter_string(_i)) == "-game") return parameter_string(_i+1);
    if (file_exists(program_directory+"data.win")) return program_directory+"data.win";
    var _path = file_find_first(program_directory+"game-*.win",0);
    if (_path != "" && file_find_next() != "") _path = "";
    file_find_close();
    return _path == "" ? "" : program_directory+_path;
}

function vs_integrity_stock_audio(_entry,_diff) {
    if (!is_struct(_entry)) return "";
    var _slot = vs_stock_index(_diff);
    if (_slot < 0) return "";
    var _asset = song_get_info(_entry,"audio_id",_slot);
    if (_asset == undefined || !audio_exists(_asset)) return "";
    if (!variable_global_exists("vs_hash_stock_audio")) {
        global.vs_hash_stock_audio = -1;
        var _dll = program_directory+"ReplayModDependcies.dll";
        if (file_exists(_dll) && replay_ext2_ensure() && external_call(global.replay_ext_version) >= 11)
            global.vs_hash_stock_audio = external_define(_dll,"vs_stock_audio",dll_cdecl,ty_string,2,ty_string,ty_string);
    }
    if (global.vs_hash_stock_audio < 0) return "";
    return external_call(global.vs_hash_stock_audio,vs_integrity_wad(),audio_get_name(_asset));
}

function vs_integrity_extras(_source,_dir,_skip,_diff,_files,_depth=0) {
    if (_depth>16) return false;
    var _prefix = _dir == "" ? "" : _dir+"/";
    var _names = _source.list(_dir,false);
    for (var _i=0; _i<array_length(_names); _i++) {
        var _path = _prefix+_names[_i], _key = string_lower(_path);
        var _ext = filename_ext(_key);
        if (vs_songstore_skip_file(_path) || array_contains(_skip,_key) || array_contains([".vsc",".vsb",".vsm",".md",".stats"],_ext)) continue;
        if (_ext == ".vsv" && _key != _diff+".vsv") continue;
        variable_struct_set(_files,"file/"+_path,_source.sha256(_path));
    }
    var _dirs = _source.list(_dir,true);
    for (var _j=0; _j<array_length(_dirs); _j++)
        if (!vs_integrity_extras(_source,_prefix+_dirs[_j],_skip,_diff,_files,_depth+1)) return false;
    return true;
}

function vs_integrity_manifest(_entry,_diff,_live,_source,_identity) {
    if (!is_struct(_identity)) return undefined;
    var _files = {chart:_identity.chart};
    if (_identity.mods_file != "") _files.gimmick = _identity.mods;
    if (is_struct(_live)) _source = _live.source;
    if (!is_struct(_source) && vs_stock_row(_entry)) {
        _files.audio = vs_integrity_stock_audio(_entry,_diff);
    } else {
        if (!is_struct(_source)) _source = new CsmDiskChartSource(vs_online_song_load_dir(_entry));
        var _sh = is_struct(_entry) && struct_exists(_entry,"difficulty_name");
        var _info = csm_chart_read_json(_source,_sh ? "shatterinfo.json" : "info.json");
        if (!is_struct(_info))
        {
            vs_online_score_log("Integrity: song metadata unavailable");
            return undefined;
        }
        var _enc = struct_get_fallback(_info,"enc_data",undefined);
        if (!is_struct(_enc)) _enc = {};
        var _music = struct_get_fallback(_info,"audio_id","music.ogg");
        var _audio = vs_stock_index(_diff) == 3 ? struct_get_fallback(_enc,"audio_id",_music) : _music;
        if (is_struct(_live)) _audio = _live.audio_name;
        else if (is_struct(_entry) && variable_global_exists("vs_audio_sources")) {
            var _asset = song_get_info(_entry,"audio_id",vs_stock_index(_diff));
            _audio = struct_get_fallback(global.vs_audio_sources,string(_asset),undefined);
        }
        var _bpm = is_struct(_live) ? _live.playbackBpm : vs_csm_bpm_real(struct_get_fallback(_entry,"bpm_display","120"));
        if (_bpm != 120) {
            var _buf = buffer_create(8,buffer_fixed,1);
            buffer_write(_buf,buffer_f64,_bpm);
            variable_struct_set(_files,"parameter/bpm",replay_hash_buffer(_buf,8));
            buffer_delete(_buf);
        }
        if (!is_string(_audio) || _audio == "")
        {
            vs_online_score_log("Integrity: audio source unresolved");
            return undefined;
        }
        _files.audio = _source.sha256(_audio);
        var _skip = ["info.json","shatterinfo.json","songpack_info.json","readme","license","preview.ogg","jacket.png","jacket.jpg","jacket.jpeg","jacket.gif",string_lower(_music)];
        var _names=["audio_id","preview_id","jacket"];
        for (var _i=0; _i<3; _i++) {
            array_push(_skip,string_lower(string(struct_get_fallback(_info,_names[_i],""))),string_lower(string(struct_get_fallback(_enc,_names[_i],""))));
        }
        if (!vs_integrity_extras(_source,"",_skip,string_lower(_diff),_files))
        {
            vs_online_score_log("Integrity: extra resource scan failed");
            return undefined;
        }
    }
    var _digest = vs_integrity_digest(_files);
    if (_digest == "")
    {
        vs_online_score_log("Integrity: empty gameplay digest");
        return undefined;
    }
    return {version:1,files:_files,digest:_digest};
}

function vs_integrity_wire_sample() {
    var _test = {chart:string_repeat("01",32),audio:string_repeat("00",32)};
    variable_struct_set(_test,"file/背景.png",string_repeat("02",32));
    return {
        observed: vs_integrity_digest(_test),
        expected: "d4f452c916cc59e6e489b0e9dbf00a00c0c62eab6ae744f4687ecd4e836e52a0"
    };
}

function vs_integrity_wire_ready() {
    if (!variable_global_exists("vs_integrity_wire_ok")) {
        var sample = vs_integrity_wire_sample();
        global.vs_integrity_wire_ok = sample.observed == sample.expected;
        if (!global.vs_integrity_wire_ok) show_debug_message("Integrity: SHA-256 manifest self-test failed");
    }
    return global.vs_integrity_wire_ok;
}

function vs_integrity_distribution(_detail) {
    if (!is_array(_detail.files) || !vs_integrity_wire_ready()) return false;
    var _files = {};
    for (var _i=0; _i<array_length(_detail.files); _i++) {
        var _file = _detail.files[_i];
        if (!is_struct(_file) || !is_string(_file.name) || struct_exists(_files,_file.name)) return false;
        variable_struct_set(_files,_file.name,_file.sha256);
    }
    var _digest = vs_integrity_digest(_files,"VSOL/distribution");
    return _digest != "" && _digest == struct_get_fallback(_detail,"distributionDigest","");
}

function vs_integrity_begin(_cid,_diff,_entry,_live) {
    global.vs_integrity_play = undefined;
    if (replay_in_session()) return;
    try {
        if (!vs_integrity_wire_ready()) return;
        if (is_struct(_live)) _entry = _live.song;
        if (!is_struct(_entry)) _entry = getSongEntry(_cid);
        var _src = csm_chart_active(_cid);
        var _identity = replay_chart_identity(_entry,_diff,_live,_src);
        if (replay_identity_error(_identity) != "")
        {
            vs_online_score_log("Integrity: chart identity invalid");
            return;
        }
        var _manifest = vs_integrity_manifest(_entry,_diff,_live,_src,_identity);
        if (!is_struct(_manifest))
        {
            vs_online_score_log("Integrity: manifest unavailable");
            return;
        }
        if (is_struct(_live) && struct_get_fallback(_live,"gameplay_digest","") != _manifest.digest)
        {
            vs_online_score_log("Integrity: Download Play digest mismatch");
            return;
        }
        global.vs_integrity_play = {cid:string(_cid),diff:_diff,identity:_identity,manifest:_manifest,
            offset:global.op_gimmick_offset,violation:false};
        vs_online_score_log("Integrity: manifest ready live=" + string(is_struct(_live)));
        vs_integrity_tick();
    } catch (_e) {show_debug_message("Integrity unavailable: "+string(_e));}
}

function vs_integrity_tick() {
    if (!variable_global_exists("vs_integrity_play")) return;
    var _p = global.vs_integrity_play;
    if (!is_struct(_p)) return;
    var _offset = global.op_gimmick_offset;
    if (!replay_number(_offset) || abs(_offset)>10000)
    {
        if (!_p.violation) vs_online_score_log("Integrity: invalid Gimmick Offset");
        _p.violation=true;
    }
}

function vs_integrity_current() {
    vs_integrity_tick();
    if (!variable_global_exists("vs_integrity_play")) return undefined;
    var _p = global.vs_integrity_play;
    if (!is_struct(_p) || _p.violation) return undefined;
    return _p;
}
