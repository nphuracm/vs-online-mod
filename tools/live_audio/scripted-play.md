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

The song must be published. If the account cannot read it through the catalog, its requested difficulty must allow programmatic Download Play in Studio. The stable song ID is public; the server-side chart setting authorizes access. No launch code or embedded secret is required.

The return value reports whether the client accepted the request. The optional `on_done(status, message)` callback receives `complete`, `cancelled`, or `error`. Use `vs_download_play_busy()` to suspend input while the dialog or transfer is active. Use `vs_download_play_cancel()` to cancel before launch. The run does not install the song or submit a public score.

For a blind Worldcross round, the host selects **Blind Play** for a chart that allows blind distribution. All players accept their settings and stage the chart before the countdown. The queue shows `???????` until gameplay starts.
