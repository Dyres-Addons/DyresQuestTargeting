# Changelog

Player-facing changes for each Dyre's Quest Targeting release, newest first. The
release builder puts the matching section at the top of each release's notes.

## 1.13.0
### Features

- New **Target nearby quest mobs** setting, off by default. Turn it on and the target button also looks for mobs from every other quest in your log when they're within 90 yards, about as far as a target key reaches. They come after your focused quest's mobs and your hit list, and the Target Box lists them under "Nearby, from your other quests". It needs Questie, which knows where the mobs are. Thanks to CookieCurse on CurseForge for the idea!
- New **Show nameplates farther away** setting. Turn it on and nameplates show out to 80 yards instead of 41 or 45, so the target button spots quest mobs from farther away. With Dyre's Toolkit 2.28.0 or later it's the toolkit's own switch, so you set it once for all of Dyre's AddOns.

## 1.12.0
### Other changes

- "Ping targets" and "Fade in combat" are now on by default. I turned them on once for everyone, so if you'd rather not have them, switch them off in `/dqt` and they'll stay off.

## 1.11.3

### Features

- With Polestar, the target button now also looks for the mobs of "While you're here" lines that collect an item, such as Fine Moonstalker Pelt. Before, it only took the lines that kill a mob.

### Fixes

- "Ping targets" now pings quest NPCs too, with an "on my way" ping. Before, the button pinged only mobs, with an attack ping, and NPCs got no ping at all.

## 1.11.2
### Fixes

- With Zygor, the target button now finds mobs and NPCs on games that aren't in English. Before, DQT looked for the English name from Zygor's guide, so on a French game it missed NPCs like Auld Stonespire that Zygor's own buttons found. Now it uses the same name Zygor does, in your game's language. Thanks to yshinar on CurseForge.
- DQT now asks your game for a mob's or NPC's name whenever your game knows it, for example once you've seen it nearby. On games that aren't in English, it often used QuestieDB's English name before, which the target button couldn't find. This works for quests you focus and for every guide.
- With Polestar set to show a different language than your game, DQT no longer uses Polestar's names, which the target button couldn't find. It asks your game for the name instead, then QuestieDB, then the step's own text.
- With "Point TomTom at the focused quest" on, picking a guide under "Active guide" or pressing Re-sync now moves the TomTom arrow to that guide's step right away. Before, the arrow stayed on the old guide's step.

## 1.11.1

### Features

- New "Keep my target in combat" setting, right under "On a mob, also" (on by default). In a fight, if you already have a living enemy targeted, pressing the target button now leaves it alone, so you don't lose your target or pull a second mob by accident. Out of combat, or once your target is dead, the button works as before. Turn it off if you want the old way. It takes a little room on the button, so each press can look for one name fewer.
- New "Fade in combat" setting, right under "Target button opacity" (off by default). Turn it on and the target button and the Target Box fade to 20% while you're in a fight, so they stay out of your way. Put your mouse over either one to see it again, and the button still shows at 80% while it glows. Both go back to your opacity once combat ends.
- The tooltips on the Target Box's add (+), clear, and re-sync buttons now show the key you bound to each one.

### Fixes

- DQT does much less work when lots of nameplates are up at once, like in Orgrimmar or Stormwind. Before, every nameplate that came or went made DQT check every nameplate again. Now it checks only the one that changed. The glow and the target button work the same as before.
- The key you bound to the target button now shows in bold in its bottom-right corner, where the icon is dark, so it's easier to read.

## 1.11.0

### Features

- New "Ping targets" setting, right under the marker choices (off by default). Turn it on and the target button also pings the mob or NPC it finds, so your group sees where it is. The "! Target (DQT)" macro pings too. Classic Era has no pings, so there it's greyed out.
- DQT can follow Polestar too. Turn on "Follow Polestar's current step (Experimental)" under "Integrations" (it's on when Polestar is installed), and the target button looks for the mobs of Polestar's current step, then the mobs of its "While you're here" lines. On a step with no mobs, it looks for the quest's NPCs. Pick "Polestar" under "Active guide" to put it in charge. While Polestar leads, DQT leaves TomTom to Polestar.

## 1.10.0

### Features

- The target button lights up when a mob you want is close (its nameplate shows, or your mouse is over it), and out of combat the next press goes for that one first. The Target Box still shows your list in your order. Even with "Target button opacity" turned all the way down, a lit-up button shows at 80%. Turn on enemy nameplates (V) to get the most out of it.
- The target button reaches your whole list again. The game only runs a few names per press, so each press now tries the next set of names, and it starts over at your most wanted after it finds one. Keep pressing and it works through everyone you're after.
- With "Target with" set to "Both", the Target Box shows the names the macro misses under "Not in the macro". The button still looks for them.

## 1.9.2

### Features

- The macro is back as an option, because a player asked for it. Pick "Target with" at the top of DQT's settings: "Button" (the default), "Macro", or "Both". The macro is "! Target (DQT)" again, a character macro you put on an action bar. It holds about 3 targets, the same as the button. With only the macro, the button hides and the Target Box shows what fits in the macro. Switch back to the button and DQT deletes its macro.
- "Target button opacity" sits under "Target button size". Set it anywhere from 0% to 100% (80% to start). The button always shows at least 80% when your mouse is over it, and fully while you move it with `/dqt unlock`, so you never click it blind.

### Fixes

- The target button now marks and attacks every time. Before, a long target list cut off the marking, the "On a mob, also" spell or attack, and the go-back to your old target, because the game only runs the first 256 letters of a button's text. I measured that limit in the game, so the button now holds about 3 targets, the same as the macro, and the Target Box shows the rest under "Not targeted (no room)" instead of listing names the button never looked for.

- With "Keep Questie's and the game's focus in sync" on, a quest you pick in the game's quest log or on the map now shows "(Focus)" in the Target Box, not "(Questie)". The targeting was already right; only the label was wrong.

## 1.9.0

### Features

- The target button replaces the "! Target (DQT)" macro. It targets and marks what your quest needs, with room for about four times as many names, and it doesn't take up a macro slot or an action bar slot. Set its key right on DQT's settings page under Key Bindings, and the button shows that key. A controller can press it through that key too. Move it on its own with `/dqt unlock`.
- The target button goes for a live mob over a corpse. It looks for your most wanted name first and stops at the first live one it finds, so a dead mob higher on the list no longer hides a live one further down.
- The first time the target button shows, it sits right next to your Target Box, wherever you put the box, instead of at a fixed spot. It's snapped to the box, so a Shift-drag moves both. `/dqt reset_box` puts it back beside the box too.
- Right-click the target button to add your target to the hit list, and Shift-right-click it to take your target off. Both work in combat.
- DQT's settings page now has a Key Bindings section with all of DQT's keys: the target button, add to the hit list, add the exact name, remove, re-sync, and a new one that clears the whole hit list. No more digging through the game's Key Bindings.
- The Target Box shows any name the button has no room for under "Not targeted".

### Other changes

- The "! Target (DQT)" macro is gone. I played for hours with the target button alone, and its key works from a keyboard or a controller, so the macro wasn't worth a slot anymore. The first time you log in after updating, DQT deletes its old macro once (only that exact name) and tells you so in chat. "Use an account-wide macro" is gone with it.
- The Integrations settings aren't marked experimental anymore: they've proven they work well. I also tidied the settings page: marking is now "Mark targets", the box is now the "Target Box", and the size sliders have no Reset buttons, since each slider's gold tick already marks its default.
- The on/off switch is gone from the settings page, since it was more confusing than useful. `/dqt off` and `/dqt on` still work, and if targeting is off when you log in, chat tells you how to turn it back on.

## 1.8.3

### Other changes

- DQT's key bindings moved from the AddOns list to their own "Dyre's AddOns" section under Options > Key Bindings, with the other Dyre's AddOns. Keys you already bound stay bound.

## 1.8.2

### Fixes

- The macro no longer marks or attacks your old target. When it found only a corpse, it went back to the unit you had targeted before and put a marker on it: a green triangle on a party member, or a skull on a mob that was not a quest mob. It still goes back to that unit, but now marks and attacks only a live mob or NPC it found.

## 1.8.1

### Features

- "Say targeting changes in chat" in the settings (on by default). Turn it off to hide the chat lines that say the focused quest changed or that a finished objective's mob left the macro. Errors, problems, and replies to your own commands still show.

### Other changes

- `/dqt debug` now shows the client's language and the language QuestieDB gives names in. On a client that is not English, a mob QuestieDB has no translation for keeps its English name, and the macro then cannot find it by that name.
- OpenXP support is for OpenXP 1.x only. OpenXP 2.0 is a new AddOn that keeps its data private, so DQT cannot read its steps, and "Follow OpenXP's current step" stays greyed out with it. The setting's tooltip now says so. DQT then follows your focused quest (the game's quest log, or Questie's tracker) instead.

## 1.8.0

### Features

- With OpenXP, the free leveling guide based on RestedXP's: the macro can target the mobs and NPCs on OpenXP's current and sticky steps, as it does for RestedXP. "Follow OpenXP's current step" in the settings, on by default, greyed out without OpenXP. OpenXP is also a choice under "Active guide", and "Point TomTom at the focused quest" follows its step's location. With RestedXP and OpenXP both loaded, the newest step wins, unless you choose one under "Active guide". Experimental: it reads OpenXP's own data, not a public API, so an OpenXP update can stop it; the macro keeps working.

### Other changes

- The login message follows Dyre's Toolkit's "Welcome messages at login" switch (Toolkit 2.14.0 or later). Errors still show.

## 1.7.1

### Fixes

- Zygor and RestedXP: the mobs of a sticky step now come before the current step's in the macro. Before, a sticky rare such as Anaya Dawnrunner was the first name left out when the macro was full.
- Smart targeting mode now puts rare and named mobs first on Zygor, RestedXP, and QuestTrail steps too. The other names keep the guide's order.
- A name under "Not in the macro" in the Quest Target Box can now be dragged up into the targets.

## 1.7.0

### Features

- Drag a quest target up or down in the Quest Target Box to change its priority, as with the hit list. DQT keeps your order for that quest until it leaves your quest log.
- "Smart targeting mode" (on by default): the macro now wants rare and named mobs first, then the mobs that drop the quest's items (highest drop rate first, across all of the quest's items), then the mobs you kill for it. Turn it off for the quest's own order. An order you drag wins over both.

## 1.6.1

### Fixes

- Clients in other languages: "On a mob, also" now lists each rank of a spell (such as "Rang 3" in French) and casts it with the client's own words.
- Clients in other languages: a kill objective now targets its mob when Questie's database does not know it, using the client's own objective text (such as "Condor : 0/8 personnages tuÃ©s" in French).

## 1.6.0

### Features

- DQT's settings and the Quest Target Box's place, size, and style are now part of your Dyre's Toolkit profile: copy them from another character, or export and import them, on Dyre's Toolkit's settings page. They apply at once, with no reload. Your hit list and your "On a mob, also" spell stay with each character. This needs Dyre's Toolkit 2.10.0 or newer; with an older one, DQT works as before.

## 1.5.0

### Features

- "Active guide" in the settings: choose which focus drives the macro. Most Recent Focus (the default) works as before. Choose Questie to follow your quest focus only, or Zygor, RestedXP, or QuestTrail to follow that guide's step: each new step then also focuses its quest in Questie's tracker, and the quest Questie focuses by itself when you accept a quest no longer takes the macro away from your guide. A quest you focus yourself wins until the guide's next step. Experimental: it uses the guides' and Questie's own code, not a public API.
- Re-sync with your active guide: a button on the Quest Target Box header, `/dqt resync`, and a key binding take the macro and Questie's focus back to the guide's current step.

## 1.4.1

The QuestTrail support is new and in beta. Please tell us how it works for you, and what goes wrong, in the comments on CurseForge or in an issue on GitHub.

### Features

- With QuestTrail (beta): the macro can target the step QuestTrail's compass points at (that objective's mobs, the turn-in, or who gives the quest) and its "on the way" objectives, the camps its route walks through. "Follow QuestTrail's current step" in the settings, on by default, greyed out without QuestTrail. With "Point TomTom at the focused quest", the TomTom arrow goes where QuestTrail's compass goes. Experimental: it reads QuestTrail's own data, not a public API, so a QuestTrail update can stop it; the macro keeps working.
- With QuestTrail loaded, the TomTom waypoints DQT sets no longer take over QuestTrail's compass.
- Key bindings for the hit list: add your target, add it with its exact name, or remove it. Find them under Options > Key Bindings > AddOns > Dyre's Quest Targeting.

## 1.3.0

### Features

- With Zygor Guides Viewer: the macro can target the mobs and NPCs of the guide step Zygor shows, for every quest of the step and of the sticky steps shown with it. "Follow Zygor's current step" in the settings, on by default, greyed out without Zygor. The focus you change last wins: Zygor's new step, Questie's tracker focus, or the game's. A travel or text step leaves your quest focus in charge. The box header and `/dqt list` say "(Zygor)". Experimental: it reads Zygor's own data, not a public API, so a Zygor update can stop it; the macro keeps working.
- With RestedXP: the same for the names on its current and sticky steps. "Follow RestedXP's current step" in the settings, on by default, greyed out without RestedXP. RestedXP's own macro and arrow are left alone. Experimental: it reads RestedXP's own data, not a public API, so a RestedXP update can stop it; the macro keeps working.
- The settings for other AddOns (Questie, Zygor, RestedXP, TomTom) are now together under one heading, "Integrations (Experimental)", which was "Questie Synchronization". Your choices stay as they are.
- "Point TomTom at the focused quest" also follows Zygor's and RestedXP's steps: when the step has a location, the arrow goes there and moves on with the guide's next waypoint. Otherwise, with Questie, it goes to the nearest of the step's mobs and NPCs. It does not move at login. With a guide, this setting no longer needs Questie for a step's location.

### Other changes

- QuestieDB is now its own CurseForge project, and the CurseForge app installs it with DQT, as it does Dyre's Toolkit.
- DQT now loads also when Dyre's Toolkit is missing, and says once in chat to install it; without it, the macro works but there is no Quest Target box.

## 1.2.0

### Features

- WoW Classic Era and Anniversary: the game has no quest focus there, so DQT follows Questie's tracker focus. Without Questie, quest targeting is off, but the macro and the box still keep your hit list; chat says so at login.
- The Quest Target box shows also with no focused quest, with a line on how to focus one, so you can always change the hit list from it.
- With no target, the hit list's plus opens a small box under the Quest Target box to type a mob's name (Shift-click for the exact name). It never opens in combat.
- On those clients, "Follow Questie's tracker focus" shows on and greyed (it is the only focus), "Keep Questie's and the game's focus in sync" is greyed (nothing to sync), and the "On a mob, also" list reads your spellbook there too.

## 1.1.1

### Other changes

- Without Questie, "Follow Questie's tracker focus" and "Keep Questie's and the game's focus in sync" are greyed out in the settings; without Questie and TomTom, so is "Point TomTom at the focused quest". Their tooltips say what they need, and they keep their values, so they work again once the AddOn is installed.
- Size sliders are labeled without "(%)": their values already show the % sign.

## 1.1.0

### Features

- The Quest Target box shows your focused quest in its header ("(Questie)" or "(Focus)"), the objective you focused in Questie, what the macro looks for (most wanted first, with each quest item and its drop rate in its own column), the names left out of the macro, and your hit list. Hover over a cut-off row to read all of it.
- Change the hit list from the box: drag a name up or down to change its priority; a red X removes a name; in the footer bar, which always shows (with the hit list's count), the plus adds your target (Shift-click for the exact name) and the red X clears the list. They work in combat too; the macro updates when combat ends.
- Click a title to fold or open its part: the quest's name in the header, a section title, or "Hit list" in its bar; the plus or minus at the header's right end folds or opens everything. The box grows and shrinks to fit, keeping its top edge. "Start the quest targets folded" (off by default) and "Start the hit list folded" (on by default) decide how it starts at login.
- The box is a rounded panel with a thin gold edge and a darker rounded header; "Style" picks brown and gold (the default) or black and gold. Ctrl-drag its header to move it without unlocking, or move it with `/dqt unlock` and `/dqt lock` (the same as `/dyre unlock` and `/dyre lock`), or put it back with `/dqt reset_box`. Its width, maximum height, text size, and opacity are settings, and the box size and text size are independent. "Show the Quest Target Box" turns it off. It hides when there is nothing to show, and lets clicks through except on its icons, header, and section titles.

### Other changes

- Dyre's Toolkit 2.0 or later is now required (the CurseForge app installs it). With an older toolkit, the macro still works, without the box, and chat says to update it.

## 1.0.0

The first full release for WoW: Forever, no longer marked beta: it was play tested on the Forever beta client 1.60.1, build 70450. CurseForge now offers it as a release, so the app updates it and installs what it needs for every player.

- The CurseForge app installs Dyre's Toolkit with DQT. Questie and TomTom are listed as optional: DQT works best with both.

## 0.1.2-beta

- Joins Dyre's Toolkit, when it is installed: the settings move under Options > AddOns > Dyre's AddOns, the toolkit's minimap menu opens them, and the in-game AddOn list shows DQT under Dyre's Toolkit. The CurseForge app installs the toolkit with DQT.
- Without Dyre's Toolkit, DQT works as before, and chat says once at login where to get it.
- A spell you pick for "On a mob, also" now uses `/use` instead of `/cast` in the macro: it casts the same spell, one letter shorter, so a little more room is left for names.

## 0.1.1-beta

- Settings dropdowns (markers and "On a mob, also") show their own choice, even after you open another AddOn's sound picker, such as one from Dyre's Sounds 0.1.0.

## 0.1.0-beta

First beta for WoW: Forever.

- The character macro "! Target (DQT)" follows your focused quest. Each character gets its own macro. Press it to target the nearest mob or NPC the quest still needs and mark it: a skull on a mob, a green triangle on an NPC.
- It follows the quest you focus in the game's quest log or map, or in Questie's tracker (a setting), whichever you set last. A Questie objective focus targets only that objective. Chat says when the focused quest changes.
- Kill objectives come from the quest log. With QuestieDB installed, it also finds the mobs that drop the quest's items and the NPC you turn the quest in to. With Questie too, it picks the six best droppers by Questie's drop rates, and `/dqt list` shows each rate.
- Finished objectives leave the macro by themselves, and chat says so. In combat, the macro updates when combat ends.
- Your hit list: `/dqt add` and `/dqt add_exact` add any mob (similar names or the exact name), saved per character; `/dqt remove` and `/dqt reset` take them off. `/dqt` reads macro conditions, so `/dqt [mod:shift] remove; add` works in a macro of your own.
- Settings: which markers to use, or no marking; and what to do on a mob: nothing, start attacking, or cast a harmful spell of 1 second or less that you pick from your spellbook. `/dqt on` and `/dqt off` stop or start updating the macro.
- `/dqt` opens the settings. `/dqt list` lists what the macro targets, most wanted first, and why, and which names did not fit in the macro's 255 letters.
- Short of character macro slots? "Use an account-wide macro" (off by default) keeps one account macro instead. Not for playing two characters at once.
- With Questie, two experimental settings (off by default; use with caution): keep Questie's and the game's quest focus in sync, and point the TomTom arrow at the nearest of the mobs the macro looks for, moving it as objectives finish.
