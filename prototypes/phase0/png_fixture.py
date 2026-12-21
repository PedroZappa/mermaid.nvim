#!/usr/bin/env python3
"""Generate deterministic PNG fixtures for the Phase 0 image prototype.

Uses only the Python standard library; no packages are installed.
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path


def chunk(kind: bytes, data: bytes) -> bytes:
    """Build one length/type/data/CRC PNG chunk.

    Args:
        kind: Four-byte PNG chunk identifier, such as b"IHDR".
        data: Raw chunk payload.

    Returns:
        A complete PNG chunk ready to append to the file.
    """
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )


def make_png(width: int, height: int) -> bytes:
    """Create an RGB PNG with four distinct quadrants and a white crosshair."""
    rows = bytearray()
    for y in range(height):
        rows.append(0)  # filter type: none
        for x in range(width):
            mid_x, mid_y = width // 2, height // 2
            is_crosshair = x in (mid_x - 1, mid_x) or y in (mid_y - 1, mid_y)
            if is_crosshair:
                pixel = (245, 245, 245)
            elif x < mid_x and y < mid_y:
                pixel = (210, 45, 45)  # top-left: red
            elif x >= mid_x and y < mid_y:
                pixel = (40, 170, 70)  # top-right: green
            elif x < mid_x:
                pixel = (45, 80, 215)  # bottom-left: blue
            else:
                pixel = (225, 195, 40)  # bottom-right: yellow
            rows.extend(pixel)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(rows), 9))
        + chunk(b"IEND", b"")
    )


def main() -> int:
    """Write both fixture PNGs to the chosen output directory.

    Returns:
        Process exit status; zero on success.
    """
    out_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "fixtures"
    out_dir.mkdir(parents=True, exist_ok=True)

    for name, width, height in (("phase0-48x24.png", 48, 24), ("phase0-8x4.png", 8, 4)):
        path = out_dir / name
        path.write_bytes(make_png(width, height))
        print(f"wrote {path} ({width}x{height}, {path.stat().st_size} bytes)")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
