#!/usr/bin/env python3
"""Report gameplay frame pacing from a plaintext ReplayMod2 VSR6 replay."""

import argparse
from array import array
from bisect import bisect_right
from dataclasses import dataclass, field
import heapq
from io import BytesIO
import hashlib
import math
from pathlib import Path
import statistics
import struct
import sys

HEADER = struct.Struct("<4s4I")
KEY = struct.Struct("<dd30xB2x")  # elapsed microseconds, song ms, flags
PAUSED, UNFOCUSED = 1, 2
MAX_BYTES = 128 << 20


def read_metadata(data):
    stream = BytesIO(data)

    def string():
        start = stream.tell()
        end = data.find(b"\0", start, start + 4097)
        if end < 0:
            raise ValueError("invalid metadata string")
        stream.seek(end + 1)
        return data[start:end].decode("utf-8", errors="replace")

    def value(depth):
        if depth > 8:
            raise ValueError("metadata too deeply nested")
        tag = stream.read(1)
        if tag == b"\0":
            return struct.unpack("<d", stream.read(8))[0]
        if tag == b"\1":
            return string()
        if tag not in (b"\2", b"\3"):
            raise ValueError("unknown metadata tag")
        count, = struct.unpack("<I", stream.read(4))
        if count > 4096:
            raise ValueError("metadata collection too large")
        if tag == b"\2":
            return [value(depth + 1) for _ in range(count)]
        return {string(): value(depth + 1) for _ in range(count)}

    try:
        meta = value(0)
    except struct.error:
        raise ValueError("truncated metadata") from None
    if not isinstance(meta, dict) or not isinstance(meta.get("song", {}), dict):
        raise ValueError("invalid replay metadata")
    return meta, stream.tell()


def read_frames(path):
    with path.open("rb") as source:
        data = source.read(MAX_BYTES + 1)
    if data.startswith(b"VSRE"):
        raise ValueError("encrypted VSRE replay; supply a plaintext VSR6 file")
    if not data.startswith(b"VSR6") or not 53 <= len(data) <= MAX_BYTES:
        raise ValueError("expected a VSR6 replay of at most 128 MiB")

    body = memoryview(data)[:-32]
    digest = hashlib.sha256(body).digest()
    if data[-32:] != digest:
        raise ValueError("replay checksum mismatch")

    _, frames, judgements, decisions, changes = HEADER.unpack_from(body)
    if not (0 < frames <= 1_000_000 and judgements <= 200_000
            and decisions <= 200_000 and changes <= frames):
        raise ValueError("invalid replay section counts")

    end = len(body) - judgements * 34 - decisions * 6 - changes * 29
    if end <= HEADER.size or body[HEADER.size] != 3:
        raise ValueError("invalid replay section layout")
    meta, length = read_metadata(data[HEADER.size:min(end, 1048576)])
    return meta, frame_times(body[HEADER.size + length:end], frames)


def frame_times(data, frames):
    pos = 0
    for i in range(frames):
        if not i % 256:
            if pos + KEY.size > len(data):
                raise ValueError("short keyframe")
            us, song, flags = KEY.unpack_from(data, pos)
            pos += KEY.size
        else:
            if pos + 18 > len(data) or data[pos] > 63:
                raise ValueError("invalid frame")
            mask = data[pos]
            pos += 1
            for shift in range(0, 36, 7):
                b = data[pos]
                pos += 1
                if shift and not b:
                    raise ValueError("noncanonical frame interval")
                us += (b & 127) << shift
                if b < 128:
                    break
            else:
                raise ValueError("oversized frame interval")
            if pos + 16 > len(data):
                raise ValueError("short frame clocks")
            song, = struct.unpack_from("<d", data, pos)
            pos += 16
            for bit, size in enumerate((8, 8, 2, 4, 1, 2)):
                if mask & (1 << bit):
                    if pos + size > len(data):
                        raise ValueError("short frame state")
                    if bit == 4:
                        flags = data[pos]
                    pos += size
        if not 0 <= us <= 86400000000 or not us.is_integer() or not math.isfinite(song) or flags > 15:
            raise ValueError("invalid frame timing")
        yield us, song, flags
    if pos != len(data):
        raise ValueError("trailing frame data")


@dataclass
class Samples:
    starts: array = field(default_factory=lambda: array("d"))
    durations: array = field(default_factory=lambda: array("d"))
    worst: list = field(default_factory=list)

    def add(self, frame, start, dt, song_ms):
        self.starts.append(start)
        self.durations.append(dt)
        item = (dt, -frame, start, song_ms)
        if len(self.worst) < 5:
            heapq.heappush(self.worst, item)
        else:
            heapq.heappushpop(self.worst, item)

    def longest(self):
        for dt, neg_frame, start, song_ms in sorted(self.worst, reverse=True):
            yield -neg_frame, start, dt, song_ms


def percentile(times, p):
    return times[math.ceil(len(times) * p / 100) - 1] / 1000


def save_plot(path, meta, samples, times, stats, exclude):
    try:
        from matplotlib.figure import Figure
    except ImportError:
        raise ValueError("--plot requires Matplotlib (python-matplotlib)") from None

    bg, panel, grid = "#0b1220", "#131f32", "#293952"
    white, muted = "#f1f6ff", "#a3b6d1"
    mint, blue, amber, red = "#50e3bf", "#82adff", "#ffcb77", "#ff827f"
    fig = Figure(figsize=(14, 12), facecolor=bg)
    n, total = len(times), sum(times)
    average, low1, low01, deviation, recorded, skipped, duplicates = stats

    def label(x, y, value, size=10, color=white, bold=False, align="left"):
        fig.text(x, y, value, fontsize=size, color=color, ha=align, va="center",
                 weight="bold" if bold else "normal", parse_math=False)

    def box(x, y, w, h):
        ax = fig.add_axes([x, y, w, h], facecolor=panel)
        ax.set_xticks([])
        ax.set_yticks([])
        ax.spines[:].set_visible(False)
        return ax

    song = meta.get("song", {})
    title = str(song.get("title") or "Untitled replay")
    title = " ".join(title.split())
    label(.04, .969, "VS ONLINE    /    REPLAYMOD2     +     FRAME PACING", 11, mint, True)
    label(.96, .969, f"{recorded:,} frames    /    {n:,} samples    /    {total / 1e6:.2f} s analyzed",
          11, muted, align="right")
    label(.04, .925, title if len(title) <= 45 else title[:44] + "…", 19, white, True)
    difficulty = str(song.get("difficulty", ""))[:16]
    label(.96, .925, f"{difficulty}    /    VSR6", 11, muted, align="right")

    cards = [
        ("AVERAGE FPS", average, mint), ("1% LOW", low1, white),
        ("0.1% LOW", low01, white), ("P99  /  ms", percentile(times, 99), amber),
        ("WORST  /  ms", times[-1] / 1000, red),
    ]
    for i, (name, value, color) in enumerate(cards):
        x = .04 + i * .186
        box(x, .814, .176, .077)
        label(x + .014, .87, name, 10, muted, True)
        label(x + .014, .837, f"{value:,.2f}", 20, color, True)

    # Whole intervals belong to their start window; gaps have no points.
    windows = {}
    for start, dt in zip(samples.starts, samples.durations):
        bucket = int(start * 2)
        count, elapsed = windows.get(bucket, (0, 0))
        windows[bucket] = count + 1, elapsed + dt

    def timeline(y, name, detail):
        label(.04, y + .15, name, 12, white, True)
        label(.96, y + .15, detail, 10, muted, align="right")
        ax = fig.add_axes([.09, y, .87, .125], facecolor=panel)
        ax.spines[:].set_visible(False)
        ax.tick_params(colors=muted, labelsize=9, length=0, pad=6)
        ax.set_axisbelow(True)
        ax.grid(color=grid, linewidth=.6)
        end = max(samples.starts[-1] + samples.durations[-1] / 1e6, (max(windows) + 1) / 2)
        ax.set_xlim(0, end * 1.005)
        return ax

    fps = timeline(.622, "FPS   /   0.5 s windows",
                   f"Median {1e6 / statistics.median(times):.1f} FPS    ·    Dashed line: overall average")
    fps.scatter([(i + .5) / 2 for i in windows],
                [count * 1e6 / elapsed for count, elapsed in windows.values()],
                s=12, color=mint, linewidths=0)
    fps.axhline(average, color=mint, linestyle="--", linewidth=.9, alpha=.6)
    fps.set_ylim(bottom=0)

    pacing = timeline(.422, "Frame time   /   ms",
                      f"Mean {total / n / 1000:.3f} ms    ·    Standard deviation {deviation:.3f} ms")
    pacing.scatter(samples.starts, [dt / 1000 for dt in samples.durations],
                   s=5, color=blue, alpha=.6, linewidths=0)
    for _, start, dt, _ in samples.longest():
        pacing.scatter(start, dt / 1000, s=22, color=red, linewidths=0)
    if times[-1] > 8 * statistics.median(times):
        pacing.set_yscale("log")
        pacing.set_ylabel("log scale", color=muted, labelpad=2)
    else:
        pacing.set_ylim(bottom=0)
    label(.09, .382, "Elapsed replay time (s)", 10, muted)
    label(.96, .382, "Red points: five longest intervals", 10, red, align="right")

    label(.04, .342, "Frame time distribution", 12, white, True)
    label(.48, .342, "Intervals  /  elapsed time", 10, muted, align="right")
    dist = fig.add_axes([.12, .152, .36, .162], facecolor=panel)
    limits = [1000 / hz for hz in (240, 144, 120, 60, 30)] + [50, 100]
    edges = [0] + [bisect_right(times, ms * 1000) for ms in limits] + [n]
    bands = list(zip(edges, edges[1:]))
    for i, (a, b) in enumerate(bands):
        for offset, share, color in [(-.18, (b - a) / n, mint),
                                     (.18, sum(times[a:b]) / total, amber)]:
            dist.barh(i + offset, share * 100, height=.3, color=color)
    dist.set_yticks(range(8), ["≤4.17", "4.17–6.94", "6.94–8.33", "8.33–16.67",
                               "16.67–33.33", "33.33–50", "50–100", ">100 ms"])
    dist.set_xticks(range(0, 101, 20), [f"{i}%" for i in range(0, 101, 20)])
    dist.set_xlim(0, 100)
    dist.invert_yaxis()
    dist.tick_params(colors=muted, labelsize=9, length=0, pad=5)
    dist.spines[:].set_visible(False)
    dist.set_axisbelow(True)
    dist.grid(axis="x", color=grid)
    label(.12, .114, "■  Share of intervals", 10, mint)
    label(.30, .114, "■  Share of time", 10, amber)

    label(.524, .342, "Longest intervals", 12, white, True)
    label(.96, .342, "Start frame, zero-based", 10, muted, align="right")
    box(.524, .152, .436, .162)
    cols = (.61, .72, .829, .942)
    for x, name in zip(cols, ("FRAME", "REPLAY (s)", "SONG (s)", "TIME (ms)")):
        label(x, .294, name, 9, muted, True, "right")
    for row, (frame, start, dt, song_ms) in enumerate(samples.longest()):
        for x, value in zip(cols, (f"{frame:,}", f"{start:.3f}", f"{song_ms / 1000:.3f}", f"{dt / 1000:.3f}")):
            label(x, .268 - row * .025, value, 11, red if x == cols[-1] else white, align="right")
    label(.524, .114, "    ·    ".join(f"P{p}  {percentile(times, p):.2f} ms" for p in (50, 95, 99.9)), 10, blue)

    box(.04, .025, .92, .063)
    filters = [name for bit, name in [(PAUSED, "paused"), (UNFOCUSED, "unfocused")] if exclude & bit]
    label(.055, .066, f"Excluded: {', '.join(filters) or 'no flag filters'}    /    "
          f"{skipped:,} filtered intervals    /    {duplicates:,} duplicate timestamps", 10, muted)
    label(.055, .043, "Intervals over budget:    " + "     /     ".join(
        f"{ms:.2f} ms: {n - bisect_right(times, ms * 1000):,}"
        for ms in (1000 / 60, 1000 / 30, 50, 100)), 10, amber)
    label(.945, .043, "FPS lows use mean tail duration", 10, muted, align="right")
    with path.open("xb") as output:
        fig.savefig(output, format="png", dpi=150)
    print(f"Report: {path}")


def report(meta, frames, exclude, plot):
    samples = Samples()
    times = []
    skipped = duplicates = 0
    worst = 0
    previous = None
    for index, (us, song_ms, flags) in enumerate(frames):
        if not math.isfinite(us) or us < 0 or (previous is not None and us < previous):
            raise ValueError(f"invalid elapsed time at frame {index}")
        if previous is not None:
            # Never bridge a pause or focus change by joining nonadjacent frames.
            if (flags | previous_flags) & exclude:
                skipped += 1
            elif us == previous:
                duplicates += 1
            else:
                dt = us - previous
                times.append(dt)
                if plot:
                    samples.add(index - 1, previous / 1e6, dt, previous_song)
                if dt > worst:
                    worst = dt
                    worst_index = index
                    worst_start = previous
        previous, previous_flags, previous_song = us, flags, song_ms

    if not times:
        raise ValueError("need at least two adjacent included frames with distinct timestamps")

    times.sort()
    n = len(times)
    total = sum(times)

    def low(divisor):
        count = math.ceil(n / divisor)
        return count * 1e6 / sum(times[-count:])

    deviation = statistics.pstdev(times) / 1000

    print(f"Frames: {index + 1:,} recorded | {n:,} intervals used ({total / 1e6:.3f} s)")
    print(f"Skipped intervals: {skipped:,} filtered, {duplicates:,} duplicate timestamps")
    print(f"FPS: average {n * 1e6 / total:.2f} | median {1e6 / statistics.median(times):.2f}"
          f" | min {1e6 / worst:.2f} | max {1e6 / times[0]:.2f}")
    print(f"FPS lows: 1% {low(100):.2f} | 0.1% {low(1000):.2f}")
    print(f"Frame time (ms): mean {total / n / 1000:.3f} | stddev {deviation:.3f}")
    print("Frame time (ms): " + " | ".join(
        f"p{p} {percentile(times, p):.3f}" for p in (50, 90, 95, 99, 99.9)))
    print(f"Worst interval: {worst / 1000:.3f} ms at {worst_start / 1e6:.6f} s"
          f" (frames {worst_index - 1} -> {worst_index}, zero-based)")
    for ms in (1000 / 60, 1000 / 30, 50, 100):
        count = sum(dt > ms * 1000 for dt in times)
        print(f"Over {ms:6.2f} ms: {count:7,} ({count / n:.2%})")
    if plot:
        stats = (n * 1e6 / total, low(100), low(1000), deviation, index + 1, skipped, duplicates)
        save_plot(plot, meta, samples, times, stats, exclude)


def main():
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog="Uses the recorder's monotonic clock, not song time. By default, "
               "both endpoints must be focused and unpaused. FPS lows use the mean "
               "duration of the slowest fraction of intervals, rounded up in count.",
    )
    parser.add_argument("replay", type=Path, help="path to a .vsr file")
    parser.add_argument("--include-paused", action="store_true", help="keep paused frames")
    parser.add_argument("--include-unfocused", action="store_true", help="keep unfocused frames")
    parser.add_argument("--plot", type=Path, metavar="FILE.png",
                        help="save a detailed frame pacing report to a new PNG (requires Matplotlib)")
    args = parser.parse_args()
    exclude = (0 if args.include_paused else PAUSED) | (0 if args.include_unfocused else UNFOCUSED)
    try:
        report(*read_frames(args.replay), exclude, args.plot)
    except (OSError, ValueError) as error:
        sys.exit(f"{args.replay}: {error}")


if __name__ == "__main__":
    main()
