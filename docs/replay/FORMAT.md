# VSR4 file adapter

The codec uses little-endian numbers and byte alignment.
It accepts only VSR4. The file extension remains `.vsr`.
VSR4 carries Core 2 and Core 3 metadata. Core 3 stores the gauge descriptor in `settings.gauge`.
The existing u16 phase field also holds phase 4 for HEXIMA.

| Section | Encoding |
| --- | --- |
| Signature | Four ASCII bytes: VSR4 |
| Counts | Four u32 values: frames, judgements, decisions, changes |
| Metadata | One tagged map |
| Frames | 49 bytes each: five f64 values, u16, u32, u8, u16 |
| Judgements | Eleven f64 values per row |
| Decisions | Three f64 values per row |
| Changes | Five f64 values per row |
| Trailer | SHA-1 of all preceding bytes as 40 hexadecimal characters and a zero terminator |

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

The decoder limits metadata depth to eight and each collection to 256 items.
It limits strings to 4096 bytes.
The entire header and metadata occupy at most 65536 bytes.
The file limit is 128 MiB.
The decoder accepts at most one million frames and 200000 judgements.

`replay_serialize` and `replay_deserialize` convert between buffers and recordings.
`replay_save_file` and `replay_load_file` own paths and the optional VSRE envelope.
The existing native extension handles RSA encryption.
If encryption fails, the file adapter returns an error instead of writing plaintext.
