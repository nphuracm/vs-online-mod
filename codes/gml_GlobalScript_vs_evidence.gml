function vs_evidence_begin(_recording)
{
    if (!vs_online_is_custom() || !vs_online_is_account()) return;
    var _run = vs_course_run();
    var _ctx = { server: vs_online_server_url(), player: vs_online_player_id(),
        recording: _recording, ready: false, queued: false, binding: undefined };
    if (vs_tournament_wp_active())
    {
        var _play = global.vs_tournament_wp_playing;
        _ctx.code = vs_tournament_wp_state().code;
        _ctx.binding = { round_id: _play.roundId, sha256: _play.sha256, request_id: _play.requestId };
        vs_online_score_log("Evidence: match bound round=" + string(_play.roundId) + " request=" + string(_play.requestId));
    }
    else if (_run != undefined)
    {
        if (_run.attempt == undefined) return;
        _ctx.binding = { attempt_id: _run.attempt.id, ordinal: _run.ordinal + 1,
            sha256: _run.prepared[_run.ordinal].pin.sha256 };
        vs_online_score_log("Evidence: course bound attempt=" + string(_run.attempt.id) + " stage=" + string(_run.ordinal + 1));
    }
    global.vs_evidence_capture = _ctx;
}

function vs_evidence_bind(_upload, _body)
{
    var _ctx = variable_global_exists("vs_evidence_capture") ? global.vs_evidence_capture : undefined;
    var _rid = sha1_string_utf8(_upload.player + "|" + string(date_current_datetime()) + "|" + string(get_timer()));
    var _extra = { requestId: _rid, gameplayDigest:_upload.gameplayDigest, gimmickOffsetMs:_upload.gimmickOffsetMs };
    if (is_struct(_ctx) && _ctx.server == _upload.server && _ctx.player == _upload.player
        && _ctx.binding == undefined && _ctx.recording.meta.song.chart_id == string(global.ch_load))
    {
        var _g = _ctx.recording.meta.settings.gauge;
        _extra.gauge = { model: _g.model, name: string(_g.name), index: _g.index, noFail: (_g.no_fail != 0) };
        _extra.outcome = (global.replay_capture_failed || (variable_global_exists("failed") && global.failed)) ? "failed" : "clear";
        if (_ctx.recording.sealed && _ctx.recording.meta.result.reason == "failed") _extra.outcome = "failed";
        _ctx.binding = { request_id: _rid, sha256: _upload.sha256, chart_id: _upload.chartId, difficulty: _upload.difficulty };
        _upload.capture = _ctx;
    }
    vs_online_score_log("Evidence: score request=" + _rid + " bound=" + string(struct_exists(_upload, "capture")));
    var _tail = json_stringify(_extra);
    return string_delete(_body, string_length(_body), 1) + "," + string_delete(_tail, 1, 1);
}

function vs_evidence_submit(_upload)
{
    if (_upload.server != vs_online_server_url() || _upload.player != vs_online_player_id())
    {
        vs_online_score_log("Evidence: score skipped after server or player change");
        return;
    }
    vs_http_request_path("/api/v1/charts/scores", true, "POST", "Content-Type: application/json\r\n",
        _upload.body, method(_upload, vs_evidence_score_done), true, "", "", undefined, _upload);
}

function vs_evidence_score_done(_ok, _data, _status)
{
    vs_online_score_log("Evidence: score response status=" + string(_status) + " capture=" + string(struct_exists(self, "capture")));
    if (_ok && is_struct(_data) && struct_exists(_data, "playId") && struct_exists(self, "capture"))
    {
        vs_online_score_log("Evidence: authorized play=" + string(_data.playId));
        self.capture.ready = true;
        vs_evidence_queue(self.capture);
    }
    vs_online_upload_score_done(_ok, _data, _status);
}

function vs_evidence_seal(_recording)
{
    var _ctx = global.vs_evidence_capture;
    if (!is_struct(_ctx) || _ctx.recording != _recording) return;
    vs_online_score_log("Evidence: sealed bound=" + string(is_struct(_ctx.binding)) + " ready=" + string(_ctx.ready));
    vs_evidence_queue(_ctx);
}

function vs_evidence_prefix(_server, _player)
{
    return "vsol-evidence/" + vs_course_outbox_key(_server, _player) + "-";
}

// The result request and cc cleanup can arrive in either order.
function vs_evidence_queue(_ctx)
{
    if (_ctx.queued || !_ctx.recording.sealed || !is_struct(_ctx.binding)) return;
    if (struct_exists(_ctx.binding,"attempt_id") && vs_online_url_encode(_ctx.binding.attempt_id) != _ctx.binding.attempt_id)
    {
        vs_online_score_log("Evidence: invalid course binding");
        return;
    }
    if (struct_exists(_ctx.binding,"round_id") && (vs_online_url_encode(_ctx.binding.round_id) != _ctx.binding.round_id
        || vs_online_url_encode(_ctx.code) != _ctx.code))
    {
        vs_online_score_log("Evidence: invalid match binding");
        return;
    }
    var _course = struct_exists(_ctx.binding, "attempt_id");
    var _match = struct_exists(_ctx.binding, "round_id");
    if (!_course && !_match && !_ctx.ready)
    {
        vs_online_score_log("Evidence: waiting for score receipt");
        return;
    }
    var _raw = -1;
    var _packed = -1;
    try
    {
        var _rec = _ctx.recording;
        if (_rec.meta.result.reason != "clear" && _rec.meta.result.reason != "failed")
        {
            vs_online_score_log("Evidence: skipped non-terminal recording");
            return;
        }
        var _copy = new Replay();
        _copy.meta = variable_clone(_rec.meta);
        _copy.blocks = _rec.blocks;
        _copy.frames = _rec.frames;
        _copy.ledger = _rec.ledger;
        _copy.decisions = _rec.decisions;
        _copy.changes = _rec.changes;
        _copy.sealed = true;
        _copy.meta.online = variable_clone(_ctx.binding);
        _copy.meta.online.gameplay_digest = _rec.meta.resources.digest;
        if (!directory_exists("vsol-evidence")) directory_create("vsol-evidence");
        var _path = vs_evidence_prefix(_ctx.server, _ctx.player);
        if (_match)
            _path += _ctx.code + "_" + _ctx.binding.round_id + "_match" + (_ctx.ready ? ".send" : ".stage");
        else if (_course)
            _path += _ctx.binding.attempt_id + "_" + string(_ctx.binding.ordinal) + (_ctx.ready ? ".send" : ".stage");
        else
            _path += _ctx.binding.request_id + ".send";
        if (replay_writer_submit(_rec, _copy, _path, false))
        {
            vs_online_score_log("Evidence: writer queued target=" + filename_ext(_path));
            _ctx.queued = true;
            return;
        }
        _raw = replay_serialize(_copy);
        if (_raw < 0)
        {
            vs_online_score_log("Evidence: serialization failed");
            return;
        }
        _packed = buffer_compress(_raw, 0, buffer_tell(_raw));
        if (_packed < 0)
        {
            vs_online_score_log("Evidence: compression failed");
            return;
        }
        buffer_save(_packed, _path + ".tmp");
        file_rename(_path + ".tmp", _path);
        _ctx.queued = file_exists(_path);
        vs_online_score_log("Evidence: synchronous save target=" + filename_ext(_path) + " saved=" + string(_ctx.queued));
    }
    catch (_err) { vs_online_score_log("Replay unavailable: " + string(_err)); }
    finally
    {
        if (_raw >= 0) buffer_delete(_raw);
        if (_packed >= 0) buffer_delete(_packed);
    }
}

function vs_evidence_course_ready(_item, _discard = false)
{
    vs_online_score_log("Evidence: resolve course attempt=" + string(_item.id) + " discard=" + string(_discard));
    var _ctx = variable_global_exists("vs_evidence_capture") ? global.vs_evidence_capture : undefined;
    if (is_struct(_ctx) && is_struct(_ctx.binding) && struct_get_fallback(_ctx.binding,"attempt_id","") == _item.id)
    {
        if (_discard) _ctx.binding = undefined;
        else _ctx.ready = true;
    }
    if (!_discard && variable_global_exists("vs_evidence_queue_state"))
        global.vs_evidence_queue_state.nextCheck = 0;
    var _prefix = vs_evidence_prefix(_item.server, _item.player) + _item.id + "_";
    for (var _i = 1; _i <= 12; _i++)
    {
        var _path = _prefix + string(_i);
        replay_writer_resolve(_path + ".stage", _discard);
        if (!file_exists(_path + ".stage")) continue;
        if (_discard) file_delete(_path + ".stage");
        else file_rename(_path + ".stage", _path + ".send");
    }
}

function vs_evidence_match_ready(_pending)
{
    var _ctx = variable_global_exists("vs_evidence_capture") ? global.vs_evidence_capture : undefined;
    if (!is_struct(_ctx) || !is_struct(_ctx.binding)
        || struct_get_fallback(_ctx.binding,"round_id","") != _pending.roundId)
    {
        vs_online_score_log("Evidence: no matching capture for accepted round=" + string(_pending.roundId));
        return;
    }
    vs_online_score_log("Evidence: authorize round=" + string(_pending.roundId));
    _ctx.ready = true;
    var _path = vs_evidence_prefix(_ctx.server, _ctx.player) + _ctx.code + "_" + _pending.roundId + "_match";
    replay_writer_resolve(_path + ".stage", false);
    if (file_exists(_path + ".stage")) file_rename(_path + ".stage", _path + ".send");
}

function vs_evidence_resume(_msg)
{
    var _ctx = variable_global_exists("vs_evidence_capture") ? global.vs_evidence_capture : undefined;
    if (!is_struct(_ctx) || !is_struct(_ctx.binding)
        || struct_get_fallback(_ctx.binding, "round_id", "") != _msg.roundId) return;
    var _tx = global.replay_tx;
    if (!is_struct(_tx) || _tx.source != _ctx.recording || !replay_uint(_msg.first, _tx.source.frames)) return;
    vs_lobby_log("Spectator: resume round=" + string(_msg.roundId) + " first=" + string(_msg.first) + " sealed=" + string(_msg.sealed));
    // Older relays only request continuation after accepting a header.
    if (struct_get_fallback(_msg, "needHeader", false))
    {
        vs_evidence_stream_reset();
        return;
    }
    _tx.hello = true;
    _tx.next_frame = _msg.first;
    _tx.finished = _msg.sealed;
}

function vs_evidence_stream_reset()
{
    if (!variable_global_exists("replay_tx") || !is_struct(global.replay_tx)) return;
    var _tx = global.replay_tx;
    if (!struct_get_fallback(_tx.source, "private_match", false)) return;
    if (_tx.next_frame > 0) show_debug_message("Spectator: reset nextFrame=" + string(_tx.next_frame));
    _tx.next_frame = 0;
    _tx.hello = false;
    _tx.finished = false;
}

function vs_evidence_stream_tick()
{
    if (!vs_tournament_wp_active() || !vs_ws_is_open() || !variable_global_exists("replay_tx")) return;
    var _tx = global.replay_tx;
    if (!is_struct(_tx) || _tx.finished || !struct_get_fallback(_tx.source, "private_match", false)) return;
    var _ctx = global.vs_evidence_capture;
    if (!is_struct(_ctx) || _ctx.recording != _tx.source || _ctx.code != vs_tournament_wp_state().code) return;
    var _round = _ctx.binding.round_id;
    if (string_byte_length(_round) != 36) return;
    repeat (3)
    {
        var _packet = replay_stream_poll(true);
        if (!is_struct(_packet)) return;
        var _kind = _packet.kind == "hello" ? 0 : (_packet.kind == "frames" ? 1 : 2);
        if (!variable_global_exists("vs_stream_body"))
            global.vs_stream_body = buffer_create(2048, buffer_grow, 1);
        var _body = global.vs_stream_body;
        buffer_seek(_body, buffer_seek_start, 0);
        replay_stream_encode(_body, _packet);
        if (buffer_tell(_body) > 524288) throw "Spectator batch too large.";
        var _packed = buffer_compress(_body, 0, buffer_tell(_body));
        if (_packed < 0) { vs_evidence_stream_reset(); return; }
        var _len = buffer_get_size(_packed);
        if (_len > 131072 - 27)
        {
            buffer_delete(_packed);
            _tx.finished = true;
            vs_online_score_log("Spectator batch too large");
            return;
        }
        var _wire = buffer_create(27 + _len, buffer_fixed, 1);
        buffer_write(_wire, buffer_text, "VSS2");
        if (!struct_exists(_ctx, "round_bytes")) {
            var _hex = string_lower(string_replace_all(_round, "-", ""));
            _ctx.round_bytes = [];
            for (var _i = 1; _i <= 32; _i += 2) {
                var _hi = string_pos(string_char_at(_hex, _i), "0123456789abcdef") - 1;
                var _lo = string_pos(string_char_at(_hex, _i + 1), "0123456789abcdef") - 1;
                array_push(_ctx.round_bytes, _hi * 16 + _lo);
            }
        }
        for (var _i = 0; _i < 16; _i++) buffer_write(_wire, buffer_u8, _ctx.round_bytes[_i]);
        buffer_write(_wire, buffer_u8, _kind);
        buffer_write(_wire, buffer_u32, _kind == 0 ? 0 : _packet.first);
        buffer_write(_wire, buffer_u16, _kind == 1 ? _packet.count : 0);
        buffer_copy(_packed, 0, _len, _wire, 27);
        buffer_delete(_packed);
        var _sent = network_send_raw(vs_ws_state().socket, _wire, 27 + _len);
        buffer_delete(_wire);
        if (_sent < 0) { vs_evidence_stream_reset(); return; }
    }
}

function vs_evidence_tick()
{
    vs_integrity_tick();
    try { vs_evidence_stream_tick(); }
    catch (_err) {
        if (is_struct(global.replay_tx)) global.replay_tx.finished = true;
        vs_online_score_log("Spectator stream stopped: " + string(_err));
    }
    if (!variable_global_exists("vs_evidence_queue_state"))
        global.vs_evidence_queue_state = { busy: false, nextCheck: 0, backoff: {},
            owner: "", pending: 0, sent: 0, rejected: 0, notice: "", untilMs: 0 };
    var _state = global.vs_evidence_queue_state;
    if (_state.busy || current_time < _state.nextCheck) return;
    _state.nextCheck = current_time + 3000;
    var _run = vs_course_run();
    if (instance_exists(cc) || (is_struct(_run) && !_run.terminal)) return;
    if (!vs_online_is_custom() || !vs_courses_signed_in() || !directory_exists("vsol-evidence"))
    {
        _state.owner = "";
        _state.notice = "";
        return;
    }
    var _server = vs_online_server_url();
    var _player = vs_online_player_id();
    var _prefix = vs_evidence_prefix(_server, _player);
    var _newBatch = _state.owner != _prefix || _state.pending == 0;
    if (_state.owner != _prefix) _state.notice = "";
    _state.owner = _prefix;
    // Only .send is authorised for upload. An accepted terminal course can
    // drain here even while its session still owns the results screen.
    var _file = "";
    _state.pending = 0;
    var _entry = file_find_first(_prefix + "*.send", 0);
    while (_entry != "")
    {
        if (string_ends_with(_entry, ".send"))
        {
            _state.pending++;
            if (_file == "" && struct_get_fallback(_state.backoff, _entry, 0) <= current_time) _file = _entry;
        }
        _entry = file_find_next();
    }
    file_find_close();
    if (_file == "") return;
    if (_newBatch)
    {
        _state.sent = 0;
        _state.rejected = 0;
    }
    var _path = "vsol-evidence/" + _file;
    var _key = string_copy(_path, string_length(_prefix) + 1, string_length(_path) - string_length(_prefix) - 5);
    var _parts = string_split(_key, "_");
    var _route = "/plays/" + vs_online_url_encode(_parts[0]);
    if (array_length(_parts) == 2)
        _route = "/course-attempts/" + vs_online_url_encode(_parts[0]) + "/stages/" + vs_online_url_encode(_parts[1]);
    if (array_length(_parts) == 3 && _parts[2] == "match")
        _route = "/matches/" + vs_online_url_encode(_parts[0]) + "/rounds/" + vs_online_url_encode(_parts[1]);
    var _buf = buffer_load(_path);
    if (_buf < 0)
    {
        vs_evidence_retry(_state, _file, "Local read failed");
        return;
    }
    var _headers = {};
    variable_struct_set(_headers, "Content-Type", "application/octet-stream");
    _state.busy = true;
    _state.notice = "Uploading";
    var _job = { path: _path, filename: _file, buf: _buf, server: _server, player: _player };
    vs_online_score_log("Replay queued " + _file + " pending=" + string(_state.pending));
    vs_http_request_path("/api/v1" + _route + "/replay?codec=zlib", true, "PUT", _headers, _buf,
        method(_job, vs_evidence_done), true, "", 60000, undefined, _job, true);
}

function vs_evidence_retry(_state, _file, _why)
{
    variable_struct_set(_state.backoff, _file, current_time + 60000);
    _state.notice = "Retry pending: " + _why;
    _state.untilMs = current_time + 6000;
    vs_online_score_log("Replay retry in 60s " + _file + ": " + _why);
}

function vs_evidence_done(_ok, _data, _status)
{
    buffer_delete(self.buf);
    var _state = global.vs_evidence_queue_state;
    _state.busy = false;
    _state.nextCheck = current_time + 500;
    _state.untilMs = current_time + 5000;
    var _retry = self.path + ".retry.txt";
    if (_ok && is_struct(_data) && struct_get_fallback(_data, "replayStatus", "") == "available")
    {
        file_delete(self.path);
        if (file_exists(self.path))
        {
            vs_evidence_retry(_state, self.filename, "Uploaded; local cleanup failed");
            return;
        }
        _state.sent++;
        _state.notice = "Uploaded";
        vs_online_score_log("Replay available " + self.filename);
    }
    else
    {
        var _why = vs_online_upload_score_why(_data, _status);
        if (_status < 0) _why = "Network, timeout or cancelled (" + string(_status) + ")";
        else if (_ok) _why = "Missing upload receipt (http " + string(_status) + ")";
        _why = string_copy(string_replace_all(string_replace_all(_why, "\r", " "), "\n", " "), 1, 200);
        vs_online_score_log("Evidence: upload not confirmed status=" + string(_status));
        var _permanent = _status == 400 || _status == 409 || _status == 413;
        var _rejected = self.path + ".rejected";
        if (_permanent) file_rename(self.path, _rejected);
        var _moved = _permanent && !file_exists(self.path) && file_exists(_rejected);
        var _file = file_text_open_write(_moved ? _rejected + ".txt" : _retry);
        if (_file >= 0)
        {
            file_text_write_string(_file, _why);
            file_text_close(_file);
        }
        if (!_moved)
        {
            vs_evidence_retry(_state, self.filename, _why);
            return;
        }
        _state.rejected++;
        _state.notice = "Rejected: " + _why;
        vs_online_score_log("Replay rejected " + self.filename + ": " + _why);
    }
    if (file_exists(_retry)) file_delete(_retry);
    if (struct_exists(_state.backoff, self.filename)) variable_struct_remove(_state.backoff, self.filename);
    _state.pending = max(0, _state.pending - 1);
}

function vs_evidence_progress()
{
    if (!variable_global_exists("vs_evidence_queue_state") || instance_exists(cc)) return "";
    var _q = global.vs_evidence_queue_state;
    if (_q.notice == "" || (!_q.busy && current_time >= _q.untilMs)) return "";
    var _run = vs_course_run();
    if (is_struct(_run) && !_run.terminal) return "";
    var _text = "Replay: " + string(_q.sent) + " sent, " + string(_q.pending) + " pending";
    if (_q.rejected > 0) _text += ", " + string(_q.rejected) + " rejected";
    return _text + "  |  " + string_copy(_q.notice, 1, 56);
}
