function replay_stream_spectate_replay() {
    return is_struct(global.replay_rx) ? global.replay_rx.source : undefined;
}

function replay_stream_spectate_meta() {
    return is_struct(global.replay_rx) ? global.replay_rx.source.meta : undefined;
}

function replay_stream_spectate_result() {
    return is_struct(global.replay_rx) ? global.replay_rx.result : undefined;
}

function replay_stream_spectate_status() {
    return is_struct(global.replay_rx) ? global.replay_rx.status : "idle";
}

function replay_spectate_active() {
    return replay_play_active() && global.replay_play_replay == replay_stream_spectate_replay();
}

function replay_stream_spectate_waiting() {
    return replay_spectate_active() && global.replay_run.waiting;
}

function replay_spectate_launch() {
    var _r = replay_stream_spectate_replay();
    if (!is_struct(_r) || _r.frames == 0 || replay_stream_spectate_status() == "aborted") return "No playable history.";
    if (!_r.sealed && _r.at(_r.frames - 1, 0) < 500000) return "Buffering history.";
    var _start = _r.sealed ? 0 : max(0, _r.at(_r.frames - 1, 0) - 500000);
    if (!replay_submit_playback(_r, {start_us: _start, resume_us: 500000})) return global.replay_last_error;
    return "";
}

function replay_spectate_leave() {
    if (!replay_spectate_active()) return;
    global.paused = false;
    audio_stop_sound(global.loadaudio);
    room_goto(global.room_after_song.quit);
}
