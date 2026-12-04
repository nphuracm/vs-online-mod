// Use as the pre-init Create event in an isolated game copy. probe.ogg is a
// fixture beside data.win, not an output of the feature. Read it into RAM,
// then compare the memory path against CSM's known-good loose-file path.
function vs_probe_assert(_ok, _label)
{
    show_debug_message("VS_LIVE_PROBE " + (_ok ? "ok " : "FAIL ") + _label);
    if (!_ok) game_end();
    return _ok;
}
var dll = program_directory + "vividstasis_optimization.dll";
global.live_available = external_define(dll, "vs_live_audio_available", dll_cdecl, ty_real, 0);
global.live_probe = external_define(dll, "vs_live_audio_probe", dll_cdecl, ty_real, 2, ty_string, ty_real);
global.live_play = external_define(dll, "vs_live_audio_play", dll_cdecl, ty_real, 2, ty_string, ty_real);
global.live_release = external_define(dll, "vs_live_audio_release", dll_cdecl, ty_real, 0);
precise_audio_init_device();
precise_audio_set_volume(0);
if (!vs_probe_assert(external_call(global.live_available) == 1, "device")) exit;
var p = program_directory + "probe.ogg";
global.ogg = buffer_load(p);
global.stream = audio_create_stream(p);
global.length = audio_sound_length(global.stream);
global.addr = string(buffer_get_address(global.ogg));
global.size = buffer_get_size(global.ogg);
var d = external_call(global.live_probe, global.addr, global.size);
if (!vs_probe_assert(d > 0 && abs(d - global.length) < 0.1, "duration " + string(d) + " vs " + string(global.length) + " address format " + string_copy(global.addr, 1, 3))) exit;
precise_audio_load_sound(global.stream);
precise_audio_set_time(-0.15);
precise_audio_set_speed(1);
call_later(3, time_source_units_seconds, function() {
    var elapsed = precise_audio_get_time();
    show_debug_message("VS_LIVE_PROBE loose-file clock " + string(elapsed));
    var d = external_call(global.live_play, global.addr, global.size);
    if (!vs_probe_assert(abs(d - global.length) < 0.1, "RAM load")) return;
    precise_audio_set_time(-0.15);
    precise_audio_set_speed(1);
    call_later(3, time_source_units_seconds, function() {
        var elapsed = precise_audio_get_time();
        if (!vs_probe_assert(elapsed > 0, "RAM clock " + string(elapsed))) return;
        precise_audio_set_speed(0);
        // Output already queued in the device can drain during pause.
        call_later(1, time_source_units_seconds, function() {
            global.paused_position = precise_audio_get_time();
            call_later(0.5, time_source_units_seconds, function() {
                var paused = precise_audio_get_time();
                if (!vs_probe_assert(abs(paused - global.paused_position) < 0.2, "paused clock " + string(paused))) return;
                precise_audio_set_time(global.length - 5);
                precise_audio_set_speed(1);
                call_later(2, time_source_units_seconds, function() {
                    var seek = precise_audio_get_time();
                    if (!vs_probe_assert(seek > global.length - 5 && seek < global.length, "seek then resume " + string(seek))) return;
                    if (!vs_probe_assert(external_call(global.live_play, global.addr, global.size) > 0, "restart")) return;
                    precise_audio_set_time(-0.15);
                    precise_audio_set_speed(1);
                    call_later(3, time_source_units_seconds, function() {
                        var elapsed = precise_audio_get_time();
                        if (!vs_probe_assert(elapsed > 0, "restart clock " + string(elapsed))) return;
                        if (!vs_probe_assert(external_call(global.live_release) == 1, "release")) return;
                        buffer_delete(global.ogg);
                        if (!vs_probe_assert(external_call(global.live_release) == 0, "release twice")) return;
                        precise_audio_init_device();
                        precise_audio_set_volume(0);
                        precise_audio_load_sound(music_chart_00);
                        precise_audio_set_time(0);
                        precise_audio_set_speed(1);
                        call_later(3, time_source_units_seconds, function() {
                            if (!vs_probe_assert(precise_audio_get_time() > 0, "stock after release")) return;
                            show_debug_message("VS_LIVE_PROBE PASS");
                            game_end();
                        });
                    });
                });
            });
        });
    });
});
