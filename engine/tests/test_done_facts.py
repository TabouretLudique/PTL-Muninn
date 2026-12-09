"""What the screen after a run is drawn from: the folders the run filled, and which
drive holds a checked copy of how many files.

Both are counted from what is really there. A folder never shows a file that failed, and
a drive never shows a copy the "Safe to format" verdict would not count.
"""

from helpers import damage
from muninn.planner import PlanOptions

CULL = "Photos Inbox/To Cull"
IMPORT = "Photos Inbox/To Import"
VIDEOS = "Videos Inbox/To Organize"


def _card(world):
    """Two photos, one of them with a star and its sidecar, and a clip."""
    world.month()
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000", size=30_000, rating=3)
    world.card.xmp("A7V00002.ARW", rating=3)
    world.card.sony_clip("C0001.MP4")


def _folders(result):
    return {f["path"]: (f["photos"], f["videos"], f["files"]) for f in result["folders"]}


def _places(world, scan=None):
    report = world.engine.safe_to_format(scan or world.engine.scan(world.card_root))
    return {p["name"]: p for p in report["places"]}, report


# ---- the folders a run filled --------------------------------------------------------

def test_an_import_says_which_folders_it_filled(world):
    _card(world)
    _, _, result = world.import_card(already_culled=True)
    assert result["state"] == "completed"
    # The inbox first, then the month's videos. Photos, videos, and every file with them.
    assert [f["path"] for f in result["folders"]] == [CULL, IMPORT, VIDEOS]
    assert _folders(result) == {CULL: (1, 0, 1), IMPORT: (1, 0, 2), VIDEOS: (0, 1, 1)}
    # Each one is a folder of the working drive that holds exactly that many files.
    for f in result["folders"]:
        assert f["root"] == str(world.work)
        assert len(world.files_under(world.work / f["path"])) == f["files"]


def test_a_file_that_failed_is_not_counted_in_its_folder(world):
    world.month()
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000", size=400_000)
    world.adapter.fail_read["A7V00002.ARW"] = 250_000        # a bad spot deep in the file
    _, _, result = world.import_card()
    assert result["state"] == "completed_with_errors" and result["failed"] == 1
    assert _folders(result) == {CULL: (1, 0, 1)}
    assert world.files_under(world.work / CULL) == ["20261204-A7V00001.ARW"]


def test_a_run_cut_short_counts_only_what_is_there_then_the_rest(world):
    _card(world)
    scan = world.engine.scan(world.card_root)
    plan = world.engine.plan(scan, PlanOptions(already_culled=False))
    seen = {"n": 0}

    def progress(event):
        if event.get("phase") == "name":
            seen["n"] += 1

    stopped = world.engine.run(plan, progress=progress, cancel=lambda: seen["n"] >= 1)
    assert stopped["state"] == "cancelled"
    assert sum(f["files"] for f in stopped["folders"]) == stopped["done"] == 1

    whole = world.engine.resume(stopped["id"])
    assert whole["state"] == "completed"
    assert _folders(whole) == {CULL: (2, 0, 3), VIDEOS: (0, 1, 1)}


def test_a_field_backup_is_one_folder(world):
    _card(world)
    card = world.files_under(world.card_root)
    _, plan, result = world.import_card(mode="field_backup")
    assert result["folders"] == [{"root": str(world.work), "path": plan.summary["folder"],
                                  "photos": 2, "videos": 1, "edits": 1,
                                  "files": len(card)}]
    assert world.files_under(world.work / plan.summary["folder"]) == card


# ---- which drive holds how many checked copies ----------------------------------------

def test_after_an_import_only_the_working_drive_holds_the_card(world):
    _card(world)
    scan, _, _ = world.import_card(already_culled=False)
    places, report = _places(world, scan)
    assert report["places"] == [
        {"role": "working", "name": "WORK", "connected": True, "files": 3, "of": 3},
        {"role": "backup", "name": "BACKUP", "connected": True, "files": 0, "of": 3}]
    assert report["copies"] == 1 and report["safe"] is False


def test_the_backup_drive_counts_only_copies_that_are_whole_and_seen_now(world):
    _card(world)
    scan, _, _ = world.import_card(already_culled=False)
    _, plan, _ = world.copy_card()
    folder = world.backup / plan.summary["folder"]
    places, report = _places(world, scan)
    assert places["BACKUP"]["files"] == 3 == places["BACKUP"]["of"] and report["safe"] is True

    # One file of the copy is cut short on the backup drive.
    photo = folder / "DCIM/100MSDCF/A7V00001.ARW"
    whole = photo.read_bytes()
    photo.write_bytes(whole[:100])
    places, report = _places(world, scan)
    assert places["BACKUP"]["files"] == 2 and report["safe"] is False
    photo.write_bytes(whole)

    # One file is damaged there, and a check of the run finds it.
    damage(folder / "DCIM/100MSDCF/A7V00002.ARW")
    backup_run = max(int(r["id"]) for r in world.engine.ledger.sessions())
    assert world.engine.verify_session(backup_run)["bad"] == 1
    places, report = _places(world, scan)
    assert places["BACKUP"]["files"] == 2 and report["safe"] is False

    # Unplugged, it holds nothing that can be seen, and the card is not safe.
    world.adapter.unplug("BACKUP")
    places, report = _places(world, scan)
    assert places["BACKUP"]["connected"] is False and places["BACKUP"]["files"] == 0
    assert places["WORK"]["files"] == 3 and report["safe"] is False


def test_a_copy_of_the_card_on_the_working_drive_fills_no_second_drive(world):
    _card(world)
    scan, _, _ = world.import_card(already_culled=False)
    world.import_card(mode="field_backup")              # onto the working drive itself
    places, report = _places(world, scan)
    assert places["BACKUP"]["files"] == 0 and report["safe"] is False


def test_what_was_not_kept_and_what_was_never_imported(world):
    world.month()
    world.card.photo("A7V00009.ARW", "2026-12-04T10:00:00.000")
    world.import_card()
    world.card.photo("A7V00003.ARW", "2026-12-01T09:00:00.000")      # older, will be skipped
    world.card.photo("A7V00010.ARW", "2026-12-04T11:00:00.000")
    world.import_card(include_old=False, remember_skip=True)
    world.card.photo("A7V00011.ARW", "2026-12-04T12:00:00.000")      # shot after the import
    places, report = _places(world)
    # Four files on the card. The skipped one is not looked for; the newest has no copy yet.
    assert report["counts"]["on_card"] == 4 and report["counts"]["not_kept"] == 1
    assert (places["WORK"]["files"], places["WORK"]["of"]) == (2, 3)
