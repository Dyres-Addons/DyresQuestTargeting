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
| Source | https://github.com/jbedworth/DyresQuestTargeting |
| Issues | https://github.com/jbedworth/DyresQuestTargeting/issues |
| Donation | Ko-fi, https://ko-fi.com/dyre_janelle (the project's Donation field) |

## Summary

Keeps one targeting macro aimed at the mobs and NPCs your focused quest still needs, plus your own hit list. For WoW: Forever and Classic Era.

## Screenshots

Upload the PNG files in the project's Images (Media) tab, each with its title
and caption. CurseForge's support pages state no format for these images
(only the logo must be a PNG), so use the PNGs.

| File | Title | Caption |
| --- | --- | --- |
| artwork/screenshots/quest-target-box.png | The Quest Target box | Your focused quest, its targets most wanted first with drop rates, the names left out of the macro, and your hit list. |
| artwork/screenshots/settings-macro-and-markers.png | Settings: the macro | Keep the macro up to date, pick the raid markers, choose what to do on a mob, and turn on the integrations with Questie, Zygor, RestedXP, and TomTom. |
| artwork/screenshots/settings-quest-target-box.png | Settings: the Quest Target box | Choose what starts folded, the style, width, maximum height, text size, and opacity. |

## Description

Paste this with the description editor in Markdown mode. Pasted into the rich
text editor, the headings, bullets, and bold show as raw, escaped markdown.

Per-file changelogs need no manual text: each CI upload uses the version's
`CHANGELOG.md` section, through `release-notes.md`.

This doc is the source: change the text here first, then paste it into
CurseForge. It is written in the author's voice (the dyre-voice skill).

```markdown
RestedXP's targeting macro was the one part of RestedXP I still wanted, but it's one account macro that all my characters share, and it follows the guide, not my quest log. So I built my own. Dyre's Quest Targeting shows the quest you're focused on and keeps a targeting macro up to date with what that quest still needs. Press one button and it targets the mob or NPC and marks it, and you can add your own targets to a "hit list". It works best with Questie.

### What it targets
- **Your focused quest's mobs.** The macro looks for the mobs the quest still needs. When you finish an objective, DQT takes its mobs out and says so in chat, and you can turn off "Say targeting changes in chat" if you'd rather not see those lines.
- **Droppers and turn-ins.** With QuestieDB, which the CurseForge app installs with DQT, the macro also looks for the mobs that drop the quest's items and the NPC you turn the quest in to. With Questie too, DQT keeps the droppers with the best drop rates.
- **Smart targeting mode.** It's on by default and puts rare and named mobs first, then the droppers with the best drop rates, then the mobs you kill for the quest. Want a different order? Drag a target up or down in the Quest Target Box, and DQT keeps your order for that quest.
- **One objective.** Focus a single objective in Questie's tracker, and the macro targets only that objective.
- **Your hit list.** Add any mob you like. `/dqt add Goretusk` finds anything with a name like it, and `/dqt add_exact Great Goretusk` finds only that name. With no name typed, both add your current target. The macro always tries your hit list before the quest's mobs.

### What it does when it finds one
- **Markers.** It puts a skull on a mob and a green triangle on an NPC. You can pick other markers or turn marking off.
- **On a mob, also.** It can start attacking, or cast a spell you pick from your spellbook, such as a low rank you tag mobs with. The list shows harmful spells with a cast time of 1 second or less, and it never attacks or casts on an NPC.
- If it finds only a corpse, it marks nothing and gives you back the target you had before, so your party member or the mob you ran from never gets a marker.
- The game doesn't let AddOns change macros in combat, so DQT writes any change when combat ends.

### The Quest Target Box
The box shows your focused quest, what the macro looks for with drop rates, the names that didn't fit in the macro, and your hit list. The plus adds your target, and a Shift-click adds the exact name. With no target, the plus lets you type a name. Each name has a red X to remove it, and you can drag names up or down to change their order. All of this works in combat too.

Click a title to fold that part, or the button at the top right to fold or open everything. Ctrl-drag the header to move the box, or type `/dqt unlock`. In the settings you can pick its style, brown and gold or black and gold, and its width, height, text size, and opacity.

### Each character gets its own macro
Each character has its own macro, "! Target (DQT)", and its own hit list. If you're short of character macro slots, one setting uses a single account-wide macro instead.

### Follows your leveling guide too
DQT can follow your leveling guide's current step, not only your quest log. Each guide is optional, its setting is greyed out until you install it, and DQT never installs a guide for you.
- **Zygor Guides Viewer.** One press looks for the mobs and NPCs of every quest on the step, and on the sticky steps Zygor shows with it.
- **RestedXP.** DQT follows the current step and the sticky steps. It leaves RestedXP's own macro and arrow alone, and adds your hit list, your markers, and your spell or attack.
- **QuestTrail.** DQT targets the step its compass points at, plus the "on the way" objectives on your route, so you don't have to add those by hand. A player asked for this one.
- **OpenXP 1.x.** It works the same way as RestedXP. OpenXP 2.0 and later keep their data private, so DQT can't follow their steps and follows your focused quest instead.

A new step updates the macro. By default, the focus you changed last wins, whether that's a new guide step, Questie's tracker, or the game's quest log. To put one guide in charge, pick it under "Active guide". Its steps then drive the macro and Questie's focus, and the re-sync button on the box, or `/dqt resync`, takes you back to the guide's step.

### Questie and TomTom
- **Follow Questie's tracker focus** is on by default. DQT follows the quest you focus in Questie's tracker or in the game's quest log, whichever you set last.
- **Keep Questie's and the game's focus in sync** is off by default.
- **Point TomTom at the focused quest** is off by default. The TomTom arrow goes to the guide step's location when the step has one. Otherwise it goes to the nearest mob the macro looks for, or to the turn-in when the quest is done.

These settings are under "Integrations (Experimental)", and I mean experimental. DQT reads the other AddOns' data directly, so an update to one of them can break that part. If that happens, DQT follows your focused quest and the macro keeps working.

### Dyre's Toolkit
The Quest Target Box needs Dyre's Toolkit, and the CurseForge app installs it with DQT. Without it, the macro still works, and chat tells you once what to install. The toolkit gives all my AddOns one settings page, one way to move their frames, and a minimap menu. Your toolkit profile holds DQT's settings and the box's place and size, so you can copy them to another character. Your hit list and your spell stay with each character.

### Commands
- `/dqt` opens the settings.
- `/dqt list` lists what the macro targets, most wanted first, and why.
- `/dqt add [name]`, `/dqt add_exact [name]`, and `/dqt remove [name]` change the hit list, and `/dqt reset` clears it.
- Options > Key Bindings > Dyre's AddOns has keys to add your target, add it with its exact name, remove it, and re-sync with your active guide.
- `/dqt on` and `/dqt off` turn macro updates on or off.
- `/dqt unlock` and `/dqt lock` let you move the box and the frames of all my AddOns, as `/dyre unlock` does. `/dqt reset_box` puts the box back.
- `/questtargeting` does the same as `/dqt`, in case another AddOn uses `/dqt`.

### Talking to NPCs
The game doesn't let a macro talk to an NPC or click a quest object. Use the game's Interact key for that. Turn it on in Options, Controls, Enable Interact Key.

### Compatibility
DQT is for World of Warcraft: Forever 1.60.1, tested on build 70450. It also runs on Classic Era 1.15.9. Classic Era has no quest focus of its own, so DQT follows Questie's tracker focus there, and without Questie the macro and the box still keep your hit list.

WowUp 2.24.0 or later can install DQT from the repository URL. The GitHub releases carry the Forever data WowUp needs.

Let me know what you think!

Dyre's AddOns are free. If you enjoy them, you can support them on Ko-fi: https://ko-fi.com/dyre_janelle

Source and license (MIT): https://github.com/jbedworth/DyresQuestTargeting
```
