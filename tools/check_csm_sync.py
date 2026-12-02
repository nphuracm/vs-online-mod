#!/usr/bin/env python3
"""Report drift between the CSM copy bundled in vs-online-mod and upstream.

Upstream defaults to ../vsCSM (the Custom Songs Mod checkout). VSOL keeps
deliberate deltas on top of it (dual-root chart scanning, save/install path
split, null-safety, server score isolation), so a plain diff is expected to be
non-empty. This script classifies each file as identical, drifted, or present
on only one side, so a future sync starts from a concrete list.

Usage: python3 tools/check_csm_sync.py [--upstream PATH] [--diff]
"""
import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.dirname(HERE)
DEFAULT_UPSTREAM = os.path.normpath(os.path.join(MOD, "..", "vsCSM"))

# Upstream files intentionally not vendored, with VSOL's replacement.
NOT_VENDORED = {
    "codes/gml_GlobalScript_chartUnzip.gml": "vs_localcharts/vs_songstore replace it",
    "codes/gml_GlobalScript_load_custom_song_info.gml": "vs_csm.gml reader replaces it",
    "codes/gml_GlobalScript_parse_extra_value.gml": "parse_custom_extra_value (no game shadowing)",
    "codes/gml_GlobalScript_initSetting.gml": "raw/vividstasis_optimization.dll replaces it (see README)",
    "codepatches/mod_info.gml": "VSOL registers itself instead",
    "codepatches/ReloadCustoms/reload_customs_btn.gml": "upstream removed the button in 3.1",
    "codepatches/favorite_not_exist_crash_fix.gml": "folded into vs_csm scan",
}

# Whole upstream dirs deliberately not shipped.
NOT_VENDORED_PREFIXES = {
    "raw/Custom Songs/": "upstream example charts, not shipped",
}


def map_path(rel):
    """Upstream path -> bundled path in vs-online-mod."""
    if rel.startswith("codes/"):
        return rel
    if rel.startswith("codepatches/"):
        return os.path.join("codepatches", "csm", rel[len("codepatches/"):])
    return rel


def walk_files(root, sub):
    out = []
    base = os.path.join(root, sub)
    for dirpath, _dirs, files in os.walk(base):
        for name in files:
            full = os.path.join(dirpath, name)
            out.append(os.path.relpath(full, root).replace(os.sep, "/"))
    return sorted(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--upstream", default=DEFAULT_UPSTREAM)
    ap.add_argument("--diff", action="store_true", help="print unified diffs for drifted files")
    args = ap.parse_args()

    if not os.path.isdir(args.upstream):
        sys.exit("upstream not found: " + args.upstream)
    try:
        commit = subprocess.check_output(
            ["git", "-C", args.upstream, "rev-parse", "--short", "HEAD"], text=True
        ).strip()
    except (OSError, subprocess.CalledProcessError):
        commit = "unknown"
    print("upstream: %s (%s)" % (args.upstream, commit))

    same, drifted, missing = [], [], []
    for sub in ("codes", "codepatches", "fonts", "raw"):
        for rel in walk_files(args.upstream, sub):
            target = map_path(rel)
            up = os.path.join(args.upstream, rel)
            mine = os.path.join(MOD, target)
            if not os.path.exists(mine):
                why = NOT_VENDORED.get(rel)
                if why is None:
                    for prefix, reason in NOT_VENDORED_PREFIXES.items():
                        if rel.startswith(prefix):
                            why = reason
                            break
                missing.append((rel, why))
                continue
            if open(up, "rb").read() == open(mine, "rb").read():
                same.append(rel)
            else:
                drifted.append((rel, target))

    for rel, target in drifted:
        print("DRIFT  %-58s -> %s" % (rel, target))
        if args.diff:
            subprocess.run(
                ["diff", "-u", os.path.join(args.upstream, rel), os.path.join(MOD, target)]
            )
    for rel, why in missing:
        print("ABSENT %-58s %s" % (rel, ("(" + why + ")") if why else "<-- UNEXPECTED"))
    print("\n%d identical, %d drifted, %d absent" % (len(same), len(drifted), len(missing)))
    unexpected = [m for m in missing if m[1] is None]
    # Drift is normal (VSOL carries deliberate deltas); only a vendored file
    # disappearing or an unexplained gap is a failure.
    return 1 if unexpected else 0


if __name__ == "__main__":
    sys.exit(main())
