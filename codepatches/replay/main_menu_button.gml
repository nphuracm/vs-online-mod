if (variable_global_exists("replay_room"))
{
    createButton(
    {
        icon_sprite: sp_icon_soundscan,
        button_text: "Replay",
        activate: function()
        {
            transitionToScene(global.replay_room, true, 8);
        }
    });
}
