#!/usr/bin/env python3
"""Detect the user's screen, so the generators fit this machine instead of a fixed 1080p.

    detect()  -> (width, height, scale): the largest enabled output, in physical pixels, and
                 its Plasma scale factor. Override with AETHER_SCREEN=2560x1440[@2];
                 falls back to 1920x1080 at scale 1 when nothing can be read (CI, no session).
    grain_scale() -> how much bigger than a 1080p screen's one-pixel grain the texture must be
                 so a grain cell looks the same size to the eye (never below 1).
"""
import json
import os
import re
import subprocess

FALLBACK = (1920, 1080, 1.0)


def _from_env():
    m = re.fullmatch(r"(\d+)x(\d+)(?:@([\d.]+))?", os.environ.get("AETHER_SCREEN", "").strip())
    return (int(m[1]), int(m[2]), float(m[3] or 1)) if m else None


def _from_kscreen():
    out = subprocess.run(["kscreen-doctor", "-j"], capture_output=True, text=True, timeout=10).stdout
    best = None
    for o in json.loads(out).get("outputs", []):
        if not o.get("enabled"):
            continue
        for m in o.get("modes", []):
            if m.get("id") == o.get("currentModeId"):
                s = m["size"]
                cand = (s["width"], s["height"], float(o.get("scale") or 1))
                if best is None or cand[0] * cand[1] > best[0] * best[1]:
                    best = cand
    return best


def detect():
    for probe in (_from_env, _from_kscreen):
        try:
            got = probe()
        except Exception:
            got = None
        if got:
            return got
    return FALLBACK


def grain_scale() -> float:
    """Logical height / 1080: the QML grain is drawn in logical pixels, so a HiDPI screen at
    scale 2 already doubles it; only a high resolution at scale 1 needs a bigger texture."""
    _, h, s = detect()
    return min(3.0, max(1.0, h / s / 1080))


if __name__ == "__main__":
    w, h, s = detect()
    print(f"{w}x{h}@{s:g} grain x{grain_scale():.2f}")
