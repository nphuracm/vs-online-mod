function replay_number(_v) {
    return is_numeric(_v) && !is_nan(_v) && !is_infinity(_v);
}

function replay_uint(_v, _limit) {
    return replay_number(_v) && _v >= 0 && _v <= _limit && floor(_v) == _v;
}

function replay_validate_meta(_m) {
    if (_m.core != 4 || !is_string(_m.ruleset) || !is_string(_m.game)
        || !is_string(_m.song.chart_id) || !is_string(_m.song.difficulty)
        || !is_string(_m.sha256.chart) || !is_string(_m.sha256.mods) || !is_string(_m.sha256.mods_file)
        || !is_string(_m.player.name) || !is_string(_m.song.title)
        || !is_string(_m.chart_fingerprint) || !replay_uint(_m.song.note_count, 200000)
        || !is_array(_m.mapping) || array_length(_m.mapping) != 7) return "Invalid replay identity.";
    if (!struct_exists(_m,"resources") || _m.resources.version != 1
        || _m.resources.files.chart != _m.sha256.chart || !struct_exists(_m.resources.files,"audio")
        || struct_get_fallback(_m.resources.files,"gimmick","") != _m.sha256.mods
        || _m.resources.digest == "" || _m.resources.digest != vs_integrity_digest(_m.resources.files)) return "Invalid gameplay manifest.";
    var _p = _m.player;
    if ((struct_exists(_p, "title_id") && !is_string(_p.title_id))
        || (struct_exists(_p, "title_text") && !is_string(_p.title_text))
        || (struct_exists(_p, "rating") && !replay_number(_p.rating))
        || (struct_exists(_p, "class_index") && !replay_uint(_p.class_index, 255)))
        return "Invalid replay player information.";
    if (struct_exists(_m, "download_play") && !vs_replay_pin_valid(_m.download_play))
        return "Invalid Download Play identity.";
    var _s = _m.settings;
    var _j = _s.judge;
    if (!replay_number(_s.rate) || _s.rate <= 0 || _s.rate > 10
        || !replay_number(_s.timing_offset) || !replay_number(_s.gimmick_offset)
        || !replay_number(_s.challenge.soundscan_challenge) || !replay_number(_s.challenge.arcade_vice_level)
        || !is_array(_j.timings) || array_length(_j.timings) != 5) return "Invalid gameplay context.";
    for (var _i = 0; _i < 7; _i++) {
        if (!replay_uint(_m.mapping[_i], _i < 4 ? 3 : 2)) return "Invalid input mapping.";
        if (_i < 5 && (!replay_number(_j.timings[_i]) || _j.timings[_i] < 0
            || (_i > 0 && _j.timings[_i] < _j.timings[_i - 1]))) return "Invalid timing window.";
    }
    var _env = _m.environment;
    var _timing = struct_get_fallback(_env, "op_timing_offset", _s.timing_offset);
    var _gimmick = struct_get_fallback(_env, "op_gimmick_offset", _s.gimmick_offset);
    if (!replay_number(struct_get_fallback(_env, "op_visual_offset", 0))
        || !replay_number(_timing) || _timing != _s.timing_offset
        || !replay_number(_gimmick) || _gimmick != _s.gimmick_offset) return "Invalid replay offsets.";
    var _bits = [_env.op_mirror, _s.autoplay];
    {
        if (!struct_exists(_s, "gauge")) return "Missing gauge rules.";
        var _error = replay_gauge_validate(_s.gauge);
        if (_error != "") return _error;
    }
    for (var _i = 0; _i < array_length(_bits); _i++) {
        if (!is_bool(_bits[_i]) && !replay_uint(_bits[_i], 1)) return "Invalid option.";
    }
    return "";
}

function replay_validate_range(_r, _start, _previous, _count, _first = 0, _cursors = undefined) {
    var _settings = _r.meta.settings;
    var _active = _settings.gauge.model != "none";
    var _heal = _settings.gauge.model == "hexima";
    if (_count <= 0 || _start + _count > 1000000) return "Invalid frame count.";
    for (var _i = _first; _i < _count; _i++) {
        var _us = _r.at(_i, 0);
        var _ms = _r.at(_i, 1);
        var _rate = _r.at(_i, 3);
        var _offset = _r.at(_i, 4);
        var _flags = _r.at(_i, 7);
        var _order = _r.at(_i, 8);
        if (!replay_uint(_us, 86400000000) || _us < _previous || !replay_number(_ms)
            || !replay_number(_rate) || _rate <= 0 || _rate > 10 || !replay_number(_offset)
            || !replay_number(_r.at(_i, 2)) || _r.at(_i, 2) != _ms - _rate * _offset
            || !replay_uint(_r.at(_i, 5), 4095) || !replay_uint(_r.at(_i, 6), 2097151)
            || !replay_uint(_flags, 15) || !replay_uint(_order, _heal ? 4321 : 321)) return "Invalid frame " + string(_start + _i);
        if (_start + _i == 0 && _offset != _settings.timing_offset) return "Initial timing offset mismatch.";
        var _seen = 0;
        while (_order > 0) {
            var _phase = _order mod 10;
            if (_phase < 1 || _phase > (_heal ? 4 : 3) || (_seen & (1 << _phase)) != 0) return "Invalid Step order.";
            _seen |= 1 << _phase;
            _order = _order div 10;
        }
        if ((_flags & 9) == 0 && (_seen & 14) != (_active ? 14 : 6)) return "Incomplete gameplay frame.";
        _previous = _us;
    }
    var _tables = [_r.ledger, _r.decisions, _r.changes];
    var _width = [11, 3, 5];
    for (var _t = 0; _t < 3; _t++) {
        var _last = _start + _first;
        var _list = _tables[_t];
        for (var _k = is_array(_cursors) ? _cursors[_t] : 0; _k < array_length(_list); _k++) {
            var _row = _list[_k];
            if (!is_array(_row) || array_length(_row) != _width[_t]) return "Invalid observation width.";
            for (var _j = 0; _j < _width[_t]; _j++) {
                if (!replay_number(_row[_j])) return "Invalid observation number.";
            }
            if (!replay_uint(_row[0], _start + _count - 1) || _row[0] < _last) return "Invalid observation order.";
            if (_t == 0 && (!replay_uint(_row[1], 6) || !replay_uint(_row[2], 200000)
                || !replay_uint(_row[3], 7) || !replay_uint(_row[4], 2) || !replay_uint(_row[5], 200000)
                || !replay_uint(_row[7], 4) || !replay_uint(_row[8], 1)
                || !replay_uint(_row[9], 200000))) return "Invalid judgement.";
            if (_t == 1 && (_row[1] != 10 || !replay_uint(_row[2], 100))) return "Invalid decision.";
            if (_t == 2) {
                var _frame = _row[0] - _start;
                if (_row[1] != _r.at(_frame, 0) || _row[2] != _r.at(_frame, 7)
                    || _row[3] != _r.at(_frame, 3) || _row[4] != _r.at(_frame, 4)) return "Frame change mismatch.";
            }
            _last = _row[0];
        }
    }
    return "";
}

function replay_validate_result(_result, _frames, _judged) {
    if (_result.terminal_frame != _frames || (_result.reason != "clear" && _result.reason != "failed"))
        return "Incomplete recording.";
    var _fields = ["acrit", "crit", "great", "good", "miss", "acc_score", "ex_score", "max_ex_score",
        "combo", "max_combo", "early", "late", "gauge", "health_ratio"];
    for (var _i = 0; _i < array_length(_fields); _i++) {
        if (!replay_number(variable_struct_get(_result, _fields[_i]))) return "Invalid result.";
    }
    var _total = _result.acrit + _result.crit + _result.great + _result.good + _result.miss;
    if (_total != _judged) return "Judgement count mismatch: result " + string(_total) + ", ledger " + string(_judged) + ".";
    if ((!is_bool(_result.completed) && !replay_uint(_result.completed, 1))
        || _result.completed != (_result.reason == "clear")) return "Invalid completion state.";
    return "";
}

function replay_validate(_r) {
    try {
        if (_r.cancelled) return "Cancelled recording.";
        var _error = replay_validate_meta(_r.meta);
        if (_error != "") return _error;
        if (_r.sealed) {
            _error = replay_validate_result(_r.meta.result, _r.frames, array_length(_r.ledger));
            if (_error != "") return _error;
        }
        return replay_validate_range(_r, 0, 0, _r.frames);
    } catch (_bad) {
        return "Invalid replay structure: " + string(_bad);
    }
}
