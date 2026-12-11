"""Project folders and the Videos Inbox.

Unless "Ask where to import" is on and a project is chosen for that import (see
test_import_into_project.py), an import never asks about a project and never writes in
a project folder. A project folder is made empty, on request, with its two folders.
Clips wait in the Videos Inbox.
"""

import shutil
from datetime import date

import pytest

from helpers import World
from muninn.config import DEFAULTS, Settings, deep_merge
from muninn.errors import ConfigError, DestinationExists, VolumeNotFound
from muninn.planner import preview_layout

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


def test_a_day_in_the_name_is_a_real_day_never_00(tmp_path):
    """`{dd}` in the name of a project folder used to come out as "00": no day was
    ever given to it. It is today, the first of another month, or the day asked for."""
    world = World(tmp_path, profile={"folders": {"month_folder": "{yyyy}-{mm}-{dd}-{project}"}})
    shown = world.engine.project_folder("Lisbon")                    # the test's today
    assert shown["name"] == "2026-12-05-Lisbon" and (shown["day"], shown["days"]) == (5, 31)
    other = world.engine.project_folder("Lisbon", "2026-11")         # not this month
    assert other["name"] == "2026-11-01-Lisbon" and (other["day"], other["days"]) == (1, 30)
    asked = world.engine.project_folder("Lisbon", "2026-11", day=28)
    assert asked["name"] == "2026-11-28-Lisbon" and asked["day"] == 28
    assert world.engine.project_folder("", "2026-12", day=9)["name"] == "2026-12-09"
    for wrong in (31, 32, -1):
        with pytest.raises(ConfigError):
            world.engine.project_folder("Lisbon", "2026-11", day=wrong)
    assert list(world.work.iterdir()) == []                          # asking wrote nothing

    made = world.engine.project_folder("Lisbon", "2026-12", create=True, day=9)
    assert made["name"] == "2026-12-09-Lisbon" and (world.work / made["name"] / "Videos").is_dir()
    # The folders of that month are found whatever their day, and no other month's.
    world.engine.project_folder("Sintra", "2026-11", create=True, day=30)
    porto = world.engine.project_folder("Porto", "2026-12", day=20)
    assert porto["existing"] == ["2026-12-09-Lisbon"] and porto["exists"] is False
    with pytest.raises(DestinationExists):
        world.engine.project_folder("Lisbon", "2026-12", create=True, day=9)
    assert world.engine.project_folder("Lisbon", "2026-12", day=10)["exists"] is False
    # The whole date in one word is a day too.
    world.engine.close()
    whole = World(tmp_path / "b", profile={"folders": {"month_folder": "{yyyymmdd} {project}"}})
    shown = whole.engine.project_folder("Lisbon", "2026-11", day=7)
    assert shown["name"] == "20261107 Lisbon" and shown["days"] == 30
    whole.engine.project_folder("Lisbon", "2026-11", create=True, day=7)
    assert whole.engine.project_folder("Porto", "2026-11")["existing"] == ["20261107 Lisbon"]
    whole.engine.close()


def test_a_name_with_no_day_asks_for_none(world):
    """The month folders of the first setup ("2026-12-00-Lisbon") stay as they were."""
    shown = world.engine.project_folder("Lisbon", "2026-12")
    assert shown["name"] == "2026-12-00-Lisbon" and (shown["day"], shown["days"]) == (0, 0)
    sent = world.engine.project_folder("Lisbon", "2026-12", day=9)     # a day nobody needs
    assert sent["name"] == "2026-12-00-Lisbon" and sent["day"] == 0


def test_the_two_folders_take_the_words_of_the_name(tmp_path):
    """`{project}` or a date typed in the name of the photos or the videos folder was
    made as it was typed, braces included."""
    world = World(tmp_path, profile={"folders": {
        "lightroom": "Photos/{yyyymmdd} {project} RAW", "project_videos": "{project}-Videos"}})
    shown = world.engine.project_folder("Lisbon", "2026-12", day=9)
    # The name has no day, one of its folders has: a day is asked for all the same.
    assert shown["name"] == "2026-12-00-Lisbon" and (shown["day"], shown["days"]) == (9, 31)
    assert shown["subfolders"] == ["2026-12-00-Lisbon/Photos/20261209 Lisbon RAW",
                                   "2026-12-00-Lisbon/Lisbon-Videos"]
    # With no word, what joined it to the rest is dropped.
    bare = world.engine.project_folder("", "2026-12", day=9)
    assert bare["subfolders"] == ["2026-12-00/Photos/20261209 RAW", "2026-12-00/Videos"]
    made = world.engine.project_folder("Lisbon", "2026-12", create=True, day=9)
    folder = world.work / made["name"]
    assert sorted(p.relative_to(folder).as_posix() for p in folder.rglob("*")) == [
        "Lisbon-Videos", "Photos", "Photos/20261209 Lisbon RAW"]
    assert not [p for p in world.work.rglob("*") if "{" in p.name]
    # A word that would leave the folder cannot.
    sly = world.engine.project_folder("../Up", "2026-12", day=9)
    assert all(rel.startswith(sly["name"] + "/") and ".." not in rel.split("/")
               for rel in sly["subfolders"])
    world.engine.close()


def test_the_settings_show_a_project_folder_as_it_would_be_made_today():
    settings = Settings({"folders": {"month_folder": "{yyyy}-{mm}-{dd} {project}",
                                     "lightroom": "{project} RAW"}})
    shown = preview_layout(settings, "Lisbon", date(2026, 12, 11))
    assert shown["project_folder"] == "2026-12-11 Lisbon"
    assert shown["project_subfolders"] == ["2026-12-11 Lisbon/Lisbon RAW",
                                           "2026-12-11 Lisbon/Videos"]
    # A project folder inside a folder is shown with the folder it lies in.
    inside = preview_layout(Settings(INSIDE), "Lisbon", date(2026, 12, 11))
    assert inside["project_folder"] == "2026/261211-Lisbon"
    assert inside["project_subfolders"] == ["2026/261211-Lisbon/Photos/RAW",
                                            "2026/261211-Lisbon/Videos"]


# ---- a project folder inside a folder ----------------------------------------------

# A folder per year, and the project folders inside it.
INSIDE = {"folders": {"month_folder": "{yyyy}/{yy}{mm}{dd}-{project}"}}


def _tree(root):
    return sorted(p.relative_to(root).as_posix() for p in root.rglob("*"))


def test_a_slash_in_the_name_puts_the_project_folder_inside_a_folder(tmp_path):
    """The "/" was taken out of the name: "{yyyy}/{yy}{mm}{dd}-{project}" made one folder
    called "2026 261205-Lisbon" at the top of the drive. It now makes the folder of
    the year when it is not there, and the project folder inside it."""
    world = World(tmp_path, profile=INSIDE)
    shown = world.engine.project_folder("Lisbon")                    # the test's today
    assert shown["name"] == "2026/261205-Lisbon" and shown["exists"] is False
    assert shown["subfolders"] == ["2026/261205-Lisbon/Photos/RAW", "2026/261205-Lisbon/Videos"]
    assert list(world.work.iterdir()) == []                          # asking wrote nothing

    made = world.engine.project_folder("Lisbon", create=True)
    assert made["created"] and _tree(world.work) == [
        "2026", "2026/261205-Lisbon", "2026/261205-Lisbon/Photos",
        "2026/261205-Lisbon/Photos/RAW", "2026/261205-Lisbon/Videos"]
    # The year's folder is there now. The next project goes next to the first one,
    # and nothing in the first is touched.
    (world.work / "2026/261205-Lisbon/Photos/RAW/kept.ARW").write_bytes(b"a kept photo")
    second = world.engine.project_folder("Porto", "2026-12", day=9)
    assert second["existing"] == ["2026/261205-Lisbon"] and second["exists"] is False
    made = world.engine.project_folder("Porto", "2026-12", day=9, create=True)
    assert made["existing"] == ["2026/261205-Lisbon", "2026/261209-Porto"]
    assert (world.work / "2026/261205-Lisbon/Photos/RAW/kept.ARW").read_bytes() == b"a kept photo"
    # Another month of that year is not this month's, and a name that is taken is refused.
    assert world.engine.project_folder("Faro", "2026-11")["existing"] == []
    with pytest.raises(DestinationExists):
        world.engine.project_folder("Lisbon", create=True)
    assert (world.work / "2026/261205-Lisbon/Photos/RAW/kept.ARW").read_bytes() == b"a kept photo"
    world.engine.close()


def test_the_word_cannot_add_a_folder_and_an_empty_one_leaves_the_date(tmp_path):
    world = World(tmp_path, profile=INSIDE)
    # With no word the folder is the date alone, still inside the year.
    assert world.engine.project_folder("", "2026-12", day=7)["name"] == "2026/261207"
    # Only the name of the settings says where a project folder lies: a "/" typed in
    # the word is not a folder, and ".." leads nowhere.
    assert world.engine.project_folder("Clients/Lisbon", "2026-12", day=7)["name"] \
        == "2026/261207-Clients Lisbon"
    sly = world.engine.project_folder("../../Outside", "2026-12", day=7, create=True)
    assert sly["name"].split("/")[0] == "2026" and ".." not in sly["name"].split("/")
    assert (world.work / sly["name"]).is_dir() and not (world.tmp / "Outside").exists()
    world.engine.close()

    # A folder above that is only the word is left out when there is no word, and a
    # project folder that would have no name at all is the month.
    by_word = World(tmp_path / "b", profile={"folders": {"month_folder": "{project}/{yyyy}-{mm}"}})
    assert by_word.engine.project_folder("Lisbon", "2026-12")["name"] == "Lisbon/2026-12"
    assert by_word.engine.project_folder("", "2026-12")["name"] == "2026-12"
    by_word.engine.close()
    by_year = World(tmp_path / "c", profile={"folders": {"month_folder": "{yyyy}/{project}"}})
    assert by_year.engine.project_folder("Lisbon", "2026-12")["name"] == "2026/Lisbon"
    assert by_year.engine.project_folder("", "2026-12")["name"] == "2026/2026-12"
    by_year.engine.close()


def test_project_folders_inside_a_folder_are_read_and_looked_in(tmp_path):
    """What the engine does with a project folder, it does with one that lies inside
    another folder: a clip moved to it is found again, one that Muninn made is not asked
    to be read, and one from before Muninn is read first."""
    world = World(tmp_path, profile=INSIDE)
    clip = _imported_clip(world)
    made = world.engine.project_folder("Polynesia", "2026-12", create=True)
    home = world.work / made["subfolders"][1] / "Moorea dive.MP4"
    shutil.move(clip, home)
    assert world.engine.reconcile()["moved"] == 1
    row = world.engine.ledger.db.execute("SELECT rel FROM copies WHERE role='working'").fetchone()
    assert row["rel"] == "2026/261205-Polynesia/Videos/Moorea dive.MP4"
    assert world.engine.unread_folders() == []

    # A project folder from before Muninn, in last year's folder: read once, by its path.
    old = world.work / "2025/250614-Tahiti/Photos/RAW/DSC00009.ARW"
    old.parent.mkdir(parents=True)
    old.write_bytes(b"a photo from before" * 500)
    # A folder that only has the look of one, where the name does not put it, is not one.
    stray = world.work / "Clients/250614-Tahiti/DSC00010.ARW"
    stray.parent.mkdir(parents=True)
    stray.write_bytes(b"somebody else's photo" * 500)
    assert world.engine.unread_folders() == ["2025/250614-Tahiti"]
    assert world.engine.learn_working_drive()["added"] == 1
    assert world.engine.unread_folders() == []
    world.engine.close()


def test_a_project_folder_made_under_an_earlier_name_is_still_looked_in(tmp_path):
    """The name of the project folders was changed in the settings. The folders made
    before no longer have the look of one, but the ledger remembers them: a photo moved
    into one of them afterwards is found, not reported as missing."""
    world = World(tmp_path)
    clip = _imported_clip(world)
    old = world.engine.project_folder("Polynesia", "2026-12", create=True)
    assert old["name"] == "2026-12-00-Polynesia"

    world.settings = Settings(deep_merge(world.settings.to_json(), INSIDE))
    world.restart()                                         # the same drive and ledger
    assert world.engine.project_folder("Lisbon")["existing"] == []
    shutil.move(clip, world.work / old["subfolders"][1] / clip.name)
    assert world.engine.reconcile() == {"checked": 1, "moved": 1, "cleared": 0, "missing": 0,
                                        "back": 0}
    world.engine.close()


def test_a_name_that_keeps_all_project_folders_in_one_folder(tmp_path):
    """"Projects/..." with nothing between braces in the folder above works too, and
    the inboxes and the card backups are never taken for a project folder, whatever
    the name of the settings matches."""
    world = World(tmp_path, profile={"folders": {"month_folder": "Projects/{yyyy}-{mm} {project}"}})
    made = world.engine.project_folder("Lisbon", "2026-12", create=True)
    assert made["name"] == "Projects/2026-12 Lisbon" and (world.work / made["name"] / "Videos").is_dir()
    assert world.engine.project_folder("Porto", "2026-12")["existing"] == ["Projects/2026-12 Lisbon"]
    world.engine.close()

    loose = World(tmp_path / "b", profile={"folders": {"month_folder": "{project}"}})
    _imported_clip(loose)                                   # fills the Videos Inbox
    loose.import_card(mode="field_backup")                  # and the card backups
    loose.engine.project_folder("Lisbon", "2026-12", create=True)
    names = loose.engine._month_folders(loose.work)
    assert names == ["Lisbon", "Photos Inbox", "Videos Inbox"]
    loose.engine.close()


# ---- more folders in every new project folder --------------------------------------

def test_the_folders_the_settings_add_are_made_in_every_new_project_folder(tmp_path):
    """`folders.project_extra`: each line is one more empty folder of a new project
    folder. It takes the words of the name, and a "/" for a folder inside another."""
    world = World(tmp_path, profile={"folders": {"project_extra": [
        "Exports", "Photos/Edits", "{project} Audio", "  ", "{yyyymmdd} Notes"]}})
    shown = world.engine.project_folder("Lisbon", "2026-12", day=9)
    # One of them holds a day: a day is asked for, as for the two folders.
    assert shown["name"] == "2026-12-00-Lisbon" and (shown["day"], shown["days"]) == (9, 31)
    assert shown["subfolders"] == [
        "2026-12-00-Lisbon/Photos/RAW", "2026-12-00-Lisbon/Videos", "2026-12-00-Lisbon/Exports",
        "2026-12-00-Lisbon/Photos/Edits", "2026-12-00-Lisbon/Lisbon Audio",
        "2026-12-00-Lisbon/20261209 Notes"]
    assert list(world.work.iterdir()) == []                          # asking wrote nothing

    made = world.engine.project_folder("Lisbon", "2026-12", create=True, day=9)
    assert _tree(world.work / made["name"]) == [
        "20261209 Notes", "Exports", "Lisbon Audio", "Photos", "Photos/Edits", "Photos/RAW",
        "Videos"]
    assert not [p for p in world.work.rglob("*") if p.is_file()]     # folders, and nothing in them
    # With no word, what joined it to the rest is dropped.
    bare = world.engine.project_folder("", "2026-12", day=9)
    assert bare["subfolders"][2:] == ["2026-12-00/Exports", "2026-12-00/Photos/Edits",
                                      "2026-12-00/Audio", "2026-12-00/20261209 Notes"]
    world.engine.close()


def test_a_folder_named_twice_is_made_once_and_one_that_is_only_the_word_can_be_none(tmp_path):
    world = World(tmp_path, profile={"folders": {"project_extra": [
        "Videos", "Exports", "exports/", "Exports", "{project}"]}})
    shown = world.engine.project_folder("Lisbon", "2026-12")
    assert shown["subfolders"] == [
        "2026-12-00-Lisbon/Photos/RAW", "2026-12-00-Lisbon/Videos", "2026-12-00-Lisbon/Exports",
        "2026-12-00-Lisbon/exports", "2026-12-00-Lisbon/Lisbon"]
    # No word: the line that is only the word gives no folder, and the rest is made.
    made = world.engine.project_folder("", "2026-12", create=True)
    assert all(rel.startswith("2026-12-00/") for rel in made["subfolders"])
    assert {p.name.lower() for p in (world.work / "2026-12-00").iterdir()} == {
        "photos", "videos", "exports"}
    world.engine.close()


def test_a_project_folder_that_exists_is_given_no_folder_later(tmp_path):
    """Folders are added to the settings after project folders were made: those are
    not touched. Only a new project folder gets them."""
    world = World(tmp_path)
    old = world.engine.project_folder("Lisbon", "2026-12", create=True)
    before = _tree(world.work)
    world.settings = Settings(deep_merge(world.settings.to_json(),
                                         {"folders": {"project_extra": ["Exports"]}}))
    world.restart()
    with pytest.raises(DestinationExists):
        world.engine.project_folder("Lisbon", "2026-12", create=True)
    assert _tree(world.work) == before and not (world.work / old["name"] / "Exports").exists()
    new = world.engine.project_folder("Porto", "2026-12", create=True)
    assert (world.work / new["name"] / "Exports").is_dir()
    world.engine.close()


def test_a_line_that_would_leave_the_project_folder_makes_no_folder(tmp_path):
    """The settings check refuses "..". A settings file written by hand can still hold
    it: such a line is passed over, and nothing is made outside the project folder."""
    world = World(tmp_path, profile={"folders": {"project_extra": [
        "../Beside", "../../Outside", "Kept/../../Up", "/Exports", "{nonsense}"]}})
    made = world.engine.project_folder("Lisbon", "2026-12", create=True)
    assert made["subfolders"] == ["2026-12-00-Lisbon/Photos/RAW", "2026-12-00-Lisbon/Videos",
                                  "2026-12-00-Lisbon/Exports"]
    assert _tree(world.work) == ["2026-12-00-Lisbon", "2026-12-00-Lisbon/Exports",
                                 "2026-12-00-Lisbon/Photos", "2026-12-00-Lisbon/Photos/RAW",
                                 "2026-12-00-Lisbon/Videos"]
    assert not [p for p in world.tmp.rglob("*") if p.name in ("Beside", "Outside", "Up")]
    world.engine.close()


def test_a_clip_moved_into_one_of_the_added_folders_is_still_known(tmp_path):
    world = World(tmp_path, profile={"folders": {"project_extra": ["Exports"]}})
    clip = _imported_clip(world)
    made = world.engine.project_folder("Polynesia", "2026-12", create=True)
    shutil.move(clip, world.work / made["name"] / "Exports" / clip.name)
    assert world.engine.reconcile()["moved"] == 1
    world.engine.close()


def test_the_settings_show_each_added_folder_line_for_line():
    settings = Settings({"folders": {"month_folder": "{yyyy}/{yy}{mm}{dd}-{project}",
                                     "project_extra": ["Exports", "", "{project} Audio", "../x"]}})
    shown = preview_layout(settings, "Lisbon", date(2026, 12, 11))
    # The two folders stay the two: a screen shows the added ones on lines of their own.
    assert shown["project_subfolders"] == ["2026/261211-Lisbon/Photos/RAW",
                                           "2026/261211-Lisbon/Videos"]
    assert shown["project_extra"] == ["2026/261211-Lisbon/Exports", "",
                                      "2026/261211-Lisbon/Lisbon Audio", ""]
    off = Settings({"folders": {"project_folders": False, "project_extra": ["Exports"]}})
    assert preview_layout(off, "Lisbon", date(2026, 12, 11))["project_extra"] == []
    # What is saved keeps no empty line.
    assert settings.tidy()["folders"]["project_extra"] == ["Exports", "{project} Audio", "../x"]
    assert Settings({})["folders"]["project_extra"] == []


# ---- words of your own ----------------------------------------------------------------

# The template of someone Pierre works with, as he wrote it, braces in capitals.
TEMPLATE = {"folders": {
    "month_folder": "{YY}{MM}{DD}_{PROJECT}_{XX-LOCATION}_{XXX-OFFICE}_{SITE}",
    "lightroom": "RAW_{YY}{MM}{DD}_{PROJECT}_{XX-LOCATION}_{XXX-OFFICE}_{SITE}",
    "project_videos": "VIDEO",
    "project_extra": ["EXPORTS", "PROJECT FILES/EDIT", "PROJECT FILES/MUSIC", "PROJECT FILES/SFX",
                      "PROJECT FILES/VFX", "PROJECT FILES/VO"],
    "project_words": [{"name": "XX-LOCATION", "example": "XX-COUNTRY"},
                      {"name": "{xxx-office}", "example": "XXX-OFFICE"}, {"name": "site"}]}}
WORDS = {"xx-location": "PT-PORTUGAL", "xxx-office": "LIS-HQ", "site": "Belem"}


def test_a_template_with_words_of_your_own_is_made_as_written(tmp_path):
    world = World(tmp_path, profile=TEMPLATE)
    assert world.settings.issues() == []
    asked = world.engine.project_folder("Lisbon", "2026-12", day=11)
    assert [w["name"] for w in asked["words"]] == ["xx-location", "xxx-office", "site"]
    assert asked["words"][0] == {"name": "xx-location", "example": "XX-COUNTRY", "value": ""}
    assert list(world.work.iterdir()) == []                          # asking wrote nothing
    made = world.engine.project_folder("Lisbon", "2026-12", day=11, words=WORDS, create=True)
    name = "261211_Lisbon_PT-PORTUGAL_LIS-HQ_Belem"
    assert made["name"] == name
    assert _tree(world.work / name) == [
        "EXPORTS", "PROJECT FILES", "PROJECT FILES/EDIT", "PROJECT FILES/MUSIC", "PROJECT FILES/SFX",
        "PROJECT FILES/VFX", "PROJECT FILES/VO", "RAW_" + name, "VIDEO"]
    world.engine.close()


def test_the_words_are_offered_again_and_a_word_left_empty_is_dropped(tmp_path):
    world = World(tmp_path, profile=TEMPLATE)
    world.engine.project_folder("Lisbon", "2026-12", day=11, words=WORDS, create=True)
    # The next folder starts with what was typed the last time.
    nxt = world.engine.project_folder("Porto", "2026-12", day=12)
    assert [w["value"] for w in nxt["words"]] == ["PT-PORTUGAL", "LIS-HQ", "Belem"]
    assert nxt["name"] == "261212_Porto_PT-PORTUGAL_LIS-HQ_Belem"
    # Sent, the words are what is sent: one left empty is dropped with its "_".
    part = world.engine.project_folder("Faro", "2026-12", day=13, create=True,
                                       words={"xx-location": "PT-PORTUGAL", "site": "Old town"})
    assert part["name"] == "261213_Faro_PT-PORTUGAL_Old town"
    assert part["subfolders"][0] == part["name"] + "/RAW_261213_Faro_PT-PORTUGAL_Old town"
    # A word cannot add a folder or leave the drive.
    sly = world.engine.project_folder("X", "2026-12", day=14, words={"site": "../a/b"})
    assert "/" not in sly["name"] and ".." not in sly["name"]
    # Every one of them is found again, whatever words it was made with.
    assert world.engine.project_folder("Y", "2026-12")["existing"] == [
        "261211_Lisbon_PT-PORTUGAL_LIS-HQ_Belem", "261213_Faro_PT-PORTUGAL_Old town"]
    world.engine.close()


def test_a_clip_moved_to_a_folder_with_words_is_still_known(tmp_path):
    world = World(tmp_path, profile=TEMPLATE)
    clip = _imported_clip(world)
    made = world.engine.project_folder("Moorea", "2026-12", words=WORDS, create=True)
    shutil.move(clip, world.work / made["name"] / "VIDEO" / clip.name)
    assert world.engine.reconcile()["moved"] == 1
    assert world.engine.unread_folders() == []
    world.engine.close()


def test_braces_are_read_whatever_their_case():
    settings = Settings({"folders": {"month_folder": "{YYYY}-{Mm}-{DD} {Project}"}})
    assert settings.issues() == [i for i in settings.issues() if i["field"] == "working_drive"]
    shown = preview_layout(settings, "Lisbon", date(2026, 12, 11))
    assert shown["project_folder"] == "2026-12-11 Lisbon"


def test_the_words_of_your_own_are_checked():
    def fields(*words, month_folder="{yyyy}-{mm} {project}"):
        return [(i["field"], i["code"]) for i in Settings({
            "working_drive": {"name": "X"},
            "folders": {"month_folder": month_folder, "project_words": list(words)}}).issues()]
    assert fields({"name": "location"}, {"name": "XX-Office", "example": "XXX"}, {"name": ""}) == []
    assert fields({"name": "my word"}, {"name": "project"}, {"name": "yyyy"}, {"name": "9lives"},
                  {"name": "location"}, {"name": "location"}) == [
        ("folders.project_words.0", "word"), ("folders.project_words.1", "word"),
        ("folders.project_words.2", "word"), ("folders.project_words.3", "word"),
        ("folders.project_words.5", "word")]
    # A word of the name must be one Muninn knows: a word of your own, once it is listed.
    assert fields(month_folder="{yyyy}-{mm} {site}") == [("folders.month_folder", "pattern")]
    assert fields({"name": "site"}, month_folder="{yyyy}-{mm} {site}") == []
    # The settings that are saved keep no word with no name.
    kept = Settings({"folders": {"project_words": [{"name": " Site "}, {"name": ""}]}}).tidy()
    assert kept["folders"]["project_words"] == [{"name": "site", "example": ""}]


def test_the_settings_show_a_word_of_your_own_by_its_example():
    settings = Settings(TEMPLATE)
    shown = preview_layout(settings, "Lisbon", date(2026, 12, 11))
    assert shown["project_folder"] == "261211_Lisbon_XX-COUNTRY_XXX-OFFICE_SITE"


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
    # The two folders of a project folder take the words of its name, and no other.
    assert fields(lightroom="Photos/{project} RAW", project_videos="{yyyy} Videos") == []
    assert fields(lightroom="Photos/{place}") == ["folders.lightroom"]
    assert fields(project_videos="{card_name}") == ["folders.project_videos"]
    # More folders of a project folder: each line is checked on its own, and a line
    # left empty is no mistake.
    assert fields(project_extra=["Exports", "", "Photos/Edits", "{yyyy} {project}"]) == []
    assert fields(project_extra=["Exports", "../Up", "{card_name}", "{"]) == [
        "folders.project_extra.1", "folders.project_extra.2", "folders.project_extra.3"]
    assert fields(project_extra="Exports") == ["folders.project_extra"]
    # A "/" in the name of a project folder puts it inside a folder. ".." does not.
    assert fields(month_folder="{yyyy}/{yy}{mm}{dd}-{project}") == []
    assert fields(month_folder="{yyyy}/../{project}") == ["folders.month_folder"]


def test_the_command_line_takes_its_data_folder_from_the_same_variable_as_the_window(tmp_path, monkeypatch):
    """A trial sets MUNINN_DATA_DIR for the window. The command line must go to the
    same folder, or a check meant for scratch folders opens the real ledger."""
    from muninn.cli import build_parser

    monkeypatch.delenv("MUNINN_DATA_DIR", raising=False)
    assert build_parser().parse_args(["settings"]).data_dir is None
    monkeypatch.setenv("MUNINN_DATA_DIR", str(tmp_path / "data"))
    assert build_parser().parse_args(["settings"]).data_dir == str(tmp_path / "data")
    assert build_parser().parse_args(["--data-dir", "/x", "settings"]).data_dir == "/x"
