# The raven's animations

Muninn is the raven of the logo. Across the app he is one character seen three
ways: **the rune** (the exact logo, at rest in the header), **the flight**
(seen from above, on the copy's bar and round the card being read), and **the
guardian** (seen from the side, perched on a card, a drive or the inbox). He is
calm and careful, curious, protective, now and then a little playful.

**The logo is his home; the pictures are his perches.** He lives in the logo
and goes out to stand on the card that waits, the new card (with or without
anything new on it), the done screen's card and the inbox. Every move has a
place it starts from and a place it ends on: he never appears from nowhere,
there is one Muninn at a time (two ravens only while Huginn flies with him),
and while he is out the logo stays the brand mark. Every
picture of him is drawn from the logo's own outline (`RavenRig`), in the logo's
amber; Huginn, his companion, is the same drawing in a paler honey gold.

The playful moments that are not part of the import are described in
[RAVEN_EASTER_EGGS.md](RAVEN_EASTER_EGGS.md).

## Where each moment plays

| Moment | When | Length | Where in the code |
|---|---|---|---|
| Welcome | the welcome screen | 10 s, looped | `WelcomeRaven.swift` |
| Reading flight | a card goes in: from the card that waits, the inbox, the logo or the air | 0.85 to 2.05 s | `ReadingFlight` |
| Round the card | the card or the working drive is read | loops, 3.4 s a turn | `RavenOrbit`, `OrbitPath` |
| Copying | the copy's bar | as long as the copy | `RavenBar`, `BarFlight` |
| Onto the card | the card has been read: from the flight round it onto its picture | 2.1 s | `OrbitLanding` |
| Landing | a copy ends: from the bar to the done screen's card | 2.15 to 2.45 s | `RavenLanding` |
| Huginn and Muninn | a copy ends with two checked copies (see the easter eggs) | 3.5 s | `PairFlight` |
| Home to the rune | the card was ejected, and macOS said so | 1.6 s flight, then 0.55 s of light | `HomeFlight`, `SealGlow` |
| Rest in the logo | after the flight home | 2.85 s, nothing drawn | `RavenStage.inLogo` |
| Out of the logo | after the rest, or the logo clicked during it | 2.65 s, then a look | `LogoDeparture` |
| Inbox guardian | your own "Clear the rest" or "Hide for now" leaves nothing to do | 2.6 s from where he stands | `PerchLoop` |
| The nod | "Hide for now" with other work still waiting | 0.75 s | `PerchMoments.nod` |
| Perched | the card that waits, the new card, the card with nothing new, the done screen's card, the inbox | still | `Perches`, `Perch` |

At rest the raven stands still and nothing is drawn again: no clock runs.

## Return to the rune (Phase 4)

The card is ejected. The app asks macOS to eject at once, exactly as before;
the raven plays only once macOS has said the card is out (`AppModel.ejected`
counts each success). A failed eject plays nothing.

1. **Anticipation and takeoff** (0.55 s, only if it was standing): a crouch, the
   wings open, a push off. The card it stood on stays drawn where it was and
   fades and shrinks behind it (the "ghost" card), with its badge.
2. **The flight home** (0.87 s): a curved path to the header, from the side
   view to the top view, banking into the turn, a glide at the end, shrinking
   all the way to the size of the logo's raven.
3. **The seal** (0.2 s): the raven turns into the exact rune pose and settles
   into the logo's card. During the approach the logo shows an **empty card**
   (the logo with its raven painted out, `LogoGeometry.emptyPatch`), so there
   are never two ravens in the header. The last picture is the logo itself,
   pixel for pixel; the PTL badge and the wordmark never move.
4. **The light** (0.55 s): a golden glow travels once round the card's outline
   and is gone.

The geometry comes from the real header: the screens publish where the logo
is (`.ravenPlace(.logo)`), so a wider or narrower window, another language or
the smallest window size all land in the same place. The screen behind it is
Home or the inbox, as before, and can be used at once.

Edge cases:

- **Ejected from a screen with no raven** (the card screen in a narrow window,
  an error screen): no flight; only the light goes round the logo (`seal`).
- **The card pulled out by hand**: not an eject, no animation.
- **A new card at once**: the new screen wins. From where he is in the air he
  turns toward the card being read; already in the logo, he flies out of it.
- **Another screen, a closed or hidden window**: the flight stops and he is in
  the logo; he comes out a moment after a screen with a perch is shown again
  (see below).
- **Huginn was standing on the backup drive**: he sinks into his drive while
  Muninn flies home.
- **The words of the screen never change.** The flight says nothing about
  copies, checks or formatting.

## Out of the logo (Phase 9)

The flight home and the light are as they were. Then:

| From the end of the eject's animation | What happens |
|---|---|
| 0 to 2.85 s | He rests in the logo. Nothing is drawn; the window can be used. |
| 2.85 to 3.25 s | The rune comes alive: its wings open (`LogoDeparture.opening`). |
| 3.25 to 4.35 s | He leaves the logo on a curve toward the screen's perch. The logo shows its empty card. |
| 4.35 to 5.5 s | He brakes, puts his feet out, lands, folds his wings and settles. The logo is the brand mark again. |

With the flight home (about 2.15 s), he is back on his perch about 6.5 s after
the eject. Where he goes is the screen's own perch, and what he does on landing
depends on it:

- **the inbox with photos or clips waiting**: he lands and looks down into it;
- **projects waiting**: he lands and looks toward the list of projects;
- **all caught up**: he lands, looks at you and blinks (never a celebration);
- **waiting for a card**: the card that waits, and later sleep;
- **another card already in**: from the logo straight into the flight round
  the card being read.

The wait is one one-shot wake-up (`RavenStage.nextWake`), never a clock. It is
set when the flight home ends and cancelled by anything that changes the
screen:

- **A click on the logo during the rest** brings him out at once, to the
  current perch; the wake-up is gone, so he does not come out a second time.
- **Another screen** with no perch (settings, a question): he stays in the
  logo, and comes out 1 s after a screen with a perch shows again.
- **The window hidden**: nothing waits; 1 s after it shows again he comes out.
- **A card while he rests**: no wait at all, he flies from the logo to the
  card being read. A card while he is coming out: on from where he is.
- **Reduce Motion**: no rest in the logo; he simply stands on the perch.

No real operation ever waits for him: the eject, reading, the inbox and every
button work from the first moment.

## The perches (Phase 9)

`Perch` (`RavenPerch.swift`) is where his feet may be on each picture,
measured on the picture itself:

- **the cards** (the card that waits, the new card, the card with nothing new,
  the done card): the flat of the top edge, between the rounded corner on the
  left and the cut corner on the right, less the room his body needs;
- **the inbox tile**: between its rounded corners, clear of the check mark when
  it shows one.

His feet are the anchor. Where he stands within that span (`RavenStage.Spot`)
is kept for the visit and reset on a new screen or another picture. A smaller
window draws the card smaller; the span follows it.

**The card with nothing new** now shows the same card as the new card's
screen, above its title, as large as the window allows (44, 34 or 26 points
high, or none before anything would scroll). Its title, numbers, checks,
warnings, buttons and drives are unchanged. He settles on it from the flight
round the card being read, and a moment later looks down at it, tilts his head
and blinks: he knows that card (`PerchMoments.recognize`). Then the usual
glances, rarely. Nothing new on the card never means it is safe to format: the
screen's words and badge say that, as before.

When the screen after reading has no picture for him (a question such as
"Where should this card go?", or a window so small that the card is left out),
he flies from the flight round the card home into the logo, without the light
of an eject, and comes out to the next perch the window shows.

**The inbox is a perch whenever it shows**: with photos, clips or projects
waiting, and also once it is all caught up. He is already standing there when
you come to the inbox (no entrance on a new visit, a refresh or a launch).
While perched, rarely and only by himself:

- a look down into the inbox (photos or clips waiting) or toward the list of
  projects (projects only), 20 to 40 s after he lands, then 45 to 90 s apart,
  three at most a visit;
- a tilt of the head and a blink when nothing waits;
- his head follows the pointer near him;
- after 100 to 160 s with nothing done, he sleeps.

The card that waits is his perch only on the plain "Put a card in" screen,
when nothing was ever imported.

## The inbox guardian and the nod (Phase 9)

Four cases are told apart (`AppModel.homeClear`, `inboxCaughtUp`):

1. **Nothing was ever imported**: the card that waits; no guardian.
2. **Your own action ended the work** ("Clear the rest", or "Hide for now" on
   the last project with nothing else waiting): the guardian.
3. **Coming back to an inbox already cleared**: he simply stands there.
4. **Work waits**: he stands there and looks at it now and then.

The guardian (`PerchLoop`, 2.6 s) starts from where he stands: a crouch, a
push off the inbox, one small circle above it, a landing, the wings folded, a
look at you, a tilt and a blink, and he stays. It also covers the projects-only
way of working: hiding the last project of an inbox that was never sorted ends
the work too (`homeClear`, where "All caught up" also needs photos sorted).

**Hide for now, more work left**: he looks down toward the row, nods once and
rests (0.75 s). Two hides at once give one nod; nothing is queued. Undo brings
the row back and he simply rests. Hiding is not checking, backing up or
culling, so it never brings the guardian while anything still waits.

If the card is ejected to a cleared inbox, the flight home wins; cleared while
he rests in the logo, he comes out with the guardian's circle on the way.

## The director

One object decides which moment plays: `RavenStage` (`RavenStage.swift`). The
moments themselves are in `RavenActs.swift`, each a pure function of time, so a
film can draw any moment exactly.

- **One moment at a time, by priority.** First a card going in or out, an
  error and a transfer; then the eject and the screen changes it brings; then
  the end of a copy and the guardian; then your play (hops, the logo); last the
  idle moments (a glance, sleep). A higher one cancels a lower one cleanly;
  nothing is queued for later. One Muninn at a time, except while Huginn and
  Muninn fly together.
- **Where he is** is always one of: in the logo, on the card that waits, on the
  inbox, on the new card, on the card with nothing new, on the done card, on a
  checked drive (Huginn and Muninn), or in flight. A card that goes in while he
  stands on the inbox: he takes off from there and joins the flight round the
  card being read, the inbox's tile going quietly from under him.
- **Screens say where things are**, never the other way round: each screen
  marks its card, drive, inbox tile and logo with `.ravenPlace(...)`, and one
  layer over the window (`RavenLayer`) draws the raven there. The layer takes
  no click except on the raven itself.
- **The engine is not involved.** The director only listens to the window:
  screen changes, a confirmed eject, a cleared inbox, the pointer over the
  window, clicks on the raven or the logo. Copying, detection, eject and the
  interface never wait for it.
- **Timing.** Moving moments draw at most sixty pictures a second on the
  Mac's monotonic clock (`TimelineView(.animation)`), and only while
  something moves. At rest the timeline is paused. The idle behaviours (sleep,
  a glance) use one one-shot wake-up each, set again when something changes.
- **Reduce Motion**: only still pictures. The raven stands where it would
  stand at the end of a moment, the logo stays the logo, nothing flies, hops,
  sleeps or glows.
- **A hidden window**: whatever moves stops at once.
- **In either order.** The window may show the new screen to the layer before
  it tells the stage that the screen changed. The stage keeps what the layer
  saw on the screen it left, so the raven leaving (going home, flying to the
  card) is found where it stood either way, and Huginn's room is settled as
  soon as the done screen is laid out.

## Checking it

- `PTLMuninn --raven-check` checks the rules without a window (293 checks on
  2026-12-12): every flight starts where the raven stood and ends exactly at
  its place (the home flight on the exact rune, out of the logo from the exact
  rune), no jump between two pictures, never more than one Muninn, the
  perches' spans, the hops, the rest in the logo and its wake-up, the
  priorities, Huginn's rules, the feather, Reduce Motion.
- `PTLMuninn --raven-trial` opens a real window and measures how often the
  raven is drawn and how much of the processor the window takes, at rest and
  while a moment plays. On 2026-12-12: at rest (waiting, on the done card,
  resting in the logo, on the inbox, after a hop) no picture is drawn and the
  window takes 0.01 to 0.06 % of one processor; the flight home draws 136
  pictures in 2.2 s and the way out of the logo 194, 16.7 ms apart; the
  pointer left still near the raven stops the drawing within a second; a
  hidden window draws nothing.
- `MUNINN_FILM_ONLY=raven PTLMuninn --film <folder>` draws every moment as a
  60 fps film, from made-up screens on the stage's own clock
  (`RavenFilms.swift`). Nothing is read, copied or ejected.
  `MUNINN_FILM_SIZE=small` draws the smallest window.
