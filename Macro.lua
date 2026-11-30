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
    lines[#lines + 1] = OpenerLine(settings.opener)
    lines[#lines + 1] = DEAD_LINE
    return lines
end

-- The longest name that always fits, whatever the settings: every fixed line,
-- the longest opener, and one /targetexact line.
function DQT.MaxNameLength()
    local fixed = {CLEAR_LINE}
    local longest = {mark = true, mobMarker = DQT.MARKER_MAX, npcMarker = DQT.MARKER_MAX,
        opener = string.rep("x", DQT.MAX_OPENER_LENGTH)}
    for _, line in ipairs(TrailerLines(longest)) do
        fixed[#fixed + 1] = line
    end
    return DQT.BUTTON_LIMIT - #table.concat(fixed, "\n") - #EXACT_PREFIX - 1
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

-- targets come least to most important. A name listed twice keeps its more
-- important place. When the text is full, the least important names are left out.
-- limit: the letters it may hold (default DQT.BUTTON_LIMIT). Returns {body, kept
-- (least wanted first), dropped}; the body's lines are most wanted first.
function DQT.BuildMacro(targets, settings, limit)
    limit = limit or DQT.BUTTON_LIMIT
    local byPriority, seen = {}, {}
    for index = #targets, 1, -1 do
        local key = targets[index].name:lower()
        if not seen[key] then
            seen[key] = true
            byPriority[#byPriority + 1] = targets[index]
        end
    end
    local trailer = TrailerLines(settings)
    local used = #CLEAR_LINE + 1 + #table.concat(trailer, "\n")
    local kept, dropped = {}, {}
    for _, target in ipairs(byPriority) do
        -- The most wanted name (kept first) needs no condition.
        local cost = #TargetLine(target, #kept > 0) + 1
        if used + cost <= limit then
            used = used + cost
            table.insert(kept, 1, target)
        else
            dropped[#dropped + 1] = target
        end
    end
    if #kept == 0 then
        return {body = NOTHING_BODY, kept = kept, dropped = dropped}
    end
    local lines = {CLEAR_LINE}
    for index = #kept, 1, -1 do
        lines[#lines + 1] = TargetLine(kept[index], index < #kept)
    end
    for _, line in ipairs(trailer) do
        lines[#lines + 1] = line
    end
    return {body = table.concat(lines, "\n"), kept = kept, dropped = dropped}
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
local BUTTON_WIDGET_KEY = "button"
local BUTTON_TITLE = "Target button"
-- Left of the Quest Target box's default place (Box.lua DEFAULT_POINT).
local BUTTON_POINT = {"TOPRIGHT", "TOPRIGHT", -440, -220}
local BUTTON_SCALE = {min = 50, max = 200, step = 5, default = 100}
-- "Target button opacity" (Dyre, 2026-11-29): 0 to 100%. A secure button must never
-- be clicked unseen, so it follows the toolkit's bar rule (Widgets.lua,
-- BAR_OPACITY_VERSION 1): the mouse over it shows it at least MOUSEOVER_OPACITY
-- (or the setting, if higher), and unlocked it shows fully. That is why 0% is
-- allowed. SetAlpha is not protected, so it changes in combat too.
local BUTTON_OPACITY = {min = 0, max = 100, step = 5, default = 80}
local MOUSEOVER_OPACITY = 80
local GOLD = {1, 0.82, 0}

local button
local buttonText -- the text the button holds now
local pendingText -- the text asked for in combat
local pendingShow = false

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
    if button.hovered then
        opacity = math.max(opacity, MOUSEOVER_OPACITY)
    end
    return opacity / 100
end

local function ApplyButtonAlpha()
    if button and DQT.targetButton then
        button:SetAlpha(DQT.TargetButtonAlpha())
    end
end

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

-- While /dqt button_probe holds the button: {n, text}. Not saved, so /reload ends it.
local probe

-- Hidden with only "Macro" chosen; its key still presses it. Shown for a probe.
local function Wanted()
    if probe then
        return DQT.targetButton ~= nil
    end
    return DQT.db.enabled and DQT.targetButton ~= nil and DQT.UsesButton()
end


-- Out of combat only; in combat it waits for PLAYER_REGEN_ENABLED (FlushTargetButton).
local function Apply()
    -- A probe keeps its text; the rebuilds' text waits in pendingText until "off".
    if pendingText and not probe then
        button:SetAttribute(TARGET_ATTRIBUTE, pendingText)
        buttonText, pendingText = pendingText, nil
    end
    if pendingShow then
        pendingShow = false
        button:SetShown(Wanted())
    end
end

function DQT.FlushTargetButton()
    if button and not InCombatLockdown() then
        Apply()
    end
end

-- New text from each rebuild; written when it changed.
function DQT.WriteTargetButton(body)
    if not button or body == (pendingText or buttonText) then
        return
    end
    pendingText = body
    DQT.FlushTargetButton()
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
    return (pendingText ~= nil and not probe) or pendingShow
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
    if not probe then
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

local function EndProbe()
    if not probe then
        DQT.Report("No button probe is running.")
        return
    end
    -- The rebuilds' text, if any waited; else the next rebuild writes the targeting.
    buttonText = probe.text
    probe = nil
    pendingShow = true
    DQT.Report("Button probe off: the target button targets again.")
    DQT.Refresh()
    DQT.FlushTargetButton()
end

function DQT.ButtonProbe(argument)
    if InCombatLockdown() then
        DQT.Report("The button probe runs out of combat only. Nothing changed.")
        return
    end
    if not button or not DQT.targetButton then
        DQT.Report("The button probe needs the target button, which needs Dyre's Toolkit.")
        return
    end
    argument = (argument or ""):lower()
    if argument == "off" then
        EndProbe()
        return
    end
    local n = argument == "" and DQT.PROBE_DEFAULT or tonumber(argument:match("^%d+$") or "")
    if not n or n < DQT.PROBE_MIN or n > DQT.PROBE_MAX then
        DQT.Report("Use /dqt button_probe [n], n a whole number from " .. DQT.PROBE_MIN .. " to " .. DQT.PROBE_MAX
            .. " (default " .. DQT.PROBE_DEFAULT .. "), or /dqt button_probe off.")
        return
    end
    local text, ruler, rulerStart = DQT.ProbeText(n)
    if probe == nil and pendingText == nil then
        pendingText = buttonText
    end
    probe = {n = n, text = text, ruler = ruler, rulerStart = rulerStart}
    -- A diagnostic that reports its own failure, so pcall here only.
    local ok, problem = pcall(button.SetAttribute, button, TARGET_ATTRIBUTE, text)
    local read = button:GetAttribute(TARGET_ATTRIBUTE)
    button:SetShown(true)
    DQT.Report("button probe: asked " .. n .. ", set " .. #text .. ", read back "
        .. (type(read) == "string" and #read or "none") .. (ok and "" or (", error: " .. tostring(problem))) .. ".")
    DQT.Report("Press the target button now: chat says whether all " .. n .. " letters ran, or how many did if the "
        .. "count is within the last " .. #ruler .. ". No line means fewer ran. /dqt button_probe off puts the "
        .. "targeting back.")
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
    button.hotKey:SetPoint("TOPRIGHT", -2, -3)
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
    button:SetScript("OnEvent", function()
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
    if probe then
        DQT.Report("debug button probe active: " .. probe.n .. " letters; /dqt button_probe off ends it.")
    end
    if type(text) == "string" then
        DQT.Report("debug button text: " .. text:gsub("\n", " | "))
    end
end
