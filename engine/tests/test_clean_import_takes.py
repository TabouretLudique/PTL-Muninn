"""What a clean import takes and how it names it: the choices of the settings.

Rename on or off per kind, and the XML a camera writes next to a clip, whatever the
camera. A field backup takes the whole card whatever these say.
"""

from helpers import World
from muninn.cards import classify, unrecognised
from muninn.config import Settings
from muninn.planner import PlanOptions

VIDEOS = "Videos Inbox/To Organize"


def _plan(world, **options):
    return world.engine.plan(world.engine.scan(world.card_root), PlanOptions(**options))


def _dest(plan):
    return {i.rel.rsplit("/", 1)[-1]: i.dest_rel for i in plan.items if i.action == "copy"}


def _canon_clip(world, stem="MVI_0001", folder="DCIM/100CANON"):
    """A clip with its XML beside it, named like the clip: not Sony's layout."""
    world.card.gopro_clip(f"{stem}.MP4")                  # any clip of a DCIM folder
    src = world.card_root / "DCIM/100GOPRO"
    dest = world.card_root / folder
    dest.mkdir(parents=True, exist_ok=True)
    for f in src.iterdir():
        f.rename(dest / f.name)
    src.rmdir()
    (dest / f"{stem}.XML").write_text("<ClipMeta/>", encoding="utf-8")


# ---- rename on import, per kind --------------------------------------------------

def test_with_renaming_off_photos_keep_the_name_of_the_camera(tmp_path):
    world = World(tmp_path, profile={"names": {"rename_photos": False}})
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.xmp("A7V00001.ARW", rating=0)
    world.card.sony_clip("C0001.MP4")
    assert _dest(_plan(world)) == {
        "A7V00001.ARW": "Photos Inbox/To Cull/A7V00001.ARW",
        "A7V00001.xmp": "Photos Inbox/To Cull/A7V00001.xmp",          # it follows its photo
        "C0001.MP4": f"{VIDEOS}/2026-12-04/20261204-C0001.MP4"}       # videos are another switch
    # The pattern is kept for the day renaming is switched on again.
    assert world.engine.settings["names"]["photo"] == "{yyyymmdd}-{current_filename}"
    world.engine.close()


def test_with_renaming_off_videos_keep_theirs_and_their_xml_too(tmp_path):
    world = World(tmp_path, profile={"names": {"rename_videos": False, "keep_clip_xml": True}})
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000")
    world.card.sony_clip("C0001.MP4")
    assert _dest(_plan(world)) == {
        "A7V00001.ARW": "Photos Inbox/To Cull/20261204-A7V00001.ARW",
        "C0001.MP4": f"{VIDEOS}/2026-12-04/C0001.MP4",
        "C0001M01.XML": f"{VIDEOS}/2026-12-04/C0001M01.XML"}
    world.engine.close()


def test_two_cameras_with_the_same_file_name_never_overwrite_each_other(tmp_path):
    """Renaming off makes names collide more often. The second file is saved as -2."""
    world = World(tmp_path, profile={"names": {"rename_photos": False}})
    world.card.photo("IMG_0001.ARW", "2026-12-04T10:00:00.000", folder="DCIM/100MSDCF")
    world.card.photo("IMG_0001.ARW", "2026-12-05T10:00:00.000", folder="DCIM/101MSDCF")
    world.import_card()
    assert world.files_under(world.work) == ["Photos Inbox/To Cull/IMG_0001-2.ARW",
                                             "Photos Inbox/To Cull/IMG_0001.ARW"]
    world.engine.close()


def test_the_old_switch_for_videos_is_read_as_the_new_one():
    old = Settings({"names": {"date_undated_videos": False}})
    assert old["names"]["rename_videos"] is False and "date_undated_videos" not in old["names"]
    assert Settings({"names": {"date_undated_videos": True}})["names"]["rename_videos"] is True
    kept = Settings({"names": {"date_undated_videos": False, "rename_videos": True}})
    assert kept["names"]["rename_videos"] is True               # the newer one wins
    assert Settings({})["names"]["rename_photos"] is True


def test_the_switches_are_checked():
    def fields(**sections):
        return [i["field"] for i in Settings({"working_drive": {"name": "X"}, **sections}).issues()]
    assert fields() == []
    assert fields(names={"rename_photos": "no"}) == ["names.rename_photos"]
    assert fields(names={"keep_clip_xml": 1}) == ["names.keep_clip_xml"]
    # A pattern is checked while it is used: switched off, it cannot block the settings.
    assert fields(names={"photo": "{yyyy}"}) == ["names.photo"]
    assert fields(names={"photo": "{yyyy}", "rename_photos": False}) == []
    assert fields(names={"video": "{nope}-{current_filename}", "rename_videos": False}) == []
    assert fields(picks={"stars_min": 6}) == ["picks.stars_min"]
    assert fields(picks={"stars_min": True}) == ["picks.stars_min"]
    assert fields(picks={"stars_min": 0, "color_labels": "yes"}) == ["picks.color_labels"]


# ---- the XML of a clip, from any camera ------------------------------------------

def test_an_xml_named_like_its_clip_is_that_clips_file_on_any_card(tmp_path):
    world = World(tmp_path, profile={"names": {"keep_clip_xml": True}})
    _canon_clip(world)
    plan = _plan(world)
    went = _dest(plan)
    assert sorted(went) == ["MVI_0001.MP4", "MVI_0001.XML"]
    assert went["MVI_0001.MP4"].startswith(f"{VIDEOS}/2026-12-04/")
    assert went["MVI_0001.MP4"].endswith("/20261204-MVI_0001.MP4")
    # Beside its clip, and renamed with it.
    assert went["MVI_0001.XML"] == went["MVI_0001.MP4"][:-4] + ".XML"
    world.engine.close()


def test_the_xml_of_a_clip_stays_on_the_card_unless_asked_for(world):
    """The default. It is left out of the import, and it does not hold back "Safe to
    format": it is a note of the camera, not a recording."""
    _canon_clip(world)
    assert list(_dest(_plan(world))) == ["MVI_0001.MP4"]
    scan, _, _ = world.import_card()
    world.copy_card()
    report = world.engine.safe_to_format(world.engine.scan(world.card_root))
    assert report["safe"] is True
    # The copy of the card as it is has it all the same.
    assert "DCIM/100CANON/MVI_0001.XML" in "\n".join(world.files_under(world.backup))


def test_an_xml_with_no_clip_of_its_name_is_left_alone(tmp_path):
    world = World(tmp_path, profile={"names": {"keep_clip_xml": True}})
    _canon_clip(world)
    folder = world.card_root / "DCIM/100CANON"
    (folder / "INDEX.XML").write_text("<Index/>", encoding="utf-8")          # the camera's own
    world.card.photo("IMG_0002.CR3", "2026-12-04T10:00:00.000", folder="DCIM/100CANON")
    (folder / "IMG_0002.XML").write_text("<x/>", encoding="utf-8")           # named like a photo
    plan = _plan(world)
    assert sorted(_dest(plan)) == ["IMG_0002.CR3", "MVI_0001.MP4", "MVI_0001.XML"]
    assert plan.summary["unrecognised"] == 0
    for rel in ("DCIM/100CANON/INDEX.XML", "PRIVATE/M4ROOT/MEDIAPRO.XML", "MISC/AUTPRINT.XML"):
        assert not unrecognised(rel, 10_000_000), rel
    assert classify("PRIVATE/M4ROOT/MEDIAPRO.XML") == "aux"
    world.engine.close()


def test_a_field_backup_takes_the_whole_card_whatever_the_settings_say(tmp_path):
    world = World(tmp_path, profile={"names": {"rename_photos": False, "rename_videos": False,
                                               "keep_clip_xml": False},
                                     "picks": {"stars_min": 0}, "import": {"old_photos": "leave_out"}})
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000", rating=5)
    world.card.sony_clip("C0001.MP4")
    world.card.housekeeping()
    on_card = world.files_under(world.card_root)
    _, plan, result = world.import_card(mode="field_backup")
    assert result["state"] == "completed" and plan.needs == []
    (folder,) = (world.work / "Card Backups").iterdir()
    assert world.files_under(folder) == on_card
    world.engine.close()
