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
    var entry = { name: _name, size: size, bytes: buffer_base64_encode(from, 0, size), sha1: string_lower(buffer_sha1(from, 0, size)) };
    buffer_delete(from);
    return entry;
}
function vs_folder_text(_name, _text)
{
    var size = string_byte_length(_text);
    var from = buffer_create(size, buffer_fixed, 1);
    buffer_write(from, buffer_text, _text);
    var entry = { name: _name, size: size, bytes: buffer_base64_encode(from, 0, size), sha1: string_lower(buffer_sha1(from, 0, size)) };
    buffer_delete(from);
    return entry;
}
var source = new CsmMemoryChartSource(vs_live_decode_sprite);
var run = { source: source, cursor: 0, chunkOffset: 0, chunkBuffer: -1, received: 0, cid: "probe",
    revision: "fixture", backend: "", audio: -1, chart: undefined, modLines: [] };
global.vs_live_run = run;
var cover = vs_folder_fixture("Assets/future-extension.custom", "probe.png");
var mpf = vs_folder_text("cmpf/GLOBAL.Pulse.vsmpf", "::Main::\n");
var text = vs_folder_text("other/path/story.TXT", "hello\r\nworld");
var vsv = vs_folder_text("FINALE.vsv", "addVelo(0,1)");
var raw = vs_folder_text("opaque/blob.bin", "data");
var chartFile = vs_folder_text("FINALE.vsc", "0.00,0,1\n100.00,0,2");
var large = buffer_create(8388611, buffer_fixed, 1);
buffer_seek(large, buffer_seek_start, 8388610);
buffer_write(large, buffer_u8, 73);
var first = { name: "large.bin", size: 8388611, sha1: string_lower(buffer_sha1(large, 0, 8388611)),
    offset: 0, bytes: buffer_base64_encode(large, 0, 8388608) };
var last = struct_copy(first);
last.offset = 8388608;
last.bytes = buffer_base64_encode(large, 8388608, 3);
buffer_delete(large);
var items = [first, cover, mpf, text, vsv, raw, chartFile];
run.manifest = { mountCount: array_length(items), entries: items };
for (var i = 0; i < array_length(items); i++) items[i].offset = 0;
var why = vs_live_mount_batch(run, { revision: run.revision, cursor: 0, offset: 0, next: 0, nextOffset: 8388608, files: [first] });
if (!vs_folder_probe(why == "" && run.chunkBuffer >= 0, "retain partial file " + why)) exit;
why = vs_live_mount_batch(run, { revision: run.revision, cursor: 0, offset: 8388608, next: 7, nextOffset: 0,
    files: [last, cover, mpf, text, vsv, raw, chartFile] });
if (!vs_folder_probe(why == "" && run.chunkBuffer == -1, "finish partial file " + why)) exit;
if (!vs_folder_probe(source.seal() && !source.exists("../probe.png"), "seal and scope")) exit;
if (!vs_folder_probe(source.file_size("large.bin") == 8388611 && source.sha1("large.bin") == first.sha1, "assembled file size and hash")) exit;
var chart = load_text_chart("", "FINALE", source);
if (!vs_folder_probe(array_length(chart.notes) == 2 && chart.notes[1].lane == 2, "bundled CSM reads the memory chart")) exit;
var paths = source.list("OTHER/path");
if (!vs_folder_probe(array_length(paths) == 1 && paths[0] == "story.TXT", "case-insensitive lookup")) exit;
var lines = csm_chart_text_lines(source.read_text("OTHER/path/story.txt"));
if (!vs_folder_probe(lines[0] == "hello" && lines[1] == "world", "external text")) exit;
var node = source.read_buffer("opaque/blob.bin");
if (!vs_folder_probe(csm_chart_buffer_text(node, 4) == "data" && source.sha1("opaque/blob.bin") == raw.sha1, "generic binary")) exit;
buffer_delete(node);
var spr = source.load_sprite("assets/future-extension.custom", 2, false, true, 0, 0);
if (!vs_folder_probe(sprite_exists(spr), "memory sprite")) exit;
if (!vs_folder_probe(sprite_get_width(spr) == 2 && sprite_get_height(spr) == 2 && sprite_get_number(spr) == 2, "sprite strip")) exit;
sprite_delete(spr);
run.phase = "playing";
run.song = { chart_id: run.cid, jacket: song_generic };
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
vs_live_results_ready();
var record = vs_live_results_record();
if (!vs_folder_probe(run.phase == "results" && struct_get_fallback(record, "score", -1) == 950000, "results read prior score")) exit;
run.record = undefined;
if (!vs_folder_probe(struct_get_fallback(vs_live_results_record(), "score", -1) == 0, "results with no prior score")) exit;
vs_live_discard();
if (!vs_folder_probe(csm_chart_active(run.cid) == undefined && !source.exists("opaque/blob.bin"), "unmount")) exit;
show_debug_message("VS_FOLDER_PROBE PASS");
game_end();
