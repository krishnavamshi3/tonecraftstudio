#!/usr/bin/env python3
"""Smoke-test the Cloud Run render service locally.

Builds a sample AssemblySpec wire payload from a couple of short clips + an audio
track, POSTs it to a running render container, and saves the returned MP4. The
wire JSON is hand-built here (stdlib only) and deliberately mirrors
``tonecraft/infrastructure/media/assembly_wire.py`` (WIRE_VERSION 1) so this
doubles as an independent contract check.

Usage::

    python3 smoke_render.py \
        --url http://localhost:8080 \
        --audio song.m4a \
        --clip clip_a.mp4:8 --clip clip_b.mp4:6 \
        --out master.mp4

Each ``--clip path:seconds`` is a timeline segment; ``--still`` marks a clip as a
held image instead of a looped video.
"""

from __future__ import annotations

import argparse
import base64
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

WIRE_VERSION = 1


def _media(path: Path, mime: str) -> dict[str, object]:
    return {
        "mimeType": mime,
        "dataB64": base64.b64encode(path.read_bytes()).decode("ascii"),
    }


def _guess_mime(path: Path, *, still: bool) -> str:
    if still:
        return "image/png" if path.suffix == ".png" else "image/jpeg"
    return "video/mp4"


def build_payload(args: argparse.Namespace) -> dict[str, object]:
    segments: list[dict[str, object]] = []
    audio_cursor = 0
    for index, raw in enumerate(args.clip, start=1):
        path_str, _, dur_str = raw.partition(":")
        duration = int(dur_str) if dur_str else 8
        path = Path(path_str)
        still = path_str in args.still
        segments.append(
            {
                "index": index,
                "isStill": still,
                "durationSec": duration,
                "audioStartSec": audio_cursor,
                "media": _media(path, _guess_mime(path, still=still)),
            }
        )
        audio_cursor += duration
    return {
        "wireVersion": WIRE_VERSION,
        "targetWidth": args.width,
        "targetHeight": args.height,
        "fps": args.fps,
        "srt": None,
        "subtitleFontSize": 22,
        "subtitleMarginV": 42,
        "audio": _media(Path(args.audio), "audio/mp4"),
        "segments": segments,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default="http://localhost:8080")
    parser.add_argument("--audio", required=True)
    parser.add_argument(
        "--clip", action="append", required=True, metavar="PATH[:SECONDS]"
    )
    parser.add_argument("--still", action="append", default=[], metavar="PATH")
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--fps", type=int, default=24)
    parser.add_argument("--out", default="master.mp4")
    args = parser.parse_args()

    payload = build_payload(args)
    body = json.dumps(payload).encode("utf-8")
    endpoint = args.url.rstrip("/") + "/assemble"
    print(f"POST {endpoint}  ({len(body)} bytes, {len(payload['segments'])} segments)")

    request = urllib.request.Request(  # noqa: S310 - local smoke URL
        endpoint,
        data=body,
        headers={"Content-Type": "application/json", "Accept": "video/mp4"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=600) as resp:  # noqa: S310
            data = resp.read()
            content_type = resp.headers.get_content_type()
    except urllib.error.HTTPError as exc:
        print(f"ERROR HTTP {exc.code}: {exc.read().decode('utf-8', 'replace')}")
        return 1

    if content_type != "video/mp4":
        print(f"ERROR unexpected content-type {content_type}: {data[:200]!r}")
        return 1

    Path(args.out).write_bytes(data)
    print(f"OK wrote {args.out} ({len(data)} bytes, {content_type})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
