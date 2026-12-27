// Use the stock application surface. The room and all of its drawing are
// 320 x 180; the game owns scaling, window mode and Draw GUI transitions.
enum VS_COURSE_LAYOUT
{
    LEFT = 4, SPLIT = 160, HEIGHT = 180, HEADER_HEIGHT = 16,
    CARD_TOP = 70, CARD_PITCH = 41, CARD_TEXT = 13,
    TEXT_X = 165, TEXT_RIGHT = 315, TEXT_TOP = 8, LINE = 11, ROWS_PER_PAGE = 4,
    DESC_ROWS = 9, FOOT_HINT = 140, FOOT_PAGE = 151, FOOT_ACTION = 162
}

// VSML compiles codes/*.gml in filename order into one import group, so an enum
// is only visible to its own file and to files that sort after it. This file
// sorts after gml_GlobalScript_vs_course_browser.gml, so a direct reference from
// there compiled to an instance-variable read and crashed at runtime
// ("Variable vs_course_browser.VS_COURSE_LAYOUT is not set"). Files outside this
// one go through an accessor, which resolves by name at call time.
function vs_course_rows_per_page()
{
    return VS_COURSE_LAYOUT.ROWS_PER_PAGE;
}

function vs_courses_description_rows()
{
    return VS_COURSE_LAYOUT.DESC_ROWS;
}

// Also used by the existing gameplay pause and results patches. Measure in
// the current draw font; truncate at character boundaries, not byte offsets.
function vs_course_ellipsize(_value, _width)
{
    var label = string_replace_all(string_replace_all(string_replace_all(string(_value), "\r", " "), "\n", " "), "\t", " ");
    if (string_width(label) <= _width) return label;
    if (string_width("...") > _width) return "";
    var low = 0, high = string_length(label);
    while (low < high)
    {
        var mid = (low + high + 1) div 2;
        if (string_width(string_copy(label, 1, mid) + "...") <= _width) low = mid;
        else high = mid - 1;
    }
    return string_copy(label, 1, low) + "...";
}

function vs_course_text(_x, _y, _value, _color, _width)
{
    // Bitmap fonts include transparent rows in their line height. Their ink
    // already fits our 11-pixel rows, so fit width without resampling glyphs.
    draw_set_color(_color);
    draw_text(_x, _y, vs_course_ellipsize(_value, _width));
}

function vs_course_rect(_x1, _y1, _x2, _y2, _color, _outline = false)
{
    draw_set_color(_color);
    draw_rectangle(_x1, _y1, _x2, _y2, _outline);
}

function vs_courses_create_backdrop()
{
    if (layer_exists("VSOL_Cyan")) return;

    // Reuse Song Select's scrolling gradient, pattern, and heat haze.
    var gradientLayer = layer_create(depth + 380, "VSOL_Gradient");
    var gradient = layer_background_create(gradientLayer, sp_v3bg_mainmenu);
    layer_background_vtiled(gradient, true);
    layer_vspeed(gradientLayer, -1);

    var patternLayer = layer_create(depth + 180, "VSOL_HeatHaze");
    var pattern = layer_background_create(patternLayer, sp_v4bg_pattern);
    layer_background_htiled(pattern, true);
    layer_background_vtiled(pattern, true);
    var haze = fx_create("_filter_heathaze");
    fx_set_parameter(haze, "g_Distort1Speed", 0.026);
    fx_set_parameter(haze, "g_Distort2Speed", 0.026);
    fx_set_parameter(haze, "g_Distort1Scale", [65, 65]);
    fx_set_parameter(haze, "g_Distort2Scale", [65, 65]);
    fx_set_parameter(haze, "g_Distort1Amount", 49);
    fx_set_parameter(haze, "g_Distort2Amount", 49);
    fx_set_parameter(haze, "g_ChromaSpreadAmount", 0);
    fx_set_parameter(haze, "g_CamOffsetScale", 0);
    layer_set_fx(patternLayer, haze);

    // This layer sits behind the browser, so jacket art and text keep their colors.
    var cyanLayer = layer_create(depth + 100, "VSOL_Cyan");
    var tint = fx_create("_filter_colourise");
    fx_set_parameter(tint, "g_Intensity", 1);
    fx_set_parameter(tint, "g_TintCol", [0, 1, 1, 1]);
    layer_set_fx(cyanLayer, tint);
}

function vs_courses_draw()
{
    draw_set_default();
    draw_set_alpha(0.72);
    vs_course_rect(0, 0, room_width, room_height, c_black);
    draw_set_alpha(1);
    vs_courses_draw_rail();
    var preflight_open = song_preflight != undefined && instance_exists(song_preflight);
    var details_alpha = preflight_open ? 1 - song_preflight.preflight_eased : 1;
    if (details_alpha > 0)
    {
        draw_set_alpha(details_alpha);
        vs_courses_draw_details();
    }
    if (menu_open) vs_courses_draw_menu();
    draw_set_default();
}

function vs_courses_draw_rail()
{
    var pitch = VS_COURSE_LAYOUT.CARD_PITCH;
    var origin = VS_COURSE_LAYOUT.CARD_TOP + round(-pitch * rail_position);
    var filtered = catalog_tab.query != "" || catalog_tab.sort != 0;
    var header_bottom = VS_COURSE_LAYOUT.HEADER_HEIGHT - 1 + (filtered ? VS_COURSE_LAYOUT.LINE : 0);

    // Cull from the same rounded positions used for drawing. Each card spans
    // y - 1 through y + pitch - 1, including its two separator rows.
    var first = max(0, floor((header_bottom + 1 - origin) / pitch));
    var last = min(array_length(catalog) - 1, floor((VS_COURSE_LAYOUT.HEIGHT - origin) / pitch));
    for (var i = first; i <= last; ++i)
        vs_courses_draw_card(catalog[i], origin + pitch * i, i == catalog_index);

    vs_courses_draw_header(header_bottom, filtered);
    vs_courses_draw_rail_sides(VS_COURSE_LAYOUT.HEIGHT - 1);
}

function vs_courses_draw_rail_sides(_bottom)
{
    var left = VS_COURSE_LAYOUT.LEFT, right = VS_COURSE_LAYOUT.SPLIT;
    // Filled one-pixel rectangles include both endpoints on the app surface.
    vs_course_rect(left, 0, left, _bottom, c_white);
    vs_course_rect(right, 0, right, _bottom, c_white);
}

function vs_courses_draw_rail_rule(_y)
{
    vs_course_rect(VS_COURSE_LAYOUT.LEFT + 1, _y, VS_COURSE_LAYOUT.SPLIT - 1, _y, c_white);
}

function vs_courses_draw_header(_bottom, _filtered)
{
    var left = VS_COURSE_LAYOUT.LEFT, right = VS_COURSE_LAYOUT.SPLIT;
    var height = VS_COURSE_LAYOUT.HEADER_HEIGHT;
    vs_course_rect(left + 1, 0, right - 1, _bottom - 1, c_black);
    vs_courses_draw_rail_rule(_bottom);

    var x0 = left + 4, x1 = right - 4;
    // In all three stock fonts these labels draw ink at offsets 1 through 7.
    // Center those pixels, not the padded line box used by fa_middle.
    var headerY = ((height - 1) div 2) - 4;
    draw_set_color(c_white);
    draw_text(x0, headerY, "COURSE MODE");
    draw_set_halign(fa_right);
    draw_text(x1, headerY, "[Tab] Menu");
    draw_set_halign(fa_left);
    if (_filtered)
    {
        var label = catalog_tab.query != "" ? "Search: " + catalog_tab.query : vs_courses_sort_label(catalog_tab.sort);
        vs_course_text(x0, height, label, c_silver, x1 - x0);
    }
}

function vs_courses_draw_menu()
{
    var left = VS_COURSE_LAYOUT.LEFT, right = VS_COURSE_LAYOUT.SPLIT;
    var x0 = left + 7, y0 = 6, width = right - x0 - 7;
    var line = VS_COURSE_LAYOUT.LINE;
    draw_set_alpha(0.6);
    vs_course_rect(0, 0, room_width, room_height, c_black);
    draw_set_alpha(1);
    var bottom = 101;
    vs_course_rect(left + 1, 0, right - 1, bottom - 1, c_black);
    vs_courses_draw_rail_sides(bottom);
    vs_courses_draw_rail_rule(bottom);
    vs_course_text(x0, y0, "Search (type)", c_white, width);
    var shown = keyboard_string + "_";
    // Keep the caret and latest input visible when the search is long.
    var len = string_length(shown), low = 1, high = len;
    while (low < high)
    {
        var mid = (low + high) div 2;
        if (string_width(string_copy(shown, mid, len)) <= width) high = mid;
        else low = mid + 1;
    }
    vs_course_text(x0, y0 + line, string_copy(shown, low, len), c_white, width);
    vs_course_text(x0, y0 + line * 3, "Sort (arrow keys)", c_white, width);
    vs_course_text(x0, y0 + line * 4, "< " + vs_courses_sort_label(menu_sort) + " >", c_white, width);
    vs_course_text(x0, y0 + line * 6, "CONFIRM: Apply", c_white, width);
    vs_course_text(x0, y0 + line * 7, "BACK: Reset", c_white, width);
}

function vs_courses_draw_card(_card, _y, _selected)
{
    var left = VS_COURSE_LAYOUT.LEFT + 1, right = VS_COURSE_LAYOUT.SPLIT;
    var height = VS_COURSE_LAYOUT.CARD_PITCH - 1;
    vs_course_rect(left, _y, right - 1, _y + height - 1, make_color_rgb(32, 32, 32));
    var hide = vs_courses_card_hidden(_card);
    if (!hide && is_array(_card.art))
    {
        var n = array_length(_card.art);
        for (var j = 0; j < n; ++j)
        {
            var tile = _card.art[j];
            if (tile == undefined) continue;
            var sprite = tile.spr;
            if (tile.key != "") sprite = vs_media_jacket(tile.key);
            if (!vs_csm_asset_ok_sprite(sprite)) continue;
            var x0 = left + round((right - left) * j / n);
            var x1 = left + round((right - left) * (j + 1) / n);
            vs_courses_draw_jacket(sprite, x0, _y, x1 - x0, height);
        }
    }
    draw_set_alpha(_selected ? 0.90 : 0.50);
    vs_course_rect(left, _y, right - 1, _y + height - 1, _selected ? c_white : c_black);
    draw_set_alpha(1);
    vs_courses_draw_rail_rule(_y - 1);
    vs_courses_draw_rail_rule(_y + height);

    var tx = VS_COURSE_LAYOUT.CARD_TEXT;
    var tw = right - tx - 7;
    var ink = _selected ? c_black : c_white;
    vs_course_text(tx, _y + 9, _card.title, ink, tw);
    var ty = _y + 9 + VS_COURSE_LAYOUT.LINE;
    if (hide)
    {
        vs_course_text(tx, ty, "Lineup hidden", ink, tw);
        return;
    }
    var best = vs_courses_card_best(_card);
    if (best != undefined)
    {
        vs_course_text(tx, ty, "Best: " + vs_courses_score_label(best, _card.stageCount, true), ink, tw);
        return;
    }
    if (_card.stageCount == 0)
    {
        var state = "Loading lineup";
        if (struct_exists(_card, "localCourse")) state = "No installed songs";
        else if (struct_get_fallback(_card, "draft", false)) state = "Draft";
        vs_course_text(tx, ty, state, ink, tw);
        return;
    }
    if (struct_get_fallback(_card, "available", true) == false)
    {
        var state = struct_exists(_card, "localCourse") ? "Course unavailable" : "Unsupported ruleset";
        vs_course_text(tx, ty, state, ink, tw);
        return;
    }
    var tagline = string(_card.stageCount) + " Songs";
    if (_card.durationMs > 0) tagline += " (" + vs_courses_time(_card.durationMs) + ")";
    if (struct_get_fallback(_card, "bestKnown", false))
    {
        var label = "New! ";
        var space = string_width(label);
        vs_course_text(tx, ty, label, _selected ? make_color_rgb(255, 128, 0) : c_yellow, tw);
        tx += space;
        tw -= space;
    }
    vs_course_text(tx, ty, tagline, ink, tw);
}

function vs_courses_time(_ms)
{
    var seconds = floor(max(0, _ms) / 1000);
    var tail = seconds mod 60;
    return string(seconds div 60) + ":" + (tail < 10 ? "0" : "") + string(tail);
}

function vs_courses_card_best(_card)
{
    var key = struct_get_fallback(_card, "localBestKey", "");
    var best = key == "" ? struct_get_fallback(_card, "best", undefined)
        : struct_get_fallback(global.vs_course_screen.practiceBests, key, undefined);
    return is_struct(best) && vs_course_is_number(struct_get_fallback(best, "points", undefined)) ? best : undefined;
}

function vs_courses_card_hidden(_card)
{
    var definition = struct_get_fallback(_card, "localCourse", undefined);
    if (definition == undefined || !definition.hideInfo) return false;
    var best = vs_courses_card_best(_card);
    return best == undefined || best.points < 1000;
}

function vs_courses_score_label(_score, _stages, _grade = false)
{
    if (!is_struct(_score)) return "";
    var points = struct_get_fallback(_score, "points", undefined);
    if (!vs_course_is_number(points)) return "";
    var failure = struct_get_fallback(_score, "failureStage", 0);
    var result = failure > 0 ? string(failure) : "C";
    if (failure == 0 && _grade && _stages > 0)
        result = get_grade_string(get_score_grade(round(points / _stages)));
    var value = string(points);
    if (!_grade)
    {
        var digits = string_length(string(_stages * 1010000));
        value = string_repeat("0", max(0, digits - string_length(value))) + value;
    }
    return value + " (" + result + ")";
}

function vs_courses_detail_y(_line)
{
    return VS_COURSE_LAYOUT.TEXT_TOP + VS_COURSE_LAYOUT.LINE * _line;
}

// Wrap prose for the details pane. Preserve explicit line breaks, collapse
// runs of spaces, and split a single overlong word at character boundaries so
// it cannot widen the pane. The result is cached per selection: drawing runs
// every frame but the text only changes when the course does.
function vs_courses_wrap(_text, _width)
{
    var lines = [];
    var source = string_replace_all(string(_text), "\r\n", "\n");
    source = string_replace_all(string_replace_all(source, "\r", "\n"), "\t", " ");
    var paragraphs = string_split(source, "\n");
    for (var p = 0; p < array_length(paragraphs); ++p)
    {
        var words = string_split(paragraphs[p], " ");
        var line = "";
        for (var i = 0; i < array_length(words); ++i)
        {
            var word = words[i];
            if (word == "") continue;
            if (line != "" && string_width(line + " " + word) <= _width)
            {
                line += " " + word;
                continue;
            }
            if (line != "")
            {
                array_push(lines, line);
                line = "";
            }
            while (string_width(word) > _width)
            {
                var take = 1;
                while (take < string_length(word) &&
                    string_width(string_copy(word, 1, take + 1)) <= _width) take++;
                array_push(lines, string_copy(word, 1, take));
                word = string_copy(word, take + 1, string_length(word) - take);
            }
            line = word;
        }
        array_push(lines, line);
    }
    while (array_length(lines) > 0 && lines[array_length(lines) - 1] == "")
        array_delete(lines, array_length(lines) - 1, 1);
    return lines;
}

function vs_courses_prepare_description()
{
    var text = course == undefined ? "" : string_trim(struct_get_fallback(course, "description", ""));
    if (text == "")
    {
        description_lines = [];
        description_pages = 0;
        return;
    }
    // This also runs from Step, but string_width measures the active font.
    var previous = draw_get_font();
    draw_set_font(global.default_font);
    description_lines = vs_courses_wrap(text,
        VS_COURSE_LAYOUT.TEXT_RIGHT - VS_COURSE_LAYOUT.TEXT_X);
    draw_set_font(previous);
    description_pages = ceil(array_length(description_lines) / vs_courses_description_rows());
}

function vs_courses_detail(_line, _label, _color = c_white)
{
    vs_course_text(VS_COURSE_LAYOUT.TEXT_X, vs_courses_detail_y(_line), _label, _color,
        VS_COURSE_LAYOUT.TEXT_RIGHT - VS_COURSE_LAYOUT.TEXT_X);
}

function vs_courses_footer(_hint, _page, _action, _color = c_white)
{
    var x0 = VS_COURSE_LAYOUT.TEXT_X;
    var width = VS_COURSE_LAYOUT.TEXT_RIGHT - x0;
    vs_course_text(x0, VS_COURSE_LAYOUT.FOOT_HINT, _hint, c_white, width);
    vs_course_text(x0, VS_COURSE_LAYOUT.FOOT_PAGE, _page, c_white, width);
    vs_course_text(x0, VS_COURSE_LAYOUT.FOOT_ACTION, _action, _color, width);
}

function vs_courses_draw_details()
{
    if (catalog_index < 0)
    {
        vs_courses_detail(0, "Custom Courses");
        vs_courses_detail(2, catalog_status);
        var hint = online ? (show_drafts ? "[D] Published courses" : "[D] Studio drafts") : "";
        var last_board = vs_courses_last_board_url() == "" ? "" : "[R] Last ranked board";
        var empty_action = vs_courses_action_label();
        vs_courses_footer(hint, last_board, empty_action == "" ? "[F5] Reload courses" : empty_action);
        return;
    }
    var card = catalog[catalog_index];
    if (install_offer != undefined || batch != undefined)
    {
        vs_courses_draw_install(card);
        return;
    }
    var board_page = description_pages + lineup_pages;
    var gauge_page = board_page + (vs_courses_has_board() ? 1 : 0);
    var draft_summary = course == undefined && struct_get_fallback(card, "draft", false);
    if (draft_summary)
    {
        vs_courses_detail(0, card.title);
        var stages = string(card.stageCount) + (card.stageCount == 1 ? " stage" : " stages");
        vs_courses_detail(1, "Studio draft | " + stages, c_silver);
        if (card.description != "") vs_courses_detail(3, card.description);
    }
    else if (course == undefined)
    {
        vs_courses_detail(0, card.title);
        vs_courses_detail(2, detail_status);
    }
    else if (page < description_pages) vs_courses_draw_description(page);
    else if (page < board_page) vs_courses_draw_lineup(page - description_pages);
    else if (vs_courses_has_board() && page == board_page) vs_courses_draw_board();
    else if (page == gauge_page) vs_courses_draw_gauge(card);
    else vs_courses_draw_issues(page - gauge_page - 1);

    var web = vs_courses_browser_url(card);
    var link = catalog_status != "" ? catalog_status : (web == "" ? "" : "[W] Open in browser");
    if (web == "" && link == "" && online) link = show_drafts ? "[D] Published courses" : "[D] Studio drafts";
    if (catalog_status == "" && vs_courses_last_board_url() != "") link = web == "" ? "[R] Last ranked board" : "[W] Web | [R] Last board";
    var count = vs_courses_page_count();
    var action = vs_courses_action_label();
    vs_courses_footer(link, draft_summary ? "" : "< Page " + string(page + 1) + "/" + string(count) + " >", action,
        string_starts_with(action, "CONFIRM:") ? c_yellow : c_white);
}

function vs_courses_draw_description(_page)
{
    vs_courses_detail(0, course.title);
    vs_courses_detail(1, "by " + course.author);
    var first = _page * VS_COURSE_LAYOUT.DESC_ROWS;
    var last = min(array_length(description_lines), first + VS_COURSE_LAYOUT.DESC_ROWS);
    for (var i = first; i < last; ++i)
    {
        if (description_lines[i] != "") vs_courses_detail(3 + (i - first), description_lines[i]);
    }
}

function vs_courses_draw_lineup(_page)
{
    vs_courses_detail(0, course.title);
    vs_courses_detail(1, "by " + course.author);
    if (!course.available && struct_exists(catalog[catalog_index], "localCourse"))
    {
        vs_courses_detail(2, "No listed songs installed");
        return;
    }
    if (vs_courses_card_hidden(catalog[catalog_index]))
    {
        vs_courses_detail(2, "Lineup hidden");
        return;
    }
    var n = array_length(course.stages);
    var first = _page * VS_COURSE_LAYOUT.ROWS_PER_PAGE;
    var last = min(n, first + VS_COURSE_LAYOUT.ROWS_PER_PAGE);
    for (var i = first; i < last; ++i)
    {
        var st = course.stages[i];
        var line = 2 + (i - first) * 2;
        vs_courses_detail(line, string(i + 1) + ". " + struct_get_fallback(st, "name", "Unavailable chart"));
        var label = string_upper(struct_get_fallback(st, "label", ""));
        if (label == "") continue;
        var colors = [c_aqua, make_color_rgb(0, 128, 255), make_color_rgb(255, 64, 0), make_color_rgb(128, 0, 255)];
        var ink = label == "BACKSTAGE" ? c_fuchsia : colors[st.slot];
        vs_courses_detail(line + 1, label + " " + string(st.display), ink);
    }
    if (last < n) vs_courses_detail(10, "(" + string(n - last) + " more)");
}

function vs_courses_draw_board()
{
    vs_courses_detail(0, "Leaderboards");
    if (board == undefined)
    {
        vs_courses_detail(2, "Loading scores...");
        return;
    }
    var rows = struct_get_fallback(board, "items", undefined);
    if (!is_array(rows) || array_length(rows) == 0)
    {
        vs_courses_detail(2, struct_get_fallback(board, "error", "No records yet!"));
        return;
    }
    var left = VS_COURSE_LAYOUT.TEXT_X, right = VS_COURSE_LAYOUT.TEXT_RIGHT;
    var scores = [], scoreWidth = 0;
    for (var i = 0; i < min(9, array_length(rows)); ++i)
    {
        var entry = vs_courses_board_record(rows[i]);
        if (entry == undefined) continue;
        var scoreLabel = vs_courses_score_label(entry, array_length(course.stages));
        scoreWidth = max(scoreWidth, string_width(scoreLabel));
        // Do not name a display field "score". GML also uses it as a built-in.
        array_push(scores, { detailLine: 2 + i, playerLabel: string(entry.rank) + ". " + entry.name, pointsLabel: scoreLabel });
    }
    // Reserve a native-width score column. Only the player names need to yield.
    var nameWidth = right - left - scoreWidth - 4;
    for (var i = 0; i < array_length(scores); ++i)
    {
        var row = scores[i];
        var y0 = vs_courses_detail_y(row.detailLine);
        vs_course_text(left, y0, row.playerLabel, c_white, nameWidth);
        draw_set_halign(fa_right);
        vs_course_text(right, y0, row.pointsLabel, c_white, right - left);
        draw_set_halign(fa_left);
    }
}

function vs_courses_hp(_value, _delta = false)
{
    var text = string_format(_value / 100, 1, 2);
    while (string_ends_with(text, "0")) text = string_delete(text, string_length(text), 1);
    if (string_ends_with(text, ".")) text = string_delete(text, string_length(text), 1);
    return (_delta && _value > 0 ? "+" : "") + text;
}

function vs_courses_draw_gauge(_card)
{
    var gauge = course.gauge;
    var x0 = VS_COURSE_LAYOUT.TEXT_X;
    var life = "MAX LIFE ";
    vs_courses_detail(0, "Gauge information");
    vs_courses_detail(1, life, c_red);
    var value_x = x0 + string_width(life);
    vs_course_text(value_x, vs_courses_detail_y(1), vs_courses_hp(gauge.maxLife), c_white, VS_COURSE_LAYOUT.TEXT_RIGHT - value_x);
    if (gauge.startLife != gauge.maxLife) vs_courses_detail(2, "START LIFE " + vs_courses_hp(gauge.startLife));
    var labels = ["A.CRITICAL", "CRITICAL", "GREAT", "GOOD", "FAILED"];
    var colors = [c_yellow, make_color_rgb(255, 128, 0), c_lime, c_aqua, c_red];
    value_x = 284;
    if (struct_get_fallback(gauge, "classic", false)) vs_courses_detail(3, "Standard Course gauge");
    for (var i = 0; i < array_length(gauge.deltas); ++i)
    {
        var at = vs_courses_detail_y(i + 3);
        var val = vs_courses_hp(gauge.deltas[i], true);
        var dx = min(value_x, VS_COURSE_LAYOUT.TEXT_RIGHT - string_width(val));
        vs_course_text(x0, at, labels[i], colors[i], dx - x0 - 4);
        vs_course_text(dx, at, val, c_white, VS_COURSE_LAYOUT.TEXT_RIGHT - dx);
    }
    if (gauge.recovery > 0) vs_courses_detail(8, "BETWEEN SONGS " + vs_courses_hp(gauge.recovery, true));
    if (course.ranked && !vs_courses_has_board()) return;
    vs_courses_detail(9, "My Best");
    var best = vs_courses_card_best(_card);
    if (is_struct(best)) vs_courses_detail(10, vs_courses_score_label(best, _card.stageCount, true));
    else if (!course.ranked || struct_get_fallback(_card, "bestKnown", false)) vs_courses_detail(10, "No records yet!");
    else if (!vs_courses_signed_in()) vs_courses_detail(10, "Sign in to see your best");
    else if (board == undefined) vs_courses_detail(10, "Loading your best...");
    else vs_courses_detail(10, "Best unavailable");
}

function vs_courses_draw_issues(_page)
{
    vs_courses_detail(0, "Local charts");
    var start = _page * VS_COURSE_LAYOUT.ROWS_PER_PAGE;
    for (var i = start; i < min(start + VS_COURSE_LAYOUT.ROWS_PER_PAGE, array_length(chart_issues)); ++i)
    {
        var issue = chart_issues[i];
        var line = 2 + (i - start) * 2;
        var label = vs_courses_card_hidden(catalog[catalog_index]) ? "Hidden song" : issue.stage.name;
        vs_courses_detail(line, string(issue.ordinal) + ". " + label);
        var key = struct_get_fallback(issue.stage.pin, "songId", "");
        var failure = key != "" ? struct_get_fallback(install_errors, key, "") : "";
        vs_courses_detail(line + 1, failure == "" ? issue.stage.reason : failure, c_yellow);
    }
}

function vs_courses_draw_install(_card)
{
    vs_courses_detail(0, _card.title);
    vs_courses_detail(1, "Prepare local charts");
    if (batch != undefined)
    {
        var total = array_length(batch.queue);
        if (!batch.canceled && batch.index < total) vs_courses_detail(3, batch.queue[batch.index].name);
        var progress = batch.canceled ? "Canceling install..." : "Installing " + string(min(batch.index + 1, total)) + "/" + string(total) + "...";
        vs_courses_footer("[BACK] Cancel install", "", progress, c_yellow);
        return;
    }
    var n = array_length(install_offer);
    var rows = VS_COURSE_LAYOUT.ROWS_PER_PAGE;
    var start = install_page * rows;
    for (var i = start; i < min(start + rows, n); ++i)
    {
        var stage = install_offer[i];
        var line = 2 + (i - start) * 2;
        vs_courses_detail(line, stage.name);
        vs_courses_detail(line + 1, stage.action, c_yellow);
    }
    var action = vs_dlmgr_is_busy() ? "Downloader is busy" : "CONFIRM: Install charts";
    vs_courses_footer("[BACK] Cancel", "< Page " + string(install_page + 1) + "/" + string(ceil(n / rows)) + " >", action, c_yellow);
}

function vs_courses_action_label()
{
    if (current_time < notice_until && notice != "") return notice;
    if (detail_status != "") return detail_status;
    if (course == undefined) return "";
    if (!course.available) return course.ranked ? "Course ruleset not supported" : "Course unavailable";
    if (array_length(prepared) < array_length(course.stages)) return "Checking local charts...";
    if (action_count > 0) return vs_courses_needs_update() ? "CONFIRM: Update" : "CONFIRM: Download";
    if (array_length(chart_issues) > 0) return "CONFIRM: Chart issues";
    if (course.ranked && !vs_courses_signed_in()) return "Sign in for ranked play";
    return "Press Confirm to start";
}

function vs_courses_needs_update()
{
    for (var i = 0; i < array_length(chart_issues); ++i)
        if (chart_issues[i].stage.action == "Update") return true;
    return false;
}
