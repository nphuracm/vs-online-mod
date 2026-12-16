/// 开始一次录制。自动播放和谱面编辑器预览不录制（global.replay_recording 保持 undefined）。
function replay_begin_recording() {
    global.replay_recording = undefined;
    global.replay_restart_pending = false;
    global.replay_phase_order = 0;
    global.replay_capture_failed = false;

    var _live = vs_live_room_run();
    if (vs_course_active() || vs_tournament_wp_active()
        || (is_struct(_live) && (_live.origin == "blind" || _live.origin == "tournament"))) return;
    if (global.op_autoplay) {
        return;
    }
    if (variable_global_exists("editorPreview") && global.editorPreview) {
        return;
    }

    var _replay = new Replay();
    var _meta = _replay.meta;
    _meta.game = string(global.version_number);
    _meta.ruleset = replay_ruleset();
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
    if (instance_exists(cc)) {
        for (var _ti = 0; _ti < 5; _ti++) {
            _judge.timings[_ti] = cc.timings[_ti];
        }
    }
    if (variable_global_exists("decrypt_mode") && is_struct(global.decrypt_mode)) {
        _judge.gauge_name = struct_exists(global.decrypt_mode, "name") ? string(global.decrypt_mode.name) : "";
        _judge.gauge_index = struct_exists(global.decrypt_mode, "index") ? global.decrypt_mode.index : 0;
        _judge.gauge_active = struct_exists(global.decrypt_mode, "gauge") ? global.decrypt_mode.gauge : false;
        _judge.gauge_gain = struct_exists(global.decrypt_mode, "gain") ? global.decrypt_mode.gain : 0;
        _judge.gauge_loss = struct_exists(global.decrypt_mode, "loss") ? global.decrypt_mode.loss : 0;
    }
    if (instance_exists(o_challengegauge)) {
        var _gauge = instance_find(o_challengegauge, 0);
        _judge.gauge_active = true;
        _judge.gauge_start = _gauge.gauge;
        _judge.gauge_max = _gauge.max_gauge;
        _judge.gauge_gain = _gauge.gain_amt;
        _judge.gauge_loss = _gauge.loss_amt;
        _judge.gauge_no_fail = _gauge.no_fail;
    }
    _meta.settings.challenge.soundscan_challenge = variable_global_exists("soundscan_challenge") ? global.soundscan_challenge : -1;
    _meta.settings.challenge.arcade_vice_level = variable_global_exists("soundscan_arcade_vice_level") ? global.soundscan_arcade_vice_level : 0;

    if (variable_global_exists("name")) {
        _meta.player.name = string(global.name);
    }
    if (variable_global_exists("player_title")) {
        _meta.player.title = global.player_title;
    }
    if (!replay_collect_chart(_meta)) {
        replay_toast("Replay unavailable: " + global.replay_last_error);
        return;
    }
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
    if (global.replay_phase_order != 0) _reason = "interrupted";
    _r.meta.result = replay_result(_reason, _r.frames);
    _r.meta.final_environment = replay_environment();
    _r.meta.sha256.data_win = replay_sha256_data_win();
    _r.sealed = true;
    replay_publish(_r);
}
