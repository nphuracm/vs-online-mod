// Pre-init Create probe. Mount input bytes after reading fixture resources.
function vs_folder_probe(_ok, _label)
{
    show_debug_message("VS_FOLDER_PROBE " + (_ok ? "ok " : "FAIL ") + _label);
    if (!_ok) game_end();
    return _ok;
}
function vs_folder_fixture(_name, _source)
{
    var from = buffer_load(program_directory + _source);
    var size = buffer_get_size(from);
    var entry = { name: _name, size: size, bytes: buffer_base64_encode(from, 0, size), sha256: string_lower(replay_hash_buffer(from, size)) };
    buffer_delete(from);
    return entry;
}
function vs_folder_text(_name, _text)
{
    var size = string_byte_length(_text);
    var from = buffer_create(size, buffer_fixed, 1);
    buffer_write(from, buffer_text, _text);
    var entry = { name: _name, size: size, bytes: buffer_base64_encode(from, 0, size), sha256: string_lower(replay_hash_buffer(from, size)) };
    buffer_delete(from);
    return entry;
}
// Compare each VFS frame with GameMaker's file loader, including RGBA and origin.
function vs_folder_sprite_pixels(_spr, _frame)
{
    var w = sprite_get_width(_spr), h = sprite_get_height(_spr);
    var surf = surface_create(w, h);
    var pixels = [];
    surface_set_target(surf);
    draw_clear_alpha(c_black, 0);
    draw_sprite(_spr, _frame, sprite_get_xoffset(_spr), sprite_get_yoffset(_spr));
    for (var yy = 0; yy < h; yy++)
        for (var xx = 0; xx < w; xx++) array_push(pixels, surface_getpixel_ext(surf, xx, yy));
    surface_reset_target();
    surface_free(surf);
    return json_stringify(pixels);
}

if (!vs_folder_probe(csm_vfs_image_ready(), "bundled image decoder ready")) exit;
var source = new CsmMemoryChartSource();
var run = { source: source, cursor: 0, chunkOffset: 0, chunkBuffer: -1, received: 0, cid: "probe",
    revision: "fixture", diff: "FINALE", audio_name: "", chart: undefined };
global.vs_live_run = run;
var cover = vs_folder_fixture("Assets/future-extension.custom", "probe.png");
var mpf = vs_folder_text("cmpf/GLOBAL.Pulse.vsmpf", "::Main::\n");
var text = vs_folder_text("other/path/story.TXT", "hello\r\nworld");
var vsv = vs_folder_text("FINALE.vsv", "addVelo(0,1)");
var raw = vs_folder_text("opaque/blob.bin", "data");
var chartFile = vs_folder_text("FINALE.vsc", "0.00,0,1\n2205,2,3,1761");
var songInfo = vs_folder_text("info.json", json_stringify({ bpm_display: "120-140",
    enc_data: { bpm_display: "180", jacket: cover.name, jacket_animated: true } }));
var largeSize = 13 * 1024 * 1024;
var large = buffer_create(largeSize, buffer_fixed, 1);
buffer_poke(large, largeSize - 1, buffer_u8, 73);
var first = { name: "large.wav", size: largeSize, sha256: string_lower(replay_hash_buffer(large, largeSize)),
    offset: 0, bytes: buffer_base64_encode(large, 0, 8388608) };
var last = struct_copy(first);
last.offset = 8388608;
last.bytes = buffer_base64_encode(large, last.offset, largeSize - last.offset);
buffer_delete(large);
var items = [first, cover, mpf, text, vsv, raw, chartFile, songInfo];
run.manifest = { mountCount: array_length(items), entries: items };
var expected = {};
for (var j=0;j<array_length(items);j++) variable_struct_set(expected,items[j].name,items[j].sha256);
run.manifest.distributionDigest = vs_integrity_digest(expected,"VSOL/distribution");
var manifestError = vs_live_check_manifest(run.manifest);
if (!vs_folder_probe(manifestError == "", "mount does not require playback roles " + manifestError)) exit;
run.manifest.entry = { chart: chartFile.name, audio: first.name };
manifestError = vs_live_check_manifest(run.manifest);
if (!vs_folder_probe(manifestError == "", "same limit for soundtrack and opaque files " + manifestError)) exit;
for (var i = 0; i < array_length(items); i++) items[i].offset = 0;
var why = vs_live_mount_batch(run, { revision: run.revision, cursor: 0, offset: 0, next: 0, nextOffset: 8388608, files: [first] });
if (!vs_folder_probe(why == "" && run.chunkBuffer >= 0, "retain partial file " + why)) exit;
why = vs_live_mount_batch(run, { revision: run.revision, cursor: 0, offset: 8388608, next: array_length(items), nextOffset: 0,
    files: [last, cover, mpf, text, vsv, raw, chartFile, songInfo] });
if (!vs_folder_probe(why == "" && run.chunkBuffer == -1, "finish partial file " + why)) exit;
if (!vs_folder_probe(source.seal() && !source.exists("../probe.png"), "seal and scope")) exit;
if (!vs_folder_probe(source.file_size(first.name) == largeSize && source.sha256(first.name) == first.sha256, "assembled file size and hash")) exit;
var chart = load_text_chart("", "FINALE", source, chartFile.name, false);
if (!vs_folder_probe(array_length(chart.notes) == 2 && chart.notes[1].time == 2205 && chart.notes[1].lane == 3
    && vs_csm_note_extra_get(chart.notes[1].extra, 1, undefined) == 1761, "CSM preserves reverse holds in memory")) exit;
var paths = source.list("OTHER/path");
if (!vs_folder_probe(array_length(paths) == 1 && paths[0] == "story.TXT", "case-insensitive lookup")) exit;
var lines = csm_chart_text_lines(source.read_text("OTHER/path/story.txt"));
if (!vs_folder_probe(lines[0] == "hello" && lines[1] == "world", "external text")) exit;
var node = source.read_buffer("opaque/blob.bin");
if (!vs_folder_probe(csm_chart_buffer_text(node, 4) == "data" && source.sha256("opaque/blob.bin") == raw.sha256, "generic binary")) exit;
buffer_delete(node);
var invalid = buffer_create(16, buffer_fixed, 1);
buffer_fill(invalid, 0, buffer_u8, 0, 16);
if (!vs_folder_probe(csm_vfs_image_load_sprite(invalid, 16, 1, false, false, 0, 0) == -1, "reject non-image")) exit;
buffer_delete(invalid);
var fixtures = ["png", "jpg", "gif"];
for (var i = 0; i < array_length(fixtures); i++)
{
    var ext = fixtures[i];
    var file = program_directory + "probe." + ext;
    if (!file_exists(file)) continue;
    var frames = ext == "gif" ? 1 : 2;
    var disk = sprite_add(file, frames, false, false, 1, 1);
    var buffer = buffer_load(file);
    var spr = ext == "png" ? source.load_sprite("assets/future-extension.custom", frames, false, false, 1, 1)
        : csm_vfs_image_load_sprite(buffer, buffer_get_size(buffer), frames, false, false, 1, 1);
    buffer_delete(buffer);
    if (!vs_folder_probe(sprite_exists(spr) && sprite_exists(disk), ext + " sprite loads")) exit;
    if (!vs_folder_probe(sprite_get_width(spr) == sprite_get_width(disk) && sprite_get_height(spr) == sprite_get_height(disk)
        && sprite_get_number(spr) == frames && sprite_get_xoffset(spr) == 1 && sprite_get_yoffset(spr) == 1, ext + " sprite shape and origin")) exit;
    for (var j = 0; j < frames; j++)
        if (!vs_folder_probe(vs_folder_sprite_pixels(spr, j) == vs_folder_sprite_pixels(disk, j), ext + " frame " + string(j) + " matches GameMaker")) exit;
    sprite_delete(spr);
    sprite_delete(disk);
}
var info = csm_chart_read_json(source, "info.json");
var encore = vs_csm_encore_jacket(source, info.enc_data);
var diskJacket = vs_csm_load_jacket(new CsmDiskChartSource(program_directory), "probe.png", true);
if (!vs_folder_probe(sprite_exists(encore) && sprite_exists(diskJacket) && sprite_get_number(encore) == 2
    && sprite_get_number(diskJacket) == 2 && sprite_get_width(encore) == sprite_get_width(diskJacket),
    "installed and mounted loaders split animated jackets")) exit;
sprite_delete(diskJacket);
var candidates = {
    exists: function(_name) { return _name == "jacket.gif" || _name == "jacket.png"; },
    load_sprite: function(_name) { return _name == "jacket.gif" ? song_generic : song_plaudite; }
};
if (!vs_folder_probe(vs_csm_song_jacket(candidates, {}) == song_generic
    && vs_csm_song_jacket(candidates, { jacket: "jacket.png" }) == song_plaudite,
    "shared jacket resolver prefers the explicit name then GIF before PNG")) exit;
run.phase = "playing";
run.song = { chart_id: run.cid, is_custom: true, jacket: encore, bpm_display: "180", audio_id: sfx_startsong_2024 };
run.jacket = encore;
run.playbackBpm = vs_live_info_bpm(info);
run.noteCount = 852;
run.duration = 47;
global.notecount = 5;
global.song_shatter = false;
global.loadaudio = music_chart_desparola;
run.record = {};
variable_struct_set(run.record, "score", 950000);
global.song_id_last = -1;
global.ch_load = run.song.chart_id;
csm_chart_bind_source(run.cid, source);
if (variable_global_exists("csm_chart_resources"))
{
    var chartReader = global.csm_chart_resources.active(run.cid);
    var files = chartReader.list("cmpf");
    if (!vs_folder_probe(array_length(files) == 1 && files[0] == "GLOBAL.Pulse.vsmpf", "discover extension sidecar")) exit;
}
if (!vs_folder_probe(vs_live_current_song() == run.song, "transition reads session song")) exit;
if (!vs_folder_probe(vs_live_gameplay_bpm() == 120, "mounted base BPM takes precedence over the BACKSTAGE display BPM")) exit;
if (!vs_folder_probe(vs_results_play_note_count() == 5 && vs_results_play_duration() == 47,
    "mounted results use the attempt count and decoded audio length")) exit;
vs_live_results_ready();
var record = vs_live_results_record();
if (!vs_folder_probe(run.phase == "results" && struct_get_fallback(record, "score", -1) == 950000, "results read prior score")) exit;
run.record = undefined;
if (!vs_folder_probe(struct_get_fallback(vs_live_results_record(), "score", -1) == 0, "results with no prior score")) exit;
vs_live_discard();
if (!vs_folder_probe(csm_chart_active(run.cid) == undefined && !source.exists("opaque/blob.bin"), "unmount")) exit;
global.song_list = [run.song];
global.song_id_last = 0;
var installedDuration = audio_sound_length(global.loadaudio);
if (!vs_folder_probe(installedDuration != audio_sound_length(run.song.audio_id)
    && vs_results_play_note_count() == 5 && vs_results_play_duration() == installedDuration,
    "installed results use the attempt count and selected audio asset")) exit;
show_debug_message("VS_FOLDER_PROBE PASS");
game_end();
