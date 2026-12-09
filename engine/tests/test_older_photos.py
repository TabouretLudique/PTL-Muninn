"""The older photos of a card: counted apart from the new ones, and remembered when skipped.

"Older" is a photo the ledger never met, taken before photos of the same card that were
already imported. Most often it is one the person passed over.
"""

import pytest

from helpers import World
from muninn.planner import PlanOptions

OLD = "DCIM/100MSDCF/A7V00003.ARW"


@pytest.fixture
def world(tmp_path):
    w = World(tmp_path)
    w.month()
    w.card.photo("A7V00009.ARW", "2026-12-04T10:00:00.000")
    w.import_card()                                                  # the card's first import
    w.card.photo("A7V00003.ARW", "2026-12-01T09:00:00.000")          # older, never imported
    w.card.photo("A7V00010.ARW", "2026-12-04T11:00:00.000", rating=3)  # new, with a star
    w.card.xmp("A7V00010.ARW", rating=3)                             # and its sidecar
    w.card.sony_clip("C0012.MP4")                                    # a new clip
    yield w
    w.engine.close()


def _plan(world, **options):
    return world.engine.plan(world.engine.scan(world.card_root), PlanOptions(**options))


def _asks_about_old(plan) -> bool:
    return any(n["type"] == "old_photos" for n in plan.needs)


def test_photos_and_videos_are_counted_apart(world):
    summary = _plan(world).summary
    nothing = {"new": 0, "with_marks": 0, "already_imported": 0, "old_left_out": 0,
               "seen_not_kept": 0, "lost_track": 0, "changed": 0, "unreadable": 0}
    assert summary["by_kind"]["photo"] == {**nothing, "new": 1, "with_marks": 1,
                                           "already_imported": 1, "old_left_out": 1}
    assert summary["by_kind"]["video"] == {**nothing, "new": 1}
    # The numbers of both kinds together did not move.
    assert (summary["photos_new"], summary["videos_new"]) == (1, 1)
    assert (summary["already_imported"], summary["old_left_out"]) == (1, 1)
    # In files: the new photo, its sidecar and the clip. The clip's small XML stays on
    # the card unless the settings ask for it, so it is not counted. With the older
    # photo, one more.
    assert summary["files_coming"] == 3 == summary["files_to_copy"]
    assert summary["files_coming_with_old"] == 4
    # The same count in its parts, so that a screen never shows a total that the
    # photos and videos above it do not add up to.
    assert summary["coming"] == {"photos": 1, "videos": 1, "sidecars": 1, "files": 3}
    assert summary["coming_with_old"] == {"photos": 2, "videos": 1, "sidecars": 1, "files": 4}

    with_old = _plan(world, include_old=True).summary
    assert with_old["by_kind"]["photo"]["new"] == 2 and with_old["by_kind"]["photo"]["old_left_out"] == 0
    assert with_old["files_coming"] == 4 == with_old["files_coming_with_old"]
    assert with_old["coming"] == with_old["coming_with_old"]
    assert with_old["files_to_copy"] == 4


def test_no_skip_them_is_remembered_once_the_import_runs(world):
    card = world.files_under(world.card_root)
    answer = dict(include_old=False, remember_skip=True, already_culled=False)

    # The answer alone records nothing: going back leaves the question as it was.
    assert _plan(world, **answer).ready
    assert _asks_about_old(_plan(world))

    world.import_card(**answer)
    after = _plan(world)
    assert after.ready and not _asks_about_old(after)               # not asked again
    assert after.summary["by_kind"]["photo"] == {
        "new": 0, "with_marks": 0, "already_imported": 2, "old_left_out": 0,
        "seen_not_kept": 1, "lost_track": 0, "changed": 0, "unreadable": 0}
    assert after.summary["files_to_copy"] == 0

    # It was not copied anywhere, and it stops blocking the card.
    assert not [f for f in world.files_under(world.work) if "A7V00003" in f]
    counts = world.engine.safe_to_format(world.engine.scan(world.card_root))["counts"]
    assert counts["not_kept"] == 1 and counts["never_imported"] == 0

    # It can still be brought back while it is on the card.
    back = _plan(world, bring_back=[OLD])
    assert [(i.rel, i.action) for i in back.items if i.action == "copy"] == [(OLD, "copy")]
    assert world.files_under(world.card_root) == card                # the card was only read


def test_skipping_without_remembering_asks_again(world):
    world.import_card(include_old=False, already_culled=False)
    again = _plan(world)
    assert _asks_about_old(again) and again.summary["old_left_out"] == 1
    counts = world.engine.safe_to_format(world.engine.scan(world.card_root))["counts"]
    assert counts["never_imported"] == 1 and counts["not_kept"] == 0


def test_remembering_a_skip_never_marks_a_new_photo_or_one_already_imported(world):
    """Only the older photos the plan leaves out are recorded as not kept."""
    world.import_card(include_old=False, remember_skip=True, already_culled=False)
    decided = {r["decision"] for r in world.engine.ledger.db.execute(
        "SELECT decision FROM files WHERE decision IN ('left_out', 'cleared')")}
    rows = world.engine.ledger.db.execute(
        "SELECT COUNT(*) AS n FROM files WHERE decision = 'left_out'").fetchone()
    assert decided == {"left_out"} and rows["n"] == 1
    statuses = {i.rel.rsplit("/", 1)[-1]: i.status for i in _plan(world).items
                if i.kind in ("photo", "video")}
    assert statuses == {"A7V00003.ARW": "seen_not_kept", "A7V00009.ARW": "imported",
                        "A7V00010.ARW": "imported", "C0012.MP4": "imported"}

    # A field backup never records such a decision, whatever it is asked.
    other = World(world.tmp / "other")
    other.card.photo("A7V00001.ARW")
    other.import_card(mode="field_backup", remember_skip=True)
    assert other.engine.ledger.db.execute(
        "SELECT COUNT(*) AS n FROM files WHERE decision = 'left_out'").fetchone()["n"] == 0
    other.engine.close()
