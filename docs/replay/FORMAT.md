# VSR6 file adapter

The codec uses little-endian numbers and byte alignment.
It accepts only VSR6. The file extension remains `.vsr`.
VSR6 carries Core 4 metadata. Core 4 stores the gauge descriptor in `settings.gauge`.
The recorder writes the gameplay manifest to `resources`. Its fields are `version` (1), `files` and `digest`.
The `files` map contains SHA-256 values for `chart`, `audio` and the active `gimmick`, if present.
Additional files use `file/<relative path>` keys. Nondefault hold timing adds `parameter/bpm`, the SHA-256 of the little-endian f64 BPM.
The recorder hashes the decoded lane data separately in `chart_fingerprint`.

The existing u16 phase field also holds phase 4 for HEXIMA.

The recorder saves player preferences in `environment` at the start and `final_environment` at the end.
The stream sends the starting map in `hello.meta.environment`. Older recordings can omit individual options.

- HUD fields include `op_minusscore`, `op_judgement_counter`, `op_fcacindicator`, `op_mod_judgement`, `op_pacemaker`, `op_text_judgements` and `op_legacy_font`.
- Particle fields include `op_particles`, `op_bgparticles` and `op_gameplay_glow`.
- Note sounds use `op_note_hitsounds` (0 to 4), `op_hitsound_volume` (0 to 1) and `op_hitsound_ticks`.

Chart gimmicks control note skins. These preferences do not change the judgment rules.

For VSC charts, gameplay and playback preserve file order for events at the same time.
A BPM change affects only the holds that follow it.

| Section | Encoding |
| --- | --- |
| Signature | Four ASCII bytes: VSR6 |
| Counts | Four u32 values: frames, judgements, decisions, changes |
| Metadata | One tagged map |
| Frames | Independent blocks of up to 256 frames |
| Judgements | 34 bytes per row |
| Decisions | 6 bytes per row |
| Changes | 29 bytes per row |
| Trailer | 32 raw SHA-256 bytes over all preceding bytes |

[API.md](API.md) defines field order and units.
The trailer detects accidental corruption. It does not authenticate the sender.

For Download Play, the recorder adds a `download_play` map with the catalog song `id` and the 64-character lowercase hexadecimal `revision`.
The map contains no server address, account data, access grants or media.
The recorder hashes the raw bytes of the selected chart and modifier before the game releases the mount.
An absent modifier has an empty name and hash.
An empty file has the SHA-256 digest for zero bytes.

A metadata value starts with a u8 tag.

- 0: f64 number. Boolean values use 0 or 1.
- 1: zero-terminated UTF-8 string.
- 2: u32 item count followed by tagged values.
- 3: u32 field count followed by string keys and tagged values. Keys omit the string tag.

The decoder limits metadata depth to eight and each collection to 4096 items.
It limits strings to 4096 bytes.
The entire header and metadata occupy at most 1048576 bytes.
The file limit is 128 MiB.
The decoder accepts at most one million frames and 200000 judgements.

`replay_serialize` and `replay_deserialize` convert between buffers and recordings.
`replay_save_file` and `replay_load_file` own paths and the optional VSRE envelope.
The existing native extension handles RSA encryption.
If encryption fails, the file adapter returns an error instead of writing plaintext.

## Frame blocks and observations

Each block starts with one keyframe. The keyframe has 49 bytes:
`us:f64 song:f64 judge:f64 rate:f64 offset:f64 slots:u16 lanes:u32 flags:u8 order:u16`.
The two clocks in milliseconds remain independent. The receiver checks `judge == song - rate * offset`.

Each later frame starts with a u8 mask and an unsigned LEB128 interval in microseconds.
The interval uses the shortest encoding and at most six bytes.
The absolute time cannot exceed 86400000000 microseconds.
Two f64 values follow: song time and judgment time.
Bits 0 to 5 select rate, offset, slots, lanes, flags and order.
The encoder writes selected fields in keyframe order with their original types.
Other fields retain their previous values. Bits 6 and 7 must be zero.

Each observation starts with the absolute u32 frame index. Rows retain their original order even within one frame.
The remaining fields are:

- Judgment: `id:u8 note:u32 piece:u32 error:f64 outcome:u8 combo:u32 gauge:f64`.
  The ID holds lane in bits 0–2, type in 3–5 and component in 6–7.
  The outcome holds grade in bits 0–2 and early in bit 3. All other bits are zero.
- Decision: `kind:u8 value:u8`.
- Change: `us:f64 flags:u8 rate:f64 offset:f64`. The receiver compares these values with the frame.

Each file block contains 256 frames except the last block. Each VSS2 packet starts a new block.
The counts specify all boundaries. No padding or extra bytes follow the last row.
