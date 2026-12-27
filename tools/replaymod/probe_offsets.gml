// Optional obj_pre_init Create probe. Run without a player profile or a server.
global.decrypt_styles = [];
global.op_timing_offset = -42;
global.op_visual_offset = 110;
global.op_gimmick_offset = -20;
var _m = new ReplayMeta();
_m.mapping = [0, 1, 2, 3, 0, 1, 2];
_m.environment = {op_mirror: false, op_timing_offset: 80, op_visual_offset: -30, op_gimmick_offset: 50};
_m.settings.timing_offset = 80;
_m.settings.gimmick_offset = 50;
_m.settings.rate = 1.5;
var _ok = replay_validate_meta(_m) == "";
replay_context_enter(_m);
_ok = _ok && global.op_timing_offset == 80 && global.op_visual_offset == -30 && global.op_gimmick_offset == 50;
global.op_timing_offset = -10;
replay_apply_offsets(_m);
_ok = _ok && global.op_timing_offset == 80;
replay_context_exit();
_ok = _ok && global.op_timing_offset == -42 && global.op_visual_offset == 110 && global.op_gimmick_offset == -20;

variable_struct_remove(_m.environment, "op_visual_offset");
replay_context_enter(_m);
_ok = _ok && global.op_visual_offset == 0;
replay_context_exit();
_ok = _ok && global.op_visual_offset == 110;
var _source = replay_source_open(_m);
var _batch = {first: 0, values: [0, 1000, 880, 1.5, 80, 0, 0, 0, 21],
    ledger: [], decisions: [], changes: [[0, 0, 0, 1.5, 80]]};
_ok = _ok && replay_source_append(_source, _batch) == "";
_batch = {first: 1, values: [10000, 1015, 1020, 0.5, -10, 0, 0, 0, 21],
    ledger: [], decisions: [], changes: [[1, 10000, 0, 0.5, -11]]};
_ok = _ok && replay_source_append(_source, _batch) == "invalid";
_batch.changes[0][4] = -10;
_ok = _ok && replay_source_append(_source, _batch) == "" && replay_validate(_source) == "";
_m.environment.op_gimmick_offset = -50;
_ok = _ok && replay_validate_meta(_m) != "";
_m.environment.op_gimmick_offset = 50;
_m.environment.op_visual_offset = "invalid";
_ok = _ok && replay_validate_meta(_m) != "";
show_debug_message("VS_REPLAY_OFFSETS " + (_ok ? "ok" : "FAIL"));
game_end();
