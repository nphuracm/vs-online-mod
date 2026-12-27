/// Component 0: note/head, 1: tick, 2: ending (including automatic head loss).
function replay_mark(_lane, _index, _type, _part, _piece, _ms) {
    global.replay_subject = [_lane, _index, _type, _part, _piece,
        cc.currentms - global.op_timing_offset * cc.song_speed - _ms];
}

function replay_diverge(_kind, _expected, _actual, _context = false) {
    var _s = global.replay_run;
    if (!is_struct(_s)) return;
    var _first = !is_struct(_s.error);
    if (!_first && !_s.file_playback) return;
    var _entry = {frame: _s.cursor, ordinal: _s.judged, decision: _s.decision,
        kind: _kind, expected: _expected, actual: _actual, startup_check: _context};
    if (_first) {
        _s.error = _entry;
        show_debug_message("Replay divergence: " + json_stringify(_entry));
    }
    if (_s.file_playback) {
        _s.discrepancies++;
        replay_audit_write(_s, _entry, _first || _context || _s.fatal);
    }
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
    if (_s.file_playback) {
        // Match note identity within this frame. An extra hit must not consume the next note.
        var _match = _s.judged;
        while (_match < array_length(_list) && _list[_match][0] == _idx) {
            var _row = _list[_match];
            if (_row[1] == _entry[1] && _row[2] == _entry[2] && _row[3] == _entry[3]
                && _row[4] == _entry[4] && _row[5] == _entry[5]) break;
            _match++;
        }
        if (_match >= array_length(_list) || _list[_match][0] != _idx) {
            replay_diverge("extra judgement", undefined, _entry);
            return;
        }
        while (_s.judged < _match) {
            replay_diverge("missing judgement", _list[_s.judged], undefined);
            _s.judged++;
        }
    }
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

function replay_audit_end(_s, _restart) {
    if (!_s.file_playback || !is_struct(_s.error)) return;
    replay_audit_write(_s, undefined, true, _restart);
}

/// File playback only. Keep the first failure durable and batch subsequent diagnostics.
function replay_audit_write(_s, _entry, _flush, _restart = false) {
    if (_s.audit_failed) return;
    var _file = -1;
    try {
        var _r = global.replay_play_replay;
        if (is_undefined(_entry)) {
            _entry = {audit_kind: "end", report: global.replay_report, restart: _restart,
                fatal: _s.fatal, discrepancies: _s.discrepancies};
        } else {
            var _frame = min(_s.cursor, _r.frames - 1);
            _entry.song_ms = _r.at(_frame, 1);
            _entry.input_slots = _r.at(_frame, 5);
            _entry.input_lanes = _r.at(_frame, 6);
        }
        if (_s.audit_path == "") {
            var _m = _r.meta;
            var _dir = replay_resolve_save_dir() + "Audit/";
            if (!directory_exists(_dir)) directory_create(_dir);
            _s.audit_path = _dir + "divergence_" + string(replay_ticks_now()) + "_" + string(get_timer()) + ".jsonl";
            array_push(_s.pending, json_stringify({audit_kind: "start", file: _r.source_filename,
                core: _m.core, game: _m.game, ruleset: _m.ruleset, song: _m.song, player: _m.player,
                fingerprint: _m.chart_fingerprint, settings: _m.settings, mapping: _m.mapping,
                recorded_environment: _m.environment, playback_environment: replay_environment(),
                playback_game: string(global.version_number), playback_fingerprint: _s.fingerprint,
                recorded_result: _m.result,
                judgement_fields: ["frame","lane","note","type","part","piece","offset_ms","grade","early","combo","hp"]}));
        }
        array_push(_s.pending, json_stringify(_entry));
        if (!_flush && array_length(_s.pending) < 32) return;
        _file = file_text_open_append(_s.audit_path);
        if (_file < 0) throw "Cannot open replay audit log";
        for (var _i = 0; _i < array_length(_s.pending); _i++) {
            file_text_write_string(_file, _s.pending[_i]);
            file_text_writeln(_file);
        }
        file_text_close(_file);
        _file = -1;
        _s.pending = [];
    } catch (_err) {
        _s.audit_failed = true;
        _s.pending = [];
        _s.audit_error = string(_err);
        show_debug_message("Replay audit unavailable: " + _s.audit_error);
        if (_file >= 0) {
            try {
                file_text_close(_file);
            } catch (_close_err) {
                show_debug_message("Replay audit close failed: " + string(_close_err));
            }
        }
    }
}
