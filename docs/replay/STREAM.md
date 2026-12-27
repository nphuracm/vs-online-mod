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

Core 4 sends the gauge descriptor in `hello.meta.settings.gauge`.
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

## VSS2 transport

The producer sends one stream for all consumers. The relay adds one seat byte (1 or 2) before the header.

| Offset before seat prefix | Encoding | Field |
| --- | --- | --- |
| 0 | 4 ASCII bytes | VSS2 |
| 4 | 16 bytes | Round UUID in network byte order |
| 20 | u8 | 0 hello, 1 frames, 2 finished |
| 21 | little-endian u32 | First frame or exclusive terminal frame |
| 25 | little-endian u16 | Frame count, 1–256 for frames and zero otherwise |
| 27 | zlib | One independent protocol 4 message |

The packet limit is 128 KiB before the seat prefix. The uncompressed body limit is 512 KiB.
Hello and finished use tagged maps. Hello starts at frame zero.
The frames body uses these fields in order:

1. Protocol version 4 (u8), session (UTF-8 with a zero terminator), first (u32), count (u16).
2. Snapshot reason (UTF-8 with a zero terminator), then 16 f64 values:
   `acrit crit great good miss early late acc_score ex_score max_ex_score combo max_combo gauge health_ratio terminal_frame completed`.
   The snapshot has its own frame number. It can differ from the packet boundary.
3. Three u32 counts: judgments, decisions, changes.
4. One frame block, then judgments, decisions and changes in VSR6 order.

The receiver checks the body against the header. Each packet has its own keyframe.
A complete stream retains all nine frame fields and all independent observations.
The finished message supplies the final result, environment and build hash.

[FORMAT.md](FORMAT.md) specifies the block and observation layouts.
`replay_stream_poll(true)` borrows a range for immediate encoding with `replay_stream_encode`.
The encoder also accepts detached ranges from `replay_stream_range`.
After bounded decompression, call `replay_stream_decode` with the body and routing fields.
Pass the returned message to `replay_stream_ingest`.
After successful completion, `replay_serialize(replay_stream_spectate_replay())` creates a VSR6 archive.
The archive retains the final result, not the history of live snapshots.
