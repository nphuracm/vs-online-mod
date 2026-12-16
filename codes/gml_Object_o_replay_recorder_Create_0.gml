replay_api_ensure();
global.replay_last_hp = instance_exists(o_challengegauge) ? o_challengegauge.gauge : -1;
global.replay_hp_max = instance_exists(o_challengegauge) ? o_challengegauge.max_gauge : 100;
if (is_struct(replay_peek_playback())) {
    replay_play_start(replay_take_playback(), global.replay_api_playback_policy);
    instance_create_depth(0, 0, -490, o_replay_menu);
} else {
    replay_begin_recording();
}
