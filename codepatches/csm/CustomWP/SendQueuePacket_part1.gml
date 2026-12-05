if (vs_online_is_custom())
{
    for (var i = 0; i < items; i++)
        buffer_write(buffer, buffer_string, vs_online_queue_chart_id(queue[i]));

    if (previous_song_exists)
        buffer_write(buffer, buffer_string, vs_online_queue_chart_id(o_st_handle.previousSong));

    for (var i = 0; i < items; i++)
        buffer_write(buffer, buffer_string, vs_live_wp_pin(queue[i]));

    for (var i = 0; i < items; i++)
        buffer_write(buffer, buffer_string, vs_lobby_round_id(queue[i]));
}

return buffer;
