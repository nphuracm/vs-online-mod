function replay_in_session() {
    return variable_global_exists("replay_context_saved") && is_struct(global.replay_context_saved);
}

function replay_play_active() {
    return variable_global_exists("replay_play_replay") && is_struct(global.replay_play_replay);
}

function replay_play_start(_r, _policy) {
    global.vs_doctor_play = {
        steps:0, active_us:0, schedules:0, gauge_calls:0,
        results_created:false, results_steps:0, ended:false
    };
    global.replay_play_replay = _r;
    global.replay_slots = 0;
    global.replay_lanes = 0;
    global.replay_subject = undefined;
    global.replay_report = undefined;
    global.replay_results_pending = undefined;
    global.replay_run = {
        file_playback: struct_exists(_r, "source_filename"), fatal: false,
        fingerprint: replay_chart_fingerprint(),
        audit_path: "", audit_failed: false, pending: [], discrepancies: 0,
        pause_start_us: -1, pause_count: 0, pause_total_us: 0,
        cursor: 0, judged: 0, decision: 0, clock_us: 0, speed: 1,
        waiting: false, restart: false, failed: false, finished: false, error: undefined,
        catchup_us: min(_policy.start_us, _r.at(_r.frames - 1, 0)), resume_us: _policy.resume_us
    };
    var _m = _r.meta;
    var _j = _m.settings.judge;
    var _g = replay_gauge_resolve(_m);
    var _s = global.replay_run;
    if (!is_struct(global.replay_context_saved))
        replay_diverge("saved context", true, false, true);
    if (_m.chart_fingerprint != _s.fingerprint)
        replay_diverge("chart fingerprint", _m.chart_fingerprint, _s.fingerprint, true);
    if (_m.song.note_count != global.notecount)
        replay_diverge("note count", _m.song.note_count, global.notecount, true);
    var _has_gauge = instance_exists(o_challengegauge);
    if ((_g.model != "none") != _has_gauge)
        replay_diverge("gauge active", _g.model != "none", _has_gauge, true);
    if (!_s.file_playback && is_struct(_s.error)) return;
    for (var _i = 0; _i < 7; _i++) {
        if (_m.mapping[_i] != cc.lanes[_i].input) replay_diverge("lane mapping", [_i, _m.mapping[_i]], [_i, cc.lanes[_i].input]);
    }
    for (var _k = 0; _k < 5; _k++) cc.timings[_k] = _j.timings[_k];
    replay_gauge_start(_g);
}

function replay_play_set_speed(_speed) {
    if (replay_play_active()) global.replay_run.speed = clamp(_speed, 0.25, 2);
}

function replay_restart() {
    if (replay_play_active()) {
        global.replay_run.restart = true;
        replay_arm_playback(global.replay_play_replay, global.replay_api_playback_policy);
        replay_apply_offsets(global.replay_play_replay.meta);
    } else {
        global.replay_restart_pending = true;
    }
}

function replay_play_stop(_restart = false) {
    if (!replay_play_active()) return;
    var _s = global.replay_run;
    if (!is_struct(global.replay_report)) {
        global.replay_report = {status: "interrupted", frame: _s.cursor, error: _s.error};
    }
    if (global.replay_report.status == "interrupted") replay_audit_end(_s, _restart);
    global.replay_executing = false;
    global.replay_silent = false;
    global.replay_play_replay = undefined;
    global.replay_run = undefined;
    if (!_restart) replay_context_exit();
}

function replay_play_finish() {
    var _s = global.replay_run;
    var _r = global.replay_play_replay;
    _s.finished = true;
    var _expected = _r.meta.result;
    var _actual = replay_result(_s.failed ? "failed" : "clear", _s.cursor);
    if (_s.judged != array_length(_r.ledger) || _s.decision != array_length(_r.decisions)) {
        replay_diverge("unconsumed observations", array_length(_r.ledger), _s.judged);
    }
    var _keys = struct_get_names(_actual);
    for (var _i = 0; _i < array_length(_keys); _i++) {
        var _key = _keys[_i];
        var _recorded = variable_struct_get(_expected, _key);
        var _simulated = variable_struct_get(_actual, _key);
        if (_recorded != _simulated) replay_diverge(_key, _recorded, _simulated);
    }
    var _status = is_struct(_s.error) ? "diverged" : "consistent";
    global.replay_report = {status: _status, frame: _s.cursor, error: _s.error, result: _actual, recorded: _expected};
    if (!_s.file_playback) replay_toast("Replay " + _status + " at frame " + string(_s.cursor));
    show_debug_message("Replay report: " + json_stringify(global.replay_report));
    audio_stop_sound(global.loadaudio);
    if (_s.file_playback) {
        replay_audit_end(_s, false);
        global.replay_results_pending = replay_results_snapshot(_r, _s);
        // cc's song-end branch owns the transition, including the skip preference.
        can_pause = false;
        global.actually_skip_results = false;
        global.results_room = scene_results_2023;
    } else room_goto(global.room_after_song.clear);
}

/// Runs in cc. The normal dispatch is gated; nested dispatch keeps each event's self.
function replay_execute(_r, _s) {
    var _i = _s.cursor;
    currentms = _r.at(_i, 1);
    song_speed = _r.at(_i, 3);
    global.op_timing_offset = _r.at(_i, 4);
    global.replay_slots = _r.at(_i, 5);
    global.replay_lanes = _r.at(_i, 6);
    var _order = _r.at(_i, 8);
    cpos = currentms / 1000;
    timediff = cpos - ppos;
    ppos = cpos;
    global.replay_executing = true;
    while (_order > 0) {
        switch (_order mod 10) {
            case 1: with (obj_note_rendering) event_perform(ev_step, ev_step_normal); break;
            case 2: with (obj_pressed_holds) event_perform(ev_step, ev_step_normal); break;
            case 3: with (o_challengegauge) event_perform(ev_step, ev_step_normal); break;
            case 4: with (obj_noteNHHeal) event_perform(ev_step, ev_step_normal); break;
        }
        _order = _order div 10;
    }
    event_perform(ev_step, ev_step_end);
    with (o_challengegauge) event_perform(ev_step, ev_step_end);
    global.replay_executing = false;
    // Retire only overdue entries. Future frames must keep their original observations.
    while (_s.judged < array_length(_r.ledger) && _r.ledger[_s.judged][0] <= _i) {
        replay_diverge("missing judgement", _r.ledger[_s.judged], undefined);
        if (!_s.file_playback) break;
        _s.judged++;
    }
    while (_s.decision < array_length(_r.decisions) && _r.decisions[_s.decision][0] <= _i) {
        replay_diverge("unused decision", _r.decisions[_s.decision], undefined);
        if (!_s.file_playback) break;
        _s.decision++;
    }
    _s.cursor++;
}

function replay_present_audio(_stopped, _speed) {
    if (vs_live_use_gamemaker_audio()) {
        if (_stopped || cpos < 0) {
            audio_pause_sound(playback);
            return;
        }
        if (abs(audio_sound_get_track_position(playback) - cpos) > 0.05) audio_sound_set_track_position(playback, cpos);
        audio_sound_pitch(playback, _speed);
        audio_resume_sound(playback);
    } else {
        precise_audio_set_speed(_stopped ? 0 : _speed);
        if (abs(precise_audio_get_time() - cpos) > 0.05) precise_audio_set_time(cpos);
    }
}

function replay_schedule(_delta) {
    global.vs_doctor_play.schedules++;
    var _s = global.replay_run;
    var _r = global.replay_play_replay;
    if (_s.finished) return;
    if (_r.cancelled) {
        _s.finished = true;
        audio_stop_sound(global.loadaudio);
        room_goto(global.room_after_song.quit);
        return;
    }
    var _before = currentms;
    var _end = _r.at(_r.frames - 1, 0);
    if (_s.waiting && (_r.sealed || _end > _s.clock_us && _end - _s.clock_us >= _s.resume_us)) _s.waiting = false;
    if (!_s.waiting) _s.clock_us = max(_s.catchup_us, _s.clock_us + _delta * _s.speed);
    if (!_r.sealed && _s.clock_us > _end) {
        _s.clock_us = _end;
        _s.waiting = true;
    }
    var _budget = 512;
    while (_s.cursor < _r.frames && _budget > 0 && (_s.file_playback || !is_struct(_s.error))) {
        var _us = _r.at(_s.cursor, 0);
        if (_us > _s.clock_us) break;
        global.replay_silent = _us < _s.catchup_us || _us + 100000 < _s.clock_us;
        try {
            replay_execute(_r, _s);
        } catch (_err) {
            global.replay_executing = false;
            _s.fatal = true;
            replay_diverge("execution error", undefined, string(_err));
            break;
        }
        // Count recorded edges, even when one draw spans a complete pause.
        var _paused = (_r.at(_s.cursor - 1, 7) & 1) != 0;
        if (_paused && _s.pause_start_us < 0) {
            _s.pause_start_us = _us;
            _s.pause_count++;
        } else if (!_paused && _s.pause_start_us >= 0) {
            _s.pause_total_us += _us - _s.pause_start_us;
            _s.pause_start_us = -1;
        }
        _budget--;
    }
    global.replay_silent = false;
    if (_s.fatal && _s.file_playback) {
        _s.finished = true;
        global.replay_report = {status: "interrupted", frame: _s.cursor, error: _s.error};
        replay_toast("Replay stopped: execution error at frame " + string(_s.cursor));
        audio_stop_sound(global.loadaudio);
        room_goto(global.room_after_song.quit);
        return;
    }
    if ((!_s.file_playback && is_struct(_s.error)) || (_r.sealed && _s.cursor == _r.frames)) {
        replay_play_finish();
        return;
    }
    timediff = (currentms - _before) / 1000;
    delta_ms = _delta / 1000;
    delta_s = delta_ms / 1000;
    currentbeataccurate = array_length(bpmlist) == 0 ? cpos / bps : BeatFromBPMListAndTime(bpmlist, cpos, chartoffset);
    replay_present_audio(_s.waiting || _s.pause_start_us >= 0 || _budget == 0, song_speed * _s.speed);
}

/// Detach the recorded outcome before cc and Download Play release the run.
function replay_results_snapshot(_r, _s) {
    var _m = _r.meta;
    var _pause_us = _s.pause_total_us;
    if (_s.pause_start_us >= 0) _pause_us += _r.at(_r.frames - 1, 0) - _s.pause_start_us;
    var _early = [0, 0, 0, 0];
    var _timing = new RunningStandardDeviation();
    for (var _i = 0; _i < array_length(_r.ledger); _i++) {
        var _h = _r.ledger[_i];
        if (_h[7] >= 1 && _h[7] <= 3 && _h[8]) _early[_h[7]]++;
        // Only tap and bumper heads have a meaningful hit offset.
        if (_h[4] == 0 && (_h[3] == 0 || _h[3] == 7) && _h[7] != 4) _timing.push(_h[6]);
    }
    return {
        pause_count: _s.pause_count, pause_us: _pause_us,
        song: _m.song, player: _m.player, result: _m.result, early: _early, timing: _timing,
        gauge_name: _s.gauge.name, gauge_active: _s.gauge.model != "none",
        gauge_max: _s.gauge.max_hp / (_s.course ? 100 : 1), rate: _m.settings.rate,
        diverged: is_struct(_s.error), audit_failed: _s.audit_failed,
        difficulty: global.songdifficulty, cover: global.loadjacket,
        destination: _m.result.completed ? global.room_after_song.clear : global.room_after_song.fail
    };
}

/// Called in o_2023results before any stock record, unlock, reward or upload code.
function replay_results_create(_lead) {
    if (variable_global_exists("vs_doctor_play")) global.vs_doctor_play.results_created = true;
    var _v = replay_view;
    var _r = _v.result;
    enabled = true;
    showing_song_results = true;
    song_name = _v.song.title;
    artist = string(struct_get_fallback(_v.song, "artist", ""));
    jacket = sprite_exists(_v.cover) ? _v.cover : song_generic;
    diff_name = _v.song.difficulty;
    diff_value = _v.difficulty;
    acc_score = _r.acc_score;
    displayed_acc_score = acc_score / 2;
    gnum = min(12, get_score_grade(acc_score));
    ex_score = _r.ex_score;
    ex_grade = get_ex_grade_string(ex_score / max(1, _r.max_ex_score));
    max_combo = _r.max_combo;
    count_acrit = _r.acrit;
    count_miss = _r.miss;
    count_early_crit = _v.early[1];
    count_early_great = _v.early[2];
    count_early_good = _v.early[3];
    count_late_crit = _r.crit - count_early_crit;
    count_late_great = _r.great - count_early_great;
    count_late_good = _r.good - count_early_good;
    gauge_name = _v.gauge_name;
    gauge_gauge = _v.gauge_active && _r.gauge >= 0;
    gauge_max_hp = _v.gauge_max;
    gauge_hp = clamp(_r.gauge, 0, gauge_max_hp);
    TweenFire(self, EaseOutQuint, 0, true, 0, _lead, "displayed_acc_score>", acc_score);
    instance_create_depth(112, 49, -999, obj_resultsJudges);
    instance_create_depth(227, 128, 1, o_2023res_scorewindow);
    instance_create_depth(4, 4, 1, o_2023res_playerwindow);
    instance_create_depth(4, 49, 1, o_2023res_songwindow);
    instance_create_depth(112, 128, 1, o_2023res_advancedwindow);
    instance_create_depth(227, 49, 1, o_2023res_earningwindow);
}

function replay_results_step() {
    if (variable_global_exists("vs_doctor_play")) global.vs_doctor_play.results_steps++;
    if (enabled && (input_check_pressed(4) || input_check_pressed(5))) {
        enabled = false;
        call_cancel(music_callback);
        audio_stop_all();
        room_goto(replay_view.destination);
    }
}

function replay_results_player(_v) {
    var _p = _v.player;
    var _title = undefined;
    var _label = struct_get_fallback(_p, "title_text", "");
    if (struct_exists(_p, "title_id")) {
        _title = variable_struct_get(global.profile_titles_map, _p.title_id);
    } else if (variable_global_exists("user_titles") && is_array(global.user_titles)
        && replay_uint(struct_get_fallback(_p, "title", -1), array_length(global.user_titles) - 1)) {
        _label = global.user_titles[_p.title];
    }
    draw_set_default();
    draw_set_font(global.default_font);
    draw_set_halign(fa_center);
    draw_sprite(is_struct(_title) ? _title.sprite : title_basic, 0, x + 72, y + 3);
    var _rated = struct_exists(_p, "rating") && _p.rating >= 0 && _p.rating < 99000;
    if (_rated) {
        var _rating = get_rating_class_info(_p.rating);
        draw_sprite_stretched(sp_rate1225_star, _rating.font_number * 6 + 5, x + 265, y + 2, 45, 13);
    }
    if (struct_exists(_p, "class_index") && _p.class_index < sprite_get_number(sp_classes))
        draw_sprite(sp_classes, _p.class_index, x + 218, y);
    draw_self();
    if (!is_struct(_title) || _title.draw_name)
        draw_profile_title_name(x + 145, y + 9, truncate_string(_label, 140));
    draw_set_font(global.default_font);
    draw_set_halign(fa_center);
    draw_text_o(x + 36, y + 5, truncate_string(_p.name == "" ? "Unknown" : _p.name, 68));
    draw_text_o(x + 156, y + 19, truncate_string(_v.song.title, 304));
    draw_text_o(x + 156, y + 29, truncate_string(o_2023results.artist, 304));
    if (_rated) {
        draw_set_font(global.rate_fonts[_rating.font_number]);
        draw_set_halign(fa_right);
        draw_text_o(x + 310, y + 6, string_format(_p.rating / 1000, 2, 3));
        draw_sprite(sp_rate1225_star, _rating.star_img, x + 267, y + 5);
    } else {
        draw_text_o(x + 287, y + 5, "--.---");
    }
    draw_set_default();
}

/// Keep the native frame and gauge. Stretch an undecorated strip of the
/// earnings sprite across the baked-in heading, currency icons and divider.
function replay_results_status(_v) {
    draw_sprite_part_ext(sprite_index, 0, 5, 1, 1, 35, x + 3, y + 1, 83, 1, c_white, 1);
    draw_set_halign(fa_center);
    draw_text_outlined(x + 44, y + 6, "REPLAY", c_white, #FF6A00);
    if (instance_exists(o_2023res_advancedwindow) && o_2023res_advancedwindow.show_advanced) {
        draw_set_color(c_white);
        draw_text_o(x + 44, y + 15, "Pauses: " + string(_v.pause_count));
        draw_text_o(x + 44, y + 26, string_format(_v.pause_us / 1000000, 1, 2) + "s");
    } else {
        draw_set_color(_v.diverged ? #FF6060 : #7FFF8E);
        draw_text_o(x + 44, y + 15, _v.diverged ? "DIVERGED" : "CONSISTENT");
        draw_set_color(c_white);
        draw_text_o(x + 44, y + 26, _v.audit_failed ? "Log failed" : "Rate  " + string(_v.rate) + "x");
    }
    draw_set_default();
}

function replay_results_extra(_v) {
    draw_set_default();
    draw_self();
    draw_set_font(global.default_font);
    var _t = _v.timing;
    var _labels = ["Early", "Late", "Hit mean", "Hit SD"];
    var _values = [string(_v.result.early), string(_v.result.late),
        _t.mean.count ? string_format(_t.mean.value, 1, 2) + "ms" : "-",
        _t.mean.count ? string_format(_t.value, 1, 2) + "ms" : "-"];
    for (var _i = 0; _i < 4; _i++) {
        draw_set_halign(fa_left);
        draw_text_o(x + 5, y + 5 + 10 * _i, _labels[_i]);
        draw_set_halign(fa_right);
        draw_text_o(x + 107, y + 5 + 10 * _i, _values[_i]);
    }
    draw_set_default();
}
