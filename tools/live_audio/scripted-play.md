# Scripted Download Play

Call `vs_download_play(chart, options)` from a non-gameplay room after sign-in. Supply the Custom Songs `chart_id` used by `info.json` and a difficulty:

```gml
vs_download_play({ chart_id: "custom-song-chart-id", difficulty: "FINALE" }, {
    skip_confirm: true,
    clear_room: room,
    fail_room: room,
    quit_room: room,
    on_done: function(_status, _message) { show_debug_message(_status + ": " + _message); }
});
```

A chart reference can include `revision` to require a specific revision. Without it, the client pins the revision it resolves at launch. Use the difficulty name, not the slot index. Existing scripts using `song_id` may continue to pass the VSOL song UUID. If `skip_confirm` is false or absent, the stock settings-only dialog opens before transfer. Like `start_song`, the options accept return rooms, transition options, and a decrypt style. Download Play uses the custom chart gameplay room.

Publish the song for the intended audience. To hide it from search, select **Unlisted** in Studio.
Authorized players can still play or install it by ID. A script cannot bypass the audience.

The return value reports whether the client accepted the request. The optional `on_done(status, message)` callback receives `complete`, `cancelled`, or `error`. Use `vs_download_play_busy()` to suspend input while the dialog or transfer is active. Use `vs_download_play_cancel()` to cancel before launch. The run does not install the song or submit a public score.

For a blind Worldcross round, the host selects **Blind Play** for a chart that everyone in the room can access. All players accept their settings and stage the chart before the countdown. The queue shows `???????` until gameplay starts.

## Standalone story episodes

Install Custom Episodes VFS alongside VS Online. Once the main menu has initialized CEM, a signed-in client can start an episode from a non-gameplay room.

```gml
vs_story_play("example_station", {
    return_room: room,
    quit_room: scene_mainmenu,
    on_done: function(_status, _message) {
        show_debug_message(_status + " " + _message);
    }
});
```

The return value indicates whether the request was accepted. A rejected request calls the callback immediately with `"error"`. An accepted request reports `"completed"`, `"cancelled"` or `"error"` once. Transfer errors leave the source room intact. Completion returns to `return_room` (defaulting to the caller's room). Exiting playback returns to `quit_room` (defaulting to `return_room`). Keep callback state on a persistent object or struct if it must survive a room change.

Use `vs_story_busy()`, `vs_story_progress()` (0 through 1) and `vs_story_cancel()`. Other mods can discover the same functions as `play`, `busy`, `progress` and `cancel` on `global.vs_story_api` version 1. Playback and chart transfers share one Download Play slot. The caller decides whether to record progress or advance to another episode.

The client holds a sealed CSM memory source until the story room releases its sprites. Text-only episodes work without Reaver or the image decoder. Image packages use `csm_vfs_image.dll` and protected transfers require `vsol_archive.dll`. In-chart `story.json` continues to use chart Download Play.
