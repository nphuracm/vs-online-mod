/// A source owns a contiguous prefix. Readers must not edit published observations.
function replay_source_open(_meta) {
    try {
        if (replay_validate_meta(_meta) != "") return undefined;
        var _r = new Replay();
        _r.meta = variable_clone(_meta);
        return _r;
    } catch (_err) {
        return undefined;
    }
}

function replay_source_lower(_list, _frame) {
    var _lo = 0;
    var _hi = array_length(_list);
    while (_lo < _hi) {
        var _mid = (_lo + _hi) div 2;
        if (_list[_mid][0] < _frame) _lo = _mid + 1; else _hi = _mid;
    }
    return _lo;
}

function replay_source_rows(_list, _first, _end) {
    var _out = [];
    for (var _i = replay_source_lower(_list, _first); _i < array_length(_list) && _list[_i][0] < _end; _i++)
        array_push(_out, variable_clone(_list[_i]));
    return _out;
}

function replay_source_read(_r, _first, _limit = 256) {
    if (!replay_uint(_first, _r.frames - 1) || !replay_uint(_limit, 256) || _limit == 0) return undefined;
    var _end = min(_r.frames, _first + clamp(_limit, 1, 256));
    var _values = [];
    for (var _i = _first; _i < _end; _i++) {
        for (var _j = 0; _j < 9; _j++) array_push(_values, _r.at(_i, _j));
    }
    return {first: _first, values: _values,
        ledger: replay_source_rows(_r.ledger, _first, _end),
        decisions: replay_source_rows(_r.decisions, _first, _end),
        changes: replay_source_rows(_r.changes, _first, _end)};
}

/// Only export a frame after its decisions, context and ledger entries are complete.
function replay_source_append(_r, _p) {
    try {
        if (_r.sealed || _r.cancelled || _p.first != _r.frames || !is_array(_p.values)) return "invalid";
        var _n = array_length(_p.values) / 9;
        if (_n < 1 || !replay_uint(_n, 256)) return "invalid";
        if (!is_array(_p.ledger) || !is_array(_p.decisions) || !is_array(_p.changes)
            || array_length(_p.ledger) + array_length(_r.ledger) > 200000
            || array_length(_p.decisions) + array_length(_r.decisions) > 200000
            || array_length(_p.changes) > _n) return "invalid";
        var _batch = new Replay();
        _batch.meta = _r.meta;
        _batch.blocks = [_p.values];
        _batch.ledger = _p.ledger;
        _batch.decisions = _p.decisions;
        _batch.changes = _p.changes;
        var _prev = _r.frames == 0 ? 0 : _r.at(_r.frames - 1, 0);
        if (replay_validate_range(_batch, _r.frames, _prev, _n) != "") return "invalid";
        var _rows = variable_clone([_p.ledger, _p.decisions, _p.changes]);
        var _target = [_r.ledger, _r.decisions, _r.changes];
        for (var _t = 0; _t < 3; _t++) {
            for (var _j = 0; _j < array_length(_rows[_t]); _j++) array_push(_target[_t], _rows[_t][_j]);
        }
        var _v = _p.values;
        for (var _i = 0; _i < array_length(_v); _i += 9) {
            _r.append(_v[_i], _v[_i+1], _v[_i+2], _v[_i+3], _v[_i+4], _v[_i+5], _v[_i+6], _v[_i+7], _v[_i+8]);
        }
        return "";
    } catch (_err) {
        return "invalid";
    }
}

function replay_source_finish(_r, _result, _environment, _build = "") {
    if (_r.sealed || _r.cancelled) return "closed";
    try {
        var _final = variable_clone(_r.meta);
        _final.result = variable_clone(_result);
        _final.final_environment = variable_clone(_environment);
        _final.sha256.data_win = _build;
        if (_r.frames == 0 || !is_struct(_environment) || !is_string(_build)
            || replay_validate_result(_final.result, _r.frames, array_length(_r.ledger)) != "") return "invalid";
        _r.meta = _final;
        _r.sealed = true;
        return "";
    } catch (_err) {
        return "invalid";
    }
}

function replay_source_cancel(_r) {
    if (!_r.sealed) _r.cancelled = true;
}
