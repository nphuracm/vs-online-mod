function replay_in_session() {
    return variable_global_exists("replay_context_saved") && is_struct(global.replay_context_saved);
}

function replay_play_active() {
    return variable_global_exists("replay_play_replay") && is_struct(global.replay_play_replay);
}

function replay_play_start(_r, _policy) {
    global.replay_play_replay = _r;
    global.replay_slots = 0;
    global.replay_lanes = 0;
    global.replay_subject = undefined;
    global.replay_report = undefined;
    global.replay_run = {
        cursor: 0, judged: 0, decision: 0, clock_us: 0, speed: 1,
        waiting: false, restart: false, failed: false, finished: false, error: undefined,
        catchup_us: min(_policy.start_us, _r.at(_r.frames - 1, 0)), resume_us: _policy.resume_us
    };
    var _m = _r.meta;
    var _j = _m.settings.judge;
    if (!is_struct(global.replay_context_saved) || _m.chart_fingerprint != replay_chart_fingerprint()
        || _m.song.note_count != global.notecount || _j.gauge_active != instance_exists(o_challengegauge)) {
        replay_diverge("gameplay context", _m.chart_fingerprint, replay_chart_fingerprint());
        return;
    }
    for (var _i = 0; _i < 7; _i++) {
        if (_m.mapping[_i] != cc.lanes[_i].input) replay_diverge("lane mapping", _m.mapping[_i], cc.lanes[_i].input);
    }
    for (var _k = 0; _k < 5; _k++) cc.timings[_k] = _j.timings[_k];
    if (_j.gauge_active) {
        o_challengegauge.gauge = _j.gauge_start;
        o_challengegauge.gain_amt = _j.gauge_gain;
        o_challengegauge.loss_amt = _j.gauge_loss;
        o_challengegauge.max_gauge = _j.gauge_max;
        o_challengegauge.no_fail = _j.gauge_no_fail;
        global.replay_hp_max = _j.gauge_max;
    }
}

function replay_play_set_speed(_speed) {
    if (replay_play_active()) global.replay_run.speed = clamp(_speed, 0.25, 2);
}

function replay_restart() {
    if (replay_play_active()) {
        global.replay_run.restart = true;
        replay_arm_playback(global.replay_play_replay, global.replay_api_playback_policy);
        global.op_timing_offset = global.replay_play_replay.meta.settings.timing_offset;
    } else {
        global.replay_restart_pending = true;
    }
}

function replay_play_stop(_restart = false) {
    if (!replay_play_active()) return;
    var _s = global.replay_run;
    if (!is_struct(global.replay_report)) {
        global.replay_report = {status: "interrupted", frame: _s.cursor, error: _s.error};
    }
    global.replay_executing = false;
    global.replay_silent = false;
    global.replay_play_replay = undefined;
    global.replay_run = undefined;
    if (!_restart) replay_context_exit();
}

function replay_play_finish() {
    var _s = global.replay_run;
    var _r = global.replay_play_replay;
    _s.finished = true;
    var _expected = _r.meta.result;
    var _actual = replay_result(_s.failed ? "failed" : "clear", _s.cursor);
    if (_s.judged != array_length(_r.ledger) || _s.decision != array_length(_r.decisions)) {
        replay_diverge("unconsumed observations", array_length(_r.ledger), _s.judged);
    }
    var _keys = struct_get_names(_actual);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _key = _keys[_i];
        var _recorded = variable_struct_get(_expected, _key);
        var _simulated = variable_struct_get(_actual, _key);
        if (_recorded != _simulated) replay_diverge(_key, _recorded, _simulated);
    }
    var _status = is_struct(_s.error) ? "diverged" : "consistent";
    global.replay_report = {status: _status, frame: _s.cursor, error: _s.error, result: _actual, recorded: _expected};
    replay_toast("Replay " + _status + " at frame " + string(_s.cursor));
    show_debug_message("Replay report: " + json_stringify(global.replay_report));
    audio_stop_sound(global.loadaudio);
    room_goto(global.room_after_song.clear);
}
