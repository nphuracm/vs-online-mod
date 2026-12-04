# Play Once

Play Once supplies the whole server song folder to the CSM memory source. It retains every file and its relative path. It does not add the song to the local library.

Both audio engines work on vivid/stasis 6.2.2.2 [F3D3B703]. The client decodes the original Ogg in both cases. The Custom engine uses its own playback worker and clock. GameMaker plays a sound in a PCM buffer and supplies the playback position. If the Custom device is unavailable, the run uses GameMaker without changing the audio setting.

Update the DLL and the game scripts together. The older Custom Songs DLL supports loose Ogg files only.

The client stages one song at a time. It reuses the stock Next Track and Results screens. An in-game restart keeps the mount. Results retain the jacket, metadata, and scoring hash. The client releases the other files when gameplay ends.

Worldcross Play pins the song-folder revision. Each player selects a difficulty. Play Once loads that difficulty into memory. If a player changes difficulty, they must wait for the new chart before they can ready up. Players with the matching folder play their own selection from disk. Stock and local-only charts use their usual paths.

VSOL verifies the new files before it changes the installed song. It records the installed hashes in `.vs_download.json`. If an update displaces altered or extra files, VSOL keeps them as `.vsolbak` files under `Custom Songs/.vsolbak/<chart>/<update>/` and shows a notice. For an older installation without stored hashes, VSOL keeps every displaced file. It leaves untracked song folders unchanged.

Play Once supports standard custom charts and BACKSTAGE audio. A gimmick mod can read any file in the mount through the CSM Chart Resources API. The file extension does not control access.

## Server

The server includes `liveRevision` in the song detail. `GET /api/v1/songs/:id/live?difficulty=finale&revision=…` requires an account and uses the catalog visibility rule.

The client requests the manifest with `mount=1`. It checks the size of each file and the total before downloading. The client reads `GET /api/v1/songs/:id/live/files` with a file cursor and byte offset. Each response contains at most 8 MiB of file data before base64 encoding. The server returns HTTP 409 if the pinned revision changes. The client verifies each completed file against the manifest. The mount accepts up to 4,096 files, 64 MiB per file, and 256 MiB in total.

The response includes `canInstall`, which controls the offer after solo results. The server currently returns true. To add a play-only rule, apply it to every install and export route. Pack exports must use the same rule. The rule cannot prevent a modified client from retaining playback bytes.

## Read the chart folder in a mod

The bundled CSM exposes `global.csm_chart_resources.active(chart_id)` during gameplay. Use the source to list files or read text and bytes by relative path. Each reader owns the buffers or sprites that it creates. Keep file-format parsing in the reader mod.

The in-game data source supplies the same interface for installed charts and Play Once. It does not translate direct calls to GameMaker or operating system file functions.

## Build the DLL

Use Clang and LLD with their Windows x64 target. Start with the CSM-patched 6.2.2.2 DLL with SHA-256 `e3bdac20…`. Do not use the stock DLL or a DLL from a different build.

```sh
python3 tools/live_audio/build.py /path/to/csm/vividstasis_optimization.dll /tmp/vividstasis_optimization.dll
```

The build adds audio and image exports to the same DLL. For Custom audio, the bridge passes the compressed buffer to the existing decoder and playback worker. For GameMaker audio, the bridge decodes into a fixed stereo PCM buffer. The client frees the sound before it deletes the PCM buffer. Windows Imaging Component decodes the mounted images directly from memory.

## Test the DLL

Use an isolated copy of vivid/stasis 6.2.2.2. Place an Ogg Vorbis fixture at `probe.ogg` beside `data.win`. For Custom audio, replace the pre-init Create event with `probe.gml`. Read the `VS_LIVE_PROBE` results in the game log.

For GameMaker audio, import the `vs_live` script. Replace the pre-init Create event with `probe_gm.gml`. Read the `VS_GM_PROBE` results in the game log.

## Test song updates

In an isolated game copy with VS Online applied, replace the pre-init Create event with `probe_song_update.gml`. Read the `VS_UPDATE_PROBE` results. The probe checks backups, the installed manifest, rollback, and protection for untracked folders.

## Test text chart modifiers

Apply the VS Online GML patches to an isolated game copy. Copy `fixtures/GimmickProbe/` beside `data.win`. Replace the pre-init Create event with `probe_gimmicks.gml`. Empty the Create, Step 1, Draw, and Clean Up events of `cc` for this probe. Read the `VS_GIMMICK_PROBE` results in the game log.
