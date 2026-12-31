// Run as pre-init Create with the VS Online patches. Replace cc's Create
// event with an empty event. Run with GimmickProbe/GLOBAL.vsm as a fixture.
function vs_gimmick_probe_assert(_ok, _label)
{
    show_debug_message("VS_GIMMICK_PROBE " + (_ok ? "ok " : "FAIL ") + _label);
    if (!_ok) game_end();
    return _ok;
}

global.op_timing_offset = 0;
global.op_visual_offset = 0;
global.op_gimmick_offset = 0;
var ctrl = instance_create_depth(0, 0, 0, cc, {
    chartoffset: 0, song_speed: 1, currentbeataccurate: 10,
    bpmlist: [{ start_beat: 0, bpm: 120, start_time: 0 }],
    tweens: [], callbacks: [],
    CreateChartTween: function(_start, _dur, _target, _prop, _ease, _from, _to) {
        array_push(tweens, { target: _target, prop: _prop });
    },
    CreateChartCallback: function(_start, _fn, _dur, _from, _to, _ease) {
        array_push(callbacks, _fn);
    }
});
var fx = instance_create_depth(0, 0, 0, obj_base_gimmick);
var vanilla = variable_struct_get(global.mods, "uialpha");
fx.loadMods({ data: { proxies: 0 }, perFrame: [], mods: [
    { b: 0, d: 1, mi: vanilla, m: "uialpha", v1: 0, v2: 1, e: EaseLinear, p: -1 }
] });
fx.updateMods();
if (!vs_gimmick_probe_assert(array_length(ctrl.tweens) == 1 && fx.modlist[0].mi == vanilla, "stock binary row")) exit;
instance_destroy(fx);
ctrl.tweens = [];

// Download Play calls the same parser on lines from its verified RAM buffer.
var lines = ["!proxies:1", "0,1,linear,0,1,uialpha,-1", "1,1,linear,0,1,prx,0"];
if (!vs_gimmick_probe_assert(vs_csm_mods_valid(lines), "valid RAM modifiers")) exit;
var unusual = vs_csm_parse_mod_lines(["-99999999,4.999,linear,0,0,notealp,-1",
    "30000,-1,linear,0,1,uialpha,-1", "1,1,linear,0,1,prx,0", "mpf", "10,1,probe"]);
if (!vs_gimmick_probe_assert(is_struct(unusual) && unusual.mods[0].b == -99999999
    && unusual.mods[1].b == 30000 && unusual.mods[1].d == -1 && unusual.perFrame[0].e == 1
    && array_length(vs_csm_bind_text_mods([unusual.mods[2]], 0, {})) == 0, "defer proxy lookup and preserve authored timing")) exit;
var unknown = ["1,1,linear,0,1,unknown_probe_mod,-1"];
if (!vs_gimmick_probe_assert(vs_csm_mods_valid(unknown), "defer name lookup until bind")) exit;
if (!vs_gimmick_probe_assert(array_length(vs_csm_bind_text_mods(vs_csm_parse_mod_lines(unknown).mods, 0, {})) == 0, "ignore unresolved modifier")) exit;
// Custom Gimmicks can register global IDs above the stock range of 0–127.
var extended = function() {};
variable_struct_set(global.mods, "probe_extended", 129);
global.mod_callbacks[129] = extended;
global.mod_end_callbacks[129] = undefined;
array_push(lines, "2,1,linear,0,1,probe_extended,-1");
var ram = vs_csm_parse_mod_lines(lines);
fx = instance_create_depth(0, 0, 0, obj_base_gimmick);
fx.loadMods(ram);
fx.updateMods();
if (!vs_gimmick_probe_assert(array_length(ctrl.tweens) == 2 && ctrl.tweens[1].target == fx.proxies[0]
    && fx.modlist[0].mi == vanilla && fx.modlist[0].ig, "RAM modifiers scheduled")) exit;
if (!vs_gimmick_probe_assert(array_length(ctrl.callbacks) == 1 && ctrl.callbacks[0] == extended, "extended global callback")) exit;
instance_destroy(fx);
ctrl.tweens = [];
ctrl.callbacks = [];

var disk = load_text_mods(program_directory + "GimmickProbe/", "FINALE");
if (!vs_gimmick_probe_assert(is_struct(disk), "installed GLOBAL.vsm")) exit;
fx = instance_create_depth(0, 0, 0, obj_base_gimmick);
var callback = function() {};
fx.addExtraMod("probe_extra", callback);
show_debug_message("VS_GIMMICK_PROBE extra ID type " + typeof(variable_struct_get(fx.extraMods, "probe_extra")));
fx.loadMods(disk);
fx.updateMods();
if (!vs_gimmick_probe_assert(array_length(fx.modlist) == 2 && array_length(ctrl.tweens) == 1
    && array_length(ctrl.callbacks) == 1 && ctrl.callbacks[0] == callback
    && !fx.modlist[1].ig && fx.modlist[1].mi >= 128, "installed global and object-local modifiers scheduled")) exit;
// Keep compatibility with older .vsm range syntax and section labels.
var legacyDir = program_directory + "GimmickProbe/";
var legacyDisk = load_text_mods(legacyDir, "ENCORE");
var buf = buffer_load(legacyDir + "ENCORE.vsm");
var mount = new CsmMemoryChartSource();
if (!vs_gimmick_probe_assert(buffer_exists(buf) && mount.add("Encore.vsm", buf, buffer_get_size(buf), "")
    && mount.seal(), "mount legacy .vsm")) exit;
var legacyRam = load_text_mods("", "ENCORE", mount);
if (!vs_gimmick_probe_assert(is_struct(legacyDisk) && is_struct(legacyRam)
    && array_length(legacyRam.mods) == 8 && legacyRam.mods[2].b == 12 && legacyRam.mods[6].b == 21
    && legacyRam.mods[7].p == -1 && struct_get(legacyRam.data, "label") == "section: intro"
    && json_stringify(legacyDisk.mods) == json_stringify(legacyRam.mods), "disk and RAM agree on legacy .vsm")) exit;
var dense = vs_csm_parse_mod_lines(["!proxies:257", "0:13041,1,linear,0,1,prx,256"]);
if (!vs_gimmick_probe_assert(is_struct(dense) && array_length(dense.mods) == 13042
    && dense.mods[13041].p == 256, "dense chart with high proxy index")) exit;
if (!vs_gimmick_probe_assert(!vs_csm_mods_valid(["!proxies:100001"])
    && !vs_csm_mods_valid(["10(:12:0),1,linear,0,1,uialpha,-1"])
    && !vs_csm_mods_valid(["0:100001,1,linear,0,1,uialpha,-1"]), "bound proxy allocation and range repeats")) exit;
var read = vs_csm_read_text_mods(mount, "FINALE");
if (!vs_gimmick_probe_assert(read.error == "" && read.mods == undefined, "missing modifiers are allowed")) exit;

// The selected sidecar takes precedence over GLOBAL even if it cannot load.
var limits = new CsmMemoryChartSource();
var good = buffer_load(legacyDir + "GLOBAL.vsm");
var oversized = buffer_create(2097153, buffer_fixed, 1);
buffer_fill(oversized, 0, buffer_u8, 32, buffer_get_size(oversized));
buffer_seek(oversized, buffer_seek_start, 0);
buffer_write(oversized, buffer_text, "-99999999,4.999,linear,0,0,notealp,-1\n");
var invalid = buffer_create(3, buffer_fixed, 1);
buffer_write(invalid, buffer_text, "bad");
if (!vs_gimmick_probe_assert(limits.add("GLOBAL.vsm", good, buffer_get_size(good), "")
    && limits.add("ENCORE.vsm", oversized, buffer_get_size(oversized), "")
    && limits.add("MIDDLE.vsm", invalid, buffer_get_size(invalid), "") && limits.seal(), "mount modifier limits fixture")) exit;
var largeRead = vs_csm_read_text_mods(limits, "ENCORE");
var invalidRead = vs_csm_read_text_mods(limits, "MIDDLE");
var globalRead = vs_csm_read_text_mods(limits, "FINALE");
if (!vs_gimmick_probe_assert(largeRead.error == "" && largeRead.mods.mods[0].b == -99999999
    && invalidRead.mods == undefined && invalidRead.error != "" && globalRead.error == "" && is_struct(globalRead.mods),
    "surface rejected sidecars and keep the fallback for an absent sidecar")) exit;
limits.close();

global.song_id_last = -1;
global.ch_load = "GimmickProbe";
global.vs_live_run = { phase: "playing", diff: "ENCORE", song: { chart_id: global.ch_load },
    chart: { notes: [], mods: legacyRam } };
var attempt = vs_live_chart(global.ch_load, "ENCORE");
attempt.mods.mods[0].mi = 919;
var replay = vs_live_chart(global.ch_load, "ENCORE");
if (!vs_gimmick_probe_assert(!struct_exists(replay.mods.mods[0], "mi"), "retry uses fresh modifier definitions")) exit;
global.vs_live_run = undefined;
mount.close();
show_debug_message("VS_GIMMICK_PROBE PASS");
game_end();
