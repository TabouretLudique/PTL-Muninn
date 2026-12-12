"""Guarantee: a new photo is never taken for one that was already imported.

"Already imported" is decided by what is inside the file, never by its name,
its size alone or its date.
"""

import hashlib
import os
import random

import pytest

from helpers import Card, World, damage
from muninn.errors import NeedsAnswer
from muninn.planner import PlanOptions

CULL = "Photos Inbox/To Cull"
DCIM = "DCIM/100MSDCF"


def _plan(world, **options):
    scan = world.engine.scan(world.card_root)
    return scan, world.engine.plan(scan, PlanOptions(**options))


def test_a_new_photo_with_a_name_size_and_file_date_seen_before_is_imported(world):
    # The card was formatted and the camera's counter started again.
    first = world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.100", size=30_000)
    first_bytes, first_stat = first.read_bytes(), first.stat()
    world.import_card()
    first.unlink()
    second = world.card.photo("A7V00001.ARW", "2026-12-04T15:00:00.700", size=30_000)
    os.utime(second, ns=(first_stat.st_atime_ns, first_stat.st_mtime_ns))
    assert second.stat().st_size == first_stat.st_size

    _, plan, result = world.import_card()

    (item,) = plan.items
    assert (item.status, item.action) == ("new", "copy")
    assert result["done"] == 1
    assert (world.work / CULL / "20261204-A7V00001.ARW").read_bytes() == first_bytes
    assert (world.work / CULL / "20261204-A7V00001-2.ARW").read_bytes() == second.read_bytes()


def test_the_same_camera_and_instant_with_other_content_is_copied_not_skipped(world):
    first = world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.100", size=30_000)
    world.import_card()
    damage(first, at=20_000)                 # same shot, same name, the file itself is different
    _, plan = _plan(world)
    (item,) = plan.items
    assert (item.status, item.action) == ("changed", "copy")


@pytest.mark.parametrize("size, at", [(5_000, 4_999), (150_000, 75_000), (192 * 1024, 100_000),
                                      (900_000, 10), (900_000, 450_000), (900_000, 899_999)])
def test_one_different_byte_makes_a_different_file(world, size, at):
    photo = world.card.photo("A7V00001.ARW", size=size)
    world.import_card()
    damage(photo, at=at)
    _, plan = _plan(world)
    assert plan.items[0].action == "copy"


def test_a_file_cut_short_is_not_the_file_that_was_imported(world):
    photo = world.card.photo("A7V00001.ARW", size=900_000)
    world.import_card()
    os.truncate(photo, 800_000)
    _, plan = _plan(world)
    assert plan.items[0].action == "copy"


def test_the_same_photo_under_another_name_and_folder_is_recognised(world):
    photo = world.card.photo("A7V00001.ARW", size=30_000)
    world.import_card()
    moved = world.card_root / "DCIM/101MSDCF/DSC09999.ARW"
    moved.parent.mkdir(parents=True)
    photo.rename(moved)

    _, plan, result = world.import_card()

    (item,) = plan.items
    assert (item.status, item.action, item.reason) == ("imported", "skip", "already imported")
    assert world.files_under(world.work) == [f"{CULL}/20261204-A7V00001.ARW"]     # not doubled


def test_imported_is_only_said_while_the_copy_is_really_on_the_drive(world):
    world.card.photo("A7V00001.ARW", size=30_000)
    scan, _, _ = world.import_card()
    (world.work / CULL / "20261204-A7V00001.ARW").unlink()        # gone, nobody told Muninn

    _, plan = _plan(world)

    (item,) = plan.items
    assert item.status == "lost_track" and item.status != "imported"
    assert plan.summary["already_imported"] == 0 and plan.summary["lost_track"] == 1
    assert world.engine.safe_to_format(scan)["safe"] is False
    # And you can have it copied again.
    _, again = _plan(world, bring_back=[item.rel])
    assert again.items[0].action == "copy"


def test_a_copy_that_failed_never_counts_as_imported(world):
    world.card.photo("A7V00001.ARW", size=30_000)
    world.adapter.fail_write["*"] = 10_000
    _, _, result = world.import_card()
    assert result["failed"] == 1
    world.restart()
    _, plan = _plan(world)
    assert (plan.items[0].status, plan.items[0].action) == ("new", "copy")


def test_a_field_backup_does_not_make_a_photo_count_as_imported(world):
    world.card.photo("A7V00001.ARW", size=30_000)
    world.import_card(mode="field_backup")
    _, plan = _plan(world)
    assert (plan.items[0].status, plan.items[0].action) == ("backed_up", "copy")


def test_an_older_photo_never_seen_is_asked_about_never_skipped_in_silence(world):
    world.card.photo("A7V00009.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.import_card()
    # A photo from three days earlier turns up on the same card, next to the imported one.
    world.card.photo("A7V00003.ARW", "2026-12-01T09:00:00.000", size=30_000)

    scan, plan = _plan(world)
    assert plan.needs == [{
        "type": "old_photos", "count": 1, "from": "2026-12-01", "to": "2026-12-01",
        "days": [{"day": "2026-12-01", "camera": "ILCE-7M5", "on_card": 1, "already": 0,
                  "older": 1, "older_files": ["DCIM/100MSDCF/A7V00003.ARW"],
                  "already_files": []}],
        "known_on_drive": 1}]
    with pytest.raises(NeedsAnswer):
        world.engine.run(plan)

    _, yes = _plan(world, include_old=True)
    assert [(i.status, i.action) for i in yes.items] == [("old", "copy"), ("imported", "skip")]

    _, no = _plan(world, include_old=False)
    assert no.ready
    assert [(i.status, i.action) for i in no.items] == [("old", "skip"), ("imported", "skip")]
    assert no.summary["old_left_out"] == 1 and no.summary["already_imported"] == 1
    # Leaving it out is not the same as having it: the card is not safe to format.
    report = world.engine.safe_to_format(scan)
    assert report["safe"] is False and report["counts"]["never_imported"] == 1


def test_only_a_photo_of_this_card_can_make_others_older(world):
    """An export on the working drive carries the camera and the time of its photo.

    It must not make the card's photos look like ones that were passed over: on a real
    drive, exports of one evening had turned 300 photos never brought in into "older".
    """
    world.card.photo("A7V00003.ARW", "2026-12-01T09:00:00.000", size=30_000)
    world.card.photo("A7V00009.ARW", "2026-12-04T10:00:00.000", size=30_000)
    month = world.month()
    exports = Card(month / "Videos/2026-12-04-Test", world.reader, seed=7)
    exports.photo("A7V00009.jpg", "2026-12-04T10:00:00.000", folder="exports", size=9_000)
    assert world.engine.seed(month)["added"] == 1

    _, plan = _plan(world)

    assert plan.needs == []
    assert [(i.status, i.action) for i in plan.items] == [("new", "copy"), ("new", "copy")]


def test_a_card_that_was_never_brought_in_is_all_new_whatever_its_dates(world):
    newer = world.card.photo("A7V00009.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.import_card()
    newer.unlink()            # another card of the same camera, shot three days before
    world.card.photo("A7V00003.ARW", "2026-12-01T09:00:00.000", size=30_000)

    _, plan = _plan(world)

    assert plan.needs == []
    assert [(i.status, i.action) for i in plan.items] == [("new", "copy")]


def test_the_question_about_older_photos_shows_each_day(world):
    """Enough to see that they are what was left behind on days already brought in."""
    world.card.photo("A7V00001.ARW", "2026-12-01T09:00:00.000", size=30_000)
    world.card.photo("A7V00002.ARW", "2026-12-01T09:05:00.000", size=30_000)
    kept = world.card.photo("A7V00003.ARW", "2026-12-01T09:10:00.000", size=30_000)
    world.card.photo("A7V00004.ARW", "2026-12-04T10:00:00.000", size=30_000)
    raw = world.month() / "Photos/RAW"
    (raw / "20261201-Reef-0003.ARW").write_bytes(kept.read_bytes())     # the pick, renamed
    world.engine.learn_working_drive()

    _, plan = _plan(world)

    assert plan.needs == [{
        "type": "old_photos", "count": 2, "from": "2026-12-01", "to": "2026-12-01",
        "days": [{"day": "2026-12-01", "camera": "ILCE-7M5", "on_card": 3, "already": 1,
                  "older": 2,
                  "older_files": ["DCIM/100MSDCF/A7V00001.ARW", "DCIM/100MSDCF/A7V00002.ARW"],
                  "already_files": ["DCIM/100MSDCF/A7V00003.ARW"]}],
        "known_on_drive": 1}]
    assert [(i.rel.rsplit("/", 1)[-1], i.status) for i in plan.items] == [
        ("A7V00001.ARW", "old"), ("A7V00002.ARW", "old"), ("A7V00003.ARW", "imported"),
        ("A7V00004.ARW", "new")]


def test_photos_already_on_the_drive_before_muninn_are_known_by_content(world):
    old = world.card.photo("A7V00001.ARW", "2026-11-09T10:00:00.000", size=30_000)
    new = world.card.photo("A7V00002.ARW", "2026-12-04T10:00:00.000", size=30_000)
    month = world.work / "2026-11-00-Hawaii"
    raw = month / "Photos/RAW"
    raw.mkdir(parents=True)
    (raw / "20261109-Waimea-0001.ARW").write_bytes(old.read_bytes())   # renamed long ago
    (raw / "20261109-Waimea-0002.ARW").write_bytes(b"x" * 30_000)      # same size, other photo

    assert world.engine.seed(month)["added"] == 2
    _, plan = _plan(world)

    assert [(i.rel.rsplit("/", 1)[-1], i.status, i.action) for i in plan.items] == [
        ("A7V00001.ARW", "imported", "skip"), ("A7V00002.ARW", "new", "copy")]
    assert new.exists()


def test_with_the_full_check_even_a_difference_between_the_samples_is_seen(tmp_path):
    world = World(tmp_path, profile={"import": {"confirm_known": "full"}})
    photo = world.card.photo("A7V00001.ARW", size=900_000)
    world.import_card()
    damage(photo, at=200_000)       # outside the three samples a quick look reads
    scan, plan = _plan(world)
    assert (plan.items[0].status, plan.items[0].action) == ("changed", "copy")
    world.engine.run(plan)
    assert world.files_under(world.work) == [f"{CULL}/20261204-A7V00001-2.ARW",
                                             f"{CULL}/20261204-A7V00001.ARW"]
    world.engine.close()


def test_a_file_already_under_the_planned_name_is_compared_in_full_before_it_counts(world):
    same = world.card.photo("A7V00001.ARW", size=900_000)
    alike = world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000", size=900_000)
    cull = world.work / CULL
    cull.mkdir(parents=True)
    (cull / "20261204-A7V00001.ARW").write_bytes(same.read_bytes())    # put there by hand, before
    (cull / "20261204-A7V00002.ARW").write_bytes(alike.read_bytes())
    damage(cull / "20261204-A7V00002.ARW", at=200_000)                 # looks alike, is not

    # Reading the drive first was skipped, so nothing is known about these two files.
    _, plan, result = world.import_card(skip_learning=True)

    assert [i.action for i in plan.items] == ["adopt", "adopt"]        # a quick look says "same"
    assert result["state"] == "completed" and result["done"] == 2
    # The run read all four files in full: one really was the same, one was not.
    assert world.files_under(world.work) == [
        f"{CULL}/20261204-A7V00001.ARW", f"{CULL}/20261204-A7V00002-2.ARW",
        f"{CULL}/20261204-A7V00002.ARW"]
    assert (cull / "20261204-A7V00002-2.ARW").read_bytes() == alike.read_bytes()
    rows = world.engine.ledger.db.execute("SELECT rel, state FROM copies ORDER BY rel").fetchall()
    assert [(r["rel"], r["state"]) for r in rows] == [
        (f"{CULL}/20261204-A7V00001.ARW", "verified"),
        (f"{CULL}/20261204-A7V00002-2.ARW", "verified")]


@pytest.mark.parametrize("seed", [1, 2, 3, 4, 5])
def test_whatever_is_on_the_card_nothing_new_is_skipped(tmp_path, seed):
    """Many random cards: every skipped file is byte for byte on the working drive."""
    rng = random.Random(seed)
    world = World(tmp_path)
    sizes = [rng.choice([700, 4_000, 70_000, 192 * 1024, 300_000, 700_000]) for _ in range(24)]
    for n, size in enumerate(sizes):
        world.card.photo(f"A7V{n:05d}.ARW", f"2026-12-04T10:{n:02d}:00.000", size=size)
    world.import_card()

    # The card comes back in a different state.
    folder = world.card_root / DCIM
    for n, size in enumerate(sizes):
        path = folder / f"A7V{n:05d}.ARW"
        what = rng.choice(["same", "renamed", "replaced", "flipped", "shorter", "gone"])
        if what == "renamed":
            path.rename(folder / f"DSC{rng.randrange(10**5):05d}_{n}.ARW")
        elif what == "replaced":           # same name, same size, another photo
            path.unlink()
            world.card.photo(path.name, f"2026-12-05T09:{n:02d}:00.000", size=size)
        elif what == "flipped":            # one byte, somewhere a quick look does read
            edge = min(size, 64 * 1024)
            at = rng.choice([rng.randrange(edge), size - 1 - rng.randrange(edge)])
            damage(path, at=at)
        elif what == "shorter" and size > 1_000:
            os.truncate(path, size - rng.randrange(1, 500))
        elif what == "gone":
            path.unlink()
    for n in range(6):                     # and some photos that are simply new
        world.card.photo(f"A7V9{n:04d}.ARW", f"2026-12-05T12:{n:02d}:00.000",
                         size=rng.choice(sizes))

    on_drive = {hashlib.sha256((world.work / f).read_bytes()).hexdigest()
                for f in world.files_under(world.work)}
    _, plan = _plan(world, include_old=True)
    assert plan.items
    for item in plan.items:
        digest = hashlib.sha256((world.card_root / item.rel).read_bytes()).hexdigest()
        if digest in on_drive:
            assert (item.status, item.action) == ("imported", "skip"), item.rel
        else:
            assert item.action == "copy", f"{item.rel} is new and would have been skipped"

    # After the run every file of the card is on the drive, whole.
    world.engine.run(plan)
    on_drive = {hashlib.sha256((world.work / f).read_bytes()).hexdigest()
                for f in world.files_under(world.work)}
    for f in world.files_under(world.card_root):
        assert hashlib.sha256((world.card_root / f).read_bytes()).hexdigest() in on_drive
    world.engine.close()


def test_a_drive_with_photos_muninn_never_read_asks_to_be_read_first(world):
    """Photos imported by hand before Muninn must not come back as "new" by surprise."""
    old = world.card.photo("A7V00001.ARW", "2026-11-09T10:00:00.000", size=30_000)
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.month()
    raw = world.work / "2026-11-00-Hawaii/Photos/RAW"
    raw.mkdir(parents=True)
    (raw / "20261109-Waimea-0001.ARW").write_bytes(old.read_bytes())     # filed long ago
    (world.work / "2026-10-00-Nothing/Photos/RAW").mkdir(parents=True)   # an empty month

    scan = world.engine.scan(world.card_root)
    plan = world.engine.plan(scan)
    assert plan.needs[0] == {"type": "learn_drive", "folders": 1, "names": ["2026-11-00-Hawaii"]}
    assert not plan.ready
    # Going on without reading is allowed, and then the old photo looks new.
    skipped = world.engine.plan(scan, PlanOptions(skip_learning=True))
    assert skipped.ready and skipped.summary["photos_new"] == 2

    before = world.files_under(world.work)
    events = []
    assert world.engine.learn_working_drive(events.append) == {
        "folders": 1, "files": 1, "added": 1, "known": 0}
    assert events[-1]["phase"] == "learn" and events[-1]["folder"] == "2026-11-00-Hawaii"
    assert world.files_under(world.work) == before                       # reading wrote nothing

    plan = world.engine.plan(scan)
    assert plan.ready
    assert plan.summary["photos_new"] == 1 and plan.summary["already_imported"] == 1
    assert world.restart().unread_folders() == []                        # remembered


def test_folders_muninn_filled_itself_never_need_reading(world):
    world.month()
    world.card.photo("A7V00001.ARW", "2026-12-04T10:00:00.000", size=30_000)
    world.card.sony_clip("C0001.MP4")
    _, _, result = world.import_card()
    assert result["state"] == "completed" and result["done"] >= 2
    world.card.photo("A7V00002.ARW", "2026-12-05T09:00:00.000", size=30_000)    # shot the next day

    engine = world.restart()
    again = engine.plan(engine.scan(world.card_root))
    assert again.needs == [] and again.summary["photos_new"] == 1
    assert engine.unread_folders() == []


def test_reading_the_drive_first_can_be_turned_off_in_the_settings(tmp_path):
    world = World(tmp_path, profile={"import": {"learn_working_drive": "never"}})
    photo = world.card.photo("A7V00001.ARW", "2026-11-09T10:00:00.000", size=30_000)
    raw = world.work / "2026-11-00-Hawaii/Photos/RAW"
    raw.mkdir(parents=True)
    (raw / "20261109-A7V00001.ARW").write_bytes(photo.read_bytes())
    _, plan = _plan(world)
    assert [n["type"] for n in plan.needs] == []

