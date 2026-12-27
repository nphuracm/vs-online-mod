// Install this directory as a separate test mod. VS Online does not load it.
function vs_playprobe_begin(_notes, _lastNoteMs)
{
    var live = vs_live_room_run();
    return {
        chart: global.ch_load, difficulty: global.df_load,
        source: live == undefined ? "disk" : live.origin,
        revision: live == undefined ? "" : live.revision,
        sha256: live == undefined ? "" : live.sha,
        audio: vs_live_use_gamemaker_audio() ? "GameMaker" : "Custom",
        notes: _notes, lastNoteMs: _lastNoteMs, openingBpm: vs_live_gameplay_bpm(),
        durationMs: 1000 * vs_live_run_duration(global.loadaudio),
        timingOffset: global.op_timing_offset, lagbackThreshold: global.op_lagback_threshold,
        allTimingBumpers: variable_global_exists("op_nph_ui1_all_timing_bumpers")
            && global.op_nph_ui1_all_timing_bumpers && !global.multiplayerLobby,
        frame: 0, inputFrame: -1, pressedMask: 0, omitted: 0, events: []
    };
}

function vs_playprobe_add(_probe, _event)
{
    if (array_length(_probe.events) < 4096) array_push(_probe.events, _event);
    else _probe.omitted++;
}

// This runs in cc after it updates its playback clock.
function vs_playprobe_clock()
{
    if (!variable_instance_exists(id, "vs_playprobe")) return;
    var probe = vs_playprobe;
    probe.frame++;
    var elapsed = delta_time / 1000;
    var advance = timediff * 1000;
    if (elapsed >= 35 || advance < -1 || abs(advance - elapsed * song_speed) >= 20)
        vs_playprobe_add(probe, { event: "clock", frame: probe.frame, ms: currentms,
            elapsed: elapsed, advance: advance, focus: window_has_focus() });
}

function vs_playprobe_bumper(_event, _lane, _note, _judgement, _offset)
{
    if (!variable_instance_exists(cc, "vs_playprobe")) return;
    var probe = cc.vs_playprobe;
    if (probe.inputFrame != probe.frame)
    {
        // Poll the same lane bindings. Restore the input helper's last-device side effect.
        var device = global.lastDevice;
        var mask = 0;
        for (var i = 0; i < 4; i++)
            if (input_lane_check_pressed(cc.lanes[i].input)) mask |= 1 << i;
        global.lastDevice = device;
        probe.pressedMask = mask;
        probe.inputFrame = probe.frame;
    }
    vs_playprobe_add(probe, { event: _event, frame: probe.frame, ms: cc.currentms,
        lane: _lane, noteMs: _note.ms, distance: _note.ms + _offset,
        noteType: _note.type, judgement: _judgement, pressedMask: probe.pressedMask });
}

function vs_playprobe_hold(_lane, _note, _offset)
{
    if (!variable_instance_exists(cc, "vs_playprobe")) return;
    var probe = cc.vs_playprobe;
    vs_playprobe_add(probe, { event: "hold-release", frame: probe.frame, ms: cc.currentms,
        lane: _lane, noteMs: _note.ms, endMs: _note.holdEnd, remaining: _note.holdEnd + _offset,
        focus: window_has_focus() });
}

function vs_playprobe_write(_probe, _ms, _done)
{
    _probe.exitMs = _ms;
    _probe.done = _done;
    var path = working_directory + "vsonline.playback.jsonl";
    var append = variable_global_exists("vs_playprobe_written");
    var file = append ? file_text_open_append(path) : file_text_open_write(path);
    if (file < 0) { show_debug_message("VS PLAY PROBE: Could not write " + path); return; }
    file_text_write_string(file, json_stringify(_probe));
    file_text_writeln(file);
    file_text_close(file);
    global.vs_playprobe_written = true;
    show_debug_message("VS PLAY PROBE: Wrote " + path);
}
