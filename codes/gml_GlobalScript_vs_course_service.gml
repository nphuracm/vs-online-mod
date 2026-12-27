function vs_course_request(_server, _path, _verb, _body, _done, _wanted = undefined)
{
    // Snapshot credentials and origin together. The generic path queue resolves
    // its origin and token at send time, which is unsafe for a queued result.
    var headers = {};
    variable_struct_set(headers, "Content-Type", "application/json");
    if (vs_online_token() != "") variable_struct_set(headers, "Authorization", "Bearer " + vs_online_token());
    vs_http_request_ex(_server + _path, _verb, headers, _body, _done, true, "", "", "", _wanted);
}

function vs_courses_request_context()
{
    return { ui: id, generation: screen_generation, server: vs_online_server_url(), player: vs_online_player_id(), selection: selection_generation };
}

function vs_courses_callback_valid(_job, _checkSelection = true)
{
    var ui = _job.ui;
    if (!instance_exists(ui)) return false;
    return ui.object_index == vs_course_browser && !ui.leaving && ui.screen_generation == _job.generation &&
        _job.server == vs_online_server_url() && _job.player == vs_online_player_id() &&
        (!_checkSelection || ui.selection_generation == _job.selection);
}

function vs_courses_wants_detail()
{
    return vs_courses_callback_valid(self);
}

function vs_courses_wants_catalog()
{
    var job = self;
    if (!vs_courses_callback_valid(job, false)) return false;
    // The published default and drafts tabs can be reopened. A superseded
    // published search cannot, so drop its queued requests.
    var target = job.ui;
    return job.tab == target.published_default || job.tab == target.published_tab || job.tab == target.drafts_tab;
}

function vs_courses_revision_path(_id, _rev)
{
    return "/api/v1/courses/" + vs_online_url_encode(_id) + "/revisions/" + vs_online_url_encode(_rev);
}

function vs_courses_fetch_catalog(_reload = false, _retry_suppressed = false)
{
    if (!online) return;
    var tab = catalog_tab;
    if (tab.draft && !vs_courses_signed_in())
    {
        tab.status = "Sign in to see drafts";
        catalog_status = tab.status;
        return;
    }
    if (tab.loading)
    {
        if (_reload && !tab.loadingFirst) tab.refreshQueued = true;
        if (_retry_suppressed) tab.retrySuppressed = true;
        return;
    }
    if (_reload)
    {
        tab.refreshQueued = false;
        if (_retry_suppressed || tab.retrySuppressed) tab.suppressed = {};
        tab.retrySuppressed = false;
    }
    var job = vs_courses_request_context();
    job.tab = tab;
    job.first = _reload;
    job.offset = _reload ? 0 : tab.offset;
    job.cursor = _reload ? "" : tab.cursor;
    tab.loading = true;
    tab.loadingFirst = job.first;
    tab.status = "Loading online courses...";
    catalog_status = tab.status;
    var endpoint = "/api/v1/studio/courses/drafts";
    if (!tab.draft)
    {
        // Offset is also sent so default browsing still works on older servers.
        endpoint = "/api/v1/courses?limit=40&offset=" + string(job.offset) + "&cursor=" +
            vs_online_url_encode(job.cursor) + "&sort=" + vs_courses_sort_key(tab.sort);
        if (tab.query != "") endpoint += "&q=" + vs_online_url_encode(tab.query);
    }
    vs_course_request(job.server, endpoint, "GET", "", method(job, vs_courses_on_catalog), method(job, vs_courses_wants_catalog));
}

function vs_courses_on_catalog(_ok, _data, _status)
{
    if (!vs_courses_wants_catalog()) return;
    var job = self;
    var tab = job.tab;
    with (job.ui)
    {
        tab.loading = false;
        var previous_count = array_length(tab.cards);
        var refreshed = _ok && is_struct(_data) && is_array(struct_get_fallback(_data, "items", undefined));
        if (refreshed && !tab.draft && (tab.query != "" || tab.sort != 0) && !struct_exists(_data, "nextCursor"))
        {
            refreshed = false;
            tab.status = "Server update needed";
        }
        else if (refreshed) vs_courses_store_catalog(tab, job, _data);
        else if (_status == 401) tab.status = "Sign in again | F5";
        else if (_status == 404) tab.status = "Courses offline | F5";
        else if (_status == 429) tab.status = "Catalog rate limited | F5 later";
        else tab.status = "Catalog error | F5";

        // Keep results for the tab that requested them, even if it is hidden.
        // Only the visible tab may change the reel or its current selection.
        if (tab != catalog_tab) return;
        if (tab.refreshQueued)
        {
            vs_courses_fetch_catalog(true);
            return;
        }
        catalog_status = tab.status;
        if (!refreshed) return;
        var added = array_length(tab.cards) - (job.first ? 0 : previous_count);
        if (job.first || previous_count == 0)
        {
            var restoring = selection_generation == catalog_view_generation;
            var wanted = restoring ? catalog_restore : vs_courses_catalog_selection();
            vs_courses_apply_catalog(wanted);
            if (restoring && added == 0) catalog_view_generation = selection_generation;
        }
        else
        {
            for (var i = previous_count; i < array_length(tab.cards); ++i) array_push(catalog, tab.cards[i]);
        }
        // Older servers page over unavailable rows as well. Keep advancing even
        // if there is no selectable online card to drive right-scroll paging.
        if (added == 0 && tab.more) vs_courses_fetch_catalog();
    }
}

function vs_courses_store_catalog(_tab, _job, _data)
{
    if (_job.first)
    {
        _tab.cards = [];
        _tab.seen = {};
    }
    var items = _data.items;
    for (var i = 0; i < array_length(items); ++i)
    {
        var row = items[i];
        if (!is_struct(row)) continue;
        var card;
        if (_tab.draft)
        {
            if (!is_struct(struct_get_fallback(row, "draft", undefined))) continue;
            var title = row.draft.title == "" ? "Untitled draft" : row.draft.title;
            var chartIds = struct_get_fallback(row.draft, "chartIds", undefined);
            var count = is_array(chartIds) ? array_length(chartIds) : 0;
            card = { id: row.id, revisionId: "draft/" + row.id, title: title, draft: true,
                description: struct_get_fallback(row.draft, "description", ""),
                jackets: [], durationMs: 0, stageCount: count, art: undefined };
        }
        else
        {
            var revision = struct_get_fallback(row, "currentRevision", "");
            if (revision == "" || struct_exists(_tab.suppressed, revision) || struct_get_fallback(row, "available", true) == false) continue;
            var jackets = struct_get_fallback(row, "jackets", []);
            card = { id: row.id, revisionId: revision, title: row.title,
                description: struct_get_fallback(row, "description", ""),
                durationMs: struct_get_fallback(row, "durationMs", 0),
                jackets: jackets, stageCount: array_length(jackets), art: undefined };
        }
        if (struct_exists(_tab.seen, card.revisionId)) continue;
        variable_struct_set(_tab.seen, card.revisionId, true);
        array_push(_tab.cards, card);
    }
    _tab.loaded = true;
    _tab.offset = _job.offset + array_length(items);
    _tab.cursor = struct_get_fallback(_data, "nextCursor", "");
    _tab.more = !_tab.draft && (struct_exists(_data, "nextCursor") ? _tab.cursor != "" && _tab.cursor != _job.cursor : array_length(items) == 40);
    _tab.status = "";
    if (array_length(_tab.cards) == 0 && !_tab.more)
        _tab.status = _tab.draft ? "No saved drafts" : (_tab.query == "" ? "No playable online courses" : "No playable online matches");
}

function vs_courses_hide_revision(_tab, _revision)
{
    variable_struct_set(_tab.suppressed, _revision, true);
    for (var i = array_length(_tab.cards) - 1; i >= 0; --i)
        if (_tab.cards[i].revisionId == _revision) array_delete(_tab.cards, i, 1);
    _tab.refreshQueued = true;
}

function vs_courses_stale_selection()
{
    var wanted = vs_courses_catalog_selection();
    vs_courses_hide_revision(published_default, wanted.revision);
    if (published_tab != published_default) vs_courses_hide_revision(published_tab, wanted.revision);
    // Clear the selection before queuing the reload. A late detail/board
    // callback for the removed card must not update the new selection.
    vs_courses_apply_catalog(wanted);
    catalog_restore = wanted;
    catalog_view_generation = selection_generation;
    notice = "Revision no longer playable";
    notice_until = current_time + 4500;
    vs_courses_fetch_catalog(true);
}

function vs_courses_error_key(_data)
{
    return is_struct(_data) ? struct_get_fallback(_data, "error", "") : "";
}

function vs_courses_find_card(_revision)
{
    if (_revision == "") return -1;
    for (var i = 0; i < array_length(catalog); ++i)
        if (catalog[i].revisionId == _revision) return i;
    return -1;
}

function vs_courses_select(_index, _savedPage = 0)
{
    catalog_index = _index;
    starting = false;
    selection_generation++;
    page = 0;
    detail_fetch_at = 0;
    lineup_pages = 0;
    description_pages = 0;
    description_lines = [];
    detail_status = "";
    board = undefined;
    course = _index < 0 ? undefined : struct_get_fallback(catalog[_index], "localCourse", undefined);
    if (course != undefined)
    {
        vs_courses_reset_preflight();
        page = clamp(_savedPage, 0, vs_courses_page_count() - 1);
    }
    vs_courses_save_selection();
    if (_index < 0 || course != undefined) return;
    var card = catalog[_index];
    detail_saved_page = _savedPage;
    if (struct_get_fallback(card, "draft", false))
    {
        if (!vs_courses_use_cached_preview(card)) detail_fetch_at = current_time + 350;
        return;
    }
    detail_status = "Loading course...";
    detail_fetch_at = current_time + 100;
}

function vs_courses_fetch_detail()
{
    detail_fetch_at = 0;
    var choice = catalog[catalog_index];
    if (struct_get_fallback(choice, "draft", false))
    {
        vs_courses_fetch_draft_preview(choice);
        return;
    }
    var job = vs_courses_request_context();
    job.savedPage = detail_saved_page;
    var path = vs_courses_revision_path(choice.id, choice.revisionId);
    vs_course_request(job.server, path, "GET", "", method(job, vs_courses_on_revision), method(job, vs_courses_wants_detail));
}

// Keep the preview cooldown across room visits, scoped to this server and player.
function vs_courses_draft_retry_at()
{
    var cooldown = struct_get_fallback(global.vs_course_screen, "draftCooldown", undefined);
    if (cooldown == undefined || cooldown.server != screen_server || cooldown.player != screen_player) return 0;
    return cooldown.retryAt;
}

function vs_courses_wants_draft_preview()
{
    // Finish at most one preview at a time. Its response can still populate
    // the card cache if the player moves away while it is in flight.
    return vs_courses_callback_valid(self, false);
}

function vs_courses_use_cached_preview(_card)
{
    // Cards live with this catalog; F5 or a fresh catalog discards previews.
    var preview = struct_get_fallback(_card, "preview", undefined);
    if (preview == undefined) return false;
    vs_courses_apply_draft_preview(preview);
    return true;
}

function vs_courses_fetch_draft_preview(_card)
{
    if (vs_courses_use_cached_preview(_card)) return;
    var retry = vs_courses_draft_retry_at();
    if (current_time < retry)
    {
        detail_status = "Preview limit | Retry in " + string(ceil((retry - current_time) / 1000)) + "s";
        detail_fetch_at = min(retry, current_time + 1000);
        return;
    }
    detail_status = "Checking draft preview...";
    if (draft_preview_job != undefined)
    {
        detail_fetch_at = current_time + 100;
        return;
    }
    var job = vs_courses_request_context();
    job.card = _card;
    draft_preview_job = job;
    var endpoint = "/api/v1/studio/courses/drafts/" + vs_online_url_encode(_card.id) + "/preview";
    vs_course_request(job.server, endpoint, "GET", "", method(job, vs_courses_on_draft), method(job, vs_courses_wants_draft_preview));
}

function vs_courses_on_draft(_ok, _data, _status)
{
    var job = self;
    if (_status == 429 && job.server == vs_online_server_url() && job.player == vs_online_player_id())
    {
        var retry = current_time + vs_http_retry_ms(""); // The server sends Retry-After.
        global.vs_course_screen.draftCooldown = { server: job.server, player: job.player, retryAt: retry };
    }
    if (!vs_courses_callback_valid(job, false)) return;
    var valid = _ok && is_struct(_data) && is_string(struct_get_fallback(_data, "digest", undefined));
    if (valid) job.card.preview = _data;
    with (job.ui)
    {
        draft_preview_job = undefined;
        if (catalog_index < 0 || catalog[catalog_index] != job.card) return;
        detail_fetch_at = 0;
        if (valid) vs_courses_apply_draft_preview(_data);
        else if (_status == 429) vs_courses_fetch_draft_preview(job.card);
        else detail_status = _status == 401 ? "Sign in again | F5" : "Could not load draft | F5";
    }
}

function vs_courses_apply_draft_preview(_data)
{
    if (_data.digest == "")
    {
        var issues = struct_get_fallback(_data, "problems", []);
        detail_status = array_length(issues) > 0 ? issues[0] : "Edit this draft in Studio";
        return;
    }
    var revision = { course: { id: _data.id, title: _data.title },
        revision: { id: "draft/" + _data.digest, ruleset: 1 },
        author: "you (practice draft)", available: true, draft: true,
        stages: _data.stages, jackets: _data.jackets, gauge: _data.gauge };
    vs_courses_apply_revision(revision, detail_saved_page);
}

function vs_courses_on_revision(_ok, _data, _status)
{
    var job = self;
    if (!vs_courses_callback_valid(job)) return;
    with (job.ui)
    {
        if (_status == 429)
        {
            detail_status = "Revision rate limited | F5 later";
            return;
        }
        if ((_ok && is_struct(_data) && struct_get_fallback(_data, "available", true) == false) ||
            (_status == 404 && vs_courses_error_key(_data) == "course_not_found"))
        {
            vs_courses_stale_selection();
            return;
        }
        vs_courses_apply_revision(_ok ? _data : undefined, job.savedPage);
    }
}

function vs_courses_apply_revision(_data, _savedPage)
{
    if (!is_struct(_data) || !is_array(struct_get_fallback(_data, "stages", undefined)))
    {
        detail_status = "Could not load course | F5 to retry";
        return;
    }
    var pins = [];
    var duration = 0;
    var slots = vs_lobby_wp_difficulties();
    for (var i = 0; i < array_length(_data.stages); i++)
    {
        var item = _data.stages[i];
        if (!is_struct(item) || !vs_lobby_wp_has_slot(struct_get_fallback(item, "slot", -1)))
        {
            array_push(pins, { cid: "Unavailable chart", redacted: true, slot: 0, difficulty: "" });
            continue;
        }
        var files = [];
        if (is_struct(struct_get_fallback(item, "files", undefined)))
        {
            var names = struct_get_names(item.files);
            for (var j = 0; j < array_length(names); j++)
                array_push(files, { name: names[j], sha256: variable_struct_get(item.files, names[j]) });
        }
        duration += item.durationMs;
        array_push(pins, { cid: item.chartSlug, chartId: item.chartId, songId: item.songId, slot: item.slot,
            difficulty: slots[item.slot], label: item.difficulty, display: item.difficultyDisplay, name: item.name,
            sha256: item.sha256, gameplayDigest: item.gameplayDigest, liveRevision: struct_get_fallback(item, "liveRevision", ""),
            audioAsset: struct_get_fallback(item, "audioAsset", ""),
            expected: item.judgmentCount, seconds: item.durationMs / 1000, files: files });
    }
    // Draft previews omit the course description. Fall back to the catalog
    // card, which carries it for both drafts and published courses.
    var details = struct_get_fallback(_data, "course", undefined);
    var description = is_struct(details) ? struct_get_fallback(details, "description", "") : "";
    if (description == "" && catalog_index >= 0)
        description = struct_get_fallback(catalog[catalog_index], "description", "");
    course = { id: _data.course.id, revisionId: _data.revision.id, title: _data.course.title,
        author: struct_get_fallback(_data, "author", "VS Online"), gauge: _data.gauge,
        canViewLeaderboard: struct_get_fallback(_data, "canViewLeaderboard", true),
        description: description, stages: pins, ranked: !struct_get_fallback(_data, "draft", false),
        available: _data.available && _data.revision.ruleset == 1 };
    var card = catalog[catalog_index];
    card.title = course.title;
    card.description = description;
    card.jackets = struct_get_fallback(_data, "jackets", []);
    card.art = undefined;
    card.durationMs = duration;
    card.stageCount = array_length(pins);
    card.available = course.available;
    if (!course.ranked)
    {
        card.localBestKey = course.revisionId;
        card.bestKnown = true;
    }
    detail_status = "";
    vs_courses_reset_preflight();
    page = clamp(_savedPage, 0, vs_courses_page_count() - 1);
    vs_courses_save_selection();
    if (course.ranked && !vs_courses_has_board())
    {
        card.best = undefined;
        card.bestKnown = false;
    }
    if (vs_courses_has_board())
    {
        var request = vs_courses_request_context();
        var path = vs_courses_revision_path(card.id, card.revisionId);
        vs_course_request(request.server, path + "/scores?limit=9", "GET", "",
            method(request, vs_courses_on_board), method(request, vs_courses_wants_detail));
    }
}

function vs_courses_board_record(_row)
{
    if (!is_struct(_row)) return undefined;
    var points = struct_get_fallback(_row, "score", undefined);
    if (!vs_course_is_number(points) || !(points >= 0)) return undefined;
    return { points: points, failureStage: struct_get_fallback(_row, "failureStage", 0),
        rank: struct_get_fallback(_row, "rank", 0), name: struct_get_fallback(_row, "name", "Player") };
}

function vs_courses_on_board(_ok, _data, _status)
{
    if (!vs_courses_callback_valid(self)) return;
    var target = ui;
    with (target)
    {
        board = _ok && is_struct(_data) ? _data : { error: "Board unavailable" };
        if (struct_get_fallback(board, "hidden", false))
        {
            course.canViewLeaderboard = false;
            catalog[catalog_index].best = undefined;
            catalog[catalog_index].bestKnown = false;
            page = min(page, vs_courses_page_count() - 1);
            return;
        }
        if (is_array(struct_get_fallback(board, "items", undefined)) && vs_courses_signed_in())
        {
            var card = catalog[catalog_index];
            card.best = vs_courses_board_record(struct_get_fallback(board, "best", undefined));
            card.bestKnown = true;
        }
    }
}

function vs_courses_signed_in()
{
    var cfg = vs_online_get_config();
    return vs_online_token() != "" && vs_online_player_id() != "" &&
        (struct_get_fallback(cfg, "refresh_token", "") != "" || struct_get_fallback(cfg, "email", "") != "");
}

function vs_courses_request_attempt()
{
    var job = vs_courses_request_context();
    job.path = vs_courses_revision_path(course.id, course.revisionId);
    job.prepared = prepared;
    job.course = course;
    starting = true;
    if (vs_online_token_stale())
    {
        detail_status = "Refreshing sign-in...";
        vs_online_refresh_me(method(job, vs_courses_attempt_session_ready));
    }
    else vs_courses_send_attempt(job);
}

function vs_courses_attempt_session_ready(_ok, _data, _status)
{
    if (!vs_courses_callback_valid(self)) return;
    if (_ok && !vs_online_token_stale()) vs_courses_send_attempt(self);
    else
    {
        ui.starting = false;
        ui.detail_status = "";
        ui.notice = "Sign-in refresh failed";
        ui.notice_until = current_time + 2000;
    }
}

function vs_course_post_attempt(_server, _path, _done)
{
    // The API defaults optional flags to false. Omit them: GML can serialize
    // false as 0, which the server's JSON boolean fields reject.
    var body = json_stringify({ protocol: 1 });
    vs_course_request(_server, _path + "/attempts", "POST", body, _done);
}

function vs_courses_send_attempt(_job)
{
    _job.ui.detail_status = "Opening ranked attempt...";
    vs_course_post_attempt(_job.server, _job.path, method(_job, vs_courses_on_attempt));
}

function vs_courses_on_attempt(_ok, _data, _status)
{
    if (!vs_courses_callback_valid(self)) return;
    var job = self;
    with (job.ui)
    {
        starting = false;
        var error_key = vs_courses_error_key(_data);
        if (!_ok && (error_key == "course_revision_unavailable" || error_key == "course_not_found"))
        {
            vs_courses_stale_selection();
            return;
        }
        if (!_ok || !is_struct(_data) || !struct_exists(_data, "attemptId"))
        {
            var fallback = "Ranked start failed";
            notice = is_struct(_data) ? struct_get_fallback(_data, "message", fallback) : fallback;
            notice_until = current_time + 2000;
            detail_status = "";
            return;
        }
        detail_status = "";
        var activeAttempt = { id: _data.attemptId, server: job.server, player: job.player, expiresAt: _data.expiresAt,
            expiresLocal: date_current_datetime() + 1 };
        leaving = vs_course_start(job.course, job.prepared, activeAttempt);
    }
}

function vs_courses_offer_install()
{
    if (vs_dlmgr_is_busy())
    {
        notice = "Downloader is busy";
        notice_until = current_time + 3000;
        return;
    }
    var pending = [];
    var seen = {};
    for (var i = 0; i < array_length(prepared); ++i)
    {
        var stage = prepared[i];
        if (stage.action == "") continue;
        var key = stage.pin.songId + ":" + stage.pin.liveRevision;
        if (struct_exists(seen, key)) continue;
        variable_struct_set(seen, key, true);
        array_push(pending, stage);
    }
    if (array_length(pending) == 0) return;
    install_offer = pending;
    install_page = 0;
    play_se(sfx_songsel_cursor);
}

function vs_courses_install_step(_back)
{
    if (_back)
    {
        install_offer = undefined;
        play_se(sfx_songsel_cursor);
        return;
    }
    var count = ceil(array_length(install_offer) / vs_course_rows_per_page());
    var move = input_check_pressed(12) - input_check_pressed(11);
    if (move != 0)
    {
        install_page = (install_page + move + count) mod count;
        play_se(sfx_songsel_cursor);
    }
    if (!input_check_pressed(4)) return;
    if (!vs_dlmgr_is_busy())
    {
        batch = { queue: install_offer, index: 0, failed: {}, busy: false, canceled: false, server: screen_server };
        install_offer = undefined;
        play_se(sfx_songsel_beginsong);
    }
}

function vs_courses_batch_tick()
{
    if (batch.busy) return;
    if (batch.canceled || batch.server != vs_online_server_url() || batch.index == array_length(batch.queue))
    {
        var result = batch;
        batch = undefined;
        var refreshed = vs_localcharts_refresh();
        vs_courses_reset_preflight();
        for (var i = 0; i < array_length(catalog); ++i) catalog[i].art = undefined;
        page = min(page, vs_courses_page_count() - 1);
        vs_courses_save_selection();
        install_errors = result.failed;
        notice = result.canceled ? "Install canceled" : "Charts installed";
        if (struct_names_count(install_errors) > 0) notice = "Partial | Local charts";
        if (!refreshed) notice = "Song refresh failed";
        notice_until = current_time + 4500;
        return;
    }
    if (vs_dlmgr_is_busy()) return;
    var job = vs_courses_request_context();
    var st = batch.queue[batch.index];
    batch.busy = true;
    vs_dlmgr_download(st.pin.songId, st.pin.cid, 0, method(job, vs_courses_on_install), st.pin.liveRevision);
}

function vs_courses_on_install(_ok)
{
    var target = ui;
    if (!instance_exists(target) || target.object_index != vs_course_browser ||
        target.screen_generation != generation || target.batch == undefined) return;
    with (target)
    {
        if (!_ok && !batch.canceled)
        {
            var stage = batch.queue[batch.index];
            var message = global.vs_dlmgr_dl.err;
            if (message == "") message = "Install failed";
            variable_struct_set(batch.failed, stage.pin.songId, message);
        }
        batch.index++;
        batch.busy = false;
    }
}
