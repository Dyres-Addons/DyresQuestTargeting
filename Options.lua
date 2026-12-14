local _, DQT = ...

-- One settings page in Blizzard's vertical layout, with proxy settings that
-- read and write DyresQuestTargetingDB directly: under Dyre's Toolkit's
-- "Dyre's AddOns" when the toolkit is installed, else at the top level.
local TITLE = "Dyre's Quest Targeting"
local UNAVAILABLE = "The AddOn settings page is unavailable on this client. Use /dqt on and /dqt off."

local REQUIRED_SETTINGS = {
    "RegisterVerticalLayoutCategory", "RegisterProxySetting", "RegisterAddOnCategory", "CreateCheckbox",
    "CreateDropdown", "CreateControlTextContainer", "OpenToCategory",
}

-- Raid target markers by index, 0 for none.
local MARKERS = {
    [0] = "None", "Star", "Circle", "Diamond", "Triangle (green)", "Moon", "Square", "Cross", "Skull",
}

local category, layout

-- "On a mob, also" lists only harmful spells (C_Spell.IsSpellHarmful: "can be
-- cast on hostile targets") that cast in this long or less (author-approved);
-- SpellInfo.castTime is in milliseconds, 0 for instant. Checked per rank, as
-- "Name(Rank N)": a low rank often casts faster than the top one.
local MAX_OPENER_CAST_MS = 1000
-- The settings for other AddOns share one section heading. No "Experimental"
-- (author, 2026-11-28: "we've proven these work well").
local INTEGRATIONS_HEADING = "Integrations"
local NEEDS_QUESTIE = " Needs Questie: greyed out until it is installed and on."
local NO_GAME_FOCUS = " This client has no quest focus of its own, so DQT always follows Questie's."
local NO_GAME_SYNC = " This client has no quest focus of its own, so there is nothing to sync."
local NEEDS_QUESTIE_TOMTOM = " Needs TomTom, with Questie, Zygor, RestedXP, OpenXP, or QuestTrail: greyed out until they are "
    .. "installed and on."
local NEEDS_ZYGOR = " Needs Zygor Guides Viewer: greyed out until it is installed and on."
local NEEDS_RXP = " Needs RestedXP: greyed out until it is installed and on."
local NEEDS_OXP = " Needs OpenXP 1.3.66 or earlier: greyed out until it is installed and on. OpenXP 2.0 and later "
    .. "give no data DQT can read, so it stays greyed out with them."
local NEEDS_QTR = " Needs QuestTrail: greyed out until it is installed and on."
local NEEDS_PST = " Needs Polestar: greyed out until it is installed and on."
-- Author, 2026-11-28: the heading only; the box keeps its name elsewhere.
local BOX_HEADING = "Target Box"
local NOT_WITH_MACRO = " Greyed out when you target with the macro only."
-- How many names the macro (255 letters) and the button (256) hold, measured with
-- real quest names and the default markers (tests/run.lua, "capacity"): 2 to 4,
-- usually 3, the same for both. Not in the UI (Dyre, 2026-11-29: no capacity claims
-- there until this is sorted out); the capacity test checks it.
DQT.MACRO_TARGETS_ESTIMATE = 3

-- Harmful and fast enough to open with. Without the spell APIs, every spell
-- counts, as before; a value that may be secret never counts.
local function IsOpenerSpell(name)
    local spell = C_Spell
    if type(spell) ~= "table" or type(spell.IsSpellHarmful) ~= "function"
            or type(spell.GetSpellInfo) ~= "function" then
        return true
    end
    local harmful = spell.IsSpellHarmful(name)
    if DQT.IsSecret(harmful) or harmful ~= true then
        return false
    end
    local info = spell.GetSpellInfo(name)
    if DQT.IsSecret(info) or type(info) ~= "table" then
        return false
    end
    local castTime = info.castTime
    return not DQT.IsSecret(castTime) and type(castTime) == "number" and castTime <= MAX_OPENER_CAST_MS
end

-- Your spellbook's active spells, as the macro casts them: "Name(Rank N)",
-- each rank up to the one the spellbook shows (it may list only the highest),
-- or "Name" for a spell without ranks; only openers (IsOpenerSpell). The
-- spellbook APIs return no secrets (SpellBookDocumentation.lua); read when
-- the dropdown opens.
-- Classic Era and Anniversary have no C_SpellBook functions, only the older
-- tab API (their SpellBookFrame.lua: GetSpellTabInfo, GetSpellBookItemName
-- with its "Rank N" subName, IsPassiveSpell).
local OLD_BOOK = "spell"

local function OldSpellbook(addRanks)
    if type(GetNumSpellTabs) ~= "function" or type(GetSpellTabInfo) ~= "function"
            or type(GetSpellBookItemName) ~= "function" then
        return
    end
    for tab = 1, GetNumSpellTabs() do
        local _, _, offset, numSlots = GetSpellTabInfo(tab)
        if type(offset) == "number" and type(numSlots) == "number" then
            for slot = offset + 1, offset + numSlots do
                local name, subName = GetSpellBookItemName(slot, OLD_BOOK)
                local passive = type(IsPassiveSpell) == "function" and IsPassiveSpell(slot, OLD_BOOK)
                if type(name) == "string" and not passive then
                    addRanks(name, subName)
                end
            end
        end
    end
end

local function SpellbookSpells()
    local spells, seen = {}, {}
    local book = C_SpellBook
    local enum = type(Enum) == "table" and Enum
    local function Add(name)
        name = DQT.CheckOpener(name)
        if name and name ~= "" and name ~= DQT.OPENER_ATTACK and not seen[name] and IsOpenerSpell(name) then
            seen[name] = true
            spells[#spells + 1] = name
        end
    end
    -- The subName is in the client's language ("Rank 3", "Rang 3", "等级 3"), and
    -- /use takes the client's own words, so only its one number changes per rank.
    local function AddRanks(name, subName)
        local rank = type(subName) == "string" and tonumber(subName:match("^%D*(%d+)%D*$"))
        if rank then
            for each = 1, rank do
                Add(name .. "(" .. subName:gsub("%d+", tostring(each), 1) .. ")")
            end
        else
            Add(name)
        end
    end
    if type(book) ~= "table" or type(book.GetNumSpellBookSkillLines) ~= "function"
            or type(book.GetSpellBookSkillLineInfo) ~= "function" or type(book.GetSpellBookItemInfo) ~= "function"
            or not (enum and enum.SpellBookSpellBank and enum.SpellBookItemType) then
        OldSpellbook(AddRanks)
        table.sort(spells)
        return spells
    end
    for line = 1, book.GetNumSpellBookSkillLines() do
        local info = book.GetSpellBookSkillLineInfo(line)
        if type(info) == "table" and not info.shouldHide and not info.isGuild then
            for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                local item = book.GetSpellBookItemInfo(slot, enum.SpellBookSpellBank.Player)
                if type(item) == "table" and item.itemType == enum.SpellBookItemType.Spell and not item.isPassive
                        and not item.isOffSpec and type(item.name) == "string" then
                    AddRanks(item.name, item.subName)
                end
            end
        end
    end
    table.sort(spells)
    return spells
end

local function OpenerChoices()
    local container = Settings.CreateControlTextContainer()
    container:Add(DQT.OPENER_NONE, "Nothing")
    container:Add(DQT.OPENER_ATTACK, "Start attacking (/startattack)")
    local spells = SpellbookSpells()
    local current = DQT.db.opener
    local listed = current == DQT.OPENER_NONE or current == DQT.OPENER_ATTACK
    for _, name in ipairs(spells) do
        container:Add(name, name)
        listed = listed or name == current
    end
    -- A spell chosen earlier that the spellbook no longer shows stays selectable.
    if not listed then
        container:Add(current, current)
    end
    return container:GetData()
end

local function HasSettingsAPI()
    if type(Settings) ~= "table" or type(Settings.VarType) ~= "table" then
        return false
    end
    for _, name in ipairs(REQUIRED_SETTINGS) do
        if type(Settings[name]) ~= "function" then
            return false
        end
    end
    return true
end

-- Settings dropdown frames are pooled across AddOns, and Blizzard sets a
-- frame's selection-text function only when an initializer has one, never
-- clearing it (Blizzard_SettingControls.lua, InitDropdown). Another AddOn's
-- function (found in client: Dyre's Sounds' sound labels) then labels our
-- dropdown. Ours returns nil, which replaces a stale one and keeps the
-- default label, the chosen option's text.
local function Dropdown(setting, choices, tooltip)
    local initializer = Settings.CreateDropdown(category, setting, choices, tooltip)
    if type(initializer) == "table" then
        initializer.getSelectionTextFunc = function() return nil end
    end
    return initializer
end

local function Proxy(variable, variableType, name, default, getValue, setValue)
    return Settings.RegisterProxySetting(category, variable, variableType, name, default, getValue, setValue)
end

-- A widget's size sliders with no "Reset size" row (author, 2026-11-28: "there
-- is a default tick at 100% that serves the same purpose"; "the sliders have the
-- same default ticks"). The toolkit's AddWidgetSettings always adds that row, so
-- the sliders are made here, as it makes them: the same ranges (widget.dyre.sizes),
-- the same variable names (its own updates still reach them), and its default tick.
local SIZE_LABELS = {scale = "Size", width = "Width", height = "Height", opacity = "Opacity"}
local PERCENT_SIZES = {scale = true, opacity = true}

-- Returns the sliders' initializers by size name.
local function SizeSliders(widget, labels, tooltips)
    local made = {}
    local dyre = type(widget) == "table" and widget.dyre
    if type(dyre) ~= "table" or type(dyre.sizes) ~= "table" or type(Settings.CreateSlider) ~= "function"
            or type(Settings.CreateSliderOptions) ~= "function" then
        return made
    end
    local toolkit = DQT.Toolkit()
    for _, name in ipairs(dyre.sizes.order or {}) do
        local range = dyre.sizes[name]
        if type(range) == "table" then
            local variable = ("DYRE_" .. dyre.addon .. "_" .. dyre.widgetKey .. "_" .. name):upper()
            variable = variable:gsub("[^%w_]", "_")
            local label = labels[name] or range.label or SIZE_LABELS[name] or name
            local setting = Proxy(variable, Settings.VarType.Number, label, range.default,
                function() return widget:GetSetting(name) end,
                function(value) widget:SetSetting(name, value) end)
            local options = Settings.CreateSliderOptions(range.min, range.max, range.step)
            if (PERCENT_SIZES[name] or range.percent) and type(MinimalSliderWithSteppersMixin) == "table"
                    and type(options.SetLabelFormatter) == "function" then
                options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
                    function(value) return string.format("%d%%", value) end)
            end
            local tooltip = tooltips[name] or (name == "opacity" and "How solid it is."
                or ("Its " .. label:lower() .. "."))
            local slider = Settings.CreateSlider(category, setting, options, tooltip)
            if toolkit and type(toolkit.AddDefaultTick) == "function" then
                toolkit.AddDefaultTick(slider, range)
            end
            made[name] = slider
        end
    end
    return made
end

local function Flag(variable, name, key, default, tooltip)
    local setting = Proxy(variable, Settings.VarType.Boolean, name, default,
        function() return DQT.db[key] end,
        function(value)
            DQT.db[key] = value == true
            DQT.Refresh()
        end)
    return Settings.CreateCheckbox(category, setting, tooltip)
end

local function MarkerChoices()
    local container = Settings.CreateControlTextContainer()
    for index = DQT.MARKER_MIN, DQT.MARKER_MAX do
        container:Add(index, MARKERS[index])
    end
    return container:GetData()
end

local function Marker(variable, name, key, default, tooltip)
    local setting = Proxy(variable, Settings.VarType.Number, name, default,
        function() return DQT.db[key] end,
        function(value)
            if MARKERS[value] then
                DQT.db[key] = value
                DQT.Refresh()
            end
        end)
    return Dropdown(setting, MarkerChoices, tooltip)
end

-- Settings that need another AddOn are greyed out without it (author), not
-- hidden; their saved values stay, so they work once it is installed. The
-- settings list asks each time it draws the row (an initializer's modify
-- predicates, Blizzard_SettingControls.lua), so an AddOn that loads after
-- this page is built counts too. The same globals the features use.
local function QuestieLoaded()
    return type(QuestieLoader) == "table"
end

-- Without the game's focus (Classic Era, Anniversary), Questie's is the only
-- one: its follow switch shows on and greyed, and the sync has nothing to sync.
local function CanChooseQuestieFocus()
    return QuestieLoaded() and DQT.HasGameFocus()
end

local function ZygorLoaded()
    return DQT.ZygorAvailable()
end

local function RxpLoaded()
    return DQT.RxpAvailable()
end

local function OxpLoaded()
    return DQT.OxpAvailable()
end

local function QuestTrailLoaded()
    return DQT.QuestTrailAvailable()
end

local function PolestarLoaded()
    return DQT.PolestarAvailable()
end

local function QuestieAndTomTomLoaded()
    return type(TomTom) == "table" and (QuestieLoaded() or DQT.ZygorAvailable() or DQT.RxpAvailable()
        or DQT.OxpAvailable() or DQT.QuestTrailAvailable())
end

local function Needs(initializer, loaded)
    if type(initializer) == "table" and type(initializer.AddModifyPredicate) == "function" then
        initializer:AddModifyPredicate(loaded)
    end
    return initializer
end

-- A section heading, as Blizzard's Controls page adds them
-- (Blizzard_SettingControls.lua). Forever and Classic Era have it; the check
-- is only a safety check and changes no setting name.
local function Heading(text)
    if type(CreateSettingsListSectionHeaderInitializer) == "function" and type(layout) == "table"
            and type(layout.AddInitializer) == "function" then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
    end
end

-- The target button's key, set on this page (author, 2026-11-28): the game's own
-- key binding row (Blizzard_Keybindings.lua CreateKeybindingEntryInitializer, the
-- row its Key Bindings page shows), found by the binding's index. The settings
-- panel saves bindings when it closes (Blizzard_SettingsPanel.lua OnHide,
-- SaveBindings). Without that row, the key is set under Key Bindings only.
local function BindingIndex(action)
    if type(GetNumBindings) ~= "function" or type(GetBinding) ~= "function" then
        return nil
    end
    for index = 1, GetNumBindings() do
        if GetBinding(index) == action then
            return index
        end
    end
end

-- Every key binding of Bindings.xml, under its own heading, last on the page
-- (author, 2026-11-28: "put all the keybinds beneath the target button section").
local KEYS_HEADING = "Key Bindings"
local KEY_BINDINGS = {DQT.TARGET_BUTTON_BINDING, "DQT_ADD_TARGET", "DQT_ADD_TARGET_EXACT", "DQT_REMOVE_TARGET",
    "DQT_CLEAR_HIT_LIST", "DQT_RESYNC"}

local function AddKeyBindings()
    if type(CreateKeybindingEntryInitializer) ~= "function" or type(layout) ~= "table"
            or type(layout.AddInitializer) ~= "function" then
        return
    end
    local indexes = {}
    for _, action in ipairs(KEY_BINDINGS) do
        indexes[#indexes + 1] = BindingIndex(action)
    end
    if #indexes == 0 then
        return
    end
    Heading(KEYS_HEADING)
    for _, index in ipairs(indexes) do
        local initializer = CreateKeybindingEntryInitializer(index)
        -- The target button's row greys out with only the macro chosen; the others
        -- run /dqt commands and stay live.
        if GetBinding(index) == DQT.TARGET_BUTTON_BINDING then
            Needs(initializer, DQT.UsesButton)
        end
        layout:AddInitializer(initializer)
    end
end

function DQT.InitializeOptions()
    if not HasSettingsAPI() then
        return
    end
    local toolkit = DQT.Toolkit()
    if toolkit and type(toolkit.RegisterSettingsCategory) == "function" then
        category, layout = toolkit.RegisterSettingsCategory(TITLE)
    end
    local topLevel = not category
    if topLevel then
        category, layout = Settings.RegisterVerticalLayoutCategory(TITLE)
    end
    local toolkit = DQT.Toolkit()
    -- No on/off switch here (author, 2026-11-28: "remove the switch, it's
    -- confusing"); /dqt on and /dqt off stay.
    -- "Target with" (Dyre, 2026-11-29: a player asked for the macro, "Fine."): first,
    -- above the button's rows it greys out.
    local targetWith = Proxy("DQT_TARGET_WITH", Settings.VarType.String, "Target with", "button",
        function() return DQT.db.targetWith end,
        function(value) DQT.SetTargetWith(value) end)
    Dropdown(targetWith, function()
        local container = Settings.CreateControlTextContainer()
        for _, key in ipairs(DQT.TARGET_WITH_ORDER) do
            container:Add(key, DQT.TARGET_WITH_LABELS[key])
        end
        return container:GetData()
    end, "Target with the target button, the \"! Target (DQT)\" macro, or both. You put the macro on an action "
        .. "bar from the Macros window (/macro).")
    -- The button's size first (author: "Move and relabel the Size and reset size
    -- button up"), with no Reset row (SizeSliders), then its opacity (Dyre,
    -- 2026-11-29). Greyed out, not hidden, with only the macro chosen.
    local buttonSliders = SizeSliders(DQT.targetButton,
        {scale = "Target button size", opacity = "Target button opacity"},
        {scale = "How big the target button is." .. NOT_WITH_MACRO,
            opacity = "How solid the target button is. It shows at least 80% when your mouse is over it."
                .. NOT_WITH_MACRO})
    Needs(buttonSliders.scale, DQT.UsesButton)
    Needs(buttonSliders.opacity, DQT.UsesButton)
    -- Dyre, 2026-11-30: "Add an option to DQT to fade to 20% opacity in combat", then "it
    -- should apply to both the button and the targeting list panel". On by default
    -- (Dyre, 2026-12-07);
    -- only opacity changes, so no rebuild. Not greyed with the macro only: the box fades.
    local fade = Proxy("DQT_FADE_IN_COMBAT", Settings.VarType.Boolean, "Fade in combat", true,
        function() return DQT.db.fadeInCombat end,
        function(value)
            DQT.db.fadeInCombat = value == true
            DQT.ApplyButtonAlpha()
            if DQT.ApplyBoxAlpha then
                DQT.ApplyBoxAlpha()
            end
        end)
    Settings.CreateCheckbox(category, fade,
        "The target button and the Target Box fade to 20% while you're in combat.")
    -- Author, 2026-11-28: "Mark targets"; the tooltip stays.
    Flag("DQT_MARK", "Mark targets", "mark", true,
        "Put a raid marker on the mob or NPC the target button finds, so it is easy to spot.")
    Marker("DQT_MOB_MARKER", "Marker for mobs", "mobMarker", DQT.DEFAULT_MOB_MARKER,
        "The raid marker the target button puts on a mob it finds. In a raid, only leaders and assistants can "
            .. "mark.")
    Marker("DQT_NPC_MARKER", "Marker for NPCs", "npcMarker", DQT.DEFAULT_NPC_MARKER,
        "The raid marker the target button puts on an NPC it finds (anything you cannot attack), such as the one "
            .. "you turn the quest in to.")
    -- Dyre, 2026-11-30: "make it an option users can turn on just below the target
    -- mark choices". Greyed out where the client has no /ping (Classic Era).
    -- On by default (Dyre, 2026-12-07).
    Needs(Flag("DQT_PING", "Ping targets", "ping", true,
        "Ping the mob or NPC the target button finds, so your group sees where it is. Greyed out where the game "
            .. "has no pings."), function() return DQT.PingCommand() ~= nil end)
    local opener = Proxy("DQT_OPENER", Settings.VarType.String, "On a mob, also", DQT.OPENER_NONE,
        function() return DQT.db.opener end,
        function(value)
            local checked = DQT.CheckOpener(value)
            if checked then
                DQT.db.opener = checked
                DQT.Refresh()
            end
        end)
    Dropdown(opener, OpenerChoices,
        "What the target button does to a mob it finds: nothing, start attacking, or cast one of your spells, such as "
            .. "a low rank you tag mobs with. Only harmful spells with a cast time of 1 second or less are "
            .. "listed. Never on an NPC.")
    -- Dyre, 2026-11-30: "Yes, build it" (an idea from Next and Polestar). Right after
    -- the opener, which it guards: no second mob pulled in a fight.
    Flag("DQT_KEEP_TARGET", "Keep my target in combat", "keepTarget", true,
        "In a fight, pressing the target button while you have a living enemy targeted keeps that target.")
    Flag("DQT_SMART_ORDER", "Smart targeting mode", "smartOrder", true,
        "On (the default): the target button wants rare and named mobs first, then the mobs that drop the quest's "
            .. "items (highest drop rate first), then the mobs you kill for it. Off: the quest's own order. An "
            .. "order you drag in the Target Box wins over both.")
    -- Dyre, 2026-12-13: "obviously make it an option, off by default" (CookieCurse's
    -- request). Greyed out without Questie, which knows where the mobs spawn.
    local nearby = Proxy("DQT_NEARBY", Settings.VarType.Boolean, "Target nearby quest mobs", false,
        function() return DQT.db.nearby end,
        function(value)
            DQT.db.nearby = value == true
            DQT.ApplyNearby()
            DQT.Refresh()
        end)
    Needs(Settings.CreateCheckbox(category, nearby,
        "The target button also looks for mobs from every other quest in your log when they are within 90 yards, "
            .. "after your focused quest's mobs and your hit list." .. NEEDS_QUESTIE), DQT.NearbyAvailable)
    Flag("DQT_CHAT_UPDATES", "Say targeting changes in chat", "chatUpdates", true,
        "On (the default): chat says when the focused quest changes and when a finished objective's mob leaves "
            .. "the targets. Off: those lines are not shown. Errors, problems, and replies to your own commands always "
            .. "show.")
    -- Dyre, 2026-12-13: "Add an option to set nameplateMaxDistance CVar with a
    -- checkbox". Off by default; DQT.ApplyFarPlates (Core.lua) waits out combat.
    -- Then "The one owner is the Toolkit, but users can set it in either addon":
    -- with Dyre's Toolkit 2.28.0 or later, the toolkit's own checkbox on this page.
    local farPlatesTooltip = "Shows nameplates out to 80 yards instead of the game's usual 41 or 45, so the target "
        .. "button spots quest mobs from farther away."
    if DQT.ToolkitOwnsPlates() then
        toolkit.AddNameplateRangeSetting(category, layout, {addon = "DyresQuestTargeting", tooltip = farPlatesTooltip})
    else
        local farPlates = Proxy("DQT_FAR_PLATES", Settings.VarType.Boolean, "Show nameplates farther away", false,
            function() return DQT.db.farPlates end,
            function(value)
                DQT.db.farPlates = value == true
                DQT.ApplyFarPlates()
            end)
        Settings.CreateCheckbox(category, farPlates, farPlatesTooltip)
    end
    -- Every integration with another AddOn, under one heading (author, 1.3.0).
    Heading(INTEGRATIONS_HEADING)
    local questieFocus = Proxy("DQT_QUESTIE_FOCUS", Settings.VarType.Boolean, "Follow Questie's tracker focus", true,
        function() return DQT.db.questieFocus or not DQT.HasGameFocus() end,
        function(value)
            DQT.db.questieFocus = value == true
            DQT.Refresh()
        end)
    Needs(Settings.CreateCheckbox(category, questieFocus,
        "With Questie installed, also follow the quest (or objective) you focus in Questie's tracker; "
            .. "whichever focus you set last wins. Off: only the game's quest log and map focus count."
            .. (DQT.HasGameFocus() and NEEDS_QUESTIE or NO_GAME_FOCUS)), CanChooseQuestieFocus)
    Needs(Flag("DQT_ZYGOR_FOCUS", "Follow Zygor's current step", "zygorFocus", true,
        "With Zygor Guides Viewer installed, also target the mobs and NPCs of the guide step Zygor shows, "
            .. "for every quest of the step, and of the sticky steps shown with it. Whichever focus changed last "
            .. "wins; a new step counts as a change. A step that names no one (travel or text) leaves the quest "
            .. "focus in charge." .. NEEDS_ZYGOR), ZygorLoaded)
    Needs(Flag("DQT_RXP_FOCUS", "Follow RestedXP's current step", "rxpFocus", true,
        "With RestedXP installed, also target the mobs and NPCs RestedXP names on its current step and "
            .. "sticky steps. Whichever focus changed last wins; a new step counts as a change. A step that names "
            .. "no one leaves the quest focus in charge. RestedXP's own targeting macro is left alone."
            .. NEEDS_RXP), RxpLoaded)
    Needs(Flag("DQT_OXP_FOCUS", "Follow OpenXP's current step", "oxpFocus", true,
        "With OpenXP (up to 1.3.66) installed, also target the mobs and NPCs OpenXP names on its current step and "
            .. "sticky steps. Whichever focus changed last wins; a new step counts as a change. A step that names "
            .. "no one leaves the quest focus in charge. OpenXP's own quest target buttons are left alone."
            .. NEEDS_OXP), OxpLoaded)
    Needs(Flag("DQT_QTR_FOCUS", "Follow QuestTrail's current step", "qtrFocus", true,
        "With QuestTrail installed, also target the mobs and NPCs of the step its compass points at: the "
            .. "objective, the turn-in, or who gives the quest. Whichever focus changed last wins; a new step counts "
            .. "as a change. QuestTrail's own compass is left alone." .. NEEDS_QTR), QuestTrailLoaded)
    -- Dyre, 2026-11-30: "Yes, build it". One sentence (the lead's brief), plus the
    -- greyed-out line every Follow switch has.
    Needs(Flag("DQT_PST_FOCUS", "Follow Polestar's current step (Experimental)", "pstFocus", true,
        "With Polestar installed, also target the mobs and NPCs of its current step and of its \"While you're "
            .. "here\" lines." .. NEEDS_PST), PolestarLoaded)
    -- Which focus drives DQT (author-approved, 2026-11-14). The list, read each time
    -- it opens, has "Most Recent Focus" and the AddOns installed and followed; a saved
    -- choice that is not stays listed, and counts as "Most Recent Focus".
    local activeGuide = Proxy("DQT_ACTIVE_GUIDE", Settings.VarType.String, "Active guide", "recent",
        function() return DQT.db.activeGuide end,
        function(value) DQT.SelectGuide(value, true) end)
    Dropdown(activeGuide, function()
        local container = Settings.CreateControlTextContainer()
        for _, key in ipairs(DQT.ACTIVE_GUIDE_ORDER) do
            local label = DQT.ACTIVE_GUIDE_LABELS[key]
            if DQT.ActiveGuideOn(key) then
                container:Add(key, label)
            elseif key == DQT.db.activeGuide then
                container:Add(key, label .. " (not loaded or not followed)")
            end
        end
        return container:GetData()
    end, "Which focus drives the target button. Most Recent Focus (the default): whichever changed last, Questie's "
        .. "tracker, the game's quest log or map, or a guide's new step. Questie: your quest focus only; guide "
        .. "steps are ignored. Zygor, RestedXP, OpenXP, QuestTrail, or Polestar: that guide's current step, and each new step "
        .. "also focuses its quest in Questie's tracker. A quest you focus yourself wins until the guide's next step or "
        .. "a re-sync (the box's button, /dqt resync, or its key binding). The quest Questie and the game focus by "
        .. "themselves when you accept a quest is ignored. Lists only the AddOns installed and followed above.")
    Needs(Flag("DQT_SYNC_FOCUS", "Keep Questie's and the game's focus in sync", "syncFocus", false,
        "With Questie installed: focusing a quest in Questie's tracker also focuses it in the game's quest "
            .. "log and map, and the other way round. A Questie objective focus gives the game its quest. "
            .. "Needs \"Follow Questie's tracker focus\"."
            .. (DQT.HasGameFocus() and NEEDS_QUESTIE or NO_GAME_SYNC)), CanChooseQuestieFocus)
    local tomtom = Proxy("DQT_TOMTOM", Settings.VarType.Boolean, "Point TomTom at the focused quest", false,
        function() return DQT.db.tomtom end,
        function(value)
            DQT.db.tomtom = value == true
            DQT.Refresh()
            if DQT.db.tomtom and DQT.current then
                DQT.PointTomTom(DQT.current.quest, DQT.current.kept, true)
            end
        end)
    Needs(Settings.CreateCheckbox(category, tomtom,
        "Points the TomTom arrow at the location of Zygor's, RestedXP's, OpenXP's, or QuestTrail's current step, when you "
            .. "follow one and it has a location. With QuestTrail loaded, the waypoint is set so QuestTrail's compass "
            .. "keeps its own plan. Otherwise, with Questie, at the nearest of the quest mobs the target button looks for "
            .. "(the best droppers, for a quest item), or at the turn-in once the quest is done. It moves when the "
            .. "step, its waypoint, the focused quest or objective changes, an objective is done, or the quest "
            .. "is ready to turn in. Not while Polestar's step leads: Polestar sets its own." .. NEEDS_QUESTIE_TOMTOM),
        QuestieAndTomTomLoaded)
    Heading(BOX_HEADING)
    Flag("DQT_SHOW_BOX", "Show the Target Box", "showBox", true,
        "A box with your focused quest, what the target button looks for (with drop rates), the names left out, and your "
            .. "hit list, with buttons to add your target or remove names. It hides when there is nothing to show. "
            .. "Move it with /dqt unlock.")
    Flag("DQT_START_QUEST_FOLDED", "Start the quest targets folded", "startQuestFolded", false,
        "At login, the quest's part of the box (its targets) starts folded under the quest's name. During "
            .. "play, a click on the quest's name folds or opens it.")
    Flag("DQT_START_HIT_LIST_FOLDED", "Start the hit list folded", "startHitListFolded", true,
        "At login, the hit list starts folded: only its \"Hit list\" bar shows. During play, a click on "
            .. "that bar folds or opens it. The button at the header's right folds or opens all.")
    local style = Proxy("DQT_BOX_STYLE", Settings.VarType.String, "Style", DQT.DEFAULT_BOX_STYLE,
        function() return DQT.db.boxStyle end,
        function(value)
            if DQT.BOX_STYLES[value] then
                DQT.db.boxStyle = value
                DQT.ApplyBoxStyle()
            end
        end)
    Dropdown(style, function()
        local container = Settings.CreateControlTextContainer()
        for _, key in ipairs(DQT.BOX_STYLE_ORDER) do
            container:Add(key, DQT.BOX_STYLES[key].label)
        end
        return container:GetData()
    end, "The box's colors: a brown or a near-black panel, both with a gold edge and gold titles.")
    SizeSliders(DQT.box, {height = "Max height"}, {
        height = "The most the box grows to. It grows and shrinks with what it shows; a longer list is "
            .. "cut, and its last row says how many more (/dqt list shows all).",
        textSize = "The size of the text only; the box keeps its size, and fewer rows fit at bigger text."})
    AddKeyBindings()
    if topLevel then
        Settings.RegisterAddOnCategory(category)
    end
end

-- Never opened in combat (no panels in combat); /dqt list still works then.
function DQT.OpenSettings()
    if not category then
        DQT.Report(UNAVAILABLE)
        return
    end
    if InCombatLockdown() then
        DQT.Report("The settings open out of combat. /dqt list shows what the target button targets.")
        return
    end
    Settings.OpenToCategory(category:GetID())
end
