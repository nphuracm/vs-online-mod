# Scripted Download Play

Call `vs_download_play(chart, options)` from a non-gameplay room after sign-in. Supply a launch code for a restricted chart or a song reference the account can already read:

```gml
vs_download_play({ song_id: song_id, difficulty: "FINALE" }, {
    skip_confirm: true,
    clear_room: room,
    fail_room: room,
    quit_room: room,
    on_done: function(_status, _message) { show_debug_message(_status + ": " + _message); }
});
```

A song reference can include `revision` to require a specific revision. Without it, the client pins the revision it resolves at launch. Use the difficulty name, not the slot index. If `skip_confirm` is false or absent, the stock settings-only dialog opens before transfer. Like `start_song`, the options accept return rooms, transition options, and a decrypt style. Download Play uses the custom chart gameplay room.

The return value reports whether the client accepted the request. The optional `on_done(status, message)` callback receives `complete`, `cancelled`, or `error`. Use `vs_download_play_busy()` to suspend input while the dialog or transfer is active. Use `vs_download_play_cancel()` to cancel before launch. The run does not install the song or submit a public score.

For a blind round, the host selects **Blind Play** in the Worldcross Downloader on a published, restricted song. All players accept their settings and stage the chart before the countdown. The queue shows `???????` until gameplay starts.
