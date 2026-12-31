// Independent of the final patches to cc and the note objects.
if (!instance_exists(cc) || global.paused) exit;
if (replay_play_active()) {
    var watch = global.vs_doctor_play;
    if (!global.replay_run.waiting && !global.replay_run.finished) {
        watch.steps++;
        watch.active_us += min(delta_time, 100000);
    }
} else if (is_struct(global.replay_recording) && !global.replay_capture_failed
        && cc.delta_ms > 0 && cc.currentms >= 0) {
    global.vs_doctor_record.steps++;
    global.vs_doctor_record.active_us += min(delta_time, 100000);
}
