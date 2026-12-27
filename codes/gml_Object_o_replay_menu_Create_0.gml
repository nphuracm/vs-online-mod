menu_font = variable_global_exists("default_font") ? global.default_font : fnt_phosphor;
title_font = fnt_monacovs;

is_spectate = replay_spectate_active();
pad = 6;
bar_h = 12;
border_w = 1;
menu_w = is_spectate ? 156 : 114;

collapsed = false;
hover_fold = false;
dragging = false;
drag_dx = 0;
drag_dy = 0;
hover_button = false;

cur_ms = 0;
total_ms = 0;

speeds = [0.25, 0.5, 0.75, 1, 1.5, 2];
speed_labels = ["0.25x", "0.5x", "0.75x", "1x", "1.5x", "2x"];
speed_index = 3;

x = room_width * 0.5 - menu_w * 0.5;
y = 6;

/// GUI 层的像素尺寸通常等于窗口尺寸，和 320x180 的房间坐标不是一个尺度，
/// 所以绘制时按 gui_height / room_height 做等比缩放，坐标仍按房间尺度书写。
gui_scale = function() {
    var _gui_h = display_get_gui_height();
    var _ref = (room_height > 0) ? room_height : 180;
    return (_gui_h > 0) ? (_gui_h / _ref) : 1;
};

_pad_num = function(_value, _width) {
    var _text = string(_value);
    while (string_length(_text) < _width) {
        _text = "0" + _text;
    }
    return _text;
};

format_ms = function(_ms) {
    var _t = max(0, floor(_ms));
    return _pad_num(floor(_t / 60000), 2)
        + ":" + _pad_num(floor((_t mod 60000) / 1000), 2)
        + "." + _pad_num(_t mod 1000, 3);
};

/// 计算各部件位置。会临时改绘制状态，所以进出都保存/恢复——它也会在 Step 里被调用。
layout = function() {
    var _old_font = draw_get_font();
    var _old_valign = draw_get_valign();
    draw_set_valign(fa_top);

    var _left = x;
    var _top = y;
    var _right = x + menu_w - 1;

    draw_set_font(title_font);
    var _title_text = is_spectate ? "SPECTATE" : "REPLAY";
    var _title_y = _top + floor((bar_h - string_height(_title_text)) * 0.5) + 3;

    draw_set_font(menu_font);
    var _cy = _top + bar_h + pad;
    var _player_y = _cy;
    var _player_h = 0;
    if (is_spectate) {
        _player_h = string_height("A");
        _cy += _player_h + 1;
    }

    var _spd_y = _cy;
    _cy += string_height("SPD") + 1;

    var _btn_h = max(string_height("0.5x") + 8, 14);
    var _btn_y = _cy;
    _cy += _btn_h + pad;

    var _bar_y = _cy + 2;
    _cy = _bar_y + 5;

    var _time_y = _cy;
    var _line_h = string_height("00:00.000");
    _cy += _line_h * 3 + pad;

    var _spec_y = 0;
    var _spec_row_h = 0;
    var _health_y = 0;
    var _health_h = 0;
    if (is_spectate) {
        _spec_y = _cy;
        _spec_row_h = string_height("AC 0000");
        _cy += _spec_row_h * 4 + 2;
        _health_y = _cy;
        _health_h = 3;
        _cy += _health_h + pad;
    }

    var _result = {
        win_h: collapsed ? bar_h : _cy - _top,
        right: _right,
        title_text: _title_text,
        title_y: _title_y,
        player_y: _player_y,
        player_h: _player_h,
        spd_y: _spd_y,
        btn_rect: [_left + pad, _btn_y, _right - pad, _btn_y + _btn_h - 1],
        bar_y: _bar_y,
        bar_x1: _left + pad,
        bar_x2: _right - pad,
        time_y: _time_y,
        line_h: _line_h,
        spec_y: _spec_y,
        spec_row_h: _spec_row_h,
        health_y: _health_y,
        health_h: _health_h
    };

    draw_set_font(_old_font);
    draw_set_valign(_old_valign);
    return _result;
};
