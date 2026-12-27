/// 回放设置：保存时是否加密、加密用的公钥、播放时用的私钥。
/// 三项都存在 system ini 的 [replay] 段里，和游戏自己的设置放在一起。

function replay_settings_ensure() {
    if (variable_global_exists("replay_settings_ready")) {
        return;
    }
    global.replay_settings_ready = true;
    global.op_replay_encrypt = 0;
    global.op_replay_pubkey = "";
    global.op_replay_privkey = "";
    global.replay_pubkey_state = "";
    global.replay_save_dir = working_directory + "Replays/";
    global.replay_save_dir_resolved = "";
    global.replay_last_error = "";
    global.replay_last_save_note = "";
    global.replay_toast_text = "";
    global.replay_toast_until = 0;
}

function replay_settings_load() {
    replay_settings_ensure();
    ini_open("system");
    global.op_replay_encrypt = ini_read_real("replay", "encrypt", 0);
    global.op_replay_pubkey = ini_read_string("replay", "pubkey", "");
    global.op_replay_privkey = ini_read_string("replay", "privkey", "");
    ini_close();
    replay_settings_refresh_pubkey_state();
}

function replay_settings_save() {
    replay_settings_ensure();
    ini_open("system");
    ini_write_real("replay", "encrypt", global.op_replay_encrypt);
    ini_write_string("replay", "pubkey", global.op_replay_pubkey);
    ini_write_string("replay", "privkey", global.op_replay_privkey);
    ini_close();
}

/// 回放写盘用的目录。GameMaker 会自己把 working_directory 下的写入重定向到存档区，直接用即可。
function replay_resolve_save_dir() {
    replay_settings_ensure();
    if (global.replay_save_dir_resolved == "") {
        global.replay_save_dir_resolved = global.replay_save_dir;
    }
    if (!directory_exists(global.replay_save_dir_resolved)) {
        directory_create(global.replay_save_dir_resolved);
    }
    return global.replay_save_dir_resolved;
}

/// Keep the same sandbox path for enumeration and buffer_load.
function replay_list_files() {
    replay_resolve_save_dir();
    var _files = [];
    var _name = file_find_first("Replays/*.vsr", 0);
    while (_name != "") {
        var _base = filename_name(_name);
        if (string_lower(filename_ext(_base)) == ".vsr") {
            // Generated names end in .YY-MM-DD HH-MM-SS[_N].vsr.
            // Imported names without a timestamp sort alphabetically below them.
            var _stem = string_copy(_base, 1, string_length(_base) - 4);
            var _dot = string_last_pos(".", _stem);
            var _stamp = string_copy(_stem, _dot + 1, 17);
            var _tail = string_delete(_stem, 1, _dot + 17);
            var _label = _base;
            if (_dot > 1 && string_length(_stamp) == 17 && string_length(string_digits(_stamp)) == 12
                && string_char_at(_stamp, 9) == " " && (_tail == "" || string_pos("_", _tail) == 1)) {
                _label = string_copy(_stem, 1, _dot - 1) + _tail;
            } else {
                _stamp = "";
            }
            array_push(_files, {path: "Replays/" + _base, label: _label, stamp: _stamp});
        }
        _name = file_find_next();
    }
    file_find_close();
    array_sort(_files, function(_a, _b) {
        if (_a.stamp != _b.stamp) return _a.stamp > _b.stamp ? -1 : 1;
        if (_a.path == _b.path) return 0;
        return _a.path < _b.path ? -1 : 1;
    });
    return _files;
}

/// 弹一条 6 秒的提示（结算页底部），保存成功/失败都走这里。
function replay_toast(_text) {
    global.replay_toast_text = string(_text);
    global.replay_toast_until = get_timer() + 6000000;
}

/// 公钥有效性只在选择/启动时算一次，options 的 to_string 每帧读缓存，避免每帧读文件。
function replay_settings_refresh_pubkey_state() {
    replay_settings_ensure();
    global.replay_pubkey_state = (global.op_replay_pubkey == "") ? "" : replay_key_check(global.op_replay_pubkey, false);
}

/// 往系统设置的分类列表里加一个 Replay Mod 分类，并注册两个选项。
/// 由 obj_pre_init 在 define_options() 之后调用（见 codepatches.final.json）。
function replay_options_register() {
    replay_settings_ensure();
    if (variable_global_exists("replay_options_registered")) {
        return;
    }
    global.replay_options_registered = true;
    replay_settings_load();

    var _category = { title: "Replays", options: [] };
    array_push(global.options_categories, _category);
    var _category_index = array_length(global.options_categories) - 1;

    var _encrypt = {
        name: "Encrypt Replays",
        description: "Encrypts saved replay files with the selected RSA public key.",
        type: 0,
        values: ["Disabled", "Enabled"],
        default_value: 0,
        max_value: 1,
        key: ["system", "replay", "encrypt"],
        varname: "op_replay_encrypt"
    };
    array_push(global.system_options, _encrypt);
    array_push(global.options_categories[_category_index].options, array_length(global.system_options) - 1);

    var _pubkey = {
        name: "Replay Public Key",
        description: "Public key (.pem) used when encrypting replays. Press to choose a file.",
        type: 3,
        read_value: function() {
            return global.op_replay_pubkey;
        },
        to_string: function(_value) {
            if (global.op_replay_pubkey == "") {
                return "(none)";
            }
            return filename_name(global.op_replay_pubkey) + ((global.replay_pubkey_state == "") ? "" : " (!)");
        },
        do_function: function() {
            var _path = replay_pick_file("Select replay public key", "*.pem;*.key;*.txt;*.der", "");
            if (_path == "") {
                return;
            }
            var _check = replay_key_check(_path, false);
            if (_check != "") {
                play_se(buzzer);
                show_debug_message("replay: invalid public key " + _path + ": " + _check);
                return;
            }
            global.op_replay_pubkey = _path;
            replay_settings_refresh_pubkey_state();
            replay_settings_save();
            play_se(select);
        }
    };
    array_push(global.system_options, _pubkey);
    array_push(global.options_categories[_category_index].options, array_length(global.system_options) - 1);

    option_read_value(_encrypt);
    option_read_value(_pubkey);
    replay_settings_refresh_pubkey_state();
}

/// 定义 SVCExtension 里回放相关的导出函数。DLL 不存在时返回 false，调用方自行降级。
function replay_ext2_ensure() {
    if (variable_global_exists("replay_ext2_ready")) {
        return global.replay_ext2_ready;
    }
    global.replay_ext2_ready = false;
    replay_ext_ensure();
    if (!global.replay_ext_ready) {
        return false;
    }

    var _dll = program_directory + "ReplayModDependcies.dll";
    try {
        global.replay_ext_version = external_define(_dll, "svc_version", dll_cdecl, ty_real, 0);
        global.replay_ext_check_key = external_define(_dll, "rsa_check_key", dll_cdecl, ty_string, 2, ty_string, ty_real);
        global.replay_ext_load_key = external_define(_dll, "rsa_load_key", dll_cdecl, ty_real, 2, ty_string, ty_real);
        global.replay_ext_key_size = external_define(_dll, "rsa_key_size", dll_cdecl, ty_real, 0);
        global.replay_ext_encrypt = external_define(_dll, "rsa_encrypt_buffer", dll_cdecl, ty_real, 5, ty_real, ty_real, ty_real, ty_real, ty_real);
        global.replay_ext_decrypt = external_define(_dll, "rsa_decrypt_buffer", dll_cdecl, ty_real, 5, ty_real, ty_real, ty_real, ty_real, ty_real);
        global.replay_ext_rsa_error = external_define(_dll, "rsa_last_error", dll_cdecl, ty_string, 0);
        global.replay_ext_open_file = external_define(_dll, "open_file_dialog", dll_cdecl, ty_string, 3, ty_string, ty_string, ty_string);
    } catch (_error) {
        return false;
    }

    if (external_call(global.replay_ext_version) < 8
        || global.replay_ext_check_key < 0 || global.replay_ext_load_key < 0
        || global.replay_ext_key_size < 0 || global.replay_ext_encrypt < 0 || global.replay_ext_decrypt < 0
        || global.replay_ext_rsa_error < 0 || global.replay_ext_open_file < 0) {
        return false;
    }

    global.replay_ext2_ready = true;
    return true;
}

/// 检查密钥文件；成功返回空字符串，失败返回原因。
function replay_key_check(_path, _want_private) {
    if (!replay_ext2_ensure()) {
        return "ReplayModDependcies.dll is missing or outdated";
    }
    if (_path == "") {
        return "no key file selected";
    }
    return external_call(global.replay_ext_check_key, _path, _want_private ? 1 : 0);
}

/// 载入密钥并返回模长（字节）；失败返回 0。后续加解密用这次载入的密钥。
function replay_key_bytes(_path, _want_private) {
    if (!replay_ext2_ensure()) {
        return 0;
    }
    if (_path == "") {
        return 0;
    }
    if (external_call(global.replay_ext_load_key, _path, _want_private ? 1 : 0) == 0) {
        return 0;
    }
    return external_call(global.replay_ext_key_size);
}

function replay_dll_error() {
    if (!replay_ext2_ensure()) {
        return "ReplayModDependcies.dll is missing or outdated";
    }
    return external_call(global.replay_ext_rsa_error);
}

/// buffer_get_address() 返回的是 ptr 类型：既不能直接做加法（DoAdd 报 illegal pointer use），
/// 也不能直接塞进 external_call（会变成 0）。先 int64() 再 real() 转成 < 2^53 的精确整数。
function replay_buffer_address(_buffer) {
    return real(int64(buffer_get_address(_buffer)));
}

/// 偏移量作为单独参数传给 DLL：加密时是输出偏移，解密时是输入偏移。
function replay_rsa_encrypt(_input_address, _input_length, _output_address, _output_capacity, _output_offset) {
    if (!replay_ext2_ensure()) {
        return -1;
    }
    return external_call(global.replay_ext_encrypt, _input_address, _input_length, _output_address, _output_capacity, _output_offset);
}

function replay_rsa_decrypt(_input_address, _input_length, _output_address, _output_capacity, _input_offset) {
    if (!replay_ext2_ensure()) {
        return -1;
    }
    return external_call(global.replay_ext_decrypt, _input_address, _input_length, _output_address, _output_capacity, _input_offset);
}

/// 回放文件的真实路径：文件框给的是存档区物理路径，GM 的 buffer_load 用相对路径更稳。
function replay_relative_to_save_dir(_path) {
    try {
        var _base = string(game_save_id);
        if (_base != "" && string_pos(_base, _path) == 1) {
            return "Replays/" + filename_name(_path);
        }
    } catch (_e) {}
    return _path;
}

/// 打开 GameMaker 自带的文件选择框；取消返回空字符串。
/// _patterns 用分号分隔（如 "*.pem;*.key"），转换成 GM 的 "描述|模式|描述|模式" 过滤串。
function replay_pick_file(_title, _patterns, _initial_directory) {
    replay_settings_ensure();
    global.replay_last_error = "";
    var _filter = "Supported files (" + _patterns + ")|" + _patterns + "|All files (*.*)|*.*";
    var _path = get_open_filename_ext(_filter, "", _initial_directory, _title);
    if (is_string(_path)) {
        return _path;
    }
    if (typeof(_path) == "null") {
        return "";
    }

    // GM 2024.14 在本游戏里 get_open_filename_ext 返回 real 0、不弹框，退回 DLL 的文件框。
    if (!replay_ext2_ensure()) {
        global.replay_last_error = "ReplayModDependcies.dll is missing or outdated";
        return "";
    }
    _path = external_call(global.replay_ext_open_file, _title, _patterns, _initial_directory);
    if (!is_string(_path)) {
        global.replay_last_error = "File dialog unavailable (" + typeof(_path) + ")";
        return "";
    }
    return _path;
}

/// 选择回放用的私钥（播放时解密用）。取消/无效都返回空字符串并设置 global.replay_last_error。
function replay_pick_private_key() {
    var _path = replay_pick_file("Select replay private key", "*.pem;*.key;*.txt;*.der", "");
    if (_path == "") {
        return "";
    }
    var _check = replay_key_check(_path, true);
    if (_check != "") {
        global.replay_last_error = "Invalid private key: " + _check;
        return "";
    }
    global.replay_last_error = "";
    return _path;
}
