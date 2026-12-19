"""macOS saying no ("Operation not permitted", EPERM) is named as such (decision 59).

A folder in Documents, Desktop or Downloads, a network drive, an external drive or a card
can be closed to Muninn by a privacy setting of the Mac: a "Don't Allow" clicked once, or a
place macOS never asks about (Full Disk Access). Before, that came out as an internal
error with no folder named, or as a drive "not connected". Now it is `not_permitted`, with
the path that was refused, the step, and the line of the engine, so the window can name
the folder and send the person to Privacy & Security.

macOS is not asked here: the refusal is made up by putting an EPERM where macOS would.
"""

import dataclasses
import errno
import io
import json
import os
from pathlib import Path

import pytest

from helpers import World
from muninn.errors import NotPermitted, SourceGone, VolumeNotFound, not_permitted, refused
from muninn.server import Server

EPERM = os.strerror(errno.EPERM)


@pytest.fixture
def world(tmp_path):
    w = World(tmp_path)
    w.card.photo("A7V00001.ARW")
    yield w
    w.engine.close()


def refuse(monkeypatch, *roots: Path) -> None:
    """Make macOS refuse to open these folders and everything in them, as a "Don't Allow"
    does: their names can be looked up, their content cannot be read."""
    closed = [os.path.realpath(r) for r in roots]

    def shut(path) -> bool:
        if isinstance(path, int):
            return False
        here = os.path.realpath(os.fspath(path))
        return any(here == c or here.startswith(c + os.sep) for c in closed)

    def wrap(real):
        def guarded(path=".", *args, **kwargs):
            if shut(path):
                raise PermissionError(errno.EPERM, EPERM, os.fspath(path))
            return real(path, *args, **kwargs)
        return guarded

    for name in ("scandir", "listdir", "mkdir"):
        monkeypatch.setattr(os, name, wrap(getattr(os, name)))


def test_refused_is_eperm_only():
    assert refused(PermissionError(errno.EPERM, EPERM, "/x"))
    # A folder's own permissions are another matter, changed elsewhere.
    assert not refused(PermissionError(errno.EACCES, "Permission denied", "/x"))
    assert not refused(OSError(errno.EIO, "Input/output error"))
    assert not refused(None)


def test_the_error_keeps_the_path_or_says_the_step_and_the_line():
    named = not_permitted(PermissionError(errno.EPERM, EPERM, "/Users/you/Documents/Photos"),
                          step="open the working drive")
    assert named.code == "not_permitted"
    assert named.details["path"] == "/Users/you/Documents/Photos"
    assert "/Users/you/Documents/Photos" in str(named) and "open the working drive" in str(named)
    # Python gave no path: the step and the line say where it happened.
    blind = not_permitted(PermissionError(errno.EPERM, EPERM), step="drives", where="x.py:3 in f")
    assert blind.details["path"] == ""
    assert "step: drives" in str(blind) and "at x.py:3 in f" in str(blind)


def test_a_folder_chosen_in_documents_that_macos_refuses_is_named_not_away(world, monkeypatch):
    folder = world.tmp / "Documents" / "Photos"
    folder.mkdir(parents=True)
    refuse(monkeypatch, world.tmp / "Documents")
    world.settings.data["working_drive"] = {"name": "", "uuid": "", "path": str(folder)}

    with pytest.raises(NotPermitted) as info:
        world.engine.working_drive()
    assert info.value.details["path"] == str(folder)
    assert info.value.details["drive"] == "working drive"
    assert info.value.details["step"] == "open the working drive"

    # The drives of the settings say it too, with the folder, for the setup screen.
    [working, *_] = world.engine.drives_status()
    assert working["connected"] is False
    assert working["problem_code"] == "not_permitted"
    assert working["problem_path"] == str(folder)

    # A folder that is not there is still a drive that is away, not a refusal.
    world.settings.data["working_drive"]["path"] = str(world.tmp / "Nowhere")
    with pytest.raises(VolumeNotFound):
        world.engine.working_drive()
    assert world.engine.drives_status()[0]["problem_path"] == ""


def test_a_drive_macos_refuses_is_named_by_its_place(world, monkeypatch):
    refuse(monkeypatch, world.work)
    with pytest.raises(NotPermitted) as info:
        world.engine.working_drive()                    # found by its name and disk ID
    assert info.value.details["path"] == str(world.work)
    # The backup drive is still fine, and still said to be.
    status = {d["role"]: d for d in world.engine.drives_status()}
    assert status["working"]["problem_code"] == "not_permitted"
    assert status["backup"]["connected"] is True and status["backup"]["problem_path"] == ""


def test_a_card_macos_refuses_is_reported_not_left_out(world, monkeypatch):
    card = world.adapter.volumes["CARD"]
    world.adapter.volumes["CARD"] = dataclasses.replace(card, removable=True, fs_type="ExFAT")
    other = world.adapter.add("ARCHIVE", world.tmp / "ARCHIVE", "A-UUID")
    world.adapter.volumes["ARCHIVE"] = dataclasses.replace(other, removable=True, fs_type="APFS")
    refuse(monkeypatch, world.card_root, world.tmp / "ARCHIVE")

    refused_cards: list[dict] = []
    assert world.engine.list_sources(refused_cards) == []
    # The card is named; a refused Mac drive (APFS) may be a Time Machine disk: left alone.
    assert refused_cards == [{"name": "CARD", "root": str(world.card_root)}]
    # Whoever does not ask for them gets the cards as before.
    assert world.engine.list_sources() == []


def test_reading_a_card_macos_refuses_is_a_refusal_not_a_pulled_card(world, monkeypatch):
    refuse(monkeypatch, world.card_root)
    with pytest.raises(NotPermitted) as info:
        world.engine.scan(world.card_root)
    assert not isinstance(info.value, SourceGone)
    assert info.value.details["path"].startswith(str(world.card_root))
    assert info.value.details["step"] == "read the card"


def test_a_run_refused_on_the_way_stops_at_once_with_its_word(world):
    world.card.photo("A7V00002.ARW", "2026-12-04T10:00:01.000")
    world.card.photo("A7V00003.ARW", "2026-12-04T10:00:02.000")
    world.adapter.fail_code = errno.EPERM
    world.adapter.fail_write["*"] = 0                   # the first file written is refused
    _, _, result = world.import_card()

    # Not three files failed one by one: the run stops, said as macOS refusing.
    assert result["state"] == "interrupted"
    assert result["reason_code"] == "not_permitted"
    assert result["failed"] == 0 and result["left"] == 3
    assert "macOS did not let Muninn" in result["reason"] and "step: copy" in result["reason"]


def test_a_project_folder_macos_refuses_to_make(tmp_path, monkeypatch):
    world = World(tmp_path, profile={"folders": {"month_folder": "{yyyy}-{mm}-{dd}-{project}"}})
    real_mkdir = os.mkdir

    def no(path, *args, **kwargs):                      # the drive reads, but nothing is made
        if str(world.work) in os.fspath(path):
            raise PermissionError(errno.EPERM, EPERM, os.fspath(path))
        return real_mkdir(path, *args, **kwargs)

    monkeypatch.setattr(os, "mkdir", no)
    with pytest.raises(NotPermitted) as info:
        world.engine.project_folder("Bali", month="2026-12", day=4, create=True)
    assert info.value.details["path"].startswith(str(world.work))
    assert info.value.details["step"] == "make the project folder"
    world.engine.close()


def _serve(engine, *requests: dict) -> list[dict]:
    """The engine behind the window, in this process: requests in, answers out."""
    lines = [json.dumps({"id": n, **r}) for n, r in enumerate(requests, 1)]
    lines.append(json.dumps({"id": 0, "method": "shutdown"}))
    out = io.StringIO()
    Server(lambda: engine, io.StringIO("\n".join(lines) + "\n"), out, log=io.StringIO()).serve()
    return [json.loads(line) for line in out.getvalue().splitlines()]


def test_the_choose_button_path_says_which_folder_was_refused(world, monkeypatch):
    """What the window sends once a folder is picked with "Choose a folder…": the draft's
    working drive as a path, in `preview`. The answer names the refused folder."""
    folder = world.tmp / "Desktop" / "Shoots"
    folder.mkdir(parents=True)
    refuse(monkeypatch, world.tmp / "Desktop")
    patch = {"working_drive": {"name": "", "uuid": "", "path": str(folder)}}
    [answer, _] = _serve(world.engine, {"method": "preview", "params": {"patch": patch}})
    assert answer["ok"], answer
    working = next(d for d in answer["result"]["drives"] if d["role"] == "working")
    assert working["problem_code"] == "not_permitted" and working["problem_path"] == str(folder)
    # The English sentence, for "Technical details", says the step in full words.
    assert working["problem"].endswith("step: open the working drive")


def test_a_refusal_where_none_was_expected_still_names_the_step_and_the_line(world, monkeypatch):
    def blind():
        raise PermissionError(errno.EPERM, EPERM)       # no path, as os.getcwd() gives it
    monkeypatch.setattr(world.engine, "drives_status", blind)
    [answer, _] = _serve(world.engine, {"method": "drives"})
    assert not answer["ok"]
    error = answer["error"]
    assert error["code"] == "not_permitted"
    assert error["details"]["path"] == "" and error["details"]["step"] == "drives"
    assert "in do_drives" in error["details"]["where"]
    assert "step: drives" in error["message"] and "server.py:" in error["message"]


def test_other_errors_stay_internal(world, monkeypatch):
    def broken():
        raise KeyError("dest_root")
    monkeypatch.setattr(world.engine, "drives_status", broken)
    [answer, _] = _serve(world.engine, {"method": "drives"})
    assert answer["error"]["code"] == "internal" and answer["error"]["details"] == {}
