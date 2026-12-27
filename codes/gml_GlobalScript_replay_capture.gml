/// Pack held, pressed and released as independent bit planes.
function replay_sample() {
    var _slots = 0;
    for (var _i = 0; _i < 4; _i++) {
        if (input_lane_check(_i)) _slots |= 1 << _i;
        if (input_lane_check_pressed(_i)) _slots |= 16 << _i;
        if (input_lane_check_released(_i)) _slots |= 256 << _i;
    }
    var _lanes = 0;
    for (var _i = 0; _i < 7; _i++) {
        var _s = cc.lanes[_i].input;
        if (_i < 4 ? input_lane_check(_s) : input_bumper_check(_s)) _lanes |= 1 << _i;
        if (_i < 4 ? input_lane_check_pressed(_s) : input_bumper_check_pressed(_s)) _lanes |= 128 << _i;
        if (_i < 4 ? input_lane_check_released(_s) : input_bumper_check_released(_s)) _lanes |= 16384 << _i;
    }
    global.replay_slots = _slots;
    global.replay_lanes = _lanes;
}

/// Record the actual engine dispatch order, not an assumed instance order.
function replay_phase(_phase) {
    if (replay_play_active()) return global.replay_executing;
    if (!is_struct(global.replay_recording)) return true;
    if (global.replay_capture_failed && _phase != 4) return false;
    if (global.paused && _phase != 4) return true;
    var _order = global.replay_phase_order;
    if (_order == 0) {
        global.replay_frame_us = get_timer() - global.replay_start_us;
        replay_sample();
        global.replay_frame_ms = cc.currentms;
        global.replay_frame_rate = cc.song_speed;
        global.replay_frame_offset = global.op_timing_offset;
    }
    global.replay_phase_order = _order + _phase * (_order == 0 ? 1 : (_order < 10 ? 10 : (_order < 100 ? 100 : 1000)));
    return true;
}

function replay_heal_phase() {
    if (replay_play_active()) return global.replay_executing;
    if (!is_struct(global.replay_recording)) return true;
    if (global.replay_capture_failed && global.replay_phase_order == 0) return true;
    if (!global.replay_heal_seen) {
        replay_phase(4);
        global.replay_heal_seen = true;
    }
    return true;
}

function replay_capture_commit() {
    global.replay_heal_seen = false;
    var _r = global.replay_recording;
    if (!is_struct(_r)) return;
    var _order = global.replay_phase_order;
    global.replay_phase_order = 0;
    if (global.replay_capture_failed && _order == 0) return;
    var _us = _order == 0 ? get_timer() - global.replay_start_us : global.replay_frame_us;
    var _flags = (global.paused ? 1 : 0) | (window_has_focus() ? 0 : 2)
        | (cc.delta_ms == 0 ? 4 : 0) | (global.replay_capture_failed ? 8 : 0);
    var _rate = _order == 0 ? cc.song_speed : global.replay_frame_rate;
    var _offset = _order == 0 ? global.op_timing_offset : global.replay_frame_offset;
    if (_flags != global.replay_last_flags || _rate != global.replay_last_rate || _offset != global.replay_last_offset) {
        array_push(_r.changes, [_r.frames, _us, _flags, _rate, _offset]);
        global.replay_last_flags = _flags;
        global.replay_last_rate = _rate;
        global.replay_last_offset = _offset;
    }
    if (_order == 0) replay_sample();
    var _ms = _order == 0 ? cc.currentms : global.replay_frame_ms;
    _r.append(_us, _ms, _ms - _offset * _rate, _rate, _offset, global.replay_slots, global.replay_lanes, _flags, _order);
    if (instance_exists(o_challengegauge)) global.replay_last_hp = o_challengegauge.gauge;
    if (global.replay_capture_failed) _r.failure_snapshot = replay_result("failed", _r.frames);
    replay_writer_frame(_r);
    replay_progress(_r);
}

function replay_input_held(_i) {
    if (!replay_play_active() && !is_struct(global.replay_recording)) return input_lane_check(cc.lanes[_i].input);
    return (global.replay_lanes & (1 << _i)) != 0;
}

function replay_input_pressed(_i) {
    if (!replay_play_active() && !is_struct(global.replay_recording)) {
        var _slot = cc.lanes[_i].input;
        return _i < 4 ? input_lane_check_pressed(_slot) : input_bumper_check_pressed(_slot);
    }
    return (global.replay_lanes & (128 << _i)) != 0;
}

function replay_input_held_slot(_s) {
    if (!replay_play_active()) return input_lane_check(_s);
    return (global.replay_slots & (1 << _s)) != 0;
}

function vs_replay_capture_allowed() {
    var _live = vs_live_room_run();
    if (is_struct(_live) && (_live.origin == "blind" || !struct_get_fallback(_live, "allow_replay", true))) return false;

    // Attachments default to private. Opting in never overrides match policy.
    var _link = vs_tournament_link();
    if (is_struct(_link) && !struct_get_fallback(_link, "allow_replay", false)) return false;
    if (!vs_tournament_wp_active()) return true;
    var _match = vs_tournament_wp_state().match;
    return is_struct(_match) && struct_get_fallback(_match, "replayStream", false)
        && variable_global_exists("vs_tournament_wp_playing") && is_struct(global.vs_tournament_wp_playing);
}

/// 开始一次录制。自动播放和谱面编辑器预览不录制（global.replay_recording 保持 undefined）。
function replay_begin_recording() {
    replay_writer_release();
    global.replay_recording = undefined;
    global.replay_restart_pending = false;
    global.replay_phase_order = 0;
    global.replay_capture_failed = false;
    global.replay_heal_seen = false;
    global.vs_evidence_capture = undefined;

    if (!vs_replay_capture_allowed()) return;
    if (global.op_autoplay) {
        return;
    }
    if (variable_global_exists("editorPreview") && global.editorPreview) {
        return;
    }

    var _replay = new Replay();
    var _meta = _replay.meta;
    _meta.game = string(global.version_number);
    _meta.environment = replay_environment();
    _meta.chart_fingerprint = replay_chart_fingerprint();
    for (var _i = 0; _i < 7; _i++) array_push(_meta.mapping, cc.lanes[_i].input);
    _meta.created_ticks = replay_ticks_now();

    _meta.song.chart_id = string(global.ch_load);
    _meta.song.title = string(global.songname);
    _meta.song.artist = string(global.songartist);
    _meta.song.difficulty = string(global.df_load);
    _meta.song.note_count = global.notecount;

    _meta.settings.rate = cc.song_speed;
    _meta.settings.timing_offset = global.op_timing_offset;
    _meta.settings.gimmick_offset = variable_global_exists("op_gimmick_offset") ? global.op_gimmick_offset : 0;
    _meta.settings.autoplay = global.op_autoplay;

    var _judge = _meta.settings.judge;
    _judge.has_context = true;
    _judge.blocking = replay_current_blocking();
    _meta.ruleset = replay_ruleset(_judge.blocking, _meta.core);
    if (instance_exists(cc)) {
        for (var _ti = 0; _ti < 5; _ti++) {
            _judge.timings[_ti] = cc.timings[_ti];
        }
    }
    _meta.settings.gauge = replay_gauge_capture();
    vs_evidence_begin(_replay);
    _meta.settings.challenge.soundscan_challenge = variable_global_exists("soundscan_challenge")
        && is_numeric(global.soundscan_challenge) ? global.soundscan_challenge : -1;
    _meta.settings.challenge.arcade_vice_level = variable_global_exists("soundscan_arcade_vice_level") ? global.soundscan_arcade_vice_level : 0;

    if (variable_global_exists("name")) {
        _meta.player.name = string(global.name);
    }
    if (variable_global_exists("player_title")) {
        _meta.player.title = global.player_title;
    }
    if (variable_global_exists("selected_title") && variable_global_exists("profile_titles_map")) {
        var _title = variable_struct_get(global.profile_titles_map, global.selected_title);
        if (is_struct(_title)) {
            _meta.player.title_id = global.selected_title;
            _meta.player.title_text = string(_title.name);
        }
    }
    if (variable_global_exists("rscore")) _meta.player.rating = global.rscore;
    if (variable_global_exists("highest_class")) _meta.player.class_index = global.highest_class;
    if (!replay_collect_chart(_meta)) {
        replay_toast("Replay unavailable: " + global.replay_last_error);
        return;
    }
    _replay.private_match = vs_tournament_wp_active();
    replay_writer_start(_replay);
    global.replay_recording = _replay;
    global.replay_start_us = get_timer();
    global.replay_last_flags = -1;
    global.replay_last_rate = cc.song_speed;
    global.replay_last_offset = global.op_timing_offset;
    global.replay_subject = undefined;
    replay_progress(_replay);
}

function replay_result(_reason, _frames) {
    var _hp = instance_exists(o_challengegauge) ? o_challengegauge.gauge : global.replay_last_hp;
    return {
        acrit: global.count_acrit, crit: global.count_crit, great: global.count_great,
        good: global.count_good, miss: global.count_miss,
        early: global.earlynotes, late: global.latenotes,
        acc_score: global.currentscore, ex_score: global.gamescore,
        max_ex_score: global.notecount * 3, combo: global.currentcombo, max_combo: global.maxcombo,
        gauge: _hp, health_ratio: _hp < 0 ? -1 : clamp(_hp / max(1, global.replay_hp_max), 0, 1),
        reason: _reason, terminal_frame: _frames, completed: _reason == "clear"
    };
}

function replay_session_end(_finished) {
    if (replay_play_active()) {
        replay_play_stop(global.replay_run.restart);
        return;
    }
    var _r = global.replay_recording;
    if (!is_struct(_r)) return;
    global.replay_recording = undefined;
    var _reason = global.replay_capture_failed ? "failed" : (_finished ? "clear" : (global.replay_restart_pending ? "restart" : "aborted"));
    var _run = vs_course_run();
    if (_run != undefined && _run.failure == _run.ordinal + 1) _reason = "failed";
    if (global.replay_phase_order != 0) _reason = "interrupted";
    _r.meta.result = _reason == "failed" && struct_exists(_r, "failure_snapshot")
        ? _r.failure_snapshot : replay_result(_reason, _r.frames);
    var _seal_start = get_timer();
    _r.meta.final_environment = replay_environment();
    _r.meta.sha256.data_win = replay_sha256_data_win();
    _r.sealed = true;
    replay_writer_finish(_r);
    var _prepared = get_timer();
    replay_publish(_r);
    var _published = get_timer();
    vs_evidence_seal(_r);
    show_debug_message("Replay seal: frames=" + string(_r.frames) + " prepare_us=" + string(_prepared - _seal_start)
        + " local_us=" + string(_published - _prepared) + " evidence_us=" + string(get_timer() - _published));
}
