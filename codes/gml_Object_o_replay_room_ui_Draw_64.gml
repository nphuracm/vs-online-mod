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


draw_set_font(title_font);
draw_text(ui_w * 0.5, title_y, "REPLAY");

draw_set_font(ui_font);

var _file_label = (selected_path == "") ? "(no replay file selected)" : filename_name(selected_path);
draw_set_color((selected_path == "") ? make_color_rgb(140, 140, 140) : c_white);
draw_text(ui_w * 0.5, file_label_y, _file_label);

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
draw_text(ui_w - 6, back_rect[1] + 1, downloading ? "ESC: cancel" : "ESC: back   ENTER: play");

draw_set_font(_old_font);
draw_set_color(_old_color);
draw_set_alpha(_old_alpha);
draw_set_halign(_old_halign);
draw_set_valign(_old_valign);
matrix_set(matrix_world, _old_matrix);
