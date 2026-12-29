#!/usr/bin/env python3
"""Report results, hit timing, settings and frame pacing from a plaintext ReplayMod2 VSR6 replay."""

import argparse
from array import array
from bisect import bisect_right
from collections import Counter
from dataclasses import dataclass, field
import heapq
from io import BytesIO
import hashlib
import json
import math
from pathlib import Path
import statistics
import struct
import sys

HEADER = struct.Struct("<4s4I")
KEY = struct.Struct("<dd30xB2x")  # elapsed microseconds, song ms, flags
HIT = struct.Struct("<IBIIdBId")
DECISION = struct.Struct("<IBB")
CHANGE = struct.Struct("<IdBdd")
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
            number, = struct.unpack("<d", stream.read(8))
            if not math.isfinite(number):
                raise ValueError("nonfinite metadata")
            return int(number) if number.is_integer() else number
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

    end = len(body) - judgements * HIT.size - decisions * DECISION.size - changes * CHANGE.size
    if end <= HEADER.size or body[HEADER.size] != 3:
        raise ValueError("invalid replay section layout")
    meta, length = read_metadata(data[HEADER.size:min(end, 1048576)])
    for key in ("result", "environment", "final_environment", "settings"):
        if not isinstance(meta.get(key, {}), dict):
            raise ValueError(f"invalid {key} metadata")
    cursor = end

    def rows(layout, count):
        nonlocal cursor
        start = cursor
        cursor += layout.size * count
        return layout.iter_unpack(body[start:cursor])

    observations = Observations()
    for frame, identity, _, _, error, outcome, combo, hp in rows(HIT, judgements):
        lane, kind, part = identity & 7, (identity >> 3) & 7, identity >> 6
        grade = outcome & 7
        if (frame >= frames or lane > 6 or part > 2 or grade > 4 or outcome > 15
                or not math.isfinite(error) or not math.isfinite(hp)):
            raise ValueError("invalid judgement")
        observations.grades[grade] += 1
        observations.parts[part] += 1
        if outcome & 8:
            observations.early[grade] += 1
        # Match replay_results in replay_play.gml. Automatic ticks and ends
        # have clock errors too, but those do not measure player timing.
        if part == 0 and kind in (0, 7) and grade != 4:
            observations.offsets.append(error)
            observations.lanes[lane].append(error)
    for frame, kind, value in rows(DECISION, decisions):
        if frame >= frames:
            raise ValueError("invalid decision frame")
        observations.decisions[kind, value] += 1
    for frame, us, flags, rate, offset in rows(CHANGE, changes):
        if frame >= frames or flags > 15 or not all(map(math.isfinite, (us, rate, offset))):
            raise ValueError("invalid state change")
        observations.changes += 1
        observations.rates.add(rate)
        observations.offsets_ms.add(offset)
    observations.offsets.sort()
    return meta, frame_times(body[HEADER.size + length:end], frames), observations


@dataclass
class Observations:
    grades: Counter = field(default_factory=Counter)
    early: Counter = field(default_factory=Counter)
    parts: Counter = field(default_factory=Counter)
    offsets: list = field(default_factory=list)
    lanes: list = field(default_factory=lambda: [[] for _ in range(7)])
    decisions: Counter = field(default_factory=Counter)
    changes: int = 0
    rates: set = field(default_factory=set)
    offsets_ms: set = field(default_factory=set)


def result_summary(result):
    # Stock grade_shit.gml, including replay_results_create's E floor.
    fields = []
    score = result.get("acc_score")
    if isinstance(score, (int, float)):
        thresholds = (600000, 800000, 850000, 900000, 950000, 980000, 990000,
                      1000000, 1004000, 1008000, 1009000, 1010000)
        grades = "E D C B A AA S S+ SS SS+ V V+ VS".split()
        fields.append(f"Score {score:,}  ({grades[bisect_right(thresholds, score)]})")
    ex, maximum = result.get("ex_score"), result.get("max_ex_score")
    if isinstance(ex, (int, float)):
        line = f"EXScore {ex:,}"
        if isinstance(maximum, (int, float)) and maximum > 0:
            ratio = ex / maximum
            grade = ("N/A", "OKAY", "GOOD", "BRONZE", "SILVER", "GOLD", "PLAT", "MAX")[
                bisect_right((.8, .9, .93, .96, .98, .99, 1), ratio)]
            line += f" / {maximum:,}  ({ratio:.2%} {grade})"
        fields.append(line)
    if "max_combo" in result:
        fields.append(f"Max combo {json.dumps(result['max_combo'])}")
    return "   |   ".join(fields) or "Score unavailable"


HIT_LIMITS = (-100, -70, -50, -35, -20, -10, -5, 0, 5, 10, 20, 35, 50, 70, 100)
JUDGEMENTS = ("ACRITICAL", "CRITICAL", "GREAT", "GOOD", "FAILED")


def hit_bins(offsets):
    edges = [0] + [bisect_right(offsets, limit) for limit in HIT_LIMITS] + [len(offsets)]
    return [b - a for a, b in zip(edges, edges[1:])]


class Report:
    """Keep the terminal and PNG sections in the same order."""

    def __init__(self):
        self.sections = {}

    def section(self, title):
        print("\n" + title)
        self.lines = self.sections.setdefault(title, [])

    def line(self, text):
        print(text)
        self.lines.append(text.strip())


def print_details(meta, obs, report):
    def show(name, value):
        if isinstance(value, dict) and value:
            for key, item in sorted(value.items()):
                show(f"{name}.{json.dumps(key, ensure_ascii=False)[1:-1]}", item)
        else:
            report.line(f"{name}: {json.dumps(value, ensure_ascii=False, sort_keys=True)}")

    report.section("Replay identity")
    report.line("Replay: VSR6 | SHA-256 checksum verified")
    for key in ("core", "game", "ruleset", "created_ticks", "player", "song", "mapping", "download_play"):
        if key in meta:
            show(key, meta[key])
    result = meta.get("result", {})
    report.section("Play results (recorded totals, inferred grades)")
    report.line(result_summary(result))
    for keys in (("reason", "completed", "terminal_frame"),
                 ("acrit", "crit", "great", "good", "miss"),
                 ("early", "late", "combo", "gauge", "health_ratio")):
        fields = [f"{key.replace('_', ' ')} {json.dumps(result[key], ensure_ascii=False)}"
                  for key in keys if key in result]
        if fields:
            report.line("  " + " | ".join(fields))
    report.section("Judgement ledger")
    report.line(f"Ledger: {sum(obs.grades.values()):,} judgements | {obs.parts[0]} heads | "
          f"{obs.parts[1]} ticks | {obs.parts[2]} endings")
    for i, name in enumerate(JUDGEMENTS):
        total, early = obs.grades[i], obs.early[i]
        split = f"   early {early:,} / late {total - early:,}" if 1 <= i <= 3 else ""
        report.line(f"  {name:10} {total:7,}{split}")

    hits = obs.offsets
    report.section("Hit timing (ms)")
    report.line(f"Hits: {len(hits):,} successful tap and bumper heads | negative early, positive late")
    if hits:
        early = sum(t < 0 for t in hits)
        exact = hits.count(0)
        report.line(f"Early {early:,} | exact {exact:,} | late {len(hits)-early-exact:,}")
        report.line(f"Mean {statistics.fmean(hits):+.2f} | median {statistics.median(hits):+.2f} | "
              f"stddev {statistics.pstdev(hits):.2f} | min {hits[0]:+.2f} | max {hits[-1]:+.2f}")
        bins = hit_bins(hits)
        print("Bin end   Hits   Share")
        for limit, count in zip([*HIT_LIMITS, None], bins):
            label = f"≤ {limit}" if limit is not None else f"> {HIT_LIMITS[-1]}"
            print(f"{label:>7} {count:6,} {count/len(hits):7.2%}  " + "#" * round(32 * count / max(bins)))
        for lane, values in enumerate(obs.lanes):
            if values:
                report.line(f"Lane {lane}: {len(values):,} hits | mean {statistics.fmean(values):+.2f} ms")

    report.section("Recorded settings")
    for key, val in meta.get("settings", {}).items():
        show(json.dumps(key, ensure_ascii=False)[1:-1], val)
    report.section("Player options  /  start → end when changed")
    initial = meta.get("environment", {})
    final = meta.get("final_environment", {})
    for key in sorted(initial.keys() | final.keys()):
        line = json.dumps(initial[key], ensure_ascii=False) if key in initial else "(unrecorded)"
        if key in final and final[key] != initial.get(key):
            line += " -> " + json.dumps(final[key], ensure_ascii=False)
        report.line(f"  {json.dumps(key, ensure_ascii=False)}: {line}")
    report.section("State changes and decisions")
    report.line(f"State changes: {obs.changes:,} | decisions: {sum(obs.decisions.values()):,}")
    if obs.changes:
        report.line(f"Change rows: rate {min(obs.rates):g}–{max(obs.rates):g} | "
              f"offset {min(obs.offsets_ms):g}–{max(obs.offsets_ms):g} ms")
    for (kind, value), count in sorted(obs.decisions.items()):
        name = "Gauge roll" if kind == 10 else f"Decision {kind}"
        report.line(f"  {name} {value}: {count:,}")
    report.section("Content fingerprints")
    for key in ("chart_fingerprint", "sha256", "resources"):
        if key in meta:
            show(key, meta[key])
    report.section("Frame pacing")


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


def detail_rows(details):
    """Fit short fields in pairs and keep long values on full-width lines."""
    rows = []
    for title, lines in details.sections.items():
        if not lines:
            continue
        if rows:
            rows.append((None, []))
        rows.append((title, []))
        pending = None
        for line in lines:
            # Allow two monospace cells for wide glyphs in fallback fonts.
            width = sum(1 if char.isascii() else 2 for char in line)
            if width <= 65:
                if pending is None:
                    pending = [line]
                    rows.append((None, pending))
                else:
                    pending.append(line)
                    pending = None
                continue
            pending = None
            start = used = 0
            for i, char in enumerate(line):
                size = 1 if char.isascii() else 2
                if used + size > 134:
                    rows.append((None, [line[start:i]]))
                    start, used = i, 0
                used += size
            rows.append((None, [line[start:]]))
    return rows


bg, panel, grid = "#0b1220", "#131f32", "#293952"
white, muted = "#f1f6ff", "#a3b6d1"
mint, blue, amber, red = "#50e3bf", "#82adff", "#ffcb77", "#ff827f"


def draw_pacing(fig, meta, samples, times, stats, exclude, fallback):
    fig.set_facecolor(bg)
    n, total = len(times), sum(times)
    average, low1, low01, deviation, recorded, skipped, duplicates = stats

    def label(x, y, value, size=10, color=white, bold=False, align="left"):
        fonts = ["DejaVu Sans"]
        if not value.isascii():
            fonts.extend(fallback)
            bold = False
        fig.text(x, y, value, fontsize=size, color=color, ha=align, va="center",
                 weight="bold" if bold else "normal", family=fonts, parse_math=False)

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


def save_plot(path, meta, obs, samples, times, stats, exclude, details):
    try:
        from matplotlib.figure import Figure
        from matplotlib.font_manager import fontManager
    except ImportError:
        raise ValueError("--plot requires Matplotlib (python-matplotlib)") from None

    available = {font.name for font in fontManager.ttflist}
    fallback = [name for name in ("Noto Sans CJK JP", "Noto Sans CJK SC", "Noto Sans JP",
                                   "Fusion Pixel 10px zh REGULAR") if name in available]
    rows = detail_rows(details)
    height = .3 + len(rows) * .24
    # Bound the raster allocation for untrusted metadata.
    if height > 100:
        raise ValueError("Too many detail rows for a single PNG")
    heights = [12, 4, height] if times else [4, height]
    root = Figure(figsize=(14, sum(heights)), facecolor=bg)
    panels = root.subfigures(len(heights), 1, height_ratios=heights, hspace=0)
    results, appendix = panels[-2:]
    appendix.set_facecolor(bg)
    for i, (heading, cells) in enumerate(rows):
        y = 1 - (.18 + i * .24) / height
        if heading:
            appendix.text(.04, y, heading, fontsize=12, weight="bold", color=mint, va="center")
            continue
        for x, cell in zip((.055, .52), cells):
            appendix.text(x, y, cell, fontsize=10, color=white if i % 2 else muted,
                          family=["DejaVu Sans Mono", *fallback], va="center", parse_math=False)
    results.set_facecolor(bg)
    if times:
        draw_pacing(panels[0], meta, samples, times, stats, exclude, fallback)
    result = meta.get("result", {})
    results.text(.04, .91, result_summary(result)[:105], color=white, fontsize=14,
                 weight="bold", parse_math=False)
    results.text(.04, .82, "Ledger    /    " + "     ·     ".join(
        f"{name} {obs.grades[i]:,}" for i, name in enumerate(JUDGEMENTS)), color=muted)
    hits = obs.offsets
    results.text(.04, .70, f"Hit timing    /    {len(hits):,} tap and bumper hits", color=white,
                 fontsize=12, weight="bold")
    if hits:
        results.text(.96, .70, f"Mean {statistics.fmean(hits):+.2f} ms    ·    "
                     f"Median {statistics.median(hits):+.2f} ms    ·    "
                     f"Standard deviation {statistics.pstdev(hits):.2f} ms", color=muted, ha="right")
        hist = results.add_axes([.09, .18, .87, .46], facecolor=panel)
        bins = hit_bins(hits)
        hist.bar(range(len(bins)), bins, color=[blue if x <= 0 else amber for x in (*HIT_LIMITS, math.inf)])
        hist.set_ylim(0, max(bins) * 1.38)
        hist.set_xlim(-.6, len(bins) - .4)
        for i, count in enumerate(bins):
            hist.annotate(f"{count:,}\n{count / len(hits):.2%}", (i, count),
                          xytext=(0, 3), textcoords="offset points", ha="center",
                          fontsize=8, color=white)
        hist.set_xticks(range(len(bins)), [f"≤{x}" for x in HIT_LIMITS] + [">100"])
        hist.tick_params(colors=muted, length=0, pad=6)
        hist.spines[:].set_visible(False)
        hist.set_ylabel("Hits", color=muted)
        hist.set_xlabel("Bin upper bound (ms)    /    negative early, positive late", color=muted)
    with path.open("xb") as output:
        root.savefig(output, format="png", dpi=150)
    print(f"Report: {path}")


def report(meta, frames, obs, exclude, plot):
    samples = Samples()
    times = []
    skipped = duplicates = 0
    flag_counts = Counter()
    worst = 0
    previous = None
    for index, (us, song_ms, flags) in enumerate(frames):
        if flags:
            flag_counts[flags] += 1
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

    details = Report()
    print_details(meta, obs, details)
    details.line("Flagged frames: " + " | ".join(
        f"{name} {sum(n for flags, n in flag_counts.items() if flags & bit):,}"
        for bit, name in ((1, "paused"), (2, "unfocused"), (4, "zero delta"), (8, "gauge failure"))))
    if not times:
        message = "FPS unavailable: need two adjacent included frames with distinct timestamps"
        details.line(message)
        if plot:
            save_plot(plot, meta, obs, samples, times, None, exclude, details)
        return

    times.sort()
    n = len(times)
    total = sum(times)

    def low(divisor):
        count = math.ceil(n / divisor)
        return count * 1e6 / sum(times[-count:])

    deviation = statistics.pstdev(times) / 1000

    details.line(f"Frames: {index + 1:,} recorded | {n:,} intervals used ({total / 1e6:.3f} s)")
    details.line(f"Skipped intervals: {skipped:,} filtered, {duplicates:,} duplicate timestamps")
    details.line(f"FPS: average {n * 1e6 / total:.2f} | median {1e6 / statistics.median(times):.2f}"
          f" | min {1e6 / worst:.2f} | max {1e6 / times[0]:.2f}")
    details.line(f"FPS lows: 1% {low(100):.2f} | 0.1% {low(1000):.2f}")
    details.line(f"Frame time (ms): mean {total / n / 1000:.3f} | stddev {deviation:.3f}")
    details.line("Frame time (ms): " + " | ".join(
        f"p{p} {percentile(times, p):.3f}" for p in (50, 90, 95, 99, 99.9)))
    details.line(f"Worst interval: {worst / 1000:.3f} ms at {worst_start / 1e6:.6f} s"
          f" (frames {worst_index - 1} -> {worst_index}, zero-based)")
    for ms in (1000 / 60, 1000 / 30, 50, 100):
        count = sum(dt > ms * 1000 for dt in times)
        details.line(f"Over {ms:6.2f} ms: {count:7,} ({count / n:.2%})")
    if plot:
        stats = (n * 1e6 / total, low(100), low(1000), deviation, index + 1, skipped, duplicates)
        save_plot(plot, meta, obs, samples, times, stats, exclude, details)


def main():
    parser = argparse.ArgumentParser(
        description=__doc__,
        epilog="FPS filters affect frame pacing only. Uses the recorder's monotonic clock, not song time. By default, "
               "both endpoints must be focused and unpaused. FPS lows use the mean "
               "duration of the slowest fraction of intervals, rounded up in count.",
    )
    parser.add_argument("replay", type=Path, help="path to a .vsr file")
    parser.add_argument("--include-paused", action="store_true", help="keep paused frames")
    parser.add_argument("--include-unfocused", action="store_true", help="keep unfocused frames")
    parser.add_argument("--plot", type=Path, metavar="FILE.png",
                        help="save the full replay report to a new PNG (requires Matplotlib)")
    args = parser.parse_args()
    exclude = (0 if args.include_paused else PAUSED) | (0 if args.include_unfocused else UNFOCUSED)
    try:
        report(*read_frames(args.replay), exclude, args.plot)
    except (OSError, ValueError) as error:
        sys.exit(f"{args.replay}: {error}")


if __name__ == "__main__":
    main()
