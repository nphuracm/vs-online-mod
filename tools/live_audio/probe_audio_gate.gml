// Run as the pre-init Create event with VS Online applied.
function vs_dlplay_gate_assert(_ok, _label)
{
    show_debug_message("VS_DLPLAY_GATE " + (_ok ? "ok " : "FAIL ") + _label);
    if (!_ok) game_end();
    return _ok;
}

global.op_use_gamemaker_audio = true;
if (!vs_dlplay_gate_assert(string_pos("Custom audio engine", vs_live_block_reason()) > 0, "explain settings requirement")) exit;
if (!vs_dlplay_gate_assert(!vs_live_fetch("probe", "probe", "FINALE", "revision", "menu", id, undefined)
    && vs_live_session() == undefined, "reject before starting a download")) exit;
var stale = { phase: "ready", audio_name: "music.ogg" };
if (!vs_dlplay_gate_assert(vs_live_prepare_audio(stale, "music.ogg") != "", "reject audio staging")) exit;
if (!vs_dlplay_gate_assert(!vs_live_start(stale, {}) && !vs_live_start_audio(stale), "reject stale ready run and restart")) exit;
if (!vs_dlplay_gate_assert(global.op_use_gamemaker_audio, "do not change the preference")) exit;
show_debug_message("VS_DLPLAY_GATE PASS");
game_end();
