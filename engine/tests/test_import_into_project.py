"""Import into a project ("Ask where to import", decision 45).

On by default since decision 56. Off, nothing is asked and everything goes to the
inboxes. On, each clean import asks for the inboxes or a project folder of the working
drive, unless project folders are off. The
photos then wait in a Photos Inbox inside the project, in the same To Cull and To Import
folders as the main inbox (decision 57); with "import.project_photos" set to
"photo_folder" they go straight into its photo folder (decision 46), where Muninn only
adds files. The clips go into its video folder, or a Videos Inbox for a folder laid
out another way. Nothing outside the chosen folder is written, nothing there is
replaced or removed, and "Safe to format" keeps its one rule.
"""

import pytest

from helpers import TEST_PROFILE, World
from muninn.config import DEFAULTS, Settings, deep_merge
from muninn.errors import ConfigError, NeedsAnswer
from muninn.planner import PlanOptions

ASKING = {"import": {"ask_where": True}}
LISBON = "2026-12-00-Lisbon"


@pytest.fixture
def asking(tmp_path):
    w = World(tmp_path, profile=ASKING)
    yield w
    w.engine.close()


def _card(world):
    world.card.photo("A7V00001.ARW", rating=5)
    world.card.photo("A7V00002.ARW")
    world.card.sony_clip("C0001.MP4", "2026-12-04T10:00:00")


def _plan(world, **options):
    return world.engine.plan(world.engine.scan(world.card_root), PlanOptions(**options))


def test_off_nothing_is_asked_and_the_inboxes_get_everything(world):
    _card(world)
    plan = _plan(world)
    assert "where" not in [n["type"] for n in plan.needs]
    assert world.engine.overview(look=False)["projects"] == []


def test_on_by_default_a_new_setup_asks_where_each_card_goes(tmp_path):
    # Decision 56: settings that never mention it ask, as a new setup does.
    assert DEFAULTS["import"]["ask_where"] is True
    assert Settings({}).asks_where() is True
    w = World(tmp_path)
    try:
        w.settings = Settings(deep_merge({**TEST_PROFILE, "import": {}}, {}))
        w.restart()
        _card(w)
        plan = _plan(w)
        assert plan.needs[0] == {"type": "where", "choice": "", "project": None}
        with pytest.raises(NeedsAnswer):
            w.engine.run(plan)
        assert w.files_under(w.work) == []                # asking wrote nothing
    finally:
        w.engine.close()


def test_with_project_folders_off_nothing_is_asked_even_by_default():
    assert Settings({"folders": {"project_folders": False}}).asks_where() is False


def test_the_question_comes_first_and_the_inboxes_stay_one_answer(asking):
    _card(asking)
    plan = _plan(asking)
    assert plan.needs[0] == {"type": "where", "choice": "", "project": None}
    with pytest.raises(NeedsAnswer):
        asking.engine.run(plan)
    assert asking.files_under(asking.work) == []          # asking wrote nothing

    # The inboxes: as with the setting off, the culled question follows.
    plan = _plan(asking, into="")
    assert [n["type"] for n in plan.needs] == ["already_culled"]
    plan = _plan(asking, into="", already_culled=False)
    asking.engine.run(plan)
    assert asking.files_under(asking.work) == [
        "Photos Inbox/To Cull/20261204-A7V00001.ARW", "Photos Inbox/To Cull/20261204-A7V00002.ARW",
        "Videos Inbox/To Organize/2026-12-04/20261204-C0001.MP4"]


def test_into_a_project_folder_the_photos_wait_in_its_inbox_and_the_clips_go_to_its_videos(asking):
    _card(asking)
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    plan = _plan(asking, into=LISBON)
    # The project's inbox works like the main one: a card with marked photos is asked
    # whether it was culled (decision 57).
    assert [n["type"] for n in plan.needs] == ["already_culled"]
    assert plan.summary["into"]["photos"] == "Photos Inbox/To Cull"
    assert plan.summary["into"]["inbox"] == "Photos Inbox"
    assert plan.summary["into"]["videos"] == "Videos"
    assert plan.summary["into"]["new"] == ["Photos Inbox/To Cull"]
    plan = _plan(asking, into=LISBON, already_culled=False)
    assert plan.ready and plan.summary["to_cull"] == 2 and plan.summary["to_import"] == 0
    result = asking.engine.run(plan)
    assert result["state"] == "completed" and result["into"] == LISBON
    # "Open in Finder" on the done screen: the project's photos first, then its clips.
    assert [(f["path"], f["photos"], f["videos"]) for f in result["folders"]] == [
        (f"{LISBON}/Photos Inbox/To Cull", 2, 0), (f"{LISBON}/Videos", 0, 1)]
    assert asking.files_under(asking.work) == [
        f"{LISBON}/Photos Inbox/To Cull/20261204-A7V00001.ARW",
        f"{LISBON}/Photos Inbox/To Cull/20261204-A7V00002.ARW",
        f"{LISBON}/Videos/20261204-C0001.MP4"]
    # The Lightroom folder of the project is left as it was made: empty. Nothing went
    # into the main inbox.
    assert list((asking.work / LISBON / "Photos/RAW").iterdir()) == []


def test_a_culled_card_into_a_project_puts_its_marked_photos_in_the_project_to_import(asking):
    # Decision 57: the same folders as the main inbox, inside the project.
    _card(asking)
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    plan = _plan(asking, into=LISBON, already_culled=True)
    assert plan.ready and plan.summary["to_cull"] == 1 and plan.summary["to_import"] == 1
    result = asking.engine.run(plan)
    assert [(f["path"], f["photos"], f["videos"]) for f in result["folders"]] == [
        (f"{LISBON}/Photos Inbox/To Cull", 1, 0), (f"{LISBON}/Photos Inbox/To Import", 1, 0),
        (f"{LISBON}/Videos", 0, 1)]
    assert asking.files_under(asking.work) == [
        f"{LISBON}/Photos Inbox/To Cull/20261204-A7V00002.ARW",
        f"{LISBON}/Photos Inbox/To Import/20261204-A7V00001.ARW",
        f"{LISBON}/Videos/20261204-C0001.MP4"]


def test_a_card_with_no_marks_into_a_project_is_not_asked_whether_it_was_culled(asking):
    asking.card.photo("A7V00001.ARW")
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    plan = _plan(asking, into=LISBON)
    assert plan.ready and plan.needs == []
    asking.engine.run(plan)
    assert asking.files_under(asking.work) == [
        f"{LISBON}/Photos Inbox/To Cull/20261204-A7V00001.ARW"]


def test_a_folder_laid_out_another_way_gets_an_inbox_for_each_kind(asking):
    _card(asking)
    (asking.work / "Client reels").mkdir(parents=True)
    shown = asking.engine.projects(str(asking.work / "Client reels"))["projects"][0]
    assert shown == {"folder": "Client reels", "name": "Client reels", "layout": "other",
                     "photos": "Photos Inbox/To Cull", "inbox": "Photos Inbox",
                     "videos": "Videos Inbox",
                     "new": ["Photos Inbox/To Cull", "Videos Inbox"], "last_import": ""}
    assert asking.files_under(asking.work) == []          # describing it made nothing
    asking.engine.run(_plan(asking, into=str(asking.work / "Client reels"),
                            already_culled=False))
    assert asking.files_under(asking.work) == [
        "Client reels/Photos Inbox/To Cull/20261204-A7V00001.ARW",
        "Client reels/Photos Inbox/To Cull/20261204-A7V00002.ARW",
        "Client reels/Videos Inbox/20261204-C0001.MP4"]


def test_the_folders_of_a_template_are_found_whatever_words_filled_them(tmp_path):
    world = World(tmp_path, profile={**ASKING, "folders": {
        "month_folder": "{yy}{mm}{dd}_{project}_{site}", "lightroom": "Photos/{project} RAW",
        "project_videos": "{project} Videos", "project_words": [{"name": "site", "example": "X"}]}})
    try:
        _card(world)
        made = world.engine.project_folder("Lisbon", "2026-12", create=True, day=11,
                                           words={"site": "Belem"})
        assert made["name"] == "261211_Lisbon_Belem"
        target = world.engine.projects(made["name"])["projects"][0]
        assert (target["layout"], target["photos"], target["videos"]) == (
            "template", "Photos Inbox/To Cull", "Lisbon Videos")
        world.engine.run(_plan(world, into=made["name"], already_culled=False))
        assert world.files_under(world.work / made["name"]) == [
            "Lisbon Videos/20261204-C0001.MP4", "Photos Inbox/To Cull/20261204-A7V00001.ARW",
            "Photos Inbox/To Cull/20261204-A7V00002.ARW"]
    finally:
        world.engine.close()


@pytest.mark.parametrize("where", ["Photos Inbox", "Photos Inbox/To Cull", "Card Backups",
                                   "Videos Inbox", "Nowhere", "../elsewhere", "/tmp"])
def test_a_folder_that_is_not_a_project_is_refused_and_nothing_is_written(asking, where):
    _card(asking)
    for own in ("Photos Inbox/To Cull", "Card Backups", "Videos Inbox"):
        (asking.work / own).mkdir(parents=True, exist_ok=True)
    with pytest.raises(ConfigError):
        _plan(asking, into=where)
    assert asking.files_under(asking.work) == []


def test_the_last_choice_is_offered_first_and_a_card_is_never_copied_twice(asking):
    _card(asking)
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    asking.engine.run(_plan(asking, into=LISBON, already_culled=False))
    need = _plan(asking).needs[0]
    assert need["choice"] == LISBON and need["project"]["folder"] == LISBON
    assert need["project"]["last_import"]
    # The same card again, into the inboxes this time: what was imported is not copied.
    plan = _plan(asking, into="", already_culled=False)
    assert plan.summary["files_to_copy"] == 0
    asking.engine.run(plan)
    assert _plan(asking).needs[0]["choice"] == ""          # the inboxes, last time
    listed = asking.engine.projects()["projects"]
    assert [p["folder"] for p in listed] == [LISBON]


def test_a_project_row_stays_until_mark_as_done_and_comes_back_with_the_next_import(asking):
    _card(asking)
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    asking.engine.run(_plan(asking, into=LISBON, already_culled=False))
    rows = asking.engine.overview(look=False)["projects"]
    assert [(r["folder"], r["photos"], r["videos"]) for r in rows] == [(LISBON, 2, 1)]
    # The import into a project is not one of the inbox: "how far the cull is" ignores it.
    assert asking.engine.overview(look=False)["sorted"]["imports"] == 0

    asking.engine.project_done(LISBON)
    assert asking.engine.overview(look=False)["projects"] == []
    asking.engine.project_done(LISBON, done=False)          # Undo
    assert len(asking.engine.overview(look=False)["projects"]) == 1
    asking.engine.project_done(LISBON)

    # Only what the next import brings counts.
    asking.card.photo("A7V00003.ARW", "2026-12-04T11:00:00.000")
    asking.engine.run(_plan(asking, into=LISBON))
    rows = asking.engine.overview(look=False)["projects"]
    assert [(r["folder"], r["photos"], r["videos"]) for r in rows] == [(LISBON, 1, 0)]
    assert asking.files_under(asking.work / LISBON / "Photos Inbox")[-1] == \
        "To Cull/20261204-A7V00003.ARW"


def test_safe_to_format_keeps_its_rule_wherever_the_files_landed(asking):
    _card(asking)
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    asking.engine.run(_plan(asking, into=LISBON, already_culled=False))
    scan = asking.engine.scan(asking.card_root)
    assert asking.engine.safe_to_format(scan)["safe"] is False    # one checked copy
    asking.copy_card()
    assert asking.engine.safe_to_format(asking.engine.scan(asking.card_root))["safe"] is True


def test_a_file_already_in_the_project_folder_is_never_replaced(asking):
    """A photo already waiting in the project's inbox with the same name stays as it is,
    byte for byte, and the Lightroom folder is never written into."""
    _card(asking)
    asking.engine.project_folder("Lisbon", "2026-12", create=True)
    (asking.work / LISBON / "Photos/RAW" / "kept.ARW").write_bytes(b"culled before")
    raw = asking.work / LISBON / "Photos Inbox/To Cull"
    raw.mkdir(parents=True)
    mine = raw / "20261204-A7V00001.ARW"
    mine.write_bytes(b"a photo that was there before")
    before = sorted(p.name for p in raw.iterdir())
    result = asking.engine.run(_plan(asking, into=LISBON, already_culled=False))
    assert result["state"] in ("completed", "completed_with_errors")
    assert mine.read_bytes() == b"a photo that was there before"
    after = sorted(p.name for p in raw.iterdir())
    assert set(before) <= set(after)
    # The card's photo of the same name is still copied, under a name of its own.
    assert len(after) == 3
    assert [p.name for p in (asking.work / LISBON / "Photos/RAW").iterdir()] == ["kept.ARW"]


# ---- "In a project, photos go to": straight into the photo folder (decision 46) ----

STRAIGHT = {"import": {"ask_where": True, "project_photos": "photo_folder"}}


@pytest.fixture
def straight(tmp_path):
    w = World(tmp_path, profile=STRAIGHT)
    yield w
    w.engine.close()


def test_the_photos_wait_in_a_photos_inbox_unless_the_setting_says_otherwise():
    assert Settings({}).data["import"]["project_photos"] == "inbox"
    assert [i["field"] for i in Settings({"import": {"project_photos": "Photos/RAW"}}).issues()
            if i["field"].startswith("import")] == ["import.project_photos"]


def test_photo_folder_chosen_the_photos_go_straight_into_the_project_photo_folder(straight):
    _card(straight)
    straight.engine.project_folder("Lisbon", "2026-12", create=True)
    plan = _plan(straight, into=LISBON)
    assert (plan.summary["into"]["photos"], plan.summary["into"]["videos"]) == ("Photos/RAW", "Videos")
    assert plan.summary["into"]["new"] == []
    result = straight.engine.run(plan)
    assert result["state"] == "completed"
    assert straight.files_under(straight.work) == [
        f"{LISBON}/Photos/RAW/20261204-A7V00001.ARW", f"{LISBON}/Photos/RAW/20261204-A7V00002.ARW",
        f"{LISBON}/Videos/20261204-C0001.MP4"]
    assert straight.engine.safe_to_format(straight.engine.scan(straight.card_root))["safe"] is False
    straight.copy_card()
    assert straight.engine.safe_to_format(straight.engine.scan(straight.card_root))["safe"] is True


def test_photo_folder_chosen_its_name_is_found_whatever_words_filled_it(tmp_path):
    world = World(tmp_path, profile={**STRAIGHT, "folders": {
        "month_folder": "{yy}{mm}{dd}_{project}", "lightroom": "Photos/{project} RAW",
        "project_videos": "{project} Videos"}})
    try:
        _card(world)
        made = world.engine.project_folder("Lisbon", "2026-12", create=True, day=11)
        world.engine.run(_plan(world, into=made["name"]))
        assert world.files_under(world.work / made["name"]) == [
            "Lisbon Videos/20261204-C0001.MP4", "Photos/Lisbon RAW/20261204-A7V00001.ARW",
            "Photos/Lisbon RAW/20261204-A7V00002.ARW"]
    finally:
        world.engine.close()


def test_photo_folder_chosen_a_photo_already_there_is_never_replaced_nor_removed(straight):
    """Straight into the photo folder, Muninn only adds: a photo already there under the
    same name, and every other one, stays as it was, byte for byte."""
    _card(straight)
    straight.engine.project_folder("Lisbon", "2026-12", create=True)
    raw = straight.work / LISBON / "Photos/RAW"
    same = raw / "20261204-A7V00001.ARW"
    same.write_bytes(b"culled and edited before")
    other = raw / "kept.ARW"
    other.write_bytes(b"another photo, culled before")
    result = straight.engine.run(_plan(straight, into=LISBON))
    assert result["state"] in ("completed", "completed_with_errors")
    assert same.read_bytes() == b"culled and edited before"
    assert other.read_bytes() == b"another photo, culled before"
    names = {p.name for p in raw.iterdir()}
    # The card's photo of the same name is copied under a name of its own.
    assert {"20261204-A7V00001.ARW", "kept.ARW", "20261204-A7V00002.ARW"} < names
    assert len(names) == 4


def test_photo_folder_chosen_a_folder_laid_out_another_way_still_gets_a_photos_inbox(straight):
    _card(straight)
    (straight.work / "Client reels").mkdir()
    target = straight.engine.projects("Client reels")["projects"][0]
    assert (target["layout"], target["photos"], target["inbox"], target["videos"]) == (
        "other", "Photos Inbox/To Cull", "Photos Inbox", "Videos Inbox")
    # A Photos Inbox works the same everywhere: the culled question is asked.
    assert [n["type"] for n in _plan(straight, into="Client reels").needs] == ["already_culled"]


def test_photo_folder_chosen_the_culled_question_is_not_asked(straight):
    _card(straight)
    straight.engine.project_folder("Lisbon", "2026-12", create=True)
    plan = _plan(straight, into=LISBON)
    assert plan.ready and plan.needs == [] and plan.summary["into"]["inbox"] == ""
