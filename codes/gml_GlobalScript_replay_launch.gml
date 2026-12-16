/// 从回放的 meta 定位歌曲与谱面，然后跳进普通 gameplay 房间播放。
/// 回放本身通过 replay_submit_playback 交给播放模块，o_replay_recorder 在 cc 建立后接管。

function replay_difficulty_index(_difficulty) {
    switch (_difficulty) {
        case "OPENING": return 0;
        case "MIDDLE": return 1;
        case "FINALE": return 2;
        case "ENCORE": return 3;
        case "BACKSTAGE": return 3;
        case "PRELUDE": return 4;
    }
    return -1;
}

/// 返回空字符串表示这份回放能在当前游戏里播。
function replay_check_rules(_replay) {
    if (!is_struct(_replay)) {
        return "No replay loaded.";
    }
    var _invalid = replay_validate(_replay);
    if (_invalid != "") return _invalid;
    var _m = _replay.meta;
    if (_m.ruleset != replay_ruleset()) return "This replay requires " + _m.ruleset;
    if (struct_get_fallback(_m.environment, "is_horizon_course", false)
        || struct_get_fallback(_m.environment, "is_apocalypse_course", false)
        || _m.settings.judge.gauge_name == "HEXIMA" || _m.settings.judge.gauge_index == 5
        || _m.settings.judge.gauge_index == 10) return "Unsupported course or HEXIMA gauge.";
    var _song = _replay.meta.song;
    if (replay_difficulty_index(_song.difficulty) < 0) {
        return "Unknown difficulty: " + string(_song.difficulty);
    }
    if (vs_course_active() || vs_tournament_wp_active() || vs_lobby_has_code())
        return "Leave the course or lobby before playing a replay.";
    return "";
}

function replay_resolve_local(_m) {
    var _why = "Song is not installed: " + _m.song.chart_id;
    for (var _i = 0; _i < array_length(global.song_list); _i++) {
        var _entry = global.song_list[_i];
        if (!is_struct(_entry) || _entry.chart_id != _m.song.chart_id) continue;
        _why = replay_check_chart(_m, _entry);
        if (_why == "") return {song: _entry, error: ""};
    }
    return {song: undefined, error: _why};
}

function replay_launch(_replay, _options = undefined, _live = undefined) {
    if (!variable_global_exists("replay_room")) {
        global.replay_last_error = "Replay room was not created (mod_init did not run).";
        return false;
    }

    global.replay_last_error = replay_check_rules(_replay);
    if (global.replay_last_error != "") return false;
    if (vs_live_session() != _live || replay_in_session() || replay_play_active()) {
        global.replay_last_error = "Another session is active.";
        return false;
    }
    var _song = _replay.meta.song;
    var _entry;
    if (is_struct(_live)) {
        if (_live.origin != "replay" || _live.phase != "ready" || _live.cid != _song.chart_id
            || _live.diff != _song.difficulty || _live.sid != _replay.meta.download_play.id
            || _live.revision != _replay.meta.download_play.revision) {
            global.replay_last_error = "Download Play revision mismatch.";
            return false;
        }
        _entry = _live.song;
        global.replay_last_error = replay_check_chart(_replay.meta, _entry, _live);
    } else {
        var _resolved = replay_resolve_local(_replay.meta);
        _entry = _resolved.song;
        global.replay_last_error = _resolved.error;
    }
    if (global.replay_last_error != "") return false;
    var _difficulty = replay_difficulty_index(_song.difficulty);

    if (global.transition_occuring || instance_exists(o_transitionsong)) {
        global.replay_last_error = "Another transition is active. Try again.";
        return false;
    }

    var _launch = {
        song: _entry,
        clear_room: global.replay_room,
        fail_room: global.replay_room,
        quit_room: global.replay_room
    };
    if (is_struct(_options)) {
        if (struct_exists(_options, "clear_room")) _launch.clear_room = _options.clear_room;
        if (struct_exists(_options, "fail_room")) _launch.fail_room = _options.fail_room;
        if (struct_exists(_options, "quit_room")) _launch.quit_room = _options.quit_room;
        if (struct_exists(_options, "results_room")) _launch.results_room = _options.results_room;
    }
    if (_song.difficulty == "BACKSTAGE") {
        _launch.force_chart = "BACKSTAGE";
    }
    replay_context_enter(_replay.meta);
    _launch.decrypt_style = global.decrypt_mode;
    _launch.skip_results = true;
    _launch.actually_skip_results = true;
    try {
        if (is_struct(_live)) {
            if (!vs_live_start(_live, _launch)) {
                replay_context_exit();
                global.replay_last_error = "Could not start Download Play.";
                return false;
            }
        } else start_song(_entry.song_id, _difficulty, _launch);
    } catch (_err) {
        replay_context_exit();
        global.replay_last_error = "Song setup failed: " + string(_err);
        return false;
    }
    if (!instance_exists(o_transitionsong)) {
        replay_context_exit();
        global.replay_last_error = "No song transition: " + string(_song.chart_id)
            + " (ID " + string(_entry.song_id) + ")";
        return false;
    }

    // The intro creates gameplay later. Only arm playback after it accepts the song.
    replay_arm_playback(_replay, _options);
    return true;
}
