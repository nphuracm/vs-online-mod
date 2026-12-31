function vs_course_outbox_key(_server, _player)
{
    return sha1_string_utf8(_server + "|" + _player);
}

function vs_course_trace_string(_events)
{
    var buf = buffer_create(array_length(_events) + 1, buffer_fixed, 1);
    if (buf < 0) return "";
    for (var i = 0; i < array_length(_events); i++) buffer_write(buf, buffer_u8, 48 + _events[i]);
    buffer_write(buf, buffer_u8, 0);
    buffer_seek(buf, buffer_seek_start, 0);
    var data = buffer_read(buf, buffer_string);
    buffer_delete(buf);
    return data;
}

function vs_course_queue_result(_run)
{
    var attempt = _run.attempt;
    if (attempt == undefined || !_run.terminal) return false;
    var traces = [];
    for (var i = 0; i < array_length(_run.records); i++)
    {
        var pin = _run.prepared[i].pin;
        var stage = _run.records[i];
        var stream = vs_course_trace_string(stage.events);
        if (string_length(stream) != stage.count)
        {
            vs_online_score_log("Course: trace length mismatch attempt=" + string(attempt.id) + " stage=" + string(i + 1));
            return false;
        }
        array_push(traces, { ordinal: i + 1, chartId: pin.chartId, slot: pin.slot, sha256: pin.sha256,
            gameplayDigest: stage.gameplayDigest, gimmickOffsetMs: stage.gimmickOffsetMs,
            liveRevision: pin.liveRevision, length: stage.count, judgments: stream });
    }
    var dir = "vsol-course-outbox/";
    if (!directory_exists(dir)) directory_create(dir);
    var path = dir + vs_course_outbox_key(attempt.server, attempt.player) + "-" + attempt.id + ".json";
    if (file_exists(path)) return true;
    var data = json_stringify({ id: attempt.id, server: attempt.server, player: attempt.player,
        expiresLocal: attempt.expiresLocal, body: json_stringify({ stages: traces }) });
    var temporary = path + ".tmp";
    var fw = file_text_open_write(temporary);
    if (fw < 0)
    {
        vs_online_score_log("Course: outbox write open failed attempt=" + string(attempt.id));
        return false;
    }
    file_text_write_string(fw, data);
    file_text_close(fw);
    file_rename(temporary, path);
    return file_exists(path);
}

function vs_course_outbox_state()
{
    if (!variable_global_exists("vs_course_outbox"))
        global.vs_course_outbox = { busy: false, nextCheck: 0, backoff: {}, last: undefined, scanKey: "", scanOffset: 0 };
    return global.vs_course_outbox;
}

function vs_course_outbox_tick()
{
    if (!vs_online_is_custom() || !vs_courses_signed_in()) return;
    var run = vs_course_run();
    if (run != undefined && !run.terminal) return;
    var state = vs_course_outbox_state();
    if (state.busy || current_time < state.nextCheck) return;
    state.nextCheck = current_time + 3000;
    if (!directory_exists("vsol-course-outbox/")) return;
    var server = vs_online_server_url();
    var player = vs_online_player_id();
    var key = vs_course_outbox_key(server, player);
    if (state.scanKey != key)
    {
        state.scanKey = key;
        state.scanOffset = 0;
    }
    // Reopen the shared file search each tick. Skip names only, keeping
    // JSON reads bounded even when the first page contains unusable files.
    var rel = file_find_first("vsol-course-outbox/" + key + "-*.json", 0);
    for (var skip = 0; skip < state.scanOffset && rel != ""; skip++)
        rel = file_find_next();
    var paths = [];
    while (rel != "" && array_length(paths) < 128)
    {
        array_push(paths, "vsol-course-outbox/" + rel);
        rel = file_find_next();
    }
    file_find_close();
    // A changed directory can move entries across pages. Wrap at EOF.
    state.scanOffset = rel == "" ? 0 : state.scanOffset + array_length(paths);
    for (var i = 0; i < array_length(paths); i++)
    {
        var path = paths[i];
        var last = struct_get_fallback(state.backoff, path, undefined);
        if (last != undefined && current_time < last.at) continue;
        var item = vs_csm_read_json_file(path);
        if (!is_struct(item) || struct_get_fallback(item, "server", "") != server ||
            struct_get_fallback(item, "player", "") != player || !is_string(struct_get_fallback(item, "id", undefined)) ||
            !is_string(struct_get_fallback(item, "body", undefined)) || !is_real(struct_get_fallback(item, "expiresLocal", undefined))) continue;
        item.path = path;
        if (date_current_datetime() >= item.expiresLocal)
        {
            vs_online_score_log("Course: expired attempt=" + string(item.id));
            vs_course_outbox_end(item, "Course attempt expired", undefined);
            continue;
        }
        if (vs_online_token_stale())
        {
            vs_online_refresh_me(undefined);
            state.nextCheck = current_time + 15000;
            return;
        }
        state.busy = true;
        var endpoint = "/api/v1/course-attempts/" + vs_online_url_encode(item.id) + "/result";
        vs_online_score_log("Course: submitting attempt=" + string(item.id));
        vs_course_request(server, endpoint, "PUT", item.body, method(item, vs_course_outbox_done));
        return;
    }
}

function vs_course_outbox_done(_ok, _reply, _status)
{
    var state = vs_course_outbox_state();
    state.busy = false;
    var result = is_struct(_reply) ? struct_get_fallback(_reply, "result", undefined) : undefined;
    var points = is_struct(result) ? struct_get_fallback(result, "score", undefined) : undefined;
    if (_ok && vs_course_is_number(points))
    {
        vs_online_score_log("Course: accepted attempt=" + string(self.id));
        vs_evidence_course_ready(self);
        vs_course_outbox_end(self, "Accepted: " + string(points), points);
        return;
    }
    if (_status < 400 || _status == 401 || _status == 408 || _status == 429 || _status >= 500)
    {
        var previous = struct_get_fallback(state.backoff, self.path, undefined);
        var delay = previous == undefined ? 5000 : min(previous.delay * 2, 120000);
        vs_online_score_log("Course: retry attempt=" + string(self.id) + " status=" + string(_status) + " delayMs=" + string(delay));
        variable_struct_set(state.backoff, self.path, { delay: delay, at: current_time + delay });
        return;
    }
    vs_online_score_log("Course: rejected attempt=" + string(self.id) + " status=" + string(_status));
    vs_course_outbox_end(self, struct_get_fallback(_reply, "message", "Course result rejected (" + string(_status) + ")"), undefined);
}

function vs_course_outbox_end(_item, _message, _accepted)
{
    if (_accepted == undefined) vs_evidence_course_ready(_item, true);
    file_delete(_item.path);
    var state = vs_course_outbox_state();
    variable_struct_remove(state.backoff, _item.path);
    state.last = { id: _item.id, player: _item.player, server: _item.server, message: _message };
    var run = vs_course_run();
    if (run != undefined && run.attempt != undefined && run.attempt.id == _item.id && run.attempt.server == _item.server && run.attempt.player == _item.player)
    {
        run.submission = _message;
        if (_accepted != undefined)
        {
            run.points = _accepted;
            with (o_2023results)
            {
                course_results.acc_score = _accepted;
                if (!showing_song_results) { acc_score = _accepted; displayed_acc_score = _accepted; }
            }
        }
    }
}

function vs_course_restart_ranked(_run)
{
    if (_run.attempt.server != vs_online_server_url() || _run.attempt.player != vs_online_player_id())
    {
        vs_course_return("Sign in again to restart the course");
        return;
    }
    _run.restarting = true;
    global.paused = true;
    var job = { old: _run, server: _run.attempt.server, player: _run.attempt.player };
    var path = vs_courses_revision_path(_run.course.id, _run.course.revisionId);
    vs_course_post_attempt(job.server, path, method(job, vs_course_restart_done));
}

function vs_course_restart_done(_ok, _data, _status)
{
    var run = vs_course_run();
    if (run == undefined || run != old) return;
    if (!_ok || !is_struct(_data) || server != vs_online_server_url() || player != vs_online_player_id())
    {
        vs_course_return("Could not restart the course");
        return;
    }
    var attempt = { id: _data.attemptId, player: player, server: server, expiresAt: _data.expiresAt,
        expiresLocal: date_current_datetime() + 1 };
    vs_course_reset();
    vs_course_start(run.course, run.prepared, attempt);
    global.paused = true;
}
