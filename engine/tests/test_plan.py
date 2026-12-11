"""Where things go: picks, the Videos Inbox, names. A plan writes nothing."""

import pytest

from helpers import World
from muninn.errors import NeedsAnswer
from muninn.planner import PlanOptions

CULL = "Photos Inbox/To Cull"
IMPORT = "Photos Inbox/To Import"
VIDEOS = "Videos Inbox/To Organize"


def _plan(world, **options):
    scan = world.engine.scan(world.card_root)
    return world.engine.plan(scan, PlanOptions(**options))


def _dest(plan):
    return {i.rel.rsplit("/", 1)[-1]: i.dest_rel for i in plan.items if i.action == "copy"}


# ---- picks -----------------------------------------------------------------------

def test_marks_on_the_card_lead_to_one_question(world):
    world.month()
    world.card.photo("A7V00001.ARW", rating=2)
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    plan = _plan(world)
    assert plan.needs == [{"type": "already_culled", "picks": 1}]
    with pytest.raises(NeedsAnswer):
        world.engine.run(plan)


def test_no_marks_no_question(world):
    world.card.photo("A7V00001.ARW")
    assert _plan(world).ready


def test_already_culled_sends_picks_to_to_import_and_the_rest_to_to_cull(world):
    """Marked photos go straight into To Import, with no month folder inside."""
    world.card.photo("A7V00001.ARW", rating=2)
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    plan = _plan(world, already_culled=True)
    assert plan.ready
    assert _dest(plan) == {
        "A7V00001.ARW": f"{IMPORT}/20261204-A7V00001.ARW",
        "A7V00002.ARW": f"{CULL}/20261204-A7V00002.ARW"}
    assert set(_dest(_plan(world, already_culled=False)).values()) == {
        f"{CULL}/20261204-A7V00001.ARW", f"{CULL}/20261204-A7V00002.ARW"}


def test_picks_can_be_filed_by_month_inside_to_import(tmp_path):
    """The setting `import.picks_by_month` files the marked photos by month inside To
    Import. The month is named alone, with no project: nothing is asked, and a project
    folder that is on the drive changes nothing."""
    world = World(tmp_path, profile={"import": {"picks_by_month": True}})
    world.card.photo("A7V00001.ARW", rating=2)
    plan = _plan(world, already_culled=True)
    assert plan.ready
    assert _dest(plan) == {"A7V00001.ARW": f"{IMPORT}/2026-12-00/20261204-A7V00001.ARW"}
    world.month()
    assert _dest(_plan(world, already_culled=True)) == _dest(plan)
    world.engine.close()


def test_every_kind_of_mark_makes_a_pick_and_a_reject_never_does(world):
    world.month()
    c = world.card
    c.photo("STAR.ARW", "2026-12-04T10:00:01.000", rating=1)
    c.photo("LABEL.ARW", "2026-12-04T10:00:02.000", label="Red")
    c.photo("FLAG.ARW", "2026-12-04T10:00:03.000")
    c.xmp("FLAG.ARW", pick=1)
    c.photo("SIDECAR.ARW", "2026-12-04T10:00:04.000")
    c.xmp("SIDECAR.ARW", rating=3)
    c.photo("LOCKED.ARW", "2026-12-04T10:00:05.000")
    world.adapter.protected.add("LOCKED.ARW")
    c.photo("REJECT.ARW", "2026-12-04T10:00:06.000", rating=5)
    c.xmp("REJECT.ARW", rating=-1)
    c.photo("PLAIN.ARW", "2026-12-04T10:00:07.000", rating=0)

    plan = _plan(world, already_culled=True)

    picks = {i.rel.rsplit("/", 1)[-1]: i.pick_reasons for i in plan.items if i.is_pick}
    assert picks == {"STAR.ARW": ["1 star"], "LABEL.ARW": ["label Red"], "FLAG.ARW": ["flagged"],
                     "SIDECAR.ARW": ["3 stars"], "LOCKED.ARW": ["protected in camera"]}
    assert plan.summary["photo_shots_with_marks"] == 5 and plan.summary["to_import"] == 5
    assert plan.summary["to_cull"] == 2


def test_the_pick_rules_come_from_the_settings(tmp_path):
    world = World(tmp_path, profile={"picks": {"stars_min": 3, "color_labels": False}})
    world.card.photo("A.ARW", "2026-12-04T10:00:01.000", rating=2)
    world.card.photo("B.ARW", "2026-12-04T10:00:02.000", label="Red")
    assert _plan(world).ready            # nothing counts as a pick, so nothing is asked
    world.engine.close()


# ---- what travels together -------------------------------------------------------

def test_a_raw_its_jpeg_and_its_sidecars_keep_one_name(world):
    c = world.card
    c.photo("A7V00001.ARW")
    c.photo("A7V00001.JPG")
    c.xmp("A7V00001.ARW", rating=0)
    (world.card_root / "DCIM/100MSDCF/A7V00001.acr").write_bytes(b"mask data")
    world.import_card()
    assert world.files_under(world.work) == [
        f"{CULL}/20261204-A7V00001.ARW", f"{CULL}/20261204-A7V00001.JPG",
        f"{CULL}/20261204-A7V00001.acr", f"{CULL}/20261204-A7V00001.xmp"]


def test_the_sony_clip_note_gives_the_time_and_stays_on_the_card(world):
    world.month()
    world.card.sony_clip("C0001.MP4", "2026-12-04T23:30:00")     # 09:30 the next day in UTC
    plan = _plan(world)
    (clip,) = [i for i in plan.items if i.kind == "video"]
    assert clip.capture.startswith("2026-12-04T23:30:00")        # the camera's own clock wins
    assert _dest(plan) == {
        "C0001.MP4": f"{VIDEOS}/2026-12-04/20261204-C0001.MP4"}


def test_the_clip_note_is_kept_when_the_settings_say_so(tmp_path):
    world = World(tmp_path, profile={"names": {"keep_clip_xml": True}})
    world.month()
    world.card.sony_clip("C0001.MP4")
    assert sorted(_dest(_plan(world)).values()) == [
        f"{VIDEOS}/2026-12-04/20261204-C0001.MP4",
        f"{VIDEOS}/2026-12-04/20261204-C0001M01.XML"]
    world.engine.close()


def test_proxies_thumbnails_and_camera_housekeeping_are_not_imported(world):
    world.month()
    world.card.gopro_clip()
    world.card.sony_clip()
    world.card.housekeeping()
    plan = _plan(world)
    assert sorted(_dest(plan)) == ["C0012.MP4", "GX011519.MP4"]
    assert plan.summary["other_files_on_card"] >= 6 and plan.summary["unrecognised"] == 0


# ---- names -----------------------------------------------------------------------

def test_a_name_that_already_starts_with_a_date_gets_no_second_one(world):
    world.card.photo("20261204-Moorea.ARW")
    world.card.photo("20261203_Tahiti.ARW", "2026-12-04T10:00:01.000")
    assert _dest(_plan(world)) == {"20261204-Moorea.ARW": f"{CULL}/20261204-Moorea.ARW",
                                   "20261203_Tahiti.ARW": f"{CULL}/20261203_Tahiti.ARW"}


def test_two_cameras_with_the_same_file_name_both_arrive(world):
    world.card.photo("DSC00001.ARW", serial="BODY-A")
    world.card.photo("DSC00001.ARW", "2026-12-04T11:00:00.000", folder="DCIM/101MSDCF",
                     serial="BODY-B")
    plan = _plan(world)
    assert sorted(i.dest_rel for i in plan.items) == [f"{CULL}/20261204-DSC00001-2.ARW",
                                                      f"{CULL}/20261204-DSC00001.ARW"]
    assert plan.summary["renamed_for_conflict"] == 1


def test_a_file_without_a_date_uses_its_file_time_and_says_so(world):
    path = world.card_root / "DCIM/100MSDCF/NODATE.JPG"
    path.parent.mkdir(parents=True)
    path.write_bytes(b"no metadata at all" * 50)
    import os
    from datetime import datetime
    stamp = datetime(2026, 11, 29, 15, 30).timestamp()    # 15:30 on the card's clock
    os.utime(path, (stamp, stamp))
    plan = _plan(world)
    (item,) = plan.items
    assert item.dest_rel == f"{CULL}/20261129-NODATE.JPG"
    assert item.warnings == ["no date in the file: the file's own time is used"]


# ---- the Videos Inbox ------------------------------------------------------------

def test_clips_go_to_the_videos_inbox_and_nothing_is_asked(world):
    """A clip arrives in Videos Inbox / To Organize / its day. No project is asked for,
    whether the drive has no project folder, one, or two of the same month."""
    world.card.sony_clip("C0001.MP4", "2026-12-04T10:00:00")
    world.card.sony_clip("C0002.MP4", "2026-12-06T10:00:00")
    expected = {"C0001.MP4": f"{VIDEOS}/2026-12-04/20261204-C0001.MP4",
                "C0002.MP4": f"{VIDEOS}/2026-12-06/20261206-C0002.MP4"}
    plan = _plan(world)
    assert plan.ready and plan.needs == [] and _dest(plan) == expected
    assert not any(i.action == "blocked" for i in plan.items)

    world.month("2026-12-00-Polynesia")
    assert _dest(_plan(world)) == expected
    world.month("2026-12-00-Lisbon")
    plan = _plan(world)
    assert plan.ready and _dest(plan) == expected

    world.engine.run(plan)
    assert world.files_under(world.work / "2026-12-00-Polynesia") == []     # never written in
    assert world.files_under(world.work / "2026-12-00-Lisbon") == []
    assert len(world.files_under(world.work / VIDEOS)) == 2


def test_an_answer_about_a_project_from_an_older_window_is_ignored(world):
    world.card.sony_clip("C0001.MP4", "2026-12-04T10:00:00")
    options = PlanOptions.from_json({"places": {"2026-12": "Lisbon"},
                                     "month_folders": {"2026-12": "2026-12-00-Lisbon"}})
    plan = world.engine.plan(world.engine.scan(world.card_root), options)
    assert plan.ready and _dest(plan) == {"C0001.MP4": f"{VIDEOS}/2026-12-04/20261204-C0001.MP4"}
    assert "new_folders" not in plan.to_json(with_items=False)


def test_clips_of_two_months_wait_side_by_side(world):
    world.card.sony_clip("C0001.MP4", "2026-11-30T22:00:00")
    world.card.sony_clip("C0002.MP4", "2026-12-01T08:00:00")
    assert _dest(_plan(world)) == {
        "C0001.MP4": f"{VIDEOS}/2026-11-30/20261130-C0001.MP4",
        "C0002.MP4": f"{VIDEOS}/2026-12-01/20261201-C0002.MP4"}


def test_each_camera_gets_its_own_folder_inside_the_day_by_default(tmp_path):
    """A new setup files clips by day, then by camera. An action camera goes under its make."""
    world = World(tmp_path, profile={"video_cameras": {"mode": "per_camera"}})
    world.card.sony_clip("C0012.MP4")
    world.card.sony_clip("C0001.MP4", model="ILCE-7SM3", serial="S7S001")
    world.card.gopro_clip("GX011519.MP4")
    day = f"{VIDEOS}/2026-12-04"
    assert _dest(_plan(world)) == {
        "C0012.MP4": f"{day}/ILCE-7M5/20261204-C0012.MP4",
        "C0001.MP4": f"{day}/ILCE-7SM3/20261204-C0001.MP4",
        "GX011519.MP4": f"{day}/GoPro/20261204-GX011519.MP4"}
    world.engine.close()

    from muninn.config import DEFAULTS
    assert DEFAULTS["video_cameras"]["mode"] == "per_camera"
    named = World(tmp_path / "named", profile={"video_cameras": {
        "mode": "per_camera", "subfolders": {"ILCE-7M5": "A7V"}}})
    named.card.sony_clip("C0012.MP4")
    assert _dest(_plan(named)) == {"C0012.MP4": f"{day}/A7V/20261204-C0012.MP4"}
    named.engine.close()


def test_the_two_names_of_the_videos_inbox_come_from_the_settings(tmp_path):
    world = World(tmp_path, profile={"folders": {"videos_inbox": "Footage Inbox",
                                                 "to_organize": "Unsorted"}})
    world.card.sony_clip("C0001.MP4", "2026-12-04T10:00:00")
    assert _dest(_plan(world)) == {
        "C0001.MP4": "Footage Inbox/Unsorted/2026-12-04/20261204-C0001.MP4"}
    world.engine.close()


def test_a_settings_file_that_says_place_still_works(tmp_path):
    """{project} was first called {place}: a file written then gives the same folders."""
    world = World(tmp_path, profile={"folders": {"month_folder": "{yyyy}-{mm}-00-{place}"}})
    assert world.settings["folders"]["month_folder"] == "{yyyy}-{mm}-00-{project}"
    assert world.settings.problems() == []
    assert world.engine.project_folder("Lisbon", "2027-01")["name"] == "2027-01-00-Lisbon"
    world.engine.close()


# ---- names -----------------------------------------------------------------------

def test_a_name_that_already_starts_with_its_date_is_not_renamed(world):
    """Renaming is skipped for a file that already carries a date in front, with a dash or
    an underscore: never a date twice."""
    world.month("2026-12-00-Polynesia")
    world.card.photo("20261204-A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    world.card.sony_clip("20261204_C0012.MP4")
    assert _dest(_plan(world)) == {
        "20261204-A7V00001.ARW": f"{CULL}/20261204-A7V00001.ARW",
        "A7V00002.ARW": f"{CULL}/20261204-A7V00002.ARW",
        "20261204_C0012.MP4": f"{VIDEOS}/2026-12-04/20261204_C0012.MP4"}


def test_a_name_that_already_matches_another_pattern_is_not_renamed(tmp_path):
    """The skip follows the pattern of the settings, not only the usual one: a file that
    already starts with its day as that pattern writes it is left as it is."""
    world = World(tmp_path, profile={"names": {"photo": "{yyyy}-{mm}-{dd}_{current_filename}",
                                               "video": "{current_filename}_{yyyymmdd}"}})
    world.month("2026-12-00-Polynesia")
    world.card.photo("2026-12-04_A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    world.card.sony_clip("C0012_20261204.MP4")
    world.card.sony_clip("C0013.MP4")
    assert _dest(_plan(world)) == {
        "2026-12-04_A7V00001.ARW": f"{CULL}/2026-12-04_A7V00001.ARW",
        "A7V00002.ARW": f"{CULL}/2026-12-04_A7V00002.ARW",
        "C0012_20261204.MP4": f"{VIDEOS}/2026-12-04/C0012_20261204.MP4",
        "C0013.MP4": f"{VIDEOS}/2026-12-04/C0013_20261204.MP4"}
    world.engine.close()


def test_a_pattern_that_is_only_the_name_keeps_the_camera_name(tmp_path):
    """Taking the date out of the pattern is how a person says: do not rename."""
    world = World(tmp_path, profile={"names": {"photo": "{current_filename}",
                                               "video": "{current_filename}"}})
    world.month("2026-12-00-Polynesia")
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.sony_clip("C0012.MP4")
    assert _dest(_plan(world)) == {
        "A7V00001.ARW": f"{CULL}/A7V00001.ARW",
        "C0012.MP4": f"{VIDEOS}/2026-12-04/C0012.MP4"}
    world.engine.close()


def test_a_settings_file_that_says_name_still_works(tmp_path):
    """{current_filename} was first written {name}: a settings file written then is read
    the same, gives the same names, and is never reported as wrong."""
    world = World(tmp_path, profile={"names": {"photo": "{yyyymmdd}-{name}",
                                               "video": "{name}_{yyyymmdd}"}})
    assert world.settings["names"]["photo"] == "{yyyymmdd}-{current_filename}"
    assert world.settings["names"]["video"] == "{current_filename}_{yyyymmdd}"
    assert world.settings.problems() == []
    world.month("2026-12-00-Polynesia")
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.photo("20261204-A7V00002.ARW", "2026-12-04T10:00:01.000")
    world.card.sony_clip("C0012.MP4")
    assert _dest(_plan(world)) == {
        "A7V00001.ARW": f"{CULL}/20261204-A7V00001.ARW",
        "20261204-A7V00002.ARW": f"{CULL}/20261204-A7V00002.ARW",        # never a second date
        "C0012.MP4": f"{VIDEOS}/2026-12-04/C0012_20261204.MP4"}
    world.engine.close()


def test_a_name_pattern_without_the_current_file_name_is_refused(tmp_path):
    """Without {current_filename} every photo of a day would get the same name. The
    settings say which pattern it is, under the code the screen has a sentence for."""
    world = World(tmp_path, profile={"names": {"photo": "{yyyymmdd}"}})
    assert [(i["field"], i["code"]) for i in world.settings.issues()] == [("names.photo", "name")]
    assert "{current_filename}" in world.settings.issues()[0]["message"]
    world.engine.close()


# ---- safety of the plan itself ---------------------------------------------------

def test_planning_writes_nothing_anywhere(world):
    world.card.photo("A7V00001.ARW", rating=3)
    world.card.sony_clip()
    before_card = world.files_under(world.card_root)
    _plan(world, already_culled=True)
    assert world.files_under(world.work) == []
    assert world.files_under(world.card_root) == before_card
    assert world.engine.ledger.db.execute("SELECT COUNT(*) FROM files").fetchone()[0] == 0


def test_a_run_never_writes_inside_the_card(tmp_path):
    world = World(tmp_path, profile={"working_drive": {"name": "", "uuid": "",
                                                       "path": str(tmp_path / "CARD" / "out")}})
    (tmp_path / "CARD" / "out").mkdir(parents=True)
    world.card.photo("A7V00001.ARW")
    plan = _plan(world)
    assert not plan.ready
    assert {"type": "destination_inside_source"} in plan.needs
    world.engine.close()


def test_a_drive_without_room_is_noticed_before_anything_is_copied(world):
    world.card.photo("A7V00001.ARW", size=50_000)
    world.adapter.free_space = lambda path: 1_000
    plan = _plan(world)
    assert [n["type"] for n in plan.needs] == ["space"]
    assert world.files_under(world.work) == []


def test_a_backup_drive_without_room_for_the_card_is_said_before_the_import(world):
    """The copy of the card to the backup drive comes after the import. Its room is
    known before anything starts, so a drive that is too small is not found out when
    the photos are already imported."""
    world.card.photo("A7V00001.ARW", size=50_000)
    world.card.photo("A7V00002.ARW", size=50_000)
    backup = world.backup
    world.adapter.free_space = lambda path: 1_000 if backup in (path, *path.parents) else 10**11
    scan = world.engine.scan(world.card_root)
    room = {d["role"]: d for d in world.engine.room(scan)["drives"]}
    assert room["working"]["connected"] and room["backup"]["connected"]
    assert room["working"]["ways"]["clean_import"] == {"needed": 100_000, "fits": True}
    assert room["working"]["ways"]["field_backup"]["fits"]
    assert room["backup"]["free"] == 1_000
    assert room["backup"]["ways"] == {"card_copy": {"needed": 100_000, "fits": False}}
    # Asking wrote nothing anywhere.
    assert world.files_under(world.work) == [] and world.files_under(world.backup) == []
    # Once the card is whole on the backup drive, its copy needs no room.
    world.adapter.free_space = lambda path: 10**11
    world.copy_card()
    again = {d["role"]: d for d in world.engine.room(world.engine.scan(world.card_root))["drives"]}
    assert again["backup"]["ways"]["card_copy"] == {"needed": 0, "fits": True}
    world.engine.close()


def test_the_room_of_a_drive_that_is_away_is_not_guessed(world):
    world.card.photo("A7V00001.ARW", size=50_000)
    world.adapter.unplug("BACKUP")
    room = {d["role"]: d for d in world.engine.room(world.engine.scan(world.card_root))["drives"]}
    assert room["backup"]["connected"] is False and room["backup"]["ways"] == {}
    assert room["working"]["ways"]["clean_import"]["needed"] == 50_000
    world.engine.close()


def test_a_look_alike_drive_is_refused(world):
    world.card.photo("A7V00001.ARW")
    world.adapter.unplug("WORK")
    world.adapter.add("WORK", world.work, "NOT-THE-SAME-DISK")
    from muninn.errors import VolumeMismatch
    with pytest.raises(VolumeMismatch):
        _plan(world)
