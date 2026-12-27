if (!instance_exists(cc))
{
    exit;
}
if (is_spectate && replay_stream_spectate_waiting() && !instance_exists(o_2024pause)
    && cc.can_pause
    && !(variable_global_exists("still_in_prologue") && global.still_in_prologue)
    && !(variable_global_exists("multiplayerLobby") && global.multiplayerLobby)
    && !instance_exists(o_textbox)
    && input_check_pressed(6))
{
    instance_create_depth(0, 0, -500, o_2024pause);
}
cur_ms = cc.currentms;
// cc 的 Begin Step 每帧都会把光标藏成 cr_none（global.op_hide_cursor），这里每帧盖回来
if (variable_global_exists("op_hide_cursor") && global.op_hide_cursor)
{
    window_set_cursor(cr_default);
}
if (total_ms <= 0)
{
    if (variable_global_exists("loadaudio") && vs_live_run_duration(global.loadaudio) > 0)
    {
        total_ms = vs_live_run_duration(global.loadaudio) * 1000;
    }
    else if (replay_play_active() && is_struct(global.replay_play_replay))
    {
        total_ms = global.replay_play_replay.last_ms();
    }
}
var _layout = layout();
var _scale = gui_scale();
var _mouse_x = device_mouse_x_to_gui(0) / _scale;
var _mouse_y = device_mouse_y_to_gui(0) / _scale;
var _view_w = display_get_gui_width() / _scale;
var _view_h = display_get_gui_height() / _scale;
hover_fold = !is_spectate && point_in_rectangle(_mouse_x, _mouse_y,
    x + menu_w - bar_h, y, x + menu_w - 1, y + bar_h - 1);
if (!dragging && hover_fold && mouse_check_button_pressed(mb_left)) {
    collapsed = !collapsed;
    hover_button = false;
    y = max(0, min(y, _view_h - layout().win_h));
    exit;
}
if (dragging)
{
    if (mouse_check_button(mb_left))
    {
        x = clamp(_mouse_x - drag_dx, 0, _view_w - menu_w);
        y = clamp(_mouse_y - drag_dy, 0, _view_h - _layout.win_h);
    }
    else
    {
        dragging = false;
    }
}
else if (mouse_check_button_pressed(mb_left))
{
    if (point_in_rectangle(_mouse_x, _mouse_y, x, y, x + menu_w - 1, y + bar_h - 1))
    {
        dragging = true;
        drag_dx = _mouse_x - x;
        drag_dy = _mouse_y - y;
    }
}
if (collapsed) exit;
var _btn = _layout.btn_rect;
hover_button = point_in_rectangle(_mouse_x, _mouse_y, _btn[0], _btn[1], _btn[2], _btn[3]);
if (!dragging && !global.paused && hover_button && mouse_check_button_pressed(mb_left))
{
    speed_index = (speed_index + 1) mod array_length(speeds);
    replay_play_set_speed(speeds[speed_index]);
}
