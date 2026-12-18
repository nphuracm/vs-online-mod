# Optional spectator protocol 3

This adapter groups complete frames into messages. It does not open a network connection.
Other adapters can use [the core API](API.md) directly.

## Send

1. Call `replay_stream_poll()` until it returns `undefined`.
2. Send the messages in order.
3. Preserve all numeric values without rounding.

Each message contains `version`, `session` and `kind`.

- `hello` supplies `meta`. A repeated hello for the same session preserves the source.
- `frames` supplies a core batch and a separate sender result for the overlay.
- `finished` supplies the exclusive terminal frame, result, final environment and build hash.
- `recovery` requests a range from `first`.

Core 3 sends the gauge descriptor in `hello.meta.settings.gauge`.
The frame order includes HEXIMA healing. Recovery uses the same initial HP and healing schedule.

The sender retains the current session. Normal polling groups up to 256 frames or about 50 ms.
For a new peer, request `replay_stream_range(session, -1)` for the initial metadata.
Then request successive ranges from frame zero.
Range requests do not advance the normal polling cursor.

## Receive

1. Pass each message to `replay_stream_ingest(packet)`.
2. If the return value is `gap`, send `replay_stream_build_resync_request()`.
3. On the sender, call `replay_stream_range(request.session, request.first)`.
4. Repeat from the next missing frame until the receiver catches up.
5. After 500 ms of history, call `replay_spectate_launch()`. An empty string indicates success.

The receiver rejects out-of-order ranges instead of exposing incomplete frames.
The sender must resend discarded ranges and the terminal message.
Playback processes historical frames silently until it reaches the target lead.
An underrun freezes the clock until the source supplies enough data or closes.
The spectator overlay shows the sender result. The local report keeps its own result.
`replay_spectate_leave()` exits the session.
