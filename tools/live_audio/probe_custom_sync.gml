// Run as pre-init Create with VS Online applied and the Reaver drop-in DLL.
// Put a stereo Ogg Vorbis track of at least five seconds beside data.win as probe.ogg.
function vs_sync_assert(_ok, _label)
{
    show_debug_message("VS_SYNC_PROBE " + (_ok ? "ok " : "FAIL ") + _label);
    if (!_ok) game_end();
    return _ok;
}

function vs_sync_near(_got, _want, _label)
{
    return vs_sync_assert(abs(_got - _want) <= 0.14, _label + " got=" + string(_got) + " expected=" + string(_want));
}

function vs_sync_begin(_from)
{
    precise_audio_set_speed(1);
    global.vs_sync_start = get_timer();
    global.vs_sync_from = _from;
}

function vs_sync_running(_label)
{
    var expected = global.vs_sync_from + (get_timer() - global.vs_sync_start) / 1000000;
    return vs_sync_near(precise_audio_get_time(), expected, _label);
}

function vs_sync_end()
{
    if (!vs_sync_running("disk clock after memory track")) return;
    precise_audio_set_speed(0);
    audio_destroy_stream(global.vs_sync_disk);
    precise_audio_uninit_device();
    show_debug_message("VS_SYNC_PROBE PASS");
    game_end();
}

function vs_sync_disk()
{
    if (!vs_sync_running("clock after restart")) return;
    precise_audio_set_speed(0);
    vs_live_drop_media(global.vs_sync_run);
    if (!vs_sync_assert(global.vs_sync_run.source == undefined, "unmount")) return;
    global.vs_sync_disk = audio_create_stream(program_directory + "probe.ogg");
    precise_audio_load_sound(global.vs_sync_disk);
    call_later(0.2, time_source_units_seconds, function()
    {
        if (!vs_sync_near(precise_audio_get_time(), 0, "disk track starts at zero")) return;
        vs_sync_begin(0);
        call_later(0.7, time_source_units_seconds, vs_sync_end);
    });
}

function vs_sync_restart()
{
    if (!vs_sync_running("clock after resume and seek")) return;
    precise_audio_set_speed(0);
    if (!vs_sync_assert(vs_live_start_audio(global.vs_sync_run), "restart mounted Ogg")) return;
    call_later(0.2, time_source_units_seconds, function()
    {
        if (!vs_sync_near(precise_audio_get_time(), 0, "restart resets clock")) return;
        vs_sync_begin(0);
        call_later(0.7, time_source_units_seconds, vs_sync_disk);
    });
}

function vs_sync_pause()
{
    if (!vs_sync_running("clock after idle device and count-in")) return;
    precise_audio_set_speed(0);
    call_later(0.2, time_source_units_seconds, function()
    {
        global.vs_sync_paused = precise_audio_get_time();
        call_later(0.4, time_source_units_seconds, function()
        {
            if (!vs_sync_near(precise_audio_get_time(), global.vs_sync_paused, "paused clock")) return;
            precise_audio_set_time(2);
            call_later(0.2, time_source_units_seconds, function()
            {
                if (!vs_sync_near(precise_audio_get_time(), 2, "paused seek")) return;
                vs_sync_begin(2);
                call_later(0.7, time_source_units_seconds, vs_sync_restart);
            });
        });
    });
}

function vs_sync_load()
{
    if (!vs_sync_assert(csm_custom_audio_ready(), "existing export recognizes VFS")) return;
    var buf = buffer_load(program_directory + "probe.ogg");
    var source = new CsmMemoryChartSource();
    source.add("music.ogg", buf, buffer_get_size(buf), "");
    source.seal();
    var run = { audio_name: "", source: source, cid: "sync", duration: 0 };
    if (!vs_sync_assert(vs_live_prepare_audio(run, "music.ogg") == ""
        && run.audio_name == "music.ogg", "stage only in VFS")) return;
    if (!vs_sync_assert(vs_live_start_audio(run) && run.duration >= 4.9, "decode from VFS")) return;
    global.vs_sync_run = run;
    precise_audio_set_time(-0.4);
    call_later(0.2, time_source_units_seconds, function()
    {
        if (!vs_sync_near(precise_audio_get_time(), -0.4, "paused count-in")) return;
        vs_sync_begin(-0.4);
        call_later(0.8, time_source_units_seconds, vs_sync_pause);
    });
}

global.op_use_gamemaker_audio = false;
global.op_music_volume = 0;
precise_audio_init_device();
call_later(4, time_source_units_seconds, vs_sync_load);
