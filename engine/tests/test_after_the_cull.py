"""After the cull: files moved by Lightroom are found again, the rest is set aside, never erased."""

import shutil

CULL = "Photos Inbox/To Cull"
MONTH = "2026-12-00-Polynesia"


def _three(world):
    world.month()
    for n in (1, 2, 3):
        world.card.photo(f"A7V0000{n}.ARW", f"2026-12-04T10:00:0{n}.000", size=20_000)
    scan, _, _ = world.import_card()
    return scan


def _copies(world):
    rows = world.engine.ledger.db.execute("SELECT rel, state FROM copies ORDER BY id").fetchall()
    return [(r["rel"], r["state"]) for r in rows]


def test_a_photo_moved_and_renamed_by_lightroom_is_found_by_its_content(world):
    _three(world)
    new_home = world.work / MONTH / "Photos/RAW/20261204-Moorea-0001.ARW"
    shutil.move(world.work / CULL / "20261204-A7V00001.ARW", new_home)

    assert world.engine.reconcile() == {"checked": 3, "moved": 1, "cleared": 0, "missing": 0,
                                        "back": 0}
    assert _copies(world)[0] == (f"{MONTH}/Photos/RAW/20261204-Moorea-0001.ARW", "verified")
    # And the card still knows it as imported.
    plan = world.engine.plan(world.engine.scan(world.card_root))
    assert [i.status for i in plan.items] == ["imported"] * 3


def test_a_photo_put_in_to_delete_counts_as_cleared_and_is_not_brought_back(world):
    _three(world)
    trash = world.work / "Photos Inbox/To delete"
    trash.mkdir(parents=True)
    shutil.move(world.work / CULL / "20261204-A7V00002.ARW", trash / "20261204-A7V00002.ARW")
    assert world.engine.reconcile()["cleared"] == 1
    plan = world.engine.plan(world.engine.scan(world.card_root))
    assert [(i.status, i.action) for i in plan.items][1] == ("seen_not_kept", "skip")
    # Unless you ask for it.
    again = world.engine.plan(world.engine.scan(world.card_root),
                              __import__("muninn.planner").planner.PlanOptions(
                                  bring_back=["DCIM/100MSDCF/A7V00002.ARW"]))
    assert again.items[1].action == "copy"


def test_a_photo_that_disappeared_is_reported_and_comes_back_when_it_does(world):
    _three(world)
    path = world.work / CULL / "20261204-A7V00003.ARW"
    aside = world.tmp / "aside.ARW"
    shutil.move(path, aside)
    assert world.engine.reconcile()["missing"] == 1
    shutil.move(aside, path)
    assert world.engine.reconcile()["back"] == 1
    assert _copies(world)[2] == (f"{CULL}/20261204-A7V00003.ARW", "verified")


def test_keep_the_rest_moves_the_leftovers_to_to_delete_and_erases_nothing(world):
    _three(world)
    shutil.move(world.work / CULL / "20261204-A7V00001.ARW",
                world.work / MONTH / "Photos/RAW/20261204-A7V00001.ARW")
    world.engine.reconcile()
    before = len(world.files_under(world.work))

    assert world.engine.clear_rest() == {"moved": 2, "to": "Photos Inbox/To delete"}

    assert len(world.files_under(world.work)) == before            # moved, not erased
    assert world.files_under(world.work / "Photos Inbox") == [
        "To delete/20261204-A7V00002.ARW", "To delete/20261204-A7V00003.ARW"]
    assert world.files_under(world.work / MONTH / "Photos/RAW") == ["20261204-A7V00001.ARW"]


def test_nothing_is_ever_written_into_the_lightroom_folder(world):
    world.month()
    world.card.photo("A7V00001.ARW", rating=5)
    world.card.sony_clip()
    world.import_card(already_culled=True)
    world.import_card(mode="field_backup")
    world.engine.reconcile()
    world.engine.clear_rest()
    assert world.files_under(world.work / MONTH / "Photos") == []
