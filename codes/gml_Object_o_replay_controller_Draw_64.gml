replay_settings_ensure();
if (global.replay_toast_text == "")
{
    exit;
}
if (get_timer() >= global.replay_toast_until)
{
    global.replay_toast_text = "";
    exit;
}

var _scale = (display_get_gui_height() > 0) ? (display_get_gui_height() / 180) : 1;
var _box_h = string_height_ext(global.replay_toast_text, 8, 300) + 6;
var _box_top = 180 - 6 - _box_h;

var _old_matrix = matrix_get(matrix_world);
matrix_set(matrix_world, matrix_build(0, 0, 0, 0, 0, 0, _scale, _scale, 1));

var _old_font = draw_get_font();
var _old_color = draw_get_color();
var _old_alpha = draw_get_alpha();
var _old_halign = draw_get_halign();
var _old_valign = draw_get_valign();

draw_set_alpha(1);
draw_set_font(variable_global_exists("default_font") ? global.default_font : fnt_phosphor);
draw_set_halign(fa_left);
draw_set_valign(fa_top);
draw_set_color(c_black);
draw_rectangle(4, _box_top, 315, _box_top + _box_h, false);
draw_set_color(c_white);
draw_text_ext(6, _box_top + 3, global.replay_toast_text, 8, 300);

draw_set_font(_old_font);
draw_set_color(_old_color);
draw_set_alpha(_old_alpha);
draw_set_halign(_old_halign);
draw_set_valign(_old_valign);
matrix_set(matrix_world, _old_matrix);
