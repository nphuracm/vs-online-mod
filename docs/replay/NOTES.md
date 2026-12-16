# VS Online replay integration

## Build

1. Use the VSML-Cross revision with final patches and match counts.
2. Remove standalone ReplayMod installations from the active mod list.
3. Install the VS Online mod.
4. If your loader skips raw files, copy the DLLs from `raw/` into the game directory.
5. Build a new game file from the clean 6.2.2.2 input.

The package includes `ReplayModDependcies.dll` from ReplayMod 2 for the file dialog, RSA, timestamps and the game hash.
The [native extension repository](https://github.com/vivid-stasis-revival/vs-Replay-Mod-Dependcies) contains its source.
The separate `replay_vfs.dll` calculates SHA-256 from GameMaker buffers with Windows Crypt32.
To rebuild this DLL with MinGW-w64, run `make -B -C vendor/replay-vfs` from the mod directory.

The final patch pass sees the ordinary BugFix patches.
If an assertion fails, examine the named entry before you change the count.

## Game tests

1. Record a new CONVERGENCE MIDDLE performance at 120 FPS.
2. Play it at 30, 60 and 144 FPS.
3. Change the viewing speed during playback.
4. Compare the report with the original judgement counts, EX score and combo.
5. Repeat with mirror and a nonzero offset.
6. Pause during a hold.
7. Release the key before you resume.
8. Repeat with focus loss, gauge failure and a restart from the pause menu.
9. After playback, make sure that ordinary play uses the original player settings.

The console shows the first divergence. The log includes the frame and ledger index.
A consistent report means that the local simulation agreed with the recording.
The report does not certify the client or the player.

## Offline mount test

For a separate test build, append `tools/replaymod/probe_vfs.gml` to the Create event of `obj_pre_init`.
The probe tests SHA-256, the selected chart entry, an empty global modifier and invalid catalog IDs.
The game logs `VS_REPLAY_VFS ok` on success and then exits.

## Download Play tests

1. Record a catalog song with a modifier file through Download Play.
2. Without an installed copy, select the recording in **Replay**.
3. Select **DOWNLOAD & PLAY**.
4. Cancel the download with Esc.
5. Start the download again.
6. Restart during playback.
7. Make sure that playback returns to **Replay** without a score submission or an installation prompt.
8. With a matching installed copy, play the same recording offline.
9. With a different local modifier, make sure that the game offers the original revision again.

## Offline tool

Run these commands from the mod directory. The tool needs Go 1.22 or later.

```fish
cd tools/replaymod
go test ./...
go run ./cmd/replay inspect performance.vsr
go run ./cmd/replay validate performance.vsr
go run ./cmd/replay analyze performance.vsr
go run ./cmd/replay export performance.vsr
go run ./cmd/replay compare first.vsr second.vsr
go run ./cmd/replay verify performance.vsr MIDDLE.vsb
```

The tool reads plaintext VSR4 files.
The comparison uses the ordered ledger.
The analysis counts stalls, backwards clock changes, focus loss and repeated presses.
These observations can occur during normal play.

The independent simulation supports ordinary 6.2.2.2 play without a gauge.
It supports vanilla and both BugFix blocking modes.
Supply the trusted V1 chart separately.
If a hold precedes the first tempo change, supply the catalog BPM after the chart path.
The tool returns 0 for agreement, 2 for an unsupported ruleset and 1 for other errors.
The library does not contact VS Online.

## Current limits

- The game rejects Horizon, Apocalypse, HEXIMA and course-specific gauges.
- The recorder stores gameplay slots, not raw device events.
- The settings list excludes unrelated player globals.
- The scheduler does not reproduce cosmetic randomness or every visual modifier.
- A late join needs history from frame zero.
- VSRE still uses the original native RSA envelope.
