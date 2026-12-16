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
    if (global.paused || !is_struct(global.replay_recording) || global.replay_capture_failed) return true;
    var _order = global.replay_phase_order;
    if (_order == 0) {
        global.replay_frame_us = get_timer() - global.replay_start_us;
        replay_sample();
        global.replay_frame_ms = cc.currentms;
        global.replay_frame_rate = cc.song_speed;
        global.replay_frame_offset = global.op_timing_offset;
    }
    global.replay_phase_order = _order + _phase * (_order == 0 ? 1 : (_order < 10 ? 10 : 100));
    return true;
}

function replay_capture_commit() {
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
