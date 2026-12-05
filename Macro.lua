local _, DQT = ...

-- The target button's macro text (author, 2026-11-28): the target button does the
-- targeting. Dyre: a controller presses the button through its key binding, so no
-- one needs an action bar slot, and he played 4 to 5 hours with the button alone.
-- Icon file ID 132177, "Hunter Marksman", for the button and the macro.
local BUTTON_ICON = 132177
-- Constants.MacroConsts (MacroConstantsDocumentation.lua); the MAX_*_MACROS
-- globals exist only once Blizzard's Macro window has loaded.
local DEFAULT_ACCOUNT_MACROS, DEFAULT_CHARACTER_MACROS = 120, 30
-- The macros DQT made before 1.9.0 ("! Quest Targets" in pre-release builds),
-- deleted once (DQT.RemoveOldMacros).
local OLD_MACRO_NAMES = {"! Target (DQT)", "! Quest Targets"}
DQT.MACRO_GONE_TEXT = "The \"! Target (DQT)\" macro is gone, so press the target button or its key instead. "
    .. "To get it back, pick Macro under \"Target with\" in /dqt."

-- "Target with" (db.targetWith; Dyre, 2026-11-29, after a player asked for the macro:
-- "Fine."): the button (the default), the "! Target (DQT)" character macro, or both.
-- A saved macro holds 255 letters (MACRO_LIMIT); the button runs 256 (BUTTON_LIMIT),
-- so both hold about the same few names (measured in tests/run.lua: 2 to 4).
DQT.MACRO_NAME = "! Target (DQT)"
DQT.MACRO_LIMIT = 255
DQT.TARGET_WITH_ORDER = {"button", "macro", "both"}
-- With "Both", the box's greyed section of names the macro misses.
DQT.NOT_IN_MACRO_TITLE = "Not in the macro"
-- Plain labels (Dyre, 2026-11-29: "drop the 'we can do more with the button' claims
-- from the UI until we sort this out"); the button stays the default.
DQT.TARGET_WITH_LABELS = {button = "Button", macro = "Macro", both = "Both"}

function DQT.UsesMacro()
    local mode = DQT.db and DQT.db.targetWith
    return mode == "macro" or mode == "both"
end

function DQT.UsesButton()
    return not (DQT.db and DQT.db.targetWith == "macro")
end

-- The "Target with" setting. Choosing the macro makes "! Target (DQT)" the player's
-- choice, so the one-time delete of the old macro never takes it.
function DQT.SetTargetWith(value)
    if not DQT.TARGET_WITH_LABELS[value] then
        return
    end
    DQT.db.targetWith = value
    if DQT.UsesMacro() then
        DQT.db.oldMacroRemoved, DQT.db.removeAccountMacro = true, nil
    end
    DQT.Refresh()
end

-- A mob that is already dead is skipped: /targetlasttarget [dead], the last line,
-- goes back.
-- /tm's "!" leaves a marker that is already there (a second press would
-- toggle it off), in one line with a clause per kind (SecureCmdOptionParse
-- takes the first clause whose conditions match).
local CLEAR_LINE = "/cleartarget"
-- "Keep my target in combat" (db.keepTarget; Dyre, 2026-11-30: "Yes, build it", an
-- idea from Next and Polestar): first in each set, so a press in a fight with a live
-- hostile target does nothing (no clear, no search, no marker, ping, or opener), and
-- never drops that target or pulls a second mob. Out of combat, or with no live
-- hostile target, the press runs as before. 39 bytes per set with the line break.
DQT.KEEP_CONDITIONS = "[combat,exists,harm,nodead]"
local STOP_LINE = "/stopmacro " .. DQT.KEEP_CONDITIONS
local DEAD_LINE = "/targetlasttarget [dead]"
local ATTACK_LINE = "/startattack [harm,nodead]"
-- /use rather than /cast: one letter shorter. With no item of that name, it
-- casts the spell (SlashCommands.lua, SLASH_COMMAND.USE: CastSpellByName).
local CAST_PREFIX = "/use [harm,nodead] "
local EXACT_PREFIX = "/targetexact "
local SIMILAR_PREFIX = "/tar "
local NOTHING_BODY = "// Dyre's Quest Targeting: nothing to target. /dqt add <name> adds one."

local function MarkerLine(mob, npc)
    local clauses = {}
    if mob > 0 then
        clauses[#clauses + 1] = "[harm,nodead] !" .. mob
    end
    -- With no target, noharm and nodead are both true, and /tm on nothing
    -- answers "You can't do that right now" (found in client); exists stops it.
    -- harm already needs a target.
    if npc > 0 then
        clauses[#clauses + 1] = "[exists,noharm,nodead] !" .. npc
    end
    if #clauses > 0 then
        return "/tm " .. table.concat(clauses, "; ")
    end
end

-- The ping (Dyre, 2026-11-30: "add ping to the marked target"). /ping is the client's
-- own command (SLASH_PING1, SLASH_PING2; handled in C, which hands it to
-- Blizzard_PingManager.lua PingManager:SendMacroPing: "[@target]" pings that unit's
-- GUID with C_PingSecure.SendUnitPing). Forever has it; Classic Era has no SLASH_PING
-- (Ketho/BlizzardInterfaceResources classic_era GlobalStrings), so there is no line
-- and the setting is greyed out. The shortest of the client's words: koKR has no
-- English "/ping". "exists": with no target, nodead is true and the ping would have no
-- unit. Before the go-back line, as the marker, so a corpse is never pinged.
-- Two types (Dyre, 2026-12-04: a friendly NPC got no ping with no type; this line
-- "works perfectly", found in client): "attack" on a mob, "onmyway" on an NPC. The type
-- words are parsed in C (Enum.PingSubjectType: Attack 0, OnMyWay 3), so they are not in
-- the source; not checked on other languages' clients.
local PING_CONDITIONS = " [@target,harm,nodead] attack; [@target,exists,nodead] onmyway"
-- The 1.11.0 ping line's conditions, which MaxNameLength still allows for: counting the
-- two-type line (38 bytes more) would drop the longest name from 66 to 28 letters, and
-- saved hit list names longer than that would be lost on load (SanitizeAdded), as for
-- "Keep my target in combat". With every option at its longest, a longer name can show
-- under "Not targeted (no room)".
local PING_RESERVED = " [@target,exists,nodead]"

function DQT.PingCommand()
    local best
    for index = 1, 2 do
        local word = _G["SLASH_PING" .. index]
        if type(word) == "string" and word:find("^/[^%s%c%[%];]+$") and (not best or #word < #best) then
            best = word
        end
    end
    return best
end

local function PingLine()
    local command = DQT.PingCommand()
    return command and command .. PING_CONDITIONS
end

local function OpenerLine(opener)
    if opener == DQT.OPENER_ATTACK then
        return ATTACK_LINE
    elseif opener ~= DQT.OPENER_NONE then
        return CAST_PREFIX .. opener
    end
end

-- The marker and opener come before the go-back line (author, 1.8.2, as RestedXP's
-- macro does): /cleartarget made the player's own target the last target, so when
-- the macro finds only a corpse, the go-back line brings that target back, and a
-- marker after it marked an ally or a mob that is not a quest mob. Before it, both
-- see the unit the macro found, and nodead skips a corpse.
local function TrailerLines(settings)
    local lines = {}
    local marker = settings.mark and MarkerLine(settings.mobMarker, settings.npcMarker)
    if marker then
        lines[#lines + 1] = marker
    end
    if settings.ping then
        lines[#lines + 1] = PingLine()
    end
    lines[#lines + 1] = OpenerLine(settings.opener)
    lines[#lines + 1] = DEAD_LINE
    return lines
end

-- The longest name that always fits with every option but "Keep my target in combat"
-- at its longest: every fixed line, the longest opener, and one /targetexact line. The
-- stop line is left out on purpose: with it, the longest name would drop from 66 to 27
-- letters, and saved hit list names longer than that would be lost on load
-- (SanitizeAdded). With every option at its longest and the stop line on, a name over
-- 27 letters can show under "Not targeted (no room)"; with a usual opener it fits.
function DQT.MaxNameLength()
    local fixed = {CLEAR_LINE}
    local longest = {mark = true, mobMarker = DQT.MARKER_MAX, npcMarker = DQT.MARKER_MAX, ping = false,
        opener = string.rep("x", DQT.MAX_OPENER_LENGTH)}
    for _, line in ipairs(TrailerLines(longest)) do
        fixed[#fixed + 1] = line
    end
    -- The ping as the 1.11.0 line (PING_RESERVED); none where the client has no /ping.
    local command = DQT.PingCommand()
    local ping = command and #("\n" .. command .. PING_RESERVED) or 0
    return DQT.MACRO_LIMIT - #table.concat(fixed, "\n") - ping - #EXACT_PREFIX - 1
end

-- The target button's order (author, 2026-11-28): most wanted first, and each later
-- name only while there is no target or the target is a corpse. A condition tests
-- the target before the line runs, so it cannot skip a corpse the line finds; but
-- a live unit, once found, stops the lines after it, and /targetexact that finds
-- nothing leaves the target alone (found in client). So a corpse of a more wanted
-- name no longer hides a live, less wanted one.
local LIVE_FIRST = "[noexists][dead] "

local function TargetLine(target, liveFirst)
    return (target.exact and EXACT_PREFIX or SIMILAR_PREFIX) .. (liveFirst and LIVE_FIRST or "") .. target.name
end

-- Cycling target groups (Dyre, 2026-11-29: "We're going to create as many macros as
-- it takes to fit all the mobs being sought, in priority order"; built after the
-- probes passed). Each group is one text with its own fixed lines, filled in strict
-- priority order (Dyre: "fill each macro as full as we can, not a fixed 3 mobs"; no
-- later, shorter name moves up into leftover space). Groups hold one letter under the
-- button's measured 256 (GroupLimit), so group 1 of the priority list is the
-- "! Target (DQT)" macro's text exactly. Names past the last group are left out.
DQT.MAX_GROUPS = 10

function DQT.GroupLimit()
    return DQT.BUTTON_LIMIT - 1
end

local function GroupBody(names, trailer, keep)
    local lines = keep and {STOP_LINE, CLEAR_LINE} or {CLEAR_LINE}
    for index, target in ipairs(names) do
        lines[#lines + 1] = TargetLine(target, index > 1)
    end
    for _, line in ipairs(trailer) do
        lines[#lines + 1] = line
    end
    return table.concat(lines, "\n")
end

-- targets come least to most important; a name listed twice keeps its more
-- important place. Returns {groups = {{body, names (most wanted first)}}, kept
-- (every grouped name, least wanted first), dropped (past the last group, most
-- wanted first)}. With nothing to target, one group with the "nothing" comment.
function DQT.PackGroups(targets, settings, limit, maxGroups)
    limit, maxGroups = limit or DQT.GroupLimit(), maxGroups or DQT.MAX_GROUPS
    local byPriority, seen = {}, {}
    for index = #targets, 1, -1 do
        local key = targets[index].name:lower()
        if not seen[key] then
            seen[key] = true
            byPriority[#byPriority + 1] = targets[index]
        end
    end
    local trailer = TrailerLines(settings)
    local keep = settings.keepTarget == true
    local fixed = #CLEAR_LINE + 1 + #table.concat(trailer, "\n") + (keep and #STOP_LINE + 1 or 0)
    local groups, kept, dropped = {}, {}, {}
    local current, used
    -- Strict order: once a name does not fit in the last group, every later name is
    -- left out too, so a shorter, less wanted name never takes its place.
    local closed = false
    for _, target in ipairs(byPriority) do
        local placed = false
        if current and not closed then
            local cost = #TargetLine(target, true) + 1
            if used + cost <= limit then
                used = used + cost
                current[#current + 1] = target
                placed = true
            end
        end
        if not placed and not closed then
            if #groups >= maxGroups then
                closed = true
            elseif fixed + #TargetLine(target, false) + 1 <= limit then
                current = {target}
                groups[#groups + 1] = current
                used = fixed + #TargetLine(target, false) + 1
                placed = true
            end
            -- Else too long for any group: MaxNameLength leaves out the stop line and
            -- the ping's second type, so with those on, a long name can be left out.
        end
        if placed then
            table.insert(kept, 1, target)
        else
            dropped[#dropped + 1] = target
        end
    end
    local result = {groups = {}, kept = kept, dropped = dropped}
    for index, names in ipairs(groups) do
        result.groups[index] = {body = GroupBody(names, trailer, keep), names = names}
    end
    if #result.groups == 0 then
        result.groups[1] = {body = NOTHING_BODY, names = {}}
    end
    return result
end

-- One text: group 1 only (the macro, and the button with "Macro" alone). Returns
-- {body, kept, dropped} as before groups.
function DQT.BuildMacro(targets, settings, limit)
    local packed = DQT.PackGroups(targets, settings, limit or DQT.MACRO_LIMIT, 1)
    return {body = packed.groups[1].body, kept = packed.kept, dropped = packed.dropped, groups = packed.groups}
end

local function MacroLimit(field, default)
    local constants = type(Constants) == "table" and Constants.MacroConsts
    if type(constants) == "table" and type(constants[field]) == "number" then
        return constants[field]
    end
    return default
end

-- The index of the macro called name among account macros (1 up) or this
-- character's (after MAX_ACCOUNT_MACROS), as Blizzard's Macro window numbers
-- them (Blizzard_MacroUI.lua), or nil.
local function FindMacro(name, account)
    local accountSlots = MacroLimit("MAX_ACCOUNT_MACROS", DEFAULT_ACCOUNT_MACROS)
    local numAccount, numCharacter = GetNumMacros()
    local first = account and 1 or accountSlots + 1
    local count = account and numAccount or numCharacter
    if type(count) ~= "number" then
        return nil
    end
    for index = first, first + count - 1 do
        local macroName = GetMacroInfo(index)
        if macroName == name then
            return index
        end
    end
end

-- Once per character (Dyre: "delete it once and tell once"): the macros DQT made
-- before 1.9.0, by their exact names, in this character's macros, and in the
-- account's when this character used "Use an account-wide macro"
-- (db.removeAccountMacro, set from the old setting on load). Macros change only
-- out of combat, so in combat it waits for PLAYER_REGEN_ENABLED (FlushTargets).
-- One chat line when a macro was deleted; nothing when none was there. Done even
-- when none was there, so a macro of that name made later is the player's own.
-- With the macro chosen under "Target with", "! Target (DQT)" is DQT's own again:
-- the one-time delete is marked done and deletes nothing.
local removePending = false

function DQT.RemoveOldMacros()
    local db = DQT.db
    if not db.oldMacroRemoved and DQT.UsesMacro() then
        db.oldMacroRemoved, db.removeAccountMacro = true, nil
        removePending = false
    end
    if db.oldMacroRemoved or type(GetNumMacros) ~= "function" or type(GetMacroInfo) ~= "function"
            or type(DeleteMacro) ~= "function" then
        return
    end
    if InCombatLockdown() then
        removePending = true
        return
    end
    removePending = false
    local scopes = {false}
    if db.removeAccountMacro then
        scopes[2] = true
    end
    local removed = false
    for _, account in ipairs(scopes) do
        for _, name in ipairs(OLD_MACRO_NAMES) do
            local index = FindMacro(name, account)
            while index do
                DeleteMacro(index)
                removed = true
                index = FindMacro(name, account)
            end
        end
    end
    db.oldMacroRemoved, db.removeAccountMacro = true, nil
    if removed then
        DQT.Report(DQT.MACRO_GONE_TEXT)
    end
end

-- The "! Target (DQT)" macro, with "Macro" or "Both" chosen: a character
-- macro (the account-wide switch stays gone), written only when its text changes.
-- Macros change only out of combat; a change in combat waits for
-- PLAYER_REGEN_ENABLED (FlushTargets). Switching back to the button deletes it, by
-- its exact name, in this character's macros.
local DELETE = {}
local macroPending -- the text asked for in combat, or DELETE
local macroWanted -- whether the last rebuild wanted the macro; nil before the first
local warned = {}

local function WarnOnce(key, message)
    if not warned[key] then
        warned[key] = true
        DQT.Report(message)
    end
end

local function MacroAPIs()
    return type(GetNumMacros) == "function" and type(GetMacroInfo) == "function"
        and type(GetMacroBody) == "function" and type(CreateMacro) == "function"
        and type(EditMacro) == "function" and type(DeleteMacro) == "function"
end

local function ApplyMacro(body)
    local index = FindMacro(DQT.MACRO_NAME, false)
    if body == DELETE then
        local removed = false
        while index do
            DeleteMacro(index)
            removed = true
            index = FindMacro(DQT.MACRO_NAME, false)
        end
        if removed then
            DQT.Report("Deleted the \"" .. DQT.MACRO_NAME .. "\" macro: the target button does the targeting now.")
        end
        return
    end
    if not index then
        local _, used = GetNumMacros()
        if type(used) == "number" and used >= MacroLimit("MAX_CHARACTER_MACROS", DEFAULT_CHARACTER_MACROS) then
            WarnOnce("slots", "No free character macro slot for \"" .. DQT.MACRO_NAME
                .. "\". Free one and DQT adds it.")
            return
        end
        CreateMacro(DQT.MACRO_NAME, BUTTON_ICON, body, true)
        WarnOnce("created", "Made the macro \"" .. DQT.MACRO_NAME .. "\". Put it on an action bar from the "
            .. "Macros window (/macro).")
    elseif GetMacroBody(index) ~= body then
        EditMacro(index, DQT.MACRO_NAME, BUTTON_ICON, body)
    end
end

local function FlushMacro()
    if macroPending == nil or InCombatLockdown() or not MacroAPIs() then
        return
    end
    local body = macroPending
    macroPending = nil
    ApplyMacro(body)
end

-- body: the macro's text, or nil when "Target with" does not use the macro (then a
-- macro wanted until now is deleted).
function DQT.WriteMacro(body)
    if body == nil then
        if macroWanted then
            macroPending = DELETE
        elseif macroPending ~= DELETE then
            macroPending = nil
        end
    else
        macroPending = body
    end
    macroWanted = body ~= nil
    FlushMacro()
end

function DQT.MacroPending()
    return macroPending ~= nil
end

function DQT.FlushTargets()
    if InCombatLockdown() then
        return
    end
    if removePending then
        DQT.RemoveOldMacros()
    end
    FlushMacro()
    DQT.FlushTargetButton()
    -- Each fight starts again at group 1 (design question 2).
    if DQT.ResetCycle then
        DQT.ResetCycle()
    end
end

-- The chat line for a change made in combat.
function DQT.AfterCombatText()
    local mode = DQT.db and DQT.db.targetWith
    if mode == "macro" then
        return " The macro updates after combat."
    elseif mode == "both" then
        return " The target button and the macro update after combat."
    end
    return " The target button updates after combat."
end

-- The target button (author, 2026-11-28: "bypass the 255 character limit"): a
-- named secure button whose macro text holds the targeting lines. As Zygor's
-- action bar buttons (ActionBar.lua, type
-- "macro", macrotext): the client runs the text with C_Macro.RunMacroText
-- (SecureTemplates.lua, SECURE_ACTIONS.macro). AddOn code cannot target or
-- mark; a click or a key does it. The text, the place, and showing or hiding it
-- change only out of combat; a change in combat waits for PLAYER_REGEN_ENABLED.
-- A key binding (Bindings.xml, CLICK) presses it also while it is hidden.
DQT.TARGET_BUTTON_NAME = "DyresQuestTargetingButton"
DQT.TARGET_BUTTON_BINDING = "CLICK " .. DQT.TARGET_BUTTON_NAME .. ":LeftButton"
-- The game reads this name for its Key Bindings list and for the row on DQT's page.
_G["BINDING_NAME_" .. DQT.TARGET_BUTTON_BINDING] = "Press the target button"
-- Measured in client with /dqt button_probe (Dyre, Forever, 2026-11-29; "Hotfix at
-- 256 (the proven limit)"): the button stores text of any length but runs only its
-- first 256 bytes (256 ran whole; 257 ran 256). 1.9.0 used 1023, the number players
-- report, so with a long list the marker, opener, and go-back lines never ran.
-- BuildMacro keeps every fixed line inside this and drops names instead.
DQT.BUTTON_LIMIT = 256
-- SecureButton_GetModifiedAttribute (SecureTemplates.lua) looks up "macrotext" by
-- modifier and mouse button. The targeting text is "*macrotext1": the left button
-- with any modifier, so a key such as Shift-F (a LeftButton click with Shift down)
-- still targets. The right button runs the hit list's own commands (author,
-- 2026-11-28; as Zygor's macrotext2): they change no secure state, so they work in
-- combat too.
local TARGET_ATTRIBUTE = "*macrotext1"
local RIGHT_CLICKS = {
    ["macrotext2"] = "/dqt add",
    ["shift-macrotext2"] = "/dqt remove",
}
local BUTTON_SIZE = 36
-- The key text: points added to its font object's size, and its outline (no MONOCHROME).
local KEY_FONT_GROW = 0
local KEY_FONT_FLAGS = "OUTLINE, THICKOUTLINE"
local BUTTON_WIDGET_KEY = "button"
local BUTTON_TITLE = "Target button"
-- Left of the Quest Target box's default place (Box.lua DEFAULT_POINT).
local BUTTON_POINT = {"TOPRIGHT", "TOPRIGHT", -440, -220}
local BUTTON_SCALE = {min = 50, max = 200, step = 5, default = 100}
-- "Target button opacity" (Dyre, 2026-11-29): 0 to 100%. A secure button must never
-- be clicked unseen, so it follows the toolkit's bar rule (Widgets.lua,
-- BAR_OPACITY_VERSION 1): the mouse over it shows it at least MOUSEOVER_OPACITY
-- (or the setting, if higher), and unlocked it shows fully. That is why 0% is
-- allowed. The same while it glows (Dyre, 2026-11-29: "80% when glowing"), since
-- the glow is a texture on the button and fades with it. SetAlpha is not
-- protected, so it changes in combat too.
local BUTTON_OPACITY = {min = 0, max = 100, step = 5, default = 80}
local MOUSEOVER_OPACITY = 80
-- "Fade in combat" (Dyre, 2026-11-30: "Add an option to DQT to fade to 20% opacity in
-- combat"; then "it should apply to both the button and the targeting list panel"):
-- at most this in combat, for the button and the Target Box (Box.lua ApplyBoxAlpha);
-- above 0, so the button is never clicked unseen. The mouse-over, glow, and unlocked
-- rules still win.
DQT.COMBAT_FADE_OPACITY = 20
-- Set at PLAYER_REGEN_DISABLED and _ENABLED: InCombatLockdown is not yet true while
-- PLAYER_REGEN_DISABLED is handled. Read at creation for a /reload in combat, also with
-- UnitAffectingCombat, since the lockdown may not have started while the UI loads.
local inCombat = false
local GOLD = {1, 0.82, 0}

local button
-- The groups the button holds now and the groups asked for in combat (each a list of
-- {body, names}); a probe keeps its own text meanwhile.
local writtenGroups
local pendingGroups
local writtenCount = 0
local pendingShow = false
local UpdateGlow, InstallCycleWrap, CreateGlow, StartLiveScan

-- The key bound to the button, as the game shows it ("S-F" for Shift-F), or nil.
function DQT.TargetButtonKey(abbreviate)
    if type(GetBindingKey) ~= "function" then
        return nil
    end
    local key = GetBindingKey(DQT.TARGET_BUTTON_BINDING)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    if type(GetBindingText) == "function" then
        local text = GetBindingText(key, abbreviate and true or nil)
        if type(text) == "string" and text ~= "" then
            return text
        end
    end
    return key
end

local function UpdateKeyLabel()
    if button then
        button.hotKey:SetText(DQT.TargetButtonKey(true) or "")
    end
end

-- The opacity the button shows now, 0 to 1 (BUTTON_OPACITY's rule).
-- Whether "Fade in combat" applies now (the target button and the Target Box).
function DQT.CombatFade()
    return inCombat and DQT.db ~= nil and DQT.db.fadeInCombat == true
end

function DQT.TargetButtonAlpha()
    local widget = DQT.targetButton
    if not button or not widget then
        return 1
    end
    local toolkit = DQT.Toolkit()
    if toolkit and type(toolkit.IsLocked) == "function" and not toolkit.IsLocked() then
        return 1
    end
    local opacity = widget:GetSetting("opacity")
    if type(opacity) ~= "number" then
        opacity = BUTTON_OPACITY.default
    end
    if DQT.CombatFade() then
        opacity = math.min(opacity, DQT.COMBAT_FADE_OPACITY)
    end
    if button.hovered or DQT.TargetButtonGlowing() then
        opacity = math.max(opacity, MOUSEOVER_OPACITY)
    end
    return opacity / 100
end

local function ApplyButtonAlpha()
    if button and DQT.targetButton then
        button:SetAlpha(DQT.TargetButtonAlpha())
    end
end
DQT.ApplyButtonAlpha = ApplyButtonAlpha

local function ShowButtonTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Dyre's Quest Targeting", GOLD[1], GOLD[2], GOLD[3])
    local built = DQT.current
    local count = built and #built.kept or 0
    GameTooltip:AddLine("Target button: targets and marks what your quest needs.", 1, 1, 1, true)
    GameTooltip:AddLine(count == 1 and "Looks for 1 name." or ("Looks for " .. count .. " names."), 1, 1, 1, true)
    GameTooltip:AddLine("Right-click: add your target to the hit list.", 1, 1, 1, true)
    GameTooltip:AddLine("Shift-right-click: remove your target from the hit list.", 1, 1, 1, true)
    local key = DQT.TargetButtonKey()
    if key then
        GameTooltip:AddLine("Key: " .. key, GOLD[1], GOLD[2], GOLD[3])
    else
        GameTooltip:AddLine("No key bound. Set one in DQT's settings, under Key Bindings.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- While a probe holds the button: {kind = "button", "cycle", or "target", ...}. Not
-- saved, so /reload ends it.
local probe

-- Hidden with only "Macro" chosen; its key still presses it. Shown for a probe.
local function Wanted()
    if probe then
        return DQT.targetButton ~= nil
    end
    return DQT.db.enabled and DQT.targetButton ~= nil and DQT.UsesButton()
end


-- Out of combat only; in combat it waits for PLAYER_REGEN_ENABLED (FlushTargetButton).
-- The groups go into dqt-group1..N, their count into dqt-groups, the counter
-- (dqt-next) back to group 1, and group 1 into the targeting text.
local function Apply()
    -- A probe keeps its text; the rebuilds' groups wait until "off".
    if pendingGroups and not probe then
        local groups = pendingGroups
        for index, group in ipairs(groups) do
            button:SetAttribute("dqt-group" .. index, group.body)
        end
        for index = #groups + 1, writtenCount do
            button:SetAttribute("dqt-group" .. index, nil)
        end
        writtenCount = #groups
        button:SetAttribute("dqt-groups", #groups)
        button:SetAttribute("dqt-next", 1)
        -- The wrap holds the set while the stop line would stop the press.
        button:SetAttribute("dqt-keep", groups[1].body:sub(1, #STOP_LINE + 1) == STOP_LINE .. "\n" or nil)
        button:SetAttribute(TARGET_ATTRIBUTE, groups[1].body)
        writtenGroups, pendingGroups = groups, nil
        InstallCycleWrap()
    end
    if pendingShow then
        pendingShow = false
        button:SetShown(Wanted())
    end
    UpdateGlow()
end

local function Signature(groups)
    if not groups then
        return nil
    end
    local bodies = {}
    for index, group in ipairs(groups) do
        bodies[index] = group.body
    end
    return table.concat(bodies, "\0")
end

function DQT.FlushTargetButton()
    if button and not InCombatLockdown() then
        Apply()
    end
end

-- New groups from each rebuild; written when they changed.
function DQT.WriteTargetGroups(groups)
    if not button or Signature(groups) == Signature(pendingGroups or writtenGroups) then
        return
    end
    pendingGroups = groups
    DQT.FlushTargetButton()
end

-- One text, as one group.
function DQT.WriteTargetButton(body)
    DQT.WriteTargetGroups({{body = body, names = {}}})
end

-- The groups the button holds (or will hold after combat), for the glow and debug.
function DQT.ButtonGroups()
    return pendingGroups or writtenGroups
end

-- Back to group 1, out of combat (at the end of a fight).
function DQT.ResetCycle()
    if button and not InCombatLockdown() and writtenGroups and not probe then
        button:SetAttribute("dqt-next", 1)
        button:SetAttribute(TARGET_ATTRIBUTE, writtenGroups[1].body)
        UpdateGlow()
    end
end

-- Shown or hidden by /dqt on and /dqt off.
function DQT.UpdateTargetButton()
    if not button then
        return
    end
    pendingShow = true
    DQT.FlushTargetButton()
end

function DQT.TargetButtonPending()
    return (pendingGroups ~= nil and not probe) or pendingShow
end

-- The button's text limit, found in client (Dyre, 2026-11-29: "create a probe where
-- we can test and find the real limit ... Default n to 1023 if not passed").
-- It found BUTTON_LIMIT's 256 bytes. /dqt button_probe [n] sets the
-- targeting text to exactly n letters (bytes; all ASCII). Its last line is
-- "/dqt probe_hit " and a ruler, digits that run to the text's end (Dyre: "the
-- blank number in the last line is confusing"). A press that runs the whole ruler
-- ran the whole text; a ruler cut short says exactly how many letters ran, since
-- the probe knows where the ruler starts. The hit line is a full chat line (255
-- letters) where it can be, so a cut in the last 240 or so letters reads exactly.
-- The lines before it are "/dqt probe_fill ...", DQT's own command that does
-- nothing: a no-op DQT can show, unlike a comment line, whose handling in macro
-- text the pinned source does not show. Each line stays within a chat line's 255
-- letters. Rebuilds do not overwrite the probe; "/dqt button_probe off" (or
-- /reload) puts the targeting back.
DQT.PROBE_DEFAULT, DQT.PROBE_MIN, DQT.PROBE_MAX = 1023, 40, 8191
local PROBE_FILL = "/dqt probe_fill"
local PROBE_HIT = "/dqt probe_hit "
local CHAT_LINE_LIMIT = 255

-- Returns the text, its ruler, and the ruler's first letter's place (1 up).
function DQT.ProbeText(n)
    local hitSize = math.min(n, CHAT_LINE_LIMIT)
    local rest = n - hitSize
    -- The filler before it, each line plus its line break, holds at least PROBE_FILL.
    if rest > 0 and rest < #PROBE_FILL + 1 then
        hitSize = hitSize - (#PROBE_FILL + 1 - rest)
        rest = #PROBE_FILL + 1
    end
    local lines = {}
    while rest > 0 do
        local size = math.min(rest - 1, CHAT_LINE_LIMIT)
        local left = rest - size - 1
        if left > 0 and left < #PROBE_FILL + 1 then
            size = size - (#PROBE_FILL + 1)
            left = rest - size - 1
        end
        local line = PROBE_FILL
        if size > #line then
            line = line .. " " .. string.rep("x", size - #line - 1)
        end
        lines[#lines + 1] = line
        rest = left
    end
    local digits = {}
    for index = 1, hitSize - #PROBE_HIT do
        digits[index] = tostring(index % 10)
    end
    local ruler = table.concat(digits)
    lines[#lines + 1] = PROBE_HIT .. ruler
    local text = table.concat(lines, "\n")
    return text, ruler, #text - #ruler + 1
end

function DQT.ProbeFill()
end

-- The hit line's ruler, as the client ran it.
function DQT.ProbeHit(argument)
    argument = argument or ""
    if not probe or probe.kind ~= "button" then
        DQT.Report("button probe: no probe is running, so this press tells nothing. /dqt button_probe [n] starts one.")
        return
    end
    local n = probe.n
    if argument == probe.ruler then
        DQT.Report("button probe: all " .. n .. " letters ran.")
    elseif argument == "" then
        -- "/dqt probe_hit" arrived, its space perhaps trimmed.
        local last = probe.rulerStart - 1
        DQT.Report("button probe: cut. The client ran only " .. (last - 1) .. " or " .. last .. " of the " .. n
            .. " letters.")
    elseif probe.ruler:sub(1, #argument) == argument then
        DQT.Report("button probe: cut. The client ran only " .. (probe.rulerStart + #argument - 1) .. " of the " .. n
            .. " letters.")
    else
        DQT.Report("button probe: the last line arrived changed, so the count is unknown (" .. n .. " letters set).")
    end
end

function DQT.ButtonProbeActive()
    return probe ~= nil
end

local PROBE_TITLES = {button = "Button probe", cycle = "Cycle probe", target = "Scan probe's target test"}
local cycleCount = 0

-- Ends a probe of that kind; the text the rebuilds asked for meanwhile is written
-- back (pendingText, kept since the start), and a rebuild runs.
local function EndProbe(kind)
    if InCombatLockdown() then
        DQT.Report("The " .. PROBE_TITLES[kind]:lower() .. " ends out of combat. Nothing changed.")
        return
    end
    if not probe or probe.kind ~= kind then
        DQT.Report("No " .. PROBE_TITLES[kind]:lower() .. " is running.")
        return
    end
    if kind == "cycle" then
        button:SetAttribute("dqt-probe-count", 0)
        button:SetAttribute("dqt-probe-index", 0)
        button:SetAttribute("dqt-probe-updown", nil)
        button:SetAttribute("pressAndHoldAction", nil)
        button:SetAttribute("typerelease", nil)
        for index = 1, cycleCount do
            button:SetAttribute("dqt-probe-group" .. index, nil)
        end
    end
    -- Written again: the probe changed the text and stopped the cycling.
    pendingGroups = pendingGroups or writtenGroups
    writtenGroups = nil
    probe = nil
    pendingShow = true
    DQT.Report(PROBE_TITLES[kind] .. " off: the target button targets again.")
    DQT.Refresh()
    DQT.FlushTargetButton()
end

-- Out of combat, with the button; says why not, once, when not.
local function CanProbe(title)
    if InCombatLockdown() then
        DQT.Report("The " .. title .. " starts out of combat only. Nothing changed.")
        return false
    end
    if not button or not DQT.targetButton then
        DQT.Report("The " .. title .. " needs the target button, which needs Dyre's Toolkit.")
        return false
    end
    return true
end

-- Takes the button for a probe: the rebuilds' text waits from now on.
local function HoldButton(state)
    -- No cycling while a probe holds the button (dqt-groups 0).
    button:SetAttribute("dqt-groups", 0)
    if probe and probe.kind == "cycle" and state.kind ~= "cycle" then
        button:SetAttribute("dqt-probe-count", 0)
    end
    probe = state
    button:SetShown(true)
end

function DQT.ButtonProbe(argument)
    argument = (argument or ""):lower()
    if argument == "off" then
        EndProbe("button")
        return
    end
    if not CanProbe("button probe") then
        return
    end
    local n = argument == "" and DQT.PROBE_DEFAULT or tonumber(argument:match("^%d+$") or "")
    if not n or n < DQT.PROBE_MIN or n > DQT.PROBE_MAX then
        DQT.Report("Use /dqt button_probe [n], n a whole number from " .. DQT.PROBE_MIN .. " to " .. DQT.PROBE_MAX
            .. " (default " .. DQT.PROBE_DEFAULT .. "), or /dqt button_probe off.")
        return
    end
    local text, ruler, rulerStart = DQT.ProbeText(n)
    HoldButton({kind = "button", n = n, text = text, ruler = ruler, rulerStart = rulerStart})
    -- A diagnostic that reports its own failure, so pcall here only.
    local ok, problem = pcall(button.SetAttribute, button, TARGET_ATTRIBUTE, text)
    local read = button:GetAttribute(TARGET_ATTRIBUTE)
    DQT.Report("button probe: asked " .. n .. ", set " .. #text .. ", read back "
        .. (type(read) == "string" and #read or "none") .. (ok and "" or (", error: " .. tostring(problem))) .. ".")
    DQT.Report("Press the target button now: chat says whether all " .. n .. " letters ran, or how many did if the "
        .. "count is within the last " .. #ruler .. ". No line means fewer ran. /dqt button_probe off puts the "
        .. "targeting back.")
end

-- The cycling probe (Dyre, 2026-11-29: "build the probes from your design"): checks
-- what cycling target groups need before any of it is built (AGENTS.md, "Cycling
-- target groups"). /dqt cycle_probe [n] [name] stores n test groups on the button
-- (attributes dqt-probe-group1..n, out of combat) and a SecureHandlerWrapScript
-- OnClick pre-snippet that sets *macrotext1 to the next group on each release of
-- the left button, in combat too (SecureHandlers.lua Wrapped_Click runs it before
-- the button's own action, which reads macrotext then: SecureTemplates.lua
-- SECURE_ACTIONS.macro). Each group's first line, "/dqt probe_group k", says which
-- group really ran; a PostClick hook says which group the snippet chose and what
-- the pre- and post-snippets read of the target (SecureCmdOptionParse, which the
-- restricted environment has). Group 2 targets the name with "/targetexact Name";
-- group 3 the same with no space after the condition ("[noexists][dead]Name"),
-- group 4 marks with the spaceless marker line: the short forms the design asks
-- the client about. The wrap stays until /reload; with dqt-probe-count 0 its
-- snippet does nothing.
-- "updown" (Dyre, 2026-11-29, a question about one keystroke giving two clicks):
-- with useOnKeyDown false, SecureActionButton_OnClick (SecureTemplates.lua 802-826)
-- runs the action on the release only, so today one keystroke runs one group. Only
-- the attribute pressAndHoldAction makes a key press act twice: the action ("type")
-- on the press, and "typerelease" on the release (OnActionButtonPressAndHoldRelease,
-- 787-790; the attribute name, 724). A mouse click still acts once, on the release
-- (isSecureMousePress, 808-811). So "updown" sets pressAndHoldAction and
-- typerelease "macro": the key-down runs group k; the key-up runs group k+1, or
-- nothing ("skipped") when the key-down found a live target it did not have before
-- (the post-snippet's read). GetMouseButtonClicked, which the restricted
-- environment has, tells a mouse click (its down half then runs nothing) from a key.
DQT.CYCLE_PROBE_DEFAULT, DQT.CYCLE_PROBE_MIN, DQT.CYCLE_PROBE_MAX = 4, 2, 8
local READ_TARGET = "[@target,exists,nodead] live; [@target,exists] dead; none"
DQT.CYCLE_PRE_SNIPPET = [[
    if button ~= "LeftButton" then
        return
    end
    local count = self:GetAttribute("dqt-probe-count") or 0
    if count == 0 then
        return
    end
    local updown = self:GetAttribute("dqt-probe-updown")
    local mouse = GetMouseButtonClicked()
    if down and (not updown or mouse) then
        return
    end
    local before = SecureCmdOptionParse("]] .. READ_TARGET .. [[") or "none"
    self:SetAttribute("dqt-probe-acts", (self:GetAttribute("dqt-probe-acts") or 0) + 1)
    self:SetAttribute("dqt-probe-half", updown and (down and "down" or "up") or "")
    self:SetAttribute("dqt-probe-mouse", mouse or "none")
    if updown and not down and not mouse and self:GetAttribute("dqt-probe-downhit") then
        self:SetAttribute("dqt-probe-downhit", nil)
        self:SetAttribute("dqt-probe-chose", "skipped")
        self:SetAttribute("*macrotext1", "/dqt probe_group skipped")
        return nil, before
    end
    local index = (self:GetAttribute("dqt-probe-index") or 0) % count + 1
    self:SetAttribute("dqt-probe-index", index)
    self:SetAttribute("dqt-probe-chose", index)
    self:SetAttribute("*macrotext1", self:GetAttribute("dqt-probe-group" .. index))
    return nil, before
]]
DQT.CYCLE_POST_SNIPPET = [[
    local after = SecureCmdOptionParse("]] .. READ_TARGET .. [[") or "none"
    self:SetAttribute("dqt-probe-before", message)
    self:SetAttribute("dqt-probe-after", after)
    if down then
        self:SetAttribute("dqt-probe-downhit", (after == "live" and message ~= "live") and 1 or nil)
    end
]]
local wrapHeader

-- One line per half the pre-snippet acted on (its dqt-probe-acts count moved).
local function ReportPress(self)
    if not probe or probe.kind ~= "cycle" then
        return
    end
    local acts = self:GetAttribute("dqt-probe-acts") or 0
    if acts == probe.acts then
        return
    end
    probe.acts = acts
    probe.presses = probe.presses + 1
    local half = self:GetAttribute("dqt-probe-half")
    local chose = self:GetAttribute("dqt-probe-chose")
    DQT.Report("cycle probe: press " .. probe.presses .. ((half and half ~= "") and (" (" .. half .. ", mouse "
        .. DQT.Describe(self:GetAttribute("dqt-probe-mouse")) .. ")") or "")
        .. (chose == "skipped" and " skipped (the key-down found a mob)" or (" chose group " .. DQT.Describe(chose)))
        .. "; target before " .. DQT.Describe(self:GetAttribute("dqt-probe-before"))
        .. ", after " .. DQT.Describe(self:GetAttribute("dqt-probe-after"))
        .. (InCombatLockdown() and ", in combat." or "."))
end

-- Once, out of combat: the wrap and the PostClick report.
local function InstallWrap()
    if wrapHeader then
        return true
    end
    if type(SecureHandlerWrapScript) ~= "function" then
        return false
    end
    wrapHeader = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    SecureHandlerWrapScript(button, "OnClick", wrapHeader, DQT.CYCLE_PRE_SNIPPET, DQT.CYCLE_POST_SNIPPET)
    button:HookScript("PostClick", ReportPress)
    return true
end

function DQT.CycleGroupTexts(n, name)
    local groups = {}
    for index = 1, n do
        groups[index] = "/dqt probe_group " .. index
    end
    if name then
        groups[2] = groups[2] .. "\n/cleartarget\n/targetexact " .. name
        if n >= 3 then
            groups[3] = groups[3] .. "\n/cleartarget\n/targetexact [noexists][dead]" .. name
        end
    end
    if n >= 4 then
        groups[4] = groups[4] .. "\n/tm [harm,nodead]!8;[exists,nodead]!4"
    end
    return groups
end

function DQT.ProbeGroup(argument)
    if argument == "skipped" then
        DQT.Report("cycle probe: the key-up ran nothing.")
        return
    end
    DQT.Report("cycle probe: group " .. tostring(argument) .. " ran.")
end

local function TargetName()
    if type(UnitExists) ~= "function" or type(UnitName) ~= "function" or not UnitExists("target") then
        return nil
    end
    local name = UnitName("target")
    if DQT.IsSecret(name) or type(name) ~= "string" then
        return nil
    end
    return name
end

-- "%t" (any case): a macro expands it to the target's name, but a slash command typed
-- in chat does not (Dyre typed "/dqt cycle_probe 4 %T", 2026-11-29), so the probes
-- read the target's name themselves.
local TARGET_OR_TYPE = "Target a mob, or type its name."

local function IsTargetToken(text)
    return type(text) == "string" and text:lower() == "%t"
end

function DQT.CycleProbe(argument)
    argument = (argument or ""):match("^%s*(.-)%s*$")
    if argument:lower() == "off" then
        EndProbe("cycle")
        return
    end
    if not CanProbe("cycle probe") then
        return
    end
    local updown = argument:lower():match("^updown%f[%s%z]") ~= nil
    if updown then
        argument = argument:sub(7):match("^%s*(.-)$")
    end
    local count, rest = argument:match("^(%d+)%s*(.-)$")
    local n = count and tonumber(count) or DQT.CYCLE_PROBE_DEFAULT
    local typed = count and rest or argument
    if n < DQT.CYCLE_PROBE_MIN or n > DQT.CYCLE_PROBE_MAX then
        DQT.Report("Use /dqt cycle_probe [updown] [n] [name], n from " .. DQT.CYCLE_PROBE_MIN .. " to "
            .. DQT.CYCLE_PROBE_MAX .. " (default " .. DQT.CYCLE_PROBE_DEFAULT .. "), or /dqt cycle_probe off.")
        return
    end
    local name
    if IsTargetToken(typed) then
        name = TargetName()
        if not name then
            DQT.Report(TARGET_OR_TYPE)
            return
        end
    elseif typed ~= "" then
        local checked, problem = DQT.CheckName(typed)
        if not checked then
            DQT.Report(problem)
            return
        end
        name = checked
    else
        name = TargetName()
    end
    if not InstallWrap() then
        DQT.Report("The cycle probe needs SecureHandlerWrapScript, which this client lacks.")
        return
    end
    HoldButton({kind = "cycle", n = n, presses = 0, acts = button:GetAttribute("dqt-probe-acts") or 0})
    for index, text in ipairs(DQT.CycleGroupTexts(n, name)) do
        button:SetAttribute("dqt-probe-group" .. index, text)
    end
    for index = n + 1, cycleCount do
        button:SetAttribute("dqt-probe-group" .. index, nil)
    end
    cycleCount = math.max(cycleCount, n)
    button:SetAttribute("dqt-probe-index", 0)
    button:SetAttribute("dqt-probe-downhit", nil)
    button:SetAttribute("dqt-probe-updown", updown and 1 or nil)
    button:SetAttribute("pressAndHoldAction", updown and true or nil)
    button:SetAttribute("typerelease", updown and "macro" or nil)
    button:SetAttribute("dqt-probe-count", n)
    DQT.Report("cycle probe: " .. n .. " groups set" .. (name and (", group 2 and 3 target " .. name) or
        ", no name (target a mob or type one to test targeting)") .. (updown and ", key-down and key-up each run"
        .. " (use the key)" or "") .. ". Press the target button again and again, out of combat and in a fight. "
        .. "/dqt cycle_probe off puts the targeting back.")
end

-- The scan probe (Dyre, 2026-11-29): logs what nameplate, mouseover, and target reads
-- give (AGENTS.md, "Cycling target groups", the nameplate scan). One chat line per
-- new unit, at most SCAN_LINE_CAP; every read goes to DyresQuestTargetingDB.scanProbeLog
-- (at most SCAN_LOG_CAP, kept with the character); a summary at "off". Events only.
-- "target <name>" also sets the button to "/cleartarget" and "/targetexact <name>"
-- (out of combat) and says, at PLAYER_TARGET_CHANGED, whether a press made that mob
-- the target, at which distance tier, and with a plate or not.
local SCAN_EVENTS = {"NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "FORBIDDEN_NAME_PLATE_UNIT_ADDED",
    "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "UNIT_DIED"}
local SCAN_SHORT = {NAME_PLATE_UNIT_ADDED = "plate", UPDATE_MOUSEOVER_UNIT = "mouseover",
    PLAYER_TARGET_CHANGED = "target", START = "plate at start"}
-- Chat lines per kind of read (plate, mouseover, target), so one kind cannot use up
-- the others' lines (run 1, Dyre, 2026-11-29: only mouseover lines showed).
local SCAN_LINE_CAP, SCAN_LOG_CAP = 20, 300
-- The plate unit tokens read once at the start, for plates already shown then
-- (NAME_PLATE_UNIT_ADDED fired before the probe listened). A one-time loop.
local PLATE_TOKENS = 40
-- CheckInteractDistance indexes: 3 is duel (10 yd), 4 is follow (28 yd).
local NEAR_INDEX, FAR_INDEX = 3, 4
local scan
local scanFrame

local function Text(value)
    if DQT.IsSecret(value) then
        return "secret"
    elseif value == nil then
        return "none"
    end
    return tostring(value)
end

-- The distance tier, or why there is none. pcall: a probe that reports its own failure.
local function Tier(unit)
    if type(CheckInteractDistance) ~= "function" then
        return "no tier API"
    end
    local okNear, near = pcall(CheckInteractDistance, unit, NEAR_INDEX)
    local okFar, far = pcall(CheckInteractDistance, unit, FAR_INDEX)
    if not okNear or not okFar then
        return "tier refused"
    end
    if DQT.IsSecret(near) or DQT.IsSecret(far) then
        return "tier secret"
    end
    return near and "within 10 yd" or far and "within 28 yd" or "beyond 28 yd"
end

local function PlateMaxDistance()
    local get = type(C_CVar) == "table" and C_CVar.GetCVar or GetCVar
    return type(get) == "function" and Text(get("nameplateMaxDistance")) or "unknown"
end

local function HasPlate(unit)
    return type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function"
        and C_NamePlate.GetNamePlateForUnit(unit) ~= nil
end

-- The names and NPC IDs DQT looks for now.
local function Sought()
    local names, ids = {}, {}
    local current = DQT.current
    for _, list in ipairs({current and current.kept or {}, current and current.dropped or {}}) do
        for _, target in ipairs(list) do
            names[target.name:lower()] = true
            if type(target.id) == "number" then
                ids[target.id] = true
            end
        end
    end
    return names, ids
end

local function ReadUnit(event, unit)
    if type(UnitExists) ~= "function" or not UnitExists(unit) then
        return
    end
    local isPlayer = type(UnitIsPlayer) == "function" and UnitIsPlayer(unit)
    if not DQT.IsSecret(isPlayer) and isPlayer then
        return
    end
    local guid = type(UnitGUID) == "function" and UnitGUID(unit) or nil
    local guidText, id = "ok", nil
    if DQT.IsSecret(guid) then
        guidText = "secret"
    elseif guid == nil then
        guidText = "none"
    elseif type(C_CreatureInfo) == "table" and type(C_CreatureInfo.GetCreatureID) == "function" then
        id = C_CreatureInfo.GetCreatureID(guid)
    end
    local name = UnitName(unit)
    local nameSecret = DQT.IsSecret(name)
    local dead = type(UnitIsDead) == "function" and UnitIsDead(unit)
    -- Seen once per kind: a plate for a mob first read by mouseover still gets its line.
    local kind = SCAN_SHORT[event] or event
    local key = kind .. ":" .. (guidText == "ok" and guid or (unit .. ":" .. (nameSecret and "secret" or tostring(name))))
    if scan.seen[key] then
        return
    end
    scan.seen[key] = true
    scan.units = scan.units + 1
    scan.guids[guidText] = (scan.guids[guidText] or 0) + 1
    if not nameSecret and type(name) == "string" then
        scan.names = scan.names + 1
    end
    local names, ids = Sought()
    local sought = (type(id) == "number" and ids[id]) or (not nameSecret and type(name) == "string"
        and names[name:lower()]) or false
    if sought then
        scan.sought = scan.sought + 1
    end
    local entry = {at = GetTime() - scan.started, event = kind, unit = unit, guid = guidText,
        id = Text(id),
        name = Text(name), dead = DQT.IsSecret(dead) and "secret" or (dead and "yes" or "no"), tier = Tier(unit),
        plate = HasPlate(unit) and "yes" or "no", sought = sought and "yes" or "no",
        combat = InCombatLockdown() and "yes" or "no"}
    local log = DQT.db.scanProbeLog
    if #log < SCAN_LOG_CAP then
        log[#log + 1] = entry
    end
    local lines = scan.lines[kind] or 0
    if lines < SCAN_LINE_CAP then
        scan.lines[kind] = lines + 1
        DQT.Report("scan probe: " .. kind .. " " .. unit .. ", guid " .. guidText .. ", id " .. entry.id
            .. ", name " .. entry.name .. ", dead " .. entry.dead .. ", " .. entry.tier .. ", plate " .. entry.plate
            .. ", sought " .. entry.sought .. ", combat " .. entry.combat .. ".")
        if lines + 1 == SCAN_LINE_CAP then
            DQT.Report("scan probe: " .. SCAN_LINE_CAP .. " " .. kind .. " lines; more go to the saved log only.")
        end
    end
end

local function TargetChanged()
    local name = TargetName()
    if scan.targetName and name and name:lower() == scan.targetName:lower() then
        DQT.Report("scan probe: " .. name .. " became the target, " .. Tier("target") .. ", plate "
            .. (HasPlate("target") and "yes" or "no") .. (InCombatLockdown() and ", in combat." or "."))
    end
end

local function OnScanEvent(_, event, unit)
    if not scan then
        return
    end
    scan.counts[event] = (scan.counts[event] or 0) + 1
    if event == "NAME_PLATE_UNIT_ADDED" then
        ReadUnit(event, unit)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        ReadUnit(event, "mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then
        ReadUnit(event, "target")
        TargetChanged()
    elseif event == "UNIT_DIED" then
        if DQT.IsSecret(unit) then
            scan.diedSecret = scan.diedSecret + 1
        end
    end
end

-- An unknown event is an error on the client, so each is checked first.
local function TryRegister(event)
    if type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function" then
        if not C_EventUtils.IsEventValid(event) then
            return false
        end
        scanFrame:RegisterEvent(event)
        return true
    end
    return (pcall(scanFrame.RegisterEvent, scanFrame, event))
end

local function StartScan()
    if scan then
        return
    end
    scanFrame = scanFrame or CreateFrame("Frame")
    scanFrame:SetScript("OnEvent", OnScanEvent)
    scan = {counts = {}, seen = {}, guids = {}, units = 0, names = 0, sought = 0, lines = {}, diedSecret = 0,
        missing = {}, started = GetTime()}
    DQT.db.scanProbeLog = {}
    local registered = 0
    for _, event in ipairs(SCAN_EVENTS) do
        if TryRegister(event) then
            registered = registered + 1
        else
            scan.missing[#scan.missing + 1] = event
        end
    end
    DQT.Report("scan probe on: nameplateMaxDistance " .. PlateMaxDistance() .. ", events " .. registered .. " of "
        .. #SCAN_EVENTS .. "."
        .. (#scan.missing > 0 and (" Not on this client: " .. table.concat(scan.missing, ", ") .. ".") or "")
        .. " Walk near mobs, hover over some, fight; /dqt scan_probe status counts so far, off gives the summary.")
    -- Plates shown before the probe listened.
    local atStart = 0
    for index = 1, PLATE_TOKENS do
        local token = "nameplate" .. index
        if type(UnitExists) == "function" and UnitExists(token) then
            atStart = atStart + 1
            ReadUnit("START", token)
        end
    end
    scan.atStart = atStart
end

local function Counts()
    local c = scan.counts
    return "plates at start " .. scan.atStart .. ", plates added " .. (c.NAME_PLATE_UNIT_ADDED or 0) .. ", removed "
        .. (c.NAME_PLATE_UNIT_REMOVED or 0) .. ", forbidden " .. (c.FORBIDDEN_NAME_PLATE_UNIT_ADDED or 0)
        .. ", mouseover " .. (c.UPDATE_MOUSEOVER_UNIT or 0) .. ", target " .. (c.PLAYER_TARGET_CHANGED or 0)
        .. ", died " .. (c.UNIT_DIED or 0)
end

local function StopScan()
    if not scan then
        DQT.Report("No scan probe is running.")
        return
    end
    scanFrame:UnregisterAllEvents()
    DQT.Report("scan probe off: " .. Counts() .. " (GUID secret " .. scan.diedSecret .. "); reads " .. scan.units
        .. ": GUID readable " .. (scan.guids.ok or 0) .. ", secret " .. (scan.guids.secret or 0) .. ", none "
        .. (scan.guids.none or 0) .. "; names readable " .. scan.names .. "; sought " .. scan.sought
        .. "; nameplateMaxDistance " .. PlateMaxDistance() .. ". Saved: DyresQuestTargetingDB.scanProbeLog.")
    scan = nil
    if probe and probe.kind == "target" then
        EndProbe("target")
    end
end

function DQT.ScanProbe(argument)
    argument = (argument or ""):match("^%s*(.-)%s*$")
    local word, rest = argument:match("^(%S*)%s*(.-)$")
    word = word:lower()
    if (word == "" or word == "on" or word == "status") and scan then
        DQT.Report("scan probe status: " .. Counts() .. "; reads " .. scan.units .. ".")
    elseif word == "" or word == "on" then
        StartScan()
    elseif word == "status" then
        DQT.Report("No scan probe is running.")
    elseif word == "off" then
        if probe and probe.kind == "target" and InCombatLockdown() then
            EndProbe("target")
            return
        end
        StopScan()
    elseif word == "target" then
        local name, problem
        if rest == "" or IsTargetToken(rest) then
            name, problem = TargetName(), TARGET_OR_TYPE
        else
            name, problem = DQT.CheckName(rest)
        end
        if not name then
            DQT.Report(problem)
            return
        end
        if not CanProbe("scan probe's target test") then
            return
        end
        StartScan()
        scan.targetName = name
        HoldButton({kind = "target", name = name})
        button:SetAttribute(TARGET_ATTRIBUTE, "/cleartarget\n/targetexact " .. name)
        DQT.Report("scan probe: the target button now targets only " .. name .. ". Stand far from one, with no "
            .. "plate showing, and press it; chat says whether it became the target, and how far.")
    else
        DQT.Report("Use /dqt scan_probe [on|off] or /dqt scan_probe target <name>.")
    end
end

function DQT.ScanProbeActive()
    return scan ~= nil
end

-- A change that waits for the end of combat.
function DQT.TargetsPending()
    return removePending or DQT.MacroPending() or DQT.TargetButtonPending()
end

-- Built at login, before the settings page: a widget of Dyre's Toolkit when it is
-- there, so it moves with /dqt unlock. Without the toolkit it stays hidden, and
-- its key binding still works.
function DQT.CreateTargetButton()
    if button then
        return button
    end
    button = CreateFrame("Button", DQT.TARGET_BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:RegisterForClicks("AnyUp", "AnyDown")
    -- Act on the release, as the family's other key-bound buttons, so the binding
    -- works with ActionButtonUseKeyDown on or off.
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("type", "macro")
    for attribute, text in pairs(RIGHT_CLICKS) do
        button:SetAttribute(attribute, text)
    end
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexture(BUTTON_ICON)
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local border = CreateFrame("Frame", nil, button, "BackdropTemplate")
    border:SetPoint("TOPLEFT", -3, 3)
    border:SetPoint("BOTTOMRIGHT", 3, -3)
    if border.SetBackdrop then
        border:SetBackdrop({edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10})
        border:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3])
    end
    button.hotKey = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
    -- The icon's darkest corner (Dyre, 2026-11-30: "move our keybind indicator on the
    -- button to one of the lower corners, where the button is dark"; measured on the
    -- icon, mean brightness 41 of 255 bottom right, 55 bottom left, 128 top left).
    -- The same inset as before, mirrored, so it stays inside the gold edge.
    button.hotKey:SetPoint("BOTTOMRIGHT", -2, 3)
    -- Bold (Dyre, 2026-11-30: "Just make the font bold"; the grey monochrome text looked
    -- thin). A font has no bold flag, so: the object's own font file (each language's
    -- glyphs), a smooth thick outline, and white. The size stays the object's own
    -- (Dyre, 2026-11-30: "shrink the font size a touch, keeping the darker weight";
    -- one point larger made long keys such as Shift-Ctrl-T too wide).
    local file, size = button.hotKey:GetFont()
    if file and size then
        button.hotKey:SetFont(file, size + KEY_FONT_GROW, KEY_FONT_FLAGS)
    end
    button.hotKey:SetTextColor(1, 1, 1)
    -- A long key is cut ("...") inside the button, not drawn over its gold edge.
    button.hotKey:SetWidth(BUTTON_SIZE - 4)
    button.hotKey:SetJustifyH("RIGHT")
    CreateGlow()
    StartLiveScan()
    button:SetScript("OnEnter", function(self)
        self.hovered = true
        ApplyButtonAlpha()
        ShowButtonTooltip(self)
    end)
    button:SetScript("OnLeave", function(self)
        self.hovered = nil
        ApplyButtonAlpha()
        GameTooltip:Hide()
    end)
    button:RegisterEvent("UPDATE_BINDINGS")
    button:RegisterEvent("PLAYER_REGEN_DISABLED")
    button:RegisterEvent("PLAYER_REGEN_ENABLED")
    inCombat = InCombatLockdown() == true
        or (type(UnitAffectingCombat) == "function" and UnitAffectingCombat("player") == true)
    -- The Target Box may be made first, before this read.
    if DQT.ApplyBoxAlpha then
        DQT.ApplyBoxAlpha()
    end
    button:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            inCombat = event == "PLAYER_REGEN_DISABLED"
            ApplyButtonAlpha()
            if DQT.ApplyBoxAlpha then
                DQT.ApplyBoxAlpha()
            end
            return
        end
        UpdateKeyLabel()
        DQT.UpdateBox()
    end)
    button:Hide()
    UpdateKeyLabel()
    local toolkit = DQT.Toolkit()
    if toolkit and type(toolkit.CreateWidget) == "function" then
        if type(DQT.db.button) ~= "table" then
            DQT.db.button = {}
        end
        DQT.targetButton = toolkit.CreateWidget({
            addon = "DyresQuestTargeting", key = BUTTON_WIDGET_KEY, title = BUTTON_TITLE, frame = button,
            store = DQT.db.button, width = BUTTON_SIZE, height = BUTTON_SIZE, point = BUTTON_POINT,
            mouse = "always", sizes = {scale = BUTTON_SCALE, opacity = BUTTON_OPACITY},
            onOpacity = ApplyButtonAlpha, onUnlock = ApplyButtonAlpha,
        })
        ApplyButtonAlpha()
    end
    DQT.UpdateTargetButton()
    return button
end

-- Its first place (author, 2026-11-28: "Can we put the button near where the box
-- is, not where we initially put it by default or think it should be?"): the
-- first time this character shows it, with no saved place, it goes BUTTON_GAP left of the
-- Target Box (right of it when the left would be off screen), its top level with
-- the box's top, and that place is saved, as a drag saves it (the toolkit's
-- {CENTER, BOTTOMLEFT, x, y} in the widget's own units). Once per character
-- (db.buttonPlaced); a place the player saved is kept. The box hidden or not
-- placed: the fixed default stays. Out of combat only (a secure button).
-- force: /dqt reset_box, after the box went back to its first place.
-- The toolkit's snap gap (Layout.lua `local GAP = 20`, a local it does not expose;
-- author, 2026-11-28: "the usual widget-snap distance"): exactly that far apart,
-- side by side and overlapping, the toolkit counts the button and the box as
-- snapped (Layout.lua Snapped), so a Shift-drag moves them together.
local BUTTON_GAP = 20

-- Where a point name sits on a frame, as fractions from its bottom left.
local function Spot(point)
    local x = point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5
    local y = point:find("TOP") and 1 or point:find("BOTTOM") and 0 or 0.5
    return x, y
end

-- The box's left, right, and top edges in UIParent units, from its one anchor on
-- UIParent, or nil. Read from the anchor, not GetLeft: a layout call can make the
-- client lay out other pending frames inside ours (the toolkit's Layout.lua Center).
local function BoxEdges(box)
    if type(box) ~= "table" or not box:IsShown() or type(box.GetPoint) ~= "function"
            or box:GetNumPoints() ~= 1 then
        return nil
    end
    local point, relative, relativePoint, x, y = box:GetPoint(1)
    if relative ~= UIParent or type(point) ~= "string" or type(relativePoint) ~= "string"
            or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    local ratio = box:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local width, height = box:GetWidth() * ratio, box:GetHeight() * ratio
    local anchorX, anchorY = Spot(relativePoint)
    local spotX, spotY = Spot(point)
    local left = anchorX * UIParent:GetWidth() + x * ratio - spotX * width
    local top = anchorY * UIParent:GetHeight() + y * ratio + (1 - spotY) * height
    return left, left + width, top
end

function DQT.PlaceTargetButton(force)
    local db = DQT.db
    if not button or not DQT.targetButton or not button:IsShown() or InCombatLockdown() then
        return
    end
    if not force and (db.buttonPlaced or type(db.button.position) == "table") then
        db.buttonPlaced = true
        return
    end
    db.buttonPlaced = true
    local left, right, top = BoxEdges(DQT.box)
    if not left then
        return
    end
    local ratio = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local width, height = button:GetWidth() * ratio, button:GetHeight() * ratio
    local x = left - BUTTON_GAP - width / 2
    if x - width / 2 < 0 then
        x = right + BUTTON_GAP + width / 2
    end
    local position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = x / ratio, y = (top - height / 2) / ratio}
    db.button.position = position
    button:ClearAllPoints()
    button:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
end

-- The cycling (built, Dyre, 2026-11-29, after the cycle probe proved each technique:
-- (a) a pre-snippet's text swap runs on that same press, also in combat; (b) the
-- counter wraps; (c) the post-snippet's read sees the target that press found; (f)
-- the read before the press sees a corpse). On each release of the left button the
-- pre-snippet puts the next group (dqt-next) into the targeting text; the post-snippet
-- sends the next press back to group 1 after a press that found a live target the
-- player did not have before (a live target already there cannot be told from a find,
-- so that counts as a miss), else on to the next group, wrapping. One group: nothing.
-- While a probe holds the button, dqt-groups is 0 or the cycle probe's count is set.
-- "Keep my target in combat" (dqt-keep): when the stop line would stop the press (the
-- same conditions, read before the press), the pre-snippet returns nothing, so the
-- post-snippet does not run and the counter stays: the next press runs the same set.
DQT.CYCLE_GROUP_PRE = [[
    if down or button ~= "LeftButton" then
        return
    end
    if (self:GetAttribute("dqt-probe-count") or 0) > 0 then
        return
    end
    local count = self:GetAttribute("dqt-groups") or 0
    if count < 2 then
        return
    end
    if self:GetAttribute("dqt-keep") and SecureCmdOptionParse("]] .. DQT.KEEP_CONDITIONS .. [[ hold") then
        return
    end
    local index = self:GetAttribute("dqt-next") or 1
    if index > count then
        index = 1
    end
    self:SetAttribute("dqt-ran", index)
    self:SetAttribute("*macrotext1", self:GetAttribute("dqt-group" .. index))
    return nil, SecureCmdOptionParse("]] .. READ_TARGET .. [[") or "none"
]]
DQT.CYCLE_GROUP_POST = [[
    local count = self:GetAttribute("dqt-groups") or 0
    if count < 2 then
        return
    end
    local ran = self:GetAttribute("dqt-ran") or 1
    local after = SecureCmdOptionParse("]] .. READ_TARGET .. [[") or "none"
    if after == "live" and message ~= "live" then
        self:SetAttribute("dqt-next", 1)
    else
        self:SetAttribute("dqt-next", ran % count + 1)
    end
]]
local cycleHeader

-- Once, out of combat (SecureHandlerWrapScript sets up secure state).
InstallCycleWrap = function()
    if cycleHeader or not button or type(SecureHandlerWrapScript) ~= "function" or InCombatLockdown() then
        return
    end
    cycleHeader = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    SecureHandlerWrapScript(button, "OnClick", cycleHeader, DQT.CYCLE_GROUP_PRE, DQT.CYCLE_GROUP_POST)
    button:HookScript("PostClick", function() UpdateGlow() end)
end

-- The nameplate scan (built, Dyre, 2026-11-29, after scan probe runs 1 and 2: in the
-- open world, plate, mouseover, target, and death reads gave a readable GUID, NPC ID,
-- and name, in and out of combat). Events only. A find is a live, non-player unit
-- seen now: a plate (dropped when the plate goes), or a mouseover or target read
-- (dropped after FIND_EXPIRY seconds by a one-shot timer, or when it dies). A secret
-- GUID falls back to the name; a secret name and GUID, a secret dead flag, or a dead
-- unit give no find. Forbidden plates (instances) are never read, so there the
-- button cycles without the scan.
local FIND_EXPIRY = 30
local SCAN_LIVE_EVENTS = {"NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "UPDATE_MOUSEOVER_UNIT",
    "PLAYER_TARGET_CHANGED", "UNIT_DIED", "PLAYER_REGEN_DISABLED"}
local finds = {}
local findStamp = 0
local seenSignature = ""
local glow

-- A find for the unit, or nil; and true when the unit is dead.
local function ReadFind(unit)
    if type(UnitExists) ~= "function" or type(UnitIsPlayer) ~= "function" or type(UnitIsDead) ~= "function"
            or type(UnitGUID) ~= "function" or type(UnitName) ~= "function" or not UnitExists(unit) then
        return nil
    end
    local isPlayer = UnitIsPlayer(unit)
    if DQT.IsSecret(isPlayer) or isPlayer then
        return nil
    end
    local dead = UnitIsDead(unit)
    if DQT.IsSecret(dead) then
        return nil
    end
    local guid = UnitGUID(unit)
    if DQT.IsSecret(guid) or type(guid) ~= "string" then
        guid = nil
    end
    local name = UnitName(unit)
    local lname = not DQT.IsSecret(name) and type(name) == "string" and name:lower() or nil
    if dead then
        return nil, true, guid, lname
    end
    local id
    if guid and type(C_CreatureInfo) == "table" and type(C_CreatureInfo.GetCreatureID) == "function" then
        id = C_CreatureInfo.GetCreatureID(guid)
    end
    if not id and not lname then
        return nil
    end
    return {guid = guid, id = id, lname = lname}
end

-- Incremental matching (1.11.1; Dyre, 2026-11-30: "Yes, patch it"; a city can show
-- hundreds of plates). Each find keeps the targets it matches (`hits`), and each
-- target a count of the finds that match it, so an event matches one find against
-- the targets, not every find against every target. The seen set is the targets
-- with a count above 0. A new target list recounts in full, once.
local scanIndex = {}
local scanTargets
local scanIndexKey = ""
local hitCount = {}
local nameCount = {}
local seenCache, seenKeyCache

-- A target the find matches: its NPC ID, else its name as the targeting line finds
-- it (an exact name whole, a similar name, /tar, anywhere in the unit's name).
-- entry: a scanIndex entry, its name lowercased once.
local function Matches(find, entry)
    if find.id and entry.id == find.id then
        return true
    end
    if not find.lname then
        return false
    end
    if entry.exact then
        return find.lname == entry.lname
    end
    return find.lname:find(entry.lname, 1, true) ~= nil
end

local scanWork = 0

local function MatchFind(find)
    scanWork = scanWork + 1
    local hits
    for index, entry in ipairs(scanIndex) do
        if Matches(find, entry) then
            hits = hits or {}
            hits[#hits + 1] = index
        end
    end
    return hits
end

-- step: 1 for a find that came, -1 for one that left.
local function Count(hits, step)
    for _, index in ipairs(hits) do
        local before = hitCount[index] or 0
        local after = before + step
        hitCount[index] = after > 0 and after or nil
        if (before > 0) ~= (after > 0) then
            local lname = scanIndex[index].lname
            local names = (nameCount[lname] or 0) + step
            nameCount[lname] = names > 0 and names or nil
            seenCache = nil
        end
    end
end

-- The index for targets (DQT.allTargets by default). The same list, or one with the
-- same names, IDs, and kinds, keeps the counts.
local function SyncIndex(targets)
    targets = targets or DQT.allTargets or {}
    if targets == scanTargets then
        return
    end
    scanTargets = targets
    local parts = {}
    for index, target in ipairs(targets) do
        parts[index] = tostring(target.name) .. "\t" .. tostring(target.id) .. "\t" .. tostring(target.exact == true)
    end
    local key = table.concat(parts, "\n")
    if key == scanIndexKey then
        return
    end
    scanIndexKey = key
    scanIndex = {}
    for index, target in ipairs(targets) do
        scanIndex[index] = {lname = tostring(target.name):lower(), id = target.id, exact = target.exact}
    end
    hitCount, nameCount, seenCache = {}, {}, nil
    for _, find in pairs(finds) do
        find.hits = MatchFind(find)
        if find.hits then
            Count(find.hits, 1)
        end
    end
end

-- Puts find (or nil) at key and counts it. False when there was nothing to change.
local function SetFind(key, find)
    local old = finds[key]
    if old == nil and find == nil then
        return false
    end
    if old and old.hits then
        Count(old.hits, -1)
    end
    if find then
        find.hits = MatchFind(find)
        if find.hits then
            Count(find.hits, 1)
        end
    end
    finds[key] = find
    return true
end

-- Drops the finds of a unit that died: by GUID, or by name for finds kept by name.
local function DropGuid(guid, lname)
    local changed = false
    for key, find in pairs(finds) do
        if (guid and find.guid == guid) or (lname and not find.guid and find.lname == lname) then
            changed = SetFind(key, nil) or changed
        end
    end
    return changed
end

local function SeenKey(seen)
    local names = {}
    for name in pairs(seen) do
        names[#names + 1] = name
    end
    table.sort(names)
    return table.concat(names, "\n")
end

-- The seen set (do not change it) and its signature, worked out once per change.
local function CurrentSeen(targets)
    SyncIndex(targets)
    if not seenCache then
        seenCache = {}
        for lname in pairs(nameCount) do
            seenCache[lname] = true
        end
        seenKeyCache = SeenKey(seenCache)
    end
    return seenCache, seenKeyCache
end

-- The targets seen now, by lowercased name (a copy).
function DQT.SeenSet(targets)
    local seen = {}
    for lname in pairs((CurrentSeen(targets))) do
        seen[lname] = true
    end
    return seen
end

-- For tests: how many finds were matched against the targets so far.
function DQT.ScanWork()
    return scanWork
end

-- For tests: every find matched against every target, as the scan did before 1.11.1.
function DQT.SeenSetFull(targets)
    local seen = {}
    for _, target in ipairs(targets or DQT.allTargets or {}) do
        local entry = {lname = tostring(target.name):lower(), id = target.id, exact = target.exact}
        for _, find in pairs(finds) do
            if Matches(find, entry) then
                seen[entry.lname] = true
                break
            end
        end
    end
    return seen
end

-- Found mob first (Dyre, 2026-11-29: "the glow makes a promise"): the seen targets
-- move to the most wanted end, in their own order, so the button's group 1 starts
-- with the most wanted seen mob. Returns the button's order and the seen set.
function DQT.SeenFirst(targets)
    local seen
    seen, seenSignature = CurrentSeen(targets)
    if next(seen) == nil then
        return targets, seen
    end
    local ordered, found = {}, {}
    for _, target in ipairs(targets) do
        if seen[target.name:lower()] then
            found[#found + 1] = target
        else
            ordered[#ordered + 1] = target
        end
    end
    for _, target in ipairs(found) do
        ordered[#ordered + 1] = target
    end
    return ordered, seen
end

-- The glow: while a sought live mob is seen, in combat too (Dyre, 2026-11-29: "Glow
-- whenever near"). In combat the button's text cannot change, so the next press may
-- run another group than the seen mob's.
UpdateGlow = function()
    if not glow then
        return
    end
    local seen = CurrentSeen()
    glow:SetShown(next(seen) ~= nil and button:IsShown() and not probe)
    ApplyButtonAlpha()
end

local function FindsChanged()
    local _, key = CurrentSeen()
    if key ~= seenSignature then
        DQT.RequestRefresh()
    end
    UpdateGlow()
end

local function KeepFind(find)
    local key = find.guid and ("guid:" .. find.guid) or ("name:" .. find.lname)
    findStamp = findStamp + 1
    local stamp = findStamp
    find.stamp = stamp
    SetFind(key, find)
    C_Timer.After(FIND_EXPIRY, function()
        if finds[key] and finds[key].stamp == stamp then
            SyncIndex()
            SetFind(key, nil)
            FindsChanged()
        end
    end)
end

-- An event that changes no find (a player's plate, an empty target read) does no
-- more work.
local function OnLiveScanEvent(_, event, unit)
    SyncIndex()
    local changed = event == "PLAYER_REGEN_DISABLED"
    if event == "NAME_PLATE_UNIT_ADDED" then
        changed = SetFind("plate:" .. tostring(unit), (ReadFind(unit)))
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        changed = SetFind("plate:" .. tostring(unit), nil)
    elseif event == "UPDATE_MOUSEOVER_UNIT" or event == "PLAYER_TARGET_CHANGED" then
        local token = event == "UPDATE_MOUSEOVER_UNIT" and "mouseover" or "target"
        local find, dead, guid, lname = ReadFind(token)
        if find then
            KeepFind(find)
            changed = true
        elseif dead then
            changed = DropGuid(guid, lname)
        end
    elseif event == "UNIT_DIED" then
        if not DQT.IsSecret(unit) then
            changed = DropGuid(unit)
        end
    end
    if changed then
        FindsChanged()
    end
end

StartLiveScan = function()
    local frame = CreateFrame("Frame")
    for _, event in ipairs(SCAN_LIVE_EVENTS) do
        if type(C_EventUtils) ~= "table" or type(C_EventUtils.IsEventValid) ~= "function"
                or C_EventUtils.IsEventValid(event) then
            frame:RegisterEvent(event)
        end
    end
    frame:SetScript("OnEvent", OnLiveScanEvent)
end

CreateGlow = function()
    glow = button:CreateTexture(nil, "OVERLAY")
    glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
    glow:SetPoint("TOPLEFT", -6, 6)
    glow:SetPoint("BOTTOMRIGHT", 6, -6)
    glow:Hide()
end

function DQT.TargetButtonGlowing()
    return glow ~= nil and glow:IsShown() == true
end

function DQT.ReportTargetButtonDebug()
    local index = type(GetNumMacros) == "function" and type(GetMacroInfo) == "function"
        and FindMacro(DQT.MACRO_NAME, false)
    DQT.Report("debug target with=" .. tostring(DQT.db.targetWith) .. " macro index=" .. DQT.Describe(index or nil)
        .. " macro pending=" .. tostring(DQT.MacroPending()) .. " macro limit=" .. DQT.MACRO_LIMIT)
    if index and type(GetMacroBody) == "function" then
        local body = GetMacroBody(index)
        if type(body) == "string" then
            DQT.Report("debug macro text (" .. #body .. " letters): " .. body:gsub("\n", " | "))
        end
    end
    if not button then
        DQT.Report("debug button none")
        return
    end
    local text = button:GetAttribute(TARGET_ATTRIBUTE)
    DQT.Report("debug button shown=" .. tostring(button:IsShown()) .. " widget=" .. tostring(DQT.targetButton ~= nil)
        .. " key=" .. DQT.Describe(DQT.TargetButtonKey()) .. " letters=" .. (type(text) == "string" and #text or 0)
        .. " of " .. DQT.BUTTON_LIMIT .. " pending=" .. tostring(DQT.TargetButtonPending())
        .. " alpha=" .. DQT.TargetButtonAlpha())
    if probe and probe.kind == "button" then
        DQT.Report("debug button probe active: " .. probe.n .. " letters; /dqt button_probe off ends it.")
    elseif probe then
        DQT.Report("debug " .. PROBE_TITLES[probe.kind]:lower() .. " active.")
    end
    if type(text) == "string" then
        DQT.Report("debug button text: " .. text:gsub("\n", " | "))
    end
    -- The groups, the counter, and the seen set: for diagnosis only, never in the
    -- player's view (Dyre: "Keep the UX a pure priority list").
    local groups = writtenGroups or {}
    DQT.Report("debug groups=" .. #groups .. " next=" .. DQT.Describe(button:GetAttribute("dqt-next"))
        .. " wrap=" .. tostring(cycleHeader ~= nil) .. " glow=" .. tostring(DQT.TargetButtonGlowing()))
    for index, group in ipairs(groups) do
        local names = {}
        for _, target in ipairs(group.names) do
            names[#names + 1] = target.name
        end
        DQT.Report("debug group " .. index .. " (" .. #group.body .. " letters): " .. table.concat(names, ", "))
    end
    local seen, count = {}, 0
    for name in pairs(DQT.SeenSet(DQT.allTargets)) do
        seen[#seen + 1] = name
    end
    table.sort(seen)
    for _ in pairs(finds) do
        count = count + 1
    end
    DQT.Report("debug seen: " .. (#seen > 0 and table.concat(seen, ", ") or "none") .. " (finds " .. count .. ")")
end
