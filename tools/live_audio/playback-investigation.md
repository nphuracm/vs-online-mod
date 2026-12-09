# Playback investigation: vivid/stasis 6.2.2.2

## Findings

Download Play supplies the chart, audio clock, gauge, and room options. It uses the stock lane input, bumper hit windows, and hold release rules. Its restart hook keeps the mount alive across a room reload.

| Layer | Finding |
| --- | --- |
| Stock input and judgment | Adjacent bumper lanes share a key. One press can judge two eligible bumpers in the same Step. An early bumper hit can also consume the note. The hold code polls held state each Step. One Step with a false held state can break a hold far from its tail. |
| Download Play restart | Stock Quick Restart still accepted input during the results fade. A new press canceled the results transition. The Begin Step kept running after it requested a room reload. VS Online now locks pause and Quick Restart once Download Play commits to results. The restart request now exits Begin Step immediately. The mount flag keeps files for one reload. It does not request another reload. |
| Download Play timing metadata | The catalog can send the BACKSTAGE display BPM instead of the base BPM. VS Online fed that value to the stock hold-tick calculation. It now reads the base BPM from the verified `info.json` in the mount. The display BPM remains separate. This bug changes hold ticks and can change beat-based effects. It does not change a hold's tail timestamp. |
| CSM VFS integration | Gameplay Clean Up cleared the source before it chose which audio engine to stop. That lost the GameMaker fallback for disk charts when the Custom engine did not support VFS. VS Online now stops the correct engine before it clears the source. The active Download Play session already selected Custom, so this cleanup bug does not explain the report. |
| Reaver audio | The buffer load and disk load use the same mixer and playback clock. That clock can jump during a large phase correction. A jump changes the time used for judgments and draws. A clock event near the symptom points to a timing problem. Set `REAVER_AUDIO_DIAG=1` to include Reaver clock statistics in the runner output. |

The Online service does not need to change stock judgment rules. VS Online also bundles CSM and custom courses. CSM patches the shared loader, audio selection, and some visual defaults. Custom courses hook judgment, gauge, and results for active course runs. In particular, the shared CSM chroma default is unrelated to Online play. Keep visual patches separate from the server integration.

The local test stack also includes the separate **All Timing Bumpers** option from **nphuracm's goodies 1**. It turns regular bumpers into timing bumpers in solo play. That changes their judgments even with the same chart bytes. Custom Gimmicks can move or hide notes without changing the stock hit windows.

## Disk and memory parity fixes

- Custom song Results uses the judgment count from the attempt. It uses the audio length of the track that played.
- Both paths resolve jackets from chart folder metadata. Both support strips of square frames with `jacket_animated`.
- If Download Play cannot read or parse the selected `.vsm`, it reports an error before launch. It still accepts songs without a `.vsm`.
- With the updated Custom Gimmicks mod, the Legacy HUD uses the mounted song row. Music controls use the active audio backend.

For a parity test, use an ENCORE chart with a separate soundtrack and an animated jacket. Play it with the Legacy HUD. Test a chart with `jumpto_s`, `jumpto_beat`, or `playspeed` on each audio backend.

## Compare the same chart

1. Apply VS Online to a disposable copy of the game. To collect a trace, install `playback_probe/` as a separate mod.
2. Turn off **All Timing Bumpers**. Use the same bindings and timing offset for each play.
3. Play the same revision and difficulty through Download Play. Press Quick Restart once during play. Keep your hands off the restart key after that. Make sure that Results opens at the end of the second play.
4. On a separate play, press Quick Restart during the results fade. Make sure that the chart does not reload.
5. Install the same revision. Play it with **Custom** audio, then with **GameMaker** audio. Use the same `.vsc` on disk and in the mount.
6. Save `vsonline.playback.jsonl` before you launch the game again. The runner output gives the log path. Include the chart, difficulty, and approximate song time of the symptom. For a restart, also save the runner output from `VS PLAY: Download Play restart:` through the end of the next attempt.

The probe records evidence without changing judgment rules. It writes one JSON record at gameplay Clean Up. It keeps up to 4,096 events per attempt. It replaces the log at the first write in a new game process. Remove the probe after the test.

- Two `press` events in the same frame with one shared bit in `pressedMask` point to stock bumper overlap. The mask uses the four physical lane positions. Bumper lanes 4, 5, and 6 cover positions 0–1, 1–2, and 2–3.
- An `expire` event shows a timed-out bumper. A `hold-release` event shows that the game observed an early release. The `remaining` field gives its distance from the tail in milliseconds.
- A `clock` event compares elapsed time and song advance. If both Custom runs show the jump, compare with GameMaker before looking at the mount. If only Download Play differs, compare the chart bytes, opening BPM, note count, audio duration, and gimmick files first.
