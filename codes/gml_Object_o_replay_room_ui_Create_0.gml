replay_settings_ensure();
replay_format_ensure();

ui_font = variable_global_exists("default_font") ? global.default_font : fnt_phosphor;
title_font = fnt_monacovs;

ui_w = 320;
ui_h = 180;
margin = 4;
button_w = 176;
button_h = 14;
button_x = (ui_w - button_w) * 0.5;
button_x2 = button_x + button_w - 1;
border_width=1;

title_y = 9;
file_label_y = 25;
file_button_y = 35;
key_label_y = 55;
key_button_y = 65;
play_button_y = 100;
play_button_h = 18;
info_y = play_button_y+play_button_h+4;
error_y = 134;
back_rect = [6, 165, 50, 175];

leaving = false;
download_required = false;
downloading = false;
hovering = "";
selected_path = "";
selected_replay = undefined;
selected_info = "";
key_path = global.op_replay_privkey;
if (key_path != "" && !file_exists(key_path)) {
    key_path = "";
    global.op_replay_privkey = "";
}
error_text = "";

var _finale = 0;
if (variable_global_exists("profile_file") && global.profile_file != "" && file_exists(global.profile_file)) {
    ini_open(global.profile_file);
    _finale = ini_read_real("profile", "finale_mode", 0);
    ini_close();
}
global.replay_back_room = _finale ? scene_mainmenu_finale : scene_mainmenu;

gui_scale = function() {
    var _gui_height = display_get_gui_height();
    var _reference = (room_height > 0) ? room_height : ui_h;
    return (_gui_height > 0) ? (_gui_height / _reference) : 1;
};

describe = function(_replay) {
    var _song = _replay.meta.song;
    var _player = string(_replay.meta.player.name);
    return string(_song.title) + "  -  " + string(_song.difficulty) + "  -  " + ((_player == "") ? "unknown" : _player);
};

select_recording = function(_replay) {
    selected_replay = _replay;
    selected_info = describe(_replay);
    download_required = false;
    error_text = replay_check_rules(_replay);
    if (error_text != "") return;
    error_text = replay_resolve_local(_replay.meta).error;
    if (error_text != "" && struct_exists(_replay.meta, "download_play")) {
        download_required = true;
        error_text = "No matching local chart. Download the recorded revision to play.";
    }
};

browsing = false;
recordings = [];
cursor_row = 0;
first_row = 0;
list_y = 23;
row_h = 13;
visible_rows = 10;
refresh_rect = [56, 165, 118, 175];

focus_recording = function(_index) {
    cursor_row = clamp(_index, 0, max(0, array_length(recordings) - 1));
    first_row = clamp(first_row, max(0, cursor_row - visible_rows + 1), cursor_row);
};

pick_replay = function() {
    var _keep = selected_path;
    if (browsing && array_length(recordings) > 0) _keep = recordings[cursor_row].path;
    recordings = replay_list_files();
    browsing = true;
    first_row = 0;
    focus_recording(0);
    for (var _i = 0; _i < array_length(recordings); _i++) {
        if (recordings[_i].path == _keep) {
            focus_recording(_i);
            break;
        }
    }
};

open_recording = function(_path) {
    browsing = false;
    error_text = "";
    download_required = false;
    selected_path = _path;
    selected_replay = undefined;
    selected_info = "";

    var _replay = replay_load_file(_path, key_path);
    if (!is_struct(_replay)) {
        error_text = global.replay_last_error;
        exit;
    }

    select_recording(_replay);
};

pick_key = function() {
    error_text = "";
    var _path = replay_pick_private_key();
    if (_path == "") {
        if (global.replay_last_error != "") {
            error_text = global.replay_last_error;
        }
        exit;
    }
    key_path = _path;
    global.op_replay_privkey = _path;
    replay_settings_save();
    if (selected_path == "") {
        exit;
    }

    // 已经选过回放的话，换密钥后立刻重读，省得再选一次文件
    var _replay = replay_load_file(selected_path, key_path);
    if (!is_struct(_replay)) {
        download_required = false;
        selected_replay = undefined;
        selected_info = "";
        error_text = global.replay_last_error;
        exit;
    }
    select_recording(_replay);
};

play = function() {
    if (leaving) {
        exit;
    }
    error_text = "";
    if (!is_struct(selected_replay)) {
        error_text = "Select a replay file first.";
        exit;
    }
    if (download_required) {
        error_text = vs_replay_download(id, selected_replay);
        downloading = error_text == "";
        exit;
    }
    if (!replay_launch(selected_replay)) {
        error_text = global.replay_last_error;
        exit;
    }
    leaving = true;
};

leave = function() {
    if (leaving) {
        exit;
    }
    leaving = true;
    audio_stop_all();
    var _transition = instance_create_depth(ui_w * 0.5, ui_h * 0.5, -10000, o_transition_diamond);
    if (instance_exists(_transition)) {
        with (_transition) {
            TweenEasyScale(1, 1, 320, 320, 0, 60, EaseOutQuad);
            next_room = global.replay_back_room;
            alarm[0] = 60;
        }
    } else {
        if (variable_global_exists("transition_occuring")) {
            global.transition_occuring = false;
        }
        room_goto(global.replay_back_room);
    }
};
draw_ui_button = function(_name, _x1, _y1, _x2, _y2, _text) {
    var _hot = (hovering == _name);
    draw_set_color(c_white);
    draw_rectangle(_x1, _y1, _x2, _y2, false);

    draw_set_color(_hot ? c_white : c_black);
    draw_rectangle(_x1+border_width, _y1+border_width, _x2-border_width, _y2-border_width, false);

    draw_set_color(_hot ? c_black : c_white);
    draw_text((_x1 + _x2) * 0.5, _y1 + ((_y2 - _y1 + 1) - string_height(_text)) * 0.5, _text);
};
