# Testing

## Method

1. **Pinned source review.** Client behavior is read from Blizzard's FrameXML
   and generated API documentation at Gethe/wow-ui-source commit
   `943764493e6b16d63ded3ab304150d1f05e58b57` (`1.60.1.70338`); the client
   is tested on build 70450, Interface 16001 as before. Source
   establishes declared APIs, templates, and code paths, not operational behavior.
2. **Automated mock tests.** `tests/run.lua` exercises commands, saved
   settings, the names built from a focused quest (with and without a mock
   QuestieDB), the target button's text and its letter limit, the one-time
   delete of the old macros, combat deferral, the spellbook opener list, and
   the settings page, against a minimal mock of the client. Mocks model secret
   values as values that raise errors on comparison, concatenation, indexing,
   or printing. Deleting a macro, or changing a protected frame such as the
   target button, in combat raises an error, as the client refuses it.
3. **In-client checks.** The checklist below covers everything mocks cannot.

```sh
lua5.1 tests/run.lua
luac5.1 -p Commands.lua Core.lua Quest.lua Macro.lua Box.lua Options.lua tests/run.lua tests/toolkit/*.lua
python -m unittest discover -s tests -p 'test_*.py'
```

Locally, use the portable Lua 5.1 and Python under Mage Tools Forever's ignored
`.tools/` folder (or a copy here); CI uses ubuntu-24.04's `lua5.1` package and
native `python3`.

`tests/run.lua` loads the real Dyre's Toolkit from `../DyresToolkit` when that
folder exists, and the copy in `tests/toolkit` otherwise (as in CI); its first
line says which. No test compares the two.

## Source findings

- Forever is game type "Camelot": `WOW_PROJECT_ID = 18`
  (Blizzard_ProjectConstants/Camelot/ProjectConstants.lua). It loads the
  Mainline quest log and map with small overrides.
- "Focus" is super-tracking: the quest log's focus toggle calls
  `C_SuperTrack.SetSuperTrackedQuestID` (QuestMapFrame.lua,
  `QuestLogPopupDetailMixin:ToggleQuestFocus`). One quest at a time; event
  `SUPER_TRACKING_CHANGED`.
- `C_QuestLog.GetQuestObjectives` returns text, type, finished, and counts,
  with no creature, item, or object IDs. Quest and super-track functions have
  no secret returns.
- `UnitName` has `SecretWhenUnitNameIdentityRestricted`; `/dqt add` checks
  `issecretvalue` before keeping a target's name. `GetRaidTargetIndex` has
  `SecretReturns`, so marking is left to `/tm` in the target button's macro text.
- `/tm` passes its whole text to `SecureCmdOptionParse`
  (Blizzard_ChatFrameBase/Shared/SlashCommands.lua), which takes the first `;`
  clause whose conditions match; `!N` skips a unit that already has marker N.
  `/target` calls `TargetUnit(name)` and `/targetexact` `TargetUnit(name, true)`.
  `/startattack` and `/use` are secure macro commands; `/use` uses an item
  of that name (`SecureCmdItemParse`, `C_Item.GetItemInfo`), else calls
  `CastSpellByName(action, target)`, so `Name(Rank N)` casts that rank.
- Interacting has no slash command and no secure action type: `INTERACTTARGET`
  is only a key binding (Bindings_Camelot.xml), enabled by Options → Controls
  → Enable Interact Key (`softTargetInteract`).
- The spellbook APIs (`C_SpellBook.GetSpellBookItemInfo` and friends) have no
  secret returns.
- Questie 12.1.0's tracker focus is its own, not super-tracking: `TrackerUtils:FocusQuest`
  and `FocusObjective` (Modules/Tracker/TrackerUtils.lua) set
  `Questie.db.char.TrackerFocus` to a quest ID or "questID objectiveIndex";
  `UnFocus` clears it. No event fires. `QuestieLoader` and `Questie` are globals.
- QuestieDB 1.0.6 (Forever flavor) exposes `LibQuestieDB` with
  `RequireContract`, and `Quest.objectives`, `Quest.finishedBy`, `Npc.name`,
  `Item.name`, and `Item.npcDrops` (its Types/*.t.lua, contract 4).
- TomTom 4.3.12's quest waypoints run only when `WOW_PROJECT_ID` is Mainline,
  so they are off on Forever.

## Found in client

- Forever's kill objective text puts the count first: "0/6 Redridge Poacher
  slain"; the name parses cleanly, and finished objectives report
  `finished=true` and are left out.
- QuestieDB loads without errors, and its NPC names match Forever's objective
  text (Assessing the Threat: Redridge Mongrel 423, Redridge Poacher 424;
  turn-in Deputy Feldon).
- Character macros start at index 121, the first character slot (the old
  "! Target (DQT)" macro was made there); the one-time delete looks for the old
  macros by name in that range, and in the account range for a character that
  used the account-wide option.
- RestedXP sets the game's focus from its guide steps, also with its window
  hidden; with it disabled, the game's and Questie's focuses behave as designed.
- A new AddOn folder was picked up by `/reload`.

## In-client checklist

With `/dqt debug` for details:

1. Old macro, first login after the update: on a character with the old
   "! Target (DQT)" macro in the character tab (from 1.8.x; also try one with
   the pre-release "! Quest Targets"), log in: the macro is gone from the Macros
   window, and chat says once "DQT: The "! Target (DQT)" macro is gone, so press
   the target button or its key instead." Another macro of yours stays. Log in
   again or `/reload`: nothing is said and nothing is deleted. A character with
   no old macro: nothing is said at its first login.
2. Focus a kill quest: `/dqt list` and the box list its mobs, the first
   objective first. Check the objective text Forever gives ("X slain: 0/8" or
   "0/8 X slain").
3. Press the target button (or its key) near a quest mob: it is targeted and
   gets a skull; a second press keeps the skull. With no quest mob near,
   nothing is targeted.
4. Only a corpse near, with an ally targeted first and one name on the button:
   the button brings the ally back and does not mark it. Then target a mob that
   is not a quest mob, stand near a quest mob's corpse only, and press: the mob
   comes back with no skull and no attack. With several names and only corpses
   near, the button can end on a corpse (known cost of live first), but never
   marks it. A live quest mob near still gets the skull and the opener.
5. A quest NPC (the turn-in, with QuestieDB): the green triangle. A neutral
   (yellow) NPC: check that `[noharm]` marks it. With nothing found, the
   button gives no "You can't do that right now".
6. With QuestieDB: an item quest lists the mobs that drop the item; a
   finished quest lists the turn-in NPC. Check that QuestieDB's names match
   Forever's mobs.
7. `/dqt add Goretusk` finds Great Goretusk; `/dqt add_exact` does not.
   `/dqt add` with a dead mob targeted adds its name.
40. Settings page: only "Target with" and the greyed button rows' tooltips
    mention a macro; there is no "Use an account-wide macro". The page starts
    with "Target with", then "Target button size", with no "Reset" (its gold tick
    marks 100%), then "Target button opacity"; the
    marker switch reads "Mark targets"; the headings read "Integrations" and
    "Target Box"; no tooltip says "Experimental"; "Key Bindings" is last. No on/off switch: with
    `/dqt off`, `/reload` says "/dqt on turns it back on".
52. Names in the client's language (Dyre, 2026-12-01; after yshinar's frFR report).
    (a) On a non-English client (or one with Zygor's NPC names for it), follow a Zygor
    talk step (Thunder Bluff, "talk Auld Stonespire##4451"): `/dqt list` shows the
    translated name, and a press targets and marks him. (b) A Zygor kill step: its mobs
    appear translated. (c) On an English client nothing changes. (d) Polestar with its
    Language setting on another language than the client's: `/dqt list` shows
    the client's, QuestieDB's, or the step's names, not Polestar's. (e) On a French
    client, focus a quest whose mobs QuestieDB names in English: after you see one (or
    after a /reload, once the client has it cached), `/dqt list` shows the French name
    and a press targets it. (f) No Lua error on Classic Era (C_TooltipInfo may be
    missing there).
51. "Fade in combat" (Dyre, 2026-11-30; 1.11.1). It sits right under "Target button
    opacity", is on (also after updating from 1.11.3 with it off, once), and is not greyed with "Target with" Macro. (a) Turn it on, out
    of combat: the button and the Target Box keep their opacity. (b) Pull a mob: both
    fade to 20% at once, and `/dqt debug` says "alpha=0.2". (c) In the fight, the
    mouse over the button, or a listed mob near so it glows: 80%. (d) The mouse over
    the box: its own opacity; move across rows, gaps, the header, and the footer: it
    stays; move off the box: 20% again. Row tooltips, the X, the fold, Add, and Clear
    still work, and a click on the box's empty parts still reaches the world. (e) Box
    or button opacity 10%: 10% in combat. (f) Combat ends: both back to their setting.
    (g) `/dqt unlock` in a fight: both shown at their unlocked opacity; the box still
    drags. (h) `/reload` in a fight: both come back faded. (i) Turn it off in a fight:
    the setting at once. (j) A press at 20% still targets.
50. "Keep my target in combat" (Dyre, 2026-11-30; 1.11.1). It sits right under "On a
    mob, also" and is on. `/dqt debug`: each group starts with "/stopmacro
    [combat,exists,harm,nodead]". (a) Out of combat with a listed mob near, press: it
    is targeted and marked as before. (b) Pull a mob (any live enemy targeted, in
    combat) and press several times with another listed mob near: the target stays,
    nothing new is marked or pinged, no second mob is pulled (also with "Start
    attacking" or a spell under "On a mob, also"), and `/dqt debug` shows the same
    "next=" before and after. (c) Kill it, press with its corpse targeted, still in
    combat: the button looks for the next mob and "next=" moves on. (d) In combat with
    a friendly NPC targeted: the press runs. (e) Turn the setting off: in a fight the
    press clears and takes the first listed mob, as in 1.11.0. (f) "Target with" Both:
    the "! Target (DQT)" macro starts with the same line and does nothing in (b).
49. With Polestar (Dyre, 2026-11-30; Forever). "Follow Polestar's current step (Experimental)" is on,
    under "Integrations", after QuestTrail's; without Polestar it is greyed out with
    "Needs Polestar". "Active guide" lists "Polestar". (a) On a kill step, `/dqt list`
    says "(Polestar's step N of <guide>)" and lists the step's mobs, the one
    Polestar's arrow points at first; the box header reads "<quest> (Polestar)".
    (b) On a step with a quest objective ("complete"), the objective's mobs show
    (QuestieDB); its turn-in NPC does not. (c) On an accept or turn-in step with no
    mob, the NPCs show. (d) `/ps skip`: within a moment, the new step's names; no
    error. (e) With "While you're here" lines showing a kill and a collect, the kill's mobs
    and the collect's droppers come after the step's own in `/dqt list`. (f) "Point TomTom at the focused quest" on: while
    Polestar's step leads, DQT sets no TomTom waypoint (only Polestar's own); focus a
    quest in Questie and DQT points again. (g) "Active guide" set to Polestar: a new
    step focuses its quest in Questie's tracker; `/dqt resync` says "Re-synced with
    Polestar's current step." (h) `/dqt debug` shows "debug Polestar: step <guide>:N,
    M goals". (i) Polestar's own target button and step key still work.
48. "Ping targets" (Dyre, 2026-11-30). On Forever, it sits right under "Marker
    for NPCs" and is on (also after updating from 1.11.3 with it off, once; turned
    off after that, it stays off). `/dqt debug`: each group has a line
    "/ping [@target,harm,nodead] attack; [@target,exists,nodead] onmyway" after the
    marker line. (a) Solo, near a listed
    mob, press the target button's key: the mob is targeted, marked, and pinged
    (a ping icon over it), with no red error. (b) Press with no listed mob near:
    no ping and no "Can't ping this." (c) In a party, the other player sees the
    ping. (d) Only a corpse found: no ping. (e) In combat, the same. (f) Classic
    Era: the setting is greyed out, and `/dqt debug` shows no /ping line. (g) Near
    a listed quest NPC (a turn-in), press: an "on my way" ping over the NPC, not an
    attack ping.
47. Cycling and found mob first (release check). Focus a quest with several mob
    names and add a few more with `/dqt add_exact` until `/dqt debug` shows
    "groups=3" or more. (a) Far from every listed mob (no plate), press the target
    button's key several times: `/dqt debug` between presses shows "next=" going
    1, 2, 3, ... and back to 1; no error. (b) Near a mob of a later group with no
    target: keep pressing until it is targeted and marked; the next `/dqt debug`
    shows "next=1". (c) Turn enemy nameplates on (V) and walk toward a listed mob:
    the button glows when its plate shows, and the very next press (out of combat)
    targets and marks that mob, though it is not the most wanted; the Target Box
    order does not change. (d) Walk away until its plate goes: the glow goes off.
    Hover over a listed mob with plates off: it glows; 30 seconds later, with the
    mouse away, it stops. (e) In a fight, a listed mob's plate shows: the button
    glows at once (Dyre: "Glow whenever near"), though a press may run another set
    first; after the fight its set is first again ("next=1"). (f) Kill a glowing mob: the
    glow goes off. Set "Target button opacity" to 0%: the button cannot be seen
    until a listed mob is near; then it shows, glowing, at 80% (in combat too), and
    it goes back to unseen when the glow ends (80% again with the mouse over it,
    100% while unlocked). (g) "Target with" "Both": the macro has the first set, and the
    box shows "Not in the macro" greyed; "Macro": one set, the rest under "Not
    targeted (no room)", no glow (the button is hidden). (h) In a dungeon:
    pressing works through the sets; no glow is expected. (i) The probes still work
    and, while one runs, the button does not cycle (`/dqt debug` "groups=").
45. Cycling probe (`/dqt cycle_probe`; Dyre, 2026-11-29). Out of combat, near a
    live quest mob (here Mangy Wolf), with the target button on screen: type
    `/dqt cycle_probe 4 Mangy Wolf` (chat: "4 groups set, group 2 and 3 target
    Mangy Wolf"). Press the target button (click, or its key) five times, then get
    into a fight and press four more times. Each press prints two lines: "cycle
    probe: group k ran." and "press P chose group k; target before ..., after
    ...". Report: (a) whether "ran" and "chose" name the same group on every
    press, out of combat and in combat (same group: the swap works on the same
    press; "ran" one behind: it takes effect a press late; no lines in combat: it
    does not work in combat); (b) whether the groups go 1, 2, 3, 4, 1 (the counter
    wraps); (c) group 2's "after": "live" with Mangy Wolf targeted means the
    post-snippet sees the target that press found; "none" with Mangy Wolf targeted
    means it does not; (d) group 3: Mangy Wolf targeted (the name right after "]"
    works) or not; (e) group 4: a skull on the mob (or a triangle on an NPC) with
    the spaceless marker line, or no marker; (f) kill the mob, keep the corpse
    targeted, and press until group 1: "before dead". Then `/dqt cycle_probe off`
    (out of combat): the button targets as before. (g) Two groups per keystroke:
    `/dqt cycle_probe updown 4 Mangy Wolf`, then press the button's KEY (not the
    mouse) a few times, far from and then near a Mangy Wolf. Each keystroke
    should print a "(down, ...)" line and an "(up, ...)" line. Report: whether the
    down lines appear at all (none: the client does not act on the key-down even
    with press-and-hold, so it cannot work); whether, when the down group found the
    wolf, the up line says "skipped (the key-down found a mob)" and the wolf stays
    targeted; and that a mouse click prints only an "(up, mouse LeftButton)" line.
    `/dqt cycle_probe off` restores the button. Measured on Forever (Dyre,
    2026-11-29): (a) the same group on every press, out of combat and in combat;
    (b) the counter wraps 1, 2, 3, 4, 1. Second run (Wildthorn Stalker, presses
    1-5 out of combat, 6-11 in combat): (a) and (b) again; (c) group 2 "after
    live" each time (2, 6, 10), in and out of combat; (d) group 3 "after none"
    each time with the mob near: the spaceless name line does not target, keep
    the space. (e) needs a target when group 4 runs: press until chat says "group
    3 ran", then click the mob to target it yourself, then press once more (group
    4) and look at the mob: a skull means the spaceless marker line works; no skull
    (out of a raid) means it does not. Chat cannot show a marker. (f) measured
    (out of combat, the corpse targeted): "press 10 chose group 2; target before
    dead, after live": the read before the press sees the corpse, and group 2's
    `/targetexact` found a live one. Not known whether that press was the key or
    the mouse: press the key a few times to check the key path.
    A name typed in chat as "%t" is not expanded by the game, so the probe reads
    the target itself.
46. Scan probe (`/dqt scan_probe`; Dyre, 2026-11-29). Turn enemy nameplates on
    (V), out of combat in the open world. `/dqt scan_probe` (chat gives
    nameplateMaxDistance). Walk toward quest mobs, hover over a few, then fight
    one. Each new unit gives one line: "plate|mouseover|target <unit>, guid
    ok|secret|none, id N, name ..., dead yes|no, within 10 yd|within 28 yd|beyond
    28 yd|tier refused|tier secret, plate yes|no, sought yes|no, combat yes|no"
    (at most 20 lines per kind; "plate at start" for plates already shown).
    `/dqt scan_probe status` gives the counts so far; `/dqt scan_probe off` gives
    a summary. Run 1 (Dyre, 2026-11-29, out of combat, plates on, distance 41):
    mouseover reads gave a readable GUID, NPC ID, and name, also beyond 28 yd with
    no plate; no plate lines, which was a probe fault (fixed: a plate for a mob
    first read by mouseover was dropped, and mouseover lines used up the shared
    cap; its summary: plates added 24, removed 24, mouseover 69, target 14, died
    2; 11 units, all GUIDs and names readable). Run 2 (Dyre, 2026-11-29, plates
    on, distance 41, Wildthorn Stalker on the hit list): events 6 of 6; plate lines
    within and beyond 28 yd; GUID, ID, and name readable in combat ("combat yes");
    "sought yes" on plate, target, and mouseover lines; "dead yes" on a dead one;
    summary: plates added 10, removed 10, forbidden 0, mouseover 3, target 5, died
    1 (GUID secret 0); reads 12, GUID readable 12, names readable 12, sought 6.
    Still to run: a dungeon, `scan_probe target`, and `cycle_probe updown`. Report: (e) the
    summary line, and whether GUIDs, IDs, and names say "ok" or "secret", out of
    combat and in combat; (f) whether plates come and go with distance (added
    and removed counts) and the farthest tier at which a plate line appeared;
    (g) with nameplates off (V again), whether mouseover lines still give an ID;
    (h) in a dungeon: the summary (forbidden count; what is secret); (i) with
    friendly nameplates on, a turn-in NPC's line. Range of the targeting: `/dqt
    scan_probe target <name>` (out of combat) sets the button to target only that
    name; stand far from such a mob, with no plate showing, and press: chat says
    "<name> became the target, beyond 28 yd, plate no", or nothing if it was too
    far. Then `/dqt scan_probe off`. Full detail is in
    `DyresQuestTargetingDB.scanProbeLog` in the WTF folder's saved variables
    after a `/reload` or logout.
44. Button text limit (`/dqt button_probe`): out of combat, with the target
    button on screen, type `/dqt button_probe` (1023 letters). Chat says "asked
    1023, set 1023, read back 1023" (a smaller read-back number means the client
    cut the text when it was set; an error is printed too). Press the target
    button (click, or its key): "DQT: button probe: all 1023 letters ran." means
    the whole text ran; "cut. The client ran only K of the 1023 letters." gives
    the exact count when the cut is in the last line (about the last 240
    letters); nothing means the cut came earlier, so try a smaller n. One probe
    with n a little above the limit (for example 400) gives K directly. Repeat
    with `/dqt button_probe 1024`, then 2047, 2048, 4095, 4096 if those run. The
    limit is K, or the largest n that runs whole. Measured on Forever
    (2026-11-29): 100 and 256 ran whole; 260 was stored whole but ran only 256
    or 257 bytes; 512 printed nothing. With the ruler: 257 "ran only 256 of the
    257 letters". The limit is 256 bytes (Dyre, 2026-11-29), now
    `DQT.BUTTON_LIMIT`. Run the probe again after a client patch. In combat,
    `/dqt button_probe` changes nothing and says so. `/dqt debug` says a probe is
    running. `/dqt button_probe off` puts the targeting back (check `/dqt debug`'s
    text and a press on a quest mob). Report the limit to the lead session; it
    goes into `DQT.BUTTON_LIMIT` (Macro.lua) and AGENTS.md's "The target button" in
    a separate step.
42. "Target with": it is first on the page and reads "Button" on
    every character, also one that used the macro before 1.9.0. Pick "Macro":
    chat says "Made the macro ...", "! Target (DQT)" shows under the
    character's tab in `/macro` with the Hunter Marksman icon, the target button
    hides, and "Target button size", "Target button opacity", and the "Press the
    target button" key row grey out at once (or when the page is drawn again);
    the other key rows stay live. Put the macro on a bar and press it near quest
    mobs: it targets and marks as the button did. With many names, the box shows
    the rest under "Not targeted (no room)" and `/dqt list` says "The macro looks
    for". `/reload`: the macro stays and nothing says it is gone. Pick "Both": the
    button shows, and the macro holds fewer names. Pick "Button" in combat (if the
    page opens): the macro is deleted when combat ends, with one chat line, and
    the button shows. Check that the macro's text never passes 255 letters
    (`/dqt debug`).
43. "Target button opacity": 80% at first (gold tick). Set 0%: the button
    vanishes, and shows at 80% when the mouse is over it; `/dqt unlock` shows it
    fully. In combat, a change applies at once.
41. Target button's first place: on a character that never moved the button
    (or after `/run DyresQuestTargetingDB.buttonPlaced = nil
    DyresQuestTargetingDB.button.position = nil` and `/reload`), move the Target
    Box somewhere new first; at login the button sits 20 px left of the box, its
    top level with the box's top; unlocked, a Shift-drag of the button moves the
    box too. Move the box close to the screen's left edge
    and repeat: the button is on the box's right. Then drag the button somewhere
    else, `/reload`: it stays there. With "Show the Target Box" off on a fresh
    character, the button is at its fixed default. `/dqt reset_box`: the box
    goes to its first place and the button sits beside it.
39. Target button (Dyre's Toolkit): after login a square button with the
    Hunter Marksman icon shows left of the Target Box. On DQT's settings
    page, under "Key Bindings" (last on the page), the game's key binding
    rows show all six of DQT's bindings, the target button's first; its row sets
    a key (Shift-F);
    close the settings, `/reload`: the key stays, and the button's corner shows
    "S-F", its tooltip "Key: Shift-F". Options > Key Bindings > Dyre's AddOns
    shows the same key on "Press the target button". Add 20 long names to the hit
    list (`/dqt add_exact Long Mob Name Num 01` to `20`): `/dqt debug` shows
    "letters=" of 256 at most, and its text ends with `/targetlasttarget [dead]`
    after the `/tm` line. Near a mob it found, a press marks it (and attacks, with
    an opener set). Past the limit,
    the box lists the rest under "Not targeted (no room)", greyed, and `/dqt list`
    under the same title. In combat: the key works; a name added then reaches the
    button after combat, with no error. `/dqt unlock` moves the button apart from
    the box. Clicking it with the mouse works as the key does, and mouse-over
    shows the square highlight. Live first: kill a mob of the most wanted name,
    then stand nearer its corpse than a live mob of a less wanted name: the key
    targets and marks the live mob. Right-click with a target adds it to the hit
    list ("similar"); Shift-right-click removes it; both also in combat. With
    Shift-F bound, the key targets (Shift with the left button is not the remove
    click).
38. "Say targeting changes in chat" off: focus another quest and finish an
    objective; chat says nothing about either. `/dqt add` still replies. On again:
    the next focus change is said. `/dqt debug` shows "client locale=" with your
    client's language and "QuestieDB names=" with QuestieDB's (on frFR, "frFR").
37. With OpenXP 1.x (and Questie, QuestieDB, TomTom): "Follow OpenXP's current step"
    is on, after the RestedXP switch; with OpenXP disabled and `/reload`, it is
    greyed. On a step with `.mob` or `.target` tags, the button and box follow it
    (header "<quest> (OpenXP)", then "OpenXP: step N of <guide>"); the next step
    says "Focused quest changed via OpenXP (...)". OpenXP's own game focus does not
    take the button from Questie's focus. With TomTom pointing on, the next step
    moves the arrow to where OpenXP's arrow points. "Active guide" lists OpenXP. With
    RestedXP enabled too: the newer step of either wins; choose one under "Active
    guide" and the other's new steps are ignored. `/dqt debug` has an "OpenXP:" line.
    No Lua errors. With OpenXP 2.0 or later: the switch is greyed out, its tooltip
    says "Needs OpenXP 1.3.66 or earlier", and the button follows the quest focus.
36. Target order (QuestieDB, Questie): focus a quest with a rare or one-spawn
    named mob and an item objective, such as The Cursed Crew (First Mate
    Snellig's Snuffbox). With "Smart targeting mode" on, the box lists the named
    mob first, then the droppers (highest rate first), then the kills; off, the
    quest's own order. Drag a target row up and down: the gold line shows the
    drop place, the box and `/dqt list` follow, the order stays after `/reload`
    and with the setting switched, and a drop outside the box cancels. In
    combat, the box changes at once and chat says the target button updates
    after combat. Abandon or turn in the quest, then drag on another quest: the
    old order is gone from the saved variables. With a full button, drag a name
    from "Not targeted (no room)" to the top of the targets: it moves into the
    targets, and the least wanted target is left out instead.
    On a RestedXP or Zygor step with a sticky rare (Darkshore, Anaya
    Dawnrunner, during Bashal'Aran), the rare is first in the box with Smart
    targeting mode on. No Lua errors.
35. Profile (Dyre's Toolkit 2.10.0 or newer, two characters): on the first,
    set a mob marker, the box's style and width, and add a hit list name; move
    the box. On the second, with its own hit list and opener: on Dyre's Toolkit's
    settings page, "Copy settings from" the first character, Copy. At once, with
    no reload and no "Reload to finish" popup: DQT's settings page (if open) and
    the target button (`/dqt debug`) show the first character's marker, the box its style, width, and
    place; the second character's hit list and "On a mob, also" stay. "Defaults":
    DQT's defaults, the hit list stays. "Export profile", then change a marker,
    then "Import profile" with that line: the marker comes back. In combat, Copy
    says to change settings out of combat. No Lua errors.
34. Active guide (Questie 12.9.0 with "Follow Blizzard Super Tracking" on, and
    Zygor, RestedXP, or QuestTrail): "Active guide" lists Most Recent Focus and only
    the AddOns installed and followed. Most Recent Focus: accepting a quest with
    nothing focused still takes the button (as before). Choose the guide: the button
    follows its step, Questie's tracker focuses the step's quest, and the box header
    shows the re-sync button. Turn in the focused quest (so nothing is focused),
    then accept a quest: the button and Questie's focus stay on the guide's quest (a
    short flicker in Questie's tracker is possible), and no "Focused quest changed"
    line. Note how long Questie takes to focus the accepted quest (`/dqt debug`
    right after; it should be the same frame). Focus another quest in Questie's
    tracker: it wins; the guide's next step takes over again. Focus another quest,
    then click the re-sync button, `/dqt resync`, and the key binding: each goes
    back to the step. Choose Questie: guide steps no longer change the target
    button, and the re-sync button hides. `/dqt debug` shows "active guide=". No Lua errors.
33. With QuestTrail (and Questie, QuestieDB, TomTom): "Follow QuestTrail's
    current step" is on, under "Integrations"; with QuestTrail
    disabled and `/reload`, it is greyed. When the compass points at an objective:
    the button and box follow it (header "<quest> (QuestTrail)", then "QuestTrail:
    objective step"), with only that objective's mobs. `/qtr ontheway` lists
    objectives: their mobs are in `/dqt list`, before the step's. A step to take a
    quest: the quest giver. A turn-in step: the turn-in NPC. Focus another quest in
    Questie's tracker: it wins; the next compass step wins back, with "Focused quest
    changed via QuestTrail (...)". "Point TomTom at the focused quest" on: a
    `/reload` does not move the arrow; the next step moves TomTom's arrow to the
    compass's target, and QuestTrail's compass keeps its plan (no map pin taken
    from TomTom). Focus a quest in Questie's tracker: TomTom points at its mob, and
    QuestTrail still keeps its plan. `/dqt debug` shows "QuestTrail: step ...". No
    Lua errors.
32. Key bindings: Options > Key Bindings has a "Dyre's AddOns" section (not
    under AddOns) with DQT's six bindings, beside Dyre's Toolkit's. Bind each to a key. Target a mob: the add
    key adds it with similar names, the exact key with its exact name, the
    remove key takes it off; with no target, the add key says "Target a mob or
    type a name.". With no guide chosen, the re-sync key says "Re-sync needs an
    active guide". In combat: the hit list changes at once and the target button
    after combat. No Lua errors.
8. In combat: `/dqt add` says the target button updates after combat; it does,
   once combat ends, and nothing is blocked (no "AddOn action blocked" message).
9. Opener: the dropdown lists your spellbook, every rank up to the one shown;
   pick a rank-1 spell and press the target button on a mob: it casts that rank.
   Check how Forever's spellbook names ranks (`subName` "Rank N"). Only
   harmful spells of 1 second or less are listed: no heals or buffs, and a
   spell whose top rank is slower shows only its fast ranks. Check that
   `castTime` is in milliseconds (an instant spell is 0).
10. "Mark targets" off: `/dqt debug` shows the button's
    text with no `/tm` line, and a press marks nothing.
11. Old macro and combat: put the old "! Target (DQT)" macro back on a character
    that already ran the delete, clear its flag (`/run
    DyresQuestTargetingDB.oldMacroRemoved = nil`), enter combat, and `/reload`
    there if the client allows it: no error and no "AddOn action blocked"; the
    macro stays until combat ends, then it is deleted and the chat line shows.
19. With other AddOns' settings dropdowns opened first (for example a Dyre's
    Sounds sound picker in Mage Tools Forever), DQT's three dropdowns still
    show their own choice (Skull, Triangle, Nothing), not a sound name.
21. Target Box content: with no focused quest it shows "No focused
    quest" and a line on how to focus one; the plus, the X, and "Hit list"
    still work (also with "Start the hit list folded" on). Focus a quest
    in the quest log: the header is "<quest> (Focus)" on its dark inset, then
    the targets most wanted first. Focus Objective in Questie: "<quest>
    (Questie)" and "Objective: ...". A quest item: "drops <item>" with the
    rate in the right column, or "-" where Questie has no rate. A complete
    quest: "· ready to turn in" and the turn-in NPC. Names past the button's
    room (see 39): "Not targeted (no room)" lists them, greyed. "Target button
    size" at the top of the page works. A new character: no macro is
    made, and no chat line about one.
22. Box hit list bar out of combat and in combat: a bar like the header
    (same rounded inset, same height), also when folded: with names shown,
    under the targets and over the names, the dark strip under the names;
    hidden, right under the targets with no strip; with no names, under the
    targets with the strip right under it; with
    the plus at the left end, the X at the right end, "Hit list: N" in the
    middle (the hit list's title; the list has no title row of its own), the icons just under the title's letter height; a click anywhere on the bar
    but the icons (also the empty space beside them) shows or hides the names. Hover: the plus says "Add your target to
    the hit list. Shift-click to match the exact name."; the X says "Clear
    the hit list." A click on the plus adds your target (similar names), a
    Shift-click the exact name, with the same chat line as `/dqt add`. With
    no target, out of combat, a small panel opens under the box with the
    cursor in its edit box: type a name and press Enter (or Add) to add it;
    Escape or Cancel closes it; in combat it does not open, and combat
    closes it; a
    row's red X removes that name; the footer X empties the list and greys
    out. In combat the
    box changes at once, chat says the target button updates after combat, and
    it does; no "AddOn action blocked". With no target, chat says so.
23. Box frame: while locked, clicks on the box, also on a target or hit list
    row, reach the world (click a mob behind it); the footer icons, the red X,
    the header, and the section titles still work. `/dqt unlock` (one
    "Dyre:" line, no DQT line): drag it by the box, the header, or an icon;
    `/dqt lock`. While locked, out of combat, Ctrl-drag the header: the box
    moves and stays where dropped (no snapping), and it does not fold; a
    plain click on the header still folds. `/dqt reset_box` puts it back; `/dqt off` and `/dqt on`
    still only switch targeting. The look: a rounded panel with a thin gold
    edge and clean corners, the header a darker rounded inset with the fold
    button at its right, no close button; the red X and the plus and minus
    show (textures, not missing letters); opacity fades the edges too.
    "Style": "Black and gold" turns the panel near black with the header a
    little lighter, at once, also in combat; "Brown and gold" turns it back;
    `/reload` keeps the choice.
27. Reorder: with three or more hit list names, drag the bottom one to the
    top: while dragging it dims and a thin gold line shows where it goes;
    after the drop it is first, and `/dqt list` shows it first (it wins). Drag a name up onto the bar, the targets, or the
    header: the gold line stays at the top, and it goes first; anywhere
    below the names, over the dark strip: it goes last. Drop outside the
    box: nothing changes.
    In combat: the box changes at once, chat says "Moved <name> in your hit
    list. The target button updates after combat.", and it does. The red X still
    removes; a target row cannot be dragged and still lets clicks through.
24. Box knobs and size: the box grows when a name is added and shrinks when
    one is removed or a section folds, its top edge in place. Text size
    changes only the text; Width and Max height change only the box (a long
    list stops at Max height and ends with "+N more: /dqt list shows all").
    Open, an empty dark strip sits under the hit list's names (right under
    its bar when there are none; none when the hit list is folded). No "Reset
    size" button: each slider shows a gold tick at its default.
25. Cut text: make the box narrow; a long row ends with "..." and hovering
    over it shows the whole text in a tooltip; the rate column stays whole.
    The tooltip says "drops <item>, 30.3% drop rate", or "drop rate
    unknown" where the column shows "-". A long quest name in the header
    stops before the fold button, with "..."; hovering over the header always
    shows "Dyre's Quest Targeting" in gold, then the whole header line.
26. Folding: click the quest's name in the header: the quest's rows hide
    (the objective line stays) and the box shrinks, its top edge in place;
    click again to open. Click "Targets": it folds to its title (with its
    count). Click "Hit list: N" in its bar: the names hide and the bar says
    "(hidden)". The minus at the header's right end folds all: a compact
    card (header bar, objective line, hit list bar, evenly spaced; check both
    Styles and Text size 80% and 150%), the button turns to a plus; the plus
    opens all, every section. "Start the quest targets folded" and "Start
    the hit list folded" (under "Show the Target Box", before
    "Style"): `/reload` with each on and off; by default the quest's part
    opens and the hit list starts folded. `/reload` keeps the "Targets"
    fold.
20. With Dyre's Toolkit: the AddOn list shows DQT under Dyre's Toolkit; the
    settings page is Options > AddOns > Dyre's AddOns > Quest Targeting, with
    the Integrations and Target Box section headings; `/dqt` and the
    toolkit's minimap menu open it; no toolkit line in chat. Disable the
    toolkit and `/reload`: DQT still loads, says once that the Target
    Box needs Dyre's Toolkit (install it from CurseForge), there is no box and
    no target button, and the settings page is at the top level. Bind "Press the
    target button" (on DQT's page or under Options > Key Bindings > Dyre's
    AddOns): the key still targets and marks a quest mob.
18. `/dqt` opens the settings page; in combat it says it opens out of combat
    and opens nothing. `/dqt list` works in and out of combat.
17. Old account macro: before the update, on character A with "Use an
    account-wide macro" on, and with "! Target (DQT)" in the General (account)
    tab, update and log in A: the account macro is deleted too (and A's
    character one, if any), with the one chat line. On character B, which never
    used the account-wide option, with an account "! Target (DQT)" made again by
    hand: B's first login deletes only B's character macro, and the account one
    stays.
13. Finish an objective in combat: chat says the mob was removed and that the
    target button updates after combat; after combat it is gone from
    `/dqt list`.
12. With Questie: right-click a quest in Questie's tracker, Focus Quest: the
    button follows it, and `/dqt list` says "Questie's focus". Focus Objective:
    only that objective's mobs (check that Questie's objective index matches
    the game's). Then focus another quest in the game's quest log: that one
    wins. Unfocus in Questie: the game's focus again. Relog with a Questie
    focus set: Questie's wins.
28. Without Questie and TomTom (both off in the AddOn list, `/reload`):
    "Follow Questie's tracker focus", "Keep Questie's and the game's focus
    in sync", and "Point TomTom at the focused quest" are greyed out, and
    their tooltips say what they need. Questie on, TomTom off: only the
    TomTom setting is greyed out. Both on: none. The checks keep their
    values across these.
29. Classic Era (and Anniversary, with "Load out of date AddOns" ticked): with
    Questie, DQT starts (no "lacks" line); focus a quest in Questie's
    tracker: the button and the box follow it. "Follow Questie's tracker
    focus" is on and greyed, the sync setting greyed, both tooltips say why.
    "On a mob, also" lists your spells and ranks. A quest item quest lists
    droppers (QuestieDB contract 4). Questie disabled, `/reload`: one chat
    line says quest targeting is off and the target button targets your hit
    list; `/dqt add` on a target puts it on the button and in the box (header "No
    quest focus: install Questie"); no Lua errors.
14. "Keep Questie's and the game's focus in sync" on: Focus Quest in
    Questie's tracker moves the game's focus (the map's quest arrow) to it.
    Focus another quest in the game's quest log: Questie's tracker focuses it
    and fades the other quests' map icons. Focus Objective: the game focuses
    its quest and the button keeps only that objective. Unfocus in Questie:
    the game's focus clears. No back and forth: `/dqt debug` shows both
    focuses on one quest. Check this with RestedXP disabled (it sets the
    game's focus itself).
15. "Point TomTom at the focused quest" on, with TomTom: turning it on sets
    the arrow on a mob the button lists (compare with `/dqt list`); changing the
    focused quest moves it; Focus Objective points at that objective's
    mobs; finishing an objective, then the quest, moves it again (the
    turn-in last). A /reload does not move it.
30. With Zygor Guides Viewer (and Questie): "Follow Zygor's current step"
    is on, under "Integrations" with the Questie and TomTom
    settings (the main section has none of them; no setting name is cut off); with Zygor disabled and `/reload`, it is greyed
    with a tooltip line. Log in on a guide step with a kill or talk goal:
    the button and the box follow Zygor's step at once (header
    "<quest> (Zygor)", the line under it "Zygor: step N of <guide>"), before
    you complete a step. A step with goals for two quests lists the mobs of
    both; a sticky step's mobs are the most wanted (first in `/dqt list`).
    Focus another quest in Questie's tracker: it wins; kill a mob of
    Zygor's step: Questie's focus stays. Complete a Zygor step: the next
    step wins, chat says "Focused quest changed via Zygor (...)", and the
    game focus Zygor sets on its first quest does not take over. Focus a
    quest that is not in the step in the game's quest log: it wins. A goto
    or text step: the quest focus counts. A goal done: its name leaves, with
    the chat line. A loading screen does not change the focus. With "Point
    TomTom at the focused quest" on: a `/reload` does not move the arrow, also
    when Zygor's step appears seconds later; the next step with a location
    moves it to the goal Zygor's arrow points at (`/dqt debug` shows "guide
    location"), also a travel step; click another goal with a location in
    Zygor's window, or reach a goto goal: the arrow moves, and the old TomTom pin
    goes. A step with no location points at a mob or NPC of `/dqt list`. A focus
    in Questie's tracker takes the arrow back. Turn Questie off: the arrow still
    follows a location. `/dqt debug` shows the step and "latest". No Lua errors.
31. With RestedXP (and Questie, QuestieDB, TomTom): "Follow RestedXP's current
    step" is on, under "Integrations"; with RestedXP disabled and
    `/reload`, it is greyed. Log in on a step with `.mob` tags: the button and box
    follow it (header "<quest> (RestedXP)", then "RestedXP: step N of <guide>"),
    with sticky steps' names the most wanted (first in `/dqt list`). Finish a `+` objective: its name
    leaves, with the chat line. Focus another quest in Questie's tracker: it
    wins, and RestedXP's own game focus does not take it back; the next step wins
    with "Focused quest changed via RestedXP (...)". Focus a quest outside the
    step in the game's quest log: it wins. "Point TomTom at the focused quest" on:
    `/reload` does not move the arrow, also when RestedXP's map fills a moment
    later; the next step moves it to where RestedXP's arrow points (`/dqt debug`
    shows "guide location"), also a trainer or travel step. Walk to a step's
    first `.goto` of several: both arrows move on, within about a second, and the
    old TomTom pin goes. A sticky step with a `.goto`: both point at it. A
    step with `.mob` tags and no location: a name of `/dqt list`. `RXPTargeting`
    keeps its own text. `/dqt debug` shows the step. No Lua errors. With Zygor too: Zygor's step
    wins at login, then the latest new step.
16. With Questie, an item quest (The Totem of Infliction: Ghoul Fang has six
    droppers): `/dqt list` lists the droppers with drop rates, the best first;
    `/dqt debug` lists every dropper and its rate, and no "UNUSED" name reaches
    the target button.
