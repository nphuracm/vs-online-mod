if (replay_play_active() && global.replay_run.finished) exit;
var _scale = gui_scale();
var _old_matrix = matrix_get(matrix_world);
matrix_set(matrix_world, matrix_build(0, 0, 0, 0, 0, 0, _scale, _scale, 1));
var _layout = layout();
var _left = x;
var _top = y;
var _right = x + menu_w - 1;
var _bottom = _top + _layout.win_h - 1;
var _old_font = draw_get_font();
var _old_color = draw_get_color();
var _old_alpha = draw_get_alpha();
var _old_halign = draw_get_halign();
var _old_valign = draw_get_valign();
draw_set_alpha(1);
draw_set_valign(fa_top);
draw_set_color(c_black);
draw_rectangle(_left, _top, _right, _bottom, false);
draw_set_color(c_white);
draw_rectangle(_left, _top, _right, _top + bar_h - 1, false);
draw_rectangle(_left, _top, _left + border_w - 1, _bottom, false);
draw_rectangle(_right - border_w + 1, _top, _right, _bottom, false);
draw_rectangle(_left, _bottom - border_w + 1, _right, _bottom, false);
draw_set_font(title_font);
draw_set_halign(fa_center);
draw_set_color(c_black);
draw_text((_left + _right) * 0.5, _layout.title_y, _layout.title_text);
if (!is_spectate) {
    var _cx = _right - floor(bar_h / 2);
    var _cy = _top + floor(bar_h / 2);
    if (hover_fold) {
        draw_rectangle(_right - bar_h + 2, _top + 1, _right - 1, _top + bar_h - 2, false);
        draw_set_color(c_white);
    }
    draw_line(_cx - 3, _cy, _cx + 3, _cy);
    if (collapsed) draw_line(_cx, _cy - 3, _cx, _cy + 3);
}
if (!collapsed) {
    draw_set_color(c_white);
    draw_set_font(menu_font);
    draw_set_halign(fa_left);
    if (is_spectate) {
        var _meta = replay_stream_spectate_meta();
        var _name = (is_struct(_meta) && _meta.player.name != "") ? _meta.player.name : "unknown";
        if (string_length(_name) > 14) {
            _name = string_copy(_name, 1, 14);
        }
        draw_set_color(c_white);
        draw_text(_left + pad, _layout.player_y, _name);
        draw_set_halign(fa_right);
        var _status = replay_stream_spectate_status();
        var _status_text = (_status == "end") ? "ENDED" : ((_status == "gap") ? "GAP" : "LIVE");
        if (_status != "end" && _status != "gap" && replay_stream_spectate_waiting()) {
            _status_text = "WAIT";
        }
        draw_set_color((_status == "gap") ? c_red : c_white);
        draw_text(_right - pad, _layout.player_y, _status_text);
        draw_set_halign(fa_left);
    }
    draw_set_color(c_white);
    draw_text(_left + pad, _layout.spd_y, "SPD");
    var _btn = _layout.btn_rect;
    draw_set_color(hover_button ? c_white : c_black);
    draw_rectangle(_btn[0], _btn[1], _btn[2], _btn[3], false);
    draw_set_color(hover_button ? c_black : c_white);
    draw_rectangle(_btn[0], _btn[1], _btn[0] + border_w - 1, _btn[3], false);
    draw_rectangle(_btn[2] - border_w + 1, _btn[1], _btn[2], _btn[3], false);
    draw_rectangle(_btn[0], _btn[1], _btn[2], _btn[1] + border_w - 1, false);
    draw_rectangle(_btn[0], _btn[3] - border_w + 1, _btn[2], _btn[3], false);
    draw_set_halign(fa_center);
    draw_text((_btn[0] + _btn[2]) * 0.5, _btn[1] + ((_btn[3] - _btn[1] + 1) - string_height(speed_labels[speed_index])) * 0.5, speed_labels[speed_index]);
    draw_set_color(c_white);
    draw_rectangle(_layout.bar_x1, _layout.bar_y, _layout.bar_x2, _layout.bar_y, false);
    var _progress = (total_ms > 0) ? clamp(cur_ms / total_ms, 0, 1) : 0;
    var _marker_x = lerp(_layout.bar_x1, _layout.bar_x2 - 1, _progress);
    draw_rectangle(_marker_x, _layout.bar_y - 1, _marker_x + 1, _layout.bar_y + 1, false);
    var _center_x = (_left + _right) * 0.5;
    draw_text(_center_x, _layout.time_y, format_ms(cur_ms));
    draw_text(_center_x, _layout.time_y + _layout.line_h, "/");
    draw_text(_center_x, _layout.time_y + _layout.line_h * 2, format_ms(total_ms));

    if (is_spectate) {
        var _res = replay_stream_spectate_result();
        var _row = _layout.spec_row_h;
        draw_set_color(c_white);
        draw_rectangle(_layout.bar_x1, _layout.spec_y - 2, _layout.bar_x2, _layout.spec_y - 2, false);
        if (!is_struct(_res)) {
            draw_set_color(c_gray);
            draw_text(_left + pad, _layout.spec_y, "waiting for data");
        } else {
            draw_set_color(c_white);
            draw_text(_left + pad, _layout.spec_y,
                "AC " + string_format(_res.acrit, 1, 0) + "  CR " + string_format(_res.crit, 1, 0));
            draw_text(_left + pad, _layout.spec_y + _row,
                "GR " + string_format(_res.great, 1, 0) + "  GD " + string_format(_res.good, 1, 0)
                + "  MS " + string_format(_res.miss, 1, 0));
            var _combo = struct_exists(_res, "combo") ? _res.combo : _res.max_combo;
            draw_text(_left + pad, _layout.spec_y + _row * 2,
                "CB " + string_format(_combo, 1, 0) + "  MAX " + string_format(_res.max_combo, 1, 0));
            draw_text(_left + pad, _layout.spec_y + _row * 3,
                "SC " + string_format(_res.acc_score, 1, 0) + "  EX " + string_format(_res.ex_score, 1, 0));

            if (_res.health_ratio >= 0) {
                var _hr = clamp(_res.health_ratio, 0, 1);
                draw_set_color(c_gray);
                draw_rectangle(_layout.bar_x1, _layout.health_y, _layout.bar_x2, _layout.health_y + _layout.health_h - 1, false);
                draw_set_color(c_white);
                draw_rectangle(_layout.bar_x1, _layout.health_y, _layout.bar_x1 + (_layout.bar_x2 - _layout.bar_x1) * _hr, _layout.health_y + _layout.health_h - 1, false);
            }
        }
    }

}
// Keep the badge visible even with the playback controls folded.
if (!is_spectate && replay_play_active() && global.replay_run.pause_start_us >= 0) {
    var _run = global.replay_run;
    var _elapsed = (_run.clock_us - _run.pause_start_us) / 1000000;
    var _width = min(menu_w, floor((room_width - menu_w) * 0.5) - 2 * pad);
    var _center = pad + _width * 0.5;
    draw_set_alpha(1);
    draw_set_color(#C02432);
    draw_rectangle(pad, pad, pad + _width - 1, pad + 29, false);
    draw_set_color(c_white);
    draw_set_halign(fa_center);
    draw_set_valign(fa_middle);
    draw_set_font(title_font);
    draw_text(_center, pad + 9, "PAUSE (" + string(_run.pause_count) + ")");
    draw_set_font(menu_font);
    draw_text(_center, pad + 21, string_format(_elapsed, 1, 2) + "s");
}
draw_set_font(_old_font);
draw_set_color(_old_color);
draw_set_alpha(_old_alpha);
draw_set_halign(_old_halign);
draw_set_valign(_old_valign);
matrix_set(matrix_world, _old_matrix);
