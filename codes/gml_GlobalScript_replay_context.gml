function replay_current_blocking() {
    if (!variable_global_exists("op_bugfix_judgingfix") || !global.op_bugfix_judgingfix) {
        return "vanilla";
    }
    return (variable_global_exists("op_bugfix_legacyjudge") && global.op_bugfix_legacyjudge)
        ? "bugfix_legacy" : "bugfix";
}

function replay_ruleset(_blocking, _core) {
    return "vivid/" + _blocking + "/" + string(_core);
}

function replay_ruleset_matches(_m, _blocking) {
    var _parts = string_split(_m.ruleset, "/");
    var _n = array_length(_parts);
    // Older recordings include the game's display version after "vivid".
    return (_n == 3 || _n == 4) && _parts[0] == "vivid"
        && _parts[_n - 2] == _blocking && _parts[_n - 1] == string(_m.core);
}

function replay_environment() {
    var _out = {};
    var _fields = ["op_timing_offset", "op_visual_offset", "op_gimmick_offset", "op_mirror",
        "op_autoplay", "op_note_speed", "op_note_alignment", "op_lanebeamopacity", "op_mod_earlyplus",
        "op_minusscore", "op_judgement_counter", "op_fcacindicator", "op_mod_judgement",
        "op_particles", "op_bgparticles", "op_gameplay_glow", "op_pacemaker", "op_text_judgements", "op_legacy_font",
        "op_note_hitsounds", "op_hitsound_volume", "op_hitsound_ticks", "op_music_volume",
        "op_lagback_threshold", "op_fpscap", "op_pause_unfocus", "op_use_gamemaker_audio",
        "op_bugfix_judgingfix", "op_bugfix_legacyjudge", "gamefps", "lastDevice", "soundscan_challenge",
        "soundscan_arcade_vice_level", "is_horizon_course", "is_apocalypse_course", "course_mode"];
    for (var _i = 0; _i < array_length(_fields); _i++) {
        var _key = _fields[_i];
        if (!variable_global_exists(_key)) continue;
        var _v = variable_global_get(_key);
        if (is_numeric(_v) || is_bool(_v) || is_string(_v)) variable_struct_set(_out, _key, _v);
    }
    return _out;
}

function replay_chart_fingerprint() {
    var _buf = buffer_create(4096, buffer_grow, 1);
    for (var _i = 0; _i < 7; _i++) {
        var _notes = cc.lanes[_i].notes;
        buffer_write(_buf, buffer_u32, array_length(_notes));
        for (var _j = 0; _j < array_length(_notes); _j++) {
            var _n = _notes[_j];
            buffer_write(_buf, buffer_u8, _n.type);
            buffer_write(_buf, buffer_f64, _n.ms);
            if (_n.type == 3) {
                buffer_write(_buf, buffer_f64, _n.holdEnd);
                buffer_write(_buf, buffer_f64, _n.msPerBeat);
                buffer_write(_buf, buffer_u32, _n.parts);
            }
        }
    }
    var _hash = replay_hash_buffer(_buf, buffer_tell(_buf));
    buffer_delete(_buf);
    return _hash;
}

function replay_apply_offsets(_m) {
    global.op_timing_offset = _m.settings.timing_offset;
    global.op_visual_offset = struct_get_fallback(_m.environment, "op_visual_offset", 0);
    global.op_gimmick_offset = _m.settings.gimmick_offset;
}

function replay_context_enter(_m) {
    var _saved = {};
    var _keys = ["decrypt_mode", "op_mirror", "op_autoplay", "op_timing_offset", "op_visual_offset", "op_gimmick_offset",
        "soundscan_challenge", "soundscan_arcade_vice_level", "course_mode", "in_soundscan",
        "is_horizon_course", "is_apocalypse_course", "skip_results", "actually_skip_results",
        "skip_results_transition", "failed", "gauge_hp", "paused", "temporary_boss_gauge"];
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _key = _keys[_i];
        if (variable_global_exists(_key)) variable_struct_set(_saved, _key, variable_global_get(_key));
    }
    global.replay_context_saved = _saved;
    global.op_autoplay = false;
    global.op_mirror = _m.environment.op_mirror;
    replay_apply_offsets(_m);
    global.soundscan_challenge = _m.settings.challenge.soundscan_challenge;
    global.soundscan_arcade_vice_level = _m.settings.challenge.arcade_vice_level;
    global.is_horizon_course = false;
    global.is_apocalypse_course = false;
    var _g = replay_gauge_resolve(_m);
    var _style = {};
    if (_g.index < array_length(global.decrypt_styles)) {
        var _base = global.decrypt_styles[_g.index];
        if (_base.name == _g.name) _style = variable_clone(_base);
    }
    _style.name = _g.name;
    _style.index = _g.index;
    _style.gauge = _g.model != "none";
    _style.gain = _g.gain;
    _style.loss = _g.loss;
    _style.bossfx = false;
    if (struct_exists(_style, "kill_judge")) variable_struct_remove(_style, "kill_judge");
    if (_g.kill_judge >= 0) _style.kill_judge = _g.kill_judge;
    global.decrypt_mode = _style;
}

function replay_context_exit() {
    var _saved = global.replay_context_saved;
    if (!is_struct(_saved)) return;
    var _keys = struct_get_names(_saved);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _key = _keys[_i];
        variable_global_set(_key, variable_struct_get(_saved, _key));
    }
    global.replay_context_saved = undefined;
}
