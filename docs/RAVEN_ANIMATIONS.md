# The raven's animations

Muninn is the raven of the logo. Across the app he is one character seen three
ways: **the rune** (the exact logo, at rest in the header), **the flight**
(seen from above, on the copy's bar and round the card being read), and **the
guardian** (seen from the side, perched on a card, a drive or the inbox). He is
calm and careful, curious, protective, now and then a little playful. Every
picture of him is drawn from the logo's own outline (`RavenRig`), in the logo's
amber; Huginn, his companion, is the same drawing in a paler honey gold.

The playful moments that are not part of the import are described in
[RAVEN_EASTER_EGGS.md](RAVEN_EASTER_EGGS.md).

## Where each moment plays

| Moment | When | Length | Where in the code |
|---|---|---|---|
| Welcome | the welcome screen | 10 s, looped | `WelcomeRaven.swift` |
| Reading flight | a card goes in while the raven waits on the gray card | 1.3 s (2.05 s if it slept) | `ReadingFlight` |
| Round the card | the card or the working drive is read | loops, 3.4 s a turn | `RavenOrbit`, `OrbitPath` |
| Copying | the copy's bar | as long as the copy | `RavenBar`, `BarFlight` |
| Landing | a copy ends: from the bar to the done screen's card | 2.15 to 2.45 s | `RavenLanding` |
| Huginn and Muninn | a copy ends with two checked copies (see the easter eggs) | 3.5 s | `PairFlight` |
| Home to the rune | the card was ejected, and macOS said so | 1.6 s flight, then 0.55 s of light | `HomeFlight`, `SealGlow` |
| Inbox guardian | your own "Clear the rest" or a project marked done leaves nothing to sort | 2.1 s | `GuardianFlight` |
| Perched | the gray card while waiting, the new card's picture, the done screen's card | still | `Perches` |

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
- **A new card at once**: the new screen wins; the flight stops where it is.
- **Another screen, a resize, a closed or hidden window**: the flight stops.
  Nothing waits to play later.
- **Huginn was standing on the backup drive**: he sinks into his drive while
  Muninn flies home.
- **The words of the screen never change.** The flight says nothing about
  copies, checks or formatting.

## The inbox guardian (Phase 5)

When your own action ends with "All caught up" (Clear the rest, Hide for now,
or a project marked done that leaves nothing to sort), the raven flies in
from the right, makes one small circle over the inbox's tile, lands on its top
edge, folds its wings, looks at you, tilts its head and blinks (2.1 s). It then
stays there for the visit.

It does not play on launch, on returning to a cleared inbox, on a refresh, while
drives are watched, on a change of language or a resize. If the card is
ejected to a cleared inbox, the flight home to the rune wins.

## The director

One object decides which moment plays: `RavenStage` (`RavenStage.swift`). The
moments themselves are in `RavenActs.swift`, each a pure function of time, so a
film can draw any moment exactly.

- **One moment at a time.** A flight or a celebration (rank 2) cancels play
  (rank 1: a click on the raven or the logo); play never interrupts a flight.
  Nothing is queued for later. One Muninn at a time, except while Huginn and
  Muninn fly together.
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

- `PTLMuninn --raven-check` checks the rules without a window: every flight
  starts where the raven stood and ends exactly at its place (the home flight
  on the exact rune), no jump between two pictures, the priorities, Huginn's
  rules, the feather, Reduce Motion.
- `PTLMuninn --raven-trial` opens a real window and measures how often the
  raven is drawn and how much of the processor the window takes, at rest and
  while a moment plays. On 2026-12-12: at rest (waiting, on the done card,
  after the flight home) no picture is drawn and the window takes 0.01 % of
  one processor; the flight home draws 125 pictures in 2.2 s, 16.7 ms apart;
  the pointer left still near the raven stops the drawing within a second; a
  hidden window draws nothing.
- `MUNINN_FILM_ONLY=raven PTLMuninn --film <folder>` draws every moment as a
  60 fps film, from made-up screens on the stage's own clock
  (`RavenFilms.swift`). Nothing is read, copied or ejected.
  `MUNINN_FILM_SIZE=small` draws the smallest window.
