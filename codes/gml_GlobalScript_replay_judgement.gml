/// Component 0: note/head, 1: tick, 2: ending (including automatic head loss).
function replay_mark(_lane, _index, _type, _part, _piece, _ms) {
    global.replay_subject = [_lane, _index, _type, _part, _piece,
        cc.currentms - global.op_timing_offset * cc.song_speed - _ms];
}

function replay_diverge(_kind, _expected, _actual) {
    var _s = global.replay_run;
    if (!is_struct(_s) || is_struct(_s.error)) return;
    _s.error = {frame: _s.cursor, ordinal: _s.judged, kind: _kind, expected: _expected, actual: _actual};
    show_debug_message("Replay divergence: " + json_stringify(_s.error));
}

function replay_observe(_grade, _early) {
    var _m = global.replay_subject;
    global.replay_subject = undefined;
    if (!is_array(_m)) return;
    var _r = global.replay_recording;
    var _play = replay_play_active();
    if (!_play && !is_struct(_r)) return;
    var _s = global.replay_run;
    var _idx = _play ? _s.cursor : _r.frames;
    var _entry = [_idx, _m[0], _m[1], _m[2], _m[3], _m[4], _m[5],
        _grade, _early ? 1 : 0, global.currentcombo, instance_exists(o_challengegauge) ? o_challengegauge.gauge : -1];
    if (!_play) {
        array_push(_r.ledger, _entry);
        return;
    }
    var _list = global.replay_play_replay.ledger;
    if (_s.judged >= array_length(_list)) {
        replay_diverge("extra judgement", undefined, _entry);
    } else {
        var _expected = _list[_s.judged];
        for (var _k = 0; _k < 11; _k++) {
            if (_entry[_k] != _expected[_k]) {
                replay_diverge("judgement", _expected, _entry);
                break;
            }
        }
    }
    _s.judged++;
}

function replay_challenge_gauge_roll() {
    if (!replay_play_active()) {
        var _roll = irandom(100);
        var _r = global.replay_recording;
        if (is_struct(_r)) array_push(_r.decisions, [_r.frames, 10, _roll]);
        return _roll;
    }
    var _s = global.replay_run;
    var _list = global.replay_play_replay.decisions;
    if (_s.decision >= array_length(_list) || _list[_s.decision][0] != _s.cursor || _list[_s.decision][1] != 10) {
        replay_diverge("missing gauge roll", 10, undefined);
        return 100;
    }
    return _list[_s.decision++][2];
}
