// On game exit, allow pending evidence files to reach their final names.
if (variable_global_exists("replay_writer") && is_struct(global.replay_writer)
    && array_length(global.replay_writer.jobs) > 0) {
    if (!external_call(global.replay_writer.drain)) show_debug_message("Replay writer exit timeout.");
    replay_writer_tick();
}
