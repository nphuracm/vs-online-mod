// Scripted single-player counterpart to start_song. Supply a chart ID and difficulty
// for a chart the account can access, including unlisted songs.
// Like start_song, options include clear_room, fail_room and quit_room.
// The return value means accepted; on_done(status, message) runs later.
function vs_download_play(_chart, _options = {})
{
    var done = struct_get_fallback(_options, "on_done", undefined);
    var why = vs_live_block_reason();
    if (why == "" && (!vs_online_is_custom() || !vs_online_is_account())) why = "Sign in to VS Online first.";
    if (why == "" && (vs_live_session() != undefined || vs_download_play_job() != undefined
        || instance_exists(o_songselect_newconfirm) || instance_exists(vs_downloader_browser)
        || global.transition_occuring || vs_lobby_has_code())) why = "Download Play is busy.";
    if (why != "") { if (done != undefined) done("error", why); return false; }
    var path = "";
    var song_id = "";
    var difficulty = "";
    var revision = "";
    if (is_struct(_chart))
    {
        song_id = struct_get_fallback(_chart, "chart_id", struct_get_fallback(_chart, "song_id", ""));
        difficulty = string_upper(vs_online_diff_api(struct_get_fallback(_chart, "difficulty", "")));
        revision = struct_get_fallback(_chart, "revision", "");
        if (is_string(song_id) && song_id != "" && vs_live_difficulty_slot(difficulty) >= 0)
            path = "/api/v1/songs/" + vs_online_url_encode(song_id);
    }
    if (path == "")
    {
        if (done != undefined) done("error", "Supply a chart ID and difficulty.");
        return false;
    }
    var opts = struct_copy(_options);
    opts.clear_room = struct_get_fallback(opts, "clear_room", room) ?? room;
    opts.fail_room = struct_get_fallback(opts, "fail_room", opts.clear_room) ?? opts.clear_room;
    opts.quit_room = struct_get_fallback(opts, "quit_room", opts.fail_room) ?? opts.fail_room;
    var job = { opts: opts, done: done, phase: "settings", menu: undefined,
        sourceRoom: room, player: vs_online_player_id(), server: vs_online_server_url(),
        detail: path, sid: song_id, diff: difficulty, revision: revision };
    global.vs_programmatic_live = job;
    var launch = method(job, vs_download_play_begin);
    if (struct_get_fallback(opts, "full_confirm", false) || struct_get_fallback(opts, "skip_confirm", false)) launch(undefined);
    else job.menu = vs_song_preflight_create(launch, undefined, 0, "", method(job, vs_download_play_cancelled));
    return true;
}

function vs_download_play_job()
{
    return variable_global_exists("vs_programmatic_live") ? global.vs_programmatic_live : undefined;
}

function vs_download_play_busy()
{
    return vs_download_play_job() != undefined;
}

function vs_download_play_current()
{
    return self == vs_download_play_job() && room == sourceRoom && vs_online_is_custom()
        && player == vs_online_player_id() && server == vs_online_server_url();
}

function vs_download_play_finish(_job, _status, _why)
{
    if (_job != vs_download_play_job()) return;
    global.vs_programmatic_live = undefined;
    vs_song_preflight_close(_job.menu);
    var run = vs_live_session();
    if (run != undefined && run.context == _job) vs_live_discard();
    if (_job.done != undefined) _job.done(_status, _why);
}

function vs_download_play_cancelled()
{
    vs_download_play_finish(self, "cancelled", "");
}

function vs_download_play_cancel()
{
    var job = vs_download_play_job();
    if (job == undefined || job.phase == "playing") return false;
    vs_download_play_finish(job, "cancelled", "");
    return true;
}

function vs_download_play_begin(_unused)
{
    if (!vs_download_play_current()) return;
    menu = undefined;
    phase = "resolving";
    var wanted = method(self, vs_download_play_current);
    if (struct_get_fallback(opts, "full_confirm", false))
    {
        var needArt = !is_struct(struct_get_fallback(opts, "intro_mask", undefined));
        vs_download_play_describe(sid, diff, needArt, method(self, vs_download_play_catalog), revision);
        return;
    }
    vs_http_request_path(detail, true, "GET", { Accept: "application/json" }, "",
        method(self, vs_download_play_catalog), true, "", undefined, wanted);
}

function vs_download_play_catalog(_ok, _data, _status)
{
    if (!vs_download_play_current()) return;
    var rev = _ok && is_struct(_data) ? struct_get_fallback(_data, "liveRevision", "") : "";
    var cid = _ok && is_struct(_data) ? struct_get_fallback(_data, "chartId", "") : "";
    if (!_ok && struct_get_fallback(opts, "full_confirm", false))
        vs_download_play_finish(self, "error", "Chart preview failed (HTTP " + string(_status) + "). See vsonline.dl.log.");
    else if (cid == "" || rev == "" || (revision != "" && revision != rev))
        vs_download_play_finish(self, "error", "This chart revision is unavailable for Download Play.");
    else if (struct_get_fallback(opts, "full_confirm", false))
    {
        var slot = vs_live_difficulty_slot(diff);
        var selectable = struct_get_fallback(opts, "choose_difficulty", false);
        var slots = vs_live_confirm_slots(_data, selectable ? 4 : 5);
        if (!array_contains(slots, slot))
        {
            vs_download_play_finish(self, "error", "The selected difficulty is unavailable.");
            return;
        }
        if (!selectable) slots = [slot];
        var mask = struct_get_fallback(opts, "intro_mask", undefined);
        var info = _data;
        var jacketKey = struct_get_fallback(info, "coverKey", "");
        if (is_struct(mask))
        {
            jacketKey = "";
            info = { name: mask.name, artist: mask.artist, jacketArtist: mask.jacketArtist,
                charts: [{difficulty: diff, difficultyDisplay: mask.level, noteDesigner: mask.designer}] };
        }
        var row = vs_live_confirm_song(info, getGenericSong(-1), slots);
        row.jacket = is_struct(mask) ? song_obscured : song_generic;
        phase = "settings";
        revision = rev;
        chartId = cid;
        menu = vs_song_preflight_create(method(self, vs_download_play_confirm), row,
            slot, jacketKey, method(self, vs_download_play_cancelled));
        menu.lock_autoplay = true;
        menu.options_panel_height -= 22;
        menu.options_panel_y += 11;
        var decorate = struct_get_fallback(opts, "on_menu", undefined);
        if (decorate != undefined) decorate(menu);
    }
    else vs_download_play_stage(cid, rev);
}

function vs_download_play_confirm(_difficulty)
{
    if (!vs_download_play_current() || phase != "settings") return;
    menu = undefined;
    if (struct_get_fallback(opts, "choose_difficulty", false)) diff = string_upper(vs_online_diff_api(_difficulty));
    vs_download_play_stage(chartId, revision);
}

function vs_download_play_stage(_cid, _rev)
{
    if (!vs_live_fetch(sid, _cid, diff, _rev, "script", self, vs_download_play_staged))
        vs_download_play_finish(self, "error", "Could not open Download Play.");
    else phase = "staging";
}

function vs_download_play_staged(_run, _why)
{
    var job = _run.context;
    if (job != vs_download_play_job()) return;
    var current = method(job, vs_download_play_current);
    if (!current()) return;
    if (_why != "") { vs_download_play_finish(job, "error", _why); return; }
    _run.returnRoom = job.opts.fail_room;
    _run.allow_replay = struct_get_fallback(job.opts, "allow_replay", true);
    if (!vs_live_start(_run, job.opts)) { vs_download_play_finish(job, "error", "Could not start Download Play."); return; }
    job.phase = "playing";
}

function vs_download_play_describe(_sid, _diff, _art, _callback, _revision = "")
{
    var request = { callback: _callback, player: vs_online_player_id(), server: vs_online_server_url(),
        sid: _sid, diff: _diff, art: _art };
    var cached = _revision != "" && vs_media_jacket("preview/" + _sid + "/" + _diff + "/" + _revision) != -1;
    var path = "/api/v1/songs/" + vs_online_url_encode(_sid) + "/live?preview=1&difficulty="
        + vs_online_url_encode(string_lower(_diff)) + (_art && !cached ? "&art=1" : "");
    vs_online_get_json(path, true, method(request, vs_download_play_preview));
}

function vs_download_play_preview(_ok, _data, _status)
{
    var why = "";
    if (!_ok) why = "request failed";
    else if (!is_struct(_data)) why = "invalid response";
    else if (player != vs_online_player_id() || server != vs_online_server_url()) why = "account or server changed";
    else if (struct_get_fallback(_data, "id", "") != sid) why = "song ID mismatch";
    else if (struct_get_fallback(_data, "chartId", "") == "") why = "missing chart ID";
    else if (struct_get_fallback(_data, "liveRevision", "") == "") why = "missing revision";
    else if (!array_contains(vs_live_confirm_slots(_data, 5), vs_live_difficulty_slot(diff))) why = "difficulty unavailable";
    vs_songstore_log("Download Play: preview HTTP=" + string(_status) + " difficulty=" + string(diff)
        + " result=" + (why == "" ? "ok" : why));
    if (why != "")
    {
        callback(false, undefined, _status);
        return;
    }
    var key = "preview/" + sid + "/" + diff + "/" + _data.liveRevision;
    var bytes = struct_get_fallback(_data, "cover", "");
    if (art && is_string(bytes) && bytes != "" && vs_media_jacket(key) == -1)
    {
        var buf = buffer_base64_decode(bytes);
        if (buffer_exists(buf))
        {
            var spr = csm_vfs_image_load_sprite(buf, buffer_get_size(buf), 1, false, false, 0, 0);
            buffer_delete(buf);
            if (sprite_exists(spr)) vs_media_remember_jacket(key, spr);
            else show_debug_message("[Download Play] Could not decode preview jacket: " + key);
        }
    }
    _data.cover = undefined;
    _data.coverKey = art ? key : "";
    callback(true, _data, _status);
}

function vs_download_play_tick()
{
    // Optional mods can discover the API without depending on import order.
    if (!variable_global_exists("vs_download_play_api"))
        global.vs_download_play_api = { version: 3, describe: vs_download_play_describe,
            draw_catalog: vs_dlbr_draw_snapshot, launch: vs_download_play, busy: vs_download_play_busy, cancel: vs_download_play_cancel };
    var job = vs_download_play_job();
    if (job == undefined) return;
    if (job.phase == "playing")
    {
        var run = vs_live_session();
        if (run == undefined) vs_download_play_finish(job, "error", "Download Play ended unexpectedly.");
        else if (!instance_exists(o_transitionsong) && run.chart == undefined
            && (room == job.opts.clear_room || room == job.opts.fail_room || room == job.opts.quit_room))
        {
            if (run.failedLaunch) vs_download_play_finish(job, "error", "Could not load the chart or its audio.");
            else vs_download_play_finish(job, run.phase == "results" ? "complete" : "cancelled", "");
        }
        return;
    }
    var current = method(job, vs_download_play_current);
    if (!current()) vs_download_play_finish(job, "cancelled", "");
    else if (job.phase == "settings")
    {
        if (instance_exists(job.menu)) vs_song_preflight_tick(job.menu);
        else vs_download_play_finish(job, "cancelled", "");
    }
}
