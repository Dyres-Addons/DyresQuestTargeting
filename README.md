# Dyre's Quest Targeting

Shows your Focused Quest and keeps a "hit list" and a target button aimed at
what you're trying to accomplish.

Dyre's Quest Targeting (DQT), for World of Warcraft: Forever, keeps its
**target button** up to date with the mobs and NPCs your focused quest needs.
Press the button, or its key, to find, target, and mark the nearest one (see
[The target button](#the-target-button)). Type `/dqt` for the settings (see [Settings](#settings)).
Everything is saved per character. Works best with **Questie** and **TomTom**;
both are optional. It can also follow the current step of **Zygor Guides
Viewer**, **RestedXP**, **OpenXP**, **QuestTrail**, or **Polestar**.

It began as the one part of RestedXP's guides the author still wanted, built
from Forever's own quest journal instead of a guide.

## What the target button targets

- **Your focused quest:** focus a quest in the game's quest log or on the map
  (the map and minimap then point the way), or with Questie's tracker
  (right-click, Focus Quest or Focus Objective; Questie hides the game's
  tracker by default). Whichever you set last counts; at login, Questie's
  (or Zygor's step, see below).
  A Questie objective focus targets only that objective. "Follow Questie's
  tracker focus" in the settings turns Questie's focus off. When the focused
  quest changes, chat says so: "Focused quest changed via Questie (Assessing
  the Threat), targeting updated to Redridge Poacher." Only the focused
  quest counts, not every tracked one.
- **Zygor's guide step** (with Zygor Guides Viewer): the mobs
  and NPCs of the step Zygor shows, for every quest of the step, and of the
  sticky steps shown with it. A new step counts as a focus change, so the
  focus you change last wins: Zygor's step, Questie's, or the game's. At
  login, Zygor's step wins when it names a mob or NPC. A travel or text step
  leaves your quest focus in charge. The header says "(Zygor)". See
  [With Zygor](#with-zygor).
- **RestedXP's guide step** (with RestedXP): the same, for the
  names on its current and sticky steps. See [With RestedXP](#with-restedxp).
- **OpenXP's guide step** (with OpenXP): the same as RestedXP's.
  See [With OpenXP](#with-openxp).
- **Kill objectives** it still needs. With **Smart targeting mode** (on by
  default) and QuestieDB, rare and named mobs come first, then the mobs that
  drop the quest's items (highest drop rate first), then the mobs to kill.
  On a guide step, rare and named mobs come first and the rest keep the
  guide's order. Off, the quest's own order: the first objective first. Drag a
  target in the Target Box to set your own order for a quest, also a name
  the button had no room for.
- With **QuestieDB** installed (its own CurseForge project; the CurseForge
  app installs it with DQT), also the mobs that **drop the quest's items** (with Questie, the six
  best by Questie's drop rates, the best one wanted most; `/dqt list` shows each
  rate),
  every mob a shared kill objective counts, and, once the quest is done, the
  **NPC you turn it in to**. Without it, only kill objectives are targeted:
  the client names no mobs for quest items.
- **Your hit list**: names you add, for any mob, quest or not. They win over
  the quest's:
  - `/dqt add Goretusk` finds anything whose name contains it (`/tar`), such
    as Great Goretusk.
  - `/dqt add_exact Great Goretusk` finds only that name (`/targetexact`).
  - With nothing typed, both add your target, which can be a dead one: target
    the corpse and the button finds the next.
  - `/dqt remove [name]` and `/dqt reset` take them away; the quest's names stay.
  - `/dqt` reads macro conditions in brackets, so a macro of your own,
    `/dqt [mod:shift] remove; add`, adds your target on a click and removes
    it on Shift-click.
- Finished objectives drop out by themselves as the quest log updates, and
  chat says so: "Redridge Mongrel removed: Quest Assessing the Threat
  objective completed. Use /dqt add if you want to keep targeting them." In
  combat the button cannot change, so it catches up when combat ends.

Quest names always use the exact name. The button runs only its first 256
letters (measured in the game), so it holds about 3 names, the same as a
macro; `/dqt list` says which names did not fit.

## What it does with what it finds

The button clears your target and looks for each name. On a live mob or NPC it
found, it then does the two things below. If it found only a corpse, it does
neither, and goes back to the target you had before.

- **Marks it:** a skull on a mob, a green triangle on an NPC (anything you
  cannot attack). A second press leaves the mark. Both markers can be changed,
  and "Mark targets" turns marking off. In a raid, only leaders
  and assistants can mark.
- **Pings it** (on by default): with "Ping targets", right under the
  markers, your group sees a ping on what the button found: an attack ping
  on a mob, an "on my way" ping on an NPC. WoW: Forever
  only; Classic Era has no pings, so the setting is greyed out there. It takes
  room on the button, so each press looks for one or two names less.
- **On a mob, also** (off by default): start attacking, or cast a spell you
  pick from your spellbook, such as Moonfire (Rank 1) to tag a mob. The list
  holds only harmful spells that cast in 1 second or less, rank by rank.
  Never on an NPC. The button casts it with `/use [harm,nodead] Name(Rank N)`
  (`/use` casts the spell like `/cast`, and is one letter shorter).
- **Keep my target in combat** (on by default): in a fight, if you already have
  a living enemy targeted, a press does nothing, so you keep it: no new target,
  no mark, no ping, no attack or spell. Out of combat, with no target, or once
  your target is dead, the button works as usual. It takes a little room on the
  button too, so each press can look for one name fewer.

## Talking to NPCs and clicking quest objects

The game does not let the button interact, and `/targetexact` cannot find objects. Use the
game's own Interact key: **Options → Controls → Enable Interact Key**, then
bind it. It talks to the NPC, loots the corpse, or clicks the quest object in
front of you.

## Commands

| Command | What it does |
| --- | --- |
| `/dqt` | Opens the settings (out of combat) |
| `/dqt list` | Lists what the target button targets, most wanted first, and why: quest objective, item drop with its drop rate, turn-in, NPC to talk to, or your hit list |
| `/dqt add [name]` | Adds a name; anything containing it matches |
| `/dqt add_exact [name]` | Adds a name; only that exact name matches |
| `/dqt remove [name]` | Takes one name off your hit list |
| `/dqt reset` | Clears your hit list (the box stays where it is; `/dqt reset_box` moves it back) |
| `/dqt on`, `/dqt off` | Turns targeting on or off; off leaves the button as it is |
| `/dqt resync` | Goes back to your active guide's current step (see "Active guide") |
| `/dqt unlock`, `/dqt lock` | Unlocks or locks frames to move the target button and the Target Box, as `/dyre unlock` and `/dyre lock` do for every Dyre's AddOn |
| `/dqt reset_box` | Puts the Target Box back in its first place, with the target button beside it |
| `/dqt options` | Opens the settings, as `/dqt` does |
| `/dqt debug` | Prints the raw quest objectives, QuestieDB's answers, and the guides' steps |

`/questtargeting` works the same, in case another AddOn uses `/dqt`.

Key bindings: under **Key Bindings** on DQT's settings page (last, after
the target button), or under Options > Key Bindings > Dyre's AddOns, bind
"Press the target button", "Add target to the hit list", "Add target to the
hit list (exact name)", "Remove target from the hit list", "Clear the hit list",
and "Re-sync with your active guide". The first presses the target button (see
"The target button"). The others do what `/dqt add`, `/dqt add_exact`,
`/dqt remove`, `/dqt reset`, or `/dqt resync` does with no name typed, also in
combat (the button then updates after combat).

## The target button

The target button is how DQT targets: it clears your target, looks for each
name, and marks what it finds. The game runs only the first 256 letters of its
text, so one press looks for about 3 names (2 to 4). So DQT splits your list
into sets, in your order, each with the marking, the "On a mob, also" line, and
the go-back line: the first set holds your most wanted names. Each press tries
the next set; after a press finds a mob you did not have targeted, the next
press starts over at the first set. Keep pressing and it works through the
whole list. Each fight starts again at the first set.

**It lights up when a mob you want is close.** When a mob on your list has a
nameplate showing, or your mouse is over it, the button glows, and (out of
combat) the next press goes for that mob first, then the rest of your list. In
combat it still glows, but the button cannot change then, so a press may try
other names first; after the fight, that mob comes first again. Nameplates follow your own game settings: with enemy nameplates off
(V), only your mouse finds mobs. Turn-in NPCs need friendly nameplates on. In
dungeons the game hides nameplate data from AddOns, so there the button only
works through the sets. The Target Box and `/dqt list` always show your list in
your order.

It picks a live mob over a corpse. It looks for your
most wanted name first, and each name after it only while you have no target
or your target is dead. So it stops at the first live mob it finds, and a
corpse higher on the list no longer hides a live mob further down. It still
cannot skip a corpse that is nearer than a live mob of the same name: the game
picks the nearest one.

- Right-click it to add your target to the hit list (as `/dqt add`), and
  Shift-right-click it to remove your target (as `/dqt remove`). Both work in
  combat. A key with Shift, Ctrl, or Alt still targets.
- Press it with a key: set the key under **Key Bindings** on DQT's settings
  page, or under Options > Key Bindings > Dyre's AddOns ("Press the target
  button"). The button shows the key, and so does its tooltip.
- Or click it. It is its own frame: move it with `/dqt unlock`, apart from the
  Target Box. **Target button size** and **Target button opacity** are at the
  top of the settings page; the gold ticks mark their defaults, 100% and 80%.
  At any opacity, even 0%, the button shows at least 80% while your mouse is
  over it, and fully while frames are unlocked, so you never click it unseen.
  With **Fade in combat** (on by default), right under the opacity, the button
  and the Target Box fade to 20% while you're in a fight. Put your mouse over either one
  to see it again; the button also shows at 80% while it glows.
- A controller presses it through its key binding, so you don't need an
  action bar slot. You can't put it on an action bar, and a macro cannot click
  it (`/click` does not press AddOn buttons).
- It changes only out of combat; anything that changes in combat is written
  when combat ends.
- Without Dyre's Toolkit, the button stays hidden, but its key still presses
  it.

With a very long list, names past the tenth set show in the Target Box, greyed,
under **Not targeted (no room)**. `/dqt list` uses the same title.

**Target with: the button, a macro, or both.** The first setting on the page
picks how DQT targets. **Button** is the default. **Macro** keeps a character
macro, "! Target (DQT)", that you put on an action bar from the Macros window
(`/macro`); **Both** keeps the button and the macro. A macro holds 255 letters,
so it fits about 3 names (2 to 4, with real quest names and the default
markers): the button's first set, without the sets after it or the glow. With
**Both**, the Target Box shows what the macro misses under **Not in the
macro**. The macro looks for the same names in the same order, most wanted first, live mobs
first. With only the macro, the button hides, its size, opacity, and key rows
grey out, and the Target Box and `/dqt list` show what fits in the macro. The
other key bindings keep working. Switching back to the button deletes the
macro, by its exact name. Like the button, the macro changes only out of combat.

The macro was gone in 1.9.0. At your first login on 1.9.0 or later, DQT deleted
its own old macro once and said so in chat; a macro you make by picking Macro
afterwards is never deleted that way. Everyone starts on the button, even if
you used the macro before 1.9.0.

## The Target Box

A rounded box with a thin gold edge (on by default) shows what the target
button does. Its header names your
focused quest and how it is focused, "(Questie)", "(Zygor)", "(RestedXP)",
"(OpenXP)", "(QuestTrail)", "(Polestar)", or "(Focus)"; under it is the objective you focused in Questie, or the guide's step. Then the names the button looks for,
most wanted first, with each quest item and, in its own column, the drop
rate ("-" when Questie has no rate), the names the button has no room for, and
your hit list. Hover over a cut-off row ("...") to read all of
it.

Each hit list name has a red X to remove it; drag a name up or down to
change its priority (the top one is the most wanted). Drag a target the same
way to set your own order for the focused quest; it wins over Smart targeting
mode, and DQT forgets it when the quest leaves your log. The "Hit list" bar is the hit
list's title: its names show under it. It always shows, also when the box
is folded: the plus on the left adds your
target (Shift-click for the exact name; with no target, a small box opens to
type a mob's name), the red X on the right clears the hit
list, and the middle shows how many names it has. They
work in combat too:
the box changes at once and the button updates when combat ends. Click a title
to fold or open its part: the quest's name in the header, a section title,
or "Hit list" in its bar. The plus or minus at the header's right end folds
or opens everything. Two settings decide how the box starts at login:
"Start the quest targets folded" (off by default) and "Start the hit list
folded" (on by default). The box lets clicks through to the
world, except on its icons, header, section titles, and hit list names. With no
focused quest it still shows, with a line on how to focus one, so you can
always change your hit list from it.

Ctrl-drag the header to move the box without unlocking (out of combat;
it drops where you let go, with no snapping). Or move it with
`/dqt unlock` (or `/dyre unlock`), then `/dqt lock`;
`/dqt reset_box` puts it back. "Style" picks brown and gold (the default) or black and
gold. The box grows and shrinks with what it shows, up to Max height in
DQT's settings; Width sets its width and Text size only the text: a taller
maximum shows more rows, bigger text fewer. A long list is cut, and its last row says how many more
(`/dqt list` shows all). Opacity, and "Show the Target Box" turns it
off.

## Settings

`/dqt` opens the settings: Options > AddOns > Dyre's AddOns > Quest
Targeting, beside your other Dyre's AddOns; the toolkit's minimap menu opens
them too. The settings for other AddOns (Questie, Zygor, RestedXP, OpenXP,
QuestTrail, Polestar, TomTom) are together
under "Integrations". DQT needs **Dyre's Toolkit** 2.0 or later (the CurseForge app
installs it with DQT). With an older toolkit, its settings are under Options >
AddOns > Dyre's Quest Targeting, there is no box, the target button stays
hidden (its key still presses it), and chat says once at login to update the
toolkit from CurseForge.

DQT's settings are part of your **Dyre's Toolkit profile** (Dyre's Toolkit
2.10.0 or newer): on the toolkit's settings page, copy them from another
character or from the defaults, or export them as one line of text and import it
on another character. That also moves the Target Box's place, size, and
style. It applies at once, with no reload, and only out of combat. Your hit list
and your "On a mob, also" spell stay with each character: the hit list is your
quests' mobs, and the spell comes from that character's spellbook.

**Target nearby quest mobs** (off by default, needs Questie): the target
button also looks for mobs from every other quest in your log when one of their
spawn points is within 90 yards. They come after your focused quest's mobs and
your hit list, and the Target Box lists them under "Nearby, from your other
quests". DQT checks again when you stop moving after 20 yards or more, when you
change zones, and when a quest changes, never in combat.

**Show nameplates farther away** (off by default): nameplates show out to 80
yards instead of the game's usual 41 or 45, so the target button spots quest
mobs from farther away. With Dyre's Toolkit 2.28.0 or later it's the toolkit's
switch, the same on every Dyre's AddOn's page. Off puts your old distance back.

**Say targeting changes in chat** (on by default): chat says when the focused
quest changes and when a finished objective's mob leaves the target button. Turn it off
to hide those lines. Errors, problems, and replies to your own commands still show.

## Without Questie

Questie is optional. Without it, the settings that need Questie are greyed
out; they keep their values and work again once the AddOn is installed and on.
"Point TomTom at the focused quest" needs TomTom, and Questie, Zygor, or
RestedXP. Without Questie, it uses only a guide step's location.

- **Neither Questie nor QuestieDB:** the target button follows the game's focus (quest
  log and map) and targets kill objectives only; `/dqt list` says QuestieDB is not
  loaded. Your hit list works as always.
- **QuestieDB without Questie** (QuestieDB is its own AddOn): quest-item
  droppers and turn-in NPCs work too, with the game's focus.
- **Questie on:** its tracker focus counts as well, unless you turn "Follow
  Questie's tracker focus" off. Two more settings, off until you turn them on:
  - **Keep Questie's and the game's focus in sync:** focus a quest in
    Questie's tracker and the game's quest log and map focus it too, and the
    other way round. A Questie objective focus gives the game its quest.
    Unfocusing in Questie clears the game's focus.
  - **Point TomTom at the focused quest** (needs TomTom): points the TomTom
    arrow at the nearest of the quest mobs the button looks for, or at the
    turn-in once the quest is done. It moves each time the focused quest or
    objective changes, an objective is done, or the quest is ready to turn
    in. It never moves at login, so a waypoint of your own stays. On a Zygor
    or RestedXP step, see those sections.

  They use Questie's own code, not a public API, so a Questie update can stop
  them; the target button keeps working.

## With Zygor

**Zygor Guides Viewer** is a separate product (its full guides are paid); DQT
does not install it. A Zygor step often covers several quests in one area, and
Zygor's Action Bar gives one button per name. DQT puts the whole step behind
one button. With Zygor installed, "Follow Zygor's current step" (under
"Integrations") is on by default; without Zygor it is greyed
out. DQT reads the step Zygor shows and the sticky steps shown with it (the
sticky steps' names are the most wanted), and
targets the mobs to kill (also "from" mobs that drop an item) and the NPCs to
talk to, for every quest of the step: Zygor itself focuses only the step's
first quest. Done goals drop out. The guide's first goal is wanted most. A name
that Zygor makes plural ("Kobold Vermins") is QuestieDB's name for that NPC,
or left out without QuestieDB.

"Point TomTom at the focused quest" follows the step too. When the step has a
location, the arrow goes to the goal Zygor's arrow points at, also on a travel
step that names no one, and it moves when Zygor moves to its next waypoint.
TomTom shows that goal, not Zygor's travel route to it, so on a long trip
Zygor's arrow can point at a flight master first. With no location (and Questie),
the arrow goes to the nearest of the step's mobs and NPCs, or, when Questie has no
spawns for them, the step's quest. It does not move for the step Zygor restores
at login.

It reads Zygor's own data, not a
public API, so a Zygor update can stop it; DQT then follows your quest focus,
and the target button keeps working.

## With RestedXP

With **RestedXP** installed, "Follow RestedXP's current step" (under
"Integrations") is on by default; without it, it is greyed out.
RestedXP has its own targeting macro and arrow, and DQT leaves them alone. Its
macro also uses exact names and marks what it finds. DQT's target button adds
your hit list, your own markers, and the opener, and the box shows it all. It targets the mobs and NPCs on the current step and the
sticky steps, the sticky steps' first. A name whose objective is done drops out. A new step counts as a
focus change, so the focus you change last wins; RestedXP setting the game's
focus to a quest of its own steps does not count. At login, its step wins when
it names someone (Zygor's first, if you run both). A step that names no one
leaves your quest focus in charge.

"Point TomTom at the focused quest" follows the step too. When the step has a
location, the arrow goes where RestedXP's own arrow goes, sticky steps first, as
RestedXP does, also on a step that names no one, and it moves when you reach a
waypoint. A step with several waypoints uses RestedXP's next one. While you are
dead, RestedXP's arrow points at your corpse, and TomTom's stays on the step.
With no location (and Questie), the arrow goes to the nearest of the step's mobs and
NPCs: DQT looks each name up in the step's quests in QuestieDB (English names
only). With no match, it goes to the step's quest; on a step with no quest, the
waypoint stays. It does not move for the step RestedXP restores at login.

It reads RestedXP's own data, not a
public API, so a RestedXP update can stop it; DQT then follows your quest focus,
and the target button keeps working.

## With OpenXP

**Only OpenXP 1.x.** OpenXP 2.0 is a new AddOn: it keeps its data private and
has no public API, so DQT cannot read its steps, and "Follow OpenXP's current
step" stays greyed out. DQT then follows your focused quest (the game's quest
log, or Questie's tracker) instead, and your hit list works as always. Support
for OpenXP 2.0 and later needs a public way to read its current step, which only OpenXP's authors can add.

**OpenXP** 1.x is a free leveling guide made from RestedXP's. It keeps RestedXP's
step engine, so DQT reads it the same way: with OpenXP 1.x installed, "Follow
OpenXP's current step" (under "Integrations") is on by default;
without OpenXP it is greyed out. Everything under [With RestedXP](#with-restedxp)
applies, with "(OpenXP)" in the box header, `/dqt list`, and chat. OpenXP's own
quest target buttons are left alone.

With RestedXP and OpenXP both loaded, each is its own guide: the newest step of
either wins, unless you choose one under [Active guide](#active-guide). At login,
RestedXP's step comes first.

It reads OpenXP's own data, not a public
API, so an OpenXP update can stop it; DQT then follows your quest focus, and the
target button keeps working.

## With QuestTrail

With **QuestTrail** installed, "Follow QuestTrail's current step" (under
"Integrations") is on by default; without it, it is greyed out.
QuestTrail's compass points at the next step of its plan, and DQT targets that
step: on an objective step, that objective's mobs (or every open objective's);
on a turn-in step, the turn-in NPC; on a step to take a quest, the NPC who gives
it (with QuestieDB), or the mobs that drop the item that starts it. It also
targets QuestTrail's "on the way" objectives (`/qtr ontheway`), the camps its
route walks through, so you can kill them in passing; the step's own names come
first. A new step counts as a focus change, so the focus you change last wins;
QuestTrail setting the game's focus to its step's quest does not count, and is
not copied to Questie. Without this setting, DQT follows that game focus, so you
get the step's quest, but not its objective, its quest giver, or "on the way".

"Point TomTom at the focused quest" follows the step too: the TomTom arrow goes
where QuestTrail's compass goes. QuestTrail follows every new TomTom waypoint as
its own map pin, and its plan waits while it does, so with QuestTrail loaded
every waypoint DQT sets is marked so QuestTrail leaves it alone. It does not move
for the plan QuestTrail restores at login.

It reads QuestTrail's own data, not a
public API, so a QuestTrail update can stop it; DQT then follows your quest
focus, and the target button keeps working.

## With Polestar

With **Polestar** installed, "Follow Polestar's current step (Experimental)" (under
"Integrations") is on by default; without it, it is greyed out. DQT targets the
mobs of the step Polestar shows: its kill goals, the mobs that drop what it
collects, and, for a quest objective, that objective's mobs (with QuestieDB). The
goal Polestar's arrow points at comes first. A step with no mob to fight targets
its NPCs instead: who gives the quest, and who takes it in. Then come the mobs
of Polestar's "While you're here" lines (to kill or to collect), after the step's own; turn that feature
off in Polestar and they go too. A new step counts as a focus change, so the
focus you change last wins.

While Polestar's step leads, "Point TomTom at the focused quest" does nothing:
Polestar already puts its own target on TomTom, and two arrows would fight.
Polestar's own target button, step key, and markers are left alone.

Polestar shares its step changes publicly, but the step's goals are its own
data, so a Polestar update can stop this part. DQT then says so once at login,
follows your quest focus, and the target button keeps working.

## Active guide

By default, the focus that changed last drives the target button: Questie's tracker, the
game's quest log or map, or a guide's new step. Recent Questie versions, with
their "Follow Blizzard Super Tracking" option on, focus a quest when you accept
it (the game focuses it when nothing else is), and that took the button away from
your guide's step. "Active guide" (under "Integrations") picks one
instead:

- **Most Recent Focus** (the default): as above.
- **Questie**: your quest focus only; guide steps are ignored.
- **Zygor**, **RestedXP**, **OpenXP**, **QuestTrail**, or **Polestar**: that guide's current step drives the
  button, and each new step also focuses its quest in Questie's tracker. A quest
  you focus yourself, in Questie's tracker or the game's quest log, wins until the
  guide's next step. The focus Questie and the game set by themselves when you
  accept a quest is ignored, and the guide's quest goes back to Questie's tracker.

The list shows only the AddOns you have installed and follow. With a guide
chosen, the box's header has a re-sync button (the round arrow), and `/dqt resync`
and a key binding do the same: back to the guide's current step, and its quest in
Questie's tracker. It uses the guides' and Questie's own code, not a public
API.

## How it works, and its limits

- The target button is rewritten only out of combat and only when it
  changes; anything that changes in combat is written when combat ends.
- `/dqt on` and `/dqt off` turn targeting on or off; the settings page has no
  switch for it. While it is off, chat says at login that `/dqt on` turns it
  back on.
- Without QuestieDB, a kill objective's name comes from its text in the
  client's language ("Dire Condor slain: 0/8"). QuestieDB has its names in the
  client's language too. RestedXP's guide names are in English unless RestedXP
  has a translation, so on other clients some of them target no one.
- Another AddOn that sets the game's focus keeps taking over the focus: disable
  it. That includes RestedXP's guides (even with the window hidden) when
  "Follow RestedXP's current step" is off.
- `/tar` and `/targetexact` pick the nearest match, so same-named mobs (and,
  for `/tar`, players whose names contain it) can be picked.

## Compatibility

Built for World of Warcraft: Forever 1.60.1 (build 70450, Interface 16001)
and played on that build. DQT checks the APIs it needs at login and stays off, saying why,
if one is missing. TESTING.md lists the in-client checks.

Also for WoW Classic Era 1.15.9 (Interface 11509, in the TOC). Anniversary is
not in the TOC, so tick "Load out of date AddOns" there. Those clients have no
quest focus of their own, so DQT follows Questie's tracker focus there.
Without Questie, quest targeting is off, but the target button and the box still keep
your hit list, and chat says so at login.

## Support

Dyre's AddOns are free. If you enjoy them, you can support them on Ko-fi: https://ko-fi.com/dyre_janelle

## License

MIT. See LICENSE.
