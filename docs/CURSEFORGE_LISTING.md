# CurseForge listing

Copy-ready text for the CurseForge project form. Keep it aligned with README.md
and the tested client; do not advertise clients or versions that have not been
tested.

## Project fields

| Field | Value |
| --- | --- |
| Name | Dyre's Quest Targeting |
| Project ID | 1752880 (the value for the `CURSEFORGE_PROJECT_ID` repository variable; see docs/RELEASE_PLAN.md) |
| Class | Addons |
| Main category | Quests. Keep it identical to the TOC `## Category`, which groups the AddOn in the in-game AddOn list when Dyre's Toolkit is missing (with it, `## Group: DyresToolkit` nests DQT under the toolkit). |
| Additional categories | None yet (CurseForge allows up to 4; unrelated ones can send the project back for changes). |
| Author shown | Dyre, set through the CurseForge account's username |
| License | MIT License |
| Logo | artwork/dyres-quest-targeting-logo.png (1024 x 1024); artwork/dyres-quest-targeting-logo-512.png if a smaller square is wanted |
| Relations | QuestieDB (CurseForge project 1696795, slug `questiedb`, by Lawgon) and Dyre's Toolkit (slug `dyres-toolkit`), required dependencies; Questie (project 334372) and TomTom (project 18808), optional dependencies. CI uploads set all four; add them by hand on any file uploaded through the website. Zygor Guides Viewer, RestedXP, OpenXP, and QuestTrail are not relations: they are separate AddOns, and DQT does not install them. |
| Screenshots | artwork/screenshots/, the PNG files; see Screenshots below |
| Source | https://github.com/Dyres-Addons/DyresQuestTargeting |
| Issues | https://github.com/Dyres-Addons/DyresQuestTargeting/issues |
| Donation | Ko-fi, https://ko-fi.com/dyre_janelle (the project's Donation field) |

## Summary

One target button, aimed at the mobs and NPCs your focused quest still needs, plus your own hit list. For WoW: Forever and Classic Era.

## Screenshots

Upload the images in the project's Images (Media) tab in this order, each
with its title and caption, and set the first as the featured image. Each
file is under CurseForge's 2 MB limit.

| File | Title | Caption |
| --- | --- | --- |
| artwork/screenshots/quest-mob-skulled.png | One press finds your quest mob | Can't see the bear in that dark forest? Neither could I. One press of the target button found a Grizzled Thistle Bear for my quest and put a skull on it. |
| artwork/screenshots/target-button-and-box.png | The target button and the Target Box | The Target Box shows who the button looks for, most wanted first, with drop rates. Press the button or its key, and you target the best one near you. |
| artwork/screenshots/target-button-glow.png | The button glows when your mob is close | When a mob you're after has a nameplate up, the target button glows gold. Here it's following my Polestar step for Murloc Gills, and the Target Box lists every murloc that drops them. |
| artwork/screenshots/hit-list-add.png | Add any mob to your hit list | Click the plus with no target and type a name. The target button then looks for that mob or NPC too, even when no quest needs it. |
| artwork/screenshots/hit-list-npc-marked.png | NPCs get a green triangle | With Onu on my hit list, one press found the NPC and put a green triangle over it. Quest mobs get a skull. |
| artwork/screenshots/settings-targeting.png | Settings: targeting | Size the target button, pick your markers, choose what to do on a mob, and pick which quest helper or leveling guide it follows. |
| artwork/screenshots/settings-target-box.png | Settings: Target Box and keys | Choose the Target Box's style, size, and what starts folded, and set every key right on the page. |

## Description

Paste this with the description editor in Markdown mode. Pasted into the rich
text editor, the headings, bullets, and bold show as raw, escaped markdown.

Per-file changelogs need no manual text: each CI upload uses the version's
`CHANGELOG.md` section, through `release-notes.md`.

This doc is the source: change the text here first, then paste it into
CurseForge. It is written in the author's voice (the dyre-voice skill).

```markdown
In classic, for the umpteenth time running through the leveling process, I relied on RestedXP and Zygor's guides to catch up to my friends. But, when I started playing Forever, I wanted to go at my own pace (slow) and explore the world. RestedXP's targeting macro was the one part of RestedXP I still wanted, but it's one account macro that all my characters share, and it follows the guide, not my quest log. So I built my own. Dyre's Quest Targeting shows the quest you're focused on and keeps a target button up to date with what that quest still needs. Press the button, or its key, and it targets the mob or NPC and marks it. You can add your own targets to a "hit list" too. It works best with QuestieDB (and, I think Questie's user experience is better than the built in Quest Journal, for now). I also wanted something similar to RestedXP's targeting macro when I used Zygor, which lacked that one-button-targeting feature. So, I made it work with Zygor, Questie, and RestedXP - while solving the problems I saw in each (e.g., RestedXP's arrow navigator).

### It lights up when your mob is close
DQT watches the nameplates around you and whatever your mouse is over. When a mob you're after shows up, the target button glows, and out of combat your next press goes for that mob first and marks it. It works with the mobs your quest needs and the names on your hit list. The glow shows in combat too, and if you've turned the button's opacity way down, it still shows at 80% while it glows, so you won't miss it. Turn on enemy nameplates (V) to get the most out of it.

### What it targets
- **Your focused quest's mobs.** The button looks for the mobs the quest still needs. When you finish an objective, DQT takes its mobs out and says so in chat, and you can turn off "Say targeting changes in chat" if you'd rather not see those lines.
- **Droppers and turn-ins.** With QuestieDB, which the CurseForge app installs with DQT, the button also looks for the mobs that drop the quest's items and the NPC you turn the quest in to. With Questie too, DQT keeps the droppers with the best drop rates.
- **Smart targeting mode.** It's on by default and puts rare and named mobs first, then the droppers with the best drop rates, then the mobs you kill for the quest. Want a different order? Drag a target up or down in the Target Box, and DQT keeps your order for that quest.
- **One objective.** Focus a single objective in Questie's tracker, and the button targets only that objective.
- **Your hit list.** Add any mob you like. `/dqt add Goretusk` finds anything with a name like it, and `/dqt add_exact Great Goretusk` finds only that name. With no name typed, both add your current target. The button always tries your hit list before the quest's mobs.

### The target button
- **Press it your way.** Click it, or bind a key under "Key Bindings" on DQT's settings page. A controller presses it through that key, so you don't need an action bar slot.
- **Your whole list, a few at a time.** The game only runs a few names per press, so each press tries the next set of names, in your order. After it finds one, it starts over at your most wanted.
- **It lights up when a mob you want is close.** When a mob on your list has a nameplate showing, or your mouse is over it, the button glows, and the next press goes for that one first.
- **Live mobs first.** It goes for a live mob over a corpse, so a corpse of the mob you want most doesn't hide a live one further down the list.
- **Hit list clicks.** Right-click it to add your target to the hit list, and Shift-right-click to remove it. Both work in combat.
- Move it with `/dqt unlock`, and set its size and opacity at the top of the settings page. Even at 0%, it shows when your mouse is over it, so you never click it blind.
- **Fade in combat.** Turn it on and the button and the Target Box fade to 20% while you're in a fight, so they stay out of your way. Put your mouse over either one to see it again. The button still shows at 80% while it glows.

### What it does when it finds one
- **Markers.** It puts a skull on a mob and a green triangle on an NPC. You can pick other markers or turn marking off.
- **Ping targets.** Turn it on and the button also pings what it finds, so your group sees where it is. Classic Era has no pings, so there it's greyed out.
- **On a mob, also.** It can start attacking, or cast a spell you pick from your spellbook, such as a low rank you tag mobs with. The list shows harmful spells with a cast time of 1 second or less, and it never attacks or casts on an NPC.
- **Keep my target in combat.** It's on by default. In a fight, if you already have a living enemy targeted, a press leaves it alone, so you don't lose your target or pull a second mob by accident.
- If it finds only a corpse, it marks nothing.
- The game doesn't let AddOns change the button in combat, so DQT updates it when combat ends.

### Prefer a macro?
A player asked for the macro back, so it's an option again. Pick "Macro" or "Both" under "Target with" at the top of the settings, and DQT keeps a "! Target (DQT)" macro for you to put on an action bar. The macro holds about 3 targets, the button's first set, without the glow or the sets after it. With "Both", the Target Box shows what the macro misses under "Not in the macro". With only the macro, DQT hides the button, and the Target Box shows what fits in the macro. Switch back to the button and DQT deletes its macro. Your other macros stay.

### The Target Box
The box shows your focused quest, what the button looks for with drop rates, the names it has no room for, and your hit list. The plus adds your target, and a Shift-click adds the exact name. With no target, the plus lets you type a name. Each name has a red X to remove it, and you can drag names up or down to change their order. All of this works in combat too.

Click a title to fold that part, or the button at the top right to fold or open everything. Ctrl-drag the header to move the box, or type `/dqt unlock`. In the settings you can pick its style, brown and gold or black and gold, and its width, height, text size, and opacity.

### Follows your leveling guide too
DQT can follow your leveling guide's current step, not only your quest log. Each guide is optional, its setting is greyed out until you install it, and DQT never installs a guide for you.
- **Zygor Guides Viewer.** One press looks for the mobs and NPCs of every quest on the step, and on the sticky steps Zygor shows with it.
- **RestedXP.** DQT follows the current step and the sticky steps. It leaves RestedXP's own macro and arrow alone, and adds your hit list, your markers, and your spell or attack.
- **QuestTrail.** DQT targets the step its compass points at, plus the "on the way" objectives on your route, so you don't have to add those by hand. A player asked for this one.
- **Polestar (experimental).** DQT targets the mobs of Polestar's current step, the one its arrow points at first, then the mobs of its "While you're here" lines. It leaves Polestar's own target button and TomTom arrow alone.
- **OpenXP 1.x.** It works the same way as RestedXP. OpenXP 2.0 and later keep their data private, so DQT can't follow their steps and follows your focused quest instead.

A new step updates the button. By default, the focus you changed last wins, whether that's a new guide step, Questie's tracker, or the game's quest log. To put one guide in charge, pick it under "Active guide". Its steps then drive the button and Questie's focus, and the re-sync button on the box, or `/dqt resync`, takes you back to the guide's step.

### Questie and TomTom
- **Follow Questie's tracker focus** is on by default. DQT follows the quest you focus in Questie's tracker or in the game's quest log, whichever you set last.
- **Keep Questie's and the game's focus in sync** is off by default. What this does is change the game's quest focus when you focus a quest or quest step in Questie; or, if you change the game's focused quest, we keep Questie in sync.
- **Point TomTom at the focused quest** is off by default. The TomTom arrow goes to the guide step's location when the step has one. Otherwise it goes to the nearest mob the button looks for, or to the turn-in when the quest is done.

These settings are under "Integrations". DQT reads the other AddOns' data directly, so an update to one of them can break that part. If that happens, DQT follows your focused quest and the button keeps working.

### Dyre's Toolkit
The target button and the Target Box need Dyre's Toolkit, and the CurseForge app installs it with DQT. The toolkit gives all my AddOns one settings page, one way to move their frames, and a minimap menu. Your toolkit profile holds DQT's settings and the box's place and size, so you can copy them to another character. Your hit list and your spell stay with each character.

### Commands
- `/dqt` opens the settings.
- `/dqt list` lists what the button targets, most wanted first, and why.
- `/dqt add [name]`, `/dqt add_exact [name]`, and `/dqt remove [name]` change the hit list, and `/dqt reset` clears it.
- Options > Key Bindings > Dyre's AddOns has keys to press the target button, add your target, add it with its exact name, remove it, clear the hit list, and re-sync with your active guide. The same keys are at the bottom of DQT's settings page, and the box's plus, clear, and re-sync buttons show their keys in their tooltips.
- `/dqt on` and `/dqt off` turn targeting on or off.
- `/dqt unlock` and `/dqt lock` let you move the button, the box, and the frames of all my AddOns, as `/dyre unlock` does. `/dqt reset_box` puts the box back.
- `/questtargeting` does the same as `/dqt`, in case another AddOn uses `/dqt`.

### Talking to NPCs
The game doesn't let an AddOn talk to an NPC or click a quest object. Use the game's Interact key for that. Turn it on in Options, Controls, Enable Interact Key.

### Compatibility
DQT is for World of Warcraft: Forever 1.60.1, tested on build 70450. It also runs on Classic Era 1.15.9. Classic Era has no quest focus of its own, so DQT follows Questie's tracker focus there, and without Questie the button and the box still keep your hit list.

WowUp 2.24.0 or later can install DQT from the repository URL. The GitHub releases carry the Forever data WowUp needs.

Let me know what you think!

Dyre's AddOns are free. If you enjoy them, you can support them on Ko-fi:

[![Buy Me a Coffee at ko-fi.com](https://raw.githubusercontent.com/Dyres-Addons/DyresToolkit/main/artwork/kofi-button.png)](https://ko-fi.com/dyre_janelle)

Source and license (MIT): https://github.com/Dyres-Addons/DyresQuestTargeting
```
