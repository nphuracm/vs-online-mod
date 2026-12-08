// Lobby missing-chart download: reuse the Chart Downloader progress popup,
// gate Ready / Options until the queued chart is in song_list, and restamp
// SendPlayerInfo so the red D clears for the rest of the room.

function vs_lobby_dl_st()
{
    if (!variable_global_exists("vs_lobby_dl"))
    {
        global.vs_lobby_dl = { open: false, ask: false, wait: false, looking: false, checking: false, need_upd: false, chartId: "", serverId: "", seq: 0, err: "", qseq: [], checkedId: "", retryWait: false };
    }
    if (!variable_struct_exists(global.vs_lobby_dl, "qseq") || !is_array(global.vs_lobby_dl.qseq))
    {
        global.vs_lobby_dl.qseq = [];
    }
    if (!variable_struct_exists(global.vs_lobby_dl, "wait")) global.vs_lobby_dl.wait = false;
    if (!variable_struct_exists(global.vs_lobby_dl, "checkedId")) global.vs_lobby_dl.checkedId = "";
    if (!variable_struct_exists(global.vs_lobby_dl, "retryWait")) global.vs_lobby_dl.retryWait = false;
    return global.vs_lobby_dl;
}

// HTTP callbacks cannot capture enclosing `var` (vsml compiles those as
// self.seq and crashes on oCoroutineManager). Pair each request with its
// seq through this FIFO — HTTP is already one-in-flight.
function vs_lobby_dl_push_seq()
{
    var st = vs_lobby_dl_st();
    array_push(st.qseq, st.seq);
}

function vs_lobby_dl_pop_seq()
{
    var st = vs_lobby_dl_st();
    if (array_length(st.qseq) <= 0) return -1;
    var seq = st.qseq[0];
    array_delete(st.qseq, 0, 1);
    return seq;
}

function vs_lobby_dl_bump()
{
    var st = vs_lobby_dl_st();
    st.seq += 1;
    st.checking = false;
}

function vs_lobby_dl_check_lookup_http(_ok, _data, _status)
{
    vs_lobby_dl_on_check_lookup(vs_lobby_dl_pop_seq(), _ok, _data);
}

function vs_lobby_dl_check_detail_http(_ok, _data, _status)
{
    vs_lobby_dl_on_check_detail(vs_lobby_dl_pop_seq(), _ok, _data);
}

function vs_lobby_dl_lookup_http(_ok, _data, _status)
{
    vs_lobby_dl_on_lookup(vs_lobby_dl_pop_seq(), _ok, _data);
}

function vs_lobby_dl_open()
{
    return vs_lobby_dl_st().open;
}

function vs_lobby_dl_seed_popup(_title, _file)
{
    if (!variable_global_exists("vs_dlmgr_dl"))
    {
        global.vs_dlmgr_dl = { on_done: undefined, need: [], idx: 0, chartId: "", serverId: "", name: "", failed: false, cancel: false, fileGot: 0, fileTotal: 0, fileName: "", err: "" };
    }
    if (vs_dlmgr_is_busy()) return;
    var st = global.vs_dlmgr_dl;
    st.name = _title;
    st.need = [];
    st.idx = 0;
    st.fileName = string(_file);
    st.cancel = false;
    st.err = "";
}

function vs_lobby_dl_close()
{
    var st = vs_lobby_dl_st();
    st.open = false;
    st.ask = false;
    st.wait = false;
    st.startAfterWait = false;
    st.looking = false;
    st.checking = false;
    st.err = "";
}

function vs_lobby_dl_fail(_msg)
{
    var st = vs_lobby_dl_st();
    st.looking = false;
    st.ask = false;
    st.wait = false;
    st.err = string(_msg);
    st.open = true;
    vs_lobby_dl_seed_popup("Download failed", st.err);
    vs_lobby_log("dl fail chart=" + string(st.chartId) + " " + st.err);
}

function vs_lobby_dl_cancel()
{
    var st = vs_lobby_dl_st();
    vs_lobby_dl_bump();
    vs_live_wp_cancel();
    var run = vs_live_session();
    if (run != undefined && run.origin == "blind" && (run.phase == "staging"
        || run.phase == "ready" && run.context.round_id != vs_blind_round(vs_live_wp_head()))) vs_live_discard();
    st.looking = false;
    st.ask = false;
    st.wait = false;
    if (vs_dlmgr_is_busy() && string(global.vs_dlmgr_dl.chartId) == string(st.chartId))
    {
        vs_dlmgr_cancel();
        vs_lobby_log("dl cancel chart=" + string(st.chartId));
    }
    vs_lobby_dl_close();
}

function vs_lobby_dl_on_queue()
{
    if (!vs_online_is_custom()) return;
    vs_lobby_suggest_clear();
    var st = vs_lobby_dl_st();
    vs_lobby_resolve_queued_songs();
    var cid = vs_lobby_queued_chart_id();
    if (string_starts_with(cid,"stock/") && vs_lobby_local_missing()) vs_lobby_dl_unready();
    if (cid != "") vs_chartmeta_want(cid);
    if (st.open && (cid == "" || string(st.chartId) != string(cid)))
    {
        vs_lobby_dl_cancel();
    }
    if (cid == "" || string(st.checkedId) != string(cid))
    {
        st.checkedId = "";
    }
    vs_live_wp_sync();
    vs_lobby_dl_arm_check();
}

function vs_lobby_dl_unready()
{
    if (!vs_lobby_member_ready(vs_lobby_find_member(vs_online_player_id()))) return;
    send_packet(SendReadyPacket, false);
}

// Send chart availability first, then the Ready vote for this track and slot.
function vs_lobby_dl_reready()
{
    if (!vs_online_is_custom() || !vs_lobby_has_queued_song() || vs_lobby_local_need_dl()) return false;
    var slot = vs_lobby_local_play_diff();
    if (!vs_lobby_ready_slot_allowed(vs_live_wp_head(), slot)) return false;
    var me = vs_lobby_find_member(vs_online_player_id());
    if (vs_lobby_member_ready(me) && struct_get_fallback(me, "vs_ready_slot", -1) == slot) return false;
    send_packet(SendPlayerInfoPacket);
    send_packet(SendReadyPacket, true);
    return true;
}

function vs_lobby_dl_check_retry()
{
    vs_lobby_dl_st().retryWait = false;
    vs_lobby_dl_arm_check();
}

function vs_lobby_dl_check_fail(_why)
{
    var st = vs_lobby_dl_st();
    st.checking = false;
    vs_lobby_log("dl check fail " + string(_why) + " chart=" + string(st.chartId));
    if (st.retryWait) return;
    st.retryWait = true;
    call_later(180, time_source_units_frames, vs_lobby_dl_check_retry);
}

function vs_lobby_dl_arm_check()
{
    if (!vs_online_is_custom() || vs_live_wp_pin(vs_live_wp_head()) != "") return;
    var st = vs_lobby_dl_st();
    if (st.open && !st.wait && !st.ask) return;
    var cid = vs_lobby_queued_chart_id();
    if (cid == "" || vs_lobby_local_missing()) return;
    if (string_starts_with(cid,"stock/") || !vs_dlmgr_tracked(cid) || !vs_songstore_has_chart(cid)) return;
    if (st.checking && string(st.chartId) == string(cid)) return;
    if (string(st.checkedId) == string(cid)) return;
    st.need_upd = false;
    st.serverId = "";
    vs_lobby_dl_bump();
    st.chartId = cid;
    st.checking = true;
    vs_lobby_log("dl check chart=" + cid);
    vs_lobby_dl_push_seq();
    vs_online_get_catalog_json("/api/v1/songs?chartId=" + vs_online_url_encode(cid) + "&size=1", vs_lobby_dl_check_lookup_http);
}

function vs_lobby_dl_on_check_lookup(_seq, _ok, _data)
{
    var st = vs_lobby_dl_st();
    if (_seq != st.seq) return;
    if (!_ok)
    {
        vs_lobby_dl_check_fail("lookup http");
        return;
    }
    var sid = vs_lobby_dl_catalog_id(_ok, _data, st.chartId);
    if (sid == "")
    {
        st.checking = false;
        st.checkedId = st.chartId;
        vs_lobby_log("dl check skip not on server chart=" + st.chartId);
        return;
    }
    st.serverId = sid;
    vs_lobby_dl_push_seq();
    vs_online_get_catalog_json("/api/v1/songs/" + sid, vs_lobby_dl_check_detail_http);
}

function vs_lobby_dl_on_check_detail(_seq, _ok, _data)
{
    var st = vs_lobby_dl_st();
    if (_seq != st.seq) return;
    if (!_ok || _data == undefined)
    {
        vs_lobby_dl_check_fail("detail http");
        return;
    }
    st.checking = false;
    vs_chartmeta_remember(_data);
    var n = 0;
    if (variable_struct_exists(_data, "files"))
    {
        n = array_length(vs_songstore_diff(_data.files, st.chartId, true));
    }
    st.need_upd = n > 0;
    st.checkedId = st.chartId;
    vs_lobby_log("dl check chart=" + st.chartId + (st.need_upd ? (" UPDATE files=" + string(n)) : " current"));
    send_packet(SendPlayerInfoPacket);
    if (st.need_upd) vs_lobby_dl_unready();
    if (!st.open) return;
    if (st.ask)
    {
        if (!st.need_upd) vs_lobby_dl_close();
        return;
    }
    if (st.need_upd) vs_lobby_dl_begin(st.chartId);
    else vs_lobby_dl_close();
}

function vs_lobby_dl_catalog_id(_ok, _data, _cid)
{
    if (!_ok || _data == undefined) return "";
    vs_chartmeta_ingest_list(_data, "songs");
    vs_chartmeta_ingest_list(_data, "shatters");
    if (!variable_struct_exists(_data, "songs") || !is_array(_data.songs)) return "";
    var items = _data.songs;
    var i = 0;
    repeat (array_length(items))
    {
        var it = items[i];
        if (it != undefined && variable_struct_exists(it, "chartId") && string(it.chartId) == string(_cid))
        {
            vs_chartmeta_remember(it);
            return variable_struct_exists(it, "id") ? string(it.id) : "";
        }
        i++;
    }
    return "";
}

function vs_lobby_dl_show_ask(_cid)
{
    var st = vs_lobby_dl_st();
    st.open = true;
    st.ask = true;
    st.wait = false;
    st.err = "";
    st.chartId = string(_cid);
}

function vs_lobby_dl_accept()
{
    var st = vs_lobby_dl_st();
    st.ask = false;
    var cid = vs_lobby_queued_chart_id();
    if (cid == "") cid = st.chartId;
    if (st.checking && string(st.chartId) == string(cid))
    {
        st.open = true;
        st.ask = false;
        st.wait = false;
        vs_lobby_dl_seed_popup("Checking", vs_chartmeta_label(cid));
        return;
    }
    vs_lobby_dl_begin(cid);
}

function vs_lobby_dl_prompt()
{
    return vs_lobby_dl_prompt_ex(true);
}

function vs_lobby_dl_go()
{
    vs_lobby_dl_prompt_ex(false);
}

function vs_lobby_dl_prompt_ex(_ask)
{
    if (!vs_online_is_custom() || vs_blind_round(vs_live_wp_head()) != "") return false;
    var cid = vs_lobby_queued_chart_id();
    var st = vs_lobby_dl_st();
    if (st.open && !st.ask && !st.wait && (cid == "" || string(st.chartId) == string(cid)))
    {
        return true;
    }
    if (!vs_lobby_local_need_dl()) return false;
    if (string_starts_with(cid,"stock/")) { vs_lobby_dl_show_wait(); return true; }
    // Can't download / look up without a chart id — keep Ready blocked but
    // don't open the Download dialog that ends in "no chart id".
    // Ignore leftover st.chartId from a previous queue entry.
    if (cid == "")
    {
        vs_lobby_log("dl skip prompt empty chart_id");
        return true;
    }
    if (st.open && st.ask && string(st.chartId) == string(cid))
    {
        if (!_ask) vs_lobby_dl_accept();
        return true;
    }
    if (_ask) vs_lobby_dl_show_ask(cid);
    else vs_lobby_dl_begin(cid);
    return true;
}

function vs_lobby_dl_block_options()
{
    if (vs_live_wp_pin(vs_live_wp_head()) != "" && is_struct(vs_live_wp_state().info)) return false;
    return vs_lobby_dl_prompt();
}

function vs_lobby_start_countdown()
{
    if (!vs_lobby_is_owner() || !instance_exists(obj_multiplayer_lobby)
        || obj_multiplayer_lobby.countdown > -1 || !vs_lobby_has_queued_song()) return;
    var why = vs_lobby_start_reason();
    if (why != "")
    {
        vs_lobby_dl_show_wait(true);
        vs_lobby_log("start blocked: " + why);
        return;
    }
    vs_lobby_log("start countdown");
    send_packet(StartCountdownPacket, 3);
}

function vs_lobby_allow_countdown_finish()
{
    if (!vs_lobby_is_owner()) return false;
    var why = vs_lobby_start_reason();
    if (why == "") return true;
    send_packet(StartCountdownPacket, -1);
    vs_lobby_dl_show_wait(true);
    vs_lobby_log("countdown stopped: " + why);
    return false;
}

function vs_lobby_dl_show_wait(_start_after_wait = false)
{
    var st = vs_lobby_dl_st();
    if (st.open && !st.ask && !st.wait) return;
    st.open = true;
    st.ask = false;
    st.wait = true;
    st.startAfterWait = _start_after_wait;
    st.err = "";
}

function vs_lobby_dl_wait_tick()
{
    var st = vs_lobby_dl_st();
    if (!st.wait) return false;
    var resume = struct_get_fallback(st, "startAfterWait", false);
    if (resume ? vs_lobby_start_reason() != "" : vs_lobby_local_need_dl()) return false;
    vs_lobby_dl_close();
    if (resume) vs_lobby_start_countdown();
    return true;
}

function vs_lobby_dl_on_member_info()
{
    if (!vs_online_is_custom()) return;
    if (vs_lobby_dl_wait_tick()) return;
    if (!vs_lobby_anyone_need_dl()) return;
    if (!instance_exists(obj_multiplayer_lobby)) return;
    with (obj_multiplayer_lobby)
    {
        if (variable_instance_exists(self, "countdownTimer") && countdownTimer != undefined)
        {
            cancelCountdown();
            vs_lobby_log("countdown cancel need_dl");
        }
    }
}

function vs_lobby_dl_begin(_cid)
{
    if (string_starts_with(string(_cid),"stock/")) { vs_lobby_dl_show_wait(); return; }
    var st = vs_lobby_dl_st();
    vs_lobby_dl_bump();
    st.chartId = string(_cid);
    st.err = "";
    st.open = true;
    st.ask = false;
    st.wait = false;
    st.looking = false;
    if (st.chartId == "")
    {
        vs_lobby_dl_fail("no chart id");
        return;
    }
    if (vs_lobby_dl_try_local(st.chartId))
    {
        vs_lobby_dl_close();
        vs_lobby_dl_arm_check();
        return;
    }
    if (vs_songstore_has_chart(st.chartId) && !vs_dlmgr_tracked(st.chartId) && !vs_csm_has_official_chart(st.chartId))
    {
        vs_lobby_dl_fail("local chart");
        return;
    }
    if (vs_dlmgr_is_busy())
    {
        if (string(global.vs_dlmgr_dl.chartId) == st.chartId)
        {
            return;
        }
        vs_lobby_dl_fail("another download");
        return;
    }
    st.looking = true;
    vs_lobby_dl_seed_popup(vs_chartmeta_label(st.chartId), "");
    vs_lobby_log("dl lookup chart=" + st.chartId);
    vs_lobby_dl_push_seq();
    vs_online_get_catalog_json("/api/v1/songs?chartId=" + vs_online_url_encode(st.chartId) + "&size=1", vs_lobby_dl_lookup_http);
}

function vs_lobby_dl_try_local(_cid)
{
    if (vs_live_wp_pin(vs_live_wp_head()) != "") return vs_live_wp_state().localOK;
    if (vs_lobby_dl_st().need_upd) return false;
    if (!vs_songstore_has_chart(_cid) && !vs_csm_has_official_chart(_cid)) return false;
    if (!vs_localcharts_refresh()) return false;
    vs_lobby_resolve_queued_songs();
    send_packet(SendPlayerInfoPacket);
    return !vs_lobby_local_missing();
}

function vs_lobby_dl_on_lookup(_seq, _ok, _data)
{
    var st = vs_lobby_dl_st();
    if (_seq != st.seq || !st.open) return;
    st.looking = false;
    var sid = vs_lobby_dl_catalog_id(_ok, _data, st.chartId);
    if (sid == "")
    {
        vs_lobby_dl_fail("not on server");
        return;
    }
    if (vs_dlmgr_is_busy())
    {
        if (string(global.vs_dlmgr_dl.chartId) == st.chartId) return;
        vs_lobby_dl_fail("another download");
        return;
    }
    vs_lobby_log("dl start chart=" + st.chartId + " song=" + sid);
    var pin = vs_live_wp_pin(vs_live_wp_head());
    var revision = "";
    if (pin != "")
    {
        var parts = string_split(pin, ":");
        if (parts[0] != sid) { vs_lobby_dl_fail("The room's song is no longer on the server."); return; }
        revision = parts[1];
    }
    vs_dlmgr_download(sid, st.chartId, 0, vs_lobby_dl_on_done, revision);
    var lab = vs_chartmeta_get(st.chartId);
    if (lab != "") global.vs_dlmgr_dl.name = lab;
}

function vs_lobby_dl_on_done(_ok)
{
    var st = vs_lobby_dl_st();
    if (!st.open) return;
    if (!_ok)
    {
        if (variable_global_exists("vs_dlmgr_dl") && global.vs_dlmgr_dl.cancel)
        {
            vs_lobby_dl_close();
            return;
        }
        var why = "download failed";
        if (variable_global_exists("vs_dlmgr_dl") && variable_struct_exists(global.vs_dlmgr_dl, "err") && global.vs_dlmgr_dl.err != "")
        {
            why = string(global.vs_dlmgr_dl.err);
        }
        vs_lobby_dl_fail(why);
        return;
    }
    if (!vs_localcharts_refresh())
    {
        vs_lobby_dl_fail("Download complete. Local chart reload failed.");
        return;
    }
    // song_list rebuild invalidates queue songId — restamp chart_id so bind
    // finds the new index instead of leaving local_missing / Start blocked.
    if (vs_lobby_has_queued_song() && string(st.chartId) != "")
        vs_lobby_queue_apply_chart_id(o_st_handle.songQueue[0], st.chartId);
    else
        vs_lobby_resolve_queued_songs();
    st.need_upd = false;
    // Mark this chart current. Clearing checkedId + arm_check right after a
    // successful Update can false-positive need_upd again and block Start.
    st.checkedId = string(st.chartId);
    if (vs_live_wp_pin(vs_live_wp_head()) != "")
    {
        vs_live_wp_state().readyAfterInstall = true;
        vs_live_wp_check();
    }
    send_packet(SendPlayerInfoPacket);
    vs_lobby_log("dl ok chart=" + st.chartId + " songId=" + string(vs_online_song_id_from_chart(st.chartId)));
    vs_lobby_dl_close();
    if (global.vs_dlmgr_dl.backups > 0) st.backupNotice = true;
    play_se(sfx_songsel_beginsong);
    vs_lobby_dl_reready();
}

function vs_lobby_dl_step()
{
    var st = vs_lobby_dl_st();
    if (struct_get_fallback(st, "backupNotice", false))
    {
        if (input_check_pressed(4) || input_check_pressed(5) || keyboard_check_pressed(vk_enter) || keyboard_check_pressed(vk_escape))
            st.backupNotice = false;
        return true;
    }
    if (!vs_lobby_dl_open()) return false;
    var cancel = keyboard_check_pressed(vk_escape);
    if (variable_global_exists("menu_cancel") && keyboard_check_pressed(global.menu_cancel)) cancel = true;
    if (input_check_pressed(5)) cancel = true;
    if (st.ask)
    {
        if (vs_live_wp_can_fetch() && keyboard_check_pressed(ord("P")))
        {
            vs_live_wp_choose();
            return true;
        }
        var ok = input_check_pressed(4) || keyboard_check_pressed(vk_enter);
        if (ok)
        {
            play_se(sfx_songsel_select);
            vs_lobby_dl_accept();
        }
        else if (cancel)
        {
            play_se(sfx_songsel_select);
            vs_lobby_dl_close();
        }
        return true;
    }
    if (st.wait)
    {
        if (vs_lobby_dl_wait_tick()) return false;
        if (cancel || input_check_pressed(4) || keyboard_check_pressed(vk_enter))
        {
            play_se(sfx_songsel_select);
            vs_lobby_dl_close();
        }
        return true;
    }
    if (cancel)
    {
        play_se(sfx_songsel_select);
        vs_lobby_dl_cancel();
    }
    return true;
}

function vs_lobby_dl_ask_name()
{
    if (vs_blind_round(vs_live_wp_head()) != "") return "???????";
    if (vs_lobby_has_queued_song())
    {
        var q = o_st_handle.songQueue[0];
        var song = (q != undefined && variable_struct_exists(q, "songId")) ? vs_online_song_from_id(q.songId) : undefined;
        if (song != undefined)
        {
            var d = variable_struct_exists(q, "difficulty") ? q.difficulty : 0;
            var nm = song_get_info(song, "name", d);
            if (nm != undefined && string(nm) != "") return string(nm);
            if (variable_struct_exists(song, "name")) return string(song.name);
        }
    }
    return vs_chartmeta_label(vs_lobby_queued_chart_id());
}

function vs_lobby_dl_draw_ask()
{
    var cw = display_get_gui_width();
    var ch = display_get_gui_height();
    var pw = min(220, max(80, cw - 8));
    var ph = min(78, max(48, ch - 8));
    var px = (cw - pw) / 2;
    var py = (ch - ph) / 2;
    draw_set_alpha(0.55);
    draw_set_color(c_black);
    draw_rectangle(0, 0, cw, ch, false);
    draw_set_alpha(1);
    draw_set_color(c_black);
    draw_rectangle(px - 2, py - 2, px + pw + 2, py + ph + 2, false);
    draw_set_color(c_white);
    draw_rectangle(px, py, px + pw, py + ph, true);
    var title = vs_lobby_local_missing() ? "Download this chart?" : "Update this chart?";
    var name = vs_lobby_dl_ask_name();
    draw_set_font(fnt_monacovs);
    draw_set_halign(fa_center);
    draw_set_color(c_aqua);
    draw_text(px + pw / 2, py + 8, vs_dlbr_clip_text(title, pw - 12));
    draw_set_font(global.default_font);
    draw_set_color(c_white);
    draw_text(px + pw / 2, py + 28, vs_dlbr_clip_text(name, pw - 12));
    draw_set_color(c_yellow);
    draw_text(px + pw / 2, py + 52, vs_dlbr_clip_text(vs_live_wp_can_fetch() ? "P: Download Play / ENTER: Install / ESC" : "CONFIRM / ESCAPE", pw - 12));
    draw_set_halign(fa_left);
    draw_set_color(c_white);
}

function vs_lobby_dl_draw_wait()
{
    var cw = display_get_gui_width();
    var ch = display_get_gui_height();
    var pw = min(220, max(80, cw - 8));
    var ph = min(78, max(48, ch - 8));
    var px = (cw - pw) / 2;
    var py = (ch - ph) / 2;
    draw_set_alpha(0.55);
    draw_set_color(c_black);
    draw_rectangle(0, 0, cw, ch, false);
    draw_set_alpha(1);
    draw_set_color(c_black);
    draw_rectangle(px - 2, py - 2, px + pw + 2, py + ph + 2, false);
    draw_set_color(c_white);
    draw_rectangle(px, py, px + pw, py + ph, true);
    draw_set_font(fnt_monacovs);
    draw_set_halign(fa_center);
    draw_set_color(c_aqua);
    draw_text(px + pw / 2, py + 8, vs_dlbr_clip_text("Can't start yet", pw - 12));
    draw_set_font(global.default_font);
    draw_set_color(c_white);
    var why = struct_get_fallback(vs_lobby_dl_st(), "startAfterWait", false)
        ? vs_lobby_start_reason() : vs_lobby_local_chart_issue();
    draw_text_ext(px + pw / 2, py + 27, why, -1, pw - 12);
    draw_set_color(c_yellow);
    draw_text(px + pw / 2, py + 63, "ESCAPE");
    draw_set_halign(fa_left);
    draw_set_color(c_white);
}

function vs_lobby_dl_draw_checking()
{
    var cw = display_get_gui_width();
    var ch = display_get_gui_height();
    var pw = min(220, max(80, cw - 8));
    var ph = min(78, max(48, ch - 8));
    var px = (cw - pw) / 2;
    var py = (ch - ph) / 2;
    draw_set_alpha(0.55);
    draw_set_color(c_black);
    draw_rectangle(0, 0, cw, ch, false);
    draw_set_alpha(1);
    draw_set_color(c_black);
    draw_rectangle(px - 2, py - 2, px + pw + 2, py + ph + 2, false);
    draw_set_color(c_white);
    draw_rectangle(px, py, px + pw, py + ph, true);
    draw_set_font(fnt_monacovs);
    draw_set_halign(fa_center);
    draw_set_color(c_aqua);
    draw_text(px + pw / 2, py + 8, vs_dlbr_clip_text("Checking", pw - 12));
    draw_set_font(global.default_font);
    draw_set_color(c_white);
    draw_text(px + pw / 2, py + 28, vs_dlbr_clip_text(vs_lobby_dl_ask_name(), pw - 12));
    draw_set_color(c_yellow);
    draw_text(px + pw / 2, py + 52, vs_dlbr_clip_text("ESCAPE", pw - 12));
    draw_set_halign(fa_left);
    draw_set_color(c_white);
}

function vs_lobby_dl_draw()
{
    var st = vs_lobby_dl_st();
    if (struct_get_fallback(st, "backupNotice", false))
    {
        vs_dlbr_draw_live_prompt("Local chart files backed up", "Check Custom Songs/.vsolbak");
        return;
    }
    if (!vs_lobby_dl_open()) return;
    if (st.wait) vs_lobby_dl_draw_wait();
    else if (st.ask) vs_lobby_dl_draw_ask();
    else if (st.checking && !vs_dlmgr_is_busy()) vs_lobby_dl_draw_checking();
    else
    {
        var run = vs_live_session();
        if (run != undefined && run.origin == "blind" && run.phase == "staging")
            vs_dlbr_draw_live_prompt("???????", vs_live_transfer_label(run) + " / ESC: Cancel");
        else vs_dlbr_draw_dl_popup();
    }
}

function vs_lobby_menu_insert(_acts, _index, _txt, _cb)
{
    if (_acts == undefined || !is_array(_acts)) return;
    if (vs_lobby_dl_menu_find(_acts, _cb) >= 0) return;
    var at = _index;
    if (at < 0) at = 0;
    if (at > array_length(_acts)) at = array_length(_acts);
    array_insert(_acts, at, { txt: _txt, callback: _cb });
}

function vs_lobby_dl_menu_find(_acts, _cb)
{
    if (_acts == undefined || !is_array(_acts)) return -1;
    var i = 0;
    repeat (array_length(_acts))
    {
        if (_acts[i] != undefined && _acts[i].callback == _cb) return i;
        i++;
    }
    return -1;
}

function vs_lobby_dl_menu_apply(_acts)
{
    if (_acts == undefined || !is_array(_acts)) return;
    var cid = vs_lobby_queued_chart_id();
    var want = vs_online_is_custom() && cid != "" && !string_starts_with(cid,"stock/")
        && (vs_lobby_local_need_dl() || (vs_lobby_dl_open() && !vs_lobby_dl_st().wait));
    var showLive = vs_online_is_custom() && want && vs_live_wp_can_fetch()
        && vs_live_wp_native_ready(vs_live_wp_head()) == undefined;
    var liveIndex = vs_lobby_dl_menu_find(_acts, "dlplay");
    if (showLive && liveIndex < 0)
        array_push(_acts, { txt: "Download Play", callback: "dlplay" });
    else if (!showLive && liveIndex >= 0)
    {
        array_delete(_acts, liveIndex, 1);
        if (instance_exists(obj_multiplayer_lobby))
            obj_multiplayer_lobby.cursor_pos = min(obj_multiplayer_lobby.cursor_pos, array_length(_acts) - 1);
    }
    var have = vs_lobby_dl_menu_find(_acts, "downloadchart");
    var lab = vs_lobby_local_missing() ? "Download" : "Update";
    if (want)
    {
        if (have >= 0)
        {
            _acts[have].txt = lab;
            return;
        }
        var slot = 1;
        if (vs_lobby_dl_menu_find(_acts, "readytoggle") >= 0)
        {
            slot = vs_lobby_dl_menu_find(_acts, "readytoggle") + 1;
        }
        else
        {
            var start = vs_lobby_dl_menu_find(_acts, "startgame");
            slot = (start >= 0) ? start : array_length(_acts);
        }
        array_insert(_acts, slot, { txt: lab, callback: "downloadchart" });
    }
    else if (have >= 0)
    {
        array_delete(_acts, have, 1);
        if (instance_exists(obj_multiplayer_lobby) && obj_multiplayer_lobby.cursor_pos >= array_length(_acts))
        {
            obj_multiplayer_lobby.cursor_pos = max(0, array_length(_acts) - 1);
        }
    }
}

function vs_lobby_dlbr_menu_apply(_acts)
{
    if (_acts == undefined || !is_array(_acts)) return;
    var want = vs_online_is_custom();
    var have = vs_lobby_dl_menu_find(_acts, "opendownloader");
    if (want)
    {
        if (have >= 0) return;
        var slot = vs_lobby_dl_menu_find(_acts, "choosesong");
        if (slot >= 0) slot += 1;
        else
        {
            slot = vs_lobby_dl_menu_find(_acts, "leavelobby");
            if (slot < 0) slot = array_length(_acts);
        }
        vs_lobby_menu_insert(_acts, slot, "Downloader", "opendownloader");
        return;
    }
    if (have >= 0)
    {
        array_delete(_acts, have, 1);
        if (instance_exists(obj_multiplayer_lobby) && obj_multiplayer_lobby.cursor_pos >= array_length(_acts))
        {
            obj_multiplayer_lobby.cursor_pos = max(0, array_length(_acts) - 1);
        }
    }
}

function vs_lobby_dl_menu_sync()
{
    if (!instance_exists(obj_multiplayer_lobby)) return;
    with (obj_multiplayer_lobby)
    {
        vs_lobby_dl_menu_apply(menu_actions_player);
        vs_lobby_dl_menu_apply(menu_actions_host);
        vs_lobby_dlbr_menu_apply(menu_actions_player);
        vs_lobby_dlbr_menu_apply(menu_actions_host);
    }
}
