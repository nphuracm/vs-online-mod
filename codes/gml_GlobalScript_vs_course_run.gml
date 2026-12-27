// Ruleset 1. Fixed-point HP (hundredths); judgment codes follow handle_judgement.
function vs_course_rules(_maxLife, _startLife, _recovery, _deltas)
{
    return { maxLife: _maxLife, startLife: _startLife, recovery: _recovery, deltas: _deltas };
}

function vs_course_is_number(_value)
{
    return is_real(_value) || is_int32(_value) || is_int64(_value);
}

function vs_course_run()
{
    // GML stores named global functions on global as well. The session
    // must not use the same name as vs_course_active().
    if (!variable_global_exists("vs_course_session")) return undefined;
    var session = global.vs_course_session;
    return is_struct(session) ? session : undefined;
}

function vs_course_active()
{
    return vs_course_run() != undefined;
}

function vs_course_song()
{
    var run = vs_course_run();
    return run.prepared[run.ordinal].song;
}

function vs_course_stock_row(_cid)
{
    for (var n = 0; n < array_length(global.song_list); n++)
    {
        var entry = global.song_list[n];
        if (vs_stock_row(entry) && entry.chart_id == _cid) return entry;
    }
    return undefined;
}

function vs_course_community_row(_cid)
{
    for (var n = 0; n < array_length(global.song_list); n++)
    {
        var entry = global.song_list[n];
        if (is_struct(entry) && entry.chart_id == _cid && !vs_stock_row(entry)) return entry;
    }
    return undefined;
}

function vs_course_stage()
{
    var run = vs_course_run();
    return run == undefined ? undefined : run.prepared[run.ordinal];
}

function vs_course_path_hash(_pin, _path)
{
    return _path != "" && vs_stock_file_sha256(_path) == _pin.sha256;
}

function vs_course_reset()
{
    var run = vs_course_run();
    if (run == undefined) return;
    if (!run.terminal && run.attempt != undefined) vs_evidence_course_ready(run.attempt, true);
    global.course_mode = false;
    global.current_course = undefined;
    global.current_course_index = 0;
    global.current_course_state = 0;
    global.current_course_health = 0;
    global.current_course_score = 0;
    global.current_course_results = [];
    global.is_horizon_course = false;
    global.is_apocalypse_course = false;
    global.decrypt_mode = run.oldDecrypt;
    vs_csm_play_log("course reset restore=" + vs_live_gauge_name(global.decrypt_mode));
    global.op_autoplay = run.oldAutoplay;
    global.soundscan_challenge = run.oldChallenge;
    global.soundscan_arcade_vice_level = run.oldVice;
    global.room_after_song = run.oldRoute;
    global.disable_pause = run.oldDisablePause;
    global.vs_stock_play = undefined;
    global.vs_collision_play = undefined;
    global.currentSongInfo = undefined;
    global.started_song = false;
    global.failed = false;
    global.paused = false;
    global.vs_course_session = undefined;
}

function vs_course_return(_message)
{
    var saved = global.vs_course_screen;
    var run = vs_course_run();
    saved.notice = _message;
    if (run.terminal && run.attempt != undefined)
    {
        saved.lastBoard = { id: run.course.id, revisionId: run.course.revisionId,
            server: run.attempt.server, player: run.attempt.player };
    }
    audio_stop_all();
    // Reset on arrival: draw and cleanup events in the departing room still
    // need access to the song and stock course compatibility state.
    room_goto(vs_course_run().returnRoom);
}

function vs_course_start(_course, _prepared, _attempt = undefined)
{
    if (!variable_global_exists("vs_course_room") || array_length(_prepared) == 0 ||
        array_length(_prepared) != array_length(_course.stages) || global.multiplayerLobby)
        return false;
    if (_attempt != undefined) vs_online_score_log("Course: start attempt=" + string(_attempt.id) + " stages=" + string(array_length(_prepared)));
    vs_csm_play_log("course start gauge=" + vs_live_gauge_name(global.decrypt_mode)
        + " courseHealth=" + vs_live_course_health_label());
    global.vs_course_session = {
        returnRoom: global.vs_course_room, gameplayRoom: undefined, launchRoom: undefined,
        course: _course, prepared: _prepared, ordinal: 0, hp: _course.gauge.startLife,
        failure: 0, terminal: false, bad: false, records: [], current: undefined, total: 0,
        attempt: _attempt, restarting: false,
        oldDecrypt: vs_live_gauge_is_course(global.decrypt_mode) ? vs_live_profile_gauge() : global.decrypt_mode,
        oldAutoplay: global.op_autoplay,
        oldChallenge: variable_global_exists("soundscan_challenge") ? global.soundscan_challenge : undefined,
        oldVice: global.soundscan_arcade_vice_level,
        oldRoute: variable_global_exists("room_after_song") ? global.room_after_song : undefined,
        oldDisablePause: variable_global_exists("disable_pause") && global.disable_pause
    };
    return vs_course_launch_stage();
}

function vs_course_audio_matches(_pin, _sound)
{
    var name = struct_get_fallback(_pin, "audioAsset", "");
    return name == "" || asset_get_index(name) == _sound;
}

function vs_course_launch_stage()
{
    var run = vs_course_run();
    var stage = run.prepared[run.ordinal];
    vs_online_score_log("Course: launch stage=" + string(run.ordinal + 1));
    var pin = stage.pin;
    var row = stage.community ? vs_course_community_row(pin.cid) : vs_course_stock_row(pin.cid);
    var path = stage.community ? vs_online_song_load_dir(row) : vs_csm_official_vsb_path(pin.cid, pin.difficulty);
    if (row == undefined || path != stage.path || !vs_course_verify_stage(stage) ||
        !vs_csm_asset_ok_audio(stage.audio) || !vs_course_audio_matches(pin, stage.audio) ||
        song_get_info(row, "audio_id", pin.slot) != stage.audio)
    {
        vs_course_return("Chart changed: " + stage.name);
        return false;
    }
    stage.song = row;
    run.current = { events: [], count: 0, weight: 0, expected: 0, points: 0 };
    global.course_mode = true;
    global.current_course = { name: run.course.title, songs: run.course.stages };
    global.current_course_index = run.ordinal;
    // The stock HUD adds the live stage score to this completed-stage total.
    global.current_course_score = run.total;
    global.current_course_health = run.hp / 100;
    global.current_course_state = 0;
    global.is_horizon_course = false;
    global.is_apocalypse_course = false;
    global.op_autoplay = false;
    global.soundscan_challenge = undefined;
    global.soundscan_arcade_vice_level = 0;
    global.disable_pause = false;
    if (run.ordinal == 0) global.current_course_results = [];
    var style = variable_clone(global.decrypt_styles[5]);
    style.bossfx = false;
    var dest = run.returnRoom;
    // A restart plays the intro in the previous stage's room.
    run.launchRoom = room;
    // Stock gimmicks can require objects and layers from their own rooms.
    start_song(row.song_id, stage.pin.slot, {
        song: row, course: true, decrypt_style: style, skip_fc_indicator: true,
        gameplay_room: stage.community ? scene_gameplay : undefined,
        clear_room: dest, fail_room: dest, quit_room: dest
    });
    // The song intro reads the resolved gameplay room from global.nr.
    run.gameplayRoom = global.nr;
    return true;
}

function vs_course_local_chart_file(_stage)
{
    if (!_stage.community) return _stage.path;
    var diff = _stage.pin.difficulty;
    var chart = vs_csm_pick_diff_file(_stage.path, diff);
    return chart != undefined && string_upper(chart.diff) == diff ? chart.path : "";
}

// Called by LoadSong, immediately before reading the actual playback file.
function vs_course_verify_stage(_stage)
{
    if (struct_get_fallback(_stage.pin, "localChart", false))
    {
        var path = vs_course_local_chart_file(_stage);
        return path != "" && path == _stage.chartFile && vs_stock_file_sha256(path) == _stage.chartHash;
    }
    return _stage.community ? vs_local_manifest_matches(_stage.path, _stage.pin.files) : vs_course_path_hash(_stage.pin, _stage.path);
}

function vs_course_check_loader(_stage, _cid, _diff)
{
    if (_stage.pin.cid == _cid && _stage.pin.difficulty == _diff && vs_course_verify_stage(_stage)) return true;
    vs_course_return("Could not load " + _stage.name);
    return false;
}

function vs_course_stage_loaded(_n)
{
    var run = vs_course_run();
    var expected = struct_get_fallback(vs_course_stage().pin, "expected", _n);
    if (_n <= 0 || _n > 50000 || _n != floor(_n) || _n != expected)
    {
        var pin = vs_course_stage().pin;
        vs_csm_play_log("course judgment mismatch stage=" + string(run.ordinal + 1)
            + " chart=" + pin.cid + " diff=" + pin.difficulty
            + " loaded=" + string(_n) + " expected=" + string(expected));
        vs_course_return("Stage " + string(run.ordinal + 1) + ": loaded " + string(_n)
            + " judgments, expected " + string(expected));
        return false;
    }
    run.current.expected = _n;
    return true;
}

// False skips the stock counters and their side effects for events after zero HP.
function vs_course_judge(_code, _soft = false)
{
    var run = vs_course_run();
    if (run == undefined) return true;
    if (run.failure > 0 || run.terminal || run.bad || array_length(run.records) > run.ordinal) return false;
    if (run.attempt != undefined && global.op_autoplay) { run.bad = true; return false; }
    var stage = run.current;
    if (_code < 0 || _code > 4 || _code != floor(_code) || stage.count >= stage.expected)
    {
        run.bad = true;
        return false;
    }
    var weights = [101, 100, 75, 50, 0];
    array_push(stage.events, _code);
    stage.count++;
    stage.weight += weights[_code];
    var rules = run.course.gauge;
    if (!struct_get_fallback(rules, "classic", false))
    {
        var delta = rules.deltas[_code];
        if (_soft && struct_get_fallback(rules, "horizon", false)) delta *= 0.5;
        vs_course_update_hp(run, run.hp + delta);
    }
    return true;
}

function vs_course_update_hp(_run, _hp)
{
    _run.hp = clamp(_hp, 0, _run.course.gauge.maxLife);
    if (_run.hp == 0)
    {
        _run.failure = _run.ordinal + 1;
        vs_course_finish_stage();
    }
}

function vs_course_finish_stage()
{
    var run = vs_course_run();
    var stage = run.current;
    if (array_length(run.records) > run.ordinal) return true;
    if (run.bad || stage.expected <= 0 || stage.count == 0 ||
        (run.failure == 0 && stage.count != stage.expected))
    {
        vs_course_return("Run aborted: chart judgments did not match");
        return false;
    }
    if (run.attempt != undefined) {
        var _integrity = vs_integrity_current();
        if (!is_struct(_integrity) || _integrity.manifest.digest != run.prepared[run.ordinal].pin.gameplayDigest)
        {
            vs_online_score_log("Course: integrity rejected attempt=" + string(run.attempt.id) + " stage=" + string(run.ordinal + 1) + " missing=" + string(!is_struct(_integrity)));
            vs_course_return("Invalid resources or Gimmick Offset");
            return false;
        }
        stage.gameplayDigest = _integrity.manifest.digest;
        stage.gimmickOffsetMs = _integrity.offset;
    }
    stage.points = 10000 * stage.weight / stage.expected;
    stage.hp = run.hp;
    array_push(run.records, stage);
    vs_online_score_log("Course: recorded stage=" + string(run.ordinal + 1) + " judgments=" + string(stage.count));
    run.total += stage.points;
    if (run.failure > 0 || run.ordinal + 1 == array_length(run.prepared))
    {
        run.terminal = true;
        run.points = floor(run.total + 0.5);
        global.current_course_state = run.failure > 0 ? 1 : 2;
        if (run.attempt != undefined)
        {
            run.submission = vs_course_queue_result(run) ? "Submission pending" : "Could not save the result locally";
            vs_online_score_log("Course: outbox attempt=" + string(run.attempt.id) + " " + run.submission);
            return true;
        }
        var key = run.course.revisionId;
        var best = struct_get_fallback(global.vs_course_screen.practiceBests, key, undefined);
        var rank = run.failure == 0 ? array_length(run.prepared) + 1 : run.failure;
        if (best == undefined || rank > best.rank || (rank == best.rank && run.points > best.points))
            variable_struct_set(global.vs_course_screen.practiceBests, key, { rank: rank, failureStage: run.failure, points: run.points });
    }
    return true;
}

function vs_course_result_action(_confirm, _back)
{
    var run = vs_course_run();
    if (_back || run.terminal)
    {
        var outcome = "Course abandoned";
        if (run.terminal) outcome = vs_course_outcome(run.failure, array_length(run.prepared)) + " | " + string(run.points);
        if (run.attempt != undefined && run.terminal) outcome = run.submission;
        vs_course_return(outcome);
    }
    else if (_confirm)
    {
        run.ordinal++;
        run.hp = min(run.course.gauge.maxLife, run.hp + run.course.gauge.recovery);
        vs_course_launch_stage();
    }
}

function vs_course_retry()
{
    var run = vs_course_run();
    if (run == undefined) return false;
    if (run.failure > 0 || run.terminal || global.transition_occuring) return true;
    if (run.attempt != undefined)
    {
        if (!run.restarting) vs_course_restart_ranked(run);
        return true;
    }
    var course = run.course;
    var prepared = run.prepared;
    vs_course_reset();
    vs_course_start(course, prepared);
    global.paused = true;
    return true;
}

function vs_course_guard_run()
{
    var run = vs_course_run();
    if (run == undefined) return;
    if (room == run.gameplayRoom)
        run.launchRoom = undefined;
    else if (room != run.returnRoom && room != run.launchRoom && room != scene_results_2023)
        vs_course_reset();
}

function vs_course_outcome(_failure, _length)
{
    return _failure == 0 ? "Clear" : "Failed at " + string(_failure) + "/" + string(_length);
}
