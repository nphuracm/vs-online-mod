function replay_sanitize_part(_value, _fallback) {
    var _text = string(_value);
    _text = string_replace_all(_text, "\\", "_");
    _text = string_replace_all(_text, "/", "_");
    _text = string_replace_all(_text, ":", "_");
    _text = string_replace_all(_text, "*", "_");
    _text = string_replace_all(_text, "?", "_");
    _text = string_replace_all(_text, "\"", "_");
    _text = string_replace_all(_text, "<", "_");
    _text = string_replace_all(_text, ">", "_");
    _text = string_replace_all(_text, "|", "_");
    if (_text == "") {
        return _fallback;
    }
    return _text;
}

function replay_pad2(_value) {
    var _text = string(floor(_value));
    return (string_length(_text) < 2) ? "0" + _text : _text;
}

/// 本地时间 YY-MM-DD HH-MM-SS；Windows 文件名不能包含冒号。
function replay_timestamp_now() {
    var _now = date_current_datetime();
    return replay_pad2(date_get_year(_now) mod 100)
        + "-" + replay_pad2(date_get_month(_now))
        + "-" + replay_pad2(date_get_day(_now))
        + " " + replay_pad2(date_get_hour(_now))
        + "-" + replay_pad2(date_get_minute(_now))
        + "-" + replay_pad2(date_get_second(_now));
}

/// <chart_id>.<难度>.<玩家名>.<YY-MM-DD HH-MM-SS>.vsr
function replay_file_name(_meta) {
    return replay_sanitize_part(_meta.song.chart_id, "unknown")
        + "." + replay_sanitize_part(_meta.song.difficulty, "UNKNOWN")
        + "." + replay_sanitize_part(_meta.player.name, "player")
        + "." + replay_timestamp_now()
        + ".vsr";
}

/// 把明文 buffer 按当前公钥加密成 VSRE 容器；失败返回 -1 并设置 global.replay_last_error。
function replay_encrypt_payload(_plain, _length) {
    var _key = global.op_replay_pubkey;
    var _block = replay_key_bytes(_key, false);
    if (_block <= 11) {
        global.replay_last_error = "Invalid public key: " + replay_dll_error();
        return -1;
    }

    var _max_plain = _block - 11;
    var _chunks = ceil(_length / _max_plain);
    var _output = buffer_create(12 + _chunks * _block, buffer_fixed, 1);
    buffer_seek(_output, buffer_seek_start, 0);
    buffer_write(_output, buffer_u32, global.replay_magic_crypt);
    buffer_write(_output, buffer_u16, 1);
    buffer_write(_output, buffer_u16, _block);
    buffer_write(_output, buffer_u32, _chunks);

    var _written = replay_rsa_encrypt(replay_buffer_address(_plain), _length,
                                     replay_buffer_address(_output), _chunks * _block, 12);
    if (_written != _chunks * _block) {
        buffer_delete(_output);
        global.replay_last_error = "RSA encryption failed: " + replay_dll_error();
        return -1;
    }

    // 密文是 DLL 直接写内存的，GM 的"已写入长度"还停在 12；在最后一个字节上原样读+写一次，
    // 把长度推到整个容器，否则 buffer_save 只写 12 字节头。
    var _total = 12 + _chunks * _block;
    buffer_seek(_output, buffer_seek_start, _total - 1);
    var _last = buffer_read(_output, buffer_u8);
    buffer_seek(_output, buffer_seek_start, _total - 1);
    buffer_write(_output, buffer_u8, _last);
    buffer_seek(_output, buffer_seek_start, 0);
    return _output;
}

function replay_next_path(_replay) {
    var _directory = replay_resolve_save_dir();
    var _name = replay_file_name(_replay.meta);
    var _stem = string_copy(_name, 1, string_length(_name) - 4);
    var _suffix = 2;
    while (file_exists(_directory + _name)) {
        _name = _stem + "_" + string(_suffix) + ".vsr";
        _suffix++;
    }
    return _directory + _name;
}

/// 保存一份回放到 Replays/，返回写入路径；失败返回空字符串。
function replay_save_file(_replay) {
    replay_format_ensure();
    global.replay_last_error = "";
    global.replay_last_save_note = "";
    if (!is_struct(_replay)) {
        global.replay_last_error = "Nothing to save.";
        return "";
    }

    var _path = replay_next_path(_replay);
    var _plain = replay_serialize(_replay);
    if (_plain < 0) return "";
    var _plain_length = buffer_tell(_plain);
    var _output = -1;
    var _encrypting = (global.op_replay_encrypt != 0) && (global.op_replay_pubkey != "");
    if (global.op_replay_encrypt != 0 && global.op_replay_pubkey == "") {
        buffer_delete(_plain);
        global.replay_last_error = "Set a public key before saving encrypted replays.";
        return "";
    }
    if (_encrypting) {
        _output = replay_encrypt_payload(_plain, _plain_length);
        if (_output < 0) {
            buffer_delete(_plain);
            return "";
        } else {
            buffer_delete(_plain);
        }
    } else {
        _output = _plain;
    }

    buffer_save(_output, _path);
    buffer_delete(_output);

    if (!file_exists(_path)) {
        global.replay_last_error = "Cannot write replay file: " + _path;
        return "";
    }
    return _path;
}

/// 读取一份回放；_key_path 为空时只读未加密的回放。失败返回 undefined 并设置 global.replay_last_error。
function replay_load_file(_path, _key_path) {
    replay_format_ensure();
    global.replay_last_error = "";
    if (!is_string(_path) || _path == "") {
        global.replay_last_error = "No replay file selected.";
        return undefined;
    }

    var _file = -1;
    try {
        _file = buffer_load(replay_relative_to_save_dir(_path));
    } catch (_load_error) {
        global.replay_last_error = "Cannot read file: " + _path + " (" + string(_load_error) + ")";
        return undefined;
    }
    if (_file < 0) {
        global.replay_last_error = "Cannot read file: " + _path;
        return undefined;
    }

    var _size = buffer_get_size(_file);
    var _replay = undefined;
    if (_size > 134217728 || _size < 12) {
        global.replay_last_error = "Not a replay file.";
    } else {
        buffer_seek(_file, buffer_seek_start, 0);
        var _magic = buffer_read(_file, buffer_u32);
        if (_magic == global.replay_magic_plain) {
            buffer_seek(_file, buffer_seek_start, 0);
            _replay = replay_deserialize(_file, _size);
        } else if (_magic == global.replay_magic_crypt) {
            _replay = replay_load_encrypted(_file, _size, _key_path);
        } else {
            global.replay_last_error = "Not a replay file.";
        }
    }

    buffer_delete(_file);
    if (is_struct(_replay)) _replay.source_filename = filename_name(_path);
    return _replay;
}

function replay_load_encrypted(_file, _size, _key_path) {
    var _version = buffer_read(_file, buffer_u16);
    var _block = buffer_read(_file, buffer_u16);
    var _chunks = buffer_read(_file, buffer_u32);

    if (_version != 1) {
        global.replay_last_error = "Unsupported encrypted replay version: " + string(_version);
        return undefined;
    }
    if (_block <= 11 || _chunks <= 0 || _size != 12 + _chunks * _block) {
        global.replay_last_error = "Encrypted replay is corrupted.";
        return undefined;
    }
    if (_key_path == "" || !file_exists(_key_path)) {
        global.replay_last_error = "This replay is encrypted. Select a private key.";
        return undefined;
    }

    var _key_bytes = replay_key_bytes(_key_path, true);
    if (_key_bytes <= 11) {
        global.replay_last_error = "Invalid private key: " + replay_dll_error();
        return undefined;
    }
    if (_key_bytes != _block) {
        global.replay_last_error = "Private key does not match this replay (key "
            + string(_key_bytes) + " bytes, replay " + string(_block) + " bytes).";
        return undefined;
    }

    var _capacity = _chunks * (_block - 11);
    var _plain = buffer_create(_capacity, buffer_fixed, 1);
    var _length = replay_rsa_decrypt(replay_buffer_address(_file), _chunks * _block,
                                     replay_buffer_address(_plain), _capacity, 12);
    var _replay = undefined;
    if (_length <= 0) {
        global.replay_last_error = "Failed to decrypt replay: " + replay_dll_error();
    } else {
        _replay = replay_deserialize(_plain, _length);
    }
    buffer_delete(_plain);
    return _replay;
}

/// 录制结束后自动保存（由 initiategame 里的 mod_init 调用一次）。
function replay_save_install(_enabled = true) {
    if (variable_global_exists("replay_save_installed") && global.replay_save_installed == _enabled) return;
    global.replay_save_installed = _enabled;
    if (_enabled) replay_on_recorded(replay_auto_save);
    else replay_off_recorded(replay_auto_save);
}

function replay_auto_save(_replay) {
    if (struct_get_fallback(_replay, "private_match", false)) return;
    if (_replay.meta.result.reason != "clear" && _replay.meta.result.reason != "failed") return;
    var _text = "";
    try {
        // VSRE encryption must never fall back to a plaintext .vsr.
        if (global.op_replay_encrypt == 0 && global.replay_save_dir == working_directory + "Replays/"
            && struct_get_fallback(_replay, "writer_complete", false)) {
            var _next = replay_next_path(_replay);
            if (replay_writer_submit(_replay, _replay, "Replays/" + filename_name(_next), true)) return;
        }
        var _path = replay_save_file(_replay);
        if (_path == "") {
            _text = "Save failed: " + global.replay_last_error;
            show_debug_message("replay: save failed: " + global.replay_last_error);
        } else if (global.replay_last_save_note != "") {
            _text = global.replay_last_save_note + " (saved: " + filename_name(_path) + ")";
            show_debug_message("replay: saved " + _path);
        } else {
            _text = "Saved: " + filename_name(_path);
            show_debug_message("replay: saved " + _path);
        }
    } catch (_error) {
        _text = "Save failed: " + string(_error);
        show_debug_message("replay: save exception: " + string(_error));
    }
    replay_toast(_text);
}
