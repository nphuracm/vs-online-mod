if (vs_online_is_custom())
{
    for (var i = 0; i < items; i++)
    {
        try
        {
            vs_lobby_queue_apply_chart_id(obj[i], buffer_read(arg0, buffer_string));
        }
        catch (ex) {}
    }

    if (previous_song_exists)
    {
        try
        {
            vs_lobby_queue_apply_chart_id(o_st_handle.previousSong, buffer_read(arg0, buffer_string));
        }
        catch (ex) {}
    }

    for (var i = 0; i < items; ++i)
        vs_live_wp_read_pin(obj[i], arg0);

    for (var i = 0; i < items; ++i)
        vs_lobby_read_queue_round(obj[i], arg0);
}

buffer_delete(arg0);
