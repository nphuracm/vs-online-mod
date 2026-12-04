createButton(
{
    icon_sprite: sp_icon_system_options,
    button_text: "Reload Custom Songs",
    activate: function() { return csm_reload_menu_action(vs_localcharts_refresh); }
});
