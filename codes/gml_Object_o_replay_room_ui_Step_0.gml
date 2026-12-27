if (leaving)
{
    exit;
}

window_set_cursor(cr_default);

var _scale = gui_scale();
var _mouse_x = device_mouse_x_to_gui(0) / _scale;
var _mouse_y = device_mouse_y_to_gui(0) / _scale;

hovering = "";
if (downloading) {
    var _live = vs_live_session();
    if (!is_struct(_live) || _live.origin != "replay" || _live.context != id) {
        downloading = false;
        error_text = "Download Play stopped.";
    } else if (keyboard_check_pressed(27) || (mouse_check_button_pressed(mb_left)
        && point_in_rectangle(_mouse_x, _mouse_y, back_rect[0], back_rect[1], back_rect[2], back_rect[3]))) {
        vs_live_discard();
        downloading = false;
    }
    exit;
}
if (browsing) {
    var _click = mouse_check_button_pressed(mb_left);
    var _count = array_length(recordings);
    var _row = floor((_mouse_y - list_y) / row_h);
    var _over = _mouse_x >= 6 && _mouse_x < ui_w - 6 && _row >= 0
        && _row < visible_rows && first_row + _row < _count;
    if (point_in_rectangle(_mouse_x, _mouse_y, back_rect[0], back_rect[1], back_rect[2], back_rect[3])) hovering = "back";
    if (point_in_rectangle(_mouse_x, _mouse_y, refresh_rect[0], refresh_rect[1], refresh_rect[2], refresh_rect[3])) hovering = "refresh";
    if (keyboard_check_pressed(vk_escape) || (_click && hovering == "back")) {
        browsing = false;
        exit;
    }
    if (keyboard_check_pressed(vk_f5) || (_click && hovering == "refresh")) {
        pick_replay();
        exit;
    }
    if (_count == 0) exit;
    if (keyboard_check_pressed(vk_up)) focus_recording(cursor_row - 1);
    if (keyboard_check_pressed(vk_down)) focus_recording(cursor_row + 1);
    if (keyboard_check_pressed(vk_pageup)) focus_recording(cursor_row - visible_rows);
    if (keyboard_check_pressed(vk_pagedown)) focus_recording(cursor_row + visible_rows);
    if (keyboard_check_pressed(vk_home)) focus_recording(0);
    if (keyboard_check_pressed(vk_end)) focus_recording(_count - 1);
    if (_click && _over) {
        open_recording(recordings[first_row + _row].path);
    } else if (keyboard_check_pressed(vk_enter)) {
        open_recording(recordings[cursor_row].path);
    } else {
        var _wheel = mouse_wheel_down() - mouse_wheel_up();
        first_row = clamp(first_row + 3 * _wheel, 0, max(0, _count - visible_rows));
        if (_over) hovering = "row" + string(_row);
        cursor_row = clamp(cursor_row, first_row, first_row + visible_rows - 1);
    }
    exit;
}
if (point_in_rectangle(_mouse_x, _mouse_y, button_x, file_button_y, button_x2, file_button_y + button_h - 1))
{
    hovering = "file";
}
else if (point_in_rectangle(_mouse_x, _mouse_y, button_x, key_button_y, button_x2, key_button_y + button_h - 1))
{
    hovering = "key";
}
else if (point_in_rectangle(_mouse_x, _mouse_y, button_x, play_button_y, button_x2, play_button_y + play_button_h - 1))
{
    hovering = "play";
}
else if (point_in_rectangle(_mouse_x, _mouse_y, back_rect[0], back_rect[1], back_rect[2], back_rect[3]))
{
    hovering = "back";
}

if (mouse_check_button_pressed(mb_left))
{
    switch (hovering)
    {
        case "file":
            pick_replay();
            exit;
        case "key":
            pick_key();
            break;
        case "play":
            play();
            break;
        case "back":
            leave();
            break;
    }
}

if (keyboard_check_pressed(27))
{
    leave();
}
else if (keyboard_check_pressed(vk_enter))
{
    if (selected_path == "") pick_replay(); else play();
}
