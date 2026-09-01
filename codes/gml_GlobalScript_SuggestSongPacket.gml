function SuggestSongPacket(arg0) : BasePacket(arg0, false, 3, buffer_grow) constructor
{
    static write = function(arg0)
    {
        var buffer = self.getBuffer();
        buffer_write(buffer, buffer_s8, arg0.difficulty);
        if (vs_online_is_custom())
        {
            buffer_write(buffer, buffer_string, vs_online_queue_chart_id(arg0));
        }
        else
        {
            buffer_write(buffer, buffer_u16, arg0.songId);
        }
        return buffer;
    };

    static read = function(arg0)
    {
        var obj = {};
        obj.difficulty = buffer_read(arg0, buffer_s8);
        if (vs_online_is_custom())
        {
            obj.chart_id = buffer_read(arg0, buffer_string);
            obj.songId = vs_online_song_id_from_chart(obj.chart_id);
        }
        else
        {
            obj.songId = buffer_read(arg0, buffer_u16);
            obj.chart_id = vs_online_chart_id_of_song(obj.songId);
        }
        buffer_delete(arg0);
        return obj;
    };

    static receive = function(arg0, arg1)
    {
        vs_lobby_suggest_push(arg0, arg1);
    };
}
