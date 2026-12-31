function replay_gauge_default() {
    return {
        version: 1, model: "none", name: "", index: 0,
        hp: 100, max_hp: 100, miss_chain: 0, no_fail: false, kill_judge: -1,
        gain: 0, loss: 0
    };
}

function replay_gauge_capture() {
    var _g = replay_gauge_default();
    var _style = global.decrypt_mode;
    _g.name = struct_get_fallback(_style, "name", "");
    _g.index = struct_get_fallback(_style, "index", 0);
    if (!instance_exists(o_challengegauge)) return _g;
    var _obj = instance_find(o_challengegauge, 0);
    _g.model = "standard";
    _g.hp = _obj.gauge;
    _g.max_hp = _obj.max_gauge;
    _g.gain = _obj.gain_amt;
    _g.loss = _obj.loss_amt;
    _g.miss_chain = _obj.miss_chain;
    _g.no_fail = _obj.no_fail;
    _g.kill_judge = struct_get_fallback(_style, "kill_judge", -1);
    var _run = vs_course_run();
    if (_run != undefined) {
        var _rules = _run.course.gauge;
        _g.hp = _run.hp;
        _g.max_hp = _rules.maxLife;
        _g.model = "course_classic";
        if (!struct_get_fallback(_rules, "classic", false)) {
            _g.model = "course_delta";
            _g.deltas = variable_clone(_rules.deltas);
            _g.soft_multiplier = struct_get_fallback(_rules, "horizon", false) ? 0.5 : 1;
        }
        return _g;
    }
    if (variable_global_exists("is_horizon_course") && global.is_horizon_course) {
        _g.model = "horizon";
        var _loss = global.current_course.gauge_amts;
        _g.deltas = [0, -_loss[0], -_loss[1], -_loss[2], -_loss[3]];
    } else if (_g.name == "HEXIMA") {
        _g.model = "hexima";
        var _spec = variable_instance_exists(_obj, "svc27_hexima")
            ? _obj.svc27_hexima : global.hexima_gauge_specs;
        _g.deltas = [0, 0, -_spec.great, -_spec.good, -_spec.failed];
        _g.heal = _spec.heal;
        _g.heal_ms = [];
        for (var _i = 0; _i < instance_number(obj_noteNHHeal); _i++) {
            var _note = instance_find(obj_noteNHHeal, _i);
            array_push(_g.heal_ms, _note.ms);
        }
        array_sort(_g.heal_ms, true);
    } else if (global.is_apocalypse_course) {
        _g.model = "apocalypse";
        _g.step_loss = global.ac_loss;
    }
    return _g;
}

function replay_gauge_resolve(_m) {
    return _m.settings.gauge;
}

function replay_gauge_validate(_g) {
    if (!is_struct(_g) || _g.version != 1 || !is_string(_g.name) || !replay_uint(_g.index, 255)
        || !replay_number(_g.hp) || !replay_number(_g.max_hp) || _g.max_hp <= 0
        || !replay_number(_g.gain) || !replay_number(_g.loss) || !replay_uint(_g.miss_chain, 200000)
        || (!is_bool(_g.no_fail) && !replay_uint(_g.no_fail, 1))
        || (_g.kill_judge != -1 && !replay_uint(_g.kill_judge, 4))) return "Invalid gauge state.";
    switch (_g.model) {
        case "none":
        case "standard":
        case "course_classic": return "";
        case "apocalypse": return replay_number(_g.step_loss) ? "" : "Invalid Apocalypse loss.";
        case "course_delta":
            if (_g.soft_multiplier != 1 && _g.soft_multiplier != 0.5) return "Invalid course multiplier.";
            break;
        case "horizon": break;
        case "hexima":
            if (!replay_number(_g.heal) || !is_array(_g.heal_ms) || array_length(_g.heal_ms) > 256)
                return "Invalid HEXIMA healing.";
            var _last = 0;
            for (var _i = 0; _i < array_length(_g.heal_ms); _i++) {
                var _ms = _g.heal_ms[_i];
                if (!replay_number(_ms) || _ms < _last) return "Invalid HEXIMA schedule.";
                _last = _ms;
            }
            break;
        default: return "Unsupported gauge model.";
    }
    if (!is_array(_g.deltas) || array_length(_g.deltas) != 5) return "Invalid gauge deltas.";
    for (var _i = 0; _i < 5; _i++) if (!replay_number(_g.deltas[_i])) return "Invalid gauge delta.";
    return "";
}

function replay_gauge_start(_g) {
    var _s = global.replay_run;
    _s.gauge = _g;
    _s.course = _g.model == "course_delta" || _g.model == "course_classic";
    _s.hp = _g.hp;
    _s.depleted = false;
    var _scale = _s.course ? 100 : 1;
    with (o_challengegauge) {
        gauge = _g.hp / _scale;
        max_gauge = _g.max_hp / _scale;
        gain_amt = _g.gain;
        loss_amt = _g.loss;
        miss_chain = _g.miss_chain;
        no_fail = _g.no_fail;
        global.replay_hp_max = max_gauge;
        global.gauge_hp = gauge;
    }
    if (_g.model == "hexima") {
        for (var _i = 0; _i < array_length(_g.heal_ms); _i++) {
            instance_create_depth(115, -999, -360, obj_noteNHHeal, {ms: _g.heal_ms[_i]});
        }
    }
}

// Called on the gauge instance. VSOL stores course HP in hundredths.
function replay_course_hp(_hp) {
    var _s = global.replay_run;
    _s.hp = clamp(_hp, 0, _s.gauge.max_hp);
    _s.depleted = _s.hp == 0;
    gauge = _s.hp / 100;
}

function replay_gauge_judge(_grade, _soft) {
    global.vs_doctor_play.gauge_calls++;
    var _s = global.replay_run;
    var _g = _s.gauge;
    switch (_g.model) {
        case "course_delta":
            replay_course_hp(_s.hp + _g.deltas[_grade] * (_soft ? _g.soft_multiplier : 1));
            return true;
        case "hexima":
            gauge += _grade == 5 ? _g.heal : _g.deltas[_grade];
            return true;
        case "horizon":
            gauge += _g.deltas[_grade];
            return true;
    }
    return false;
}
