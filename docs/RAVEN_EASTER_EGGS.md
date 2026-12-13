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
flying to a card being read, the shy raven's loop. Never on a failure, never on
a refresh, one feather at most.

**What happens** (2.3 to 2.9 s, `FeatherFall`). A small amber feather, drawn
by hand, 8 to 14 points long, comes loose as the raven pushes off, and falls:
gravity, air drag, a sway from side to side and a slow turn, each feather a
little different but always the same for the same seed. It fades before it
reaches anything.

## The curious raven

**When.** A raven standing at rest (on the waiting card, the new card, the
done screen's card, the inbox) and the pointer within 90 points of its head,
over the window only.

**What happens.** It turns its head toward the pointer. To the left it turns
its head fully in profile; to the right (its body faces left) it looks at you
with its eyes toward the pointer and a slight cock of the head. Now and then
it tilts its head once. When the pointer goes, the head comes back. Pictures
are drawn only while the head turns: about a second after the pointer stops,
the window is still again.

## The shy raven

**When.** A click on the raven standing at rest. Only the raven's own body and
head take the click; around it the window works as before.

**What happens.** The first click: surprise, a crouch and a hop of 6 to 12
points, then a look at you (1.15 s). A second click within 2.6 s: it takes
off, drops a little off its perch, flies once round a small, flat circle down
in front of its picture and back (never higher than it stood, so the words
above stay clear), lands in the same place and tilts its head at you
(`ShyFlight`). A sleeping raven clicked
simply wakes.

## The sleeping raven

**When.** On the waiting screen ("Put a card in"), after 60 to 90 seconds with
nothing happening (no pointer, no click, no screen change). One wake-up timer,
set once; nothing ticks while it waits.

**What happens** (3.9 s, then still). It looks round, blinks, fluffs its
feathers, tucks its head and sleeps, a still picture. When a card goes in it
wakes, stretches and flies to the card being read (2.05 s in all). Reading the
card never waits for it: the card is read at once, and the raven only joins
its flight round the card.

## The impatient raven

**When.** On the new card's screen, left alone 25 to 45 seconds, then 40 to 70
seconds between glances, three glances at most per visit.

**What happens** (1.4 s). It looks down at the card, tilts its head, blinks and
looks back at you.

## The hidden logo

**When.** A click on the raven of the logo in the header (on its card only, not
on the PTL badge or the wordmark). Not while another moment plays.

**What happens** (1.15 s, `LogoPlay`). The rune opens its wings, beats them
twice and lifts a little out of its card, then settles back into the exact
logo, and the card glows once.

## Priorities

A flight or a celebration always wins over play: a click during a flight does
nothing, and a new screen ends whatever was playing. Nothing is kept for later.

## Previews

`MUNINN_FILM_ONLY=raven PTLMuninn --film <folder>` draws each of these moments
as a film from made-up screens, with the chances set to one and the dice
fixed, so the same film comes out every time. That is the only way they are
forced: in the app they come only by the rules above.
