"""Project folders and the Videos Inbox.

An import never asks about a project and never writes in a project folder. A project
folder is made empty, on request, with its two folders. Clips wait in the Videos Inbox.
"""

import shutil

import pytest

from helpers import World
from muninn.config import DEFAULTS, Settings
from muninn.errors import ConfigError, DestinationExists, VolumeNotFound

VIDEOS = "Videos Inbox/To Organize"


def _imported_clip(world):
    world.card.sony_clip("C0001.MP4", "2026-12-04T10:00:00")
    scan, _, result = world.import_card()
    assert result["state"] == "completed"
    return world.work / VIDEOS / "2026-12-04/20261204-C0001.MP4"


# ---- making one ------------------------------------------------------------------

def test_a_project_folder_is_made_empty_with_its_two_folders(world):
    shown = world.engine.project_folder("Polynesia", "2026-12")
    assert shown["name"] == "2026-12-00-Polynesia" and shown["created"] is False
    assert world.files_under(world.work) == [] and not (world.work / shown["name"]).exists()

    made = world.engine.project_folder("Polynesia", "2026-12", create=True)
    assert made["created"] and made["subfolders"] == [
        "2026-12-00-Polynesia/Photos/RAW", "2026-12-00-Polynesia/Videos"]
    folder = world.work / "2026-12-00-Polynesia"
    assert sorted(p.relative_to(folder).as_posix() for p in folder.rglob("*")) == [
        "Photos", "Photos/RAW", "Videos"]


def test_a_second_project_in_the_same_month_sits_next_to_the_first(world):
    """The case that had no answer before: Lisbon exists, and the next card is another
    project of the same month."""
    world.engine.project_folder("Lisbon", "2026-01", create=True)
    (world.work / "2026-01-00-Lisbon/Photos/RAW/kept.ARW").write_bytes(b"a kept photo")
    second = world.engine.project_folder("Porto", "2026-01")
    assert second["existing"] == ["2026-01-00-Lisbon"] and second["exists"] is False
    made = world.engine.project_folder("Porto", "2026-01", create=True)
    assert made["existing"] == ["2026-01-00-Lisbon", "2026-01-00-Porto"]
    assert (world.work / "2026-01-00-Lisbon/Photos/RAW/kept.ARW").read_bytes() == b"a kept photo"


def test_a_name_that_is_taken_is_refused_and_nothing_in_it_is_touched(world):
    folder = world.work / "2026-12-00-Polynesia"
    (folder / "Mine").mkdir(parents=True)
    (folder / "Mine/notes.txt").write_text("my own file")
    assert world.engine.project_folder("Polynesia", "2026-12")["exists"] is True
    with pytest.raises(DestinationExists):
        world.engine.project_folder("Polynesia", "2026-12", create=True)
    assert world.files_under(folder) == ["Mine/notes.txt"]          # no folder added either
    assert not (folder / "Photos").exists()


def test_the_project_is_optional_and_cannot_leave_the_drive(world):
    assert world.engine.project_folder("", "2026-12")["name"] == "2026-12-00"
    assert world.engine.project_folder("   ", "2026-12")["name"] == "2026-12-00"
    sly = world.engine.project_folder("../../Outside", "2026-12", create=True)
    assert "/" not in sly["name"] and (world.work / sly["name"]).is_dir()
    assert not (world.tmp / "Outside").exists()
    with pytest.raises(ConfigError):
        world.engine.project_folder("X", "2026-13")
    with pytest.raises(ConfigError):
        world.engine.project_folder("X", "last month")


def test_with_no_month_given_it_is_this_month(world):
    shown = world.engine.project_folder("Lisbon")                    # the test's today
    assert shown["name"] == "2026-12-00-Lisbon" and shown["month"] == "2026-12"
    # The months a screen offers: the last six, this one, the next three. A month asked
    # for outside of them is offered too.
    assert shown["months"] == ["2026-06", "2026-07", "2026-08", "2026-09", "2026-10", "2026-11",
                               "2026-12", "2027-01", "2027-02", "2027-03"]
    assert world.engine.project_folder("Lisbon", "2025-01")["months"][0] == "2025-01"


def test_it_needs_the_working_drive(world):
    world.adapter.unplug("WORK")
    with pytest.raises(VolumeNotFound):
        world.engine.project_folder("Lisbon", "2026-12", create=True)


def test_the_two_folders_are_the_two_settings_and_nothing_else(tmp_path):
    """A videos folder that was renamed used to leave "Videos/To Organize" behind, in a
    list of its own. A project folder now gets exactly the two folders of the settings."""
    world = World(tmp_path, profile={"folders": {"project_videos": "Footage", "lightroom": "Stills"}})
    made = world.engine.project_folder("Lisbon", "2026-12", create=True)
    assert made["subfolders"] == ["2026-12-00-Lisbon/Stills", "2026-12-00-Lisbon/Footage"]
    folder = world.work / "2026-12-00-Lisbon"
    assert sorted(p.name for p in folder.iterdir()) == ["Footage", "Stills"]
    assert "new_month_subfolders" not in DEFAULTS["folders"] and "videos" not in DEFAULTS["folders"]
    world.engine.close()


def test_with_project_folders_switched_off_none_can_be_made(tmp_path):
    world = World(tmp_path, profile={"folders": {"project_folders": False}})
    with pytest.raises(ConfigError):
        world.engine.project_folder("Lisbon", "2026-12")
    with pytest.raises(ConfigError):
        world.engine.project_folder("Lisbon", "2026-12", create=True)
    assert world.files_under(world.work) == [] and list(world.work.iterdir()) == []
    # Clips arrive in the Videos Inbox all the same.
    assert _imported_clip(world).is_file()
    world.engine.close()


def test_a_folder_muninn_made_is_not_asked_to_be_read_first(world):
    """A project folder is empty when it is made. The files that arrive in it later are
    ones Muninn imported: the next import must not ask to read the working drive."""
    clip = _imported_clip(world)
    made = world.engine.project_folder("Polynesia", "2026-12", create=True)
    shutil.move(clip, world.work / made["subfolders"][1] / clip.name)
    assert world.engine.unread_folders() == []
    world.card.sony_clip("C0002.MP4", "2026-12-05T10:00:00")
    plan = world.engine.plan(world.engine.scan(world.card_root))
    assert plan.ready and [n["type"] for n in plan.needs] == []


# ---- the Videos Inbox ------------------------------------------------------------

def test_a_clip_moved_to_its_project_is_still_known_as_imported(world):
    clip = _imported_clip(world)
    made = world.engine.project_folder("Polynesia", "2026-12", create=True)
    home = world.work / made["subfolders"][1] / "Moorea dive.MP4"
    shutil.move(clip, home)
    assert world.engine.reconcile()["moved"] == 1
    plan = world.engine.plan(world.engine.scan(world.card_root))
    assert [(i.status, i.action) for i in plan.items if i.kind == "video"] == [("imported", "skip")]


def test_with_no_project_folders_a_moved_clip_is_looked_for_in_every_folder(tmp_path):
    """With project folders switched off, a file that left an inbox can be anywhere on
    the working drive. It is found by its content in any folder at the top of the
    drive, and a copy of the card in Card Backups is never taken for it."""
    world = World(tmp_path, profile={"folders": {"project_folders": False}})
    clip = _imported_clip(world)
    world.import_card(mode="field_backup")                  # the same clip, in Card Backups
    home = world.work / "Clients/Dive shop/final.MP4"
    home.parent.mkdir(parents=True)
    shutil.move(clip, home)
    assert world.engine.reconcile()["moved"] == 1
    row = world.engine.ledger.db.execute(
        "SELECT rel FROM copies WHERE role='working'").fetchone()
    assert row["rel"] == "Clients/Dive shop/final.MP4"
    world.engine.close()

    # With project folders on, only the inboxes and the project folders are looked at.
    strict = World(tmp_path / "strict")
    clip = _imported_clip(strict)
    elsewhere = strict.work / "Clients/final.MP4"
    elsewhere.parent.mkdir(parents=True)
    shutil.move(clip, elsewhere)
    assert strict.engine.reconcile()["missing"] == 1
    strict.engine.close()


def test_the_home_screen_is_told_how_many_clips_wait(world):
    """Counted from what is in the folder now: a clip moved to its project no longer waits."""
    clip = _imported_clip(world)
    world.card.sony_clip("C0002.MP4", "2026-12-06T09:00:00")
    world.import_card()
    waiting = world.engine.overview()["videos_inbox"]
    assert waiting == {"path": VIDEOS, "photos": 0, "videos": 2, "others": 0,
                       "from": "2026-12-04", "to": "2026-12-06"}
    made = world.engine.project_folder("Polynesia", "2026-12", create=True)
    shutil.move(clip, world.work / made["subfolders"][1] / clip.name)
    assert world.engine.overview()["videos_inbox"]["videos"] == 1
    world.adapter.unplug("WORK")
    assert world.engine.overview()["videos_inbox"] is None


def test_clips_that_were_in_the_videos_inbox_before_muninn_are_read_first(world):
    """The Videos Inbox is one of the folders Muninn reads once, like the Photos Inbox."""
    old = world.work / VIDEOS / "2026-11-30/old clip.MP4"
    old.parent.mkdir(parents=True)
    old.write_bytes(b"a clip from before" * 500)
    assert world.engine.unread_folders() == ["Videos Inbox"]
    assert world.engine.learn_working_drive()["added"] == 1
    assert world.engine.unread_folders() == []


# ---- settings written before -----------------------------------------------------

def test_older_settings_are_read_into_the_new_folders():
    old = Settings({"folders": {"videos": "Videos/To Organize", "not_picked": "Photos/Not picked",
                                "new_month_subfolders": ["Photos/RAW", "Videos/To Organize"]}})
    folders = old["folders"]
    assert folders["project_videos"] == "Videos" and folders["to_organize"] == "To Organize"
    assert folders["videos_inbox"] == "Videos Inbox" and folders["project_folders"] is True
    assert not {"videos", "new_month_subfolders", "not_picked"} & set(folders)
    assert old.problems() == ["no working drive is set"]

    renamed = Settings({"folders": {"videos": "Footage/Unsorted/Raw"}})["folders"]
    assert renamed["project_videos"] == "Footage" and renamed["to_organize"] == "Unsorted/Raw"
    # A setting typed since then wins over what the old one would give.
    kept = Settings({"folders": {"videos": "Footage", "project_videos": "Clips"}})["folders"]
    assert kept["project_videos"] == "Clips" and kept["to_organize"] == "To Organize"


def test_the_new_folder_settings_are_checked():
    def fields(**folders):
        return [i["field"] for i in Settings({"working_drive": {"name": "X"},
                                              "folders": folders}).issues()]
    assert fields() == []
    assert fields(videos_inbox="") == ["folders.videos_inbox"]
    assert fields(to_organize=" ") == ["folders.to_organize"]
    assert fields(project_videos="../up") == ["folders.project_videos"]
    assert fields(project_folders="yes") == ["folders.project_folders"]
