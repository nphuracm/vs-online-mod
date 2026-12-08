function vs_courses_sort_key(_sort)
{
    var keys = ["date", "title", "title-desc"];
    return keys[_sort];
}

function vs_courses_sort_label(_sort)
{
    var labels = ["By Date", "By Title (A-Z)", "By Title (Z-A)"];
    return labels[_sort];
}

function vs_courses_compare_titles(_a, _b)
{
    var a = string_lower(_a.title), b = string_lower(_b.title);
    if (a != b) return a < b ? -1 : 1;
    if (_a.revisionId == _b.revisionId) return 0;
    return _a.revisionId < _b.revisionId ? -1 : 1;
}

function vs_courses_filter_cards(_cards, _query, _sort)
{
    if (_query == "" && _sort == 0) return _cards;
    var query = string_lower(_query);
    var matching = [];
    for (var i = 0; i < array_length(_cards); ++i)
    {
        var card = _cards[i];
        var local = struct_get_fallback(card, "localCourse", undefined);
        if (query == "" || string_pos(query, string_lower(card.title)) > 0 ||
            (local != undefined && string_pos(query, string_lower(local.author)) > 0))
            array_push(matching, card);
    }
    if (_sort == 1) array_sort(matching, vs_courses_compare_titles);
    if (_sort == 2) array_sort(matching, function(_a, _b) { return vs_courses_compare_titles(_b, _a); });
    return matching;
}

function vs_courses_open_menu()
{
    menu_open = true;
    menu_keyboard = keyboard_string;
    menu_sort = catalog_tab.sort;
    keyboard_string = catalog_tab.query;
    play_se(sfx_songsel_cursor);
}

function vs_courses_close_menu()
{
    if (menu_open) keyboard_string = menu_keyboard;
    menu_open = false;
}

function vs_courses_menu_step()
{
    if (input_check_pressed(8))
    {
        vs_courses_close_menu();
        play_se(sfx_songsel_cursor);
        return;
    }
    // Do not interpret remapped letter keys as actions while typing.
    if (keyboard_check_pressed(vk_escape) || input_gamepad_check(0, 5))
    {
        keyboard_string = "";
        menu_sort = 0;
        play_se(sfx_songsel_cursor);
        return;
    }
    if (keyboard_check(vk_control) && keyboard_check_pressed(ord("V"))) keyboard_string += clipboard_get_text();
    var text = string_replace_all(string_replace_all(string_replace_all(keyboard_string, "\r", " "), "\n", " "), "\t", " ");
    keyboard_string = string_copy(text, 1, 120);

    var turn = input_check_pressed(12) - input_check_pressed(11);
    if (turn != 0)
    {
        menu_sort = (menu_sort + turn + 3) mod 3;
        play_se(sfx_songsel_cursor);
    }
    if (keyboard_check_pressed(vk_enter) || input_gamepad_check(0, 4))
    {
        var query = string_trim(keyboard_string);
        vs_courses_close_menu();
        vs_courses_apply_menu(query, menu_sort);
        play_se(sfx_songsel_cursor);
    }
}

function vs_courses_apply_menu(_query, _sort)
{
    var tab = catalog_tab;
    if (tab.query == _query && tab.sort == _sort) return;
    if (tab.loaded || selection_generation != catalog_view_generation) tab.selection = vs_courses_catalog_selection();
    notice = "";
    notice_until = 0;
    vs_media_cancel();
    var defaults = _query == "" && _sort == 0;
    if (tab.draft)
    {
        // Draft definitions already belong to one player. Reuse their list.
        if (tab.query == "" && tab.sort == 0) tab.defaultSelection = tab.selection;
        tab.query = _query;
        tab.sort = _sort;
        tab.selection = defaults ? tab.defaultSelection : vs_courses_empty_selection();
        catalog_restore = tab.selection;
        vs_courses_apply_catalog(catalog_restore);
        catalog_view_generation = selection_generation;
        return;
    }
    published_tab = defaults ? published_default : vs_courses_catalog_tab(false, _query, _sort);
    vs_courses_open_catalog(published_tab);
}
