"""Checksums.

Two kinds are used:

* the **full checksum** (SHA-256) of every byte, computed while a file is copied
  and again from the copy on the destination drive. It is what "verified" means.
* the **quick fingerprint**: the size plus three samples (start, middle, end).
  It costs a fraction of a second per file and is what recognises a file the
  ledger has already seen, whatever its name.
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path
from typing import BinaryIO, Callable

ALGO = "sha256"
CHUNK = 4 * 1024 * 1024
SAMPLE = 64 * 1024
FP_VERSION = "q1"

Opener = Callable[[Path], BinaryIO]


def _read_exact(f: BinaryIO, n: int) -> bytes:
    parts: list[bytes] = []
    left = n
    while left > 0:
        buf = f.read(left)
        if not buf:
            break
        parts.append(buf)
        left -= len(buf)
    return b"".join(parts)


def quick_fingerprint(path: Path, size: int | None = None, opener: Opener | None = None) -> str:
    """Size + start + middle + end, hashed. Small files are hashed whole."""
    if size is None:
        size = os.stat(path).st_size
    h = hashlib.sha256()
    h.update(size.to_bytes(8, "big"))
    f = opener(path) if opener else open(path, "rb", buffering=0)
    try:
        if size <= 3 * SAMPLE:
            h.update(_read_exact(f, size))
        else:
            for offset in (0, (size - SAMPLE) // 2, size - SAMPLE):
                f.seek(offset)
                h.update(_read_exact(f, SAMPLE))
    finally:
        f.close()
    return f"{FP_VERSION}:{h.hexdigest()[:40]}"


def hash_file(path: Path, opener: Opener | None = None, algo: str = ALGO, chunk: int = CHUNK,
              progress: Callable[[int], None] | None = None,
              cancel: Callable[[], bool] | None = None) -> tuple[str, int]:
    """Full checksum of a file. Returns (hex digest, bytes read)."""
    from .errors import Cancelled

    h = hashlib.new(algo)
    total = 0
    f = opener(path) if opener else open(path, "rb", buffering=0)
    try:
        while True:
            if cancel and cancel():
                raise Cancelled("stopped")
            buf = f.read(chunk)
            if not buf:
                break
            h.update(buf)
            total += len(buf)
            if progress:
                progress(len(buf))
    finally:
        f.close()
    return h.hexdigest(), total
