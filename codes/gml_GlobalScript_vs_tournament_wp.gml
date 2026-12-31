// Private Tournament Worldcross bridge. The match socket carries JSON snapshots
// and best-effort realtime judgment updates; it does not use the lobby relay.
function vs_tournament_wp_state()
{
    if (!variable_global_exists("vs_tournament_wp_room") || !is_struct(global.vs_tournament_wp_room))
        global.vs_tournament_wp_room = { active: false, match: undefined, localPlayerId: "", countdown: -1,
            countdownUntil: 0, countdownLast: -1, countdownLimit: 3, pendingReady: false, statusText: "" };
    return global.vs_tournament_wp_room;
}

function vs_tournament_wp_active()
{
    return struct_get_fallback(vs_tournament_wp_state(), "active", false);
}

function vs_tournament_wp_scoreboard_reset(_match)
{
    if (!instance_exists(o_st_handle) || !is_struct(_match)) return;
    var seats = struct_get_fallback(_match, "seats", []);
    var members = [];
    for (var i = 0; i < array_length(seats); i++)
    {
        var seat = seats[i];
        var playerId = string(struct_get_fallback(seat, "playerId", ""));
        var member = vs_lobby_build_member({
            playerId: playerId,
            name: string(struct_get_fallback(seat, "name", "")),
            host: playerId == string(struct_get_fallback(_match, "organizerId", "")),
            order: i,
            rate: struct_get_fallback(seat, "rate", 0),
            class: struct_get_fallback(seat, "class", 0),
            connected: struct_get_fallback(seat, "connected", false)
        });
        member.steamID = playerId;
        member.ready = 0;
        member.is_winner = false;
        vs_member_set_score(member, 0);
        vs_member_set_flag(member, 1);
        member.scoreLoss = 0;
        member.judgements = { acrit: 0, crit: 0, great: 0, good: 0, miss: 0 };
        array_push(members, member);
    }
    o_st_handle.lobbyMembers = members;
    o_st_handle.currentMember = vs_lobby_find_member(vs_online_player_id());
}

function vs_tournament_wp_leaderboard_value(_member)
{
    if (vs_tournament_wp_active()) return struct_get_fallback(_member, "scoreLoss", 0);
    return vs_member_get_score(_member);
}

function vs_tournament_wp_leaderboard_delta(_member, _current)
{
    if (vs_tournament_wp_active())
        return struct_get_fallback(_current, "scoreLoss", 0) - struct_get_fallback(_member, "scoreLoss", 0);
    return vs_member_get_score(_member) - (vs_online_is_custom() ? global.currentscore : vs_member_get_score(_current));
}

function vs_tournament_wp_scoreboard_compare(_a, _b)
{
    if (vs_tournament_wp_active())
    {
        var lossDiff = struct_get_fallback(_b, "scoreLoss", 0) - struct_get_fallback(_a, "scoreLoss", 0);
        if (lossDiff != 0) return sign(lossDiff);
    }
    else
    {
        var scoreDiff = vs_member_get_score(_a) - vs_member_get_score(_b);
        if (scoreDiff != 0) return sign(scoreDiff);
    }
    var orderDiff = struct_get_fallback(_b, "order", 0) - struct_get_fallback(_a, "order", 0);
    if (orderDiff != 0) return orderDiff;
    return string_compare(string(struct_get_fallback(_b, "id", "")), string(struct_get_fallback(_a, "id", "")));
}

function vs_tournament_wp_score_loss(_crit, _great, _good, _miss)
{
    if (!variable_global_exists("notevalue")) return 0;
    return ((_crit * 0.01) + (_great * 0.26) + (_good * 0.51) + (_miss * 1.01)) * global.notevalue;
}

function vs_tournament_wp_scoreboard_tick()
{
    if (!instance_exists(o_st_handle) || !variable_global_exists("currentscore")) return;
    var member = vs_lobby_find_member(vs_online_player_id());
    if (member == undefined) return;
    vs_member_set_score(member, global.currentscore);
    member.scoreLoss = vs_tournament_wp_score_loss(global.count_crit, global.count_great,
        global.count_good, global.count_miss);
    member.judgements = { acrit: global.count_acrit, crit: global.count_crit,
        great: global.count_great, good: global.count_good, miss: global.count_miss };
}

function vs_tournament_wp_receive_score(_frame)
{
    var st = vs_tournament_wp_state();
    if (!st.active || !is_struct(_frame)
        || string(struct_get_fallback(st.match, "status", "")) != "in_progress"
        || !variable_global_exists("notevalue")
        || string(struct_get_fallback(_frame, "roundId", "")) != vs_tournament_wp_round_id(vs_tournament_wp_current_round(st.match))) return;
    var member = vs_lobby_find_member(string(struct_get_fallback(_frame, "playerId", "")));
    if (member == undefined) return;
    var twpACrit = max(0, floor(real(struct_get_fallback(_frame, "acrit", 0))));
    var twpCrit = max(0, floor(real(struct_get_fallback(_frame, "crit", 0))));
    var twpGreat = max(0, floor(real(struct_get_fallback(_frame, "great", 0))));
    var twpGood = max(0, floor(real(struct_get_fallback(_frame, "good", 0))));
    var twpMiss = max(0, floor(real(struct_get_fallback(_frame, "miss", 0))));
    var absoluteScore = ((twpACrit * 1.01) + twpCrit + (twpGreat * 0.75) + (twpGood * 0.5)) * global.notevalue;
    vs_member_set_score(member, absoluteScore);
    member.scoreLoss = vs_tournament_wp_score_loss(twpCrit, twpGreat, twpGood, twpMiss);
    member.judgements = { acrit: twpACrit, crit: twpCrit, great: twpGreat, good: twpGood, miss: twpMiss };
}

function vs_tournament_wp_send_score_update()
{
    var st = vs_tournament_wp_state();
    var round = vs_tournament_wp_current_round(st.match);
    var playing = variable_global_exists("vs_tournament_wp_playing")
        ? global.vs_tournament_wp_playing : undefined;
    if (!st.active || !vs_ws_is_open() || !is_struct(round)
        || string(struct_get_fallback(st.match, "status", "")) != "in_progress"
        || !is_struct(playing) || string(playing.roundId) != vs_tournament_wp_round_id(round)) return;
    vs_tournament_wp_scoreboard_tick();
    var payload = "{\"type\":\"score\",\"roundId\":\"" + vs_online_json_esc(round.id)
        + "\",\"acrit\":" + string(global.count_acrit)
        + ",\"crit\":" + string(global.count_crit)
        + ",\"great\":" + string(global.count_great)
        + ",\"good\":" + string(global.count_good)
        + ",\"miss\":" + string(global.count_miss) + "}";
    vs_ws_send_text(payload);
}

function vs_tournament_wp_code_pending()
{
    return variable_global_exists("vs_tournament_code_input") && global.vs_tournament_code_input;
}

function vs_tournament_wp_join(_rawCode)
{
    var code = string_upper(string(_rawCode));
    code = string_replace_all(code, " ", "");
    global.vs_tournament_code_input = false;
    if (string_length(code) != 8)
    {
        vs_tournament_wp_status("Enter the 8-character tournament code.");
        return false;
    }
    if (!vs_online_is_account())
    {
        vs_online_show_account_required();
        return false;
    }
    if (variable_global_exists("vs_tournament_wp_pending_result")
        && is_struct(global.vs_tournament_wp_pending_result))
    {
        vs_tournament_wp_status("Waiting to submit the previous tournament result.");
        return false;
    }
    vs_lobby_log("tournament claiming seat");
    vs_tournament_wp_status("Claiming tournament seat...");
    // The seat card is the profile card the game reports in stock Worldcross
    // (SendPlayerInfoPacket): raw rating and highest class, not a B40 guess.
    var card = { rate: 0, class: 0 };
    if (variable_global_exists("rscore")) card.rate = round(real(global.rscore));
    if (variable_global_exists("highest_class")) card.class = floor(real(global.highest_class));
    var path = "/api/v1/matches/" + code + "/claim";
    var claim = { attached: vs_tournament_link() };
    vs_online_post_json(path, card, method(claim, function(_ok, _data, _httpStatus)
    {
        if (attached != vs_tournament_link()) return;
        if (!_ok || !is_struct(_data) || !variable_struct_exists(_data, "match"))
        {
            vs_lobby_log("tournament claim failed status=" + string(_httpStatus));
            if (is_struct(attached)) attached.interrupt("claim rejected");
            vs_tournament_wp_status("Could not claim this tournament seat.");
            return;
        }
        var tournamentState = vs_tournament_wp_state();
        tournamentState.active = true;
        tournamentState.retryWait = false;
        tournamentState.match = _data.match;
        tournamentState.countdownLimit = max(1, ceil(real(struct_get_fallback(tournamentState.match, "countdownMs", 3000)) / 1000));
        tournamentState.code = string(tournamentState.match.code);
        tournamentState.localPlayerId = vs_online_player_id();
        vs_tournament_wp_scoreboard_reset(tournamentState.match);
        tournamentState.countdown = -1;
        tournamentState.countdownUntil = 0;
        tournamentState.countdownLast = -1;
        tournamentState.pendingReady = false;
        tournamentState.launchedRoundId = "";
        tournamentState.statusText = "";
        tournamentState.waitFinishedRoundId = "";
        tournamentState.waitRoundId = "";
        tournamentState.waitPollAt = 0;
        vs_tournament_wp_options_apply(tournamentState.match);
        vs_lobby_log("tournament seat claimed; opening socket");
        vs_ws_connect("/api/v1/matches/" + tournamentState.code + "/ws", vs_online_token());
        if (instance_exists(obj_multiplayer_lobby)) obj_multiplayer_lobby.updateButtons();
        if (is_struct(attached)) attached.claimed = true;
    }));
    return true;
}

function vs_tournament_wp_status(_text)
{
    var st = vs_tournament_wp_state();
    st.statusText = string(_text);
    st.statusUntil = current_time + 5000;
    if (!st.active && vs_lobby_browser_active()) vs_lobby_browser_set_status(st.statusText);
    show_debug_message("VS Tournament: " + string(_text));
}

// Only own a preference while it is locked. An unlocked row is live user
// state, including edits made while the confirmation menu is open.
function vs_tournament_wp_override(_saved, _key, _value)
{
    if (_value != undefined)
    {
        if (!variable_struct_exists(_saved, _key))
            variable_struct_set(_saved, _key, variable_global_get(_key));
        variable_global_set(_key, _value);
    }
    else if (variable_struct_exists(_saved, _key))
    {
        variable_global_set(_key, variable_struct_get(_saved, _key));
        variable_struct_remove(_saved, _key);
    }
}

function vs_tournament_wp_options_apply(_match)
{
    if (_match.status == "complete" || _match.status == "cancelled")
    {
        vs_tournament_wp_options_restore();
        return;
    }
    var opts = struct_get_fallback(_match, "roomOptions", {});
    if (_match.status == "in_progress")
    {
        var round = vs_tournament_wp_current_round(_match);
        if (is_struct(round) && is_struct(struct_get_fallback(round, "roomOptions", undefined)))
            opts = round.roomOptions;
    }
    if (!variable_global_exists("vs_tournament_wp_saved_options")
        || !is_struct(global.vs_tournament_wp_saved_options))
        global.vs_tournament_wp_saved_options = {};
    var saved = global.vs_tournament_wp_saved_options;
    vs_tournament_wp_override(saved, "op_autoplay", false);
    vs_tournament_wp_override(saved, "op_mirror", struct_get_fallback(opts, "mirror", undefined));
    vs_tournament_wp_override(saved, "op_note_speed", struct_get_fallback(opts, "note_speed", undefined));
}

function vs_tournament_wp_options_restore()
{
    if (!variable_global_exists("vs_tournament_wp_saved_options")) return;
    var saved = global.vs_tournament_wp_saved_options;
    if (!is_struct(saved)) return;
    var keys = variable_struct_get_names(saved);
    for (var i = 0; i < array_length(keys); i++)
        vs_tournament_wp_override(saved, keys[i], undefined);
    global.vs_tournament_wp_saved_options = undefined;
}

function vs_tournament_wp_leave()
{
    var st = vs_tournament_wp_state();
    if (!st.active) return;
    vs_lobby_log("tournament leave requested");
    var link = vs_tournament_link();
    if (is_struct(link)) { link.cancel(); return; }
    var code = string(st.code);
    vs_online_post_json("/api/v1/matches/" + code + "/leave", {}, function(_ok, _data, _status) {});
    if (instance_exists(obj_multiplayer_lobby) && obj_multiplayer_lobby.confirmMenu != undefined
        && instance_exists(obj_multiplayer_lobby.confirmMenu))
        vs_song_preflight_close(obj_multiplayer_lobby.confirmMenu);
    vs_ws_close();
    vs_tournament_wp_cancel_countdown();
    vs_tournament_wp_drop_stage();
    vs_tournament_wp_options_restore();
    st.active = false;
    st.match = undefined;
    st.code = "";
    st.localPlayerId = "";
    st.countdown = -1;
    if (instance_exists(obj_multiplayer_lobby)) obj_multiplayer_lobby.updateButtons();
}

function vs_tournament_wp_receive(_frame)
{
    if (!is_struct(_frame)) return;
    var typ = string(struct_get_fallback(_frame, "type", ""));
    if (typ == "replay_resume")
    {
        vs_evidence_resume(_frame);
        return;
    }
    if (typ == "score")
    {
        vs_tournament_wp_receive_score(_frame);
        return;
    }
    var snapshot = typ == "snapshot" ? struct_get_fallback(_frame, "match", undefined)
        : (typ == "event" ? struct_get_fallback(_frame, "match", undefined) : undefined);
    if (!is_struct(snapshot)) return;
    var st = vs_tournament_wp_state();
    if (is_struct(st.match) && st.match.code == snapshot.code
        && struct_get_fallback(snapshot, "sequence", 0) < struct_get_fallback(st.match, "sequence", 0)) return;
    if (instance_exists(obj_multiplayer_lobby))
    {
        var menu = obj_multiplayer_lobby.confirmMenu;
        if (menu != undefined && instance_exists(menu) && variable_instance_exists(menu, "tournament_job"))
        {
            var job = menu.tournament_job;
            if (job.revision != snapshot.optionsRevision || job.code != string(snapshot.code)
                || job.roundId != vs_tournament_wp_round_id(vs_tournament_wp_current_round(snapshot))
                || (snapshot.status != "waiting_for_players" && snapshot.status != "ready"))
            {
                vs_song_preflight_close(menu);
                obj_multiplayer_lobby.confirmMenu = undefined;
                vs_tournament_wp_status("Room settings changed. Please confirm again.");
            }
        }
    }
    if (!is_struct(st.match) || struct_get_fallback(st.match, "sequence", -1) != struct_get_fallback(snapshot, "sequence", -1))
        vs_lobby_log("tournament state=" + string(struct_get_fallback(snapshot, "status", "")) + " sequence=" + string(struct_get_fallback(snapshot, "sequence", -1)));
    st.match = snapshot;
    st.active = true;
    var ev = struct_get_fallback(_frame, "event", undefined);
    if (is_struct(ev) && string(struct_get_fallback(ev, "type", "")) == "round_aborted"
        && string(struct_get_fallback(snapshot, "status", "")) == "waiting_for_players")
        vs_tournament_wp_round_aborted(snapshot);
    st.serverTimeOffset = real(struct_get_fallback(snapshot, "serverNowMs", current_time)) - current_time;
    st.timeSynced = true;
    st.pendingReady = false;
    // The server owns the countdown length; never hardcode it client-side.
    st.countdownLimit = max(1, ceil(real(struct_get_fallback(snapshot, "countdownMs", 3000)) / 1000));
    // A staged folder belongs to one round only. Anything else is stale and
    // must not leak into the next chart.
    var staged = vs_live_session();
    if (staged != undefined && staged.origin == "tournament")
    {
        var stagedRound = vs_tournament_wp_current_round(snapshot);
        var stagedContext = struct_get_fallback(staged, "context", undefined);
        if (!is_struct(stagedRound) || !is_struct(stagedContext)
            || string(struct_get_fallback(stagedContext, "roundId", "")) != string(stagedRound.id))
            vs_tournament_wp_drop_stage();
    }
    st.code = string(struct_get_fallback(snapshot, "code", st.code));
    st.localPlayerId = vs_online_player_id();
    vs_tournament_wp_options_apply(snapshot);
    var matchStatus = string(struct_get_fallback(snapshot, "status", ""));
    if (matchStatus == "complete" || matchStatus == "cancelled")
    {
        // Resolve the reason immediately instead of playing through the poll interval.
        var attached = vs_tournament_link();
        if (is_struct(attached) && attached.phase == "paired") attached.pollAt = 0;
        vs_tournament_wp_cancel_countdown();
        vs_tournament_wp_drop_stage();
    }
    if (matchStatus == "in_progress") vs_tournament_wp_schedule_countdown();
    else if (!(struct_get_fallback(st, "countdownUntil", 0) > 0)) vs_tournament_wp_cancel_countdown();
    if (instance_exists(obj_multiplayer_lobby)) obj_multiplayer_lobby.updateButtons();
}

function vs_tournament_wp_transition_cleanup()
{
    with (o_transitionsong)
    {
        var transitionArrays = [];
        if (variable_instance_exists(id, "drape") && is_array(drape)) array_push(transitionArrays, drape);
        if (variable_instance_exists(id, "drape2") && is_array(drape2)) array_push(transitionArrays, drape2);
        if (variable_instance_exists(id, "char_obj") && is_array(char_obj)) array_push(transitionArrays, char_obj);
        if (variable_instance_exists(id, "char_obj_artist") && is_array(char_obj_artist)) array_push(transitionArrays, char_obj_artist);
        if (variable_instance_exists(id, "char_obj_diff") && is_array(char_obj_diff)) array_push(transitionArrays, char_obj_diff);
        if (variable_instance_exists(id, "char_obj_diffnum") && is_array(char_obj_diffnum)) array_push(transitionArrays, char_obj_diffnum);
        if (variable_instance_exists(id, "char_obj_cdlabel") && is_array(char_obj_cdlabel)) array_push(transitionArrays, char_obj_cdlabel);
        if (variable_instance_exists(id, "char_obj_jdlabel") && is_array(char_obj_jdlabel)) array_push(transitionArrays, char_obj_jdlabel);
        if (variable_instance_exists(id, "char_obj_cd") && is_array(char_obj_cd)) array_push(transitionArrays, char_obj_cd);
        if (variable_instance_exists(id, "char_obj_jd") && is_array(char_obj_jd)) array_push(transitionArrays, char_obj_jd);
        if (variable_instance_exists(id, "course_char_obj") && is_array(course_char_obj)) array_push(transitionArrays, course_char_obj);
        for (var arrayIndex = 0; arrayIndex < array_length(transitionArrays); arrayIndex++)
        {
            var transitionArray = transitionArrays[arrayIndex];
            for (var itemIndex = 0; itemIndex < array_length(transitionArray); itemIndex++)
            {
                var transitionItem = transitionArray[itemIndex];
                if (instance_exists(transitionItem)) with (transitionItem) instance_destroy();
            }
        }
        if (variable_instance_exists(id, "jacket") && instance_exists(jacket)) with (jacket) instance_destroy();
        if (variable_instance_exists(id, "transition_bg") && instance_exists(transition_bg)) with (transition_bg) instance_destroy();
        instance_destroy();
    }
    with (o_transition18particlespawner) instance_destroy();
    with (o_18particle) instance_destroy();
    with (o_18) instance_destroy();
}

function vs_tournament_wp_transition_valid(_generation)
{
    if (!(_generation > 0)) return true;
    var st = vs_tournament_wp_state();
    var play = variable_global_exists("vs_tournament_wp_playing")
        ? global.vs_tournament_wp_playing : undefined;
    return st.active && is_struct(play)
        && struct_get_fallback(play, "launchGeneration", -1) == _generation
        && string(struct_get_fallback(st.match, "status", "")) == "in_progress";
}

function vs_tournament_wp_round_aborted(_snapshot)
{
    var st = vs_tournament_wp_state();
    st.match = _snapshot;
    var round = vs_tournament_wp_current_round(_snapshot);
    var roundId = vs_tournament_wp_round_id(round);
    var play = variable_global_exists("vs_tournament_wp_playing")
        ? global.vs_tournament_wp_playing : undefined;
    var pending = variable_global_exists("vs_tournament_wp_pending_result")
        ? global.vs_tournament_wp_pending_result : undefined;
    var returnToLobby = is_struct(play) && string(struct_get_fallback(play, "roundId", "")) == roundId;
    if (is_struct(pending) && string(struct_get_fallback(pending, "roundId", "")) == roundId)
    {
        global.vs_tournament_wp_pending_result = undefined;
        returnToLobby = true;
    }
    if (room == scene_multiplayer_waiting_room) returnToLobby = true;

    st.launchedRoundId = "";
    st.waitFinishedRoundId = "";
    st.waitRoundId = "";
    vs_tournament_wp_cancel_countdown();
    if (is_struct(play) && string(struct_get_fallback(play, "roundId", "")) == roundId)
        global.vs_tournament_wp_playing = undefined;

    var live = vs_live_session();
    var context = is_struct(live) ? struct_get_fallback(live, "context", undefined) : undefined;
    if (is_struct(live) && live.origin == "tournament" && is_struct(context)
        && string(struct_get_fallback(context, "roundId", "")) == roundId)
        vs_live_discard();

    if (returnToLobby)
    {
        global.started_song = false;
        vs_tournament_wp_transition_cleanup();
        global.transition_occuring = false;
        audio_stop_all();
        room_goto(scene_multiplayer_lobby);
    }
}

function vs_tournament_wp_ws_frame(_op, _payload)
{
    if (_op != 1)
    {
        buffer_delete(_payload);
        return;
    }
    var text = vs_utf8_from_buffer(_payload);
    buffer_delete(_payload);
    try
    {
        var frame = json_parse(text);
        if (string(struct_get_fallback(frame, "type", "")) == "clock") vs_tournament_clock_receive(frame);
        else if (string(struct_get_fallback(frame, "type", "")) == "milestones") vs_tournament_stream_receive(frame);
        else if (string(struct_get_fallback(frame, "type", "")) == "score") vs_tournament_wp_receive_score(frame);
        else vs_tournament_wp_receive(frame);
    }
    catch (_e)
    {
        var link = vs_tournament_link();
        if (is_struct(link) && !link.loggedFrameError)
        {
            link.loggedFrameError = true;
            vs_lobby_log("sync invalid match frame: " + string(_e.message));
        }
        vs_tournament_wp_status("Invalid tournament update.");
    }
}

function vs_tournament_wp_ws_drop(_why)
{
    var st = vs_tournament_wp_state();
    if (!st.active || st.code == "") return false;
    vs_ws_reset();
    var status = string(struct_get_fallback(st.match, "status", ""));
    if (status == "complete" || status == "cancelled") return true;
    if (!struct_get_fallback(st, "retryWait", false))
    {
        vs_lobby_log("tournament socket dropped; reconnect pending state=" + status);
        st.retryWait = true;
        var retry = {expectedCode: st.code};
        var linked = is_struct(vs_tournament_link());
        call_later(linked ? 0.1 : 120, linked ? time_source_units_seconds : time_source_units_frames, method(retry, function()
        {
            var tournamentState = vs_tournament_wp_state();
            if (expectedCode != tournamentState.code) return;
            tournamentState.retryWait = false;
            var status = string(struct_get_fallback(tournamentState.match, "status", ""));
            if (tournamentState.active && tournamentState.code != "" && status != "complete" && status != "cancelled")
                vs_ws_connect("/api/v1/matches/" + tournamentState.code + "/ws", vs_online_token());
        }));
    }
    return true;
}

function vs_tournament_wp_sync_time()
{
    var st = vs_tournament_wp_state();
    if (struct_get_fallback(st, "timeSyncInflight", false)
        || current_time < struct_get_fallback(st, "timeRetryAt", 0)) return;
    st.timeSyncInflight = true;
    vs_online_get_json("/api/v1/time", false, vs_tournament_wp_time_done);
}

function vs_tournament_wp_time_done(_ok, _data, _status)
{
    var st = vs_tournament_wp_state();
    st.timeSyncInflight = false;
    if (!_ok || !is_struct(_data) || !variable_struct_exists(_data, "unix_timestamp"))
    {
        st.timeRetryAt = current_time + 5000;
        return;
    }
    st.timeRetryAt = 0;
    st.serverTimeOffset = (real(_data.unix_timestamp) * 1000) - current_time;
    if (st.active && is_struct(st.match) && string(struct_get_fallback(st.match, "status", "")) == "in_progress")
        vs_tournament_wp_schedule_countdown();
}

// The countdown is stock Worldcross Play's: three seconds, the room's own
// countdown state, and the same countdown assets. Only the source of the
// deadline differs (the server stamped it), so a client that receives the
// start late joins at the correct remaining second instead of restarting.
function vs_tournament_wp_schedule_countdown()
{
    var st = vs_tournament_wp_state();
    var round = vs_tournament_wp_current_round(st.match);
    if (round == undefined) return;
    var startMs = struct_get_fallback(round, "startsAtMs", 0);
    if (!(startMs > 0) || struct_get_fallback(st, "launchedRoundId", "") == string(round.id)) return;
    if (!struct_get_fallback(st, "timeSynced", false)) return;
    var link = vs_tournament_link();
    var offset = is_struct(link) && link.samples > 0 ? link.offsetMs : st.serverTimeOffset;
    var deadline = startMs - offset;
    if (deadline < current_time - 5000)
    {
        vs_lobby_log("tournament countdown missed round=" + string(round.id) + " lateMs=" + string(current_time - deadline));
        st.launchedRoundId = string(round.id);
        st.statusText = "Round in progress";
        st.statusUntil = current_time + 5000;
        return;
    }
    // A restated snapshot must not replay the current countdown cue.
    if (struct_get_fallback(st, "countdownUntil", 0) == deadline) return;
    st.countdownUntil = deadline;
    st.countdownLast = -1;
    vs_tournament_wp_tick_countdown();
}

function vs_tournament_wp_tick_countdown()
{
    var st = vs_tournament_wp_state();
    if (!(struct_get_fallback(st, "countdownUntil", 0) > 0)) return;
    if (!instance_exists(obj_multiplayer_lobby)) return;
    var remaining = st.countdownUntil - current_time;
    if (remaining <= 0)
    {
        st.countdownUntil = 0;
        st.countdown = -1;
        obj_multiplayer_lobby.countdown = -1;
        vs_tournament_wp_start_round();
        return;
    }
    var n = clamp(ceil(remaining / 1000), 0, struct_get_fallback(st, "countdownLimit", 3));
    st.countdown = n;
    obj_multiplayer_lobby.countdown = n;
    if (n != st.countdownLast)
    {
        st.countdownLast = n;
        if (n > 0) play_se(vs_online_countdown_sound(n));
    }
}

function vs_tournament_wp_cancel_countdown()
{
    var st = vs_tournament_wp_state();
    st.countdownUntil = 0;
    st.countdownLast = -1;
    st.countdown = -1;
    if (!instance_exists(obj_multiplayer_lobby)) return;
    obj_multiplayer_lobby.cancelCountdown();
    obj_multiplayer_lobby.countdown = -1;
}

function vs_tournament_wp_current_round(_match)
{
    if (!is_struct(_match)) return undefined;
    var n = struct_get_fallback(_match, "currentRound", 0);
    var rounds = struct_get_fallback(_match, "rounds", []);
    if (!(is_real(n) && n > 0) || !is_array(rounds) || array_length(rounds) < n) return undefined;
    return rounds[n - 1];
}

// Stock rounds ship with the build, so the installed chart is the only copy
// and it has to match the pin exactly. Every other source is mounted from the
// server: local files cannot prove parity, and a missing chart must not block
// Blind Play.
function vs_tournament_wp_is_stock(_round)
{
    return is_struct(_round) && string(struct_get_fallback(_round, "source", "stock")) == "stock";
}

function vs_tournament_wp_round_id(_round)
{
    return is_struct(_round) ? string(struct_get_fallback(_round, "id", "")) : "";
}

// A fully staged Download Play folder for exactly this match and round.
function vs_tournament_wp_staged(_round)
{
    if (!is_struct(_round)) return undefined;
    var run = vs_live_session();
    if (run == undefined || run.origin != "tournament" || run.phase != "ready") return undefined;
    var context = struct_get_fallback(run, "context", undefined);
    if (!is_struct(context)) return undefined;
    var st = vs_tournament_wp_state();
    if (string(struct_get_fallback(context, "roundId", "")) != vs_tournament_wp_round_id(_round)) return undefined;
    if (string(struct_get_fallback(context, "code", "")) != string(st.code)) return undefined;
    return run;
}

// True while this round's folder is being downloaded, so a repeated CONFIRM
// cannot start a second transfer.
function vs_tournament_wp_preparing(_round)
{
    var run = vs_live_session();
    if (run == undefined || run.origin != "tournament" || run.phase != "staging") return false;
    return vs_tournament_wp_round_id(_round) == string(struct_get_fallback(run.context, "roundId", ""));
}

function vs_tournament_wp_drop_stage()
{
    var run = vs_live_session();
    if (run == undefined || run.origin != "tournament") return;
    // Never pull the chart out from under a run that is already playing or
    // showing results; vs_tournament_wp_live_tick clears those on room return.
    if (run.phase == "playing" || run.phase == "results") return;
    vs_live_discard();
}

function vs_tournament_wp_stock_error(_round)
{
    if (!is_struct(_round)) return "No chart is selected.";
    var chartId = string(struct_get_fallback(_round, "chartId", ""));
    var diff = string(struct_get_fallback(_round, "difficulty", ""));
    var sid = vs_online_song_id_from_chart(chartId);
    if (!variable_global_exists("song_list") || sid < 0 || sid >= array_length(global.song_list))
        return "The stock song is missing from your song list.";
    var slot = vs_stock_index(diff);
    if (slot < 0) return "The round uses an unsupported stock difficulty.";
    var expectedSha = string_lower(string(struct_get_fallback(_round, "sha256", "")));
    if (expectedSha == "") return "The server sent no chart hash for this round.";

    // Hash the official .vsb, not a custom chart with the same ID.
    var song = global.song_list[sid];
    var actualSha = vs_stock_digest(song.chart_id, slot, true);
    if (actualSha == "") return "Cannot read the local stock chart for this difficulty.";
    if (actualSha != expectedSha) return "The local stock chart does not match the round chart.";
    return "";
}

// Stage the round's pinned folder, then ready. Blind rounds carry no chart
// identity in the snapshot, so the mount is asked for the pin instead of
// verifying one; the server hands out the pinned revision either way.
function vs_tournament_wp_prepare(_round, _revision)
{
    var st = vs_tournament_wp_state();
    if (!st.active || !is_struct(_round)) return false;
    if (vs_tournament_wp_staged(_round) != undefined) return true;
    var why = vs_live_block_reason();
    if (why != "") { vs_tournament_wp_status(why); return false; }
    var running = vs_live_session();
    if (running != undefined)
    {
        if (running.origin == "tournament" && running.phase == "staging")
        {
            vs_tournament_wp_status("Preparing the round chart...");
            return false;
        }
        vs_live_discard();
    }
    var context = { roundId: vs_tournament_wp_round_id(_round), code: string(st.code), revision: _revision };
    var expected = undefined;
    var chartId = string(struct_get_fallback(_round, "chartId", ""));
    if (chartId != "")
    {
        // An open round can verify the pin it was shown. A blind round cannot,
        // and must not try: the server supplies the revision.
        // The server answers with the chart file base ("ENCORE"), so compare
        // against that form; vs_live_mount lowercases the query itself.
        expected = {
            id: string(struct_get_fallback(_round, "contentId", "")),
            chartId: chartId,
            difficulty: string_upper(vs_online_diff_api(string(struct_get_fallback(_round, "difficulty", "")))),
            revision: string(struct_get_fallback(_round, "liveRevision", ""))
        };
    }
    var path = "/api/v1/matches/" + vs_online_url_encode(st.code) + "/rounds/"
        + vs_online_url_encode(vs_tournament_wp_round_id(_round)) + "/live";
    if (!vs_live_mount(path, expected, "tournament", context, vs_tournament_wp_prepared))
    {
        vs_tournament_wp_status("Could not prepare the round chart.");
        return false;
    }
    vs_tournament_wp_status("Preparing the round chart...");
    return true;
}

function vs_tournament_wp_prepared(_run, _why)
{
    var st = vs_tournament_wp_state();
    var round = vs_tournament_wp_current_round(st.match);
    var context = struct_get_fallback(_run, "context", undefined);
    if (!st.active || !is_struct(round) || !is_struct(context)
        || string(struct_get_fallback(context, "roundId", "")) != vs_tournament_wp_round_id(round))
    {
        if (vs_live_session() == _run) vs_live_discard();
        return;
    }
    if (_why != "")
    {
        vs_tournament_wp_status("Could not prepare the chart: " + string(_why));
        return;
    }
    vs_tournament_wp_post_ready(true, context.revision);
}

// CONFIRM opens the stock confirmation settings menu (the same settings-only
// form a blind Worldcross round uses). Readiness is committed by that menu's
// own confirm, exactly like the stock room: the pad never readies directly.
function vs_tournament_wp_confirm(_round)
{
    if (!vs_tournament_wp_fps_ok()) return;
    var st = vs_tournament_wp_state();
    if (!st.active || !is_struct(_round)) return;
    if (!instance_exists(obj_multiplayer_lobby)) return;
    if (obj_multiplayer_lobby.confirmMenu != undefined && instance_exists(obj_multiplayer_lobby.confirmMenu)) return;
    var job = { code: string(st.code), roundId: vs_tournament_wp_round_id(_round), revision: st.match.optionsRevision };
    var menu = vs_song_preflight_create(method(job, vs_tournament_wp_confirmed));
    menu.tournament_job = job;
    var saved = global.vs_tournament_wp_saved_options;
    for (var i = 0; is_struct(saved) && i < array_length(menu.options); i++)
    {
        var option = menu.options[i];
        if (variable_struct_exists(option, "prop") && variable_struct_exists(saved, option.prop[1]))
            option.tournament_locked = true;
    }
    obj_multiplayer_lobby.confirmMenu = menu;
}

// Runs after the settings menu confirmed. self is the job: code/roundId are its
// fields, because VSML callbacks cannot capture enclosing locals.
function vs_tournament_wp_confirmed(_unused)
{
    var st = vs_tournament_wp_state();
    var round = vs_tournament_wp_current_round(st.match);
    if (!st.active || !is_struct(round) || code != string(st.code)
        || roundId != vs_tournament_wp_round_id(round)) return;
    if (vs_tournament_wp_is_stock(round))
    {
        var why = vs_tournament_wp_stock_error(round);
        if (why != "") { vs_tournament_wp_status(why); return; }
    }
    else if (vs_tournament_wp_staged(round) == undefined)
    {
        vs_tournament_wp_prepare(round, revision);
        return;
    }
    vs_tournament_wp_post_ready(true, revision);
}

// HTTP callbacks must not capture enclosing locals under VSML, so the vote is
// carried in the room state instead.
function vs_tournament_wp_fps_ok()
{
    // Check the selected cap, not transient drops in measured FPS.
    if (global.op_fpscap >= 1 && global.op_fpscap <= 9) return true;
    vs_tournament_wp_status("System Options: set Target FPS to 60-1000 (240 recommended).");
    return false;
}

function vs_tournament_wp_post_ready(_ready, _revision)
{
    if (_ready && !vs_tournament_wp_fps_ok()) return;
    var st = vs_tournament_wp_state();
    var match = st.match;
    var round = vs_tournament_wp_current_round(match);
    if (!st.active || round == undefined) return;
    if (match.optionsRevision != _revision)
    {
        vs_lobby_log("tournament ready blocked revision=" + string(_revision) + " current=" + string(match.optionsRevision));
        vs_tournament_wp_status("Room settings changed. Please confirm again.");
        return;
    }
    st.pendingReady = _ready;
    var body = { roundId: round.id, optionsRevision: _revision, ready: _ready };
    var link = vs_tournament_link();
    if (is_struct(link)) body.attemptId = link.attemptId;
    vs_lobby_log("tournament ready=" + string(_ready) + " round=" + string(round.id) + " revision=" + string(_revision));
    vs_online_post_json("/api/v1/matches/" + st.code + "/ready", body, function(_ok, _data, _status)
    {
        var tournamentState = vs_tournament_wp_state();
        if (!tournamentState.active) return;
        if (_ok && is_struct(_data) && variable_struct_exists(_data, "match"))
        {
            vs_lobby_log("tournament ready acknowledged");
            if (tournamentState.code == _data.match.code) vs_tournament_wp_receive({ type: "snapshot", match: _data.match });
            tournamentState.pendingReady = false;
            return;
        }
        vs_lobby_log("tournament ready failed status=" + string(_status));
        vs_tournament_wp_status("Readiness update failed.");
        // A rejected vote usually means the round moved on (new chart, new
        // revision). Drop the staged folder so the next CONFIRM re-reads it; a
        // transport failure keeps it, so a retry costs no download.
        if (tournamentState.pendingReady && _status >= 400 && _status < 500)
            vs_tournament_wp_drop_stage();
        tournamentState.pendingReady = false;
    });
}

function vs_tournament_wp_step()
{
    if (!vs_tournament_wp_active()) return false;
    if (!instance_exists(obj_multiplayer_lobby)) return true;
    // The confirmation settings menu owns the pad while it is open.
    if (obj_multiplayer_lobby.confirmMenu != undefined && instance_exists(obj_multiplayer_lobby.confirmMenu))
        return false;
    var st = vs_tournament_wp_state();
    vs_tournament_wp_send_pending_result();
    var matchStatus = string(struct_get_fallback(st.match, "status", ""));
    var canReady = matchStatus == "waiting_for_players" || matchStatus == "ready";
    if (matchStatus == "in_progress" && !(struct_get_fallback(st, "countdownUntil", 0) > 0)
        && struct_get_fallback(st, "launchedRoundId", "") != vs_tournament_wp_round_id(vs_tournament_wp_current_round(st.match)))
        vs_tournament_wp_schedule_countdown();
    vs_tournament_wp_tick_countdown();
    var seat = undefined;
    var seats = struct_get_fallback(st.match, "seats", []);
    for (var i = 0; i < array_length(seats); i++)
        if (string(struct_get_fallback(seats[i], "playerId", "")) == st.localPlayerId) seat = seats[i];
    var localReady = is_struct(seat) && struct_get_fallback(seat, "ready", false);
    var localConnected = is_struct(seat) && struct_get_fallback(seat, "connected", false)
        && vs_ws_is_open();
    var round = vs_tournament_wp_current_round(st.match);
    // Once ready, CONFIRM does nothing. BACK is the way out of the ready state.
    if (canReady && !localConnected && input_check_pressed(4))
    {
        vs_tournament_wp_status("Connecting to tournament room...");
    }
    else if (canReady && localConnected && !localReady && round != undefined && !vs_tournament_wp_preparing(round)
        && !struct_get_fallback(st, "pendingReady", false) && input_check_pressed(4))
    {
        vs_tournament_wp_confirm(round);
    }
    if (input_check_pressed(5))
    {
        if (variable_global_exists("vs_tournament_wp_pending_result")
            && is_struct(global.vs_tournament_wp_pending_result))
        {
            vs_tournament_wp_status("Submitting tournament result. Please wait...");
            play_se(sfx_songsel_beginsong);
            return true;
        }
        if (canReady && localReady)
        {
            vs_tournament_wp_post_ready(false, st.match.optionsRevision);
            play_se(sfx_songsel_beginsong);
        }
        else if (struct_get_fallback(st, "countdownUntil", 0) <= 0)
        {
            vs_tournament_wp_leave();
            play_se(sfx_songsel_beginsong);
        }
    }
    return true;
}

function vs_tournament_wp_start_round()
{
    var st = vs_tournament_wp_state();
    var match = st.match;
    var round = vs_tournament_wp_current_round(match);
    st.waitFinishedRoundId = "";
    if (round == undefined) { vs_tournament_wp_status("The operator has not selected a chart."); return; }
    var requestId = sha1_string_utf8(st.code + ":" + vs_tournament_wp_round_id(round) + ":" + st.localPlayerId);
    st.launchGeneration = struct_get_fallback(st, "launchGeneration", 0) + 1;
    var launchGeneration = st.launchGeneration;
    var blind = struct_get_fallback(round, "blind", false);
    global.started_song = false;
    if (!vs_tournament_wp_is_stock(round))
    {
        var staged = vs_tournament_wp_staged(round);
        if (staged == undefined)
        {
            vs_tournament_wp_status("The round chart is not prepared. Confirm to retry.");
            return;
        }
        st.launchedRoundId = vs_tournament_wp_round_id(round);
        global.vs_tournament_wp_playing = { roundId: round.id, chartId: staged.cid, sha256: staged.sha,
            difficulty: staged.diff, source: "song", startedAt: current_time, requestId: requestId,
            launchGeneration: launchGeneration };
        // The results screen lives in its own room; `clear_room` is where the
        // game goes when that screen is dismissed. Sending the player straight
        // to the lobby skipped the screen, the result submission and the round
        // transition, so the match stayed in_progress forever.
        var opts = { clear_room: scene_multiplayer_lobby, results_room: scene_multiplayer_waiting_room,
            start_sound: vs_online_start_sound(), song: staged.song, skip_intro: blind };
        var link = vs_tournament_link();
        if (is_struct(link))
        {
            if (link.roundId != round.id || link.started) { link.interrupt("stale or duplicate launch"); return; }
            opts.decrypt_style = link.gaugeStyle;
            opts.intro_mask = struct_get_fallback(link, "introMask", undefined);
            opts.fail_room = scene_multiplayer_lobby;
            opts.quit_room = scene_multiplayer_lobby;
            link.seats = st.match.seats;
            link.started = true;
            link.launchTime = current_time;
            vs_lobby_log("sync launch samples=" + string(link.samples));
        }
        vs_tournament_wp_options_apply(match);
        if (vs_live_start(staged, opts)) return;
        if (is_struct(link)) link.interrupt("Download Play launch failed");
        global.vs_tournament_wp_playing = undefined;
        st.launchedRoundId = "";
        vs_tournament_wp_status("Could not start the tournament chart.");
        return;
    }
    var why = vs_tournament_wp_stock_error(round);
    if (why != "") { vs_tournament_wp_status(why); return; }
    var chartId = string(struct_get_fallback(round, "chartId", ""));
    var diff = string_upper(string(struct_get_fallback(round, "difficulty", "")));
    var diffSlot = vs_live_difficulty_slot(diff);
    if (diffSlot < 0)
    {
        vs_tournament_wp_status("The round uses an unsupported chart difficulty.");
        return;
    }
    var sid = vs_online_song_id_from_chart(chartId);
    st.launchedRoundId = vs_tournament_wp_round_id(round);
    global.vs_tournament_wp_playing = { roundId: round.id, chartId: chartId,
        sha256: string(struct_get_fallback(round, "sha256", "")), difficulty: diff, source: "stock",
        startedAt: current_time, requestId: requestId, launchGeneration: launchGeneration };
    vs_tournament_wp_options_apply(match);
    start_song(sid, diffSlot, { clear_room: scene_multiplayer_lobby, results_room: scene_multiplayer_waiting_room,
        start_sound: vs_online_start_sound(), song: global.song_list[sid], skip_intro: blind });
    if (!global.started_song)
    {
        global.vs_tournament_wp_playing = undefined;
        st.launchedRoundId = "";
        vs_tournament_wp_status("Could not start the tournament chart.");
    }
}

// Keep a staged folder alive only while it still belongs to the live round; the
// room itself is gone while gameplay runs, so this is called from vs_live_tick.
function vs_tournament_wp_live_tick(_run)
{
    var st = vs_tournament_wp_state();
    var round = vs_tournament_wp_current_round(st.match);
    var context = struct_get_fallback(_run, "context", undefined);
    var sameRound = is_struct(context) && is_struct(round)
        && string(struct_get_fallback(context, "roundId", "")) == vs_tournament_wp_round_id(round)
        && string(struct_get_fallback(context, "code", "")) == string(st.code);
    if (_run.phase == "staging" || _run.phase == "ready")
    {
        if (!st.active || !sameRound) vs_live_discard();
        return;
    }
    if (room == scene_multiplayer_lobby && !instance_exists(o_transitionsong) && _run.chart == undefined)
        vs_live_discard();
}

function vs_tournament_wp_submit_result()
{
    if (!variable_global_exists("vs_tournament_wp_playing") || !is_struct(global.vs_tournament_wp_playing)) return;
    var st = vs_tournament_wp_state();
    var play = global.vs_tournament_wp_playing;
    var link = vs_tournament_link();
    if (is_struct(link))
    {
        // A peer may fail on the final note after this seat enters the wait room.
        link.card = { score: global.currentscore, acrit: global.count_acrit, crit: global.count_crit,
            great: global.count_great, good: global.count_good, miss: global.count_miss };
        st.waitRoundId = string(play.roundId);
        if (global.failed || link.phase == "failed" || link.outcome == "depleted")
        {
            global.vs_tournament_wp_playing = undefined;
            link.pollAt = 0;
            return;
        }
        link.finish();
    }
    var prefix = is_struct(link) ? "\"attemptId\":\"" + vs_online_json_esc(link.attemptId) + "\"," : "";
    // Keep the fractional score for replay matching and whole-point rounding at the desk.
    var _integrity = vs_integrity_current();
    if (!is_struct(_integrity)) {
        vs_lobby_log("tournament result blocked: integrity unavailable round=" + string(play.roundId));
        vs_tournament_wp_status("Submission refused: invalid resources or Gimmick Offset.");
        return;
    }
    var resultJson = "{\"gameplayDigest\":\"" + _integrity.manifest.digest + "\",\"gimmickOffsetMs\":" + json_stringify(_integrity.offset) + "," + prefix + "\"roundId\":\"" + vs_online_json_esc(play.roundId)
        + "\",\"requestId\":\"" + vs_online_json_esc(play.requestId)
        + "\",\"chartId\":\"" + vs_online_json_esc(play.chartId)
        + "\",\"sha256\":\"" + vs_online_json_esc(play.sha256)
        + "\",\"difficulty\":\"" + vs_online_json_esc(string_lower(play.difficulty)) + "\""
        + ",\"score\":" + string_format(global.currentscore, 0, 10)
        + ",\"acrit\":" + string(global.count_acrit) + ",\"crit\":" + string(global.count_crit)
        + ",\"great\":" + string(global.count_great) + ",\"good\":" + string(global.count_good)
        + ",\"miss\":" + string(global.count_miss) + ",\"maxCombo\":" + string(global.maxcombo)
        + ",\"noteCount\":" + string(global.notecount)
        + ",\"clearType\":" + string(vs_online_score_clear_type())
        + (global.std_dev.mean.count > 0 ? ",\"averageHitErrorMs\":" + string_format(global.std_dev.mean.value, 0, 6) : "")
        + ",\"earlyCrit\":" + string(global.count_early_crit) + ",\"lateCrit\":" + string(global.count_late_crit)
        + ",\"earlyGreat\":" + string(global.count_early_great) + ",\"lateGreat\":" + string(global.count_late_great)
        + ",\"earlyGood\":" + string(global.count_early_good) + ",\"lateGood\":" + string(global.count_late_good)
        + ",\"exScore\":" + string((global.count_acrit * 3) + (global.count_crit * 2) + global.count_great)
        + ",\"maxEx\":" + string(global.notecount * 3) + ",\"mods\":\"" + vs_online_json_esc(vs_online_score_mods_json()) + "\""
        + ",\"playTimeMs\":" + string(round(max(0, current_time - play.startedAt))) + "}";
    global.vs_tournament_wp_pending_result = { code: st.code, roundId: play.roundId,
        requestId: play.requestId, json: resultJson, retryAt: current_time, attempts: 0, busy: false };
    st.waitRoundId = string(play.roundId);
    vs_lobby_log("tournament result submit round=" + string(play.roundId) + " request=" + string(play.requestId) + " score=" + string(global.currentscore));
    vs_tournament_wp_status("Submitting tournament result...");
    global.vs_tournament_wp_playing = undefined;
    vs_tournament_wp_send_pending_result();
}

function vs_tournament_wp_send_pending_result()
{
    if (!variable_global_exists("vs_tournament_wp_pending_result")
        || !is_struct(global.vs_tournament_wp_pending_result)) return;
    var pending = global.vs_tournament_wp_pending_result;
    if (pending.busy || current_time < pending.retryAt) return;
    pending.busy = true;
    vs_online_post_raw("/api/v1/matches/" + pending.code + "/results", pending.json, function(_ok, _data, _status)
    {
        var live = global.vs_tournament_wp_pending_result;
        if (!is_struct(live)) return;
        vs_tournament_wp_result_done(live.requestId, _ok, _data, _status);
    });
}

function vs_tournament_wp_result_done(_requestId, _ok, _data, _status)
{
    var pending = global.vs_tournament_wp_pending_result;
    if (!is_struct(pending) || pending.requestId != _requestId) return;
    pending.busy = false;
    if (_ok && is_struct(_data) && variable_struct_exists(_data, "match"))
    {
        global.vs_tournament_wp_pending_result = undefined;
        vs_evidence_match_ready(pending);
        vs_lobby_log("tournament result accepted round=" + string(pending.roundId));
        var tournamentState = vs_tournament_wp_state();
        if (tournamentState.active && tournamentState.code == pending.code)
            vs_tournament_wp_receive({ type: "snapshot", match: _data.match });
        return;
    }
    if (_status == 400 || _status == 403 || _status == 404 || _status == 409 || _status == 422)
    {
        global.vs_tournament_wp_pending_result = undefined;
        vs_lobby_log("tournament result rejected round=" + string(pending.roundId) + " request=" + string(_requestId) + " status=" + string(_status));
        vs_tournament_wp_status("The server rejected the tournament result.");
        var link = vs_tournament_link();
        // The partner's depletion can cancel the match before our last result arrives.
        if (is_struct(link) && link.matchCode == pending.code) link.pollAt = 0;
        return;
    }
    pending.attempts += 1;
    var retryMs = min(30000, 1000 * power(2, min(pending.attempts, 5)));
    vs_lobby_log("tournament result retry round=" + string(pending.roundId) + " status=" + string(_status) + " attempts=" + string(pending.attempts) + " delayMs=" + string(retryMs));
    pending.retryAt = current_time + retryMs;
    call_later(retryMs / 1000 + 0.01, time_source_units_seconds, vs_tournament_wp_retry_result);
}

function vs_tournament_wp_retry_result()
{
    vs_tournament_wp_send_pending_result();
}

function vs_tournament_wp_result_create()
{
    vs_tournament_wp_submit_result();
}

function vs_tournament_wp_wait_step()
{
    var st = vs_tournament_wp_state();
    if (!instance_exists(obj_multiplayer_waiting_room)) return true;
    if (string(struct_get_fallback(st, "waitFinishedRoundId", "")) != "") return true;
    var link = vs_tournament_link();
    if (is_struct(link))
    {
        if (link.phase == "failed")
        {
            // The last note can end this seat's gameplay before the peer's
            // depletion reaches us. Play the same native cue here once.
            if (instance_exists(o_lifedepleted) || global.transition_occuring) return true;
            if (!global.failed)
            {
                play_se(sfx_failsong);
                instance_create_depth(0, 0, -10000, o_lifedepleted_tint);
                instance_create_depth(160, 90, -10000, o_lifedepleted);
                return true;
            }
            if (is_array(link.cards)) vs_tournament_wp_show_results(st, link.seats, link.roundId, link.cards, "");
        }
        if (link.phase != "cleared") return true;
    }
    if (struct_get_fallback(st, "waitPollBusy", false) || current_time < struct_get_fallback(st, "waitPollAt", 0)) return true;
    st.waitPollBusy = true;
    st.waitPollCode = st.code;
    st.waitPollAt = current_time + 1500;
    vs_online_get_json("/api/v1/matches/" + st.code, true, vs_tournament_wp_wait_poll_done);
    return true;
}

function vs_tournament_wp_wait_poll_done(_ok, _data, _status)
{
    var st = vs_tournament_wp_state();
    var requestCode = string(struct_get_fallback(st, "waitPollCode", ""));
    if (requestCode != "" && requestCode != string(st.code))
    {
        st.waitPollBusy = false;
        st.waitPollCode = "";
        return;
    }
    st.waitPollBusy = false;
    st.waitPollCode = "";
    if (!_ok || !is_struct(_data) || !is_struct(struct_get_fallback(_data, "match", undefined)))
    {
        if (!_ok) vs_lobby_log("tournament waiting poll failed status=" + string(_status));
        return;
    }
    var match = _data.match;
    if (string(struct_get_fallback(match, "code", "")) != string(st.code)) return;
    if (is_struct(st.match) && struct_get_fallback(match, "sequence", 0) < struct_get_fallback(st.match, "sequence", 0)) return;
    vs_tournament_wp_options_apply(match);
    vs_lobby_log("tournament waiting poll status=" + string(struct_get_fallback(match, "status", "unknown")));
    if (string(struct_get_fallback(match, "status", "")) == "waiting_for_players"
        && string(struct_get_fallback(st, "waitRoundId", "")) != "")
    {
        var abortedRound = vs_tournament_wp_current_round(match);
        if (vs_tournament_wp_round_id(abortedRound) == string(st.waitRoundId))
            vs_tournament_wp_round_aborted(match);
        return;
    }
    st.match = match;
    st.serverTimeOffset = real(struct_get_fallback(match, "serverNowMs", current_time)) - current_time;
    if (string(match.status) != "round_complete" && !(is_struct(vs_tournament_link()) && string(match.status) == "complete")) return;
    var round = vs_tournament_wp_current_round(match);
    if (!is_struct(round) || array_length(round.results) < 2 || !instance_exists(o_st_handle)) return;
    vs_tournament_wp_show_results(st, match.seats, round.id, round.results, round.winnerPlayerId);
}

function vs_tournament_wp_show_results(st, seats, roundId, results, winnerId)
{
    if (!instance_exists(o_st_handle) || !instance_exists(obj_multiplayer_waiting_room)
        || st.waitFinishedRoundId != "" || st.waitRoundId != string(roundId)) return;
    var members = [];
    for (var i = 0; i < array_length(seats); i++)
    {
        var seat = seats[i];
        var result = undefined;
        for (var j = 0; j < array_length(results); j++)
            if (string(results[j].playerId) == string(seat.playerId)) result = results[j];
        if (!is_struct(result)) return;
        var member = { id: string(seat.playerId), steamID: string(seat.playerId), name: string(seat.name), order: i,
            judgements: result, scoreFlag: struct_get_fallback(result, "clearType", 0) + 1, reportedScore: true, ready: 0, npc: false, is_winner: false };
        vs_member_set_score(member, result.score);
        array_push(members, member);
    }
    var winnerName = "";
    var winnerIndex = -1;
    for (var k = 0; k < array_length(members); k++)
    {
        if (string(members[k].id) == string(winnerId))
        {
            winnerName = members[k].name;
            winnerIndex = k;
        }
        members[k].ready = 0;
    }
    if (is_struct(vs_tournament_link())) { winnerIndex = -1; winnerName = ""; }
    if (winnerIndex >= 0) members[winnerIndex].is_winner = true;
    o_st_handle.lobbyMembers = members;
    o_st_handle.currentMember = vs_lobby_find_member(st.localPlayerId);
    global.winner = winnerName;
    st.waitFinishedRoundId = string(roundId);
    st.waitPollAt = current_time + 60000;
    play_se(sfx_songsel_beginsong);
    var transition = instance_create_depth(room_width / 2, room_height / 2, -1000, o_transition_diamond);
    with (transition)
    {
        TweenEasyFade(0, 1, 0, 60, EaseOutQuint);
        TweenEasyRotate(-45, 315, 0, 60, EaseOutExpo);
        TweenEasyScale(1, 1, 320, 180, 0, 60, EaseOutQuad);
        next_room = scene_results_2023;
        alarm[0] = 60;
    }
}

function vs_tournament_wp_code_landing()
{
    if (!instance_exists(obj_multiplayer_lobby)) return;
    obj_multiplayer_lobby.entering_code = true;
    global.vs_tournament_code_input = true;
    keyboard_string = "";
}

function vs_tournament_wp_draw_code_prompt()
{
    if (!vs_tournament_wp_code_pending()) return false;
    draw_set_font(global.default_font);
    draw_set_color(c_white);
    draw_set_halign(fa_center);
    draw_text_o(160, 121, "Tournament code (8 characters)");
    draw_sprite(sp_multiplayer_entercode, 0, 135, 138);
    draw_text_o(160, 139, string_upper(keyboard_string));
    return true;
}

function vs_tournament_wp_code_input()
{
    if (!vs_tournament_wp_code_pending()) return false;
    if (string_length(keyboard_string) > 8) keyboard_string = string_copy(keyboard_string, 1, 8);
    if (input_check_pressed(4))
    {
        vs_tournament_wp_join(keyboard_string);
        obj_multiplayer_lobby.entering_code = false;
    }
    else if (input_check_pressed(5))
    {
        global.vs_tournament_code_input = false;
        obj_multiplayer_lobby.entering_code = false;
    }
    else if (keyboard_check(vk_control) && keyboard_check_pressed(ord("V")))
        keyboard_string = string_upper(string_copy(clipboard_get_text(), 1, 8));
    return true;
}

function vs_tournament_wp_restored_on_exit()
{
    if (!vs_tournament_wp_active()) return;
    vs_tournament_wp_cancel_countdown();
    vs_tournament_wp_drop_stage();
    vs_tournament_wp_options_restore();
}
