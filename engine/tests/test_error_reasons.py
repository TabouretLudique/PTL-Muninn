"""Each error the window says in its own language carries a stable reason: `ui_reason`.

The window never reads the English sentence of an error. Where one code covers
several cases (a card that is gone, or another card in its place), the engine adds a
word for the case to `details`, and the window says it in the chosen language
(decision 55). These tests hold each word to the case it names, and hold back a word
where the case is not certain: an unreadable folder is not a missing card.
"""

import dataclasses
import json
import os
from pathlib import Path

import pytest

from helpers import World
from muninn import config
from muninn.errors import (ConfigError, DestinationExists, DestinationGone, MuninnError,
                           SourceGone, VolumeMismatch, VolumeNotFound)
from muninn.planner import PlanOptions


def _reason(info) -> str:
    return info.value.details.get("ui_reason", "")


@pytest.fixture
def world(tmp_path):
    w = World(tmp_path)
    w.card.photo("A7V00001.ARW")
    yield w
    w.engine.close()


def test_a_drive_that_is_not_set_is_told_from_one_that_is_away(world):
    with pytest.raises(VolumeNotFound) as info:
        world.engine.resolve_drive({}, "backup drive")
    assert _reason(info) == "backup_unset" and info.value.details["drive"] == "backup drive"
    with pytest.raises(VolumeNotFound) as info:
        world.engine.resolve_drive({"name": ""}, "working drive")
    assert _reason(info) == "working_unset"
    # Away: the window names the drive itself, from `drive`. No reason is needed.
    world.adapter.unplug("BACKUP")
    with pytest.raises(VolumeNotFound) as info:
        world.engine.resolve_drive({"name": "BACKUP"}, "backup drive")
    assert _reason(info) == ""


def test_two_drives_with_one_name_are_told_from_a_drive_that_is_not_the_one(world):
    twin = world.adapter.add("WORK-2", world.tmp / "WORK-2", "W2-UUID")
    world.adapter.volumes["WORK-2"] = dataclasses.replace(twin, name="WORK")
    with pytest.raises(VolumeMismatch) as info:
        world.engine.resolve_drive({"name": "WORK"}, "working drive")
    assert _reason(info) == "duplicate_drives"
    # The drives of the settings carry it too, for the screen that waits for a card.
    world.settings.data["working_drive"] = {"name": "WORK", "uuid": "", "path": ""}
    status = {d["role"]: d for d in world.engine.drives_status()}
    assert status["working"]["problem_code"] == "volume_mismatch"
    assert status["working"]["problem_reason"] == "duplicate_drives"
    assert status["backup"]["problem_reason"] == ""
    # The same name on another disk: a mismatch with no reason.
    with pytest.raises(VolumeMismatch) as info:
        world.engine.resolve_drive({"name": "WORK", "uuid": "SOMEONE-ELSE"}, "working drive")
    assert _reason(info) == ""


def test_the_backup_drive_refusals_each_have_their_reason(tmp_path):
    world = World(tmp_path)
    world.card.photo("A7V00001.ARW")
    scan = world.engine.scan(world.card_root)
    with pytest.raises(ConfigError) as info:
        world.engine.plan(scan, PlanOptions(mode="clean_import", to="backup"))
    assert _reason(info) == "backup_only"
    # The same drive by name: the settings say so, field by field.
    world.settings.data["backup_drive"] = dict(world.settings["working_drive"])
    with pytest.raises(ConfigError) as info:
        world.engine.plan(scan, PlanOptions(mode="field_backup", to="backup"))
    assert [i["code"] for i in info.value.details["issues"]] == ["same_drive"]
    # A folder of the working drive: only the connected drives can tell.
    world.settings.data["backup_drive"] = {"name": "", "uuid": "",
                                           "path": str(world.work / "Copies")}
    (world.work / "Copies").mkdir()
    with pytest.raises(ConfigError) as info:
        world.engine.plan(scan, PlanOptions(mode="field_backup", to="backup"))
    assert _reason(info) == "same_drive"
    world.settings.data["backup_drive"] = {"name": "", "uuid": "", "path": ""}
    with pytest.raises(ConfigError) as info:
        world.engine.plan(scan, PlanOptions(mode="field_backup", to="backup"))
    assert _reason(info) == "backup_unset"
    world.engine.close()


def test_settings_that_are_not_complete_carry_their_issues(world):
    scan = world.engine.scan(world.card_root)
    world.settings.data["names"]["photo"] = "{nope}"
    with pytest.raises(ConfigError) as info:
        world.engine.plan(scan, PlanOptions())
    issues = info.value.details["issues"]
    assert issues and set(issues[0]) == {"field", "code", "message"}


def test_a_run_that_is_not_known(world):
    for call in (world.engine.resume, world.engine.session_info):
        with pytest.raises(MuninnError) as info:
            call(404)
        assert _reason(info) == "run_missing"


def test_a_missing_card_another_card_and_an_unreadable_source_are_three_cases(world):
    source_id = "vol:C-UUID"
    world.engine._check_source(world.card_root, source_id)        # the card is there
    hidden = world.adapter.unplug("CARD")
    with pytest.raises(SourceGone) as info:
        world.engine._check_source(world.card_root, source_id)
    assert _reason(info) == "card_missing"
    # Another card in the reader, at the same place.
    world.adapter.add("CARD", world.card_root, "OTHER-CARD")
    with pytest.raises(SourceGone) as info:
        world.engine._check_source(world.card_root, source_id)
    assert _reason(info) == "wrong_card" and hidden.exists()
    # A folder that is not there, or cannot be read, is not a card to put back.
    with pytest.raises(SourceGone) as info:
        world.engine.scan(world.tmp / "nowhere")
    assert _reason(info) == ""


def test_a_run_cut_short_waits_for_its_own_card(world):
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")

    def hook(stage, ctx):
        if stage == "item_start" and ctx["rel"].endswith("A7V00002.ARW"):
            world.adapter.unplug("CARD")

    world.restart(hook)
    _, _, result = world.import_card()
    assert result["state"] == "interrupted" and result["reason_code"] == "source_gone"
    world.restart()
    with pytest.raises(SourceGone) as info:
        world.engine.resume(result["id"])
    assert _reason(info) == "card_missing"


def test_a_destination_that_is_another_drive_is_told_from_one_that_went(world):
    world.engine._check_dest(world.work, "")
    with pytest.raises(DestinationGone) as info:
        world.engine._check_dest(world.work, "some-other-drive")
    assert _reason(info) == "wrong_destination"
    world.adapter.unplug("WORK")
    with pytest.raises(DestinationGone) as info:
        world.engine._check_dest(world.work, "")
    assert _reason(info) == ""


def test_project_folders_say_what_is_wrong_with_the_folder(world):
    world.month()
    (world.work / "Holidays").mkdir()
    engine = world.engine
    cases = {"": "project_required", "/somewhere/else": "project_invalid",
             "Photos Inbox": "project_reserved", "Nothing here": "project_missing"}
    for folder, reason in cases.items():
        with pytest.raises(ConfigError) as info:
            engine._inside_drive(world.work, folder)
        assert _reason(info) == reason, folder
    with pytest.raises(ConfigError) as info:
        engine.project_done("")
    assert _reason(info) == "project_required"
    with pytest.raises(ConfigError) as info:
        engine.project_folder("Bali", month="2026-13")
    assert _reason(info) == "month"


def test_a_project_folder_that_exists_or_cannot_be_made(tmp_path, monkeypatch):
    world = World(tmp_path, profile={"folders": {"month_folder": "{yyyy}-{mm}-{dd}-{project}"}})
    with pytest.raises(ConfigError) as info:
        world.engine.project_folder("Bali", month="2026-12", day=40)
    assert _reason(info) == "day"
    made = world.engine.project_folder("Bali", month="2026-12", day=4, create=True)
    with pytest.raises(DestinationExists) as info:
        world.engine.project_folder("Bali", month="2026-12", day=4, create=True)
    assert _reason(info) == "folder_exists"

    real_mkdir = Path.mkdir

    def refuse(self, *args, **kwargs):
        if world.work in self.parents:
            raise PermissionError(13, "Permission denied")
        return real_mkdir(self, *args, **kwargs)

    monkeypatch.setattr(Path, "mkdir", refuse)
    with pytest.raises(DestinationGone) as info:
        world.engine.project_folder("Java", month="2026-12", day=5, create=True)
    assert _reason(info) == "folder_create"
    assert made["created"] and not (world.work / made["name"].replace("Bali", "Java")).exists()
    world.engine.close()

    off = World(tmp_path / "off", profile={"folders": {"project_folders": False}})
    with pytest.raises(ConfigError) as info:
        off.engine.project_folder("Bali")
    assert _reason(info) == "project_disabled"
    off.engine.close()


def test_settings_and_profiles_that_cannot_be_read(tmp_path):
    with pytest.raises(ConfigError) as info:
        config.split_rel("Photos/../RAW")
    assert _reason(info) == "path"
    with pytest.raises(ConfigError) as info:
        config.format_date_pattern("{yyyy}-{nope}", 2026, 12)
    assert _reason(info) == "pattern"

    data = tmp_path / "data"
    data.mkdir()
    config.settings_path(data).write_text("{ not json", encoding="utf-8")
    with pytest.raises(ConfigError) as info:
        config.load_settings(data)
    assert _reason(info) == "settings_read"

    broken, listed = tmp_path / "broken.json", tmp_path / "list.json"
    broken.write_text("{", encoding="utf-8")
    listed.write_text(json.dumps([1, 2]), encoding="utf-8")
    for path in (broken, listed):
        with pytest.raises(ConfigError) as info:
            config.load_profile(path)
        assert _reason(info) == "profile_invalid"
    with pytest.raises(ConfigError) as info:
        config.find_profile("nobody", [tmp_path])
    assert _reason(info) == "profile_missing"
    with pytest.raises(ConfigError) as info:
        config.apply_profile(data, {"folderz": {}})
    assert _reason(info) == "settings_unknown"
    assert os.path.exists(config.settings_path(data))      # the settings were not replaced
