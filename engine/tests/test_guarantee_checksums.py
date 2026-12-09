"""Guarantee: checksums really verify the files on the destination drive."""

import hashlib
import os
from pathlib import Path

from helpers import damage

TO_CULL = ("Photos Inbox", "To Cull")


def _copies(world):
    return world.engine.ledger.db.execute("SELECT * FROM copies ORDER BY id").fetchall()


def test_the_check_reads_every_copy_back_from_the_destination_drive(world):
    world.card.photo("A7V00001.ARW")
    world.card.photo("A7V00002.ARW")
    world.import_card()
    reads = world.adapter.verify_reads
    assert len(reads) == 2
    # What was read for the check is the file on the working drive, not the card.
    assert all(str(world.work) in r and str(world.card_root) not in r for r in reads)


def test_the_recorded_checksum_is_the_sha256_of_the_file_on_the_drive(world):
    world.card.photo("A7V00001.ARW", size=200_000)
    world.import_card()
    dest = world.work.joinpath(*TO_CULL, "20261204-A7V00001.ARW")
    (copy,) = _copies(world)
    assert copy["state"] == "verified" and copy["verified_at"]
    assert copy["hash"] == hashlib.sha256(dest.read_bytes()).hexdigest()
    assert copy["size"] == dest.stat().st_size


def test_a_damaged_copy_is_caught_and_made_again(world):
    src = world.card.photo("A7V00001.ARW", size=50_000)
    hit = []

    def hook(stage, ctx):
        if stage == "temp_written" and not hit:
            hit.append(ctx["path"])
            damage(Path(ctx["path"]))          # the drive wrote something else than was sent

    world.restart(hook)
    _, _, result = world.import_card()
    dest = world.work.joinpath(*TO_CULL, "20261204-A7V00001.ARW")
    assert hit, "the test never damaged anything"
    assert result["state"] == "completed"
    assert dest.read_bytes() == src.read_bytes()


def test_a_copy_that_stays_damaged_never_gets_its_name(world):
    world.card.photo("A7V00001.ARW", size=50_000)
    good = world.card.photo("A7V00002.ARW", size=50_000)

    def hook(stage, ctx):
        if stage == "temp_written" and ctx["rel"].endswith("A7V00001.ARW"):
            damage(Path(ctx["path"]))

    world.restart(hook)
    _, _, result = world.import_card()

    assert result["state"] == "completed_with_errors" and result["failed"] == 1
    # Only the good photo exists. No half file, no temporary file, under any name.
    assert world.files_under(world.work) == ["Photos Inbox/To Cull/20261204-A7V00002.ARW"]
    assert world.work.joinpath(*TO_CULL, "20261204-A7V00002.ARW").read_bytes() == good.read_bytes()
    assert [c["state"] for c in _copies(world)] == ["verified"]     # one copy, the good one

    # And the failed photo is offered again: it was never marked imported.
    world.restart()
    plan = world.engine.plan(world.engine.scan(world.card_root))
    assert [(i.rel.rsplit("/", 1)[-1], i.status, i.action) for i in plan.items] == [
        ("A7V00001.ARW", "new", "copy"), ("A7V00002.ARW", "imported", "skip")]


def test_a_copy_cut_short_on_the_drive_is_caught(world):
    world.card.photo("A7V00001.ARW", size=50_000)

    def hook(stage, ctx):
        if stage == "temp_written":
            os.truncate(ctx["path"], 10_000)

    world.restart(hook)
    _, _, result = world.import_card()
    assert result["failed"] == 1
    assert world.files_under(world.work) == []


def test_a_copy_that_rots_later_is_found_by_a_new_check(world):
    world.month()
    world.card.sony_clip("C0001.MP4")
    scan, _, result = world.import_card()
    dest = world.work / "Videos Inbox/To Organize/2026-12-04/20261204-C0001.MP4"
    assert world.engine.verify_session(result["id"]) == {"session": result["id"], "ok": 1,
                                                          "bad": 0, "missing": 0}
    damage(dest)                                                      # same size, one byte off
    assert world.engine.verify_session(result["id"])["bad"] == 1
    assert [c["state"] for c in _copies(world)] == ["failed"]
    assert world.engine.safe_to_format(scan)["safe"] is False


def test_the_source_changing_during_the_copy_is_not_accepted(world):
    src = world.card.photo("A7V00001.ARW", size=50_000)
    real_open = world.adapter.open_read
    state = {"copying": False, "edited": 0}

    class EditedWhileRead:
        """The file on the card gets touched just as the copy finishes reading it."""

        def __init__(self, inner):
            self.inner = inner

        def read(self, n=-1):
            data = self.inner.read(n)
            if not data and state["copying"]:
                st = os.stat(src)
                os.utime(src, ns=(st.st_atime_ns, st.st_mtime_ns + 5_000_000_000))
                state["edited"] += 1
            return data

        def __getattr__(self, name):
            return getattr(self.inner, name)

        def __enter__(self):
            return self

        def __exit__(self, *exc):
            self.inner.close()
            return False

    world.adapter.open_read = lambda path: EditedWhileRead(real_open(path))

    def hook(stage, ctx):
        if stage == "item_start":
            state["copying"] = True

    world.restart(hook)
    _, _, result = world.import_card()
    assert state["edited"], "the test never touched the source"
    assert result["failed"] == 1
    assert world.files_under(world.work) == []
