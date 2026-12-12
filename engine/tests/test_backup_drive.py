"""The backup drive: the card copied as it is to a second drive, after it was brought in."""

import pytest

from helpers import World
from muninn.config import Settings
from muninn.errors import ConfigError, VolumeNotFound
from muninn.planner import PlanOptions

CULL = "Photos Inbox/To Cull"


def _world(tmp_path, plugged=True, **profile):
    world = World(tmp_path, profile=profile)
    if not plugged:
        world.adapter.unplug("BACKUP")
    world.month()
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    world.card.sony_clip("C0012.MP4")
    world.card.housekeeping()
    return world


def _report(world):
    return world.engine.safe_to_format(world.engine.scan(world.card_root))


def test_after_a_clean_import_the_card_is_copied_as_it_is_to_the_backup_drive(tmp_path):
    world = _world(tmp_path)
    card = world.files_under(world.card_root)
    _, _, imported = world.import_card()
    assert imported["state"] == "completed"
    assert world.files_under(world.backup) == []            # nothing goes there unasked
    assert _report(world)["safe"] is False

    _, plan, result = world.copy_card()
    assert result["state"] == "completed" and result["failed"] == 0
    assert plan.dest_root == world.backup and plan.summary["files_to_copy"] == len(card)
    folder = plan.summary["folder"]
    assert folder == "Card Backups/2026-12-05 CARD"
    # The whole card, housekeeping files too, names unchanged, same bytes.
    assert world.files_under(world.backup) == [f"{folder}/{rel}" for rel in card]
    for rel in card:
        assert (world.backup / folder / rel).read_bytes() == (world.card_root / rel).read_bytes()
    # The working drive got the clean import and nothing else.
    assert world.files_under(world.work / "Card Backups") == []
    assert world.files_under(world.work / CULL) == ["20261204-A7V00001.ARW", "20261204-A7V00002.ARW"]

    # Each copy is recorded, checked, on its own drive.
    rows = world.engine.ledger.db.execute(
        "SELECT volume_name, state, role FROM copies").fetchall()
    assert {(r["volume_name"], r["state"], r["role"]) for r in rows} == {
        ("BACKUP", "verified", "field_backup"), ("WORK", "verified", "working")}
    report = _report(world)
    assert report["safe"] is True and report["copies"] == 2

    # Asked again, nothing is copied twice.
    again = world.engine.plan(world.engine.scan(world.card_root),
                              PlanOptions(mode="field_backup", to="backup"))
    assert again.summary["files_to_copy"] == 0
    assert world.files_under(world.card_root) == card       # the card was only read
    world.engine.close()


def test_when_the_card_comes_back_only_what_is_new_is_copied(tmp_path):
    world = _world(tmp_path)
    world.import_card()
    world.copy_card()
    world.card.photo("A7V00003.ARW", "2026-12-05T08:00:00.000")
    world.import_card()
    assert _report(world)["counts"]["no_second_copy"] == 1
    _, plan, result = world.copy_card()
    assert plan.summary["files_to_copy"] == 1 and result["done"] == 1
    assert plan.summary["folder"] == "Card Backups/2026-12-05 CARD (2)"
    assert _report(world)["safe"] is True
    world.engine.close()


def test_a_run_says_whether_the_card_is_still_to_be_copied(tmp_path):
    """The window does what the run's answer says: copy the card now, offer it, or nothing."""
    world = _world(tmp_path)
    _, _, imported = world.import_card()
    assert imported["card_copy"] == {"wanted": "ask", "layout": "card", "name": "BACKUP", "connected": True,
                                     "problem_code": ""}
    assert imported["to"] == "working"
    _, _, copied = world.copy_card()
    assert copied["card_copy"] is None                      # it was that copy itself
    assert copied["to"] == "backup"                         # a window names the right drive
    world.engine.close()

    always = _world(tmp_path / "always", plugged=False, **{"import": {"backup_card": "always"}})
    _, _, imported = always.import_card()
    assert imported["card_copy"] == {"wanted": "always", "layout": "card", "name": "BACKUP", "connected": False,
                                     "problem_code": "volume_not_found"}
    always.engine.close()

    none = World(tmp_path / "none", profile={"backup_drive": {"name": "", "uuid": ""}})
    none.month()
    none.card.photo("A7V00001.ARW")
    _, _, imported = none.import_card()
    assert imported["card_copy"] is None
    with pytest.raises(ConfigError, match="No backup drive"):
        none.engine.plan(none.engine.scan(none.card_root),
                         PlanOptions(mode="field_backup", to="backup"))
    assert [d["role"] for d in none.engine.drives_status()] == ["working"]
    none.engine.close()


def test_the_backup_drive_must_be_connected_and_takes_only_the_card_as_it_is(tmp_path):
    world = _world(tmp_path, plugged=False)
    scan = world.engine.scan(world.card_root)
    with pytest.raises(VolumeNotFound):
        world.engine.plan(scan, PlanOptions(mode="field_backup", to="backup"))
    world.adapter.add("BACKUP", world.backup, "B-UUID")
    with pytest.raises(ConfigError, match="Only a copy of the card as it is"):
        world.engine.plan(scan, PlanOptions(mode="clean_import", to="backup"))
    assert world.files_under(world.backup) == []
    world.engine.close()


def test_the_backup_drive_cannot_be_the_working_drive(tmp_path):
    """A second copy on the same drive protects nothing: the settings say so, and the
    engine refuses it even when the settings were written by hand."""
    same = {"working_drive": {"name": "WORK", "uuid": "W-UUID"},
            "backup_drive": {"name": "WORK", "uuid": "W-UUID"}}
    assert [(i["field"], i["code"]) for i in Settings(same).issues()] == [
        ("backup_drive", "same_drive")]
    assert Settings({"working_drive": {"name": "WORK"},
                     "backup_drive": {"name": "BACKUP"}}).issues() == []
    assert Settings({"working_drive": {"name": "WORK"}}).issues() == []    # none is allowed

    world = World(tmp_path)
    world.card.photo("A7V00001.ARW")
    world.settings.data["working_drive"] = {"name": "", "uuid": "", "path": str(tmp_path / "WORK")}
    world.settings.data["backup_drive"] = {"name": "", "uuid": "",
                                           "path": str(tmp_path / "WORK" / ".." / "WORK")}
    with pytest.raises(ConfigError, match="on the working drive"):
        world.engine.plan(world.engine.scan(world.card_root),
                          PlanOptions(mode="field_backup", to="backup"))
    world.engine.close()


def test_in_the_field_two_copies_of_the_card_as_it_is_make_it_safe(tmp_path):
    """A field backup onto the working drive, and the same card copied to the backup drive."""
    world = _world(tmp_path)
    world.import_card(mode="field_backup")
    assert _report(world)["safe"] is False                  # one drive is never enough
    world.copy_card()
    report = _report(world)
    assert report["safe"] is True and report["copies"] == 2
    world.engine.close()


def test_a_copy_on_the_backup_drive_alone_is_one_copy(tmp_path):
    world = _world(tmp_path)
    world.copy_card()
    report = _report(world)
    assert report["safe"] is False and report["copies"] == 0
    assert report["why"] == [{"code": "no_working_copy", "count": 3}]
    assert report["reasons"] == [
        "3 files are on the backup drive and were never brought onto the working drive"]
    world.engine.close()


def test_settings_of_an_earlier_version_become_one_backup_drive():
    """Before decision 34 there was an archive drive and an extra field backup drive."""
    old = {"working_drive": {"name": "WORK"},
           "archive_drives": [{"name": "OLD ARCHIVE", "uuid": "A-1"}, {"name": "SECOND"}],
           "extra_field_copy": {"enabled": False, "name": "SPARE"},
           "safe_to_format": {"rule": "archive", "trust_recorded_days": 3}}
    new = Settings(old)
    assert new["backup_drive"] == {"name": "OLD ARCHIVE", "uuid": "A-1", "path": ""}
    assert new["safe_to_format"] == {"trust_recorded_days": 3}
    assert "archive_drives" not in new.data and "extra_field_copy" not in new.data
    assert new.issues() == []

    # The extra drive wins when it was switched on: it is the one that got card copies.
    old["extra_field_copy"] = {"enabled": True, "name": "SPARE", "uuid": "E-1"}
    assert Settings(old)["backup_drive"] == {"name": "SPARE", "uuid": "E-1", "path": ""}
    # A backup drive chosen since is never replaced by an older setting.
    old["backup_drive"] = {"name": "CHOSEN"}
    assert Settings(old)["backup_drive"]["name"] == "CHOSEN"


def test_a_backup_drive_given_as_a_folder_is_known_when_it_is_away(tmp_path):
    """A copy on the backup drive must never be taken for the working copy, also when
    the backup drive is a folder path in the settings and is not connected."""
    folder = {"backup_drive": {"name": "", "uuid": "", "path": str(tmp_path / "BACKUP")}}
    world = _world(tmp_path, **folder)
    world.copy_card()                                       # on the backup drive only
    world.adapter.unplug("BACKUP")
    report = _report(world)
    assert report["copies"] == 0 and report["counts"]["never_imported"] == 3
    world.engine.close()

    both = _world(tmp_path / "both", **{"backup_drive": {
        "name": "", "uuid": "", "path": str(tmp_path / "both" / "BACKUP")}})
    both.import_card()
    both.copy_card()
    assert _report(both)["safe"] is True
    both.adapter.unplug("BACKUP")
    report = _report(both)
    assert report["safe"] is False and report["copies"] == 1
    assert report["why"] == [{"code": "backup_away", "count": 3}]
    both.engine.close()
