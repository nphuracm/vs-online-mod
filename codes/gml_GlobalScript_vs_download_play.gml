// Scripted single-player counterpart to start_song. Supply a launch code or
// { song_id, difficulty, revision? } for a song the account can already read.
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
    var code = "";
    var song_id = "";
    var difficulty = "";
    var revision = "";
    if (is_string(_chart)) code = string_trim(_chart);
    if (is_struct(_chart))
    {
        song_id = struct_get_fallback(_chart, "song_id", "");
        difficulty = string_upper(vs_online_diff_api(struct_get_fallback(_chart, "difficulty", "")));
        revision = struct_get_fallback(_chart, "revision", "");
        if (is_string(song_id) && song_id != "" && vs_live_difficulty_slot(difficulty) >= 0)
            path = "/api/v1/songs/" + vs_online_url_encode(song_id);
    }
    if (path == "" && (code == "" || string_length(code) > 128))
    {
        if (done != undefined) done("error", "Supply a launch code or a song ID and difficulty.");
        return false;
    }
    var opts = struct_copy(_options);
    opts.clear_room = struct_get_fallback(opts, "clear_room", room) ?? room;
    opts.fail_room = struct_get_fallback(opts, "fail_room", opts.clear_room) ?? opts.clear_room;
    opts.quit_room = struct_get_fallback(opts, "quit_room", opts.fail_room) ?? opts.fail_room;
    var job = { opts: opts, done: done, phase: "settings", menu: undefined,
        sourceRoom: room, player: vs_online_player_id(), server: vs_online_server_url(),
        code: code, detail: path, sid: song_id, diff: difficulty, revision: revision };
    global.vs_programmatic_live = job;
    var launch = method(job, vs_download_play_begin);
    if (struct_get_fallback(opts, "skip_confirm", false)) launch(undefined);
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
    if (code != "")
    {
        vs_http_request_path("/api/v1/live/launch", true, "POST", "Content-Type: application/json\r\n",
            json_stringify({ code: code }), method(self, vs_download_play_redeemed), true, "", undefined, wanted);
        code = "";
    }
    else vs_http_request_path(detail, true, "GET", { Accept: "application/json" }, "",
        method(self, vs_download_play_catalog), true, "", undefined, wanted);
}

function vs_download_play_redeemed(_ok, _data, _status)
{
    if (!vs_download_play_current()) return;
    var grant = _ok && is_struct(_data) ? struct_get_fallback(_data, "grant", "") : "";
    if (!is_string(grant) || grant == "")
        vs_download_play_finish(self, "error", "This Download Play code is unavailable or expired.");
    else if (!vs_live_mount("/api/v1/live/launch/mount", undefined, "script", self, vs_download_play_staged, grant))
        vs_download_play_finish(self, "error", "Could not open Download Play.");
    else phase = "staging";
}

function vs_download_play_catalog(_ok, _data, _status)
{
    if (!vs_download_play_current()) return;
    var rev = _ok && is_struct(_data) ? struct_get_fallback(_data, "liveRevision", "") : "";
    var cid = _ok && is_struct(_data) ? struct_get_fallback(_data, "chartId", "") : "";
    if (cid == "" || rev == "" || (revision != "" && revision != rev))
        vs_download_play_finish(self, "error", "This chart revision is unavailable for Download Play.");
    else if (!vs_live_fetch(sid, cid, diff, rev, "script", self, vs_download_play_staged))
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
    if (!vs_live_start(_run, job.opts)) { vs_download_play_finish(job, "error", "Could not start Download Play."); return; }
    job.phase = "playing";
}

function vs_download_play_tick()
{
    // Optional mods can discover the API without depending on import order.
    if (!variable_global_exists("vs_download_play_api"))
        global.vs_download_play_api = { launch: vs_download_play, busy: vs_download_play_busy, cancel: vs_download_play_cancel };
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
