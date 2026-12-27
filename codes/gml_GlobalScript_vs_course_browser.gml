// The room is not persistent. Keep only the return location, selection and
// session practice records outside it. Course runs may return from Results.
function vs_courses_open(_from)
{
    if (global.multiplayerLobby || vs_course_active()) return -1;
    if (!variable_global_exists("vs_course_room"))
    {
        var dest = room_add();
        room_set_width(dest, 320);
        room_set_height(dest, 180);
        room_instance_add(dest, 0, 0, vs_course_browser);
        global.vs_course_room = dest;
    }
    if (!variable_global_exists("vs_course_screen"))
        global.vs_course_screen = { practiceBests: {} };
    var saved = global.vs_course_screen;
    saved.from = _from;
    saved.server = vs_online_server_url();
    saved.player = vs_online_player_id();
    saved.courseId = "";
    saved.revisionId = "";
    saved.isLocal = false;
    saved.page = 0;
    saved.drafts = false;
    saved.query = "";
    saved.sort = 0;
    saved.notice = "";
    return global.vs_course_room;
}

function vs_courses_enter()
{
    vs_course_reset();
    vs_courses_create_backdrop();
    vs_media_init();
    var saved = global.vs_course_screen;
    back_room = saved.from;
    screen_server = vs_online_server_url();
    screen_player = vs_online_player_id();
    online = vs_online_is_custom();
    var same = saved.server == screen_server && saved.player == screen_player && online;
    var restore = same || saved.isLocal ? saved.revisionId : "";
    var restore_id = same && !saved.isLocal ? saved.courseId : "";
    var restore_page = restore == "" ? 0 : saved.page;
    var drafts = same && saved.drafts && vs_courses_signed_in();
    var restore_view = same || (!online && saved.isLocal && saved.server == screen_server);
    if (saved.drafts && !drafts) restore_view = false;
    var query = restore_view ? saved.query : "";
    var sort = restore_view ? saved.sort : 0;
    notice = saved.notice;
    notice_until = current_time + 4500;
    saved.notice = "";

    screen_generation = 0;
    selection_generation = 0;
    batch = undefined;
    song_preflight = undefined;
    leaving = false;
    menu_open = false;
    lineup_pages = 0;
    description_pages = 0;
    description_lines = [];
    vs_courses_catalog_reset(drafts, restore, restore_id, restore_page, query, sort);
    if (global.op_richpresence)
        np_setpresence("In the Menu", "Selecting a Custom Course", "rpc2_icon", "rpc2_dia");
}

function vs_courses_empty_selection()
{
    return { revision: "", key: "", page: 0 };
}

function vs_courses_catalog_tab(_drafts, _query = "", _sort = 0)
{
    return { draft: _drafts, query: _query, sort: _sort, cards: [], seen: {}, loading: false, loaded: false,
        offset: 0, cursor: "", more: false, loadingFirst: false, refreshQueued: false, retrySuppressed: false, status: "", suppressed: {},
        selection: vs_courses_empty_selection(), defaultSelection: vs_courses_empty_selection() };
}

function vs_courses_catalog_reset(_drafts, _restore = "", _restoreId = "", _restorePage = 0, _query = "", _sort = 0)
{
    screen_generation++;
    draft_preview_job = undefined;
    install_offer = undefined;
    vs_courses_close_menu();
    local_cards = vs_courses_local_catalog();
    published_default = vs_courses_catalog_tab(false);
    published_tab = !_drafts && (_query != "" || _sort != 0) ? vs_courses_catalog_tab(false, _query, _sort) : published_default;
    drafts_tab = _drafts ? vs_courses_catalog_tab(true, _query, _sort) : vs_courses_catalog_tab(true);
    var tab = _drafts ? drafts_tab : published_tab;
    tab.selection = { revision: _restore, key: _restoreId, page: _restorePage };
    vs_courses_open_catalog(tab);
}

function vs_courses_catalog_selection()
{
    var row = catalog_index >= 0 ? catalog[catalog_index] : undefined;
    if (row == undefined) return vs_courses_empty_selection();
    return { revision: row.revisionId, key: struct_exists(row, "localCourse") ? "" : row.id, page: page };
}

function vs_courses_open_catalog(_tab)
{
    catalog_tab = _tab;
    show_drafts = _tab.draft;
    catalog_restore = _tab.selection;
    vs_courses_apply_catalog(catalog_restore);
    catalog_view_generation = selection_generation;
    if (!online || _tab.loading) return;
    if (!_tab.loaded || _tab.refreshQueued) vs_courses_fetch_catalog(true);
    else if (_tab.more && array_length(_tab.cards) == 0 && _tab.status == "") vs_courses_fetch_catalog();
}

function vs_courses_apply_catalog(_wanted)
{
    var tab = catalog_tab;
    var locals = vs_courses_filter_cards(local_cards, tab.query, tab.sort);
    var onlineCards = tab.draft ? vs_courses_filter_cards(tab.cards, tab.query, tab.sort) : tab.cards;
    var localCount = array_length(locals);
    catalog = array_concat(locals, onlineCards);
    catalog_status = tab.status;
    if (!online)
        catalog_status = localCount > 0 ? "Local courses only" : (tab.query != "" ? "No local courses match" : "No local courses | F5");
    else if (tab.draft && tab.query != "" && tab.loaded && array_length(onlineCards) == 0 && !tab.loading &&
        (tab.status == "" || tab.status == "No saved drafts"))
        catalog_status = "No drafts match";

    var chosen = vs_courses_find_card(_wanted.revision);
    var saved_page = chosen >= 0 ? _wanted.page : 0;
    // Restore only cards actually returned by the catalog. If the course was
    // repaired after play, prefer its new revision without reusing the old page.
    if (chosen < 0 && !tab.draft && _wanted.key != "")
    {
        for (var i = localCount; i < array_length(catalog); ++i)
        {
            if (catalog[i].id != _wanted.key) continue;
            chosen = i;
            break;
        }
    }
    var next = chosen;
    if (next < 0 && array_length(catalog) > 0) next = array_length(catalog) > localCount ? localCount : 0;
    rail_position = max(0, next);
    vs_courses_select(next, saved_page);
}

function vs_courses_save_selection()
{
    var row = catalog_index >= 0 ? catalog[catalog_index] : undefined;
    var saved = global.vs_course_screen;
    saved.courseId = row == undefined ? "" : row.id;
    saved.revisionId = row == undefined ? "" : row.revisionId;
    saved.isLocal = row != undefined && struct_exists(row, "localCourse");
    saved.page = page;
    saved.server = screen_server;
    saved.player = screen_player;
    saved.drafts = show_drafts;
    saved.query = catalog_tab.query;
    saved.sort = catalog_tab.sort;
}

function vs_courses_set_page(_next)
{
    var count = vs_courses_page_count();
    page = (_next + count) mod count;
    vs_courses_save_selection();
    play_se(sfx_songsel_cursor);
}

function vs_courses_has_board()
{
    return course != undefined && course.ranked && struct_get_fallback(course, "canViewLeaderboard", true);
}

function vs_courses_page_count()
{
    if (course == undefined) return 1;
    return description_pages + lineup_pages + (vs_courses_has_board() ? 1 : 0) + 1 + ceil(array_length(chart_issues) / vs_course_rows_per_page());
}

function vs_courses_reset_preflight()
{
    lineup_pages = max(1, ceil(array_length(course.stages) / vs_course_rows_per_page()));
    vs_courses_prepare_description();
    prepared = [];
    chart_checks = {};
    chart_issues = [];
    install_errors = {};
    action_count = 0;
}

function vs_courses_step()
{
    if (leaving || global.transition_occuring || vs_song_preflight_busy()) return;
    var back = input_check_pressed(5);
    if (batch != undefined)
    {
        if (back && !batch.canceled)
        {
            batch.canceled = true;
            if (batch.busy) vs_dlmgr_cancel();
        }
        vs_courses_batch_tick();
        return;
    }
    if (screen_server != vs_online_server_url() || screen_player != vs_online_player_id() || online != vs_online_is_custom())
    {
        screen_server = vs_online_server_url();
        screen_player = vs_online_player_id();
        online = vs_online_is_custom();
        vs_media_cancel();
        vs_courses_catalog_reset(false);
    }
    if (install_offer != undefined)
    {
        vs_courses_install_step(back);
        return;
    }
    if (menu_open)
    {
        vs_courses_menu_step();
        return;
    }
    if (back)
    {
        leaving = true;
        play_se(sfx_songsel_beginsong);
        var trans = instance_create_depth(160, 90, -10000, o_transition_diamond);
        with (trans)
        {
            TweenEasyScale(1, 1, 320, 320, 0, 60, EaseOutQuad);
            next_room = other.back_room;
            alarm[0] = 60;
        }
        return;
    }
    if (starting) return;
    if (input_check_pressed(8)) // Tab / gamepad menu action.
    {
        vs_courses_open_menu();
        return;
    }

    // Stock action 19 is F3 / right stick. Also accept the advertised F5.
    if (keyboard_check_pressed(vk_f5) || input_check_pressed(19))
    {
        if (!catalog_tab.loading || !catalog_tab.loadingFirst)
        {
            var wanted = vs_courses_catalog_selection();
            if (wanted.revision == "") wanted = catalog_restore;
            if (catalog_index >= 0) catalog[catalog_index].preview = undefined;
            vs_courses_retry_art();
            local_cards = vs_courses_local_catalog();
            catalog_restore = wanted;
            vs_courses_apply_catalog(wanted);
            catalog_view_generation = selection_generation;
            vs_courses_fetch_catalog(true, true);
        }
        return;
    }
    if (online && input_check_pressed(18)) // D / right trigger.
    {
        if (!vs_courses_signed_in())
        {
            notice = "Sign in to see drafts";
            notice_until = current_time + 2000;
            return;
        }
        if (catalog_index >= 0 && (catalog_tab.loaded || selection_generation != catalog_view_generation))
            catalog_tab.selection = vs_courses_catalog_selection();
        notice = "";
        notice_until = 0;
        vs_courses_open_catalog(show_drafts ? published_tab : drafts_tab);
        play_se(sfx_songsel_cursor);
        return;
    }

    var move = input_check_pressed(14) - input_check_pressed(13);
    if (move != 0 && catalog_index >= 0)
    {
        var next = clamp(catalog_index + move, 0, array_length(catalog) - 1);
        if (next != catalog_index)
        {
            notice = "";
            notice_until = 0;
            vs_courses_select(next);
            play_se(sfx_songsel_cursor);
        }
        if (move > 0 && catalog_tab.more && catalog_index >= array_length(catalog) - 3 && catalog_status == "")
            vs_courses_fetch_catalog();
    }
    rail_position = lerp(rail_position, catalog_index, 1 - power(0.78, clamp(delta_time / 16667, 0, 4)));
    if (abs(rail_position - catalog_index) < 0.02) rail_position = catalog_index;
    vs_courses_queue_art();
    if (detail_fetch_at > 0 && current_time >= detail_fetch_at) vs_courses_fetch_detail();

    if (keyboard_check_pressed(ord("R")))
    {
        var last_board = vs_courses_last_board_url();
        if (last_board != "") url_open(last_board);
    }
    if (catalog_index >= 0 && input_check_pressed(15))
    {
        var link = vs_courses_browser_url(catalog[catalog_index]);
        if (link != "") url_open(link);
    }
    if (course == undefined) return;
    var turn = input_check_pressed(12) - input_check_pressed(11);
    if (turn != 0) vs_courses_set_page(page + turn);

    if (course.ranked && !course.available) return;
    if (array_length(prepared) < array_length(course.stages))
    {
        vs_courses_check_next();
        return;
    }
    if (!input_check_pressed(4) || !course.available) return;
    if (array_length(chart_issues) > 0)
    {
        if (action_count > 0) vs_courses_offer_install();
        else vs_courses_set_page(vs_courses_page_count() - ceil(array_length(chart_issues) / vs_course_rows_per_page()));
        return;
    }
    if (course.ranked && !vs_courses_signed_in()) return;
    vs_song_preflight_open(method(vs_courses_request_context(), vs_courses_confirm_start));
}

function vs_courses_confirm_start(_difficulty)
{
    if (!vs_courses_callback_valid(self)) return;
    with (ui)
    {
        if (course.ranked)
        {
            if (vs_courses_signed_in()) vs_courses_request_attempt();
        }
        else leaving = vs_course_start(course, prepared);
    }
}

function vs_courses_browser_url(_card)
{
    if (!online || struct_exists(_card, "localCourse")) return "";
    var site = vs_online_frontend_url();
    if (site == "") return "";
    if (struct_get_fallback(_card, "draft", false)) return site + "/me/studio/courses";
    return vs_courses_board_url(site, _card.id, _card.revisionId);
}

function vs_courses_board_url(_site, _id, _revision)
{
    return _site + "/courses/" + vs_online_url_encode(_id) + "/revisions/" + vs_online_url_encode(_revision);
}

function vs_courses_last_board_url()
{
    var last = struct_get_fallback(global.vs_course_screen, "lastBoard", undefined);
    if (!online || show_drafts || last == undefined || last.server != screen_server || last.player != screen_player) return "";
    var site = vs_online_frontend_url();
    return site == "" ? "" : vs_courses_board_url(site, last.id, last.revisionId);
}
