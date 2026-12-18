function ReplayMeta() constructor {
    core = 2;
    game = "";
    ruleset = "";
    environment = {};
    chart_fingerprint = "";
    mapping = [];
    final_environment = {};

    song = {
        chart_id: "",       // global.ch_load
        title: "",          // global.songname
        artist: "",         // global.songartist
        difficulty: "",     // global.df_load
        note_count: 0       // global.notecount
    };

    // 内置谱面为 .vsb，自定义谱面为 .vsc / .vsm；文件不存在时留空
    sha256 = {
        chart: "",
        chart_file: "",
        mods: "",
        mods_file: "",
        data_win: ""
    };

    result = {
        acrit: 0,
        crit: 0,
        great: 0,
        good: 0,
        miss: 0,
        acc_score: 0,       // global.currentscore
        ex_score: 0,        // global.gamescore
        max_ex_score: 0,    // global.notecount * 3
        max_combo: 0,
        health_ratio: -1,   // [0,1]，谱面没有血条时为 -1
        completed: false
    };

    player = {
        name: "",           // global.name
        title: -1
    };

    // 影响判定时钟与回放速度的设置，回放播放时需要按此还原
    settings = {
        rate: 1,            // cc.song_speed
        timing_offset: 0,   // global.op_timing_offset，毫秒
        gimmick_offset: 0,  // global.op_gimmick_offset，毫秒
        autoplay: false,
        challenge: {
            soundscan_challenge: -1,
            arcade_vice_level: 0
        },
        // 判定上下文：不同 gauge / 挑战会改变 cc.timings 和血量增减，失败局必须一起还原
        judge: {
            has_context: false,
            blocking: "unknown",
            timings: [35, 70, 110, 150, 200],
            gauge_active: false,
            gauge_name: "",
            gauge_index: 0,
            gauge_gain: 0,
            gauge_loss: 0,
            gauge_max: 100,
            gauge_start: 100,
            gauge_no_fail: false
        }
    };

    created_ticks = "";      // 成绩创建时间，Windows FILETIME ticks
}


/// Frames use flat blocks to avoid allocating a struct per input poll.
/// us, song ms, judgement ms, rate, offset, slots, lanes, flags, phases
function Replay() constructor {
    meta = new ReplayMeta();
    blocks = [];
    frames = 0;
    ledger = [];
    decisions = [];
    changes = [];
    sealed = false;
    cancelled = false;

    static append = function(_us, _song, _judge, _rate, _offset, _slots, _lanes, _flags, _phases) {
        var _b = frames div 256;
        if ((frames mod 256) == 0) array_push(blocks, []);
        array_push(blocks[_b], _us, _song, _judge, _rate, _offset, _slots, _lanes, _flags, _phases);
        frames++;
    };

    static at = function(_i, _field) {
        return blocks[_i div 256][(_i mod 256) * 9 + _field];
    };

    static last_ms = function() {
        return frames == 0 ? 0 : at(frames - 1, 1);
    };
}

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
