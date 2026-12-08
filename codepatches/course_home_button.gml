    unlock_text: "Complete Chapter 2",
    unlock_check: 9
});
createButton(
{
    icon_sprite: sp_icon_course_mode,
    button_text: "Custom Courses",
    alpha_obfuscate: 1,
    activate: function()
    {
        if (instance_exists(vs_downloader_browser) || global.transition_occuring) return;
        var dest = vs_courses_open(room);
        if (dest != -1) transitionToScene(dest);
    }
});
