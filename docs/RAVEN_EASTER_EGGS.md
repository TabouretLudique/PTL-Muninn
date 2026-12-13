# The raven's easter eggs

Small moments of personality that the app never explains to the person using
it: no setting, no sentence, no sound, no analytics, nothing sent anywhere.
With Reduce Motion on, none of them plays. None of them changes what a screen
says, and none of them can delay copying, detection, eject or the interface.

The raven's main moments (reading, copying, landing, eject, inbox) are in
[RAVEN_ANIMATIONS.md](RAVEN_ANIMATIONS.md).

## Huginn and Muninn

Huginn ("thought") is Muninn's companion, the same raven drawn in a paler
honey gold.

**When.** At the end of a copy that leaves the card fully protected: the
engine reports a new import that just ran, a checked copy on the working drive
and one on the backup drive (two different drives), "Safe to format", and no
file that failed or still waits (`DuetCheck.eligible`). Photos you chose not to
keep do not stop him: the engine's own "Safe to format" already accounts for
them.

**How often.** The first time it is eligible on this Mac, then about one time
in twelve (8 %), never two eligible copies in a row, never twice within an
hour. The Mac remembers three things in its own preferences
(`raven.huginn.first`, `raven.huginn.last`, `raven.huginn.previous`,
`DuetLedger`). If he could not be shown (no room above the card, no backup
drive on screen, the window hidden, Reduce Motion), he is not counted as
having come, and the first time stays to come.

**What happens** (3.5 s, `PairFlight`). Muninn leaves the copy's bar while
Huginn rises out of the backup drive's picture. They fly a figure of eight
over the card, a quarter turn apart, so they cross the middle one after the
other, the nearer one larger, with faint trails. Then Muninn lands on the card
facing right and Huginn on his drive facing left. They look at each other,
tilt their heads, blink one after the other, and a faint ring goes once round
each drive. Both stay for the visit. If the card is ejected later, Huginn sinks
back into his drive while Muninn flies home to the rune.

## The golden feather

**When.** One takeoff in twenty (5 %) from a perch: going home on an eject,
flying to a card being read, the flight round the picture from its edge. Never
on a failure, never on a refresh, one feather at most.

**What happens** (2.3 to 2.9 s, `FeatherFall`). A small amber feather, drawn
by hand, 8 to 14 points long, comes loose as the raven pushes off, and falls:
gravity, air drag, a sway from side to side and a slow turn, each feather a
little different but always the same for the same seed. It fades before it
reaches anything.

## The curious raven

**When.** A raven standing at rest (on the waiting card, the new card, the
card with nothing new, the done screen's card, the inbox) and the pointer
within 90 points of its head, over the window only.

**What happens.** It turns its head toward the pointer. Toward the way its
body faces it turns its head fully in profile; the other way it looks at you
with its eyes toward the pointer and a slight cock of the head. It stays where
it stands on its perch. Now and then
it tilts its head once. When the pointer goes, the head comes back. Pictures
are drawn only while the head turns: about a second after the pointer stops,
the window is still again.

## The hopping raven

**When.** A click on the raven standing at rest, on any of his perches but
while Huginn stands with him. Only the raven's own body and head take the
click; around it the window works as before, and no button is ever covered.

**What happens.**

- **One click**: surprise, a crouch, a push off with both feet, a small hop
  sideways along the top edge, away from the pointer, facing the way he goes;
  a dip on landing, then he settles and looks at you. 4 to 12 points, a
  third of a second in the air, a little different each time; less on the
  narrow inbox tile.
- **Clicks again** (within 3.5 s): each hop a little farther, the same way,
  until the edge. His real place is kept; he never jumps back.
- **At the edge**: he looks down over it, pauses a moment, crouches and takes
  off: a small loop round the picture, down and outward, never above the words
  over it, and he lands on the other side, folds his wings and looks back at
  you (`EdgeFlight`, about 3.6 s). The golden feather may come loose then.
- **Later**: 25 to 40 s after his last hop, he hops quietly back toward the
  middle of his perch.

A click while he is in the air does nothing; clicks work again once he has
landed. A sleeping raven clicked simply wakes. A new screen or another picture
to stand on puts him back in his own place.

## The approving nod

**When.** "Hide for now" on a project while other work still waits.

**What happens** (0.75 s). He looks down toward the list, nods once, maybe
blinks, and rests. Two hides at once give one nod; Undo brings nothing.

## The sleeping raven

**When.** On the waiting screen ("Put a card in"), after 60 to 90 seconds with
nothing happening (no pointer, no click, no screen change); on the inbox, after
100 to 160 seconds. His own glances do not count as something happening. One
wake-up timer, set once; nothing ticks while it waits.

**What happens** (3.9 s, then still). It looks round, blinks, fluffs its
feathers, tucks its head and sleeps, a still picture. When a card goes in it
wakes, stretches and flies to the card being read (2.05 s in all). A click
wakes it where it is. Reading the card never waits for it: the card is read at
once, and the raven only joins its flight round the card.

## The impatient raven

**When.** On the new card's screen, left alone 25 to 45 seconds, then 40 to 70
seconds between glances, three glances at most per visit. On a card with
nothing new, the first look comes 1.2 to 2.4 s after he lands: he knows that
card. On the inbox, 20 to 40 seconds, then 45 to 90 seconds apart.

**What happens** (1.1 to 1.7 s). On a card: he looks down at it, tilts his
head, blinks and looks back at you; on a card he knows, a longer look, a slow
tilt. On the inbox: a look down into it while photos or clips wait, toward the
list while only projects wait, a tilt and a blink when nothing waits.

## The hidden logo

**When.** A click on the raven of the logo in the header (on its card only, not
on the PTL badge or the wordmark). Not while another moment plays, and not
while a card is read, copied or compared.

**What happens.**

- **He rests in the logo after an eject**: the click calls him out at once;
  he flies to the screen's perch and does not come out a second time.
- **He stands on a perch elsewhere**: no second raven. He turns his head
  toward the logo a moment and back (1.25 s).
- **No raven on the screen** (settings, a question): the rune opens its wings,
  beats them twice and lifts a little out of its card, then settles back into
  the exact logo, and the card glows once (1.15 s, `LogoPlay`).

## Priorities

A card, an eject, a flight or a celebration always wins over play, and play
wins over the idle moments: a click during a flight does nothing, a new screen
ends whatever was playing, and a glance due during a hop simply waits for the
next quiet moment. Nothing is kept for later.

## Previews

`MUNINN_FILM_ONLY=raven PTLMuninn --film <folder>` draws each of these moments
as a film from made-up screens, with the chances set to one and the dice
fixed, so the same film comes out every time. That is the only way they are
forced: in the app they come only by the rules above.
