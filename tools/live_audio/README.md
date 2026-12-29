# Download Play

See [Scripted Download Play](scripted-play.md) for the launch function and blind Worldcross rounds.

Download Play supplies the authorized song files to the CSM memory source and retains their relative paths. Ordinary menu mounts include every file. Scripted and blind mounts omit known sibling difficulty `.vsc` and `.vsm` files while keeping shared assets and modifier files. No mount adds the song to the local library.

Download Play requires the Custom audio setting and a Reaver build that accepts VFS files up to 64 MiB. In the Downloader, the button reads **DLPlay**. If the player selects GameMaker audio, Download Play cannot start. Installed charts can still use GameMaker audio.

Reaver reads Ogg from the VFS. The bundled Windows decoder reads PNG, JPEG, GIF, and BMP through Windows Imaging Component. It reads the first GIF frame. GameMaker turns the decoded pixels into sprites and splits strips into sub-images. If the decoder is missing or incompatible, Download Play cannot start. Download Play does not write media files to disk.

The client stages one song at a time. It reuses the stock Next Track and Results screens. An in-game restart keeps the mount. Results retain the jacket, metadata, and scoring hash. When gameplay ends, the client closes the mount and calls `csm_audio_release()` to free Reaver's decoded PCM.

In Worldcross Play, the host can select **DLPlay** in the existing Downloader to set a published song as the next track. The room pins the song-folder revision. Each player selects a difficulty. If a player has the matching folder, the game loads that difficulty from disk. Otherwise, Download Play loads that difficulty into memory.

All players must use an updated VS Online client. Ready applies only to the current track and the difficulty that the player selects. The host can start after all connected players are ready. Worldcross loads stock difficulties from each player's game installation. Worldcross offers Opening, Middle, Finale, and Encore or Backstage. PRELUDE stays outside Worldcross. The stock catalog controls leaderboard eligibility, not room play.

VSOL verifies the new files before it changes the installed song. It records the installed hashes in `.vs_download.json`. If an update displaces altered or extra files, VSOL keeps them as `.vsolbak` files under `Custom Songs/.vsolbak/<chart>/<update>/` and shows a notice. For an older installation without stored hashes, VSOL keeps every displaced file. It leaves untracked song folders unchanged.

Download Play supports standard custom charts and BACKSTAGE audio. A gimmick mod can read any file in the mount through the CSM Chart Resources API. The file extension does not control access.

## Server

The server includes `liveRevision` in the song detail. `GET /api/v1/songs/:id/live?difficulty=finale&revision=…` requires an account and checks the song audience.

The client requests the manifest with `mount=1`. It checks the size of each file and the total before downloading. The client reads `GET /api/v1/songs/:id/live/files` with a file cursor and byte offset. Each response contains at most 8 MiB of file data before base64 encoding. The server returns HTTP 409 if the pinned revision changes. The client verifies each completed file against the manifest. The mount accepts up to 4,096 files, 64 MiB per file, and 256 MiB in total.

The transport applies these limits to each transferred file. Ordinary menu mounts include the complete folder. Scripted and blind mounts omit known sibling difficulty `.vsc` and `.vsm` files. They still transfer other files without inspecting their contents. The manifest names the playback resources. CSM and Reaver read those resources from the mount. Their limits on chart parsing and audio decoding still apply.

### Protected mounts

The server marks configured SVC27 encounters and songs in open tournament matches as play-only. A protected manifest has `archiveVersion=1` and `canInstall=false`. Other songs keep their existing transfer format. Old clients receive HTTP 426 on protected playback.

The Windows x64 DLL generates one X25519 key pair per mount. Each 8 MiB batch uses a separate HPKE seal with HKDF-SHA256 and AES-256-GCM over a stored ZIP. The numbered entries correspond to the chunk metadata in order. The DLL extracts directly into the received buffer. GML verifies the manifest and completed file hashes as usual. The client drops the private key after staging or cancellation. The server needs no key file.

Rebuild the bundled DLL with `tools/live_archive/build.sh` using Go 1.26+ and MinGW-w64. VSML-Cross users must copy `raw/vsol_archive.dll` next to the game executable when raw file copying is disabled.

## Read the chart folder in a mod

The bundled CSM exposes `global.csm_chart_resources.active(chart_id)` during gameplay. Use the source to list files or read text and bytes by relative path. Each reader owns the buffers or sprites that it creates. Keep file-format parsing in the reader mod.

The in-game data source supplies the same interface for installed charts and Download Play. It does not translate direct calls to GameMaker or operating system file functions.

For audio controls, call `global.csm_chart_resources.uses_gamemaker_audio()` to read the active backend. If that method is absent, use the game setting.

## Build the Windows packages

Build the image DLL from [the bundled source](../../vendor/csm-vfs-image/README.md). Build Reaver Engine with its Windows build script. Use the Custom Gimmicks checkout, not a copy from a local installation.

```fish
./dist_build.fish --image-dll "$image_dll" --reaver-dll "$reaver_dll" "$cgm_source"
```

Set the three variables to the DLL paths and the Custom Gimmicks source directory. The script writes three mod archives to `dist/`. Test the archives with VSML against an unmodified `data.win`. If the loader does not copy files from `raw/`, copy the bundled raw DLLs to the game directory.

## Test Download Play

Apply VS Online to a disposable copy of vivid/stasis 6.2.2.2. Put an Ogg Vorbis file of at least five seconds beside `data.win`. Name the file `probe.ogg`.

To test the audio requirement, replace the pre-init Create event with `probe_audio_gate.gml`. Read the `VS_DLPLAY_GATE` lines in the game log.

For Custom, use the drop-in Reaver DLL. Replace the pre-init Create event with `probe_custom_sync.gml`. Read the `VS_SYNC_PROBE` lines. The probe compares the playback clock with elapsed time after idle, seek, pause, and restart.

For the folder probe, put a 4×2 PNG beside `data.win`. Name the file `probe.png`. You can also add `probe.jpg` and `probe.gif` to compare those formats with GameMaker. Replace the pre-init Create event with `probe_folder.gml`. Read the `VS_FOLDER_PROBE` lines in the game log. The probe transfers a 13 MiB file. It checks reverse holds, animated jackets, and the count and duration that Results uses.

For ghost judgments and unexpected restarts, see [the playback investigation and test steps](playback-investigation.md).

## Test Worldcross Play

Use two updated clients in a test room.

1. From the host's Downloader, select a server song that neither client has installed. Use **DLPlay** to set it as the next track. On the guest, select a different difficulty. Make sure that both clients start on their respective difficulties. Make sure that neither client adds the song to its library.
2. Install the same server revision on both clients. Select it through **Choose Song**. Make sure that both clients can start without Download Play.
3. Select the same song twice. Make sure that the guest must ready up again after the second selection. Change the host's difficulty in **Options** before the countdown ends. Make sure that the countdown stops.
4. Select a stock song that includes PRELUDE. Make sure that neither client's Worldcross options list PRELUDE. Select two different regular difficulties. Make sure that both clients start on their selected difficulties.

## Test song updates

In an isolated game copy with VS Online applied, replace the pre-init Create event with `probe_song_update.gml`. Read the `VS_UPDATE_PROBE` results. The probe checks backups, the installed manifest, rollback, and protection for untracked folders.

## Test text chart modifiers

Apply the VS Online GML patches to an isolated game copy. Copy `fixtures/GimmickProbe/` beside `data.win`. Replace the pre-init Create event with `probe_gimmicks.gml`. Empty the Create, Step 1, Draw, and Clean Up events of `cc` for this probe. Read the `VS_GIMMICK_PROBE` results in the game log. The probe compares legacy beat ranges and section labels from disk and memory. It also checks the errors from rejected sidecars and new modifier definitions after a retry.
