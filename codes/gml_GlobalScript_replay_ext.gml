/// ReplayModDependcies.dll 导出函数封装。DLL 缺失时全部返回空字符串，不影响游戏。

function replay_ext_ensure() {
    if (variable_global_exists("replay_ext_ready")) {
        return;
    }
    global.replay_ext_ready = false;
    global.replay_sha256_data_win_cache = "";
    global.replay_hash_data_win = true;

    var _dll = program_directory + "ReplayModDependcies.dll";
    if (!file_exists(_dll)) {
        return;
    }

    global.replay_ext_sha256_data_win = external_define(_dll, "sha256_data_win", dll_cdecl, ty_string, 0);
    global.replay_ext_ticks_now = external_define(_dll, "ticks_now", dll_cdecl, ty_string, 0);
    global.replay_ext_ready = true;
}

/// data.win 的 SHA-256。2.6GB 同步计算要数秒，所以每个游戏进程只算一次；
/// 把 global.replay_hash_data_win 置 false 可以完全不采集（返回空字符串）。
function replay_sha256_data_win() {
    replay_ext_ensure();
    if (!global.replay_hash_data_win) {
        return "";
    }
    if (global.replay_sha256_data_win_cache == "") {
        if (variable_global_exists("replay_writer") && is_struct(global.replay_writer))
            global.replay_sha256_data_win_cache = external_call(global.replay_writer.digest);
        else if (global.replay_ext_ready)
            global.replay_sha256_data_win_cache = external_call(global.replay_ext_sha256_data_win);
    }
    return global.replay_sha256_data_win_cache;
}

/// 当前 UTC 时间的 Windows FILETIME ticks，十进制字符串（超出 double 精确范围，不能用 real）。
function replay_ticks_now() {
    replay_ext_ensure();
    if (!global.replay_ext_ready) {
        return "";
    }
    return external_call(global.replay_ext_ticks_now);
}
