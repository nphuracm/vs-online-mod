// Optional obj_pre_init Create probe. No server, save files or player profile.
var _src = new Replay();
_src.meta.mapping = [0,1,2,3,0,1,2];
_src.meta.environment = {op_mirror:false};
_src.meta.song.note_count = 2;
var _sink = replay_source_open(_src.meta);
var _result = {reason:"clear", completed:true, terminal_frame:257,
    acrit:1, crit:0, great:1, good:0, miss:0, early:1, late:1, combo:2, max_combo:2,
    gauge:7.5, health_ratio:0.075, acc_score:950000, ex_score:4, max_ex_score:6};
for (var _i = 0; _i < 257; _i++) {
    var _ms = _i == 256 ? -100 : 4.25 * _i;
    var _us = _i == 256 ? 86400000000 : max(0, _i - 1) * 4250;
    var _active = _i > 0 && _i < 256;
    var _offset = _active ? 2 : 0;
    var _rate = _active ? 1.5 : 1;
    var _flags = _active ? 2 : 0;
    _src.append(_us, _ms, _ms - _rate * _offset, _rate, _offset,
        _active ? 4095 : 0, _active ? 2097151 : 0, _flags, _active ? 12 : 21);
    if (_i <= 1 || _i == 256) array_push(_src.changes, [_i,_us,_flags,_rate,_offset]);
}
_src.ledger = [[97,6,0,3,2,100,-0.25,2,1,1,6.5],[97,1,1,0,0,0,0.125,0,0,2,7.5]];
_src.decisions = [[98,10,100]];
_src.meta.result = _result;
_src.sealed = true;
var _buf = buffer_create(4096, buffer_grow, 1);
var _file = -1;
try {
    for (var _first = 0; _first < _src.frames; _first += 97) {
        var _count = min(97, _src.frames - _first);
        var _p = {kind:"frames", session:"probe", first:_first, count:_count, source:_src, result:_result};
        if (_first == 97) {
            _p = replay_source_read(_src, _first, _count);
            _p.session = "probe";
            _p.kind = "frames";
            _p.result = _result;
        }
        buffer_seek(_buf, buffer_seek_start, 0);
        replay_stream_encode(_buf, _p);
        var _packet = replay_stream_decode(_buf, buffer_tell(_buf), 1, _first, _count);
        if (_packet.result.terminal_frame != 257 || replay_source_append(_sink, _packet) != "")
            throw "Packet mismatch.";
    }
    if (replay_source_finish(_sink, _result, {}, "") != "") throw "Seal failed.";
    _file = replay_serialize(_sink);
    if (_file < 0) throw global.replay_last_error;
    var _dst = replay_deserialize(_file, buffer_tell(_file));
    if (!is_struct(_dst)) throw global.replay_last_error;
    for (var _i = 0; _i < 257; _i++)
        for (var _j = 0; _j < 9; _j++)
            if (!replay_same_double(_src.at(_i,_j), _dst.at(_i,_j))) throw "Frame mismatch.";
    var _a = [_src.ledger, _src.decisions, _src.changes];
    var _b = [_dst.ledger, _dst.decisions, _dst.changes];
    for (var _t = 0; _t < 3; _t++) {
        if (array_length(_a[_t]) != array_length(_b[_t])) throw "Count mismatch.";
        for (var _i = 0; _i < array_length(_a[_t]); _i++)
            for (var _j = 0; _j < array_length(_a[_t][_i]); _j++)
                if (!replay_same_double(_a[_t][_i][_j], _b[_t][_i][_j])) throw "Observation mismatch.";
    }
    show_debug_message("VS_REPLAY_WIRE ok");
} catch (_err) {
    show_debug_message("VS_REPLAY_WIRE FAIL " + string(_err));
} finally {
    buffer_delete(_buf);
    if (_file >= 0) buffer_delete(_file);
}
game_end();
