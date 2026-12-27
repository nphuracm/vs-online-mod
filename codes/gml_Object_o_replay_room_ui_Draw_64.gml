if (leaving)
{
    exit;
}

draw_clear(c_black);

var _scale = gui_scale();
var _old_matrix = matrix_get(matrix_world);
matrix_set(matrix_world, matrix_build(0, 0, 0, 0, 0, 0, _scale, _scale, 1));

var _old_font = draw_get_font();
var _old_color = draw_get_color();
var _old_alpha = draw_get_alpha();
var _old_halign = draw_get_halign();
var _old_valign = draw_get_valign();

draw_set_alpha(1);
draw_set_valign(fa_top);
draw_set_halign(fa_center);


if (browsing) {
    var _count = array_length(recordings);
    draw_set_color(c_white);
    draw_set_font(title_font);
    draw_set_halign(fa_left);
    draw_text(7, 6, "REPLAYS");
    draw_set_font(ui_font);
    draw_set_halign(fa_right);
    draw_text(ui_w - 7, 7, string(_count > 0 ? cursor_row + 1 : 0) + " / " + string(_count));
    draw_set_halign(fa_center);
    if (_count == 0) {
        draw_text(ui_w * 0.5, 65, "No replay files found.");
        draw_text(ui_w * 0.5, 82, "Copy .vsr files into Replays/ in your save folder.");
        draw_text(ui_w * 0.5, 99, "Press F5 to refresh.");
    }
    for (var _row = 0; _row < visible_rows && first_row + _row < _count; _row++) {
        var _entry = recordings[first_row + _row];
        var _y = list_y + _row * row_h;
        var _selected = first_row + _row == cursor_row;
        var _hot = hovering == "row" + string(_row);
        draw_set_color(_selected ? c_white : (_hot ? c_dkgray : c_black));
        draw_rectangle(6, _y, ui_w - 7, _y + row_h - 1, false);
        draw_set_color(_selected ? c_black : c_white);
        draw_set_halign(fa_left);
        var _width = ui_w - 20;
        if (_entry.stamp != "") _width -= string_width(_entry.stamp) + 8;
        draw_text(10, _y + 1, vs_online_error_clip(_entry.label, _width));
        draw_set_halign(fa_right);
        draw_text(ui_w - 10, _y + 1, _entry.stamp);
    }
    draw_set_halign(fa_center);
    draw_ui_button("back", back_rect[0], back_rect[1], back_rect[2], back_rect[3], "BACK");
    draw_ui_button("refresh", refresh_rect[0], refresh_rect[1], refresh_rect[2], refresh_rect[3], "REFRESH");
    draw_set_halign(fa_right);
    draw_set_color(c_ltgray);
    draw_text(ui_w - 6, 166, "ESC: back   ENTER: select");
} else {
    draw_set_font(title_font);
    draw_text(ui_w * 0.5, title_y, "REPLAY");

    draw_set_font(ui_font);

    var _file_label = (selected_path == "") ? "(no replay file selected)" : filename_name(selected_path);
    draw_set_color((selected_path == "") ? make_color_rgb(140, 140, 140) : c_white);
    draw_text(ui_w * 0.5, file_label_y, vs_online_error_clip(_file_label, ui_w - 12));

    draw_ui_button("file", button_x, file_button_y, button_x2, file_button_y + button_h - 1, "Select a replay file");

    var _key_label = (key_path == "") ? "(no key: unencrypted)" : filename_name(key_path);
    draw_set_color((key_path == "") ? make_color_rgb(140, 140, 140) : c_white);
    draw_text(ui_w * 0.5, key_label_y, _key_label);

    draw_ui_button("key", button_x, key_button_y, button_x2, key_button_y + button_h - 1, "Select a Key");
    var _label = download_required ? "DOWNLOAD & PLAY" : "PLAY REPLAY";
    if (downloading) {
        var _live = vs_live_session();
        _label = "Downloading " + string(is_struct(_live) ? floor(100 * vs_live_transfer_progress(_live)) : 0) + "%";
    }
    draw_ui_button("play", button_x, play_button_y, button_x2, play_button_y + play_button_h - 1, _label);

    if (selected_info != "")
    {
        draw_set_color(c_white);
        draw_text(ui_w * 0.5, info_y, selected_info);
    }

    if (error_text != "")
    {
        draw_set_color(make_color_rgb(255, 110, 110));
        draw_text_ext(ui_w * 0.5, error_y, error_text, 11, 300);
    }

    draw_ui_button("back", back_rect[0], back_rect[1], back_rect[2], back_rect[3], downloading ? "CANCEL" : "BACK");
    draw_set_color(make_color_rgb(140, 140, 140));
    draw_set_halign(fa_right);
    draw_text(ui_w - 6, back_rect[1] + 1, downloading ? "ESC: cancel" : (selected_path == "" ? "ESC: back   ENTER: browse" : "ESC: back   ENTER: play"));
}

draw_set_font(_old_font);
draw_set_color(_old_color);
draw_set_alpha(_old_alpha);
draw_set_halign(_old_halign);
draw_set_valign(_old_valign);
matrix_set(matrix_world, _old_matrix);
