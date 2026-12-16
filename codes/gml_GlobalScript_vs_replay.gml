function vs_replay_pin_valid(_pin) {
    if (!is_struct(_pin)) return false;
    var _id = struct_get_fallback(_pin, "id", "");
    var _rev = struct_get_fallback(_pin, "revision", "");
    if (!is_string(_id) || _id == "" || string_length(_id) > 128 || _id == "." || _id == ".."
        || vs_online_url_encode(_id) != _id || !is_string(_rev) || string_length(_rev) != 64) return false;
    for (var _i = 1; _i <= 64; _i++) {
        if (string_pos(string_char_at(_rev, _i), "0123456789abcdef") == 0) return false;
    }
    return true;
}

function vs_replay_download(_ui, _replay) {
    var _why = replay_check_rules(_replay);
    if (_why != "") return _why;
    if (!vs_online_is_account()) return "Sign in to VS Online to use Download Play.";
    _why = vs_live_block_reason();
    if (_why != "") return _why;
    if (vs_live_session() != undefined || vs_download_play_busy() || global.transition_occuring)
        return "Download Play is busy.";
    var _m = _replay.meta;
    var _pin = _m.download_play;
    if (!vs_live_fetch(_pin.id, _m.song.chart_id, _m.song.difficulty, _pin.revision,
        "replay", _ui, vs_replay_staged)) return "Could not open Download Play.";
    return "";
}

function vs_replay_staged(_run, _why) {
    var _ui = _run.context;
    if (room != _run.returnRoom || !instance_exists(_ui) || !_ui.downloading || _ui.leaving) {
        if (vs_live_session() == _run) vs_live_discard();
        return;
    }
    _ui.downloading = false;
    if (_why == "" && !vs_online_is_account()) _why = "Sign in to VS Online to use Download Play.";
    if (_why == "") {
        if (replay_launch(_ui.selected_replay, undefined, _run)) {
            _ui.leaving = true;
            return;
        }
        _why = global.replay_last_error;
    }
    if (vs_live_session() == _run) vs_live_discard();
    _ui.error_text = _why;
}
