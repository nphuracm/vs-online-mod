function replay_format_ensure() {
    global.replay_magic_plain = 0x36525356;
    global.replay_magic_crypt = 0x45525356;
}

/// Only value data crosses the adapter. Never round-trip a gameplay double through JSON.
function replay_write_value(_b, _v) {
    if (is_string(_v)) {
        buffer_write(_b, buffer_u8, 1);
        buffer_write(_b, buffer_string, _v);
    } else if (is_array(_v)) {
        buffer_write(_b, buffer_u8, 2);
        buffer_write(_b, buffer_u32, array_length(_v));
        for (var _i = 0; _i < array_length(_v); _i++) replay_write_value(_b, _v[_i]);
    } else if (is_struct(_v)) {
        buffer_write(_b, buffer_u8, 3);
        var _keys = struct_get_names(_v);
        buffer_write(_b, buffer_u32, array_length(_keys));
        for (var _i = 0; _i < array_length(_keys); _i++) {
            var _key = _keys[_i];
            buffer_write(_b, buffer_string, _key);
            replay_write_value(_b, variable_struct_get(_v, _key));
        }
    } else {
        buffer_write(_b, buffer_u8, 0);
        buffer_write(_b, buffer_f64, _v);
    }
}

function replay_read_string(_b, _end) {
    var _start = buffer_tell(_b);
    var _pos = _start;
    while (_pos < _end && _pos - _start <= 4096) {
        if (buffer_peek(_b, _pos, buffer_u8) == 0) return buffer_read(_b, buffer_string);
        _pos++;
    }
    throw "Invalid text length.";
}

function replay_read_value(_b, _end, _depth = 0) {
    if (_depth > 8 || buffer_tell(_b) >= _end) throw "Invalid value.";
    var _tag = buffer_read(_b, buffer_u8);
    if (_tag == 1) return replay_read_string(_b, _end);
    if (_tag == 0) {
        if (buffer_tell(_b) + 8 > _end) throw "Short numeric value.";
        var _v = buffer_read(_b, buffer_f64);
        if (is_nan(_v) || is_infinity(_v)) throw "Invalid number.";
        return _v;
    }
    if ((_tag != 2 && _tag != 3) || buffer_tell(_b) + 4 > _end) throw "Invalid field type.";
    var _n = buffer_read(_b, buffer_u32);
    if (_n > 4096) throw "Too many fields.";
    var _out = _tag == 2 ? [] : {};
    for (var _i = 0; _i < _n; _i++) {
        if (_tag == 2) {
            array_push(_out, replay_read_value(_b, _end, _depth + 1));
        } else {
            var _key = replay_read_string(_b, _end);
            if (struct_exists(_out, _key)) throw "Duplicate field.";
            variable_struct_set(_out, _key, replay_read_value(_b, _end, _depth + 1));
        }
    }
    return _out;
}

function replay_write_header(_b, _r) {
    replay_format_ensure();
    buffer_write(_b, buffer_u32, global.replay_magic_plain);
    buffer_write(_b, buffer_u32, _r.frames);
    buffer_write(_b, buffer_u32, array_length(_r.ledger));
    buffer_write(_b, buffer_u32, array_length(_r.decisions));
    buffer_write(_b, buffer_u32, array_length(_r.changes));
    replay_write_value(_b, _r.meta);
}

function replay_write_frame(_b, _r, _i) {
    for (var _k = 0; _k < 5; _k++) buffer_write(_b, buffer_f64, _r.at(_i, _k));
    buffer_write(_b, buffer_u16, _r.at(_i, 5));
    buffer_write(_b, buffer_u32, _r.at(_i, 6));
    buffer_write(_b, buffer_u8, _r.at(_i, 7));
    buffer_write(_b, buffer_u16, _r.at(_i, 8));
}

// Every block (file: 256 frames, stream: one packet) starts with a full
// frame. Keep both clocks independent, even when they happen to coincide.
function replay_same_double(_a, _b) {
    // GML numeric equality uses an epsilon. Compare the actual wire bits.
    if (!variable_global_exists("replay_bits")) global.replay_bits = buffer_create(16, buffer_fixed, 1);
    var _buf = global.replay_bits;
    buffer_poke(_buf, 0, buffer_f64, _a);
    buffer_poke(_buf, 8, buffer_f64, _b);
    return buffer_peek(_buf, 0, buffer_u32) == buffer_peek(_buf, 8, buffer_u32)
        && buffer_peek(_buf, 4, buffer_u32) == buffer_peek(_buf, 12, buffer_u32);
}

function replay_write_delta(_b, _r, _i) {
    var _mask = 0;
    for (var _j = 3; _j < 9; _j++) {
        var _v = _r.at(_i, _j);
        var _prev = _r.at(_i - 1, _j);
        if (_j < 5 ? !replay_same_double(_v, _prev) : _v != _prev) _mask |= 1 << (_j - 3);
    }
    buffer_write(_b, buffer_u8, _mask);
    var _dt = _r.at(_i, 0) - _r.at(_i - 1, 0);
    if (!replay_uint(_dt, 86400000000)) throw "Invalid frame interval.";
    while (_dt >= 128) {
        buffer_write(_b, buffer_u8, 128 + (_dt mod 128));
        _dt = floor(_dt / 128);
    }
    buffer_write(_b, buffer_u8, _dt);
    buffer_write(_b, buffer_f64, _r.at(_i, 1));
    buffer_write(_b, buffer_f64, _r.at(_i, 2));
    if (_mask & 1) buffer_write(_b, buffer_f64, _r.at(_i, 3));
    if (_mask & 2) buffer_write(_b, buffer_f64, _r.at(_i, 4));
    if (_mask & 4) buffer_write(_b, buffer_u16, _r.at(_i, 5));
    if (_mask & 8) buffer_write(_b, buffer_u32, _r.at(_i, 6));
    if (_mask & 16) buffer_write(_b, buffer_u8, _r.at(_i, 7));
    if (_mask & 32) buffer_write(_b, buffer_u16, _r.at(_i, 8));
}

function replay_write_observation(_b, _t, _row) {
    buffer_write(_b, buffer_u32, _row[0]);
    if (_t == 0) {
        buffer_write(_b, buffer_u8, _row[1] | (_row[3] << 3) | (_row[4] << 6));
        buffer_write(_b, buffer_u32, _row[2]);
        buffer_write(_b, buffer_u32, _row[5]);
        buffer_write(_b, buffer_f64, _row[6]);
        buffer_write(_b, buffer_u8, _row[7] | (_row[8] << 3));
        buffer_write(_b, buffer_u32, _row[9]);
        buffer_write(_b, buffer_f64, _row[10]);
    } else if (_t == 1) {
        buffer_write(_b, buffer_u8, _row[1]);
        buffer_write(_b, buffer_u8, _row[2]);
    } else {
        buffer_write(_b, buffer_f64, _row[1]);
        buffer_write(_b, buffer_u8, _row[2]);
        buffer_write(_b, buffer_f64, _row[3]);
        buffer_write(_b, buffer_f64, _row[4]);
    }
}

function replay_read_blocks(_b, _end, _r, _n, _counts) {
    var _frame_end = _end - _counts[0] * 34 - _counts[1] * 6 - _counts[2] * 29;
    if (_frame_end - buffer_tell(_b) < 18 * _n + 31 * ceil(_n / 256)) throw "Short frame block.";
    var _us = 0, _rate = 0, _offset = 0, _slots = 0, _lanes = 0, _flags = 0, _phases = 0;
    for (var _i = 0; _i < _n; _i++) {
        var _mask = 63;
        if (buffer_tell(_b) + 18 > _frame_end) throw "Short frame.";
        if ((_i mod 256) == 0) {
            _us = buffer_read(_b, buffer_f64);
        } else {
            _mask = buffer_read(_b, buffer_u8);
            if (_mask > 63) throw "Bad frame mask.";
            var _scale = 1;
            do {
                var _byte = buffer_read(_b, buffer_u8);
                if (_scale > 34359738368 || (_byte == 0 && _scale > 1)) throw "Bad interval.";
                _us += (_byte & 127) * _scale;
                _scale *= 128;
            } until (_byte < 128);
        }
        var _need = 16 + ((_mask & 1) ? 8 : 0) + ((_mask & 2) ? 8 : 0)
            + ((_mask & 4) ? 2 : 0) + ((_mask & 8) ? 4 : 0)
            + ((_mask & 16) ? 1 : 0) + ((_mask & 32) ? 2 : 0);
        if (buffer_tell(_b) + _need > _frame_end) throw "Truncated frame.";
        var _ms = buffer_read(_b, buffer_f64);
        var _judge = buffer_read(_b, buffer_f64);
        if (_mask & 1) _rate = buffer_read(_b, buffer_f64);
        if (_mask & 2) _offset = buffer_read(_b, buffer_f64);
        if (_mask & 4) _slots = buffer_read(_b, buffer_u16);
        if (_mask & 8) _lanes = buffer_read(_b, buffer_u32);
        if (_mask & 16) _flags = buffer_read(_b, buffer_u8);
        if (_mask & 32) _phases = buffer_read(_b, buffer_u16);
        _r.append(_us, _ms, _judge, _rate, _offset, _slots, _lanes, _flags, _phases);
    }
    if (buffer_tell(_b) != _frame_end) throw "Bad frame boundary.";
    var _tables = [_r.ledger, _r.decisions, _r.changes];
    for (var _t = 0; _t < 3; _t++) {
        repeat (_counts[_t]) {
            var _row = [buffer_read(_b, buffer_u32)];
            if (_t == 0) {
                var _id = buffer_read(_b, buffer_u8);
                _row[1] = _id & 7;
                _row[2] = buffer_read(_b, buffer_u32);
                _row[3] = (_id >> 3) & 7;
                _row[4] = _id >> 6;
                _row[5] = buffer_read(_b, buffer_u32);
                _row[6] = buffer_read(_b, buffer_f64);
                var _grade = buffer_read(_b, buffer_u8);
                _row[7] = _grade & 7;
                _row[8] = _grade >> 3;
                _row[9] = buffer_read(_b, buffer_u32);
                _row[10] = buffer_read(_b, buffer_f64);
            } else if (_t == 1) {
                _row[1] = buffer_read(_b, buffer_u8);
                _row[2] = buffer_read(_b, buffer_u8);
            } else {
                _row[1] = buffer_read(_b, buffer_f64);
                _row[2] = buffer_read(_b, buffer_u8);
                _row[3] = buffer_read(_b, buffer_f64);
                _row[4] = buffer_read(_b, buffer_f64);
            }
            array_push(_tables[_t], _row);
        }
    }
}

function replay_serialize(_r) {
    replay_format_ensure();
    var _error = replay_validate(_r);
    if (_error != "" || !_r.sealed) {
        global.replay_last_error = _error == "" ? "Recording in progress." : _error;
        return -1;
    }
    var _b = buffer_create(1024 + _r.frames * 20, buffer_grow, 1);
    replay_write_header(_b, _r);
    for (var _i = 0; _i < _r.frames; _i++) {
        if ((_i mod 256) == 0) replay_write_frame(_b, _r, _i);
        else replay_write_delta(_b, _r, _i);
    }
    var _tables = [_r.ledger, _r.decisions, _r.changes];
    for (var _t = 0; _t < 3; _t++) {
        var _table = _tables[_t];
        for (var _i = 0; _i < array_length(_table); _i++) {
            replay_write_observation(_b, _t, _table[_i]);
        }
    }
    var _digest = replay_hash_buffer(_b, buffer_tell(_b));
    vs_integrity_write_hash(_b, _digest);
    return _b;
}

// Only capture uses this fast path. Imported recordings and stream packets still
// go through full validation. A missing DLL leaves the VSR6 adapter usable.
function replay_writer_init() {
    if (variable_global_exists("replay_writer")) return;
    global.replay_writer = undefined;
    global.replay_encoder = undefined;
    var _dll = program_directory + "ReplayModDependcies.dll";
    if (!replay_ext2_ensure() || external_call(global.replay_ext_version) < 11) {
        show_debug_message("Replay: install ReplayModDependcies.dll v11 for background saves. Using synchronous saves.");
        return;
    }
    try {
        var _w = {
            begin_capture: external_define(_dll, "vsr_begin", dll_cdecl, ty_real, 0),
            chunk: external_define(_dll, "vsr_chunk", dll_cdecl, ty_real, 4, ty_real, ty_real, ty_real, ty_real),
            submit: external_define(_dll, "vsr_submit", dll_cdecl, ty_real, 4, ty_real, ty_real, ty_real, ty_string),
            resolve: external_define(_dll, "vsr_resolve", dll_cdecl, ty_real, 2, ty_string, ty_real),
            poll: external_define(_dll, "vsr_poll", dll_cdecl, ty_string, 1, ty_real),
            drain: external_define(_dll, "vsr_drain", dll_cdecl, ty_real, 0),
            digest: external_define(_dll, "vsr_digest", dll_cdecl, ty_string, 0),
            jobs: []
        };
        if (min(_w.begin_capture, _w.chunk, _w.submit, _w.resolve, _w.poll, _w.digest, _w.drain) < 0) return;
        if (global.replay_hash_data_win) external_call(_w.digest);
        global.replay_writer = _w;
    } catch (_err) {
        show_debug_message("Replay writer unavailable: " + string(_err));
    }
}

function replay_writer_release() {
    if (!variable_global_exists("replay_encoder") || !is_struct(global.replay_encoder)) return;
    var _buffers = global.replay_encoder.buffers;
    for (var _i = 0; _i < array_length(_buffers); _i++) buffer_delete(_buffers[_i]);
    global.replay_encoder = undefined;
}

function replay_writer_start(_r) {
    replay_writer_init();
    if (!is_struct(global.replay_writer)) return;
    var _id = external_call(global.replay_writer.begin_capture);
    if (_id <= 0) return;
    global.replay_encoder = {id: _id, previous: 0, cursors: [0,0,0], buffers: [
        buffer_create(256 * 49, buffer_fixed, 1), buffer_create(4096, buffer_grow, 1),
        buffer_create(256, buffer_grow, 1), buffer_create(256, buffer_grow, 1)]};
    _r.writer_id = _id;
}

function replay_writer_flush(_enc) {
    // The native writer copies the used bytes before returning. No GameMaker
    // addresses survive this call, including when a new song starts immediately.
    for (var _i = 0; _i < 4; _i++) {
        var _b = _enc.buffers[_i];
        var _len = buffer_tell(_b);
        if (_len == 0) continue;
        if (!external_call(global.replay_writer.chunk, _enc.id, _i, replay_buffer_address(_b), _len))
            throw "Replay chunk rejected.";
        buffer_seek(_b, buffer_seek_start, 0);
    }
}

function replay_writer_frame(_r) {
    var _enc = global.replay_encoder;
    if (!is_struct(_enc)) return;
    try {
        var _i = _r.frames - 1;
        var _error = replay_validate_range(_r, 0, _enc.previous, _r.frames, _i, _enc.cursors);
        if (_error != "") throw _error;
        if ((_i mod 256) == 0) replay_write_frame(_enc.buffers[0], _r, _i);
        else replay_write_delta(_enc.buffers[0], _r, _i);
        _enc.previous = _r.at(_i, 0);
        var _tables = [_r.ledger, _r.decisions, _r.changes];
        for (var _t = 0; _t < 3; _t++) {
            var _list = _tables[_t];
            for (var _k = _enc.cursors[_t]; _k < array_length(_list); _k++) {
                replay_write_observation(_enc.buffers[_t + 1], _t, _list[_k]);
            }
            _enc.cursors[_t] = array_length(_list);
        }
        if ((_r.frames mod 256) == 0) replay_writer_flush(_enc);
    } catch (_err) {
        replay_writer_release();
        show_debug_message("Replay incremental encoding stopped: " + string(_err));
    }
}

function replay_writer_finish(_r) {
    var _enc = global.replay_encoder;
    if (!is_struct(_enc)) return;
    try {
        if (_r.frames == 0 || _r.cancelled || !_r.sealed) return;
        if (replay_validate_meta(_r.meta) != ""
            || replay_validate_result(_r.meta.result, _r.frames, array_length(_r.ledger)) != "") return;
        replay_writer_flush(_enc);
        _r.writer_complete = true;
    } catch (_err) {
        show_debug_message("Replay final chunk failed: " + string(_err));
    } finally {
        replay_writer_release();
    }
}

function replay_writer_submit(_r, _header, _relative, _local) {
    if (!struct_get_fallback(_r, "writer_complete", false)) return false;
    var _w = global.replay_writer;
    var _b = buffer_create(4096, buffer_grow, 1);
    try {
        replay_write_header(_b, _header);
        var _id = external_call(_w.submit, _r.writer_id, replay_buffer_address(_b),
            buffer_tell(_b), vs_songstore_save_dir() + _relative);
        if (_id <= 0) {
            show_debug_message("Replay worker busy or capture expired; using synchronous save.");
            return false;
        }
        show_debug_message("Replay writer submitted job=" + string(_id) + " local=" + string(_local));
        array_push(_w.jobs, {id: _id, path: _relative, local_save: _local});
        return true;
    } catch (_err) {
        show_debug_message("Replay enqueue failed: " + string(_err));
        return false;
    } finally {
        buffer_delete(_b);
    }
}

function replay_writer_resolve(_stage, _discard) {
    if (variable_global_exists("replay_writer") && is_struct(global.replay_writer))
        external_call(global.replay_writer.resolve, vs_songstore_save_dir() + _stage, _discard ? 1 : 0);
}

function replay_writer_tick() {
    if (!variable_global_exists("replay_writer") || !is_struct(global.replay_writer)) return;
    var _w = global.replay_writer;
    for (var _i = array_length(_w.jobs) - 1; _i >= 0; _i--) {
        var _job = _w.jobs[_i];
        var _report = external_call(_w.poll, _job.id);
        if (_report == "") continue;
        array_delete(_w.jobs, _i, 1);
        show_debug_message("Replay writer job=" + string(_job.id) + " " + filename_ext(_job.path) + ": " + _report);
        if (string_pos("ok ", _report) != 1) replay_toast("Replay save failed: " + _report);
        else if (_job.local_save) replay_toast("Saved: " + filename_name(_job.path));
    }
}

function replay_deserialize(_b, _length) {
    try {
        var _end = _length - 32;
        if (_end < 20 || _length > buffer_get_size(_b) || _length > 134217728) throw "Invalid replay length.";
        buffer_seek(_b, buffer_seek_start, _end);
        if (vs_integrity_read_hash(_b) != replay_hash_buffer(_b, _end)) throw "Replay checksum mismatch.";
        buffer_seek(_b, buffer_seek_start, 0);
        if (buffer_read(_b, buffer_u32) != global.replay_magic_plain) throw "Expected VSR6.";
        var _n = buffer_read(_b, buffer_u32);
        // Array arguments execute right to left. Advance the buffer in wire order.
        var _judgements = buffer_read(_b, buffer_u32);
        var _decisions = buffer_read(_b, buffer_u32);
        var _changes = buffer_read(_b, buffer_u32);
        var _counts = [_judgements, _decisions, _changes];
        if (_n == 0 || _n > 1000000 || _judgements > 200000 || _decisions > 200000 || _changes > _n)
            throw "Invalid section counts.";
        var _r = new Replay();
        _r.meta = replay_read_value(_b, min(_end, 1048576));
        replay_read_blocks(_b, _end, _r, _n, _counts);
        _r.sealed = true;
        var _invalid = replay_validate(_r);
        if (_invalid != "") throw _invalid;
        return _r;
    } catch (_error) {
        global.replay_last_error = "Cannot read VSR6: " + string(_error);
        return undefined;
    }
}
