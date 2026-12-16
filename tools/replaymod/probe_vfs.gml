// Optional pre-init Create probe, without a server, chart installation or user profile.
var _source = new CsmMemoryChartSource();
var _buf = buffer_create(3, buffer_fixed, 1);
buffer_write(_buf, buffer_text, "abc");
var _ok = _source.add("nested/actual.vsc", _buf, 3, buffer_sha1(_buf, 0, 3))
    && _source.add("GLOBAL.vsm", -1, 0, "da39a3ee5e6b4b0d3255bfef95601890afd80709")
    && _source.seal();
if (_ok) {
    var _live = {source: _source, chart_name: "nested/actual.vsc"};
    var _m = {song: {difficulty: "MIDDLE"}, sha256: {
        chart: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        mods: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        mods_file: "GLOBAL.vsm"
    }};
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
