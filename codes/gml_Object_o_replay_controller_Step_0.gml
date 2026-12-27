replay_writer_tick();
if (!variable_global_exists("replay_room")) exit;
if (room == global.replay_room && !instance_exists(o_replay_room_ui)) {
    if (!instance_exists(o_transitionsong) && !instance_exists(cc)) {
        var _live = vs_live_session();
        if (is_struct(_live) && _live.origin == "replay") vs_live_discard();
        replay_clear_playback();
        replay_context_exit();
    }
    instance_create_depth(0, 0, 0, o_replay_room_ui);
}
