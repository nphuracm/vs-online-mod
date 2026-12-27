if (struct_exists(global.vml_mods, "replay_mod")) {
    vs_online_show_conflict("VS Online includes ReplayMod 2. Remove standalone ReplayMod and rebuild.");
    exit;
}
global.vml_mods.vs_online_mod.replay_api = replay_api_version();
replay_settings_ensure();
replay_settings_load();
replay_format_ensure();
replay_writer_init();

if (!variable_global_exists("replay_room")) global.replay_room = room_add();
room_set_width(global.replay_room, 320);
room_set_height(global.replay_room, 180);
room_set_persistent(global.replay_room, false);

if (!instance_exists(o_replay_controller))
{
    instance_create_depth(0, 0, 100000, o_replay_controller);
}
