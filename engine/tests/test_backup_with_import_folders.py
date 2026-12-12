"""The backup drive with the import's folders (decision 49): the files an import brought
in, copied from the card to the same folders and names on the backup drive, so that a
mirror of the working drive onto the backup drive (FreeFileSync) finds them in place."""

import shutil

from helpers import World
from muninn.config import Settings
from muninn.planner import PlanOptions

CULL = "Photos Inbox/To Cull"
LAYOUT = {"import": {"backup_layout": "import"}}


def _world(tmp_path, **profile):
    world = World(tmp_path, profile={**LAYOUT, **profile})
    world.month()
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    world.card.sony_clip("C0012.MP4")
    world.card.housekeeping()
    return world


def _report(world):
    return world.engine.safe_to_format(world.engine.scan(world.card_root))


def _same_bytes(world, rel):
    return (world.backup / rel).read_bytes() == (world.work / rel).read_bytes()


def test_the_backup_drive_gets_the_import_in_the_same_folders_and_names(tmp_path):
    world = _world(tmp_path)
    card = world.files_under(world.card_root)
    _, _, imported = world.import_card()
    assert imported["state"] == "completed"
    assert imported["card_copy"]["layout"] == "import"
    assert world.files_under(world.backup) == []            # nothing goes there unasked
    working = world.files_under(world.work)
    assert f"{CULL}/20261204-A7V00001.ARW" in working

    _, plan, result = world.copy_card()
    assert result["state"] == "completed" and result["failed"] == 0
    assert result["to"] == "backup" and result["layout"] == "import"
    assert plan.options.layout == "import" and plan.summary["layout"] == "import"
    assert plan.summary["files_to_copy"] == len(working)
    # The same files, at the same places, under the same names, with the same bytes. Not
    # the card as it is: no card backup folder, no housekeeping files.
    assert world.files_under(world.backup) == working
    assert all(_same_bytes(world, rel) for rel in working)
    assert not (world.backup / "Card Backups").exists()
    # The folders to open are the import's own.
    assert [f["path"] for f in result["folders"]] == [
        f["path"] for f in imported["folders"]]

    # Each copy is recorded and checked, on its own drive; the card was only read.
    rows = world.engine.ledger.db.execute(
        "SELECT volume_name, state, role FROM copies").fetchall()
    assert {(r["volume_name"], r["state"], r["role"]) for r in rows} == {
        ("BACKUP", "verified", "field_backup"), ("WORK", "verified", "working")}
    report = _report(world)
    assert report["safe"] is True and report["copies"] == 2
    assert world.files_under(world.card_root) == card

    # Asked again, nothing is copied twice.
    again = world.engine.plan(world.engine.scan(world.card_root),
                              PlanOptions(mode="field_backup", to="backup"))
    assert again.summary["files_to_copy"] == 0
    world.engine.close()


def test_a_file_the_import_did_not_take_is_not_copied_and_safe_to_format_still_holds(tmp_path):
    world = World(tmp_path, profile=LAYOUT)
    world.month()
    world.card.photo("A7V00009.ARW", "2026-12-04T10:00:00.000")
    world.import_card()
    world.card.photo("A7V00003.ARW", "2026-12-01T09:00:00.000")      # older, never imported
    world.card.photo("A7V00010.ARW", "2026-12-04T11:00:00.000")
    world.import_card(include_old=False, remember_skip=True, already_culled=False)

    _, plan, result = world.copy_card()
    assert result["state"] == "completed"
    assert plan.summary["files_to_copy"] == 2 and plan.summary["not_imported"] == 1
    assert not [f for f in world.files_under(world.backup) if "A7V00003" in f]
    assert world.files_under(world.backup) == world.files_under(world.work)
    # The photo left out is a decision, as with the card as it is: the card is safe.
    report = _report(world)
    assert report["safe"] is True and report["counts"]["not_kept"] == 1

    # A photo the import never took, with no decision, is never called safe.
    world.card.photo("A7V00011.ARW", "2026-12-04T12:00:00.000")
    _, plan, _ = world.copy_card()
    assert plan.summary["files_to_copy"] == 0
    report = _report(world)
    assert report["safe"] is False and report["counts"]["never_imported"] == 1
    world.engine.close()


def test_a_file_a_sync_put_there_is_taken_and_another_is_never_replaced(tmp_path):
    """FreeFileSync may have mirrored the working drive first. The same file is read in
    full and taken as the copy; another file under that name stays as it is."""
    world = _world(tmp_path)
    world.import_card()
    same, other = f"{CULL}/20261204-A7V00001.ARW", f"{CULL}/20261204-A7V00002.ARW"
    (world.backup / CULL).mkdir(parents=True)
    shutil.copy2(world.work / same, world.backup / same)
    (world.backup / other).write_bytes(b"someone else's file")

    _, plan, result = world.copy_card()
    actions = {i.dest_rel: i.action for i in plan.items if i.action != "skip"}
    assert actions[same] == "adopt"
    assert actions[f"{CULL}/20261204-A7V00002-2.ARW"] == "copy"
    assert result["state"] == "completed" and result["failed"] == 0
    assert (world.backup / other).read_bytes() == b"someone else's file"
    assert (world.backup / f"{CULL}/20261204-A7V00002-2.ARW").read_bytes() == \
        (world.work / other).read_bytes()
    assert _same_bytes(world, same)
    assert [f for f in world.files_under(world.backup) if "A7V00001" in f] == [same]
    assert _report(world)["safe"] is True
    world.engine.close()


def test_a_photo_moved_into_the_lightroom_folder_is_not_followed_there(tmp_path):
    """A photo kept in Lightroom moves into its folder on the working drive. The copy on
    the backup drive goes where the import put it, never into a Lightroom folder the
    import did not write into; a mirror moves it later. The card is still safe."""
    world = _world(tmp_path)
    month = world.month()
    world.import_card()
    moved = month / "Photos" / "RAW" / "20261204-A7V00001.ARW"
    (world.work / CULL / "20261204-A7V00001.ARW").rename(moved)
    assert world.engine.reconcile()["moved"] == 1

    world.copy_card()
    assert (world.backup / CULL / "20261204-A7V00001.ARW").read_bytes() == moved.read_bytes()
    assert not any(p.name == "RAW" for p in world.backup.rglob("*"))
    assert _report(world)["safe"] is True
    world.engine.close()


def test_an_import_into_a_project_photo_folder_is_copied_to_the_same_project(tmp_path):
    """With "In a project, photos go to" the project's photo folder (decision 46), the
    import itself wrote there: the backup drive gets the same project folders."""
    world = World(tmp_path, profile={"import": {
        "backup_layout": "import", "ask_where": True, "project_photos": "photo_folder"}})
    world.card.photo("A7V00001.ARW", rating=5)
    world.card.sony_clip("C0001.MP4", "2026-12-04T10:00:00")
    lisbon = world.engine.project_folder("Lisbon", "2026-12", create=True)["name"]
    plan = world.engine.plan(world.engine.scan(world.card_root), PlanOptions(into=lisbon))
    assert world.engine.run(plan)["state"] == "completed"
    working = world.files_under(world.work)
    assert f"{lisbon}/Photos/RAW/20261204-A7V00001.ARW" in working

    world.copy_card()
    assert world.files_under(world.backup) == working
    assert all(_same_bytes(world, rel) for rel in working)
    assert _report(world)["safe"] is True
    world.engine.close()


def test_a_field_backup_on_the_working_drive_goes_to_the_same_folder(tmp_path):
    world = _world(tmp_path)
    _, backup, _ = world.import_card(mode="field_backup")
    folder = backup.summary["folder"]
    world.copy_card()
    assert world.files_under(world.backup) == world.files_under(world.work)
    assert all(rel.startswith(folder + "/") for rel in world.files_under(world.backup))
    world.engine.close()


def test_the_room_on_the_backup_drive_is_what_the_import_brings_in(tmp_path):
    world = _world(tmp_path)
    scan = world.engine.scan(world.card_root)
    room = {d["role"]: d for d in world.engine.room(scan)["drives"]}
    assert set(room["backup"]["ways"]) == {"import_copy"}
    assert room["backup"]["ways"]["import_copy"]["needed"] == \
        room["working"]["ways"]["clean_import"]["needed"] > 0
    world.engine.close()

    card = _world(tmp_path / "card", **{"import": {"backup_layout": "card"}})
    room = {d["role"]: d for d in card.engine.room(card.engine.scan(card.card_root))["drives"]}
    assert set(room["backup"]["ways"]) == {"card_copy"}
    card.engine.close()


def test_the_card_as_it_is_stays_the_default_and_the_setting_is_checked():
    assert Settings({})["import"]["backup_layout"] == "card"
    assert [(i["field"], i["code"]) for i in Settings(
        {"working_drive": {"name": "WORK"}, "import": {"backup_layout": "mirror"}}).issues()] == [
        ("import.backup_layout", "choice")]
