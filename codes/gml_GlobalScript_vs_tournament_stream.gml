// One optional consumer of a pinned tournament round. The lobby, not the
// extension, owns the socket. Never run extension callbacks on ordinary rounds.
function vs_tournament_link()
{
    return variable_global_exists("vs_tournament_attachment") ? global.vs_tournament_attachment : undefined;
}

function vs_tournament_link_join(_session)
{
    if (vs_tournament_wp_active() || is_struct(vs_tournament_link())) return false;
    global.vs_tournament_attachment = _session;
    _session.sendAt = 0;
    _session.bestRTT = 10000;
    _session.samples = 0;
    _session.offsetMs = 0;
    _session.preRollMs = 0;
    _session.audioZero = 0;
    _session.released = false;
    _session.loggedFrameError = false;
    _session.started = false;
    _session.oldStyle = global.decrypt_mode;
    if (vs_tournament_wp_join(_session.matchCode)) return true;
    global.vs_tournament_attachment = undefined;
    return false;
}

function vs_tournament_link_detach()
{
    var link = vs_tournament_link();
    if (!is_struct(link)) return;
    global.vs_tournament_attachment = undefined;
    global.decrypt_mode = link.oldStyle;
    var st = vs_tournament_wp_state();
    if (st.active && st.code == link.matchCode) vs_tournament_wp_leave();
    if (variable_global_exists("vs_tournament_wp_pending_result")
        && is_struct(global.vs_tournament_wp_pending_result)
        && global.vs_tournament_wp_pending_result.code == link.matchCode)
        global.vs_tournament_wp_pending_result = undefined;
    if (variable_global_exists("vs_tournament_wp_playing") && is_struct(global.vs_tournament_wp_playing)
        && global.vs_tournament_wp_playing.roundId == link.roundId)
        global.vs_tournament_wp_playing = undefined;
}

// cc Begin Step, after Download Play has loaded audio and the chart. Hold
// the native negative count-in, not the entire game: async network events
// and the persistent transport must continue to run while the peer loads.
function vs_tournament_playback_wait()
{
    var link = vs_tournament_link();
    if (!is_struct(link) || !link.started || link.released) return false;
    if (link.preRollMs == 0)
    {
        if (!instance_exists(o_challengegauge))
        {
            link.interrupt("missing gauge at load");
            return true;
        }
        precise_audio_set_speed(0);
        link.preRollMs = clamp(ceil(-currentms), 1500, 15000);
        link.sendAt = 0;
        link.loadedAt = current_time;
        link.inGame = true;
        vs_lobby_log("sync loaded ms=" + string(current_time - link.launchTime)
            + " preroll=" + string(link.preRollMs) + " samples=" + string(link.samples));
    }
    if (link.audioZero == 0)
    {
        if (current_time - link.loadedAt > 30000)
            link.interrupt("playback barrier timeout samples=" + string(link.samples)
                + " ws=" + string(vs_ws_is_open()));
        return true;
    }
    // Both clients target chart time zero, even with unequal count-ins.
    var untilZero = link.audioZero - (current_time + link.offsetMs);
    if (untilZero > link.preRollMs) return true;
    // A delayed reply may shorten the wait, never skip playable notes.
    // Preserve the full count-in instead of aborting a late client.
    if (untilZero < link.preRollMs - 500)
    {
        vs_lobby_log("sync late release ms=" + string(link.preRollMs - untilZero));
        untilZero = link.preRollMs;
    }
    cpos = -untilZero / 1000;
    ppos = cpos;
    currentms = cpos * 1000;
    precise_audio_set_time(cpos);
    precise_audio_set_speed(song_speed);
    link.released = true;
    link.sendAt = 0;
    vs_lobby_log("sync release untilZero=" + string(round(untilZero)) + " rtt=" + string(link.bestRTT));
    return false;
}

// After release only a predicted milestone needs the fast path. The next
// session poll also submits unacknowledged judgments if this socket drops.
function vs_tournament_stream_send(_link)
{
    if (!_link.claimed || !vs_ws_is_open() || current_time < _link.sendAt) return;
    if (_link.released && _link.flushUntil <= _link.accepted) return;
    if (!_link.started && _link.samples >= 5) return;
    var ids = "\"attemptId\":\"" + vs_online_json_esc(_link.attemptId)
        + "\",\"roundId\":\"" + vs_online_json_esc(_link.roundId) + "\"";
    if (_link.released)
    {
        _link.sendAt = current_time + 250;
        var batch = string_copy(_link.pendingTrace, 1, 640);
        vs_ws_send_text("{\"type\":\"milestones\"," + ids + ",\"offset\":" + string(_link.accepted)
            + ",\"trace\":\"" + vs_online_json_esc(batch) + "\"}");
        return;
    }
    _link.sendAt = current_time + (_link.started ? 50 : 250);
    vs_ws_send_text("{\"type\":\"clock\"," + ids + ",\"preRollMs\":" + string(_link.preRollMs)
        + ",\"stamp\":" + string(floor(current_time)) + "}");
}

// Estimate the server clock at the midpoint of the shortest round trip.
function vs_tournament_clock_receive(_frame)
{
    var link = vs_tournament_link();
    if (!is_struct(link) || link.released || _frame.attemptId != link.attemptId) return;
    var rtt = current_time - _frame.stamp;
    if (rtt < 0) return;
    link.samples++;
    if (link.samples == 1) vs_lobby_log("sync clock rtt=" + string(rtt));
    if (rtt < link.bestRTT)
    {
        link.bestRTT = rtt;
        link.offsetMs = _frame.serverNowMs - (_frame.stamp + current_time) * 0.5;
    }
    var epoch = struct_get_fallback(_frame, "audioZeroMs", 0);
    if (epoch > 0 && link.audioZero == 0)
    {
        link.audioZero = epoch;
        vs_lobby_log("sync armed zero=" + string(epoch) + " samples=" + string(link.samples));
    }
}

function vs_tournament_stream_receive(_frame)
{
    var link = vs_tournament_link();
    if (!is_struct(link) || _frame.attemptId != link.attemptId || _frame.roundId != link.roundId) return;
    link.receive_gauge(_frame);
}

function vs_tournament_extension()
{
    return variable_global_exists("vs_tournament_hooks") ? global.vs_tournament_hooks : undefined;
}

function vs_tournament_link_tick()
{
    if (!variable_global_exists("vs_tournament_api"))
        global.vs_tournament_api = {version: 5, draw_card: vs_tournament_wp_ui_draw_card, player_name: vs_online_player_name,
            log: vs_lobby_log, join: vs_tournament_link_join, detach: vs_tournament_link_detach,
            post: vs_online_post_json, ordinary: vs_lobby_join, player: vs_online_player_id,
            status: vs_tournament_wp_status, online: vs_online_is_account, interrupt: vs_tournament_link_interrupt};
    var ext = vs_tournament_extension();
    if (is_struct(ext) && vs_online_is_custom()) ext.tick();
    var link = vs_tournament_link();
    if (is_struct(link))
    {
        if (!vs_online_is_custom() || !vs_online_is_account()) link.cancel();
        else if (link.phase == "paired" && link.outcome == "") vs_tournament_stream_send(link);
    }
}

function vs_tournament_link_interrupt()
{
    var link = vs_tournament_link();
    if (!is_struct(link)) return;
    var st = vs_tournament_wp_state();
    if (st.active && st.code == link.matchCode && (link.started || room == scene_multiplayer_waiting_room))
    {
        vs_tournament_wp_round_aborted(st.match);
        if (room == scene_gameplay || room == scene_multiplayer_waiting_room)
        {
            global.paused = false;
            audio_stop_all();
            room_goto(scene_multiplayer_lobby);
        }
    }
    vs_tournament_link_detach();
}

function vs_tournament_link_resolve(_invite, _callback)
{
    var ext = vs_tournament_extension();
    if (is_struct(ext) && ext.resolve(_invite, _callback)) return;
    vs_lobby_join(_invite, _callback);
}

function vs_tournament_link_input()
{
    var ext = vs_tournament_extension();
    return is_struct(ext) && ext.input();
}
