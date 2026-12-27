replay_settings_ensure();
var _warn = replay_play_active() && global.replay_run.file_playback && !global.replay_run.finished && is_struct(global.replay_run.error);
if (!_warn && get_timer() >= global.replay_toast_until) global.replay_toast_text = "";
var _message = global.replay_toast_text;
if (!_warn && _message == "") _message = vs_evidence_progress();
if (!_warn && _message == "") exit;

var _scale = (display_get_gui_height() > 0) ? (display_get_gui_height() / 180) : 1;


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
if (_warn) {
    var _s = global.replay_run;
    var _top = _s.error.startup_check ? 132 : 154;
    draw_set_color(make_color_rgb(125, 0, 7));
    draw_rectangle(0, _top, 320, 180, false);
    draw_set_color(c_red);
    draw_rectangle(0, _top, 319, 179, true);
    draw_set_color(c_white);
    draw_set_halign(fa_center);
    draw_text(160, _top + 2, "!! REPLAY DIVERGED - PLAYBACK MAY DIFFER !!");
    draw_text(160, _top + 13, "Frame " + string(_s.error.frame) + " / " + _s.error.kind
        + (_s.audit_failed ? " / LOG FAILED" : " / Replays/Audit"));
    if (_s.error.startup_check) {
        draw_text(160, 156, "Expected: " + string(_s.error.expected));
        draw_text(160, 167, "Actual: " + string(_s.error.actual));
    }
} else {
    var _box_h = string_height_ext(_message, 8, 300) + 6;
    var _box_top = 180 - 6 - _box_h;
    draw_set_color(c_black);
    draw_rectangle(4, _box_top, 315, _box_top + _box_h, false);
    draw_set_color(c_white);
    draw_text_ext(6, _box_top + 3, _message, 8, 300);

}
draw_set_font(_old_font);
draw_set_color(_old_color);
draw_set_alpha(_old_alpha);
draw_set_halign(_old_halign);
draw_set_valign(_old_valign);
matrix_set(matrix_world, _old_matrix);
