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
