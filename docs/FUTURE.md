# Possible later

Options that were thought through and set aside. Nothing here is built, and
nothing here is promised. Each entry says what it would give, what it would
cost, and what Pierre said.

## Back up the Photos Inbox too (2026-12-08)

Today the backup to the archive drive takes only what left the inbox for its
final folder. The home screen says so: "Photos Inbox, Is never backed up".

**What it would give.** A second copy of every imported photo before the cull,
so a card would be safe to format before culling. Today that needs the extra
field backup drive.

**What it would cost.** Two problems, both from the rule that a backup never
erases:

- Rejects pile up. The photos cleared from the inbox would stay on the archive
  drive.
- Duplicates. A kept photo moves to its final folder, the next backup copies
  it there, and its inbox copy stays on the archive drive too.

**How it could be built.** The copy on the archive drive follows the photo.
Muninn knows each photo by its content, so when a photo leaves the inbox for a
final folder, its archive copy is moved to the same place; when a photo is
cleared, its archive copy is moved to a "To delete" folder on the archive
drive. Moved, never erased. It would be a setting, off by default.

**Pierre:** "document as a future possible option. i dont need it now at all."

Since decision 34 there is no archive backup at all, and the card is copied
whole to the backup drive before any cull. This option has no use any more.

## The archive backup made by Muninn (taken out 2026-12-08)

Muninn copied what was kept to an archive drive, brought the XMP files up to
date there and replaced a photo that was saved again (decisions 30 to 33). It
was removed by decision 34, which says why. The code is in the history under
the tag `archive-backup-last`.

**If it comes back**, it needs one more thing it never had: the copy on the
archive drive has to follow a file that is moved on the working drive (a
rename on the archive drive, never an erase). Without that the archive drive
keeps every file at the place it had on the day of its backup.

## Counting a drive filled by another tool as the second copy (2026-12-08)

Muninn would copy nothing to that drive. It would look there for each imported
file at the same folder and name as on the working drive, read it, compare it
with the checksum of the import, and count it as the second copy for "Safe to
format". The engine had it (`verify_second_copies`, tag `archive-backup-last`).

**Why it is out.** It only works while Muninn knows where every file is on the
working drive, which is the following of moved files that decision 34 ended.
Pierre also found it hard to say what it checks.

## A "To delete" folder for videos (2026-12-08)

Thought of when a clip thrown away by hand kept its card "not safe". Decision
34 removed the problem: what is deleted on the working drive after the import
no longer changes the answer. **Pierre:** "no - especially if we drop archive
idea".

## Asking for the project while a card is imported (taken out 2026-12-08)

A clean import asked for the project of a new month, and which folder to use
when a month had two, so that clips could go straight into the month's folder.
Decision 35 took it out: clips wait in the Videos Inbox and project folders
are made on request. The last version with the questions is the commit before
decision 35 (the tag `archive-backup-last` has them too).

## A project folder made by itself each new month (2026-12-08)

Pierre's first words for the project folder row were "Created monthly fresh or
on request". Only "on request" was built: he then chose "keeping it as a user
action". Making one by itself would need a moment to do it (the first import
of a month, or the first time the window opens that month) and a name with no
project word in it. To think about again if the button turns out to be one
click too many.

## Other ways to make the download (2026-12-09)

Set aside when the download was made (decision 37):

- **PyInstaller or py2app.** One more tool between the code and the app, with
  its own way of starting Python. The engine as plain files, started as in
  every other build, is easier to trust and to check.
- **The Python.framework of python.org.** Already made for Apple Silicon and
  Intel, but meant to be installed in `/Library`; moving it into an app means
  rewriting its links. python-build-standalone is made to be moved.
- **dmgbuild** writes the window of a disk image without Finder. It is a Python
  package from PyPI, and running it from the build was refused when the
  download was made. Finder does the same through AppleScript.
- **Only Apple Silicon.** Half the size of the code, so a smaller download.
  To do once Intel Macs are no longer worth it: macOS 26 is the last for them.

## Updates from inside the app (2026-12-09)

Done on 2026-12-11 (decision 47). What was set aside then:

- **The feed on pierretlambert.com** instead of GitHub. It would work while the
  repository is private, but the file would have to be sent to the website at
  each release, and a mistake there would offer a version that is not out.
- **Sparkle's `generate_appcast`**, which writes the feed from a folder of
  every version. It needs all the old disk images at hand; Muninn's feed holds
  one version, written by `app/packaging/appcast.py`.
- **Delta updates** (only what changed). Most of the download is Python, which
  rarely changes, so they would help; they need the previous version at hand
  when a release is made.
- **A signed feed** (`SURequireSignedFeed`), which also protects the words of
  the update window. A further step once releases are routine.
- **Installing by itself, without asking** (`SUAutomaticallyUpdate`). Muninn
  asks, and shows what changed: a person should know which version reads
  their cards.
- **The LetsMove library** for decision 48: own code was smaller.

## ExifTool without the Perl of macOS (2026-12-09)

ExifTool runs with `/usr/bin/perl`. Apple said in 2019 that scripting languages
would not stay in macOS forever; Python 2 went in macOS 12.3, Perl is still
there in macOS 27. If it goes, the app would carry a Perl of its own, or read
dates and ratings another way. Until then nothing to do: without ExifTool
the engine still works, with the files' own dates, and says so.

## Comparing the photos a drive already held by itself (2026-12-09)

When a card holds photos that the working drive already had before Muninn,
the window offers "Compare with the card" (decision 38). It could do it by
itself as soon as the card is read. Set aside: on a first card whose photos
are all on the drive already, that is the whole card read twice, many minutes
with the card held in, for someone who only wanted to see what is new. The
click costs little and says what is about to happen. `import.confirm_known:
"full"` stays for people who want every known file read in full by a plan.

## Project folders under an earlier name that Muninn never read (2026-12-11)

Project folders are found by the name the settings give them now, and by what
the ledger remembers: every project folder it read once or made itself
(decision 40). A folder that has the look of an earlier name and that Muninn
never read is neither. A file moved into it is not looked for there, and it
is not offered to be read. It cannot happen on a drive that was read before
the name changed. If it ever matters: remember every name the settings had,
and look under all of them.

## Words of your own in file names (2026-12-11)

The words of your own (`{client}`, decision 42) are asked when a project folder
is made. They could go in the names of photos and clips too, but a file is
named at import, when no project folder is chosen, so there is nothing to fill
them with. Pierre said to leave file names out for now.

## More about opening when a card goes in (2026-12-11)

Set aside when the switch "Open Muninn when a memory card goes in" was made
(decision 44):

- **A card already in when the Mac starts.** The watcher only answers drives
  mounted after it starts. Opening for a card found at login would also open
  Muninn at every login while a card sits in the reader.
- **Two cards at once.** Muninn takes the first card; the watcher brings the
  window to the front for the second one, which then waits. Choosing between
  them is a screen of its own.
- **Only real cards.** Pierre's first wish was "a memory card, not just a
  SSD". A drive's bus (SD, USB) or its size could tell a card from an SSD, but
  a card in a USB reader and an SSD look alike to macOS, and cards pass 512 GB.
  The DCIM folder was kept as the only rule.

## Choosing the folders inside a project at each import (2026-12-11)

The mockup said "No mapping step": the folders come from the settings, or two
inboxes for a folder laid out another way. A step to point the photos and the
clips at other folders of the project was set aside: one more screen, and the
settings already say where things go.

## The raven on the other screens (2026-12-12)

Decision 50 gave the welcome its film; decision 51 brought the same raven to
the reading, copying and comparing screens and the landing on the done screen.
The starting screen keeps its short `RavenFlight`. Two choices were thought
through for the welcome and set aside for now:

- **Moving while the app is in the background.** The film stops when Muninn
  is not the app in front, even if its window can be seen, as the brief asks
  for the battery. A window left open beside another app then shows the
  raven still, wherever it was.
- **Separate pictures for each pose.** Drawing the side view as its own
  artwork and crossfading would look finer in a still, but the brief forbids
  swapping or fading the bird, and the logo's own parts keep the rune exact.

## The raven's later moments (2026-12-12)

Pierre listed these for later phases; they were built the same day (decision
53, `docs/RAVEN_ANIMATIONS.md`, `docs/RAVEN_EASTER_EGGS.md`), some a little
differently from this first list:

- **Landing on the inbox** plays when your own "Clear the rest" or "Hide for
  now" leaves nothing to sort, not when the last photos leave To Cull: Muninn
  does not watch the working drive between visits, so it could not know.
- **The feather** falls as the raven takes off, not from the raven at rest:
  at rest nothing is drawn.

Set aside, for now:

- **A raven that turns round to look to its right.** Its body faces left; to
  the right it looks with its eyes and a cock of the head only.
- **Sounds**, and **a setting to turn the playful moments off**: the brief
  ruled out both; the moments are rare and short.
- **A raven in the window while another app is in front**: still the rule of
  decision 51, for the battery.

## The raven's home and perches (2026-12-12)

Decision 54 made the logo his home and the pictures his perches. Thought
through and set aside:

- **Keeping his place on a perch across visits.** A new screen puts him back
  in the middle of his perch: calmer, and never wrong after a resize.
- **A flight from one picture to another without a new screen**, when the
  working drive comes or goes and the inbox appears or goes while "Put a card
  in" stays. The whole screen changes then, and he simply stands on the new
  picture, as on any new visit.
- **Hops while Huginn stands with him.** The pair stays as it landed.
- **A raven on the clear screen's question.** He waits on the inbox; while the
  question shows he is not drawn, and he is back on the inbox after it.

## Reporting a problem (2026-12-17)

Decision 58 made "Report a problem" open the GitHub form, filled in, in the
browser. Thought through and set aside:

- **Sending the report from the app.** It would need a server or a GitHub
  token inside the app, and the person could not read first what goes out.
- **Falling back to the Mac's Python when the app's own one fails.** It hid
  the reason, could open Apple's dialog for the developer tools, and ran the
  engine with a Python the app was never checked with.
