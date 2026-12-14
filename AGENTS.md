# Agent Guidelines

## Project purpose and scope

Dyre's Quest Targeting (DQT, `/dqt`) is a World of Warcraft: Forever AddOn
that keeps one secure target button up to date with the quest you are working on.
It began as the one RestedXP (RXP) feature the author still wanted, built from
Forever's own quest journal instead of a guide; since 1.3.0 it can also follow
a Zygor or RestedXP step, since 1.4.1 a QuestTrail step, and since 1.8.0 an OpenXP step. Keep this feature set; do not add speculative features
or frameworks without agreement.

Naming (author-approved): the title starts with "Dyre's", so players can find
all of the author's AddOns by searching for it ("Forever" matched too much).
The apostrophe is only in the title: the folder, TOC, saved variables, and
globals use `DyresQuestTargeting`. Commands `/dqt` and `/questtargeting`, chat
prefix `DQT:`. Listings say plainly that it is for WoW: Forever.

### The targeting text (built; author-approved design)

- The button by default (author, 2026-11-28, 1.9.0): 1.9.0 removed the
  "! Target (DQT)" macro and its settings ("Target with", `db.targetMode`; "Use an
  account-wide macro", `db.accountMacro`). Dyre's reasons: a controller presses
  the target button through its key binding, so no one needs an action bar slot;
  and he played about 4 to 5 hours with the button alone. In this file, "the
  macro" in older sections means the targeting text (`DQT.BuildMacro`, kept by
  name).
- "Target with" is back as a choice (Dyre, 2026-11-29, after the first player
  asked on CurseForge for the macro: "Fine."): `db.targetWith`, "button" ("Button", the
  default), "macro" ("Macro"), or "both"; first on the settings page. Plain
  labels and a tooltip with no capacity claim (Dyre, 2026-11-29: "drop the 'we
  can do more with the button' claims from the UI until we sort this out"; the
  labels were "Button (recommended)" and "Macro (limited)"). The same in every
  other UI line, the README, and the listing. A new key, so a choice saved before 1.9.0 (`targetMode`,
  still dropped) does not come back: everyone starts on the button. Part of the
  profile. The macro is the character macro "! Target (DQT)" (`DQT.MACRO_NAME`,
  icon 132177), made with `CreateMacro` when missing (a full character list:
  one chat line), edited only when its text changes, out of combat only (in
  combat `FlushTargets` writes it at `PLAYER_REGEN_ENABLED`). No account macro:
  the account switch stays gone. Its text is `BuildMacro(targets, db,
  DQT.MACRO_LIMIT)`, 255 letters, in the button's live-first form (same behavior
  as the button, fewer names). Measured with real quest names and the default
  markers (tests/run.lua "macro capacity"): 3 typical names with no opener or
  `/startattack`, 2 with a 40-letter spell, 4 short names; the button (256)
  holds the same (`DQT.MACRO_TARGETS_ESTIMATE` 3, checked by the test, not in
  the UI). The tooltip: "Target with the target button, the "! Target (DQT)"
  macro, or both. You put the macro on an action bar from the Macros window
  (/macro)." With "macro"
  only, the targeting is built at the macro's limit, so the box's "Not targeted
  (no room)", `/dqt list` ("The macro looks for"), and the hidden button's key
  all hold what the macro holds; with "both", they show the button's, and the
  macro gets its own shorter text. Switching to "button" deletes the macro by
  exact name in the character's macros (`DQT.WriteMacro(nil)` after a rebuild
  that wanted it; out of combat), with one chat line; a "button" login deletes
  nothing. Choosing "macro" or "both" sets `db.oldMacroRemoved`, and
  `RemoveOldMacros` marks itself done without deleting while the macro is
  chosen, so the one-time delete never takes the player's chosen macro (tests).
  The login line names the macro when only the macro is chosen.
- The old macro is deleted once (`DQT.RemoveOldMacros`; Dyre: "delete it once
  and tell once"): at the first rebuild after login, out of combat (in combat it
  waits for `PLAYER_REGEN_ENABLED`, `FlushTargets`), by exact name only, "! Target
  (DQT)" and the pre-release "! Quest Targets", in the character's macros, and in
  the account's when this character had `accountMacro` on (SanitizeDB turns it
  into `db.removeAccountMacro`). One chat line, `DQT.MACRO_GONE_TEXT`, when one
  was deleted; nothing when none was there. Then `db.oldMacroRemoved` is set, also
  when none was there, so a macro of that name made later is the player's own.
  Both keys are character keys of the profile. `DeleteMacro` is the call
  Blizzard's own Macro window makes (Blizzard_MacroUI.lua `MacroFrameMixin:
  DeleteMacro`), insecure code, so it is not protected out of combat; the delete
  is not confirmed in client. SanitizeDB drops `targetMode`, `showButton`, and
  `accountMacro`, also from an old profile. The chat line also says how to get
  the macro back ("Target with").
- Rewritten only out of combat and only when the text changes. Text asked for
  in combat waits for `PLAYER_REGEN_ENABLED`. Quest events come in bursts; one
  rebuild 0.2 s after the first covers each.
- Text, in order: `/cleartarget`; one line per name, most wanted first, each
  after the first as `/targetexact [noexists][dead] Name` (see "The target
  button"); the marker line; the opener line; `/targetlasttarget [dead]`. The
  go-back line is last (author, 1.8.2, as RestedXP's macro: a player reported
  marks on an ally and on a mob that was not a quest mob): after `/cleartarget`,
  the last target is the player's own, so a corpse brought it back, and a marker
  after the go-back line marked it. Now the marker and opener see only the unit
  found, and `nodead` skips a corpse. At most `DQT.BUTTON_LIMIT` (256) letters:
  when full, the least important names are left out, and `/dqt list` says which.
  With no names, a `//` comment says so. The button's icon is file ID 132177,
  "Hunter Marksman" (author's pick).
- Markers (author-approved): one line, `/tm [harm,nodead] !8;
  [exists,noharm,nodead] !4`, skull on a mob and green triangle on an NPC
  (there is no arrow marker: `MAX_RAID_TARGETS_USER` is 8). `!` keeps a second
  press from toggling the mark off. `noharm` rather than `help`, so neutral
  NPCs count; `exists`, because with no target `noharm` is true and `/tm`
  answers "You can't do that right now" (found in client). Each marker is
  a setting (None to Skull), and "Mark targets" (author, 2026-11-28, renamed from
  "Mark what the target button finds"; the tooltip stays) turns the line off (for
  purists). Never mark from AddOn code: `GetRaidTargetIndex` is secret.
- Ping (Dyre, 2026-11-30: "add ping to the marked target for DQT, make it an
  option users can turn on just below the target mark choices"): "Ping targets"
  (`db.ping`, default on, part of the profile), right after "Marker for NPCs". Both
  default on since Dyre, 2026-12-07 ("let's enable 'Fade in combat' and 'Ping targets'
  by default"; then "Switch on once"): they shipped off, and SanitizeDB saved false for
  every player, so a choice cannot be told from the old default. `db.switchedOn` (a
  number, `DQT.SWITCH_ON_VERSION` 1, part of the profile) turns both on once per saved
  table, with no chat line; after that the player's choice stays (tests).
  One line after the marker line, before the opener: `/ping [@target,harm,nodead]
  attack; [@target,exists,nodead] onmyway` (`exists`: with no target `nodead` is true).
  Two types (Dyre, 2026-12-04: with no type a friendly NPC got no ping; Dyre asked
  for "go here" on an NPC, and this line "works perfectly" in client): Attack on a mob, On
  My Way on an NPC. The type words are parsed in C (Enum.PingSubjectType), not in the
  source; not checked on other languages' clients. `/ping` is the client's command
  (SLASH_PING1, SLASH_PING2), handled in C and passed to Blizzard_PingManager.lua
  `PingManager:SendMacroPing`, which pings the unit's GUID with
  `C_PingSecure.SendUnitPing` (SecureOnly, so AddOn code cannot ping; the button's
  press can). `DQT.PingCommand` takes the shorter of the client's two words (koKR
  has no English "/ping"). Classic Era has no SLASH_PING (Ketho
  GlobalStrings, classic_era): no line, and the setting is greyed out. Cost: 68
  bytes per group, so about one or two names fewer per group. `MaxNameLength` allows
  for the 1.11.0 line only (30 bytes, `PING_RESERVED`): counting all 68 would drop it
  from 66 to 28 letters and lose longer saved hit list names at load, as for the stop
  line; so with every option at its longest, a long name can be left out. Independent of "Mark targets".
  Not confirmed in client: a ping solo, from the key binding, and in a raid
  without lead (the client may refuse with "Can't ping this.").
- Keep my target in combat (Dyre, 2026-11-30: "Yes, build it", 1.11.1; the idea from
  Next and Polestar, which keep a live target in combat): `db.keepTarget`, default on
  (my reason: a press in a fight cleared the live target and took the first listed mob
  found, and with an opener that pulled a second mob; Next and Polestar both keep the
  target), part of the profile, right after "On a mob, also". On, each set (and the
  "! Target (DQT)" macro) starts with `/stopmacro [combat,exists,harm,nodead]`
  (`DQT.KEEP_CONDITIONS`), before `/cleartarget`: in combat with a live hostile target
  the press runs nothing (no marker, ping, or opener). 39 bytes per set; off, none.
  The wrap holds the set (attribute `dqt-keep`, set out of combat with the groups):
  its pre-snippet reads the same conditions with `SecureCmdOptionParse` and returns
  nothing, so the post-snippet does not run and `dqt-next` stays (tests). The reset
  after a hit and found mob first are unchanged. `MaxNameLength` leaves the stop line
  out (66 letters, as in 1.11.0): counting it would make it 27 and drop longer saved
  hit list names at load (SanitizeAdded); so with every option at its longest and this
  one on, a name over 27 letters can be left out ("Not targeted (no room)"). Not
  confirmed in client.
- Opener (author-approved): "On a mob, also" is Nothing (default), Start
  attacking (`/startattack [harm,nodead]`), or a spell picked from a list of
  active spellbook spells, `/use [harm,nodead] Name(Rank N)` (author's rule:
  `/use`, not `/cast`, in every Dyre's AddOn macro: one letter shorter; with
  no item of that name it casts the spell), each rank
  up to the one the spellbook shows. The rank is the spellbook's own subtext
  ("Rank 3", "Rang 3", "等级 3"; 1.6.1, Dyre: "Yes, fix all six"): its one
  number gives the rank, and the macro uses the client's words with that number
  changed. Only harmful spells
  (`C_Spell.IsSpellHarmful`) that cast in 1 second or less
  (`C_Spell.GetSpellInfo(...).castTime`, ms) are listed, checked per rank
  (author-approved); without those APIs, every spell. Never on an NPC. A saved spell the
  spellbook no longer shows stays in the list. Spell names are at most 40
  letters.
- Interact cannot be done by a macro or AddOn code (no slash command, no
  secure action type; `INTERACTTARGET` is only a key binding). The README
  points at the game's Interact Key. `/targetexact` cannot find objects.

### Names (built)

- Classic Era and Anniversary (author, 1.2.0: "fall back to [Questie's
  focus] in classic and only not initialize if both are unavailable"): those
  clients have no C_SuperTrack or SUPER_TRACKING_CHANGED (their source uses it
  only in the Cata and Mists map files), no C_QuestLog.GetLogIndexForQuestID,
  IsComplete, or GetTitleForQuestID, and no C_SpellBook functions. DQT follows
  the game's focus (`DQT.HasGameFocus`) or Questie's tracker focus
  (`DQT.QuestieFocusAvailable`: QuestieLoader and TrackerUtils.FocusQuest).
  With neither (Classic without Questie), DQT still starts (author: "still
  useful for manually maintained hit-list mobs"): quest targeting is off, the
  target button keeps the hit list, one chat line at login says so, the box header
  reads "No quest focus: install Questie", and `/dqt list` says the same. Without the game's
  focus, Questie's is the only one: "Follow Questie's tracker focus" shows on
  and greyed (its saved value is ignored), the sync is greyed and does
  nothing, and SUPER_TRACKING_CHANGED is not registered (an unknown event is
  an error). Core's `DQT.QuestLogIndex`, `QuestTitle`, and `QuestComplete`
  use C_QuestLog where present, else GetQuestLogIndexByID (0 when absent) and
  GetQuestLogTitle (the sixth return is 1 when complete). The opener list
  falls back to GetNumSpellTabs, GetSpellTabInfo, GetSpellBookItemName
  ("Rank N"), and IsPassiveSpell. QuestieDB on Era ships QuestieDB_Vanilla.toc
  and QuestieDB_TBC.toc with contract 4 (Era's Questie uses LibQuestieDB
  too), so the same reads are used; a missing or older contract falls back to
  kill objectives as everywhere. The TOC lists Interfaces 16001 and 11509
  (one package, uploaded for Forever and Classic Era); Anniversary is not
  listed (players tick "Load out of date AddOns").
- A guide's step is a focus too (1.3.0); see "With Zygor Guides Viewer" and
  "With RestedXP".
- Only the focused quest counts (author-approved): the game's (the
  super-tracked quest, `C_SuperTrack.GetSuperTrackedQuestID`,
  `SUPER_TRACKING_CHANGED`) or Questie's tracker focus (author-approved: read
  both, because Questie hides the game's tracker by default). Questie's is
  `Questie.db.char.TrackerFocus`, a quest ID or "questID objectiveIndex"; it
  fires no event, so `TrackerUtils` (through the global `QuestieLoader`) has
  `FocusQuest`, `FocusObjective`, and `UnFocus` hooked with `hooksecurefunc`.
  The most recent change wins; at login, Questie's when set. The game's
  counts as changed only when its quest changes (the event also fires for map
  pins), outside loading (until 2 s after `PLAYER_ENTERING_WORLD`), as a
  guard against the game restoring its focus; that restore is not confirmed in
  client. Found in client: RestedXP sets the game's focus from its guide steps
  (`C_SuperTrack.SetSuperTrackedQuestID`, also with its window hidden), which
  made the game's focus keep beating Questie's; with RXP disabled, the focuses
  behaved as designed. An objective
  focus targets only that objective. This reads Questie's private data, not a
  public API: a Questie update can change it, and DQT then falls back to the
  game's focus. Not the tracked (watched) quests.
- Quest names always use `/targetexact` (author-approved, no setting).
- Unfinished objectives, in this order (most important first; the macro lists
  them the other way, as its last line wins):
  - "Smart targeting mode" (`db.smartOrder`, default on; author-named; author, 1.7.0: "1) named/
    rare or npc targets (kill, talk, or gather) go first 2) gather quest mobs
    sorted by drop rate (highest on top) 3) kill quest mobs 4) everything
    else"): rare or named mobs (`IsRare`: QuestieDB `Npc.rank` 2 rare elite, 3
    boss, or 4 rare, or 1 to 3 spawn points in `Npc.spawns`; none known is not
    rare), then every item's droppers together by drop rate (no rate after
    them), then kill targets, then the rest; ties keep the quest's order.
    QuestieDB gives no order for a quest's objectives (checked, 1.7.0). A
    guide step (Zygor, RestedXP, QuestTrail) keeps its guide's order, except
    that its rare or named mobs go first (`RareFirst`; author, 1.7.1: "in smart
    mode, put the named first"). Off: the quest's own order, the first
    objective most important, each item's droppers by rate.
  - A player's order (author, 1.7.0: "allowing the user to set whatever order
    they want"): dragging a target row in the box saves the whole order of the
    quest's names, most wanted first, in `db.targetOrder[key]` (`TargetOrderKey`:
    the quest ID, or a guide step's own key, as a string). It wins over both
    (`ApplyTargetOrder`, after the quest's targets are built); names it does not
    list keep their place before the listed ones. Kept per character
    (`characterKeys`), repaired on load, and pruned at the next drag (not at
    login, when the log may not be loaded): another guide step's, or a quest no
    longer in the log.
  Kill
  objectives (`monster`): the client's text gives the name, read with the
  client's own formats (1.6.1): `QUEST_MONSTERS_KILLED`, then
  `QUEST_OBJECTS_FOUND`, turned into Lua patterns (pattern characters escaped,
  the name is argument 1, `%d` any number, "|4one:many;" each word, a no-break
  space as a space). Classic's enUS is "%s slain: %d/%d", mainline's "%2$d/%3$d
  %1$s slain", frFR's "%1$s : %2$d/%3$d |4personnage tué:personnages tués;"
  (Ketho/BlizzardInterfaceResources GlobalStrings; the pinned wow-ui-source has
  no GlobalStrings). Text in neither format, or no globals: the English "X
  slain: 0/8" or "0/8 X slain" is stripped, other text kept. Item objectives: no
  client source.
- "Follow Questie's tracker focus" (`db.questieFocus`, default on; author-
  approved): off ignores Questie's focus. Without Questie installed, DQT
  follows the game's focus only, and without QuestieDB targets kill
  objectives only; both are tested.
- QuestieDB, when loaded (author-approved: use it if installed; do not build
  our own database): `LibQuestieDB.RequireContract(4)`, then
  `Quest.objectives` (creature entries matched to an objective by NPC name or
  text; shared kill-credit entries give up to 3 NPCs), `Item.npcDrops` for item
  objectives (matched by item name), and, for a complete quest,
  `Quest.finishedBy` (up to 2 turn-in NPCs). An older contract is not used.
  NPC names containing "UNUSED" (QuestieDB placeholders) are skipped.
- The client's own NPC names (Dyre, 2026-12-01: "yes, build option 2", after
  yshinar's frFR report): `DQT.ClientNpcName(id)` reads the first line of the
  creature's tooltip, `C_TooltipInfo.GetHyperlink("unit:Creature-0-0-0-0-<id>-0")`
  (TooltipInfoDocumentation: SecretArguments AllowedWhenUntainted; the link is DQT's
  own text), as Zygor's Localizers.lua does. Only creatures the client knows (seen or
  cached) answer; found names are kept for the session, misses asked again at a later
  rebuild; a secret, empty, or "Retrieving" line is no name. Order: QuestieDB NPCs
  (the client's name, else QuestieDB's; kill objectives match the text on either),
  Zygor (its translation, the client's, then the rules below), Polestar (its name while
  Native, the client's, QuestieDB's, the goal's text). RestedXP keeps
  `GetCreatureName`. Without C_TooltipInfo (not checked on Classic Era), nothing
  changes. Item names are not translated (QuestieDB's item names are matched to item
  objectives as before).
- The best droppers (author-approved): with Questie loaded, each item's
  droppers are ranked by Questie's drop rate (`QuestieDB.GetItemDroprate`,
  its tooltip data: a Questie correction, then private-server, then Wowhead;
  on Forever, the Classic tables), and the best 6 are kept, the best last so
  it wins and is the last left out. Without Questie or rates, QuestieDB's
  order. `/dqt list` shows each dropper's rate; `/dqt debug` lists every dropper.
  Not the raw `LibQuestieDB.Support` tables: merging them would copy
  Questie's logic.
- The hit list (author's name for it; saved as `db.added`): `/dqt add [name]`
  writes `/tar Name`
  (similar names), `/dqt add_exact [name]` writes `/targetexact Name`. With
  nothing typed, the target's name (checked with `issecretvalue`; secret in
  some combat cases); with no target, nothing changes and DQT says so. Each
  keeps its kind; adding it again with the other command switches it.
  `/dqt remove [name]` removes one, `/dqt reset` all (quest names stay). Saved
  per character, newest last, at most 20; they go after the quest's names, so
  they win. A name with `;` or a line break, or too long to fit with every
  fixed line and the longest opener, is refused.
- A change of focused quest (or Questie objective) is said in chat
  (author-approved): "Focused quest changed via Questie|Quest Focus (<title>),
  targeting updated to <the quest's own first mob>", "after combat" while the
  write waits, then "Your hit list comes first: <name>." when the hit list
  wins (so it does not hide the change); or "No focused quest; ...". Not at
  login, and not for progress on the same quest.
- A name that leaves the same focused quest's list (its objective done, or the
  quest complete) is said in chat (author-approved): "<name> removed: Quest
  <title> objective completed. Use /dqt add if you want to keep targeting
  them.", plus "The target button updates after combat." while the write waits.
- "Say targeting changes in chat" (`db.chatUpdates`, default on; author, 1.8.1:
  "add an option to hide the chat lines for non-critical updates", after a frFR
  player asked): off hides the two kinds of line above (focus changed or none, and
  removed). Errors, problems, and replies to the player's own commands always show.
  In the targeting settings, after "Smart targeting mode"; part of the profile.
- Rebuilds follow `QUEST_LOG_UPDATE` (as Blizzard's tracker), backed up by
  `QUEST_WATCH_UPDATE` and the player's `UNIT_QUEST_LOG_CHANGED`.
- `/dqt` passes text with "[" to `SecureCmdOptionParse` (a legacy global,
  not in the generated docs; Blizzard's slash commands use it) and runs the
  chosen clause, so `/dqt [mod:shift] remove; add` works in a player's macro;
  no match does nothing. Without the parser, the text falls through to the
  usage.
- On hold (author): removing the quest's own names (a per-quest hidden list)
  and a maintained "! Hit List" macro. Finished objectives should drop out on
  their own; a case where one did not is being reproduced first.
- `/dqt on` and `/dqt off`: off leaves the macro and the button as they are,
  and syncs nothing. No switch on the settings page (author, 2026-11-28: "remove
  the switch, it's confusing"); while off, one chat line at login says `/dqt on`
  turns it back on.

### With Zygor Guides Viewer (built 1.3.0; author-approved, 2026-11-05)

Author: "Latest focus change wins." Found in client: Zygor sets the game's
focus (so DQT followed it), but not at load, and only for the step's first
quest. Source verified in Zygor Guide Viewer Forever 1.6
(`_forever_\Interface\AddOns\ZygorGuidesViewerForever`); private fields,
not a public API. Zygor is a paid AddOn: tests mock only its fields.

- "Follow Zygor's current step" (`db.zygorFocus`, default on
  (author-approved; it only reads, as "Follow Questie's tracker focus");
  greyed out without Zygor, by `DQT.ZygorAvailable`: the global
  `ZygorGuidesViewer` with `AddMessageHandler`).
- Zygor's step is a third focus. A new step (`ZygorGuidesViewer.CurrentStep`,
  keyed by `CurrentGuide.title` and `step.num`) makes it the latest; goal
  progress on the same step only rebuilds. Questie's hooks and a game focus
  change make the quest focus the latest again, except a game focus on a
  quest of Zygor's shown steps (Zygor's own `ZGV:TrackQuest`, from
  `ZGV:FocusStep`). A step change while the world loads does not count (the
  same loading guard as the game's focus); the step at the end of loading
  is the one later steps compare with. At login, Zygor's step wins when it
  names someone (author-approved; Questie's, then the game's, otherwise).
  Only a new step counts as a Zygor change (author-approved): goal progress
  would otherwise take the focus back from a quest just chosen in Questie.
- Messages through `ZGV:AddMessageHandler` (handler(self, message, ...),
  unprotected, so DQT's handler only notes the step and asks for a
  rebuild): ZGV_STEP_CHANGED, ZGV_GOAL_COMPLETED, ZGV_GOAL_UNCOMPLETED,
  ZGV_GOAL_PROGRESS, ZGV_GUIDE_LOADED. No polling.
- Names: the shown steps are the sticky steps (`ZGV.CurrentStickies`, more
  important, the first sticky most; author, 1.7.1: "Sticky steps should be
  higher priority", found in client when a sticky rare was left out of a full
  macro) and the current step; within a step, goals from last to first,
  so the guide's first goal wins. A goal counts when `goal:GetStatus()` (or
  `goal.status`) is "incomplete" or "passive": Zygor's passive goals include
  "kill Timber Wolf, Young Wolf" beside "collect 8 Tough Wolf Meat"
  (author-approved: "incomplete" only would miss the droppers). Kill
  goals: `goal.targets` ({name, id} pairs) or `goal.target`; `goal.mobs`
  ({name, id, pl}) on any goal but "avoid" (the "from" line and the "|from"
  tag); `goal.npc` on talk, clicknpc, accept, and turnin goals. The guide's
  names are English; with an NPC ID, the name is Zygor's own
  `ZGV.Localizers:GetTranslatedNPC(id)` when its third return (`found`) is set
  (the tooltip's name, else Zygor's data for the language), as Zygor targets
  (ActionBar.lua:586-598); a "Retrieving" or secret name is none, and the call
  is in `pcall` (lead review, 2026-12-01: it scans a tooltip deep in Zygor,
  Localizers.lua:15-16; an error is no translation). Dyre, 2026-12-01, after yshinar (frFR) reported a
  friendly NPC Zygor found and DQT missed: "that's a good fix anyway". Otherwise a plural goal
  (`goal.plural`) has a plural name, so its name is QuestieDB's for the ID,
  or none (author-approved), and any other keeps the guide's name. One line per name, at its most important place; all
  `/targetexact`. Sources "kill" and "talk" ("talk to"; not said as a
  completed objective, as a turn-in).
- A step that names no one falls back to the quest focus. Title: the first
  open goal's quest (`goal.questid`), else "Guide step N of <guide>"; the
  box's line under the header is "Zygor: step N of <guide>"
  (`CurrentGuide.title_short`), `/dqt list` says "(Zygor's step N of
  <guide>)", and chat "Focused quest changed via Zygor (...)".
- Every field is type-checked; with changed fields DQT falls back to the
  quest focus. The sync does not copy it. A game focus on a quest of a guide's
  shown steps changes nothing at all (no latest focus, no sync): the guide
  sets it itself.
- A guide step's location (author, 1.3.0, reversing the earlier "arrows differ
  on purpose": "For Zygor or RXP, if sync is enabled and the active step has a
  location, we use it. Otherwise, we fall back to current behavior. Then we
  behave at least as good as the guide's internal arrow; and arguably better in
  cases where the step has no location stored."). "Sync" is the guide's Follow
  setting plus "Point TomTom at the focused quest"; no new setting. It counts
  while the guide is the latest focus (`guideFocus`), also on a step that names no
  one, where the macro follows the quest focus; a quest focus changed last takes
  the arrow back. Set with `TomTom:AddWaypoint` (map ID, x and y 0 to 1), not
  Questie's `SetTomTomTarget`: that takes an area ID, and
  `ZoneDB:GetAreaIdByUiMapId` can raise an error. With Questie, the waypoint goes
  in its `db.char._tom_waypoint`, so each side removes the other's and it is
  saved as Questie's is; without Questie, DQT keeps it and asks for it not to be
  saved (`persistent = false`), or it would stay for good after a `/reload`.
  Without `AddWaypoint`, the path below.
- Zygor's location: the goal `step.current_waypoint_goal_num`, else the next goal
  with numeric `map`, `x`, `y` (0 to 1), `IsVisible()`, no `force_noway`, not
  "mapmarker" (Step.lua:786 `CycleWaypoint`, Step.lua:833 `CycleWaypointTo`,
  Waypoints.lua:170-181). Only the current step: Zygor's arrow does not go to a
  sticky step. It is the goal, not `Pointer.DestinationWaypoint` (which also holds
  manual and corpse points), and not the travel route LibRover finds to it, so on
  a long trip Zygor's arrow can show a flight master first. Signal: the message
  ZGV_STEP_WAYPOINT_CHANGED (Step.lua:839) and ZGV_GOAL_COMPLETED
  (`Goal:OnCompleted` cycles). A `path` farm step with no goal location falls
  back below.
- "Point TomTom at the focused quest" with no location follows a Zygor step (author,
  1.3.0, found in client: the arrow stayed on the earlier quest's NPC; Zygor sets
  no TomTom waypoint): the nearest spawn of the step's mobs and NPCs,
  sticky steps' too, as for a Questie focus. With no spawn data (a name not
  in QuestieDB), `SetQuestTomTomTarget` with the step's first open quest in
  the log (`quest.logQuest`); with none, the waypoint stays. `quest.id` is
  DQT's own key ("zygor ...") and never reaches Questie. The first step of
  a session is the one Zygor restores, also seconds after login, so it does
  not point; a later step, its next waypoint, or a change in the macro's mobs
  does. A first step chosen by hand does not point either, until the next change.

### With RestedXP (built 1.3.0; author-approved, 2026-11-05)

Author: "RXP's arrow sucks, if we did the same thing for RXP, the tomtom arrow
pointing would be worthwhile, even if people use RXP's targeting macro (though
I think ours is better)." Source verified in RXPGuides v4.11.32; private fields,
not a public API. Tests mock only its fields, with no guide text.

- "Follow RestedXP's current step" (`db.rxpFocus`, default on; greyed out
  without it, by `DQT.RxpAvailable`: `LibStub:GetLibrary("AceAddon-3.0",
  true):GetAddon("RXPGuides", true)` with `RXPFrame.activeSteps`). Not the
  global `RXP` ("debug purposes") or `_G.RXPGuides` (another table).
  `RXPTargeting`, RestedXP's own macro, is left alone.
- Quest.lua's local `guideFocus` is "zygor",
  "rxp", nil (a quest focus changed last), or "login". A guide step wins while
  it is the latest and names someone. With both guides at login, Zygor's first
  (proposed; both set the game's focus, so running both is unusual), then
  RestedXP's; after that the latest new step.
- A new step is a new `currentGuide.name` and current `step.index` (the last
  active step with a number). Read at each rebuild (`NoteRxpStep`); the same
  loading guard and "the step at the end of loading" rule as Zygor. The signal:
  `hooksecurefunc(addon.targeting, "UpdateUnitList", ...)`, run after each
  SetStep through RegisterGeneratedSteps, plus the quest events. Not the
  RXP_STEP_ messages: they would need AceEvent, and the hook is enough.
- Names: `step.elements[i].unitscan` and `.mobs` (source "kill") and `.targets`
  (source "talk"), as its UpdateUnitList reads them, through
  `addon.GetCreatureName` (the player's language). Not `GetCurrentTargets`: it
  adds rare and generated lists (dangerous mobs). The sticky steps (before
  the current step in activeSteps) are the most wanted, the first most (author,
  1.7.1, as for Zygor), then the current step, then a tip window after it; each
  step's elements from last to first. A "+" tag's list is nil
  once its parent is complete (UpdateTargets), so what is left is open; a tag
  without "+" stays until its step ends. An unresolved bare ID is a number
  string: QuestieDB's name, or none. One line per name; all `/targetexact`.
- A step that names no one falls back to the quest focus. Header "(RestedXP)";
  under it "RestedXP: step N of <guide>"; `/dqt list` and `/dqt debug` say so;
  chat "Focused quest changed via RestedXP (...)". Title: the first open quest
  (`element.questId` on accept, turnin, complete; current step first).
- The game's focus: RestedXP sets it from `step.track` and from complete and
  turnin tags, repeatedly. A game focus on a quest of an active step changes
  nothing (as for Zygor), so it no longer beats Questie's focus while this
  setting is on. With the setting off, the old "keeps taking over" limit holds.
- RestedXP's location, as its arrow chooses (`updateArrowData`, map.lua:1023):
  the first of `addon.activeWaypoints` not `hidden`, not `skip`, on a step with
  `active`, whose `parent` is not completed or skipped, with `arrow` (and not
  `text` and `completed`) or an odd `generated`; a `lowPrio` one only when no
  other is left. So a sticky step's location wins over the current step's, as on
  its arrow (activeSteps' order), so both arrows agree. `.goto` (functions.lua:1908):
  radius 0 alone has no `arrow`, a map pin only; radius 0 with a fifth value
  ("...,0,0") is `lowPrio`. `x`, `y` are 0 to 100 in the map `zone`. Signal:
  `hooksecurefunc(addon, "UpdateMap", ...)` when its argument is true (the list
  was rebuilt, also for a waypoint reached, on RestedXP's ticker); not its
  `UpdateGotoSteps`, which runs on a timer. Known gaps: a `.goto` with a negative
  radius (`dynamic`: the nearest of a set) is chosen again by distance without a
  rebuild, so TomTom keeps the last until the next one (8 of the guide's `.goto`
  lines); the arrow's corpse and spirit healer points are not followed. The list is
  empty until its first rebuild after login, so the first step counts until it fills
  (`RxpMapPending`), or that would point at login.
- With no location, TomTom points as for Zygor; never at login. Tags give names,
  not IDs, so each name is matched against the active steps' quests in QuestieDB
  (objectives, their droppers, startedBy, finishedBy; English names only), kept per
  quest. No match: `SetQuestTomTomTarget` with the step's first open quest in the
  log; none: the waypoint stays. QuestieDB has no name-to-ID index.
- Measured offline, one step at a time, on Forever's guide
  (Guides/forever/Alliance-1-10_NightElf.lua, 360 steps; Guides/GuideList-forever.xml
  loads it, not Classic-Alliance-1-10_NightElf.lua, 287 steps, which is Era's): 279
  have a location, 21 point at a mob or NPC, 2 at the quest, 58 leave the waypoint.
- Classic: RXPGuides_Vanilla.toc loads the same Lua files, so the fields are the
  same (source only; RestedXP is not installed in `_classic_era_`). A guide
  counts for `DQT.CanFollowQuests`, so RestedXP without Questie follows its step.

### With OpenXP (built 1.8.0; author-approved, 2026-11-23)

Author: a friend uses OpenXP, "another off-brand leveling guide that's free", and
"newest step wins unless the user has selected RXP, Zygor, OpenXP, etc. as their
primary guide". Source verified in OpenXP 1.3.66 (`_forever_\Interface\AddOns\OpenXP`,
CC BY-NC-SA 4.0; DQT copies none of it and only reads its fields): a fork of
RestedXP (NOTICE.md: upstream commit `b9f2e25`, 2026-11-07) whose new guide card
keeps RestedXP's window running hidden as the step engine. Tests mock only its fields.

OpenXP 1.x only (author, 2026-11-24: "Do B, update the docs to say 1.x only"). OpenXP
2.0.4 (2026-11-23, GPL-3.0, 1-20 guides from PoleStar; https://github.com/mjared123/OpenXP)
is a rewrite: no AceAddon, no `RXPFrame`, no LibStub library of its own, and its engine
is the private namespace (Core/Init.lua: modules talk "never through globals"). So
`DQT.OxpAvailable` is false and the switch stays greyed out; the tooltip, README, and
listing say 1.x only (tooltip: "Needs OpenXP 1.3.66 or earlier", author 2026-11-24). Rejected: reading its target row frames
(`OpenXPTargetButton`, `OpenXPTargetRow2`-`5`: `unitName`, `enemy`), UI fields with at
most 5 names, no step, quest, or location. Support for 2.x waits for a public read API
from OpenXP's authors (the current step's names, its quest, its location, a change signal).

- The same engine as RestedXP under another AceAddon name, "OpenXP" (Locale.lua:5).
  Quest.lua's `RXP_ENGINES` holds both (`rxp`: "RXPGuides", `oxp`: "OpenXP"), each with
  its own name ("RestedXP", "OpenXP") and setting; every RestedXP rule above applies to
  each. Unchanged fields, checked: `RXPFrame.activeSteps` (GuideWindow.lua:672-673),
  `targeting:UpdateUnitList` (the same function), `UpdateMap(resetPins)` (map.lua:1204),
  `GetCreatureName` (locale/NPCnames.lua:4), `currentGuide`, `activeWaypoints` and
  `updateArrowData` (only its saved variable is renamed, `OXPCData`).
- "Follow OpenXP's current step" (`db.oxpFocus`, default on, greyed out without it,
  by `DQT.OxpAvailable`), after the RestedXP switch. "Active guide" lists "OpenXP"
  (`oxp`). `guideFocus` "oxp"; at login after RestedXP. With both loaded, each is its
  own guide: the newest step wins unless one is the active guide.
- OpenXP's guides: its 1-20 Forever guides are RestedXP's; its own 21-60 guides use
  `.mob`, `.target`, `.goto`, and `.complete` (no `.unitscan` or `#sticky`). It sets the
  game's focus as RestedXP does (functions.lua:1596, 1939; GuideWindow.lua:795), so a
  game focus on a quest of its active steps changes nothing.
- Its "Quest Targets" key bindings (secure buttons `OpenXPTargetMobs`,
  `OpenXPTargetNPCs`) are left alone, as RestedXP's macro is.

### With QuestTrail (built 1.4.1; author-approved, 2026-11-10)

A player asked: DQT "picks up the focus quest targets but not the targets for the
'on the way' quests", which they added to the hit list by hand. Source verified in
QuestTrail 4.2.0 (`_forever_\Interface\AddOns\QuestTrail`, GPL; Forever only, one
Camelot TOC); private fields, not a public API. Tests mock only its fields.

- QuestTrail is a route planner, not a guide: its compass points at the next step
  of its plan, `ns.Arrow.current` ({kind, q, oi, cm, mx, my, ax, ay, key, path}).
  DQT reaches `ns` through `LibStub:GetLibrary("QuestTrail-Modules", true).ns`, the
  library QuestTrail hands its own modules (Core/QuestTrail_API.lua).
  `DQT.QuestTrailAvailable`: that `ns` with an `Arrow` table.
- It already sets the game's focus to its step's quest (`ns.Focus.Set`,
  UI/QuestTrail_Pins.lua:736; 0 for a quest not in the log), so before 1.4.1 DQT
  followed the quest, not the step. "Follow QuestTrail's current step"
  (`db.qtrFocus`, default on, greyed without it) adds the step: kinds "progress"
  (that objective, `oi`, with `ObjectiveTargets`; every open one without it),
  "finish" (`finishedBy`, source "turnin"), and "start" and "dropstart" (author:
  "target the quest giver": `startedBy` NPCs, source "talk", and the droppers of an
  item that starts it, source "drop"). Other kinds (hearth, the map pin, corpse) are
  no step. Header "(QuestTrail)", under it "QuestTrail: objective step" (take step,
  turn-in step), `/dqt list` "(QuestTrail's ...)". A step that names no one falls
  back to the quest focus.
- "On the way" (`ns.Arrow.onTheWay`, Planner/QuestTrail_OnTheWay.lua, made with each
  plan): {q, i, full, step, ...}, objectives in the log whose camps the plan's walk
  crosses, all-on-the-route first. Their targets go before the step's (less
  important), the fully crossed ones nearer the step; BuildMacro keeps each name once.
- `guideFocus` "qtr": a new step key (kind, quest, objective) not while loading makes
  it the latest; the step at the end of loading is the one later steps compare with;
  at login after Zygor and RestedXP. A game focus on the step's quest changes nothing
  (no latest focus, no sync), as for the guides. Signals: `hooksecurefunc` on
  `ns.Arrow` SavePlan (after each new plan sets the target), Advance, AdvanceDone,
  FocusNow, Skip, ResetRoute, RestorePlan, and `ns.Focus.Set`; not `A.Update`, which
  runs 20 times a second. A plan's interim target (while a long plan runs) shows only
  when the plan ends.
- TomTom (author, option C): QuestTrail sets no TomTom waypoint, but hooks
  `TomTom:AddWaypoint` and follows each new waypoint as its own map pin, and its plan
  waits (Planner/QuestTrail_Way.lua:152-163); it ignores `opts.silent`. So with
  QuestTrail loaded, every DQT waypoint is set with `TomTom:AddWaypoint` and `silent`:
  the step's location (`cm`; `ax`, `ay`, where the plan sent you, as the marker tour
  moves `mx`, `my`; 0 to 1), and Questie's spawns too (`ZoneDB:GetUiMapIdByAreaId`, and
  `DistanceUtils.GetNearestSpawnForQuest` for a quest, as `SetQuestTomTomTarget`
  does), since Questie's own calls are not silent. Never at login: QuestTrail
  restores its last plan then, and its first new plan can come a minute later.

### With Polestar (built 1.11.0; Dyre, 2026-11-30: "Yes, build it")

Source verified in Polestar 0.4.3.1 (`_forever_\Interface\AddOns\Polestar`, GPL-3.0-only;
DQT copies none of it and only reads its fields; Forever only). Probed in client
(2026-11-30): `API.version` and `Nav.API.version` 1; GetStepIndex and GetLiveStep;
goal views as below; STEP_CHANGED fires once on a step skip, then WAYPOINT_CHANGED
(the earlier "wp" lines with no step change were "While you're here" clicks); kill goals
carry `npc`, one goal per mob, with `npcName` nil. Notes: the shared notes folder,
dqt-polestar-notes.md.

- Public (its docs/API.md): the global `Polestar`, `Polestar.API.version` (1; DQT reads
  only that version), `Polestar.On`, and the message STEP_CHANGED. Internal, each
  type-checked: `Polestar.Engine` GetGuide (`id`, `title`, `steps[i].goals`, the raw
  goals with `fromNpcs` {npc, npcName}), GetStepIndex (the step shown), GetStepView(i,
  true) (goal views: t, status, quest, oi, npc, npcName, item, text, subject; `current`,
  the goal its arrow leads to), StepNumber, GetWhileHereList, AlongGoal, and
  `Polestar.Names.Npc`. `DQT.PolestarAvailable` needs version 1 and GetGuide,
  GetStepIndex, GetStepView, and On; installed without them (`DQT.PolestarUnreadable`),
  one chat line at login, the switch greyed out, and the quest focus.
- "Follow Polestar's current step (Experimental)" (Dyre, 2026-11-30: "Mark that one experimental"; the only integration so marked) (`db.pstFocus`, default on, part of the profile), after
  QuestTrail's switch; "Active guide" lists "Polestar" (`pst`); `guideFocus` "pst"; at
  login after Zygor, RestedXP, OpenXP, and QuestTrail. Step key: guide id and index.
- Signals: `Polestar.On` for STEP_CHANGED, STEP_UPDATED, WAYPOINT_CHANGED, and
  WHILE_HERE_CHANGED, each only `RequestRefresh` (the coalesced rebuild folds Polestar's
  repeated fires; DQT never calls Polestar inside its dispatch). Never `Nav.API.Follow`
  (it starts a 0.25 s ticker in Polestar), never `QoL.Buttons.TargetNames` (reused
  tables, its button's state).
- Names, most wanted first: open goals ("active" or "pending"; every goal of a step
  reads "active" at once, found in client), the arrow's goal first, then guide order.
  kill: `npc`, then `fromNpcs`; use: `fromNpcs`; collect: `npc` and `fromNpcs` (as
  droppers of its item), else the objective's targets (QuestieDB, in the log), else the
  item's best droppers; complete: the quest's open objectives (`oi` when set). With no
  mob, the accept, talk, and turn-in NPCs (as Polestar's own button). Then, less wanted,
  the kill and collect lines of "While you're here" (empty while Polestar's own setting
  is off; collect added 2026-12-04, Dyre: "Can we add support to pick up that feature's
  mobs too?"; Polestar 0.4.4.2's own button reads the same two kinds, QoL/Buttons.lua
  addHereGoals), as
  QuestTrail's "on the way"; no DQT sub-switch. Name: `Polestar.Names.Npc` (the client's
  language), then QuestieDB, then the goal's text. Not `Names.Npc` when
  `Names.Native()` is false (Polestar's Language setting shows another language than
  the client's, Core/Names.lua 44-48, 408), since `/targetexact` needs the client's;
  Polestar then has no name in the client's language (its learned names count only
  while Native), so `DQT.ClientNpcName` comes next. Smart mode: rare mobs first.
- TomTom: while Polestar's step leads (`guideFocus` "pst", or the quest via Polestar),
  DQT points nothing: Polestar mirrors its own target to TomTom (`nav.tomtom`, on by
  default; Nav/Bridges.lua), and two arrows would fight. Its `nav.followTomTom` is off
  by default.
- Left alone: its target button, step key, target list, markers (`qol.markTarget`), and
  TomTom waypoint. It sets the game's focus only through its Waypoint UI bridge
  (`nav.blizzardWaypoint`, off by default); a game focus on a quest of its step changes
  nothing, as for the other guides.

### Active guide (built, not released; author-approved, 2026-11-14)

Author (bug): "Questie now sets the focus quest whenever you accept a quest, and
this overwrites the integration's RXP/Zygor step. If Zygor/RXP/QuestTrail
integration is enabled, we should be using that to drive Questie's focus quest."
Cause: the newest focus change won (Quest.lua `guideFocus`), and the focus on
accept is a new change. Source: the game focuses a quest you accept when nothing is
focused (`QuestUtil.CheckAutoSuperTrackQuest`, Blizzard_FrameXMLUtil
Mainline/QuestUtils.lua:440, from Blizzard_QuestSuperTracking.lua's QUEST_ACCEPTED
handler; the TOC loads it for mainline, which includes Camelot), and Questie 12.9.0's
"Follow Blizzard Super Tracking" (`trackerFollowSuperTracking`, default off,
Modules/Tracker/TrackerSuperTrack.lua:18-39) then calls `TrackerUtils:FocusQuest`,
which DQT hooks. Questie itself has no focus code on QUEST_ACCEPTED; that option is
the setting that turns it off. Both happen in the same frame (0 s; not timed in
client). Questie 12.9.0's `FocusQuest` also sets the game's focus
(TrackerUtils.lua:635-647), and it has no objective focus any more (a saved
"questID objectiveIndex" is cleared; `FocusObjective` is gone, so its hook is skipped).

- "Active guide" (`db.activeGuide`, a dropdown under the Integrations heading, after
  the four Follow switches): "recent", "Most Recent Focus" (author's label; the
  default, the behavior before it), then only the AddOns installed and followed:
  Questie, RestedXP, Zygor, QuestTrail (`DQT.ActiveGuideOn`). A saved choice not
  installed or not followed stays listed "(not loaded or not followed)" and counts
  as "recent" (`DQT.ActiveGuide`). Repaired on load.
- A guide chosen: only its steps drive DQT (`GuideAllowed`; at login only its step);
  each new step, while it is in charge, focuses the step's quest in your log in
  Questie's tracker (`DriveQuestie`: `TrackerUtils:FocusQuest`, then
  `QuestieQuest:ToggleNotes(false)`), once per step key. Questie chosen: no guide
  step drives DQT; the quest focus does, as before.
- A Questie or game focus change while a guide is chosen is decided at the next
  rebuild (`DecidePendingFocus`), because the automatic focus can come before DQT
  sees QUEST_ACCEPTED. Yours wins until the guide's next step or a re-sync (no way
  to tell a click from another AddOn's call). Not yours: a change within 1 s
  (`AUTO_FOCUS_WINDOW`, author-approved "about 1 s") of QUEST_ACCEPTED, which is also
  undone (the guide's quest goes back to Questie); a focus on a quest of a guide's
  step (`GuideHasQuest`: the guides and DQT set those); an unfocus; and Questie
  restoring its focus while the world loads.
- "Keep Questie's and the game's focus in sync" works as before; the automatic
  focus is not copied. With Questie 12.9.0 the guide's push sets both sides.
- QuestTrail drives Questie's focus the same way (its step's quest, `step.q`).
- Re-sync (`DQT.Resync`): the box's header button (`UI-RefreshButton`, left of the
  fold button, shown only while a guide is chosen), `/dqt resync`, and the key
  binding "Re-sync with your active guide". It makes the guide the latest focus and
  pushes its quest again. Choosing a guide in the setting does the same, silently.
  Both also point TomTom at the step at once (Dyre, 2026-12-02: re-sync "does not
  update the TomTom arrow"), when "Point TomTom at the focused quest" is on: the old
  DQT waypoint is removed, then `PointTomTom` runs forced (`pointNow`). Without it, a
  guide's first step counted as restored (`restoring`, no point) and a step key seen
  before did not point again. A profile copy (`ApplyProfile`) does not point.

### With Questie installed (built; author-approved, both default off)

Under the settings section heading "Integrations" (when the client has
`CreateSettingsListSectionHeaderInitializer`; Forever and Classic Era both
have it). Not marked experimental any more (author, 2026-11-28: "we've proven
these work well"): the heading was "Integrations (Experimental)", and the
cautions in their tooltips, README, and listing are gone (old CHANGELOG
sections keep theirs). README still says each one reads another AddOn's own
data, not a public API, so an update of that AddOn can stop it. The heading's
type check is only a safety check and changes no name.
That heading holds every setting for another AddOn (author, 1.3.0, renamed
from "Questie Synchronization": "I had a hard time finding the setting"),
in this order: "Follow Questie's tracker focus", "Follow Zygor's current
step", "Follow RestedXP's current step", "Follow OpenXP's current step", "Follow
QuestTrail's current step", "Follow Polestar's current step (Experimental)", "Active
guide", "Keep Questie's and the game's focus in sync", and "Point TomTom at the focused
quest". Above it, the targeting settings: "Target with", the button's size
and opacity, "Fade in combat", the markers, "Ping targets", the opener, "Keep my target in combat", "Smart targeting mode", and "Say targeting changes in chat". Only the place changed:
saved keys, defaults, greying, and dependencies stay.

Without their AddOns (author, 1.1.1), "Follow Questie's tracker focus" and
"Keep Questie's and the game's focus in sync" (Questie) and "Point TomTom at
the focused quest" (TomTom, and Questie, Zygor, RestedXP, or QuestTrail: a step's
location needs no Questie) are greyed out, not hidden, with a
tooltip line that names what they need; saved values stay as they are. The
check is an initializer modify predicate (`AddModifyPredicate`,
Blizzard_SettingControls.lua), which the settings list runs each time it
draws the row, so an AddOn that loads after the page is built counts; it
tests the same globals the features use (`QuestieLoader`, `TomTom`).

- "Keep Questie's and the game's focus in sync" (`db.syncFocus`; needs
  "Follow Questie's tracker focus"): the focus you change last is copied to
  the other side. Questie's is set as its tracker menu sets it
  (`TrackerUtils:FocusQuest`, then `QuestieQuest:ToggleNotes(false)`); the
  game's with `C_SuperTrack.SetSuperTrackedQuestID`, and 0 clears it when you
  unfocus in Questie. The game has no objective focus: a Questie objective
  focus gives the game its quest, and a game focus on Questie's own quest
  keeps Questie's (objective) focus. DQT's own copy to Questie
  (`copyingToQuestie`) is not a Questie change, so the focus stays the game's
  and the box says "(Focus)" (Dyre, 1.9.0: "it says questie even if I
  select in the in-game journal"). It changed only the label: both sides then
  hold the same quest. Not handled: Questie's own "Follow Blizzard Super
  Tracking" copying the game's focus (its hook may still say "(Questie)").
- "Point TomTom at the focused quest" (`db.tomtom`; needs TomTom, and for a
  quest focus Questie): the nearest spawn of the quest mobs the macro lists
  (author-approved: Questie's own target can be a dropper the macro leaves
  out), from `QuestieDB:GetNPC` spawns and `DistanceUtils.GetNearestSpawn`,
  set with `TrackerUtils:SetTomTomTarget`. A complete quest uses
  `TrackerUtils.SetQuestTomTomTarget` (the turn-in). With no spawn data, as
  Questie's "Set TomTom Target" does: an objective focus uses that
  objective's `spawnList` with `DistanceUtils.GetNearestObjective`, a quest
  focus `SetQuestTomTomTarget`. A guide step: see "With Zygor Guides Viewer" and
  "With RestedXP"; QuestTrail loaded: see "With QuestTrail".
  Pointed again when the focus, the unfinished
  objectives, the macro's quest mobs, or completion change; when the setting
  is turned on; never at login, so a waypoint of the player's own stays.
- Both call Questie's private modules through `QuestieLoader:ImportModule`
  (an unknown module comes back as an empty table, so each function is
  checked). They run after the macro is written, so a Questie change cannot
  stop the macro. Not confirmed in client.

### With Dyre's Toolkit (built; author-approved, 2026-10-19; required 1.1.0)

Dyre's Toolkit (`DyresToolkit`, its own repository, owned by the coordinating
session; do not edit it here) gives Dyre's AddOns one settings home, a
minimap menu, and widgets (contract 2). The Target Box is a widget.

- TOC: `## OptionalDeps: DyresToolkit, QuestieDB, Questie`, no
  `## Dependencies` (author, 1.3.0: DQT needs the toolkit for the Target
  Box and to show the target button, but without it DQT still loads, keeps
  the target button's text up to date for its key, and says once what to install; CurseForge installs the toolkit), and `## Group:
  DyresToolkit` nests DQT under the toolkit in the in-game AddOn list.
  CurseForge uploads list
  `dyres-toolkit` and `questiedb` (project 1696795, by Lawgon, its own
  CurseForge project since 2026-11) as required dependencies, so the app
  installs them; Questie (334372) and TomTom (18808) are optional
  dependencies (author: "Works best with both").
  TomTom is not in the TOC: DQT reads `_G.TomTom` only when it points, after
  login, never at load time.
- When `DyresToolkit.RequireContract(2)` returns the toolkit, Core calls
  `RegisterAddOn` (addon, title, `openSettings = DQT.OpenSettings`) and
  Options makes the page with `RegisterSettingsCategory`, under "Dyre's
  AddOns", with the same settings and Integrations section heading. `/dqt` still
  opens DQT's own page.
- Dyre's Toolkit Profile (Toolkit 2.10.0; Dyre, 2026-11-15 and 2026-11-17: "one
  place to go to persist your profile"; ../DyresToolkit/docs/PROFILES.md): Core's
  `JoinProfile`, from `LoadDB` (after the saved settings load, before the box), calls
  `RegisterProfilePart{addon, title, current = DyresQuestTargetingDB, sanitize =
  DQT.SanitizeDB, characterKeys, refresh = DQT.ApplyProfile}` when the toolkit has
  it; an older toolkit, or none, changes nothing, and the minimum toolkit stays.
  In the profile: every other key of DyresQuestTargetingDB (the on/off switch,
  markers, mark, ping, the Follow switches, activeGuide, syncFocus, tomtom,
  the box's switch, style, start folds, and `box`: its place, sizes, opacity, and
  folds). `characterKeys` (never copied, exported, or imported): `added`, the hit
  list (live data: the mobs of this character's quests and places; author,
  2026-11-20: "Hit list stays with the character that owns it."), `opener`
  (a spell of this character's spellbook; another class's spell would do nothing),
  `targetOrder` (this character's quests), and `oldMacroRemoved` and
  `removeAccountMacro` (whether this character's old macro was deleted).
  No account table. `ApplyProfile`
  (live, no reload): the toolkit's `ReapplyWidgets` for the box, `ApplyBoxStyle`,
  then `SelectGuide(db.activeGuide)`, which rebuilds the targeting (a write in combat
  waits, as always; the toolkit refuses a copy in combat anyway).
- Otherwise (an older toolkit, or no page from it), DQT has a top-level page,
  no box, and a hidden target button that only its key presses; at login, one
  chat line says to install or update Dyre's Toolkit from CurseForge. Nothing
  more (Dyre, 2026-11-28: the toolkit is a required dependency).

### The Target Box (built 1.1.0; author-approved design, 2026-10-20)

- A toolkit widget (Box.lua, key `box`, saved in `db.box`; the toolkit owns
  its place, dragging, width, height, opacity, and mouse). Plain frames and
  buttons, nothing secure, so nothing is protected.
- Look (author: "really, just round the rectangle"; reference: a modern
  panel with rounded corners, a thin edge, and a header with the title left
  and icon buttons right): a rounded panel with a thin gold edge
  (UI-Tooltip-Background, UI-Tooltip-Border, edge 14), and the header as its
  own rounded inset panel (the same textures, edge 10, a gold edge at 60%),
  the quest name left and the fold button right; no close button. Built-in
  textures only. "Style" (`db.boxStyle`, a dropdown; repaired on load):
  "Brown and gold" (default; panel 0.28, 0.16, 0.07, 0.85, header 0.10,
  0.06, 0.02) or "Black and gold" (panel 0.05, 0.05, 0.06, 0.9, header
  slightly lighter, 0.13, 0.13, 0.14, so it reads); gold edges and titles in
  both. A change only re-colors, so it applies at once, also in combat. The
  author chose brown as the default: "it's classic". Opacity fades the whole box.
- Header (author): one line, "<quest> (Questie)", "(Zygor)", "(RestedXP)", or
  "(Focus)", plus
  " · ready to turn in"; "No focused quest"; "Targeting off: ..." when DQT is
  off. Under it, "Objective: <text>" for a Questie objective focus.
- Sections, each title with its count: "Targets, most wanted first" (kill
  objective, "drops <item>", turn-in); then, greyed, the names the target
  button has no room for, "Not targeted (no room)" (`DQT.LEFT_OUT_TITLE`;
  author, 2026-11-28); then the hit list, with no title row (the footer bar is its
  title, author), newest first, each "exact" or "similar" with a red X
  (`UI-GroupLoot-Pass-Up`; the game font has no "✕"). Targets and left-out
  names have a right-aligned rate column ("30.3%", or "-" with no rate), so
  the rate is never the part cut off. The tooltip says the rate in words:
  "drops <item>, 30.3% drop rate", or "drop rate unknown" for a dropper
  without one; a kill or turn-in names no drop rate.
- Footer (author: icons, always visible, "boxed similar to the header"): a
  hit list bar, the same rounded inset panel as the header and as tall. A
  click anywhere on it but its icons folds or opens the hit list (author:
  as on every section title); the icons sit above it. It is the hit list's
  title (author): with names shown, it sits under the quest rows and over
  its names, and the empty strip goes under the names; with the hit list
  folded, no strip (author: nothing to drop on), the bar right under the
  quest rows; with no names, the strip right under the bar, in its own
  section (author: it shows that names could go there).
  Every part is placed from the box's top, as the box grows and shrinks. Add at
  its left end and Clear at its right end (author), each inset as the fold
  button; between them the hit list's title, "Hit list: N" in gold
  (" (hidden)" when folded), a button: a click folds or opens the hit list
  (tooltip "Show or hide the hit list."). Icons and the fold button are 1.4 text sizes: the
  textures have a clear margin, so the mark shows just under the title's
  letters (author: "slightly smaller than the title text"). Folded, the box
  is a compact card: border, header bar, gap, objective line, gap, footer
  bar, border. Add (the plus texture): a click
  adds your target with similar names, a Shift-click the exact name; tooltip
  "Add your target to the hit list. Shift-click to match the exact name.
  With no target, type a name." With no target, out of combat (author,
  1.2.0), the plus opens a small panel under the box (not a popup in the
  middle of the screen): "Mob name to add" (or "(exact name)" after a
  Shift-click), a one-line edit box with the focus, Add and Cancel. Enter or
  Add adds the trimmed name through `/dqt add` or `add_exact`'s code (the
  same checks, duplicates, and 20-name limit); Escape, Cancel, or an empty
  name closes it. Never in combat (the plus then says "Target a mob or type
  a name." as before), and PLAYER_REGEN_DISABLED closes it.
  Clear (the red X texture): clears the hit list (no question asked, no
  popup); disabled and desaturated when empty; tooltip "Clear the hit
  list."
- Reordering (author): drag a hit list row up or down to change its
  priority, and (1.7.0) a target row within the targets the same way
  (`DQT.MoveTarget`, saved per quest; see "Names"). A row under "Not
  targeted" is a target row too (1.7.1, author): drag it up into the targets. The box
  shows the most wanted first; `db.added` keeps it last (`DQT.MoveAdded`
  maps the box's place to the saved one). Hit list and target rows take clicks (to
  start the drag) and are not drag handles of the box; a row is dropped only
  within its own list (`dragRows.added`, `dragRows.targets`). While dragging, the
  row dims and a thin gold line shows the drop place, placed by an
  `OnUpdate` set only for the drag (on its start, cleared on its stop; not
  idle). The drop area is the whole box (author): anywhere above the first
  name (the bar, the targets, the header too) puts the name first, anywhere
  below the last name puts it last; only a drop outside the box cancels. The targeting rebuilds as for add
  and remove; in combat the list changes at once and chat says "Moved <name> in
  your hit list. The target button updates after combat." Only the shown rows take
  part: a name past "+N more" or in a folded section is not reached (make
  the box taller, or `/dqt add` it again to make it the most wanted).
- No title bar (author: "keep it clean"): hovering over the header shows a
  tooltip with "Dyre's Quest Targeting" in gold, then the whole header line.
- Cut text (author): a row whose text is cut ("...") shows the whole text
  in a tooltip on mouse-over (`FontString:IsTruncated`). Rows take the
  mouse-over only (`SetMouseClickEnabled(false)`), so clicks pass through
  them to the world; the footer icons, the red X, the header, the section
  titles, and the hit list and target rows take clicks.
- Folding (author: "clicking the section titles should expand/collapse that
  section; the +/- at the top should expand/collapse all"): the header, the
  quest's title, folds the quest's part (its sections; the objective line
  stays); a section title folds that section; "Hit list" in the hit list
  bar folds the hit list. The fold button at the header's right end (plus
  or minus, text height; the header text stops before it, cut with a
  tooltip) folds all (the quest's part and the hit list) or, when all are
  folded, opens all (every section). All folded, the box is a compact card:
  the header bar, the objective line, and the hit list bar. Saved by key in
  `db.box.foldedSections` (quest, targets, dropped, added). Two settings
  (author) decide at login and `/reload`: "Start the quest targets folded"
  (`db.startQuestFolded`, default off) and "Start the hit list folded"
  (`db.startHitListFolded`, default on); the targets and left-out sections
  keep their saved folds. A 1.1.0 test build's `db.startFolded` becomes
  `db.startQuestFolded`. On the settings page, under "Target Box" (author,
  2026-11-28, renamed from "Target Box"; the heading only, so the setting
  and the box keep their names):
  "Show the Target Box", then the two fold switches, then "Style". The box keeps its top edge
  (`SetContentSize(width, height, "TOP")`, toolkit 2.1.0) and grows and
  shrinks with its content (author), up to Max height.
- The buttons call the `/dqt add`, `add_exact`, `remove`, and `reset` code,
  in combat too (author's choice): the hit list changes at once, the target
  button updates after combat, with the same chat line. The target name goes
  through the same secret check.
- Settings (author: "two knobs working against each other" otherwise): Width
  (180 to 400) and Max height (120 to 600) in pixels, and Text size (80 to
  150%), which changes only the font; no Size (scale) and no Lines. The rows
  that fit under Max height are its room divided by the row height, so a
  taller maximum shows more rows and bigger text fewer.
- Open, an empty strip half a bar tall (author: room to drop a dragged name
  last), under the hit list's names, or right under its bar when there are
  none; none when the hit list is folded: the bars' dark fill, no edge (an edge
  does not fit its height), no text. "Show the Target Box" (`db.showBox`,
  default on), Opacity. No "Reset size" (author, 2026-11-28: "You can drop the
  Quest Targets Reset size button, the sliders have the same default ticks"):
  Options.lua `SizeSliders` makes the size sliders with the toolkit's variable
  names and default ticks, and no Reset row. `/dqt reset_box` (its place) stays. A long list is cut: rows are
  shared out between open sections one at a time, and a cut section's last
  row is "+N more: /dqt list shows all".
- Shown whenever "Show the Target Box" is on and DQT is on (author,
  1.2.0: also with no focused quest, "otherwise we can't add to our hitlist
  without a macro"); DQT off shows it only unlocked. With no focused quest,
  the line under the header says how to focus one (Questie's tracker where
  the game has no focus; the quest log, map, or Questie's tracker on
  Forever), and the hit list stays usable. The box itself takes clicks only
  while unlocked (toolkit mouse "unlocked"); the header and the footer icons
  are drag handles, so a Ctrl-drag on them moves the box while locked
  (toolkit 2.2.0's free move, family-wide, author-approved). A press that
  became a drag is not a click (it does not fold, add, or clear). Redrawn at the end of each rebuild and on unlock; no
  polling.

### The target button (built, not released; author-approved, 2026-11-28; the only targeting since 1.9.0)

Author: "bypass the 255 character limit by having our addon handle targeting
internally instead of through macros", after asking how Zygor's target buttons
work. AddOn code cannot target or mark (protected); a secure button can. Zygor
Guides Viewer Forever's action bar buttons are `SecureActionButtonTemplate` with
`type` "macro" and `macrotext` (ActionBar.lua:675-679), set only out of combat
(ActionBar.lua:668). The client runs it with `C_Macro.RunMacroText`
(SecureTemplates.lua `SECURE_ACTIONS.macro`).

- Macro.lua: the named secure button `DyresQuestTargetingButton`, `type` "macro",
  `useOnKeyDown` false and clicks "AnyUp", "AnyDown" (as the family's other
  key-bound buttons). Its text is `BuildMacro(targets, db)`, at most
  `DQT.BUTTON_LIMIT` 256 bytes (measured, below; 1.9.0 used 1023, the number
  players report). `DQT.current` holds it.
- The button probe (Dyre, 2026-11-29: "create a probe where we can test and find
  the real limit, something like dqt button_probe {n} ... Default n to 1023 if
  not passed"): `/dqt button_probe [n]`, n 40 to 8191 (`DQT.PROBE_MIN`,
  `PROBE_MAX`), default 1023, out of combat only, not in the usage. It sets
  `*macrotext1` to exactly n bytes (`DQT.ProbeText`, all ASCII): filler lines
  `/dqt probe_fill x...` (DQT's own command, which does nothing; chosen over a
  comment line, whose handling in macro text the pinned source does not show;
  each at most a chat line's 255 letters), then `/dqt probe_hit ` and a ruler,
  digits to the text's end, the line a full 255 letters where it can be (Dyre:
  "the blank number in the last line is confusing"). The probe knows where the
  ruler starts, so a press says "all n letters ran" for the whole ruler, "cut.
  The client ran only K of the n letters." for a ruler cut short (K exact; "K or
  K+1" when only "/dqt probe_hit" arrived, its space perhaps trimmed), and
  nothing for a cut before the last line (then try a smaller n). A cut inside
  "/dqt probe_hit" itself shows the usage line. It reports n, the length set,
  the length read back (`GetAttribute`), and any error. That SetAttribute is in
  `pcall`: the one exception to the no-blanket-pcall rule, a diagnostic that
  reports its own failure (as the WTF debug commands do). While it runs, rebuilds
  keep their text in `pendingText`, the button shows (also with Macro only), and
  `/dqt debug` says so; `/dqt button_probe off` (or /reload) writes the targeting
  back and runs a rebuild. When Dyre reports the limit, `BUTTON_LIMIT` changes in
  a separate step.
- Measured (Dyre, Forever, 2026-11-29, with the first probe build): n=100 and
  n=256 ran whole. n=260 was stored whole (read back 260), but a press ran only
  the first 256 or 257 bytes ("/dqt probe_hit 260" arrived without its number).
  n=512 printed nothing. So the client keeps the whole `macrotext` but runs only
  about the first 256 bytes, about what a macro holds: the 1023 limit and the
  claim that the button holds about four times a macro were wrong. Then, with the
  ruler: n=257 "ran only 256 of the 257 letters". So the limit is 256 bytes, and
  `BUTTON_LIMIT` is 256 (Dyre, 2026-11-29: "Hotfix at 256 (the proven limit)").
  The bug it fixes, in 1.9.0: with a long list, the client never ran the marker,
  opener, and go-back lines (they were past byte 256), so a press found a mob
  and did not mark it or attack, and the box listed names never searched.
  BuildMacro keeps every fixed line within the limit and drops names (a test).
  The button holds about as many names as the macro (2 to 4); the README,
  listing, and tooltip say so.
- Live first (author, 2026-11-28: "Do 1 and 2 now"): the button lists the names
  most wanted first, and each name after the first as
  `/targetexact [noexists][dead] Name` (or `/tar`), 17 letters more per name. A
  condition tests the target before the line runs, so it cannot skip a corpse the
  line finds (`/targetexact` takes the nearest of that name, alive or dead); but a
  live unit, once found, stops the lines after it, and a `/targetexact` that finds
  nothing leaves the target alone (Dyre, found in client, 2026-11-28). So a corpse
  of a more wanted name no longer hides a live, less wanted one. The same marker,
  opener, and go-back lines follow. Cost: with only corpses found, the go-back line
  can land on an earlier corpse, not the player's own target.
- Clicks (author, same day; as Zygor's `macrotext2`): the targeting text is
  `*macrotext1` (the left button with any modifier, so a Shift-F key, a LeftButton
  click with Shift down, still targets; `SecureButton_GetModifiedAttribute`).
  `macrotext2` is `/dqt add` and `shift-macrotext2` `/dqt remove`: the hit list's
  own commands, which change nothing secure, so they work in combat. Not
  Shift-left-click for remove, which a Shift key binding would press. The tooltip
  names both clicks.
- Text, showing, and hiding change only out of combat; in combat they wait for
  PLAYER_REGEN_ENABLED (`FlushTargetButton`, from `FlushTargets`). Written only
  when the text changes.
- A Dyre's Toolkit widget (key `button`, `db.button`, mouse "always", Size 50 to
  200%), moved apart from the box with `/dqt unlock`. Shown while DQT is on and
  "Target with" is not "Macro" (then hidden out of combat, at
  `PLAYER_REGEN_ENABLED` in combat; its key still presses it).
- Opacity (Dyre, 2026-11-29): "Target button opacity", 0 to 100%, step 5,
  default 80%, the widget's `opacity` size (toolkit default mark). Family rule: a
  secure button is never unseen while it takes clicks. So it follows the
  toolkit's bar rule (Widgets.lua, `BAR_OPACITY_VERSION` 1, `MOUSEOVER_OPACITY`
  80): the mouse over it shows at least max(80, setting)%, and unlocked shows
  100% (`DQT.TargetButtonAlpha`, from the widget's `onOpacity` and `onUnlock` and
  the button's OnEnter and OnLeave). That is why 0% is allowed. While it glows,
  the same at least max(80, setting)% (Dyre, 2026-11-29: "80% when glowing"; the
  glow is a texture on the button, so a low opacity hid it too), applied by
  `UpdateGlow`; when the glow ends, back to the setting, or the mouse-over rule. `SetAlpha` is not
  protected, so it applies in combat too. Not a toolkit bar (`LayoutButtons`):
  that adds an orientation flip, which one button does not need, and its own
  in-combat opacity setting.
  Without the toolkit it is made but stays hidden, and its key still presses
  it. Both keys are in the profile.
- Fade in combat (Dyre, 2026-11-30: "Add an option to DQT to fade to 20% opacity in
  combat"; then "it should apply to both the button and the targeting list panel, if
  not just the panel"): "Fade in combat" (`db.fadeInCombat`, default on, the
  one-time switch-on under "Ping"; part of the profile), right after "Target button opacity" (the first opacity on the
  page), not greyed with only the macro, since the box fades too. In combat
  the button shows min(setting, 20)% (`DQT.COMBAT_FADE_OPACITY`); the mouse-over, glow
  (the listing's "80% while it glows"), and unlocked rules still win, as they come
  after it in `TargetButtonAlpha`. The Target Box (Box.lua `DQT.ApplyBoxAlpha`, also
  the widget's `onOpacity` and `onUnlock`) shows min(its Opacity, 20)%, and its own
  Opacity while the mouse is over it or frames are unlocked. The box takes the mouse
  only while unlocked, so its hover comes from hooks (`TrackHover`, HookScript, so
  each part keeps its tooltip) on every part that takes the mouse (rows, their X, the
  header and its buttons, the footer's title and icons) and on a cover: a child frame
  over the whole box at the box's own level (under the rows), motion only, never
  clicks, off while unlocked. Every OnLeave asks `box:IsMouseOver()`, as the
  toolkit's bars do (Widgets.lua `HookHover`), so a gap between rows is not a leave.
  `DQT.CombatFade()` is the one shared state. 20% is above 0, so the button is never clicked
  unseen. The combat state is a local set at PLAYER_REGEN_DISABLED and _ENABLED (the
  button's own events; InCombatLockdown is not yet true while PLAYER_REGEN_DISABLED is
  handled), read at creation from InCombatLockdown or `UnitAffectingCombat("player")`
  for a /reload in a fight. Only `SetAlpha`; nothing secure changes. The toggle
  applies at once, with no rebuild. Not confirmed in client.
- Its first place (author, 2026-11-28: "when I first saw it, it was in an odd
  place, not near where I had move the DQT Target List Box on my screen. Can we
  put the button near where the box is, not where we initially put it by
  default or think it should be?"): `DQT.PlaceTargetButton`, at the end of each
  rebuild (after the box is drawn), out of combat. The first time this character
  shows the button with no saved place, its right edge goes 20 px left of the
  Target Box's left edge (author, same day: "Make sure you place the button at
  the usual widget-snap distance (20px?) away from the top left of the box"; the
  toolkit's Layout.lua `local GAP = 20`, not exposed, so DQT's `BUTTON_GAP` names
  it), its top level with the box's top, so the toolkit counts them as snapped
  (Layout.lua `Snapped`: side by side GAP apart within 1.5 px, overlapping) and a
  Shift-drag moves both (a test runs the toolkit's own layout code); on the right,
  20 px from the box's right edge, when the left side would be off screen; and that place is saved in `db.button.position` as a drag saves it
  (the toolkit's `{point = "CENTER", relativePoint = "BOTTOMLEFT", x, y}` in the
  widget's own units; Layout.lua `MoveTo`, Widgets.lua `Place`), so the toolkit
  restores it as any widget's. The box's edges come from its one anchor on
  UIParent (not `GetLeft`, which can make the client lay out other frames inside
  ours; the toolkit's Layout.lua `Center` says why). A place the player saved
  is kept. The box hidden, or with no anchor: the fixed default stays. Done
  once per character (`db.buttonPlaced`, a character key of the profile); a
  rebuild in combat waits for the next one. No toolkit change was needed: the
  widget's store is DQT's own `db.button`.
- `/dqt reset_box` (author's brief: keep it consistent with the first place):
  the toolkit's `ResetWidgets` puts the box and the button at their defaults,
  then `PlaceTargetButton(true)` puts the button beside the box's first place
  and saves it. In combat the secure button cannot move: the toolkit puts it at
  its fixed default when combat ends. The fixed default (`BUTTON_POINT`, TOPRIGHT
  -440, -220) overlaps the box's first place (TOPRIGHT -240, width 240); it is
  now used only with the box hidden.
- Chat's "updates after combat" names the target button (`DQT.AfterCombatText`).
  The box header says "Targeting off" while `/dqt off` is in effect.
- Key: Bindings.xml `CLICK DyresQuestTargetingButton:LeftButton`, `runOnUp`,
  category "Dyre's AddOns", named "Press the target button"; a binding presses
  the button also while it is hidden. Set on DQT's own page (author: "set a
  keybind on it directly in our settings") with the game's own row,
  `CreateKeybindingEntryInitializer(bindingIndex)` (Blizzard_Keybindings.lua), the
  index found with `GetNumBindings`/`GetBinding`; the settings panel saves
  bindings when it closes (Blizzard_SettingsPanel.lua OnHide, `SaveBindings`).
  Without that function, the key is set under Key Bindings only.
- The key shows in the button's bottom-right corner, the icon's darkest (Dyre, 1.11.1: "where the button is dark"; was top right), in bold (Dyre, 1.11.1: "Just make the font bold": the font object's own file and size (`KEY_FONT_GROW` 0; Dyre, 1.11.1: "shrink the font size a touch, keeping the darker weight", after size + 1 made Shift-Ctrl-T look too big), "OUTLINE, THICKOUTLINE" without MONOCHROME, white; 32 px wide, right-justified, so a long key is cut inside the gold edge) (`GetBindingText(key, 1)`, as
  Blizzard's ActionButton.lua) and in its tooltip ("Key: Shift-F", or how to set
  one), redrawn on UPDATE_BINDINGS.
- A macro cannot press it (`/click` does not press AddOn buttons), and it cannot
  go on an action bar; its key binding is how a keyboard or a controller presses
  it (the reason the macro could go, see "The targeting text"). `/dqt list` lists
  the names left out under the box's title; `/dqt debug` the button's state,
  letters, and text.
- Settings: first on the page "Target with", then the button's size (author: "Move and relabel
  the Size and reset size button up"): "Target button size", with no Reset row
  (author, 2026-11-28: "there is a default tick at 100% that serves the same
  purpose"). The toolkit's `AddWidgetSettings` always adds a Reset row, so
  Options.lua makes the slider itself (the toolkit's variable name, the widget's
  `GetSetting`/`SetSetting("scale")`) with the toolkit's
  `AddDefaultTick` (`SizeSliders`, as for the box), then "Target button opacity"
  the same way. With only "Macro" the size, opacity, and "Press the target
  button" key rows grey out (modify predicates, `DQT.UsesButton`), never hidden;
  the other key rows run /dqt commands and stay live. Only "Target with" and the
  greyed rows' tooltips name the macro (a test checks; RestedXP's own targeting
  macro is the one other). Then, last on the page (author, 2026-11-28: "add them to the
  dialog, and put all the keybinds beneath the target button section"): heading
  "Key Bindings" with the game's row for each binding of Bindings.xml, the target
  button's first, then add, add exact, remove, clear, re-sync (Options.lua
  `KEY_BINDINGS`). Without `CreateKeybindingEntryInitializer`, no heading and no
  rows.

### Cycling target groups (built, not released; Dyre approved the build 2026-11-29 after the probes passed)

As built (Macro.lua; the design and its probe evidence follow below):
- `DQT.PackGroups(targets, settings, limit, maxGroups)`: strict priority order, each
  group filled to `DQT.GroupLimit()` (BUTTON_LIMIT - 1, 255), with every fixed line;
  once a name does not fit in the last group (`DQT.MAX_GROUPS`, 10), every later
  name is left out ("Not targeted (no room)"). `BuildMacro` is group 1 at
  `MACRO_LIMIT`. Names keep the space after "]" (probe d); the marker line keeps
  its spaces and its `noharm` ((e) not measured; the 7-byte saving is not built).
- The button: attributes `dqt-group1..N`, `dqt-groups`, `dqt-next`; the wrap
  (`DQT.CYCLE_GROUP_PRE`, `CYCLE_GROUP_POST`, installed at the first write out of
  combat) as the cycle probe proved it ((a) swap on the same press, also in combat;
  (b) wrap; (c) the post-snippet sees the target that press found; (f) the read
  before the press sees a corpse). A write and the end of combat
  (`DQT.ResetCycle` from `FlushTargets`) put the counter at group 1. One group:
  the snippets do nothing. A probe holding the button sets `dqt-groups` 0, and
  the cycling snippet steps aside while the cycle probe's count is set.
- Refresh (Core.lua): the priority list packed for the box, `/dqt list`, and
  TomTom (`DQT.current`); "Macro" alone packs one group at 255. The button's groups
  come from `DQT.SeenFirst(targets)` (seen targets moved to the most wanted end)
  when anything is seen, else the same groups. The macro is `BuildMacro` of the
  plain list; with "Both", `current.notInMacro` (its left-out names) is the box's
  greyed "Not in the macro" section (`DQT.NOT_IN_MACRO_TITLE`).
- The scan: a frame on NAME_PLATE_UNIT_ADDED/REMOVED, UPDATE_MOUSEOVER_UNIT,
  PLAYER_TARGET_CHANGED, UNIT_DIED, and PLAYER_REGEN_DISABLED (each checked with
  `C_EventUtils.IsEventValid`). Finds: plates by token; mouseover and target reads
  by GUID (else name), each dropped after 30 s by a one-shot timer, at UNIT_DIED,
  or when a read finds that unit dead (by GUID, or by name for finds kept by name).
  Players, dead units, and units with a secret dead flag or both GUID and name
  secret give no find. A find matches a target by NPC ID, else by name as its
  line targets (exact: the whole name; similar: contained). A change of the seen
  set asks for the coalesced rebuild. Matching is incremental (1.11.1; Dyre,
  2026-11-30: "Yes, patch it", as cities show hundreds of plates): each find keeps
  the targets it matches and each target a count of its finds, so an event matches
  one find; the seen set and its signature are worked out once per change and shared
  with the glow; a new target list (different names, IDs, or kinds) recounts once;
  an event that changes no find (a player's plate) does nothing more. Target names
  are lowercased once per list. Measured offline (old vs new, per plate event): 500
  plates and 30 targets 4.4 ms vs 0.005 ms. Plate events stay synchronous (no
  same-frame merge): the glow follows each event at once.
- The glow: a gold `CheckButtonHilight` texture (ADD) on the button, shown while
  anything sought is seen, in combat too (Dyre, 2026-11-29: "Glow whenever near";
  he chose this over the first build, which in combat glowed only while the group
  the next press runs held a seen name). In combat the text cannot change, so a
  press may run another group first. Updated on finds, writes, presses
  (PostClick), and the start and end of combat.
- `/dqt debug`: the groups (names, letters), the counter, the wrap, the glow, and
  the seen set, for diagnosis only. The box, `/dqt list`, tooltips, and chat show
  only the priority list.
- Not measured in client before release: the whole flow (TESTING.md 47), the
  glow texture's look, and a dungeon (forbidden plates).

The design as approved, with its probe evidence:

Dyre: "We're going to create as many macros as it takes to fit all the mobs being
sought, in priority order. We're going to put the highest priority mobs in macro 1.
Next highest in 2, and so on. When the button gets clicked, we start with 1, then
cycle. The cycle will revisit 1 the most, 2 the next most frequently, and so on.
The '! Target' macro we write (if users opt in to the macro) will essentially be
the same as macro 1, with no ability to cycle. The button will cycle something like
this (assuming it takes, let's say 4 macros to fit everything) 1, 2, 1, 2, 3, 1, 2,
3, 4,... or something like that." Nothing here is built until Dyre approves it.

- A nameplate scan beside the cycling (Dyre, 2026-11-29,
  approved: "RareScanner is installed in the Forever folder. That's another
  approach - we read nameplates and mouseover events and highlight a targeting
  button if we find something we're scanning for. We can use mob id's and a
  hashtable lookup, which might work too."). Facts from RareScanner (read only,
  no code copied; `_forever_\Interface\AddOns\RareScanner\Core\Service\
  RSEventHandler.lua`): it registers NAME_PLATE_UNIT_ADDED and
  UPDATE_MOUSEOVER_UNIT (1029-1030), handles PLAYER_TARGET_CHANGED (234-259) and
  UNIT_DIED (217-231), turns a GUID into an NPC ID with
  `C_CreatureInfo.GetCreatureID` (203, 226, 248), checks `issecretvalue` on every
  GUID, name, and `UnitIsDead` read (44, 67, 77-78, 174-175), and a find in combat
  waits as `pendingToShow` until PLAYER_REGEN_ENABLED (185-194). Pinned source
  (943764493e): NAME_PLATE_UNIT_ADDED and NAME_PLATE_UNIT_REMOVED, and
  FORBIDDEN_NAME_PLATE_UNIT_ADDED/REMOVED for plates AddOns may not read
  (NamePlateManagerDocumentation.lua 90-145; Blizzard_NamePlates.lua 14-17);
  UNIT_DIED (UnitDocumentation.lua 4223-4231, payload unitGUID,
  `SecretWhenUnitIdentityRestricted`); `UnitGUID` is
  `SecretWhenUnitIdentityRestricted` (1241-1253), `UnitName`
  `SecretWhenUnitNameIdentityRestricted` (2489-2501); `GetCreatureID` takes
  secret arguments only from untainted code (CreatureInfoDocumentation.lua 50-62),
  so DQT checks `issecretvalue` before calling it.
  - Cycling stays the button's core; the scan adds the glow and found mob first (Dyre,
    2026-11-29: "Cycling will still be necessary; in Forever and Classic - the
    nameplate distance is hard-limited to 20m (IIRC), where /tar has a 100m range.
    Or the user could accidentally toggle off plates."). Checked: the nameplate
    distance is the CVar `nameplateMaxDistance`, default 45 on Forever and 41 on
    Classic Era (Ketho/BlizzardInterfaceResources Resources/CVars.lua, forever and
    classic_era branches); Classic Era's settings slider runs 20 to 41 (local
    classic_era source, Blizzard_SettingsDefinitions_Frame/Classic/
    NameplatesOverrides.lua 21-24), and Forever's settings have no distance slider
    (pinned Camelot/NameplatesOverrides.lua 34: "Classic-only settings, such as
    Nameplate Distance"). Whether the client caps a higher value, and the distance
    plates really appear at, are not in the source: the scan probe measures it.
    `nameplateShowEnemies` defaults to 0 on both (enemy plates off until the player
    turns them on). `/target` and `/targetexact` call `TargetUnit(name)` and
    `TargetUnit(name, true)` (pinned SlashCommands.lua 479-497); their range is in
    the client, not the source, so the probe tests `/targetexact` on a far mob.
    Without plates (off, or a mob beyond plate range) everything works through
    cycling, and only the glow and found mob first are missing; mouseover still
    feeds both.
  - Scan: a lookup table of the sought NPC IDs (each target's `id`, from QuestieDB
    or a guide; the hit list and names without an ID go in a name set, lowercased:
    an exact entry matches the whole name, a similar entry ("/tar") matches when
    the plate's name contains it). Events only: NAME_PLATE_UNIT_ADDED reads the
    plate unit (not a player, not dead, GUID and NPC ID when not secret, else the
    name when not secret, else ignored) and keeps a find keyed by the plate token;
    NAME_PLATE_UNIT_REMOVED drops it; UNIT_DIED drops the find with that GUID
    (when not secret); UPDATE_MOUSEOVER_UNIT and PLAYER_TARGET_CHANGED read the
    unit the same way, for mobs with no plate (plates off), keyed by GUID, each
    dropped by UNIT_DIED, by a later read that finds it dead, or by a one-shot
    `C_Timer.After` (proposed 30 s; a single timer per find, not polling). FORBIDDEN_
    plates (instances) are never read. The sought set is rebuilt with each
    targeting rebuild; finds are matched again then.
  - Found mob first (Dyre, 2026-11-29, approved; replaces "glow only"): when the
    scan sees one or more sought live mobs, the button glows and, out of combat,
    its text puts the most wanted of the seen mobs first. The reason, to keep: "the
    glow makes a promise": a press must get the mob the glow is about. How:
    - The priority list is reordered for the button only: the seen names first,
      among themselves by priority, then every other name in priority order. That
      list is packed into groups as usual (each filled to 255 bytes), so group 1
      starts with the seen mob and is filled with the most wanted of the rest; no
      name is lost, the ones pushed out of group 1 move into the next groups.
    - The counter: each such rewrite (out of combat only) puts the counter back to
      group 1, so the seen-first group takes group 1's slot and the next press gets
      the seen mob. With reset after a hit, a press that finds it starts the next
      search at group 1 again; a miss moves on through the groups as designed, so
      the far, more wanted mobs stay one press away.
    - When: the near set's changes ask for the usual coalesced rebuild (0.2 s);
      only a change of the seen names (not a plate of a mob already seen) rewrites.
      In combat nothing secure changes: the glow still shows and a press runs the
      cycle as it stands. At PLAYER_REGEN_ENABLED the latest seen set applies.
    - When nothing sought is seen any more (plates gone, corpse, out of range, the
      mouseover find expired): the plain cycle text again, out of combat, counter
      at group 1, glow off.
    - In combat the glow cannot keep its promise if the next press runs another
      group. Decided (Dyre, 2026-11-29: "Glow whenever near"): the glow shows
      whenever a sought live mob is seen, in combat too.
  - Glow: a plain texture on the button (built in, ADD blend), shown as above and
    hidden when the near set empties (the last find removed, died, or expired). A
    texture is not a protected frame, so it changes in combat too. It shows only
    while the button is shown: with "Macro" alone there is no glow and no found
    mob first.
  - The macro: "! Target (DQT)" stays plain group 1 of the priority list, never
    scan-driven. A macro also changes only out of combat, every `EditMacro` writes
    the player's macro list, and plates come and go often, so following the scan
    would rewrite it many times a minute; it has no glow to make a promise; and
    the "Not in the macro" indicator then stays true. No reason found otherwise.
  - UI: still the pure priority list; the glow is the only player signal. No
    near-name highlight in the box, and the box's order does not change when the
    button's does.
  - What the probes must confirm first: the scan probe, (e) that a plate's name or
    NPC ID is readable out of combat in the open world (without that, no found
    mob first), and (f) that NAME_PLATE_UNIT_ADDED arrives as a mob comes into
    plate range; the cycle probe (a) that a text set on the button runs on the next
    press. The delay from a plate appearing to the new text is the event plus the
    0.2 s coalesce, out of combat; the scan probe's saved log gives each read's
    time since the probe started (`at`), so a sought mob's first read can be
    compared with when it came into view.
  - Dead mobs: a find is dropped at UNIT_DIED, at plate removal, and when a read
    shows `UnitIsDead` (checked with `issecretvalue`; a secret value drops the
    find); a corpse never keeps the glow.
  - Settings (recommendation): none new. Nameplates follow the player's own game
    settings; with enemy plates off, only
    mouseover and target reads find mobs, and friendly NPCs (turn-ins) need
    friendly plates on. The README says so. A glow switch only if players ask.
  - `/dqt debug` lists the finds (token or GUID, name, ID), for diagnosis only.
- Why: the client runs only the first 256 bytes of the button's text (measured,
  see "The target button"), and every group needs its own fixed lines, so one
  text holds about 3 names (2 to 4). 18 names need about 6 groups.
- Groups, not macros: each group is an attribute on the one secure button,
  `dqt-group1` to `dqt-groupN`, plus `dqt-groups` (N), set out of combat at each
  rebuild. No character macros (slot limits). Built greedily: the most wanted names
  fill group 1 until the next does not fit, then group 2, and so on, each group in
  the live-first form with its own `/cleartarget`, marker line, opener, and
  `/targetlasttarget [dead]` (question 4: in every group). Every group is built at
  255 letters (`MACRO_LIMIT`), one under the button's 256, so group 1's text is
  the "! Target (DQT)" macro's text exactly; the macro never cycles.
- Fill each group (Dyre, 2026-11-29: "Make sure we fill each macro as full as we
  can, not a fixed 3 mobs"): a group takes names in priority order until the next
  one does not fit in 255 bytes, then the next group starts with that name. Never
  a fixed count. The refinement (a later, shorter name moves up into an earlier
  group's leftover space): not recommended, and with the pure priority list rule
  (below) nothing may change the order a player sees. It never pushes a more
  wanted name into a later group, but the moved name is then searched before more
  wanted names of the next group, and with reset after a hit it is found first
  when both are near: that bends "priority first". Measured on 18 real quest names (Teldrassil,
  Elwynn, Darkshore; pack.lua in the session scratchpad): strict packing and the
  refinement gave the same groups (5 groups of 4,4,4,4,2 with no opener; 6 of 3
  with `/startattack`), so it buys nothing typical.
- Shortest text (Dyre, 2026-11-29: "use the shortest possible commands for each
  command we use; compress as much as possible"), never changing behavior:
  - Commands. The aliases are the `SLASH_<KEY>n` globals; every alias of a key on
    the secure list runs from the button (SlashCommands.lua 341-345
    `CheckAddSecureSlashCommand` puts the key in `SecureCmdList`; CLEARTARGET 541,
    TARGET_EXACT 489, TARGET 479, TARGET_LAST_TARGET 547, STARTATTACK 348, USE 378;
    TARGET_MARKER 1451 is a plain slash command, as today). Ketho's GlobalStrings
    (forever branch, all 11 locales, and classic_era enUS) give each key an
    English pair in every locale (deDE `SLASH_CLEARTARGET2 = "/cleartarget"`,
    frFR `SLASH_TARGET_EXACT1 = "/targetexact"`, ...). Shortest English forms:
    `/cleartarget` 12, `/targetexact` 12, `/targetlasttarget` 17, `/startattack`
    12, `/use` 4, `/tm` 3: what DQT already writes. No `/tex` alias exists in any
    locale. Shorter local aliases exist only in some languages (ruRU `/ц` for
    /target, esES `/mo` for /tm, deDE `/zm`), so none is used. `/tar` (4) is
    `/target`, which matches similar names, not exact ones: a behavior change, so
    not used for quest names.
  - Marker line, sure (7 bytes): `/tm [harm,nodead] !8; [exists,nodead] !4`.
    `SecureCmdOptionParse` takes the first clause that matches, so the second
    clause runs only when the first failed; with `exists,nodead` the target then
    cannot be harm, so `noharm` adds nothing. With one marker set to None, the
    other clause keeps its full form (`[exists,noharm,nodead]` for the NPC alone).
    47 to 40 bytes.
  - Probe first (not in the design until the client accepts them): no spaces in
    the marker line, `/tm [harm,nodead]!8;[exists,nodead]!4` (3 more bytes, 37).
    Measured and dropped: no space between a condition and its argument
    (`/targetexact [noexists][dead]Name` did not target, Dyre, 2026-11-29), so the
    space stays in name lines and in `/use [harm,nodead] Name`.
  - Kept, needed for behavior: `/cleartarget` (without it a first line that finds
    nothing leaves the player's own live target, and the later lines then never
    run); the first name line already has no condition; every later line needs
    `[noexists][dead]` (16 bytes; no shorter spelling: `noexists`, `dead`,
    `nodead`, `harm`, and `exists` have none), and a line holds one name, so
    nothing can be shared between name lines; the space after each command (the
    chat parser splits the command at the first space); `/targetlasttarget
    [dead]`; `/startattack [harm,nodead]`; the `!` before each marker.
  - Fixed lines per group: 86 bytes now, 79 with the sure saving, 76 if the probe
    passes (no opener; 27 more with `/startattack`). Names per group with typical
    names: 3 to 4 (4 for short names, 2 for 20-letter names with a long spell
    opener); the savings add a fourth name in some groups, not in all.
- The switch per press, in combat too: `SecureHandlerWrapScript(button, "OnClick",
  header, pre, post)` with a header made from `SecureHandlerBaseTemplate`, as Dyre's
  Threat and Combat Tools' "Next marker" (../DyresCombatTools/TankButtons.lua
  `CreateNextButton`, `NEXT_MARKER_SNIPPET`, which sets `macrotext` in its
  pre-snippet). Pinned source (Gethe/wow-ui-source 943764493e, read 2026-11-29):
  SecureHandlers.lua `Wrapped_Click` (272-290) runs the pre-body, then
  `securecall(SafeCallWrappedHandler, ...)`, the button's own OnClick, then the
  post-body only when the pre-body returned a message (its second value).
  SecureTemplates.lua `SECURE_ACTIONS.macro` (450-463) reads `macrotext` with
  `SecureButton_GetModifiedAttribute` when the action runs, so a pre-snippet's
  `self:SetAttribute("*macrotext1", ...)` takes effect for that same press.
  RestrictedFrames.lua `HANDLE:SetAttribute` (522-535) allows string values and
  names without a leading "_". `IsWrapEligible` (267-269): in combat the wrapper
  runs only for a protected frame; the button is a SecureActionButton, so it is.
  The pre-snippet acts only on the release of the left button (`not down and
  button == "LeftButton"`): `useOnKeyDown` is false, so the action runs on the
  release, and the right-click hit list texts stay as they are.
- Question 1, the order. Two ways, compared:
  - Dyre's fixed order: passes of growing length, 1,2, then 1,2,3, then 1..N, then
    again (for N=4: 1,2,1,2,3,1,2,3,4; group 1 and 2 each 3 times in 9 presses,
    group 4 once). Needs only counters (`dqt-pass`, `dqt-pos`) in the pre-snippet.
    Its catch: it ignores what a press found. After a hit, the next press moves on
    to a less wanted group although group 1's mobs are near, and reaching group N
    takes up to N(N+1)/2 - 1 presses (20 for N=6).
  - Reset after a hit: the post-snippet reads the result with `SecureCmdOptionParse`,
    which the restricted environment has (RestrictedEnvironment.lua 82,
    DIRECT_MACRO_CONDITIONAL_NAMES, with UnitExists and UnitIsDead). A press that
    found a live unit sends the next press back to group 1; a miss advances to the
    next group. So presses scan 1, 2, 3 ... until a mob is found, and the next
    search starts at 1 again. The catch: after a press found only a corpse, the
    go-back line brings back the player's old target; if that target was alive, the
    post-snippet sees a live target and counts a hit, so the scan never leaves
    group 1 while corpses of its names lie near. The guard: the pre-snippet reads,
    before the action, whether the player already had a live target
    (`[@target,exists,nodead]`) and passes it in its message; a live target after
    the press counts as a hit only when there was none before. With a live target
    before, the result cannot be told apart, so it counts as a miss and advances
    (the common flow, kill then press on the corpse, is not affected).
  - Recommendation: reset after a hit, with that guard, scanning 1, 2, ... N on
    misses; it revisits group 1 most in practice (after every hit), which is what
    Dyre asked for, and reaches group N in at most N presses. Dyre's fixed order is
    the fallback if the probe shows the post-snippet cannot see the target the same
    press found.
- Question 2: a rebuild that changes the groups (out of combat; in combat it waits
  for `PLAYER_REGEN_ENABLED`, as today) writes every group, sets `*macrotext1` to
  group 1, and puts the counter back to group 1. The counter also goes back to 1
  at `PLAYER_REGEN_ENABLED` (as "Next marker" does), so each fight starts at 1.
- Question 3: one group only: no wrap work at all (the pre-snippet returns at once
  when `dqt-groups` is 1), the same as today.
- A pure priority list in the UI (Dyre, 2026-11-29: "Keep the UX a pure priority
  list, do not try to predict which macro each mob is in or present it to the
  user"): the Target Box, `/dqt list`, tooltips, and chat show the priority list
  as today. No group numbers, no group labels, no cycle position anywhere a
  player looks (design question 5 is dropped). `/dqt debug` alone shows the
  groups (N, each group's names and letters), the counter, and the last result the
  post-snippet saved (hit, miss, or unclear), for diagnosis; it is not part of the
  player's view.
- The one indicator (Dyre, 2026-11-29: "the one visual indicator we should give,
  if the user selects the ! Macro, we should show what falls out of 256 (macro
  1)"):
  - "Button": no indicator; the button cycles through every name, and the box
    lists them all as targets.
  - "Macro": as 1.9.2 does, the names that do not fit in the macro (group 1, 255
    bytes) show greyed in their own section, "Not targeted (no room)", and `/dqt
    list` under the same title.
  - "Both" (recommended, for Dyre to decide): the targets section lists every name
    (the button reaches them all), and a greyed section titled "Not in the macro"
    lists the names past group 1, the same names, again, so the player sees what
    the macro misses without the button seeming to miss them. `/dqt list` says
    "Not in the macro:" the same way. The section's tooltip: "The button still
    looks for these; the macro holds only the first few." (Alternative: no
    indicator with Both; rejected, because then a player who presses the macro
    does not know what it misses, which is what Dyre asked to show.)
  - The group cap (question 8) conflicts with "no indicator" for the button:
    names past the last group are not searched. Recommended: keep the cap high
    enough that this is rare, and show those names greyed under "Not targeted (no
    room)" as today, since that is true for the player and shows no groups. For
    Dyre to decide.
- The probes are built (Dyre, 2026-11-29: "build the probes from your design, so
  he can run them in game"; Macro.lua, after the button probe; TESTING.md 45 and
  46); the feature is not. Built as below, with these choices: `/dqt cycle_probe
  [n] [name]`, n 2 to 8 (default 4), the name typed or the target's; group 2 has
  the name with a space, group 3 without (`[noexists][dead]Name`), group 4 the
  spaceless marker line; each group's first line `/dqt probe_group k` prints the
  group that ran, and a `PostClick` hook prints the group the snippet chose and
  the target before and after. The wrap (`DQT.CYCLE_PRE_SNIPPET`,
  `CYCLE_POST_SNIPPET`) is installed at the first probe and stays until /reload;
  with `dqt-probe-count` 0 it does nothing. The scan probe's saved log is
  `DyresQuestTargetingDB.scanProbeLog` (at most 300 reads, a character key of the
  profile; repaired on load), chat at most 30 unit lines, then a summary at "off".
  `CheckInteractDistance` and registering an event this client may lack
  (`C_EventUtils.IsEventValid` when present, else `pcall`) are the probe
  exception to the no-blanket-pcall rule: diagnostics that report their own
  failure. All three probes share the button hold: rebuilds wait, and each probe's
  "off" (out of combat) writes the targeting back.
- Measured with the cycle probe (Dyre, Forever, 2026-11-29): on every press, out of
  combat and in combat (presses 6 to 10 in a fight), "group k ran" and "chose group
  k" named the same k: a pre-snippet's text swap takes effect on the same press,
  also in combat (a). The counter wrapped 1, 2, 3, 4, 1 (b). (c) to (e) were not
  tested: "%T" typed in chat is not expanded (only macros expand it), so groups 2
  and 3 looked for the literal "%T". The probes now read the target's name for
  "%t" (any case) or no name.
- Second cycle probe run (Dyre, Forever, 2026-11-29, Wildthorn Stalker; presses 1
  to 5 out of combat, 6 to 11 in combat): (a) and (b) again. (c) group 2 read
  "after live" each time it ran (presses 2, 6, 10; 6 and 10 in combat): the
  post-snippet sees the target that same press found, in and out of combat, so
  reset after a hit can be built. (d) group 3, the name right after "]" with no
  space, read "after none" every time (presses 3, 7, 11) with a live Wildthorn
  Stalker near: the spaceless form does not target. The space stays; that saving
  is dropped from the design. (e) not readable from this run: group 4
  (`/dqt probe_group 4` and `/tm [harm,nodead]!8;[exists,nodead]!4`) marks the
  current target and targets nothing itself, and group 3 before it starts with
  `/cleartarget` and found nothing, so group 4 always ran with no target ("after
  none"); a marker is not readable from AddOn code (`GetRaidTargetIndex` is
  secret), so only a skull seen on the mob answers it. (f) measured (Dyre, Forever,
  out of combat, a Wildthorn Stalker's corpse targeted): "press 10 chose group 2;
  target before dead, after live". The pre-snippet's read sees a dead target
  before the press, which the reset-after-hit guard needs. Group 2 is
  `/cleartarget` and `/targetexact Wildthorn Stalker` (no live-first condition),
  and it found a live one, not the corpse: in this case `/targetexact` picked a
  live unit (the nearest, or the live one; not known which). Not known whether
  that press came from the key or the mouse.
- Scan probe run 1 (Dyre, Forever, open world, out of combat, enemy plates on,
  nameplateMaxDistance 41): every line was a mouseover line, with the GUID and NPC
  ID readable ("guid ok", an ID) and the name readable, also beyond 28 yd with no
  plate. So mouseover reads work out of combat, at any range, without a plate. No
  plate line appeared, though a mouseover line said "plate yes". Causes in the
  probe: it logged each mob once across all kinds (a plate for a mob first read by
  mouseover was dropped as seen), one 30-line cap was shared by every kind, and
  plates shown before the probe started fired NAME_PLATE_UNIT_ADDED before it
  listened. Fixed: each kind logs its own reads with its own 20-line cap, plates
  already shown are read at the start ("plate at start", tokens nameplate1 to
  40), the start line says how many events registered, and `/dqt scan_probe
  status` gives the counts (plate adds and removes) without stopping. Run 1's
  summary (old probe): plates added 24, removed 24, forbidden 0, mouseover 69,
  target 14, died 2; 11 units, GUID readable 11, secret 0, names readable 11: the
  plate events did fire; only their lines were dropped.
- Scan probe run 2 (Dyre, Forever, open world, plates on, nameplateMaxDistance 41,
  Wildthorn Stalker on the hit list): "events 6 of 6"; plate lines for Ashenvale
  Bear, Wildthorn Stalker, and Shadethicket Moss Eater, both "within 28 yd" and
  "beyond 28 yd"; in combat, "plate nameplate1, guid ok, id 3809, name Ashenvale
  Bear, dead no, beyond 28 yd, plate yes, sought no, combat yes": GUID, NPC ID,
  and name readable in combat too; "sought yes" for Wildthorn Stalker on plate,
  target, and mouseover lines; a dead one read "dead yes". Summary: plates added
  10, removed 10, forbidden 0, mouseover 3, target 5, died 1 (GUID secret 0);
  reads 12: GUID readable 12, secret 0; names readable 12; sought 6. So in the
  open world the scan's reads (plates, mouseover, target, deaths) work in and out
  of combat, and found mob first and the glow can be built. Not tested: a dungeon
  (forbidden plates, secrets), the targeting range (`scan_probe target`),
  `cycle_probe updown`, and the spaceless marker line (e).
- One keystroke, two clicks? (Dyre, 2026-11-29, the lead's question.) The binding
  has `runOnUp` and the button takes "AnyUp" and "AnyDown", so the button's OnClick
  may run on the key-down and the key-up. But `SecureActionButton_OnClick`
  (pinned SecureTemplates.lua 802-826) runs the action on one half only: on the
  release with `useOnKeyDown` false (DQT's setting), on the press with it true. So
  today one keystroke runs one group, and a key-up `/cleartarget` cannot undo a
  key-down find. A second action per keystroke exists only with the attribute
  `pressAndHoldAction`: the press runs "type", the release runs "typerelease"
  (787-790, 724), for a key only; a mouse click acts once, on the release
  (`isSecureMousePress`, 808-811). Whether a CLICK binding counts as a key here
  (`isKeyPress`) is decided in the client, not the source. `/dqt cycle_probe
  updown` tests it: it sets `pressAndHoldAction` and `typerelease` "macro", the
  key-down runs group k, and the key-up runs group k+1, or nothing when the
  key-down found a live target it did not have before (the post-snippet's read,
  `dqt-probe-downhit`); `GetMouseButtonClicked` (restricted environment) tells a
  mouse click, whose down half runs nothing. Not part of the design unless the
  probe shows it works and Dyre wants two groups per keystroke.
- Question 7, probe first (before any build): `/dqt cycle_probe [name]`, out of
  combat, sets 4 groups on the button with the same wrap snippets: group 1
  `/dqt probe_group 1` and `/cleartarget`; group 2 `/dqt probe_group 2`,
  `/cleartarget`, and `/targetexact <name>` (the typed name, else the current
  target's name); group 3 `/dqt probe_group 3`; group 4 `/dqt probe_group 4` and the short marker line (d). The post-snippet saves what it
  read (`[@target,exists,nodead] live; [@target,exists] dead; none`) and the
  pre-snippet's "live before" in attributes, and a `PostClick` hook prints "DQT:
  cycle probe: group 2 ran; before: none; after: live". Checks: (a) out of combat
  and in combat, presses print groups 1, 2, 3, 4, 1 in turn, so the pre-snippet's text
  swap works for that same press; (b) near a live <name>, group 2's "after" says
  live, so the post-snippet sees the target the same press found; (c) after
  killing it, with the corpse targeted, the press says "before: dead". `/dqt
  cycle_probe off` (or /reload) removes the probe's texts (the wrap stays, and does
  nothing while `dqt-groups` is unset). If (a) fails, cycling cannot be built this
  way; if only (b) fails, Dyre's fixed order is used. (d) Short forms: group 2's
  line is `/targetexact [noexists][dead]<name>` with no space, after a
  `/cleartarget`, so "after: live" also proves the client reads a name right after
  `]`; a fourth group `/tm [harm,nodead]!8;[exists,nodead]!4` on a live mob (out
  of a raid) shows whether the spaceless marker line marks (skull on a mob,
  triangle on an NPC).
- Scan probe (before any scan code): `/dqt scan_probe` (on/off, out of combat to
  start, not in the usage) registers NAME_PLATE_UNIT_ADDED/REMOVED,
  FORBIDDEN_NAME_PLATE_UNIT_ADDED, UPDATE_MOUSEOVER_UNIT, PLAYER_TARGET_CHANGED,
  and UNIT_DIED and prints one line per new unit (not per event repeat): "DQT:
  scan probe: plate add nameplate3, guid ok, id 2033, name Elder Nightsaber, dead
  no, sought yes, combat no", with "secret" or "none" in place of a value. Its
  answers decide the build: (e) in the open world, out of combat and in combat,
  are plate GUIDs, NPC IDs, and names readable; (f) do plate add and remove fire
  as mobs come in and out of range, and does UNIT_DIED arrive with a readable
  GUID; (g) with enemy plates off, do mouseover and target reads still give IDs;
  (h) in a dungeon, which events arrive (FORBIDDEN_ only?) and what is secret;
  (i) friendly NPC plates (turn-ins) with friendly plates on; (j) the distance a
  plate first appears: each line also gives `CheckInteractDistance` tiers (28 yd
  follow, 10 yd trade/duel; the call may be refused or secret in combat, and the
  line then says so) and, for a plate, whether it is beyond 28 yd, with
  `nameplateMaxDistance`'s value from `GetCVar`; (k) range of the targeting: with
  a far sought mob in sight but no plate, `/dqt scan_probe target <name>` runs
  nothing secure itself but tells the player to press the button and logs, at
  PLAYER_TARGET_CHANGED, whether the far mob became the target (and its tier). If
  plates give nothing readable in the open world, the scan is not built; cycling
  works without it.
- Question 8, limits: attribute values have no documented size limit; each group
  is at most 255 letters. The number of groups is capped (proposed 6, about 18
  names; Dyre to decide), so a long hit list plus droppers does not make group N
  unreachable. Names past the cap show under "Not targeted (no room)".
- "Target with": "Macro" alone holds group 1 only (the indicator above); "Both":
  the button cycles, the macro is group 1.

### Target nearby quest mobs (built, not released; Dyre, 2026-12-13)

- CookieCurse asked on CurseForge for the mobs of every quest in the log. Dyre:
  "obviously make it an option, off by default. I'll see how cluttered the UX is."
- `db.nearby`, "Target nearby quest mobs", greyed out without Questie. Quest.lua
  `DQT.NearbyTargets`: for each other quest in the log, its targets as the focused
  quest builds them (`ObjectiveTargets`), kept when Questie's nearest spawn
  (`QuestieDB:GetNPC` spawns, `DistanceUtils.GetNearestSpawn`) is within 90 yd, the
  `/target` range ("generally about 90 yards", Wowpedia MACRO_target). One entry
  per name, the nearest; source "nearby", detail the quest's title.
- Least wanted of all: before the focused quest's names and the hit list
  (Core.lua `DQT.Refresh`). Past the group cap they show as "Not targeted (no
  room)". The box shows them in their own section, "Nearby, from your other
  quests", not draggable; TomTom and the focus-change chat line ignore them.
- Events only: PLAYER_STOPPED_MOVING and the three zone events ask for a rebuild
  (out of combat). A rebuild measures again only out of combat, after a quest
  event (`DQT.MarkNearbyDirty`) or a move of 20 yd or more; otherwise it keeps the
  last list. A pass while Questie cannot be read keeps nothing.
- The nearby probe that measured the cost (0.47 ms average, 14.85 ms longest, 22
  quests, Dyre's run) is removed.

### Show nameplates farther away (built, not released; Dyre, 2026-12-13)

- Dyre: "Add an option to set nameplateMaxDistance CVar with a checkbox." The
  older "Settings (recommendation)" above was an agent's, not a rule of Dyre's.
- Dyre: "The one owner is the Toolkit, but users can set it in either addon."
  With Dyre's Toolkit 2.28.0 or later (`DyresToolkit.AddNameplateRangeSetting`),
  DQT's page shows the toolkit's checkbox, and the toolkit keeps the choice per
  character (`DyresToolkitCharDB`) and changes the CVar; Dyre's Debuff Tracker
  shows the same checkbox. DQT's own copy below is the fallback for an older
  toolkit, or none (`DQT.ToolkitOwnsPlates`).
- Fallback: `db.farPlates`, off by default; on sets `nameplateMaxDistance` to 80
  (`DQT.FAR_PLATE_DISTANCE`, the value RareScanner's page gives Classic players).
  `db.farPlatesOld` (a character key) keeps the value DQT replaced; off puts it
  back only while the CVar is still 80, so a value set by the player or another
  AddOn stays.
- The CVar is per character and secure (Ketho/BlizzardInterfaceResources
  Resources/CVars.lua, classic_era), so `DQT.ApplyFarPlates` (Core.lua) changes it
  only out of combat and waits for PLAYER_REGEN_ENABLED otherwise. It runs at
  login, at a profile copy, and from the checkbox.
- Checked in game (Dyre, 2026-12-13): the client keeps 80 with the setting on,
  and 41 without it.

### Commands

- Key bindings (author-approved, 1.4.1): Bindings.xml, header
  "Dyre's Quest Targeting", category "Dyre's AddOns" on every binding (Toolkit lead,
  2026-11-26, Dyre: ours "should not be there" under AddOns; Toolkit 2.16.0 does the
  same): the category is the section's name (Keybindings.lua `GetBindingCategoryName`,
  a global's text or the string itself), and a header only makes a blank gap. Keys
  are saved by binding name, so bound keys stay. With "Add
  target to the hit list", "Add target to the hit list (exact name)", "Remove
  target from the hit list", "Clear the hit list" (author, 2026-11-28), "Re-sync
  with your active guide", and "Press the target button" (a CLICK binding; see
  "The target button"). Each runs `SlashCmdList.DYRESQUESTTARGETING` with `add`,
  `add_exact`, `remove`, `reset`, or `resync`, so it has the same checks and works in combat;
  no new global and no button click (`/click` does not press AddOn buttons). The
  `BINDING_` names are set in Core.lua. The game reads Bindings.xml by name, so the
  TOC does not list it.
- `/dqt` opens the settings (author-approved; not in combat, where it says
  so), as `/dqt options` does. `/dqt list` lists the focused quest, the names
  most wanted first with where each came from (and drop rates), names left
  out, and whether QuestieDB is loaded. `add`, `add_exact`, `remove`,
  `reset` (the hit list), `on`, `off` (targeting), `resync` (the active guide), `unlock` and `lock`
  (the toolkit's `Unlock`/`Lock`, as `/mtf` and `/dbr`: the toolkit's one
  `Dyre:` line, no DQT line), `reset_box` (`ResetWidgets`, then the button beside the box; not `reset`, which
  already clears the hit list), `debug` (runs even when DQT is unavailable; 1.8.1 adds the client's `GetLocale()` and
  QuestieDB's name language, `LibQuestieDB.l10n.currentLocale`, a private field shown only,
  because QuestieDB 1.1.4 has French names for 10,945 of 15,560 NPC IDs and the rest stay English). Backup slash `/questtargeting`; a clash on `/dqt` is
  reported once at login.

### Later (discussed, not agreed to build)

- Delete-cheapest-junk is skipped: Scrap already has that keybind. (TomTom's
  own quest waypoints are off on Forever, so DQT points TomTom through
  Questie; see above.)
- Interacting with the found NPC by turning the same key into
  `INTERACTTARGET` out of combat (two presses).
- Not built (author, 2026-10-21: "not worth it"): without Questie, pointing
  TomTom at the quest's map icon (`C_QuestLog.GetQuestsOnMap`; the game's own
  super-track arrow already points there) and turn-in names parsed from
  `GetQuestLogCompletionText`. No client API gives item droppers or
  objective NPC IDs.

## Project structure

- Runtime files: DyresQuestTargeting.toc, Commands.lua, Core.lua, Quest.lua,
  Macro.lua, Box.lua, Options.lua, loaded in that order, and Bindings.xml (the key
  bindings, read by the game by name). Commands parses `/dqt`; Core
  owns saved settings and their repair, the login banner, install and API
  checks, slash conflict reporting, the hit list, refresh scheduling, joining
  Dyre's Toolkit, and startup; Quest builds the focused quest's names; Macro builds the target
  button's text, owns the button, and deletes the old macro once; Box draws the Target Box; Options owns the settings page and
  the spellbook list.
- The suite loads the real Dyre's Toolkit (Core, Layout, Widgets, Settings,
  Profiles) from ../DyresToolkit when that folder exists, else the copy in
  tests/toolkit (as in CI; `DQT_VENDORED_TOOLKIT=1` uses the copy locally too). No test compares the copy with the toolkit (author: shared files
  are not checked byte for byte); a test checks the contract and the
  functions DQT calls. Refresh the copy when CI needs newer toolkit behavior.
- artwork/ holds the logo (SVG source, 1024 and 512 PNG renders) and
  screenshots/ for listings; it is never packaged.
- tests/run.lua holds the Lua 5.1 mock suite. tests/test_*.py cover the
  release helpers in scripts/. .github/workflows/ holds CI, opt-in publishing,
  and the approval gate check.
- README.md is the user-facing overview, TESTING.md the verification method,
  source evidence, and in-client checklist, docs/RELEASE_PLAN.md the release
  process, docs/CURSEFORGE_LISTING.md the CurseForge form text, and
  CHANGELOG.md the per-release change list.
- Documentation describes purpose, design, rules, and methodology. Do not add
  dated status reports or test-result logs to the docs; CHANGELOG.md is the
  release record. Keep README's claims true.
- The project uses the MIT License. The public author name is `Dyre` (TOC
  `## Author`, login banner, listings); LICENSE holds the name Dyre, and the release builder requires that exact notice.
- The TOC has `## Group: DyresToolkit`, so DQT nests under Dyre's Toolkit in
  the in-game AddOn list. Its `## Category: Quests` groups it only when the
  toolkit is missing; keep that identical to the CurseForge main category,
  because the list groups by exact text.
- No runtime assets besides Bindings.xml (author-approved, 1.4.1). Add none
  without agreement.
- Git origin: git@github.com:Dyres-Addons/DyresQuestTargeting.git (public, as
  all of the author's AddOns). Inspect Git state before acting and preserve
  user work. Text is LF under .gitattributes.

## Client and API verification

- Target: Forever beta 1.60.1, build 70450, Interface 16001, Lua 5.1. Pin
  source review to Gethe/wow-ui-source commit
  `943764493e6b16d63ded3ab304150d1f05e58b57` (the 70338 source; the client
  is tested on 70450). Treat target-client
  documentation and FrameXML as authoritative; Retail and Classic examples are
  references only. Forever is game type "Camelot" (`WOW_PROJECT_ID` 18).
- Do not gate the runtime on client version, build, Interface, or class. Gate
  only on required APIs (Core's `REQUIRED_APIS`; an entry may list
  alternatives, any one of which is enough) and on a quest focus to follow.
- The target client has Midnight's secret values and AddOn restrictions. Never
  compare, concatenate, index, or print a value that may be secret: check
  `DQT.IsSecret` first and print with `DQT.Describe`.
- Never register `COMBAT_LOG_EVENT_UNFILTERED`: the client refuses it.
  `/click` does not press AddOn buttons. Macros change only out of combat.
- WoW APIs can return no values rather than nil; store results in locals before
  passing them to `tostring`. The client may not show Lua error popups, so
  diagnostics report errors in chat.

## Clean coding

- Lua 5.1 syntax and libraries only. Four-space indentation. Prefer local
  variables and functions; share state through the AddOn namespace. Expose
  globals only when WoW requires them (slash commands, saved variables),
  prefixed `DyresQuestTargeting` or `DQT`.
- Centralize meaningful constants; avoid unexplained magic numbers.
- Comment sparingly: non-obvious intent, API constraints, or tradeoffs.
- Event-driven work only; no polling or idle `OnUpdate` handlers.

## Safety and error reporting

- Validate commands and names before changing settings or the targeting. Treat bad
  commands, missing APIs, and mixed installs as expected failures with concise
  feedback prefixed `DQT:`.
- Never prompt or open popups in combat. Never swallow errors with blanket
  `pcall` handlers or replace the error handler. The exceptions: a diagnostic
  that reports its own failure in chat (`/dqt button_probe`), and the one call
  into Zygor's `GetTranslatedNPC` (an error there is no translation).
- Repair saved settings on load so a damaged or older table cannot break DQT.
- Startup is driven by Core at `PLAYER_LOGIN`; never rely on event handler
  order between files.

## Testing and documentation

- Run `tests/run.lua` with Lua 5.1 and `luac5.1 -p` on every Lua file (Mage
  Tools Forever's `.tools/` has portable copies). Run
  `python -m unittest discover -s tests -p 'test_*.py'` and actionlint on
  workflow changes. Report actual results; never invent them.
- Add focused tests alongside behavior changes. Mocks cannot prove
  protected-action rules, secret-value behavior, or taint; those need the
  in-client checks in TESTING.md.

## Releases and collaboration

- Read docs/RELEASE_PLAN.md before packaging or changing release automation.
- Do not create commits, repositories, tags, uploads, or releases unless asked.
- Every release needs a `## <version>` section in CHANGELOG.md with
  player-facing changes; the builder puts it at the top of release-notes.md
  and fails without it.
- Package only DyresQuestTargeting.toc, Commands.lua, Core.lua, Quest.lua,
  Macro.lua, Box.lua, Options.lua, Bindings.xml, and LICENSE under the top-level
  `DyresQuestTargeting/` folder, named
  `DyresQuestTargeting-<version>-forever.zip`, with the builder's
  BigWigs-format `release.json` (flavor `forever`) attached for WowUp.
- Publishing requires repository variables `ENABLE_GITHUB_RELEASES='true'`
  and, for CurseForge, `ENABLE_CURSEFORGE_UPLOADS='true'`, plus
  `CURSEFORGE_PROJECT_ID`, `CURSEFORGE_GAME_VERSION_ID`, and the `release`
  environment secret `CF_API_TOKEN` (an environment secret, never a repository
  secret). Both publish jobs use the `release` environment with a required
  reviewer; verify the gate with `gate-check.yml` before enabling publishing.
- Action pins are full commit SHAs; review any pin change against the GitHub API.
- Commit messages, when requested: imperative, capitalized subject, at most
  about 50 characters, no ending punctuation; short wrapped body when useful.
