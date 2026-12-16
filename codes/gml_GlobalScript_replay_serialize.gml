function replay_format_ensure() {
    global.replay_magic_plain = 0x34525356;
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
    if (_n > 256) throw "Too many fields.";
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

function replay_serialize(_r) {
    replay_format_ensure();
    var _error = replay_validate(_r);
    if (_error != "" || !_r.sealed) {
        global.replay_last_error = _error == "" ? "Recording in progress." : _error;
        return -1;
    }
    var _b = buffer_create(1024 + _r.frames * 49, buffer_grow, 1);
    buffer_write(_b, buffer_u32, global.replay_magic_plain);
    buffer_write(_b, buffer_u32, _r.frames);
    buffer_write(_b, buffer_u32, array_length(_r.ledger));
    buffer_write(_b, buffer_u32, array_length(_r.decisions));
    buffer_write(_b, buffer_u32, array_length(_r.changes));
    replay_write_value(_b, _r.meta);
    for (var _i = 0; _i < _r.frames; _i++) {
        for (var _k = 0; _k < 5; _k++) buffer_write(_b, buffer_f64, _r.at(_i, _k));
        buffer_write(_b, buffer_u16, _r.at(_i, 5));
        buffer_write(_b, buffer_u32, _r.at(_i, 6));
        buffer_write(_b, buffer_u8, _r.at(_i, 7));
        buffer_write(_b, buffer_u16, _r.at(_i, 8));
    }
    var _tables = [_r.ledger, _r.decisions, _r.changes];
    for (var _t = 0; _t < 3; _t++) {
        var _table = _tables[_t];
        for (var _i = 0; _i < array_length(_table); _i++) {
            var _row = _table[_i];
            for (var _k = 0; _k < array_length(_row); _k++) buffer_write(_b, buffer_f64, _row[_k]);
        }
    }
    var _digest = buffer_sha1(_b, 0, buffer_tell(_b));
    buffer_write(_b, buffer_string, _digest);
    return _b;
}

function replay_deserialize(_b, _length) {
    try {
        var _end = _length - 41;
        if (_end < 20 || _length > buffer_get_size(_b) || _length > 134217728) throw "Invalid replay length.";
        buffer_seek(_b, buffer_seek_start, _end);
        if (replay_read_string(_b, _length) != buffer_sha1(_b, 0, _end)) throw "Replay checksum mismatch.";
        buffer_seek(_b, buffer_seek_start, 0);
        if (buffer_read(_b, buffer_u32) != global.replay_magic_plain) throw "Expected VSR4.";
        var _n = buffer_read(_b, buffer_u32);
        // Array arguments execute right to left. Advance the buffer in wire order.
        var _judgements = buffer_read(_b, buffer_u32);
        var _decisions = buffer_read(_b, buffer_u32);
        var _changes = buffer_read(_b, buffer_u32);
        var _counts = [_judgements, _decisions, _changes];
        if (_n == 0 || _n > 1000000 || _judgements > 200000 || _decisions > 200000 || _changes > _n)
            throw "Invalid section counts.";
        var _meta_end = _end - 49 * _n - 88 * _judgements - 24 * _decisions - 40 * _changes;
        if (_meta_end <= 20 || _meta_end > 65536) throw "Invalid section lengths.";
        var _r = new Replay();
        _r.meta = replay_read_value(_b, _meta_end);
        if (buffer_tell(_b) != _meta_end) throw "Invalid metadata length.";
        for (var _i = 0; _i < _n; _i++) {
            var _us = buffer_read(_b, buffer_f64);
            var _ms = buffer_read(_b, buffer_f64);
            var _judge = buffer_read(_b, buffer_f64);
            var _rate = buffer_read(_b, buffer_f64);
            var _offset = buffer_read(_b, buffer_f64);
            var _slots = buffer_read(_b, buffer_u16);
            var _lanes = buffer_read(_b, buffer_u32);
            var _flags = buffer_read(_b, buffer_u8);
            var _phases = buffer_read(_b, buffer_u16);
            _r.append(_us, _ms, _judge, _rate, _offset, _slots, _lanes, _flags, _phases);
        }
        var _width = [11, 3, 5];
        var _tables = [_r.ledger, _r.decisions, _r.changes];
        for (var _t = 0; _t < 3; _t++) {
            for (var _i = 0; _i < _counts[_t]; _i++) {
                var _row = [];
                repeat (_width[_t]) array_push(_row, buffer_read(_b, buffer_f64));
                array_push(_tables[_t], _row);
            }
        }
        _r.sealed = true;
        var _invalid = replay_validate(_r);
        if (_invalid != "") throw _invalid;
        return _r;
    } catch (_error) {
        global.replay_last_error = "Cannot read VSR4: " + string(_error);
        return undefined;
    }
}
