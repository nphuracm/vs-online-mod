// Blind rounds use stock Worldcross queue, countdown and Ready packets.
// The queue carries a round reference and a dummy slot, never a chart pin.
function vs_blind_round(_entry)
{
    if (!is_struct(_entry)) return "";
    var key = struct_get_fallback(_entry, "chart_id", "");
    if (!is_string(key) || string_length(key) != 46 || !string_starts_with(key, "blind/")) return "";
    return string_delete(key, 1, 6);
}

function vs_blind_path()
{
    return "/api/v1/lobbies/" + vs_online_url_encode(string(o_st_handle.lobbyCode)) + "/blind-round";
}

function vs_blind_select(_info, _slot, _browser)
{
    if (!vs_ws_is_open() || !vs_lobby_has_code() || !vs_lobby_is_owner() || !vs_lobby_wp_has_slot(_slot)) return false;
    var job = { lobby: vs_lobby_lobby_id(), browser: _browser };
    vs_live_wp_state().lookup = job;
    var difficulties = vs_lobby_wp_difficulties();
    vs_online_post_json(vs_blind_path(), { songId: _info.id, revision: _info.liveRevision,
        difficulty: string_lower(difficulties[_slot]) }, method(job, vs_blind_selected));
    return true;
}

function vs_blind_selected(_ok, _data, _status)
{
    if (!vs_live_wp_host_job(self)) return;
    vs_live_wp_state().lookup = undefined;
    if (!instance_exists(browser)) return;
    var round_id = _ok && is_struct(_data) ? struct_get_fallback(_data, "round", "") : "";
    if (!is_string(round_id) || string_length(round_id) != 40)
    {
        var reason = vs_live_http_why(_data, "Could not select the blind track.");
        with (browser) vs_dlbr_set_status(reason);
        return;
    }
    send_packet(AddSongPacket, { songId: 65535, chart_id: "blind/" + round_id, difficulty: 0, vs_live_sent: true });
    if (instance_exists(browser)) instance_destroy(browser);
}

function vs_blind_ready(_entry)
{
    var run = vs_live_session();
    return run != undefined && run.origin == "blind" && run.phase == "ready"
        && run.context.round_id == vs_blind_round(_entry) && run.context.lobby == vs_lobby_lobby_id()
        && run.account == vs_online_player_id() && run.server == vs_online_server_url()
        && vs_live_block_reason() == "" ? run : undefined;
}

function vs_blind_confirm(_entry)
{
    var job = { round_id: vs_blind_round(_entry), lobby: vs_lobby_lobby_id() };
    // The stock settings-only form never receives the real song row.
    confirmMenu = vs_song_preflight_create(method(job, vs_blind_prepare));
}

function vs_blind_prepare(_unused)
{
    if (lobby != vs_lobby_lobby_id() || round_id != vs_blind_round(vs_live_wp_head()) || !vs_ws_is_open()) return;
    if (vs_blind_ready(vs_live_wp_head()) != undefined) { vs_lobby_dl_reready(); return; }
    var why = vs_live_block_reason();
    if (why != "") { vs_lobby_dl_fail(why); return; }
    var path = vs_blind_path() + "/" + vs_online_url_encode(round_id) + "/live";
    if (!vs_live_mount(path, undefined, "blind", self, vs_blind_staged))
    {
        vs_lobby_dl_fail("Another Download Play session is open.");
        return;
    }
    var popup = vs_lobby_dl_st();
    popup.open = true;
    popup.ask = false;
    popup.wait = false;
    popup.chartId = "";
    vs_lobby_dl_seed_popup("Preparing Download Play", "???????");
    send_packet(SendPlayerInfoPacket);
}

function vs_blind_staged(_run, _why)
{
    if (_run.context.round_id != vs_blind_round(vs_live_wp_head()) || _run.context.lobby != vs_lobby_lobby_id())
    {
        if (vs_live_session() == _run) vs_live_discard();
        return;
    }
    if (_why != "") { vs_lobby_dl_fail("Could not prepare the blind track. Confirm your settings to retry."); return; }
    vs_lobby_dl_close();
    if (!vs_lobby_dl_reready()) send_packet(SendPlayerInfoPacket);
    vs_lobby_refresh_ui();
}

function vs_blind_finish_countdown()
{
    if (!vs_lobby_allow_countdown_finish()) return;
    var round_id = vs_blind_round(vs_live_wp_head());
    if (round_id == "") { send_packet(StartGamePacket); return; }
    var job = { round_id: round_id, lobby: vs_lobby_lobby_id() };
    vs_online_post_json(vs_blind_path() + "/" + vs_online_url_encode(round_id) + "/start", {}, method(job, vs_blind_go));
}

function vs_blind_go(_ok, _data, _status)
{
    if (!vs_lobby_is_owner() || lobby != vs_lobby_lobby_id() || round_id != vs_blind_round(vs_live_wp_head())) return;
    // The server sends the stock StartGame packet to every participant.
    if (!_ok)
    {
        send_packet(StartCountdownPacket, -1);
        vs_lobby_dl_fail(vs_live_http_why(_data, "Could not start the blind round. Check readiness or select the track again."));
    }
}

function vs_blind_live_tick(_run)
{
    if (_run.phase == "staging" || _run.phase == "ready")
    {
        if (!vs_ws_is_open() || _run.context.lobby != vs_lobby_lobby_id() || _run.context.round_id != vs_blind_round(vs_live_wp_head()))
        {
            vs_live_discard();
            vs_lobby_dl_close();
        }
    }
    else if (room == scene_multiplayer_lobby && !instance_exists(o_transitionsong) && _run.chart == undefined)
        vs_live_discard();
}
