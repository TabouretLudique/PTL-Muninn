"""A file that could not be copied is named, with why, so the Done screen can list it.

The run still counts it in `failed` and keeps it out of every folder: what is new here is
the list `failures`, one entry per file, with a word for the reason (`code`) that a window
can say in its own language, and the engine's own English (`reason`). A reason is never
made up: a failure whose cause is not known has an empty code.
"""

import errno
import sqlite3
from pathlib import Path

from helpers import damage

PHOTOS = "DCIM/100MSDCF"


def _two_photos(world):
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000", size=400_000)


def test_a_file_the_card_could_not_read_is_named_with_why(world):
    _two_photos(world)
    world.adapter.fail_read["A7V00002.ARW"] = 250_000        # a bad spot deep in the file
    _, _, result = world.import_card()

    assert result["state"] == "completed_with_errors" and result["failed"] == 1
    [failure] = result["failures"]
    assert failure["file"] == "A7V00002.ARW"
    assert failure["path"] == f"{PHOTOS}/A7V00002.ARW"
    assert failure["code"] == "read_failed"
    assert failure["reason"]                                  # the engine's own words


def test_a_file_the_drive_could_not_write_is_named_with_why(world):
    _two_photos(world)
    seen = {"n": 0}

    def hook(stage, ctx):
        if stage == "item_start":
            seen["n"] += 1
            if seen["n"] == 2:
                world.adapter.fail_code = errno.EIO
                world.adapter.fail_write["*"] = 10_000         # the drive fails mid-file

    world.restart(hook)
    _, _, result = world.import_card()

    assert result["state"] == "completed_with_errors" and result["failed"] == 1
    [failure] = result["failures"]
    assert failure["code"] == "write_failed"
    assert failure["file"] == "A7V00002.ARW"


def test_a_copy_that_stays_different_is_named_as_such(world):
    world.card.photo("A7V00001.ARW", size=50_000)

    def hook(stage, ctx):
        if stage == "temp_written":
            damage(Path(ctx["path"]))                       # every attempt reads back wrong

    world.restart(hook)
    _, _, result = world.import_card()

    assert result["failed"] == 1
    assert [f["code"] for f in result["failures"]] == ["verify_failed"]


def test_a_run_with_no_failure_lists_none(world):
    _two_photos(world)
    _, _, result = world.import_card()
    assert result["state"] == "completed" and result["failures"] == []


def test_a_file_copied_when_the_run_is_picked_up_again_is_no_longer_listed(world):
    _two_photos(world)
    world.adapter.fail_read["A7V00002.ARW"] = 250_000
    _, _, result = world.import_card()
    assert result["failed"] == 1

    # The card reads well now: the file is tried again, copied, and its reason forgotten.
    world.adapter.fail_read.clear()
    world.restart()
    again = world.engine.resume(result["id"])
    assert again["state"] == "completed" and again["failures"] == []
    row = world.engine.ledger.db.execute(
        "SELECT state, error, error_code FROM items WHERE src_rel=?",
        (f"{PHOTOS}/A7V00002.ARW",)).fetchone()
    assert tuple(row) == ("done", "", "")


def test_the_list_is_bounded_and_the_count_stays_whole(world, monkeypatch):
    import muninn.engine as engine_module

    monkeypatch.setattr(engine_module, "FAILURES_SHOWN", 1)
    _two_photos(world)
    world.card.photo("A7V00003.ARW", "2026-12-04T10:00:02.000", size=400_000)
    world.adapter.fail_read["A7V00002.ARW"] = 250_000
    world.adapter.fail_read["A7V00003.ARW"] = 250_000
    _, _, result = world.import_card()

    assert result["failed"] == 2
    assert [f["file"] for f in result["failures"]] == ["A7V00002.ARW"]   # in the run's order


def test_an_older_ledger_gets_the_reason_column(tmp_path):
    from muninn.ledger import SCHEMA_VERSION, Ledger

    path = tmp_path / "ledger.sqlite"
    Ledger(path).close()
    db = sqlite3.connect(path)
    db.execute("ALTER TABLE items DROP COLUMN error_code")
    db.execute("UPDATE meta SET value='3' WHERE key='schema'")
    db.commit()
    db.close()

    again = Ledger(path)
    assert "error_code" in {r["name"] for r in again.db.execute("PRAGMA table_info(items)")}
    assert again.db.execute("SELECT value FROM meta WHERE key='schema'").fetchone()[0] == \
        str(SCHEMA_VERSION)
    again.close()
