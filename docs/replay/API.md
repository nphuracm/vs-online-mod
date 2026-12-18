# Replay core API 3

The core processes an ordered sequence of complete gameplay frames.
A source can grow during playback.
A closed file supplies the same sequence with `sealed = true`.
The core does not interpret files, network messages or encryption keys.

## Capture

- `replay_api_version()` returns 3.
- `replay_on_progress(fn)` calls `fn(replay)` at capture start and after each frame.
- `replay_on_recorded(fn)` calls `fn(replay)` after capture ends. This includes interruptions.
- `replay_off_progress(fn)` and `replay_off_recorded(fn)` remove observers.
- `replay_peek_recorded()` returns the last recording. `replay_take_recorded()` also clears the reference.

The controller registers the file and spectator adapters at startup.
To disable automatic storage, call `replay_save_install(false)`.
To disable the spectator producer, call `replay_stream_install(false)`.
Pass `true` to register either adapter again.
Neither operation changes the recording.

Callbacks run synchronously. Treat the source as read-only.
Use the frame count as the publication boundary.
Keep a separate cursor for each consumer.
If a consumer needs a copy, call `replay_source_read`.

```gml
replay_on_progress(function(_r) {
    if (_r.frames == 0) {
        global.viewer = replay_source_open(_r.meta);
    } else {
        var _batch = replay_source_read(_r, _r.frames - 1, 1);
        var _error = replay_source_append(global.viewer, _batch);
        if (_error != "") show_debug_message(_error);
    }
});
```

## VS Online playback

The mod owns the gameplay patches and the replay controller.
The file menu tries matching installed charts first.
Only **DOWNLOAD & PLAY** starts a network request for the original revision.
The game uses the current server and account.
The Download Play session has the origin `replay` and does not submit scores.
The recorder skips tournament play and blind Download Play rounds.
Each course stage produces one replay. Playback uses the initial stage HP without opening a course session.

## Gauge rules

Core 3 puts gauge rules in `meta.settings.gauge`. The ruleset ends in `/3`.
Version 1 uses `version`, `model`, `name`, `index`, `hp`, `max_hp`, `miss_chain`, `gain`, `loss`, `no_fail` and `kill_judge`.
The model selects the algorithm. The name and index identify the style.
A value of −1 disables `kill_judge`.
The five signed deltas follow the ACRITICAL, CRITICAL, GREAT, GOOD and FAILED order.

| Model | Rules |
| --- | --- |
| `none` | No gauge |
| `standard` | Stock gain, loss, miss chain and challenge rules |
| `apocalypse` | Gauge Step sets loss to `step_loss` and gain to zero. Soft hits take full damage. |
| `horizon` | Stock Horizon uses `deltas` without a soft hit reduction. |
| `hexima` | The gauge uses `deltas` and adds `heal` at each song time in the sorted `heal_ms` array. |
| `course_classic` | VS Online applies standard rules and limits HP after each judgement. |
| `course_delta` | VS Online applies `deltas` with `soft_multiplier` for soft hits. |

The two VS Online models store initial HP, maximum HP and deltas in hundredths of a gauge point.
They stop counting judgements at zero HP. All other models use gauge points.
The ledger and result always use gauge points. Playback compares these observations with the simulation.
Core 2 keeps its original `settings.judge` fields and ruleset. Playback rejects missing Horizon, Apocalypse or HEXIMA rules.

## Supply playback data

1. Call `replay_source_open(meta)` with the initial metadata. Invalid metadata returns `undefined`.
2. Call `replay_source_append(source, batch)` for each contiguous batch.
3. After the first complete frame, call `replay_submit_playback(source, options)` once.
4. Continue to append frames to the same source.
5. At completion, call `replay_source_finish(source, result, final_environment, data_win_hash)`.
6. If the producer stops before completion, call `replay_source_cancel(source)` instead.

Append and finish return an empty string on success.
A rejected batch leaves the cursor unchanged.
A batch contains `first`, `values`, `ledger`, `decisions` and `changes`.
The flat `values` array holds 1 to 256 complete frames.
All observation ordinals refer to the full recording.
`replay_source_read(source, first, limit)` returns this structure or `undefined`.

A consumer can also submit a complete recording directly.
Submission requires matching local content and returns a boolean. On rejection, read `global.replay_last_error`.
The optional `start_us` requests silent execution from the beginning to that elapsed time.
The optional `resume_us` sets the minimum lead after an underrun.
Both values default to zero. A sealed source drains without a lead requirement.
The implementation retains the full history for recovery.

## Observations

`Replay.meta` contains game and ruleset identity, chart hashes, effective lane mapping, player name, title, settings and results.
The environment uses an explicit list of gameplay and presentation options.
It excludes profile paths, keys and unrelated keyboard input.
The terminal environment records the options at cleanup.
The data represents client observations, not proof of their origin.

`Replay.frames` counts complete frames. `Replay.at(frame, field)` returns one value.
Both indices start at zero.

| Field | Meaning |
| --- | --- |
| 0 | Elapsed microseconds from the monotonic clock |
| 1 | Song time in milliseconds |
| 2 | Effective judgement time in milliseconds |
| 3 | Original gameplay rate |
| 4 | Timing offset in milliseconds |
| 5 | Four gameplay slots per plane |
| 6 | Seven logical lanes per plane |
| 7 | Flags: paused 1, unfocused 2, zero delta 4, gauge failure 8 |
| 8 | Step order, least significant decimal digit first: notes 1, holds 2, gauge 3, HEXIMA healing 4 |

Each input mask has three independent planes: held, pressed and released.
The held plane occupies the low bits. Lane zero occupies the low bit in each plane.
A new press can occur while the lane remains held.
Song time can repeat or move backwards. Frame order never changes.

- Ledger row: frame, lane, effective note index, type, component, piece, signed error in milliseconds, grade, early flag, combo, gauge.
- Component codes: 0 for the note or head, 1 for a tick, 2 for the ending.
- Decision row: frame, decision code, value. Code 10 records the gauge roll.
- Change row: frame, elapsed microseconds, flags, rate, offset.

## Execution

The final VSML patches record the Step order on the original instances.
Playback gates ordinary dispatch and invokes the same patched events in that order.
For each recorded frame, the scheduler runs the score End Step and then the gauge End Step.
The ledger observes gauge values after each judgement, before the gauge End Step applies the cap.
Phase 4 runs all remaining heal objects once in that frame. Heal objects use the recorded clock and timing offset.
A heal does not add a judgement to the ledger.
The recorded ledger never supplies a judgement.
The first mismatch stops playback.
`replay_last_report()` returns the status, frame and first error.
On completion, the report keeps the simulated and recorded results separate.
