// Run as pre-init Create with the vs_live script imported. Do not start the
// Custom device: the fallback must work without it.
function vs_csm_play_log(_line) { show_debug_message(_line); }
function vs_gm_assert(_ok, _label)
{
    show_debug_message("VS_GM_PROBE " + (_ok ? "ok " : "FAIL ") + _label);
    if (!_ok) game_end();
    return _ok;
}
function vs_gm_prepare(_wantGM)
{
    global.op_use_gamemaker_audio = _wantGM;
    var path = program_directory + "probe.ogg";
    var loose = audio_create_stream(path);
    var expected = audio_sound_length(loose);
    audio_destroy_stream(loose);
    var run = { phase: "staging", backend: "", audio: buffer_load(path), gmSound: -1,
        duration: 0, chart: {}, modLines: [], song: { chart_id: "probe" } };
    var why = vs_live_prepare_audio(run);
    if (!vs_gm_assert(why == "", "prepare " + why)) return undefined;
    if (!vs_gm_assert(run.backend == "gm" && audio_exists(run.gmSound), "GameMaker sound asset")) return undefined;
    var actual = audio_sound_length(run.gmSound);
    if (!vs_gm_assert(abs(actual - expected) < 0.03 && abs(run.duration - actual) < 0.03, "duration " + string(actual))) return undefined;
    return run;
}
var run = vs_gm_prepare(false);
if (run == undefined) exit;
run.phase = "playing";
global.vs_live_run = run;
global.song_id_last = -1;
global.ch_load = run.song.chart_id;
if (!vs_gm_assert(vs_live_use_gamemaker_audio() && !global.op_use_gamemaker_audio, "fallback preserves Custom preference")) exit;
vs_live_discard();
if (!vs_gm_assert(!vs_live_use_gamemaker_audio() && run.audio == -1 && run.gmSound == -1, "release and restore engine selection")) exit;
run = vs_gm_prepare(true);
if (run == undefined) exit;
run.phase = "playing";
global.vs_live_run = run;
global.vs_probe_voice = audio_play_sound(run.gmSound, 1, false, 0);
audio_pause_sound(global.vs_probe_voice);
call_later(2, time_source_units_seconds, function() {
    if (!vs_gm_assert(audio_is_playing(global.vs_probe_voice) && audio_sound_get_track_position(global.vs_probe_voice) < 0.15, "paused count-in")) return;
    audio_resume_sound(global.vs_probe_voice);
    call_later(1, time_source_units_seconds, function() {
        if (!vs_gm_assert(audio_sound_get_track_position(global.vs_probe_voice) > 0.2, "playback clock")) return;
        var played = vs_live_session();
        audio_sound_set_track_position(global.vs_probe_voice, played.duration / 2);
        call_later(0.5, time_source_units_seconds, function() {
            var played = vs_live_session();
            var position = audio_sound_get_track_position(global.vs_probe_voice);
            if (!vs_gm_assert(position >= played.duration / 2, "seek " + string(position))) return;
            audio_stop_sound(global.vs_probe_voice);
            global.vs_probe_voice = audio_play_sound(played.gmSound, 1, false, 0);
            call_later(0.25, time_source_units_seconds, function() {
                var played = vs_live_session();
                if (!vs_gm_assert(audio_sound_get_track_position(global.vs_probe_voice) < played.duration / 2, "restart")) return;
                vs_live_discard();
                if (!vs_gm_assert(!audio_is_playing(global.vs_probe_voice) && played.audio == -1, "free while playing")) return;
                show_debug_message("VS_GM_PROBE PASS");
                game_end();
            });
        });
    });
});
