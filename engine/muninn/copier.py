"""Copy one file so that it is either fully there and checked, or not there at all.

The order never changes:

1. write under a temporary hidden name, next to the final place;
2. push the bytes to the drive;
3. read the copy back **from the destination** and compare its checksum with the
   checksum of what was read from the source;
4. only then give it its final name, without ever replacing an existing file.

If anything fails before step 4 the final name does not exist, so a half copy
can never be mistaken for a photo.
"""

from __future__ import annotations

import errno
import hashlib
import os
from dataclasses import dataclass
from pathlib import Path
from typing import BinaryIO, Callable

from .errors import Cancelled, DestinationExists, SourceChanged, VerifyError
from .hashing import ALGO, CHUNK, hash_file
from .platform import PlatformAdapter

TEMP_PREFIX = ".muninn-"
TEMP_SUFFIX = ".partial"

Progress = Callable[[str, int], None]      # (phase, bytes) with phase "copy" or "check"
Hook = Callable[[str, Path], None]         # (stage, path), used by tests to break things


@dataclass
class CopyResult:
    src_hash: str
    dst_hash: str
    size: int
    algo: str


def temp_name(session_id: int, item_id: int) -> str:
    return f"{TEMP_PREFIX}{session_id}-{item_id}{TEMP_SUFFIX}"


# The two files a step can fail on: the original, read from the card, and its copy, on the drive.
SOURCE = "source"
DESTINATION = "destination"


def tagged(exc: OSError, side: str) -> OSError:
    """Note on an error which of the two files it came from (`SOURCE` or `DESTINATION`),
    unless it says so already. `side_of` reads it back."""
    if side_of(exc) is None:
        exc.muninn_side = side          # type: ignore[attr-defined]
    return exc


def side_of(exc: BaseException) -> str | None:
    """Which file an error came from, when that is known."""
    return getattr(exc, "muninn_side", None)


def _write_all(out: BinaryIO, data: bytes) -> None:
    view = memoryview(data)
    while view:
        written = out.write(view)
        if written is None:
            raise OSError(errno.EIO, "write returned nothing")
        view = view[written:]


def copy_verified(src: Path, dest: Path, *, adapter: PlatformAdapter, temp: str,
                  algo: str = ALGO, chunk: int = CHUNK, progress: Progress | None = None,
                  cancel: Callable[[], bool] | None = None, hook: Hook | None = None,
                  on_verified: Callable[[str, int], None] | None = None,
                  expect_hash: str = "") -> CopyResult:
    """Copy ``src`` to ``dest`` and prove the copy. Raises instead of leaving a doubt.

    A file that is already under the final name is never touched.
    """
    src, dest = Path(src), Path(dest)
    dest_dir = dest.parent
    temp_path = dest_dir / temp
    # Which file the step under way reads or writes: the original (on the card) or the copy
    # (on the drive). An error says it, so a person can be told why a file failed.
    side = DESTINATION
    try:
        dest_dir.mkdir(parents=True, exist_ok=True)
        if os.path.lexists(dest):
            raise DestinationExists(f"{dest} already exists", path=str(dest))
        if os.path.lexists(temp_path):
            os.unlink(temp_path)      # ours: the name carries this run's and this file's numbers
        side = SOURCE
        st_before = os.stat(src)
    except OSError as exc:
        raise tagged(exc, side)

    hasher = hashlib.new(algo)
    written = 0
    try:
        with adapter.open_read(src) as fin:
            side = DESTINATION
            with adapter.open_write_exclusive(temp_path) as fout:
                while True:
                    if cancel and cancel():
                        raise Cancelled("stopped")
                    side = SOURCE
                    buf = fin.read(chunk)
                    if not buf:
                        break
                    hasher.update(buf)
                    side = DESTINATION
                    _write_all(fout, buf)
                    written += len(buf)
                    if progress:
                        progress("copy", len(buf))
                side = DESTINATION
                adapter.sync_file(fout)
            side = SOURCE           # the original is closed last
        st_after = os.stat(src)
        if (written != st_before.st_size or st_after.st_size != st_before.st_size
                or st_after.st_mtime_ns != st_before.st_mtime_ns):
            raise SourceChanged(f"{src.name} changed while it was being copied", path=str(src))
        src_hash = hasher.hexdigest()
        if expect_hash and src_hash != expect_hash:
            raise VerifyError(f"{src.name} no longer matches its recorded checksum",
                              path=str(src))
        if hook:
            hook("temp_written", temp_path)

        # The check: read the copy back from the destination drive.
        side = DESTINATION
        dst_hash, dst_bytes = hash_file(
            temp_path, opener=adapter.open_verify, algo=algo, chunk=chunk,
            progress=(lambda n: progress("check", n)) if progress else None, cancel=cancel)
        if dst_bytes != written or dst_hash != src_hash:
            raise VerifyError(
                f"The copy of {src.name} does not match the original "
                f"({dst_bytes} of {written} bytes, checksum {'same' if dst_hash == src_hash else 'different'})",
                path=str(dest))
        if on_verified:
            # Lets the journal note "checked, about to be named" before the rename, so a
            # crash right after the rename can be told from a stranger's file.
            on_verified(src_hash, written)
        if hook:
            hook("verified", temp_path)

        # Keep the camera's file time, then take the final name without replacing anything.
        os.utime(temp_path, ns=(st_before.st_atime_ns, st_before.st_mtime_ns))
        try:
            adapter.rename_noreplace(temp_path, dest)
        except FileExistsError as exc:
            raise DestinationExists(f"{dest} already exists", path=str(dest)) from exc
        adapter.sync_dir(dest_dir)
        if hook:
            hook("finalized", dest)
        return CopyResult(src_hash=src_hash, dst_hash=dst_hash, size=written, algo=algo)
    except Exception as exc:
        # A real crash (or a pulled drive) may leave the temporary file behind. Its name is
        # in the journal, so the next run removes it. Here we tidy up when we still can.
        try:
            if os.path.lexists(temp_path):
                os.unlink(temp_path)
        except OSError:
            pass
        if isinstance(exc, OSError):
            tagged(exc, side)
        raise


def verify_existing(path: Path, expect_hash: str, expect_size: int, *, adapter: PlatformAdapter,
                    algo: str = ALGO, chunk: int = CHUNK,
                    progress: Callable[[int], None] | None = None,
                    cancel: Callable[[], bool] | None = None) -> bool:
    """Read a file that is already in place and say whether it matches a recorded checksum."""
    try:
        if os.stat(path).st_size != expect_size:
            return False
    except OSError:
        return False
    digest, total = hash_file(path, opener=adapter.open_verify, algo=algo, chunk=chunk,
                              progress=progress, cancel=cancel)
    return total == expect_size and digest == expect_hash
