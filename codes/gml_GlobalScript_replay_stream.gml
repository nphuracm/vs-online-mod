/// Pull from retained history. A transport can also use replay_stream_range for per-peer recovery.
function replay_stream_version() { return 4; }

function replay_stream_install(_enabled = true) {
    if (!variable_global_exists("replay_stream_serial")) {
        global.replay_stream_serial = 0;
        global.replay_rx = undefined;
        global.replay_tx = undefined;
    }
    if (variable_global_exists("replay_stream_enabled") && global.replay_stream_enabled == _enabled) return;
    global.replay_stream_enabled = _enabled;
    if (!_enabled) {
        replay_off_progress(replay_stream_progress);
        replay_off_recorded(replay_stream_progress);
        global.replay_tx = undefined;
        return;
    }
    replay_on_progress(replay_stream_progress);
    replay_on_recorded(replay_stream_progress);
}

function replay_stream_progress(_r) {
    var _tx = global.replay_tx;
    if (!is_struct(_tx) || _tx.source != _r) {
        global.replay_stream_serial++;
        _tx = {source: _r, session: _r.meta.created_ticks + ":" + string(global.replay_stream_serial),
            next_frame: 0, last_us: 0, hello: false, finished: false, result: undefined};
        global.replay_tx = _tx;
    }
    if (_r.sealed) _tx.result = _r.meta.result;
    else if (_r.frames > 0 && (!is_struct(_tx.result) || _r.at(_r.frames - 1, 0) - _tx.last_us >= 50000)) {
        _tx.result = replay_result("running", _r.frames);
        _tx.last_us = _r.at(_r.frames - 1, 0);
    }
}

function replay_stream_range(_session, _first) {
    var _tx = global.replay_tx;
    if (!is_struct(_tx) || _session != _tx.session) return undefined;
    var _r = _tx.source;
    if (_first == -1) return {version: 4, session: _session, kind: "hello", meta: variable_clone(_r.meta)};
    if (!replay_uint(_first, _r.frames)) return undefined;
    if (_first == _r.frames) {
        if (!_r.sealed) return undefined;
        return {version: 4, session: _session, kind: "finished", first: _first,
            result: variable_clone(_r.meta.result), environment: variable_clone(_r.meta.final_environment),
            data_win: _r.meta.sha256.data_win};
    }
    var _batch = replay_source_read(_r, _first);
    _batch.version = 4;
    _batch.session = _session;
    _batch.kind = "frames";
    _batch.result = variable_clone(_tx.result);
    return _batch;
}

function replay_stream_poll(_wire = false) {
    var _tx = global.replay_tx;
    if (!is_struct(_tx) || _tx.finished) return undefined;
    if (!_tx.hello) {
        _tx.hello = true;
        return replay_stream_range(_tx.session, -1);
    }
    var _r = _tx.source;
    if (!_r.sealed && (_tx.next_frame >= _r.frames ||
        (_r.frames - _tx.next_frame < 256 && _r.at(_r.frames - 1, 0) - _r.at(_tx.next_frame, 0) < 50000))) return undefined;
    if (_wire && _tx.next_frame < _r.frames) {
        var _first = _tx.next_frame;
        var _count = min(256, _r.frames - _first);
        _tx.next_frame += _count;
        return {kind:"frames", session:_tx.session, source:_r, first:_first, count:_count, result:_tx.result};
    }
    var _packet = replay_stream_range(_tx.session, _tx.next_frame);
    if (_packet.kind == "finished") _tx.finished = true;
    else _tx.next_frame += array_length(_packet.values) div 9;
    return _packet;
}

function replay_stream_ingest(_p) {
    try {
        if (_p.version != 4 || !is_string(_p.session) || _p.session == "") return "invalid";
        var _rx = global.replay_rx;
        if (_p.kind == "hello") {
            if (is_struct(_rx) && _rx.session == _p.session) return "duplicate";
            if (replay_spectate_active() || is_struct(replay_peek_playback())) return "busy";
            var _source = replay_source_open(_p.meta);
            if (!is_struct(_source)) return "invalid";
            global.replay_rx = {session: _p.session, source: _source, status: "live", result: undefined, needed: 0};
            return "hello";
        }
        if (!is_struct(_rx) || _rx.session != _p.session) return "unknown";
        var _r = _rx.source;
        if (!replay_uint(_p.first, 1000000)) return "invalid";
        if (_r.cancelled) return "aborted";
        if (_r.sealed) return "duplicate";
        if (_p.first > _r.frames) {
            _rx.status = "gap";
            _rx.needed = max(_rx.needed, _p.first + 1);
            return "gap";
        }
        if (_p.kind == "finished") {
            if (_p.first != _r.frames || _p.result.terminal_frame != _r.frames) return "invalid";
            if (_p.result.reason != "clear" && _p.result.reason != "failed") {
                _rx.status = "aborted";
                replay_source_cancel(_r);
                return "aborted";
            }
            if (replay_source_finish(_r, _p.result, _p.environment, _p.data_win) != "") return "invalid";
            _rx.result = _r.meta.result;
            _rx.status = "end";
            return "end";
        }
        if (_p.kind != "frames" || !is_array(_p.values)) return "invalid";
        var _n = array_length(_p.values) / 9;
        if (_n < 1 || !replay_uint(_n, 256)) return "invalid";
        if (_p.first + _n <= _r.frames) return "duplicate";
        if (_p.first != _r.frames) {
            _rx.status = "gap";
            _rx.needed = max(_rx.needed, _p.first + _n);
            return "gap";
        }
        var _result = variable_clone(_p.result);
        if (!is_undefined(_result)) {
            if (!is_struct(_result)) return "invalid";
            var _keys = ["acrit", "crit", "great", "good", "miss", "max_combo", "combo", "ex_score", "acc_score", "health_ratio"];
            for (var _k = 0; _k < array_length(_keys); _k++) {
                if (!replay_number(variable_struct_get(_result, _keys[_k]))) return "invalid";
            }
        }
        if (replay_source_append(_r, _p) != "") return "invalid";
        _rx.result = _result;
        _rx.status = _r.frames < _rx.needed ? "gap" : "live";
        return "frames";
    } catch (_err) {
        return "invalid";
    }
}

function replay_stream_build_resync_request() {
    var _rx = global.replay_rx;
    if (!is_struct(_rx)) return undefined;
    return {version: 4, kind: "recovery", session: _rx.session, first: _rx.source.frames};
}

function replay_stream_spectate_replay() {
    return is_struct(global.replay_rx) ? global.replay_rx.source : undefined;
}

function replay_stream_spectate_meta() {
    return is_struct(global.replay_rx) ? global.replay_rx.source.meta : undefined;
}

function replay_stream_spectate_result() {
    return is_struct(global.replay_rx) ? global.replay_rx.result : undefined;
}

function replay_stream_spectate_status() {
    return is_struct(global.replay_rx) ? global.replay_rx.status : "idle";
}

function replay_spectate_active() {
    return replay_play_active() && global.replay_play_replay == replay_stream_spectate_replay();
}

function replay_stream_spectate_waiting() {
    return replay_spectate_active() && global.replay_run.waiting;
}

function replay_spectate_launch() {
    var _r = replay_stream_spectate_replay();
    if (!is_struct(_r) || _r.frames == 0 || replay_stream_spectate_status() == "aborted") return "No playable history.";
    if (!_r.sealed && _r.at(_r.frames - 1, 0) < 500000) return "Buffering history.";
    var _start = _r.sealed ? 0 : max(0, _r.at(_r.frames - 1, 0) - 500000);
    if (!replay_submit_playback(_r, {start_us: _start, resume_us: 500000})) return global.replay_last_error;
    return "";
}

function replay_spectate_leave() {
    if (!replay_spectate_active()) return;
    global.paused = false;
    audio_stop_sound(global.loadaudio);
    room_goto(global.room_after_song.quit);
}

// VSS2 keeps Protocol 3 objects at the consumer boundary. Only frames
// need a specialized representation; control messages remain tagged.
function replay_snapshot_keys() {
    return ["acrit","crit","great","good","miss","early","late","acc_score","ex_score",
        "max_ex_score","combo","max_combo","gauge","health_ratio","terminal_frame","completed"];
}

function replay_stream_encode(_b, _p) {
    if (_p.kind != "frames") {
        replay_write_value(_b, _p);
        return;
    }
    // Live polling borrows a range. A recovery request supplies a detached
    // Protocol 3 batch whose frame indices start at zero, unlike its events.
    var _r, _base, _count;
    if (struct_exists(_p, "source")) {
        _r = _p.source;
        _base = _p.first;
        _count = _p.count;
    } else {
        _r = new Replay();
        _r.blocks = [_p.values];
        _r.ledger = _p.ledger;
        _r.decisions = _p.decisions;
        _r.changes = _p.changes;
        _base = 0;
        _count = array_length(_p.values) / 9;
        if (!replay_uint(_count, 256) || _count < 1) throw "Invalid replay batch.";
    }
    buffer_write(_b, buffer_u8, 4);
    buffer_write(_b, buffer_string, _p.session);
    buffer_write(_b, buffer_u32, _p.first);
    buffer_write(_b, buffer_u16, _count);
    buffer_write(_b, buffer_string, _p.result.reason);
    var _keys = replay_snapshot_keys();
    for (var _i = 0; _i < array_length(_keys); _i++)
        buffer_write(_b, buffer_f64, variable_struct_get(_p.result, _keys[_i]));

    var _tables = [_r.ledger, _r.decisions, _r.changes];
    var _from = [], _to = [];
    var _end = _p.first + _count;
    for (var _t = 0; _t < 3; _t++) {
        _from[_t] = replay_source_lower(_tables[_t], _p.first);
        _to[_t] = replay_source_lower(_tables[_t], _end);
        buffer_write(_b, buffer_u32, _to[_t] - _from[_t]);
    }
    replay_write_frame(_b, _r, _base);
    for (var _i = _base + 1; _i < _base + _count; _i++) replay_write_delta(_b, _r, _i);
    for (var _t = 0; _t < 3; _t++)
        for (var _i = _from[_t]; _i < _to[_t]; _i++)
            replay_write_observation(_b, _t, _tables[_t][_i]);
}

// Accept a bounded, inflated body and the independently parsed routing fields.
function replay_stream_decode(_b, _end, _kind, _first, _count) {
    if (_end <= 0 || _end > min(buffer_get_size(_b), 524288)
        || !replay_uint(_kind, 2) || !replay_uint(_count, 256)
        || !replay_uint(_first, 1000000 - _count) || (_kind == 1) != (_count > 0))
        throw "Invalid stream header.";
    buffer_seek(_b, buffer_seek_start, 0);
    if (_kind != 1) {
        var _p = replay_read_value(_b, _end);
        if (buffer_tell(_b) != _end || _p.version != 4 ||
            _p.kind != (_kind == 0 ? "hello" : "finished") ||
            (_kind == 0 ? _first != 0 : _p.first != _first)) throw "Invalid stream control.";
        return _p;
    }
    if (buffer_read(_b, buffer_u8) != 4) throw "Invalid stream version.";
    var _session = replay_read_string(_b, _end);
    if (buffer_tell(_b) + 6 > _end) throw "Short stream header.";
    if (buffer_read(_b, buffer_u32) != _first) throw "Stream frame mismatch.";
    if (buffer_read(_b, buffer_u16) != _count) throw "Stream count mismatch.";
    var _result = {reason:replay_read_string(_b, _end)};
    if (buffer_tell(_b) + 140 > _end) throw "Short snapshot.";
    var _keys = replay_snapshot_keys();
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _v = buffer_read(_b, buffer_f64);
        if (!replay_number(_v)) throw "Invalid snapshot.";
        variable_struct_set(_result, _keys[_i], _v);
    }
    var _counts = [];
    repeat (3) array_push(_counts, buffer_read(_b, buffer_u32));
    if (_counts[0] > 200000 || _counts[1] > 200000 || _counts[2] > _count)
        throw "Invalid stream observations.";
    var _r = new Replay();
    replay_read_blocks(_b, _end, _r, _count, _counts);
    return {version:4, kind:"frames", session:_session, first:_first, result:_result,
        values:_r.blocks[0], ledger:_r.ledger, decisions:_r.decisions, changes:_r.changes};
}
