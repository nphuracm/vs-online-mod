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

/// Runs in cc. The normal dispatch is gated; nested dispatch keeps each event's self.
function replay_execute(_r, _s) {
    var _i = _s.cursor;
    currentms = _r.at(_i, 1);
    song_speed = _r.at(_i, 3);
    global.op_timing_offset = _r.at(_i, 4);
    global.replay_slots = _r.at(_i, 5);
    global.replay_lanes = _r.at(_i, 6);
    var _order = _r.at(_i, 8);
    cpos = currentms / 1000;
    timediff = cpos - ppos;
    ppos = cpos;
    global.replay_executing = true;
    while (_order > 0) {
        switch (_order mod 10) {
            case 1: with (obj_note_rendering) event_perform(ev_step, ev_step_normal); break;
            case 2: with (obj_pressed_holds) event_perform(ev_step, ev_step_normal); break;
            case 3: with (o_challengegauge) event_perform(ev_step, ev_step_normal); break;
        }
        _order = _order div 10;
    }
    event_perform(ev_step, ev_step_end);
    with (o_challengegauge) event_perform(ev_step, ev_step_end);
    global.replay_executing = false;
    if (_s.judged < array_length(_r.ledger) && _r.ledger[_s.judged][0] <= _i)
        replay_diverge("missing judgement", _r.ledger[_s.judged], undefined);
    if (_s.decision < array_length(_r.decisions) && _r.decisions[_s.decision][0] <= _i)
        replay_diverge("unused decision", _r.decisions[_s.decision], undefined);
    _s.cursor++;
}

function replay_present_audio(_stopped, _speed) {
    if (vs_live_use_gamemaker_audio()) {
        if (_stopped || cpos < 0) {
            audio_pause_sound(playback);
            return;
        }
        if (abs(audio_sound_get_track_position(playback) - cpos) > 0.05) audio_sound_set_track_position(playback, cpos);
        audio_sound_pitch(playback, _speed);
        audio_resume_sound(playback);
    } else {
        precise_audio_set_speed(_stopped ? 0 : _speed);
        if (abs(precise_audio_get_time() - cpos) > 0.05) precise_audio_set_time(cpos);
    }
}

function replay_schedule(_delta) {
    var _s = global.replay_run;
    var _r = global.replay_play_replay;
    if (_s.finished) return;
    if (_r.cancelled) {
        _s.finished = true;
        audio_stop_sound(global.loadaudio);
        room_goto(global.room_after_song.quit);
        return;
    }
    var _before = currentms;
    var _end = _r.at(_r.frames - 1, 0);
    if (_s.waiting && (_r.sealed || _end > _s.clock_us && _end - _s.clock_us >= _s.resume_us)) _s.waiting = false;
    if (!_s.waiting) _s.clock_us = max(_s.catchup_us, _s.clock_us + _delta * _s.speed);
    if (!_r.sealed && _s.clock_us > _end) {
        _s.clock_us = _end;
        _s.waiting = true;
    }
    var _budget = 512;
    while (_s.cursor < _r.frames && _budget > 0 && !is_struct(_s.error)) {
        var _us = _r.at(_s.cursor, 0);
        if (_us > _s.clock_us) break;
        global.replay_silent = _us < _s.catchup_us || _us + 100000 < _s.clock_us;
        try {
            replay_execute(_r, _s);
        } catch (_err) {
            global.replay_executing = false;
            replay_diverge("execution error", undefined, string(_err));
        }
        _budget--;
    }
    global.replay_silent = false;
    if (is_struct(_s.error) || (_r.sealed && _s.cursor == _r.frames)) {
        replay_play_finish();
        return;
    }
    timediff = (currentms - _before) / 1000;
    delta_ms = _delta / 1000;
    delta_s = delta_ms / 1000;
    currentbeataccurate = array_length(bpmlist) == 0 ? cpos / bps : BeatFromBPMListAndTime(bpmlist, cpos, chartoffset);
    var _pause = _s.cursor > 0 && (_r.at(_s.cursor - 1, 7) & 1) != 0;
    replay_present_audio(_s.waiting || _pause || _budget == 0, song_speed * _s.speed);
}
