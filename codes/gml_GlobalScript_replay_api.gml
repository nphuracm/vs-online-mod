/// 回放核心对外接口。录制产物和播放请求都通过这里传递。
/// 状态都在 global.replay_api_* 下，首次调用时惰性初始化。
/// 注意：脚本名与全局变量共用同一命名空间，global.replay_api_* 不能和本文件的函数名重名。

function replay_api_ensure() {
    if (variable_global_exists("replay_api_ready")) {
        return;
    }
    global.replay_api_ready = true;
    global.replay_api_generation = 0;       // 每次 publish 递增，轮询者可据此判断是否有新数据
    global.replay_api_recorded = undefined; // 最近一次录制的 Replay
    global.replay_api_playback = undefined; // 等待播放的 Replay
    global.replay_api_listeners = [];
    global.replay_api_progress = [];
    global.replay_api_playback_policy = undefined;
    global.replay_recording = undefined;
    global.replay_play_replay = undefined;
    global.replay_run = undefined;
    global.replay_report = undefined;
    global.replay_context_saved = undefined;
    global.replay_executing = false;
    global.replay_silent = false;
    global.replay_phase_order = 0;
    global.replay_capture_failed = false;
    global.replay_subject = undefined;
}

/// 接口版本，不兼容变更时递增。
function replay_api_version() {
    replay_api_ensure();
    return 2;
}

/// 由录制模块在录制结束时调用；会通知所有 replay_on_recorded 注册的监听者。
function replay_publish(_replay) {
    replay_api_ensure();
    global.replay_api_recorded = _replay;
    global.replay_api_generation++;
    var _n = array_length(global.replay_api_listeners);
    for (var i = 0; i < _n; i++) {
        var _fn = global.replay_api_listeners[i];
        try {
            _fn(_replay);
        } catch (_err) {
            show_debug_message("replay listener failed: " + string(_err));
        }
    }
}

/// 订阅"录制完成"事件，_fn 会被以 _fn(replay) 调用。
function replay_on_recorded(_fn) {
    replay_api_ensure();
    array_push(global.replay_api_listeners, _fn);
}

function replay_off_recorded(_fn) {
    replay_api_ensure();
    for (var i = array_length(global.replay_api_listeners) - 1; i >= 0; i--) {
        if (global.replay_api_listeners[i] == _fn) {
            array_delete(global.replay_api_listeners, i, 1);
        }
    }
}

function replay_submit_playback(_replay, _options = undefined) {
    return replay_launch(_replay, _options);
}

function replay_last_report() {
    replay_api_ensure();
    return global.replay_report;
}

/// 查看最近一次录制的回放，不会消费。
function replay_peek_recorded() {
    replay_api_ensure();
    return global.replay_api_recorded;
}

/// 取走最近一次录制的回放并清空，避免同一份回放被多个 mod 重复保存。
function replay_take_recorded() {
    replay_api_ensure();
    var _replay = global.replay_api_recorded;
    global.replay_api_recorded = undefined;
    return _replay;
}

/// Notify observers at session start and after each complete frame.
function replay_on_progress(_fn) {
    replay_api_ensure();
    array_push(global.replay_api_progress, _fn);
}

function replay_off_progress(_fn) {
    replay_api_ensure();
    var _list = global.replay_api_progress;
    for (var _i = array_length(_list) - 1; _i >= 0; _i--) {
        if (_list[_i] == _fn) array_delete(_list, _i, 1);
    }
}

function replay_progress(_r) {
    var _list = global.replay_api_progress;
    for (var _i = array_length(_list) - 1; _i >= 0; _i--) {
        var _fn = _list[_i];
        try {
            _fn(_r);
        } catch (_err) {
            replay_off_progress(_fn);
            show_debug_message("Replay observer stopped: " + string(_err));
        }
    }
}

function replay_arm_playback(_replay, _options = undefined) {
    replay_api_ensure();
    var _opts = is_struct(_options) ? _options : {};
    global.replay_api_playback_policy = {
        start_us: max(0, struct_get_fallback(_opts, "start_us", 0)),
        resume_us: max(0, struct_get_fallback(_opts, "resume_us", 0))
    };
    global.replay_api_playback = _replay;
}

function replay_peek_playback() {
    replay_api_ensure();
    return global.replay_api_playback;
}

/// 取走待播放的回放并清空。
function replay_take_playback() {
    replay_api_ensure();
    var _replay = global.replay_api_playback;
    global.replay_api_playback = undefined;
    return _replay;
}

/// 清掉待播放的回放（用于本局正常结束后收尾；重开不调用，所以重开会重新播放同一份回放）。
function replay_clear_playback() {
    replay_api_ensure();
    global.replay_api_playback = undefined;
}
