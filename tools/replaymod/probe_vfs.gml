// Optional pre-init Create probe, without a server, chart installation or user profile.
var _source = new CsmMemoryChartSource();
var _buf = buffer_create(3, buffer_fixed, 1);
buffer_write(_buf, buffer_text, "abc");
var _info=buffer_create(2,buffer_fixed,1); buffer_write(_info,buffer_text,"{}");
var _audio=buffer_create(3,buffer_fixed,1); buffer_write(_audio,buffer_text,"abc");
var _ok = vs_integrity_wire_ready() && _source.add("info.json",_info,2,replay_hash_buffer(_info,2))
    && _source.add("music.ogg",_audio,3,replay_hash_buffer(_audio,3))
    && _source.add("nested/actual.vsc", _buf, 3, replay_hash_buffer(_buf, 3))
    && _source.add("GLOBAL.vsm", -1, 0, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    && _source.seal();
if (_ok) {
    var _live = {source: _source, audio_name:"music.ogg", playbackBpm:120, chart_name: "nested/actual.vsc"};
    var _m = {song: {difficulty: "MIDDLE"}, sha256: {
        chart: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        mods: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        mods_file: "GLOBAL.vsm"
    }};
    _m.resources=vs_integrity_manifest(undefined,"MIDDLE",_live,_source,replay_chart_identity(undefined,"MIDDLE",_live));
    _ok = replay_check_chart(_m, undefined, _live) == "";
    _m.sha256.mods = "";
    _ok = _ok && replay_check_chart(_m, undefined, _live) != "";
    var _pin = {id: "test-song", revision: string_repeat("a", 64)};
    _ok = _ok && vs_replay_pin_valid(_pin);
    _pin.id = "../test";
    _ok = _ok && !vs_replay_pin_valid(_pin);
}
_source.close();
show_debug_message("VS_REPLAY_VFS " + (_ok ? "ok" : "FAIL"));
game_end();
