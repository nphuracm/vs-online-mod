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
            break;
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
else if (keyboard_check_pressed(13))
{
    play();
}
