-- Run from the repository root: lua tests/run.lua
-- These mocks test AddOn logic, not Forever compatibility, protected actions,
-- secret-value behavior, or taint.
-- Every test gets its own globals, clock, event frames, and namespace.
if _VERSION ~= "Lua 5.1" then
    io.stderr:write("This suite requires Lua 5.1; found " .. tostring(_VERSION) .. "\n")
    os.exit(1)
end

local tests = {}
local function test(name, body)
    tests[#tests + 1] = {name = name, body = body}
end
local function equal(actual, expected, context)
    if actual ~= expected then
        error((context or "value") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end
local function contains(actual, fragment, context)
    if type(actual) ~= "string" or not actual:find(fragment, 1, true) then
        error((context or "text") .. ": expected text containing " .. fragment
            .. ", got " .. tostring(actual), 2)
    end
end
local function lacks(actual, fragment, context)
    if type(actual) == "string" and actual:find(fragment, 1, true) then
        error((context or "text") .. ": expected no " .. fragment .. " in " .. actual, 2)
    end
end

local ADDON = "DyresQuestTargeting"
local RUNTIME_FILES = {"Commands.lua", "Core.lua", "Quest.lua", "Macro.lua", "Box.lua", "Options.lua"}
-- Dyre's Toolkit's files the tests load: the real toolkit in ../DyresToolkit
-- when that folder is there, else the copy in tests/toolkit (as in CI). Not
-- the minimap, which needs the embedded libraries.
local TOOLKIT_FILES = {"Core.lua", "Layout.lua", "Widgets.lua", "Settings.lua", "Profiles.lua"}
local TOOLKIT_DIR = "tests/toolkit/"
-- DQT_VENDORED_TOOLKIT=1 runs against the copy, as CI does.
do
    local real = not os.getenv("DQT_VENDORED_TOOLKIT") and io.open("../DyresToolkit/Core.lua", "rb")
    if real then
        real:close()
        TOOLKIT_DIR = "../DyresToolkit/"
    end
end
print("Dyre's Toolkit from " .. TOOLKIT_DIR)
local PAGE = "Dyre's Quest Targeting"
-- Under "Dyre's AddOns", the toolkit says "Dyre's " once (its ShortName).
local SHORT_PAGE = "Quest Targeting"
local MACRO = "! Target (DQT)"
local OLD_MACRO = "! Quest Targets"
local ACCOUNT_SLOTS, CHARACTER_SLOTS = 120, 30

-- A secret stands in for the client's opaque values; tests mark them with
-- issecretvalue, and any comparison or concatenation with one raises an error.
local function secret()
    return setmetatable({}, {
        __eq = function() error("compared a secret value") end,
        __lt = function() error("compared a secret value") end,
        __le = function() error("compared a secret value") end,
        __concat = function() error("concatenated a secret value") end,
        __tostring = function() error("printed a secret value") end,
        __index = function() error("indexed a secret value") end,
    })
end

-- QuestieDB's public reads (contract 4), from a small table of quests,
-- NPCs, and items.
local function questieDB(data, contract)
    local function reader(rows, field)
        return function(id) return rows[id] and rows[id][field] end
    end
    return {
        RequireContract = function(required) return required <= (contract or 4) end,
        Quest = {objectives = reader(data.quests, "objectives"), finishedBy = reader(data.quests, "finishedBy"),
            startedBy = reader(data.quests, "startedBy")},
        Npc = {name = function(id) return data.npcs[id] end,
            rank = function(id) return (data.ranks or {})[id] or 0 end,
            spawns = function(id) return (data.spawns or {})[id] or {} end},
        Item = {name = reader(data.items, "name"), npcDrops = reader(data.items, "drops")},
    }
end

local WIDE = 2047

local function fixture(options)
    options = options or {}
    local state = {frames = {}, messages = {}, now = 100, combat = false, secrets = {}, settings = {},
        timers = {}, quests = options.quests or {}, focus = options.focus, writes = 0,
        account = options.accountMacros or {}, character = options.characterMacros or {}}
    local env = setmetatable({}, {__index = _G})
    env._G = env
    env.SlashCmdList = options.slashCmdList or {}
    for key, value in pairs(options.globals or {}) do env[key] = value end
    env.DEFAULT_CHAT_FRAME = {AddMessage = function(_, message)
        state.messages[#state.messages + 1] = message
    end}
    state.toc = {}
    for text in io.lines(ADDON .. ".toc") do
        local key, value = text:match("^##%s*([^:]+):%s*(.-)%s*$")
        if key then state.toc[key] = value end
    end
    env.C_AddOns = {GetAddOnMetadata = function(name, field)
        equal(name, ADDON, "metadata uses the AddOn folder name")
        return state.toc[field] or ""
    end}
    env.GetTime = function() return state.now end
    env.InCombatLockdown = function() return state.combat end
    -- In combat while the UI loads (a /reload in a fight): the lockdown starts later.
    env.UnitAffectingCombat = function(unit) return unit == "player" and (state.combat or options.fightAtLogin == true) end
    -- Key bindings: state.bindingKeys[action] is the key bound to it; the list holds
    -- the bindings the game knows, in order (Bindings.xml's names).
    state.bindingKeys = options.bindingKeys or {}
    state.bindingList = {"DQT_ADD_TARGET", "DQT_ADD_TARGET_EXACT", "DQT_REMOVE_TARGET", "DQT_CLEAR_HIT_LIST",
        "DQT_RESYNC",
        "CLICK DyresQuestTargetingButton:LeftButton"}
    env.GetBindingKey = function(action) return state.bindingKeys[action] end
    -- As the client: "SHIFT-F" abbreviated is "S-F".
    env.GetBindingText = function(key, abbreviate)
        if abbreviate then return (key:gsub("SHIFT%-", "S-"):gsub("CTRL%-", "C-")) end
        return (key:gsub("SHIFT%-", "Shift-"))
    end
    env.GetNumBindings = function() return #state.bindingList end
    env.GetBinding = function(index) return state.bindingList[index] end
    if not options.noKeybindRow then
        env.CreateKeybindingEntryInitializer = function(index)
            local object = {bindingIndex = index}
            function object:AddModifyPredicate(func)
                self.predicates = self.predicates or {}
                self.predicates[#self.predicates + 1] = func
            end
            function object:Enabled()
                for _, func in ipairs(self.predicates or {}) do
                    if not func() then return false end
                end
                return true
            end
            return object
        end
    end
    env.issecretvalue = function(value) return state.secrets[value] == true end
    env.C_Timer = {After = function(seconds, callback)
        state.timers[#state.timers + 1] = {at = state.now + seconds, callback = callback}
    end}
    function state.advance(seconds)
        state.now = state.now + (seconds or 1)
        local due = {}
        for index = #state.timers, 1, -1 do
            if state.timers[index].at <= state.now then
                due[#due + 1] = table.remove(state.timers, index)
            end
        end
        for _, timer in ipairs(due) do timer.callback() end
    end
    if not options.noConstants then
        env.Constants = {MacroConsts = {MAX_ACCOUNT_MACROS = ACCOUNT_SLOTS, MAX_CHARACTER_MACROS = CHARACTER_SLOTS}}
    end

    -- Quests: the super-tracked one and each quest's objectives.
    env.C_SuperTrack = {GetSuperTrackedQuestID = function() return state.focus end}
    -- Setting the focus fires SUPER_TRACKING_CHANGED, here at once.
    function env.C_SuperTrack.SetSuperTrackedQuestID(questID)
        state.focusSets = (state.focusSets or 0) + 1
        state.focus = questID
        state.emit("SUPER_TRACKING_CHANGED")
    end
    env.C_QuestLog = {
        GetQuestObjectives = function(id) return state.quests[id] and state.quests[id].objectives end,
        GetLogIndexForQuestID = function(id) if state.quests[id] then return 1 end end,
        IsComplete = function(id) return state.quests[id] and state.quests[id].complete == true end,
        GetTitleForQuestID = function(id) return state.quests[id] and state.quests[id].title end,
    }
    if options.missingObjectives then
        env.C_QuestLog.GetQuestObjectives = nil
    end
    -- Classic Era and Anniversary: no C_SuperTrack, and the older quest log
    -- functions (an index from 1, 0 for a quest not in the log; the sixth
    -- return of GetQuestLogTitle is 1 for a complete quest).
    if options.classic then
        env.C_SuperTrack = nil
        -- Found in client: Classic Era has a global of this name, which must
        -- not pass for C_SuperTrack's function.
        env.GetSuperTrackedQuestID = function() return nil end
        -- As in client: registering an event the client does not know fails.
        state.unknownEvents = {SUPER_TRACKING_CHANGED = true}
        env.C_QuestLog.GetLogIndexForQuestID = nil
        env.C_QuestLog.IsComplete = nil
        env.C_QuestLog.GetTitleForQuestID = nil
        local function ordered()
            local ids = {}
            for id in pairs(state.quests) do ids[#ids + 1] = id end
            table.sort(ids)
            return ids
        end
        env.GetQuestLogIndexByID = function(id)
            for index, each in ipairs(ordered()) do
                if each == id then return index end
            end
            return 0
        end
        env.GetQuestLogTitle = function(index)
            local id = ordered()[index]
            local quest = id and state.quests[id]
            if not quest then return nil end
            return quest.title, 10, 0, false, false, quest.complete and 1 or nil, 0, id
        end
    end
    if options.db then
        env.LibQuestieDB = questieDB(options.db, options.dbContract)
    end
    -- The game's macro option parser, for [mod:shift] only: the first clause
    -- whose conditions match, or nil.
    if not options.noOptionParse then
        env.SecureCmdOptionParse = function(text)
            for clause in (text .. ";"):gmatch("%s*(.-)%s*;") do
                local conditions, action = clause:match("^%[(.-)%]%s*(.*)$")
                if not conditions then
                    return clause
                end
                if (conditions == "mod:shift") == (state.shift == true) then
                    return action
                end
            end
        end
    end
    -- hooksecurefunc as the client's: runs the hook after the original.
    env.hooksecurefunc = function(owner, name, hook)
        local original = owner[name]
        owner[name] = function(...)
            local results = {original(...)}
            hook(...)
            return unpack(results)
        end
    end
    -- Questie: its tracker focus in its per-character saved data, set by
    -- TrackerUtils, a module reached through the global QuestieLoader.
    if options.questie then
        local char = {TrackerFocus = options.questie.focus}
        env.Questie = {db = {char = char}}
        local utils = {}
        state.questieFocusCalls = 0
        function utils:FocusQuest(questID)
            state.questieFocusCalls = state.questieFocusCalls + 1
            char.TrackerFocus = questID
            -- Questie 12.9.0 (TrackerUtils.lua): the game's focus too.
            if options.questie.superTrack and env.C_SuperTrack.GetSuperTrackedQuestID() ~= questID then
                env.C_SuperTrack.SetSuperTrackedQuestID(questID)
            end
            return true
        end
        function utils:FocusObjective(questID, index) char.TrackerFocus = questID .. " " .. index return true end
        function utils:UnFocus() char.TrackerFocus = nil end
        -- TomTom targets as Questie sets them: the quest's nearest spawn, or a point.
        state.waypoints = {}
        function utils.SetQuestTomTomTarget(questID)
            state.waypoints[#state.waypoints + 1] = "quest " .. questID
            return true
        end
        function utils:SetTomTomTarget(title, zone, x, y)
            state.waypoints[#state.waypoints + 1] = title .. " " .. zone .. " " .. x .. "," .. y
        end
        state.questieUtils = utils
        state.notes = 0
        local modules = {
            TrackerUtils = utils,
            QuestieQuest = {ToggleNotes = function(_, show)
                equal(show, false)
                state.notes = state.notes + 1
            end},
            -- Questie's quest objects: objectives by index, each with its spawns.
            QuestieDB = {GetQuest = function(questID)
                local spawns = options.questie.spawns and options.questie.spawns[questID]
                local objectives = {}
                for index, spawn in pairs(spawns or {}) do objectives[index] = {spawnList = spawn} end
                local nearest = options.questie.questSpawns and options.questie.questSpawns[questID] or {}
                return {Objectives = objectives, spawn = nearest.spawn, zone = nearest.zone, name = nearest.name}
            end,
            -- {rate, source}, as Questie's DropDB answers.
            GetItemDroprate = function(itemID, npcID)
                local rates = options.questie.rates and options.questie.rates[itemID]
                if rates and rates[npcID] then return {rates[npcID], "wowhead"} end
            end},
            -- An NPC's spawns here are one point and its distance from you.
            DistanceUtils = {GetNearestObjective = function(list) return list.spawn, list.zone, list.name end,
                GetNearestSpawn = function(spawns) return spawns.at, spawns.zone, spawns.far end,
                GetNearestSpawnForQuest = function(quest) return quest.spawn, quest.zone, quest.name end},
            -- Area IDs to map IDs: area 141 is map 1438 here.
            ZoneDB = {GetUiMapIdByAreaId = function(_, area) return ({[141] = 1438})[area] end},
        }
        function modules.QuestieDB:GetNPC(npcID)
            local npc = options.questie.npcs and options.questie.npcs[npcID]
            return npc and {name = npc.name, spawns = npc}
        end
        env.QuestieLoader = {ImportModule = function(_, name)
            -- As Questie's loader: an unknown module is an empty table.
            return modules[name] or {}
        end}
    end
    if options.tomtom then
        env.TomTom = {}
    end
    -- TomTom's own calls, as a guide step's location uses them. options.tomtomApi.
    if options.tomtomApi then
        state.tomtomPoints, state.tomtomRemoved = {}, {}
        env.TomTom = {}
        function env.TomTom:AddWaypoint(map, x, y, opts)
            local point = {map = map, x = x, y = y, opts = opts, text = map .. " " .. x .. "," .. y}
            state.tomtomPoints[#state.tomtomPoints + 1] = point
            return point
        end
        function env.TomTom:RemoveWaypoint(uid)
            state.tomtomRemoved[#state.tomtomRemoved + 1] = uid
        end
    end
    -- LibStub's libraries, as the AddOns below register them.
    state.libraries = {}
    if options.rxp or options.oxp or options.questtrail then
        env.LibStub = {GetLibrary = function(_, name, silent)
            equal(silent, true, "asks silently")
            return state.libraries[name]
        end}
    end
    -- QuestTrail: only the fields DQT reads, as its source names them, through its
    -- modules' library (LibStub "QuestTrail-Modules").ns. options.questtrail.current is
    -- the compass's target; options.questtrail.noFocus leaves out ns.Focus.
    if options.questtrail then
        local ns = {Arrow = {current = options.questtrail.current}}
        state.qtrHooks = 0
        for _, name in ipairs({"SavePlan", "Advance", "AdvanceDone"}) do
            ns.Arrow[name] = function() state.qtrHooks = state.qtrHooks + 1 end
        end
        if not options.questtrail.noFocus then
            -- As Focus.Set: the game's focus on a quest in the log, else none.
            ns.Focus = {Set = function(questID)
                local quest = options.quests and options.quests[questID]
                env.C_SuperTrack.SetSuperTrackedQuestID(quest and questID or 0)
            end}
        end
        state.libraries["QuestTrail-Modules"] = {ns = ns}
        -- As a new plan: the target set, the game's focus moved to its quest, then SavePlan.
        function state.qtrStep(current)
            ns.Arrow.current = current
            if ns.Focus and current and current.q then ns.Focus.Set(current.q, "plan") end
            ns.Arrow.SavePlan(current)
        end
        state.qtr = ns
    end
    -- Polestar: only the fields DQT reads, as its source names them (Polestar 0.4.3.1).
    -- options.polestar: guide {id, title, steps = {[i] = {goals = raw goals}}}, index,
    -- views ([i] = {goals = goal views, current}), here (While you're here lines),
    -- along ([step .. ":" .. index] = raw goal), names ([id] = name), version.
    if options.polestar then
        local pst = options.polestar
        state.pstHandlers = {}
        state.pstFollow = 0
        env.Polestar = {
            API = {version = pst.version or 1},
            On = function(message, fn)
                state.pstHandlers[message] = state.pstHandlers[message] or {}
                table.insert(state.pstHandlers[message], fn)
                return {}
            end,
            Engine = {
                GetGuide = function() return pst.guide end,
                GetStepIndex = function() return pst.index end,
                GetStepView = function(index, shared)
                    equal(shared, true, "the shared view")
                    return pst.views[index]
                end,
                StepNumber = function(index) return index end,
                GetWhileHereList = function() return pst.here or {} end,
                AlongGoal = function(step, index) return (pst.along or {})[step .. ":" .. index] end,
            },
            -- pst.native: Names.Native()'s answer; nil leaves it out (an older Polestar).
            Names = {Npc = function(id) return (pst.names or {})[id] end,
                Native = pst.native ~= nil and function() return pst.native end or nil},
            Nav = {API = {Follow = function() state.pstFollow = state.pstFollow + 1 end}},
        }
        state.pst = pst
        function state.pstFire(message, ...)
            for _, fn in ipairs(state.pstHandlers[message] or {}) do fn(...) end
        end
        -- As a step change in Polestar: STEP_CHANGED, then WAYPOINT_CHANGED (twice, as
        -- found in client).
        function state.pstStep(index)
            pst.index = index
            state.pstFire("STEP_CHANGED", index)
            state.pstFire("WAYPOINT_CHANGED", {})
            state.pstFire("WAYPOINT_CHANGED", {})
        end
    end
    -- Zygor Guides Viewer: only the fields DQT reads, as its source names
    -- them (a paid AddOn: none of its code is here). options.zygor.step and
    -- .stickies are the shown steps; options.zygor.noMessages leaves out
    -- AddMessageHandler.
    -- RestedXP, and OpenXP (its fork, the same engine under another AceAddon
    -- name): only the fields DQT reads, as their source names them, through
    -- AceAddon. options.rxp.steps (options.oxp.steps) are the active steps in
    -- the engine's order.
    local engines = {}
    local function Engine(opts, aceName, guideName)
        local addon = {RXPFrame = not opts.noFrame and {activeSteps = opts.steps or {}} or nil,
            currentGuide = {name = guideName}, targeting = {}, activeWaypoints = opts.waypoints}
        state.mapUpdates = state.mapUpdates or 0
        function addon.UpdateMap(resetPins)
            if resetPins then state.mapUpdates = state.mapUpdates + 1 end
        end
        state.unitListUpdates = state.unitListUpdates or 0
        function addon.targeting:UpdateUnitList() state.unitListUpdates = state.unitListUpdates + 1 end
        engines[aceName] = addon
        state.libraries["AceAddon-3.0"] = {GetAddon = function(_, name, silent)
            equal(silent, true, "asks silently")
            return engines[name]
        end}
        -- As UpdateMap(true): a new arrow list. UpdateMap() only sets a flag.
        local function Map(waypoints)
            addon.activeWaypoints = waypoints
            addon.UpdateMap(true)
        end
        -- As SetStep: the new active steps; the engine then updates its list.
        local function Steps(steps)
            local active = addon.RXPFrame.activeSteps
            for index = #active, 1, -1 do active[index] = nil end
            for index, step in ipairs(steps) do active[index] = step end
            addon.targeting:UpdateUnitList()
        end
        return addon, Steps, Map
    end
    if options.rxp then
        state.rxp, state.rxpSteps, state.rxpMap = Engine(options.rxp, "RXPGuides", "1-10 Teldrassil")
    end
    if options.oxp then
        state.oxp, state.oxpSteps, state.oxpMap = Engine(options.oxp, "OpenXP", "21-30 Ashenvale")
    end
    if options.zygor then
        local zgv = {CurrentGuide = {title = "Leveling Guides\\Elwynn Forest (1-13)",
            title_short = "Elwynn Forest (1-13)"}, CurrentStep = options.zygor.step,
            CurrentStickies = options.zygor.stickies}
        -- As Localizers.lua GetTranslatedNPC(id, fallback): name, desc, found;
        -- options.zygor.translated holds the names it finds (the client's language).
        if options.zygor.translated then
            zgv.Localizers = {GetTranslatedNPC = function(self, id, fallback)
                equal(self, zgv.Localizers, "called as a method")
                local found = options.zygor.translated[id]
                if found == "!error" then
                    error("Zygor's tooltip scanner failed")
                end
                return found or fallback or ("(npc " .. tostring(id) .. ")"), nil, found
            end}
        end
        local handlers = {}
        if not options.zygor.noMessages then
            -- As Zygor's: handler(self, message, ...), unprotected.
            function zgv:AddMessageHandler(message, handler)
                handlers[#handlers + 1] = {message = message, handler = handler}
            end
        end
        function state.zygorSend(message, ...)
            for _, entry in ipairs(handlers) do
                if entry.message == message then entry.handler(zgv, message, ...) end
            end
        end
        -- As ZGV:FocusStep: the new step, with track Zygor's own game focus
        -- on the step's first quest (ZGV:TrackQuest), then ZGV_STEP_CHANGED.
        function state.zygorStep(step, stickies, track)
            zgv.CurrentStep, zgv.CurrentStickies = step, stickies
            for _, each in ipairs(track and step.goals or {}) do
                if each.questid then
                    env.C_SuperTrack.SetSuperTrackedQuestID(each.questid)
                    break
                end
            end
            state.zygorSend("ZGV_STEP_CHANGED", step.num)
        end
        state.zygor = zgv
        env.ZygorGuidesViewer = zgv
    end
    -- The client's tooltip by creature link (C_TooltipInfo.GetHyperlink): a name for
    -- the NPCs in options.clientNames (the client's language), an empty tooltip else.
    env.RETRIEVING_DATA = "Retrieving data"
    env.RETRIEVING_ITEM_INFO = "Retrieving item information"
    if options.clientNames then
        state.tooltipReads = {}
        env.C_TooltipInfo = {GetHyperlink = function(link)
            local id = tonumber(link:match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-0$"))
            equal(id ~= nil, true, "a creature link: " .. link)
            state.tooltipReads[id] = (state.tooltipReads[id] or 0) + 1
            local name = options.clientNames[id]
            return {lines = name and {{leftText = name}} or {}}
        end}
    end

    -- Macros: account slots 1-120, character slots from 121, as the client
    -- numbers them. Writing in combat is refused, as the client does.
    local function allMacros()
        local list = {}
        for index, macro in ipairs(state.account) do list[index] = macro end
        for index, macro in ipairs(state.character) do list[ACCOUNT_SLOTS + index] = macro end
        return list
    end
    env.GetMacroIndexByName = function(name)
        for index, macro in pairs(allMacros()) do
            if macro.name == name then return index end
        end
        return 0
    end
    env.GetMacroBody = function(index) return allMacros()[index].body end
    env.GetMacroInfo = function(index)
        local macro = allMacros()[index]
        if macro then return macro.name, macro.icon, macro.body end
    end
    env.GetNumMacros = function() return #state.account, #state.character end
    env.CreateMacro = function(name, icon, body, perCharacter)
        if state.combat then error("CreateMacro in combat") end
        equal(#name <= 16, true, "macro names hold at most 16 letters")
        equal(#body <= 255, true, "macro bodies hold at most 255 letters")
        local list = perCharacter and state.character or state.account
        list[#list + 1] = {name = name, icon = icon, body = body}
        state.writes = state.writes + 1
    end
    env.EditMacro = function(index, name, icon, body)
        if state.combat then error("EditMacro in combat") end
        equal(#body <= 255, true, "macro bodies hold at most 255 letters")
        local macro = allMacros()[index]
        macro.name, macro.icon, macro.body = name, icon, body
        state.writes = state.writes + 1
    end
    env.DeleteMacro = function(index)
        if state.combat then error("DeleteMacro in combat") end
        if index > ACCOUNT_SLOTS then
            table.remove(state.character, index - ACCOUNT_SLOTS)
        else
            table.remove(state.account, index)
        end
        state.deletes = (state.deletes or 0) + 1
    end
    -- The target button's targeting text as written (the macro is gone, 1.9.0).
    function state.buttonText()
        local button = env.DyresQuestTargetingButton
        return button and button:GetAttribute("*macrotext1")
    end
    -- The same text in the old macro's order, for the many tests about which names
    -- are targeted and in what order: the target lines least wanted first, without
    -- the live-first condition. The button's own order has its own tests
    -- (state.buttonText).
    function state.macro()
        local text = state.buttonText()
        if not text then return nil end
        local before, names, after = {}, {}, {}
        for line in (text .. "\n"):gmatch("(.-)\n") do
            if line:find("^/targetexact ") or line:find("^/tar ") then
                table.insert(names, 1, (line:gsub("%[noexists%]%[dead%] ", "", 1)))
            elseif #names == 0 then
                before[#before + 1] = line
            else
                after[#after + 1] = line
            end
        end
        for _, line in ipairs(names) do before[#before + 1] = line end
        for _, line in ipairs(after) do before[#before + 1] = line end
        return table.concat(before, "\n")
    end

    -- The player's target.
    env.IsShiftKeyDown = function() return state.shift == true end
    env.GetCursorPosition = function() return state.cursorX or 0, state.cursorY or 0 end
    env.UnitExists = function(unit) equal(unit, "target") return state.target ~= nil end
    env.UnitName = function(unit)
        -- The toolkit's profile names this character "Name - Realm".
        if unit == "player" then return "Dyre" end
        equal(unit, "target")
        return state.target
    end
    env.GetRealmName = function() return "Forever" end
    env.UnitClass = function() return "Mage" end

    -- Settings: proxy settings with getters and setters, as the client builds them.
    if not options.noSettings then
        local function initializer(category, setting, extra, tooltip)
            local object = {setting = setting, options = extra, tooltip = tooltip}
            -- As the client's: the row is greyed out while a predicate is false.
            function object:AddModifyPredicate(func)
                self.predicates = self.predicates or {}
                self.predicates[#self.predicates + 1] = func
            end
            function object:Enabled()
                for _, func in ipairs(self.predicates or {}) do
                    if not func() then return false end
                end
                return true
            end
            category.initializers[#category.initializers + 1] = object
            return object
        end
        env.Settings = {
            VarType = {Boolean = "boolean", Number = "number", String = "string"},
            -- Returns the category and its layout, as the client does.
            RegisterVerticalLayoutCategory = function(name)
                local category = {name = name, initializers = {}}
                function category:GetID() return "id:" .. name end
                local layout = {}
                function layout:AddInitializer(object)
                    category.initializers[#category.initializers + 1] = object
                end
                return category, layout
            end,
            -- DQT's page under Dyre's Toolkit's home; state.registered is DQT's page either way.
            RegisterVerticalLayoutSubcategory = function(parent, name)
                local category, layout = env.Settings.RegisterVerticalLayoutCategory(name)
                category.parent = parent
                if name == PAGE or name == SHORT_PAGE then state.registered = category end
                return category, layout
            end,
            NotifyUpdate = function(variable) state.notified = variable end,
            CreateSlider = function(category, setting, sliderOptions, tooltip)
                return initializer(category, setting, sliderOptions, tooltip)
            end,
            CreateSliderOptions = function(minValue, maxValue, step)
                return {minValue = minValue, maxValue = maxValue, step = step}
            end,
            RegisterProxySetting = function(category, variable, variableType, name, default, getValue, setValue)
                equal(state.settings[variable], nil, "setting variables are unique")
                local setting = {variable = variable, type = variableType, name = name, default = default}
                function setting:GetValue() return getValue() end
                function setting:SetValue(value) setValue(value) end
                state.settings[variable] = setting
                return setting
            end,
            RegisterAddOnCategory = function(category)
                if category.name == PAGE then state.registered = category else state.home = category end
            end,
            CreateCheckbox = function(category, setting, tooltip) return initializer(category, setting, nil, tooltip) end,
            CreateDropdown = function(category, setting, choices, tooltip)
                return initializer(category, setting, choices, tooltip)
            end,
            CreateControlTextContainer = function()
                local data = {}
                return {Add = function(_, value, label) data[#data + 1] = {value = value, label = label} end,
                    GetData = function() return data end}
            end,
            OpenToCategory = function(id) state.opened = id end,
        }
    end

    if not options.noSettings and not options.noSectionHeaders then
        env.CreateSettingsListSectionHeaderInitializer = function(name) return {header = name} end
    end
    if not options.noSettings then
        env.CreateSettingsButtonInitializer = function(name, label, onClick, tooltip)
            return {button = label, onClick = onClick, tooltip = tooltip}
        end
    end

    -- Frames, as far as DQT, its box, and Dyre's Toolkit use them. Unknown
    -- methods (layout and colors) do nothing.
    local SPOTS = {CENTER = {0.5, 0.5}, BOTTOMLEFT = {0, 0}, BOTTOMRIGHT = {1, 0}, TOPLEFT = {0, 1},
        TOPRIGHT = {1, 1}, TOP = {0.5, 1}, BOTTOM = {0.5, 0}, LEFT = {0, 0.5}, RIGHT = {1, 0.5}}
    local function newFrame(kind, frameName, parent, template)
        local frame = {kind = kind, name = frameName, parent = parent, template = template, events = {},
            scripts = {}, points = {}, shown = true, enabled = true, children = {}}
        if parent and parent.children then parent.children[#parent.children + 1] = frame end
        if kind == "Button" then frame.mouse = true end
        function frame:RegisterEvent(event)
            if event == "COMBAT_LOG_EVENT_UNFILTERED" then
                error("COMBAT_LOG_EVENT_UNFILTERED is restricted")
            end
            if state.unknownEvents and state.unknownEvents[event] then
                error('Attempt to register unknown event "' .. event .. '"')
            end
            self.events[event] = true
        end
        function frame:UnregisterEvent(event) self.events[event] = nil end
        function frame:RegisterUnitEvent(event, unit)
            equal(unit, "player")
            self.events[event] = true
        end
        function frame:SetScript(script, callback) self.scripts[script] = callback end
        function frame:GetScript(script) return self.scripts[script] end
        function frame:StartMoving() self.moving = true end
        function frame:StopMovingOrSizing() self.moving = false end
        function frame:HookScript(script, hook)
            local original = self.scripts[script]
            self.scripts[script] = function(...)
                if original then original(...) end
                hook(...)
            end
        end
        function frame:SetBackdrop(backdrop) self.backdrop = backdrop end
        function frame:SetBackdropColor(...) self.backdropColor = {...} end
        function frame:SetBackdropBorderColor(...) self.backdropBorder = {...} end
        function frame:EnableMouse(value) self.mouse = value == true end
        function frame:SetAlpha(value) self.alpha = value end
        function frame:GetAlpha() return self.alpha or 1 end
        function frame:SetScale(value) self.scale = value end
        function frame:GetScale() return self.scale or 1 end
        function frame:GetTop() local _, y = self:GetCenter() return y + (self.height or 0) / 2 end
        function frame:GetLeft() local x = self:GetCenter() return x - (self.width or 0) / 2 end
        function frame:GetRight() local x = self:GetCenter() return x + (self.width or 0) / 2 end
        function frame:GetEffectiveScale()
            local parentScale = self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale() or 1
            return (self.scale or 1) * parentScale
        end
        function frame:GetNumPoints() return #self.points end
        function frame:GetWidth() return self.width or 0 end
        function frame:GetHeight() return self.height or 0 end
        function frame:SetWidth(width) self.width = width end
        function frame:SetHeight(height) self.height = height end
        function frame:SetSize(width, height) self.width, self.height = width, height end
        function frame:GetCenter()
            local x, y = state.absCenter(self)
            local scale = self:GetEffectiveScale()
            return x / scale, y / scale
        end
        -- As the client: a secure frame does not change in combat.
        local function Guard(name)
            if state.combat and frame:IsProtected() then error(name .. " on a protected frame in combat") end
        end
        function frame:Show() Guard("Show") self.shown = true end
        function frame:Hide() Guard("Hide") self.shown = false end
        function frame:SetShown(value) Guard("SetShown") self.shown = value == true end
        function frame:IsShown() return self.shown end
        function frame:IsProtected() return self.template == "SecureActionButtonTemplate" end
        function frame:SetAttribute(name, value)
            Guard("SetAttribute")
            self.attributes = self.attributes or {}
            self.attributes[name] = value
        end
        function frame:GetAttribute(name) return self.attributes and self.attributes[name] end
        function frame:SetPoint(...) self.points[#self.points + 1] = {...} end
        function frame:ClearAllPoints() self.points = {} end
        function frame:GetPoint(index)
            local point = self.points[index or 1]
            if not point then return nil end
            if type(point[2]) == "table" then return point[1], point[2], point[3], point[4], point[5] end
            return point[1], self.parent, point[1], point[2], point[3]
        end
        function frame:SetText(text) self.text = text end
        function frame:GetText() return self.text end
        function frame:SetFont(file, size, flags) self.font = {file, size, flags} end
        function frame:SetEnabled(value) self.enabled = value == true end
        function frame:IsEnabled() return self.enabled end
        function frame:SetNormalTexture(texture) self.normalTexture = texture end
        function frame:SetTexture(texture) self.texture = texture end
        function frame:SetColorTexture(...) self.color = {...} end
        function frame:SetMouseClickEnabled(value) self.mouseClicks = value == true end
        function frame:SetDesaturated(value) self.desaturated = value == true end
        function frame:SetFocus() self.focused = true end
        function frame:ClearFocus() self.focused = false end
        function frame:SetFrameLevel(level) self.level = level end
        function frame:GetFrameLevel()
            if self.level then return self.level end
            return self.parent and self.parent.GetFrameLevel and self.parent:GetFrameLevel() + 1 or 1
        end
        function frame:SetMouseMotionEnabled(value) self.mouseMotion = value == true end
        -- Text cut with "...": a test sets truncated.
        function frame:IsTruncated() return self.truncated == true end
        function frame:CreateFontString(name, layer, template) return newFrame("FontString", nil, self, template) end
        -- A font object's font, as GameFontStyles.xml gives it (the pinned source).
        local TEMPLATE_FONTS = {
            NumberFontNormalSmallGray = {"Fonts\\ARIALN.TTF", 12, "OUTLINE, THICKOUTLINE, MONOCHROME"},
        }
        function frame:GetFont()
            local font = self.font or TEMPLATE_FONTS[self.template]
            if font then return font[1], font[2], font[3] end
        end
        function frame:SetTextColor(...) self.textColor = {...} end
        function frame:SetJustifyH(value) self.justifyH = value end
        -- The mouse within the frame's area (a test sets mouseOver).
        function frame:IsMouseOver() return self.mouseOver == true end
        function frame:CreateTexture() return newFrame("Texture", nil, self) end
        function frame:GetFontString()
            self.label = self.label or newFrame("FontString", nil, self)
            return self.label
        end
        -- A click as the client sends it: nothing on a disabled button.
        function frame:Click()
            if self.enabled and self.scripts.OnClick then self.scripts.OnClick(self, "LeftButton") end
        end
        return setmetatable(frame, {__index = function(_, key)
            if type(key) == "string" and key:match("^%u") then return function() end end
        end})
    end
    env.CreateFrame = function(kind, frameName, parent, template)
        local frame = newFrame(kind, frameName, parent, template)
        if frameName then env[frameName] = frame end
        state.frames[#state.frames + 1] = frame
        return frame
    end
    env.UIParent = newFrame("Frame", "UIParent")
    env.UIParent.width, env.UIParent.height = 1000, 800
    -- Screen position of a frame's center, from its last point.
    function state.absCenter(frame)
        if frame == env.UIParent or frame == nil then return 500, 400 end
        local point = frame.points[#frame.points]
        if not point then return 500, 400 end
        local relative = type(point[2]) == "table" and point[2] or env.UIParent
        local rx, ry = state.absCenter(relative)
        local spot = SPOTS[point[3]] or SPOTS.CENTER
        local width, height = relative.width or 0, relative.height or 0
        local scale = frame:GetEffectiveScale()
        return rx + (spot[1] - 0.5) * width + (point[4] or 0) * scale, ry + (spot[2] - 0.5) * height
            + (point[5] or 0) * scale
    end
    function state.emit(event, ...)
        for _, frame in ipairs(state.frames) do
            if frame.events[event] and frame.scripts.OnEvent then
                frame.scripts.OnEvent(frame, event, ...)
            end
        end
    end

    -- Dyre's Toolkit, its real files: DQT requires it. options.noToolkit
    -- leaves it out; options.oldToolkit offers contract 1 only.
    if not options.noToolkit then
        state.toolkitNS = {InitializeMinimap = function() end}
        for _, path in ipairs(TOOLKIT_FILES) do
            -- options.noProfiles: a toolkit older than 2.10.0, with no profiles.
            -- Toolkit 2.17.0's Core calls Profiles.lua's AddProfileSettings at
            -- login; an older Core did not, so the stub stands in for that.
            if path == "Profiles.lua" and options.noProfiles then
                state.toolkitNS.AddProfileSettings = state.toolkitNS.AddProfileSettings or function() end
                break
            end
            local chunk = assert(loadfile(TOOLKIT_DIR .. path))
            setfenv(chunk, env)
            chunk("DyresToolkit", state.toolkitNS)
        end
        state.toolkit = env.DyresToolkit
        if options.oldToolkit then
            env.DyresToolkit.RequireContract = function(n)
                if n == 1 then return env.DyresToolkit end
            end
        end
        -- options.showWelcome: "absent" (a toolkit older than 2.14.0), or
        -- what ShowWelcome returns.
        if options.showWelcome == "absent" then
            env.DyresToolkit.ShowWelcome = nil
        elseif options.showWelcome ~= nil then
            env.DyresToolkit.ShowWelcome = function() return options.showWelcome end
        end
    end
    local namespace = {}
    for _, file in ipairs(RUNTIME_FILES) do
        local chunk = assert(loadfile(file))
        setfenv(chunk, env)
        chunk(ADDON, namespace)
    end
    state.dqt, state.env = namespace, env
    -- The client runs only 256 bytes of the button's text (DQT.BUTTON_LIMIT, measured).
    -- Tests about which names and in what order, with more names than that holds,
    -- set a wider limit (WIDE): the order logic does not depend on the limit.
    if options.buttonLimit then
        namespace.BUTTON_LIMIT = options.buttonLimit
    end
    if options.maxGroups then
        namespace.MAX_GROUPS = options.maxGroups
    end
    -- Most tests look at an open hit list; options.realDefaults keeps DQT's own
    -- default (the hit list starts folded).
    local saved = options.saved
    if not options.realDefaults and (saved == nil or type(saved) == "table") then
        saved = saved or {}
        if saved.startHitListFolded == nil then saved.startHitListFolded = false end
        -- And at the plain set text: "Keep my target in combat" (on by default) has its
        -- own tests, which turn it on.
        if saved.keepTarget == nil then saved.keepTarget = false end
    end
    env.DyresQuestTargetingDB = saved
    env.DyresToolkitDB = options.toolkitDB
    state.emit("ADDON_LOADED", "DyresToolkit")
    state.emit("ADDON_LOADED", ADDON)
    state.emit("PLAYER_LOGIN")
    -- As in client, the game restores its focus while the world loads.
    state.emit("SUPER_TRACKING_CHANGED")
    state.emit("PLAYER_ENTERING_WORLD")
    state.advance(3)

    function state.slash(text)
        env.SlashCmdList.DYRESQUESTTARGETING(text)
    end
    function state.accept(questID, quest)
        state.quests[questID] = quest
        if not state.focus or state.focus == 0 then
            env.C_SuperTrack.SetSuperTrackedQuestID(questID)
            if state.questieUtils and env.Questie.db.char.TrackerFocus ~= questID then
                state.questieUtils:FocusQuest(questID)
            end
        end
        state.emit("QUEST_ACCEPTED", questID)
    end
    function state.last() return state.messages[#state.messages] end
    function state.said(fragment)
        for _, message in ipairs(state.messages) do
            if message:find(fragment, 1, true) then return true end
        end
        return false
    end
    function state.clear() state.messages = {} end
    return state
end

local function objective(text, kind, finished)
    return {text = text, type = kind or "monster", finished = finished == true, numFulfilled = 0, numRequired = 8}
end

local function lines(body)
    local list = {}
    for line in (body .. "\n"):gmatch("(.-)\n") do list[#list + 1] = line end
    return list
end

local CONDOR_QUEST = {[101] = {title = "The Condor Hunt", objectives = {
    objective("0/8 Dire Condor slain"), objective("Tarantula slain: 2/5")}}}

-- The banner's version is the TOC's, so a release bump never breaks these tests.
local TOC_VERSION = (function()
    local file = assert(io.open("DyresQuestTargeting.toc", "rb"))
    local text = file:read("*a")
    file:close()
    return assert(text:match("## Version:%s*([%w%.%-]+)"), "TOC version")
end)()
local BANNER = "Dyre's Quest Targeting " .. TOC_VERSION

test("logs in with a banner; the target button targets, and no macro is made", function()
    local state = fixture()
    contains(state.messages[1], "DQT: " .. BANNER .. " by Dyre")
    equal(state.said("Ready. Press the target button or its key"), true)
    equal(state.dqt.available, true)
    contains(state.macro(), "nothing to target")
    equal(#state.character + #state.account, 0, "no macro is made")
end)

test("welcome: the banner follows Dyre's Toolkit's switch; problems always show", function()
    for _, options in ipairs({{noToolkit = true}, {showWelcome = "absent"}, {showWelcome = true}}) do
        local state = fixture(options)
        equal(state.said(BANNER .. " by Dyre"), true)
        equal(state.said("Ready."), true)
    end
    local state = fixture({showWelcome = false})
    equal(state.said(BANNER), false)
    equal(state.said("Ready."), false)
    equal(state.dqt.available, true)
    -- The real switch, when the toolkit in use has it (2.14.0 or later).
    state = fixture({toolkitDB = {welcome = false}})
    if state.toolkit.ShowWelcome then
        equal(state.said(BANNER), false)
    end
    state = fixture({oldToolkit = true, showWelcome = false})
    equal(state.said(BANNER), false)
    equal(state.said("install or update it from CurseForge"), true)
end)

test("kill objectives become /targetexact lines, the first objective last", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local body = lines(state.macro())
    equal(body[1], "/cleartarget")
    equal(body[2], "/targetexact Tarantula")
    equal(body[3], "/targetexact Dire Condor")
    equal(body[4], "/tm [harm,nodead] !8; [exists,noharm,nodead] !4",
        "the NPC clause needs a target: with none, noharm is true")
    equal(body[5], "/targetlasttarget [dead]",
        "last: a corpse brings the old target back, after the marker, so it is not marked")
    equal(body[6], nil, "no opener by default")
end)

test("finished objectives and other objective kinds are left out", function()
    local state = fixture({focus = 7, quests = {[7] = {title = "Mixed", objectives = {
        objective("Dire Condor slain: 8/8", "monster", true), objective("Tarantula Silk: 0/6", "item"),
        objective("Shredder Parts: 0/1", "object"), objective("Kobold slain: 0/4")}}}})
    local body = state.macro()
    lacks(body, "Dire Condor")
    lacks(body, "Silk")
    lacks(body, "Shredder")
    contains(body, "/targetexact Kobold\n")
end)

test("the focused quest changing rebuilds the macro after one short wait", function()
    local quests = {[1] = {title = "One", objectives = {objective("Boar slain: 0/5")}},
        [2] = {title = "Two", objectives = {objective("Wolf slain: 0/5")}}}
    local state = fixture({quests = quests, focus = 1})
    contains(state.macro(), "/targetexact Boar")
    state.focus = 2
    state.emit("SUPER_TRACKING_CHANGED")
    state.emit("QUEST_LOG_UPDATE")
    contains(state.macro(), "Boar", "nothing changes before the wait")
    state.advance()
    contains(state.macro(), "/targetexact Wolf")
    lacks(state.macro(), "Boar")
    local writes = state.writes
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(state.writes, writes, "an unchanged body is not written again")
end)

local TWO_QUESTS = {[1] = {title = "Boars", objectives = {objective("Boar slain: 0/5")}},
    [2] = {title = "Wolves", objectives = {objective("Wolf slain: 0/5"), objective("Bear slain: 0/2")}}}

test("Questie's tracker focus counts, and wins at login", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {focus = 2}})
    contains(state.macro(), "/targetexact Wolf")
    lacks(state.macro(), "Boar")
    state.slash("list")
    equal(state.said("Focused quest: Wolves (Questie's focus)"), true)
    local gameOnly = fixture({quests = TWO_QUESTS, focus = 1, questie = {}})
    contains(gameOnly.macro(), "/targetexact Boar", "with no Questie focus, the game's")
end)

local THREE_QUESTS = {[1] = TWO_QUESTS[1], [2] = TWO_QUESTS[2],
    [3] = {title = "Kobolds", objectives = {objective("Kobold slain: 0/5")}}}

test("the most recent focus wins, game or Questie", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {focus = 2}})
    contains(state.macro(), "/targetexact Wolf", "Questie's at login")
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "/targetexact Wolf", "the event without a new quest (a map pin) changes nothing")
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "focusing another quest in the game wins")
    state.questieUtils:FocusQuest(2)
    state.advance()
    contains(state.macro(), "/targetexact Wolf", "focusing in Questie's tracker wins")
    state.questieUtils:UnFocus()
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "Questie unfocused: the game's focus again")
end)


test("the game restoring its focus on a loading screen does not beat Questie's", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {focus = 2}})
    state.emit("PLAYER_LEAVING_WORLD")
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.emit("PLAYER_ENTERING_WORLD")
    state.advance(3)
    contains(state.macro(), "/targetexact Wolf")
    state.focus = 1
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "/targetexact Boar", "after loading, a new game focus wins again")
end)

test("a new focused quest is announced with what the macro now looks for first", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {}})
    equal(state.said("Focused quest changed"), false, "not at login")
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.last(), "DQT: Focused quest changed via Quest Focus (Kobolds), targeting updated to Kobold.")
    state.questieUtils:FocusQuest(2)
    state.advance()
    equal(state.last(), "DQT: Focused quest changed via Questie (Wolves), targeting updated to Wolf.")
    state.clear()
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(#state.messages, 0, "progress on the same quest is not announced")
    state.combat = true
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    equal(state.last(), "DQT: Focused quest changed via Questie (Wolves), targeting updated to Bear after combat.")
    state.combat = false
    state.questieUtils:UnFocus()
    state.focus = nil
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.last(), "DQT: No focused quest; targeting nothing.")
end)

test("the announcement names the quest's own first mob, and the hit list apart", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {}})
    state.slash("add Skeletal Mage")
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.last(), "DQT: Focused quest changed via Quest Focus (Kobolds), targeting updated to Kobold. "
        .. "Your hit list comes first: Skeletal Mage.")
    state.focus = nil
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.last(), "DQT: No focused quest; targeting updated to Skeletal Mage.")
end)

test("a finished objective's names leave the macro, with a word in chat", function()
    local quest = {title = "Assessing the Threat", objectives = {objective("9/10 Redridge Mongrel slain"),
        objective("0/6 Redridge Poacher slain")}}
    local state = fixture({quests = {[246] = quest}, focus = 246})
    contains(state.macro(), "/targetexact Redridge Mongrel")
    state.combat = true
    quest.objectives[1] = objective("10/10 Redridge Mongrel slain", "monster", true)
    state.emit("QUEST_WATCH_UPDATE", 246)
    state.advance()
    equal(state.last(), "DQT: Redridge Mongrel removed: Quest Assessing the Threat objective completed. "
        .. "Use /dqt add if you want to keep targeting them. The target button updates after combat.")
    contains(state.macro(), "Redridge Mongrel", "nothing is written in combat")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    lacks(state.macro(), "Redridge Mongrel")
    contains(state.macro(), "/targetexact Redridge Poacher")
    state.clear()
    state.advance()
    equal(#state.messages, 0, "said once")
    quest.objectives[2] = objective("6/6 Redridge Poacher slain", "monster", true)
    state.emit("UNIT_QUEST_LOG_CHANGED", "player")
    state.advance()
    equal(state.last(), "DQT: Redridge Poacher removed: Quest Assessing the Threat objective completed. "
        .. "Use /dqt add if you want to keep targeting them.")
    contains(state.macro(), "nothing to target")
end)

test("Say targeting changes in chat off hides only those lines", function()
    local quest = {title = "Assessing the Threat", objectives = {objective("9/10 Redridge Mongrel slain"),
        objective("0/6 Redridge Poacher slain")}}
    local quests = {[246] = quest}
    for id, other in pairs(THREE_QUESTS) do quests[id] = other end
    local state = fixture({quests = quests, focus = 246})
    equal(state.settings.DQT_CHAT_UPDATES.default, true)
    equal(state.env.DyresQuestTargetingDB.chatUpdates, true, "on by default")
    state.settings.DQT_CHAT_UPDATES:SetValue(false)
    state.clear()
    quest.objectives[1] = objective("10/10 Redridge Mongrel slain", "monster", true)
    state.emit("QUEST_WATCH_UPDATE", 246)
    state.advance()
    lacks(state.macro(), "Redridge Mongrel")
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "/targetexact Kobold")
    state.focus = nil
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(#state.messages, 0, "no removed, focus, or no-focus line")
    state.slash("add Skeletal Mage")
    equal(state.said("Skeletal Mage"), true, "a reply to your own command still shows")
    state.slash("add a;b")
    equal(#state.messages >= 2, true, "a refused name still says why")
    state.settings.DQT_CHAT_UPDATES:SetValue(true)
    state.clear()
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.said("Focused quest changed via Quest Focus (Kobolds)"), true, "on again")
    local repaired = fixture({saved = {chatUpdates = "no"}})
    equal(repaired.env.DyresQuestTargetingDB.chatUpdates, true, "repaired on load")
end)

test("debug names the client's language and QuestieDB's", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, db = {quests = {}, npcs = {}, items = {}}})
    state.slash("debug")
    equal(state.said("debug client locale=unknown QuestieDB names=no translation layer (English names)"), true)
    state.env.GetLocale = function() return "frFR" end
    state.env.LibQuestieDB.l10n = {currentLocale = "frFR", IsAvailable = function() return true end}
    state.clear()
    state.slash("debug")
    equal(state.said("debug client locale=frFR QuestieDB names=frFR"), true)
    state.env.LibQuestieDB.l10n = {currentLocale = "enUS", IsAvailable = function() return false end}
    state.clear()
    state.slash("debug")
    equal(state.said("QuestieDB names=enUS (no translations loaded: English names)"), true)
    local none = fixture({quests = CONDOR_QUEST, focus = 101})
    none.env.GetLocale = function() return "frFR" end
    none.slash("debug")
    equal(none.said("debug client locale=frFR QuestieDB names=none"), true)
end)

test("turning off Follow Questie's tracker focus leaves only the game's", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {focus = 2}})
    contains(state.macro(), "/targetexact Wolf")
    state.settings.DQT_QUESTIE_FOCUS:SetValue(false)
    contains(state.macro(), "/targetexact Boar")
    state.questieUtils:FocusQuest(2)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "Questie's focus is ignored while off")
    state.settings.DQT_QUESTIE_FOCUS:SetValue(true)
    contains(state.macro(), "/targetexact Wolf")
end)

test("syncing the two focuses is off by default", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {}})
    state.questieUtils:FocusQuest(2)
    state.advance()
    equal(state.focus, 1, "the game's focus stays")
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.env.Questie.db.char.TrackerFocus, 2, "Questie's focus stays")
end)

test("with sync on, a Questie focus sets the game's, and the game's sets Questie's", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {}, saved = {syncFocus = true}})
    state.questieUtils:FocusQuest(2)
    state.advance()
    equal(state.focus, 2, "the game focuses Questie's quest")
    contains(state.macro(), "/targetexact Wolf")
    equal(state.notes, 0)
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.env.Questie.db.char.TrackerFocus, 3, "Questie focuses the game's quest")
    equal(state.notes, 1, "Questie's map icons follow, as its menu does")
    contains(state.macro(), "/targetexact Kobold")
    state.advance(5)
    equal(state.focus, 3, "no back and forth")
    equal(state.env.Questie.db.char.TrackerFocus, 3)
end)

test("with sync on, a Questie objective focus gives the game its quest and stays an objective focus", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {}, saved = {syncFocus = true}})
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    equal(state.focus, 2)
    equal(state.env.Questie.db.char.TrackerFocus, "2 2")
    contains(state.macro(), "/targetexact Bear")
    lacks(state.macro(), "Wolf")
end)

test("with sync on, unfocusing in Questie clears the game's focus on the same quest", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {}, saved = {syncFocus = true}})
    state.questieUtils:FocusQuest(2)
    state.advance()
    state.questieUtils:UnFocus()
    state.advance()
    equal(state.focus, 0, "cleared, as Blizzard clears it")
    state.advance()
    contains(state.macro(), "nothing to target", "the next rebuild follows")
end)

test("sync does nothing while Follow Questie's tracker focus is off, or without Questie", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {focus = 2},
        saved = {syncFocus = true, questieFocus = false}})
    state.questieUtils:FocusQuest(2)
    state.advance()
    equal(state.focus, 1)
    local bare = fixture({quests = THREE_QUESTS, focus = 1, saved = {syncFocus = true}})
    bare.focus = 3
    bare.emit("SUPER_TRACKING_CHANGED")
    bare.advance()
    contains(bare.macro(), "/targetexact Kobold")
    equal(bare.focusSets, nil, "the game's focus is left alone")
end)

test("every integration setting sits under the Integrations heading; none says experimental", function()
    local state = fixture()
    local list = state.registered.initializers
    local heading
    for index, object in ipairs(list) do
        if object.header == "Integrations" then heading = index end
    end
    local INTEGRATIONS = {"DQT_QUESTIE_FOCUS", "DQT_ZYGOR_FOCUS", "DQT_RXP_FOCUS", "DQT_OXP_FOCUS", "DQT_QTR_FOCUS",
        "DQT_PST_FOCUS", "DQT_ACTIVE_GUIDE",
        "DQT_SYNC_FOCUS", "DQT_TOMTOM"}
    for offset, variable in ipairs(INTEGRATIONS) do
        equal(list[heading + offset].setting.variable, variable)
    end
    for index = 1, heading - 1 do
        local variable = list[index].setting and list[index].setting.variable
        equal(variable == "DQT_QUESTIE_FOCUS" or variable == "DQT_ZYGOR_FOCUS" or variable == "DQT_RXP_FOCUS"
            or variable == "DQT_OXP_FOCUS" or variable == "DQT_QTR_FOCUS", false,
            "the main section keeps only the macro's own settings")
    end
    for _, object in ipairs(list) do
        local text = tostring(object.header) .. " " .. tostring(object.setting and object.setting.name)
            .. " " .. tostring(object.tooltip)
        if not (object.setting and object.setting.variable == "DQT_PST_FOCUS") then
            lacks(text, "xperimental", "author, 2026-11-28: \"we've proven these work well\"")
        end
        lacks(text, "caution")
    end
    equal(list[heading + 6].setting.name, "Follow Polestar's current step (Experimental)",
        "Dyre, 2026-11-30: \"Mark that one experimental\"")
    equal(list[heading + 2].setting.name, "Follow Zygor's current step")
    equal(list[heading + 3].setting.name, "Follow RestedXP's current step")
    local bare = fixture({noSectionHeaders = true})
    equal(bare.settings.DQT_SYNC_FOCUS.name, "Keep Questie's and the game's focus in sync",
        "without headings, the settings are still there, with the same names")
    equal(bare.settings.DQT_ZYGOR_FOCUS.name, "Follow Zygor's current step")
    equal(bare.settings.DQT_TOMTOM.name, "Point TomTom at the focused quest")
end)

-- The settings row for a variable.
local function settingRow(state, variable)
    for _, object in ipairs(state.registered.initializers) do
        if object.setting and object.setting.variable == variable then return object end
    end
end

test("Questie and TomTom settings are greyed out without their AddOns; saved values stay", function()
    local QUESTIE_ROWS = {"DQT_QUESTIE_FOCUS", "DQT_SYNC_FOCUS", "DQT_TOMTOM"}
    local saved = {questieFocus = true, syncFocus = true, tomtom = true}
    local none = fixture({quests = TWO_QUESTS, focus = 1, saved = saved})
    for _, variable in ipairs(QUESTIE_ROWS) do
        equal(settingRow(none, variable):Enabled(), false, variable .. ": greyed out without Questie")
    end
    contains(settingRow(none, "DQT_QUESTIE_FOCUS").tooltip, "Needs Questie: greyed out until it is installed")
    contains(settingRow(none, "DQT_SYNC_FOCUS").tooltip, "Needs Questie:")
    contains(settingRow(none, "DQT_TOMTOM").tooltip, "Needs TomTom, with Questie, Zygor, RestedXP, OpenXP, or QuestTrail:")
    equal(settingRow(none, "DQT_MARK"):Enabled(), true, "other settings stay on")
    local db = none.env.DyresQuestTargetingDB
    equal(db.syncFocus and db.tomtom and db.questieFocus, true, "the saved values stay as they were")
    local questie = fixture({quests = TWO_QUESTS, focus = 1, questie = {}})
    equal(settingRow(questie, "DQT_QUESTIE_FOCUS"):Enabled(), true, "Questie: on")
    equal(settingRow(questie, "DQT_SYNC_FOCUS"):Enabled(), true)
    equal(settingRow(questie, "DQT_TOMTOM"):Enabled(), false, "Questie without TomTom: TomTom greyed out")
    local both = fixture({quests = TWO_QUESTS, focus = 1, questie = {}, tomtom = true})
    for _, variable in ipairs(QUESTIE_ROWS) do
        equal(settingRow(both, variable):Enabled(), true, variable .. ": on with both")
    end
    -- Asked each time the row is drawn: an AddOn that loads later counts.
    none.env.QuestieLoader = {ImportModule = function() return {} end}
    none.env.TomTom = {}
    equal(settingRow(none, "DQT_TOMTOM"):Enabled(), true, "loaded after the page was built")
    local guide = fixture({quests = TWO_QUESTS, focus = 1, tomtom = true, rxp = {steps = {}}})
    equal(settingRow(guide, "DQT_TOMTOM"):Enabled(), true, "TomTom and a guide, no Questie")
    equal(settingRow(guide, "DQT_SYNC_FOCUS"):Enabled(), false, "the sync still needs Questie")
    local guideOnly = fixture({quests = TWO_QUESTS, focus = 1, rxp = {steps = {}}})
    equal(settingRow(guideOnly, "DQT_TOMTOM"):Enabled(), false, "a guide, no TomTom")
end)

test("classic: without the game's focus, DQT follows Questie's; the focus settings are greyed", function()
    local state = fixture({classic = true, quests = TWO_QUESTS, questie = {focus = 2},
        saved = {questieFocus = false, syncFocus = true}})
    equal(state.dqt.available, true, "Questie's focus is enough to start")
    contains(state.macro(), "/targetexact Wolf", "follows Questie's focus, also with its switch saved off")
    equal(state.said("lacks"), false)
    state.questieUtils:FocusQuest(1)
    state.advance()
    contains(state.macro(), "/targetexact Boar")
    lacks(state.macro(), "Wolf")
    local follow, sync = settingRow(state, "DQT_QUESTIE_FOCUS"), settingRow(state, "DQT_SYNC_FOCUS")
    equal(follow:Enabled(), false, "greyed: it cannot be turned off")
    equal(follow.setting:GetValue(), true, "shown on")
    contains(follow.tooltip, "no quest focus of its own, so DQT always follows Questie's")
    equal(sync:Enabled(), false, "nothing to sync")
    contains(sync.tooltip, "nothing to sync")
    equal(state.focusSets, nil, "the sync never touches a game focus")
    for _, frame in ipairs(state.frames) do
        equal(frame.events.SUPER_TRACKING_CHANGED, nil, "an event this client does not know is not registered")
    end
    state.slash("debug")
    equal(state.said("game focus=none on this client"), true)
end)

test("classic: titles and completion come from the older quest log", function()
    local quests = {[101] = {title = "Silk", complete = true, objectives = {objective("Dire Condor slain: 8/8",
        "monster", true)}}}
    local db = {quests = {[101] = {finishedBy = {{30}}}}, npcs = {[30] = "Guard Parker"}, items = {}}
    local state = fixture({classic = true, db = db, quests = quests, questie = {focus = 101}})
    contains(state.macro(), "/targetexact Guard Parker", "complete: the turn-in NPC, from QuestieDB")
    state.slash("list")
    equal(state.said("Focused quest: Silk (Questie's focus) (ready to turn in)"), true)
end)

test("classic: without any quest focus, DQT keeps the hit list on the button; quest targeting is off", function()
    local state = fixture({classic = true, quests = TWO_QUESTS})
    equal(state.dqt.available, true, "not disabled: the hit list still works")
    equal(state.said("Ready."), true)
    equal(state.said("This client has no quest focus of its own, and Questie is not loaded, so quest targeting is "
        .. "off; the target button targets your hit list. Install Questie from CurseForge to target your "
        .. "quests."), true)
    contains(state.macro(), "nothing to target", "no quest names")
    state.target = "Goretusk"
    state.slash("add")
    contains(state.macro(), "/tar Goretusk", "the hit list goes on the button")
    equal(state.dqt.box.shown, true, "the box shows the hit list")
    local header
    for _, child in ipairs(state.dqt.box.children) do
        if child.kind == "Button" and child.rate and child.full then header = header or child end
    end
    equal(header.full, "No quest focus: install Questie")
    state.clear()
    state.slash("list")
    equal(state.said("No quest focus on this client without Questie: the target button uses your hit list."),
        true)
end)

test("classic: a fresh character with no focus and no hit list gets no macro; the button targets nothing yet", function()
    for _, options in ipairs({{classic = true, questie = {}}, {classic = true}}) do
        options.quests, options.realDefaults = TWO_QUESTS, true
        local state = fixture(options)
        equal(#state.character + #state.account, 0, "no macro is made")
        equal(state.buttonText(), "// Dyre's Quest Targeting: nothing to target. /dqt add <name> adds one.")
        equal(state.env.DyresQuestTargetingButton.icon.texture, 132177, "Hunter Marksman")
    end
end)

test("forever: the game's focus and Questie's together, unchanged", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {}})
    equal(state.dqt.available, true)
    equal(settingRow(state, "DQT_QUESTIE_FOCUS"):Enabled(), true)
    equal(settingRow(state, "DQT_SYNC_FOCUS"):Enabled(), true)
    contains(settingRow(state, "DQT_QUESTIE_FOCUS").tooltip, "Needs Questie:")
    local registered = false
    for _, frame in ipairs(state.frames) do
        registered = registered or frame.events.SUPER_TRACKING_CHANGED == true
    end
    equal(registered, true)
end)

local SPAWNS = {[2] = {[2] = {spawn = {40, 60}, zone = 12, name = "Bear"}}}

test("TomTom is off by default, and not pointed at login", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {}, tomtom = true})
    state.focus = 2
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(#state.waypoints, 0, "off")
    local on = fixture({quests = TWO_QUESTS, focus = 1, questie = {}, tomtom = true, saved = {tomtom = true}})
    equal(#on.waypoints, 0, "a waypoint of your own stays at login")
end)

test("TomTom points at the focused quest, its objective, and again as objectives finish", function()
    local quests = {[1] = TWO_QUESTS[1], [2] = {title = "Wolves", objectives = {
        objective("Wolf slain: 0/5"), objective("Bear slain: 0/2")}}}
    local state = fixture({quests = quests, focus = 1, questie = {spawns = SPAWNS}, tomtom = true})
    state.settings.DQT_TOMTOM:SetValue(true)
    equal(state.waypoints[1], "quest 1", "turning it on points now")
    state.focus = 2
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.waypoints[2], "quest 2")
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(#state.waypoints, 2, "no change, no new waypoint")
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    equal(state.waypoints[3], "Bear 12 40,60", "an objective focus points at that objective")
    quests[2].objectives[2] = objective("Bear slain: 2/2", "monster", true)
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(state.waypoints[4], "quest 2", "its objective done: the quest's nearest objective")
    quests[2].complete = true
    quests[2].objectives[1] = objective("Wolf slain: 5/5", "monster", true)
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(state.waypoints[5], "quest 2", "complete: Questie points at the turn-in")
end)

test("TomTom is left alone without TomTom or Questie", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {}, saved = {tomtom = true}})
    state.focus = 2
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(#state.waypoints, 0, "no TomTom")
    local bare = fixture({quests = TWO_QUESTS, focus = 1, tomtom = true, saved = {tomtom = true}})
    bare.settings.DQT_TOMTOM:SetValue(true)
    bare.focus = 2
    bare.emit("SUPER_TRACKING_CHANGED")
    bare.advance()
    contains(bare.macro(), "/targetexact Wolf", "no Questie: the macro still works")
end)

test("Questie's objective focus targets that objective only", function()
    local state = fixture({quests = TWO_QUESTS, questie = {}})
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    contains(state.macro(), "/targetexact Bear")
    lacks(state.macro(), "Wolf")
    state.slash("list")
    equal(state.said("Focused quest: Wolves (Questie's focus, objective 2)"), true)
end)

test("a Questie focus on a quest not in the log, or odd saved data, is ignored", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, questie = {focus = 999}})
    contains(state.macro(), "/targetexact Boar")
    local odd = fixture({quests = TWO_QUESTS, focus = 1, questie = {focus = "two"}})
    contains(odd.macro(), "/targetexact Boar")
end)

test("no focused quest, an unknown quest, or a secret ID target nothing", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 999})
    contains(state.macro(), "nothing to target")
    state.focus = secret()
    state.secrets[state.focus] = true
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "nothing to target")
end)

local DB = {
    quests = {
        [101] = {objectives = {{{1, nil, 8}}, nil, {{50, nil, 6}}}, finishedBy = {{30}}},
        [102] = {objectives = {nil, nil, nil, nil, {{{11, 12, 13, 14}, 11, "Bloodfeather Harpy", 6}}}},
    },
    npcs = {[1] = "Dire Condor", [11] = "Bloodfeather Harpy", [12] = "Bloodfeather Sorceress",
        [13] = "Bloodfeather Wind Witch", [14] = "Bloodfeather Matriarch", [20] = "Tarantula",
        [21] = "Giant Tarantula", [22] = "Cave Tarantula", [23] = "Venomous Tarantula", [30] = "Guard Parker"},
    items = {[50] = {name = "Tarantula Silk", drops = {20, 21, 22, 23}}},
}

test("with QuestieDB, item objectives target the mobs that drop the item", function()
    local state = fixture({db = DB, focus = 101, buttonLimit = WIDE, quests = {[101] = {title = "Silk", objectives = {
        objective("Dire Condor slain: 0/8"), objective("Tarantula Silk: 0/6", "item")}}}})
    local body = state.macro()
    contains(body, "/cleartarget\n/targetexact Dire Condor\n/targetexact Venomous Tarantula\n"
        .. "/targetexact Cave Tarantula\n/targetexact Giant Tarantula\n/targetexact Tarantula\n",
        "smart order (the default): droppers before kills; without drop rates, QuestieDB's order, its first dropper last")
    state.clear()
    state.slash("list")
    equal(state.said("Dire Condor (kill objective"), true)
    equal(state.said("Tarantula (drops a quest item: Tarantula Silk)"), true)
    state.slash("debug")
    equal(state.said("dropped by Tarantula, Giant Tarantula, Cave Tarantula, Venomous Tarantula "
        .. "(4; the button uses the best 6)"), true, "debug lists every dropper")
end)

test("the client's own NPC names come first; a French objective matches; misses are asked again", function()
    local names = {[1] = "Condor redoutable", [21] = "Tarentule géante"}
    local state = fixture({db = DB, focus = 101, buttonLimit = WIDE, clientNames = names, quests = {[101] = {
        title = "Soie", objectives = {objective("Condor redoutable tué : 0/8"), objective("Tarantula Silk: 0/6", "item")}}}})
    local body = state.macro()
    contains(body, "/targetexact Condor redoutable\n", "the client's name, matched to the French objective")
    contains(body, "/targetexact Tarentule géante\n", "a dropper the client knows")
    contains(body, "/targetexact Cave Tarantula\n", "a dropper the client does not know keeps QuestieDB's name")
    lacks(body, "Dire Condor")
    lacks(body, "Giant Tarantula")
    local condor, cave = state.tooltipReads[1], state.tooltipReads[22]
    state.slash("reset")
    state.advance()
    equal(state.tooltipReads[1], condor, "a found name is kept for the session")
    equal(state.tooltipReads[22] > cave, true, "a miss is asked again later")
    names[22] = "Tarentule des cavernes"
    state.slash("reset")
    state.advance()
    contains(state.macro(), "/targetexact Tarentule des cavernes\n", "once the client knows it")
end)

test("without the tooltip API, or with an empty or secret tooltip, QuestieDB's names stay", function()
    local state = fixture({db = DB, focus = 101, buttonLimit = WIDE, quests = {[101] = {title = "Silk",
        objectives = {objective("Dire Condor slain: 0/8")}}}})
    contains(state.macro(), "/targetexact Dire Condor\n")
    local secret = fixture({db = DB, focus = 101, buttonLimit = WIDE, clientNames = {}, quests = {[101] = {
        title = "Silk", objectives = {objective("Dire Condor slain: 0/8")}}}})
    contains(secret.macro(), "/targetexact Dire Condor\n", "an empty tooltip")
end)

local SILK = {[101] = {title = "Silk", objectives = {objective("Tarantula Silk: 0/6", "item")}}}

test("with Questie's drop rates, the best droppers come first, and /dqt shows the rates", function()
    local state = fixture({db = DB, focus = 101, quests = SILK,
        questie = {rates = {[50] = {[20] = 4, [21] = 30.3, [22] = -12, [23] = 18}}}})
    contains(state.macro(), "/cleartarget\n/targetexact Tarantula\n/targetexact Cave Tarantula\n"
        .. "/targetexact Venomous Tarantula\n/targetexact Giant Tarantula\n", "the best rate last, so it wins")
    state.clear()
    state.slash("list")
    equal(state.said("Giant Tarantula (drops a quest item: Tarantula Silk, 30.3% drop rate)"), true)
    state.slash("debug")
    equal(state.said("dropped by Giant Tarantula 30.3%, Venomous Tarantula 18.0%, Cave Tarantula 12.0%, "
        .. "Tarantula 4.0%"), true, "debug lists droppers best first")
end)

test("droppers past six are left out, worst first, and UNUSED placeholders never count", function()
    local db = {quests = {[101] = {objectives = {nil, nil, {{60, nil, 6}}}}},
        npcs = {[1] = "Ghoul A", [2] = "Ghoul B", [3] = "Ghoul C", [4] = "Ghoul D", [5] = "Ghoul E",
            [6] = "Ghoul F", [7] = "Ghoul G", [8] = "Shambling Skeleton UNUSED"},
        items = {[60] = {name = "Ghoul Fang", drops = {8, 1, 2, 3, 4, 5, 6, 7}}}}
    local state = fixture({db = db, focus = 101, buttonLimit = WIDE, quests = {[101] = {title = "Fangs", objectives = {
        objective("0/10 Ghoul Fang", "item")}}},
        questie = {rates = {[60] = {[1] = 1, [2] = 2, [3] = 3, [4] = 4, [5] = 5, [6] = 6, [7] = 7, [8] = 99}}}})
    local body = state.macro()
    lacks(body, "UNUSED")
    lacks(body, "Ghoul A", "the seventh best is left out")
    contains(body, "/targetexact Ghoul B\n/targetexact Ghoul C\n/targetexact Ghoul D\n/targetexact Ghoul E\n"
        .. "/targetexact Ghoul F\n/targetexact Ghoul G\n")
end)

test("TomTom points at the nearest spawn of a mob the macro lists", function()
    local state = fixture({db = DB, focus = 101, quests = SILK, tomtom = true, saved = {tomtom = true},
        questie = {rates = {[50] = {[20] = 4, [21] = 30, [22] = 12, [23] = 18}},
            npcs = {[20] = {name = "Tarantula", at = {10, 10}, zone = 40, far = 50},
                [22] = {name = "Cave Tarantula", at = {20, 30}, zone = 40, far = 5},
                [21] = {name = "Giant Tarantula", at = {70, 80}, zone = 40, far = 90}}}})
    state.settings.DQT_TOMTOM:SetValue(true)
    equal(state.waypoints[#state.waypoints], "Cave Tarantula 40 20,30", "the nearest of the macro's mobs")
    SILK[101].complete = true
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(state.waypoints[#state.waypoints], "quest 101", "complete: Questie points at the turn-in")
    SILK[101].complete = nil
end)

test("with QuestieDB, a shared kill objective targets each of its mobs", function()
    local state = fixture({db = DB, focus = 102, quests = {[102] = {title = "Harpies", objectives = {
        objective("Bloodfeather Harpy slain: 0/6")}}}})
    local body = state.macro()
    contains(body, "/targetexact Bloodfeather Harpy\n/targetexact Bloodfeather Sorceress\n"
        .. "/targetexact Bloodfeather Wind Witch\n")
    lacks(body, "Matriarch")
end)

test("a quest ready to turn in targets its turn-in NPC, with QuestieDB only", function()
    local quests = {[101] = {title = "Silk", complete = true, objectives = {objective("Dire Condor slain: 8/8",
        "monster", true)}}}
    local state = fixture({db = DB, focus = 101, quests = quests})
    contains(state.macro(), "/cleartarget\n/targetexact Guard Parker\n")
    local bare = fixture({focus = 101, quests = quests})
    contains(bare.macro(), "nothing to target")
    bare.slash("list")
    equal(bare.said("QuestieDB is not loaded"), true)
end)

test("an older QuestieDB contract is not used", function()
    local state = fixture({db = DB, dbContract = 3, focus = 101, quests = {[101] = {title = "Silk",
        objectives = {objective("Tarantula Silk: 0/6", "item")}}}})
    contains(state.macro(), "nothing to target")
    state.clear()
    state.slash("debug")
    equal(state.said("does not support contract 4"), true)
end)

test("when the target button is full, the least important names are left out", function()
    local list = {}
    for index = 1, 30 do
        list[index] = objective("Very Long Named Creature Number " .. index .. " slain: 0/1")
    end
    local state = fixture({focus = 5, quests = {[5] = {title = "Many", objectives = list}}})
    equal(#state.buttonText() <= state.dqt.BUTTON_LIMIT, true)
    local body = state.macro()
    contains(body, "Number 1\n", "the first objective is kept")
    lacks(body, "Number 30", "the last objective is left out")
    contains(body, "/targetlasttarget [dead]")
    state.clear()
    state.slash("list")
    equal(state.said("Not targeted (no room):"), true)
    equal(state.said("  Very Long Named Creature Number 30"), true)
end)

test("in combat the macro waits, then is written when combat ends", function()
    local state = fixture({quests = CONDOR_QUEST})
    state.combat = true
    state.focus = 101
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "nothing to target", "nothing is written in combat")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    contains(state.macro(), "/targetexact Dire Condor")
end)

test("/dqt add uses a similar-name /tar line, add_exact /targetexact, both after quest names", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.slash("add Goretusk")
    equal(state.last(), "DQT: Added Goretusk to your hit list (any name containing it).")
    state.slash("ADD_EXACT  Great Goretusk ")
    equal(state.last(), "DQT: Added Great Goretusk to your hit list (exact name).")
    local body = lines(state.macro())
    equal(body[4], "/tar Goretusk")
    equal(body[5], "/targetexact Great Goretusk")
    equal(body[6], "/tm [harm,nodead] !8; [exists,noharm,nodead] !4")
    equal(body[7], "/targetlasttarget [dead]")
    state.slash("add_exact goretusk")
    contains(state.macro(), "/targetexact Great Goretusk\n/targetexact goretusk\n", "adding again switches kind")
    lacks(state.macro(), "/tar Goretusk")
end)

test("added names are saved per character and repaired on load", function()
    local saved = {enabled = "yes", mark = 0, opener = "Bad; Spell", mobMarker = 12, npcMarker = 2.5, added = {
        {name = "  Wolf  "}, {name = "wolf", exact = true}, {name = "Bad;Name"}, "junk", {name = ""},
        {name = "Boar", exact = true}}}
    local state = fixture({saved = saved})
    local db = state.env.DyresQuestTargetingDB
    equal(db.enabled, true)
    equal(db.mark, true)
    equal(db.opener, "")
    equal(db.mobMarker, 8)
    equal(db.npcMarker, 4)
    equal(#db.added, 2)
    equal(db.added[1].name, "Wolf")
    equal(db.added[1].exact, false)
    equal(db.added[2].name, "Boar")
    contains(state.macro(), "/tar Wolf\n/targetexact Boar\n")
    equal(fixture({saved = "junk"}).env.DyresQuestTargetingDB.enabled, true)
end)

test("/dqt add with no name adds your target, or says to target something", function()
    local state = fixture()
    state.slash("add")
    equal(state.last(), "DQT: Target a mob or type a name.")
    state.target = "Mangy Wolf"
    state.slash("add_exact   ")
    contains(state.macro(), "/targetexact Mangy Wolf\n")
    state.target = secret()
    state.secrets[state.target] = true
    state.slash("add")
    contains(state.last(), "cannot be read right now")
end)

-- Bindings.xml's bindings, as {name, header, body}; the game runs each body as Lua.
local function bindings()
    local text = assert(io.open("Bindings.xml", "rb")):read("*a")
    local found = {}
    -- A tag with a body (Lua to run), then the self-closing ones (CLICK bindings).
    for attributes, body in text:gmatch("<Binding%s+([^/>]-)>(.-)</Binding>") do
        found[#found + 1] = {name = attributes:match('name="([^"]+)"'),
            header = attributes:match('header="([^"]+)"'), category = attributes:match('category="([^"]+)"'),
            body = body}
    end
    for attributes in text:gmatch("<Binding%s+([^>]-)/>") do
        found[#found + 1] = {name = attributes:match('name="([^"]+)"'), header = attributes:match('header="([^"]+)"'),
            category = attributes:match('category="([^"]+)"'), runOnUp = attributes:match('runOnUp="([^"]+)"')}
    end
    return found
end

test("key bindings: add, add exact, remove, clear, and re-sync, through /dqt; each is named", function()
    local found = bindings()
    equal(#found, 6)
    equal(found[1].header, "DYRESQUESTTARGETING", "one header, on the first")
    local click = table.remove(found)
    equal(click.name, "CLICK DyresQuestTargetingButton:LeftButton", "the target button's key")
    equal(click.runOnUp, "true", "pressed on the release, as the button acts")
    equal(click.category, "Dyre's AddOns")
    equal(click.header, nil)
    for _, binding in ipairs(found) do
        -- The category names the Key Bindings section (Keybindings.lua GetBindingCategoryName:
        -- a global's text, else the string itself); a header only makes a blank gap.
        equal(binding.category, "Dyre's AddOns", binding.name .. " is in the family's own section")
    end
    local state = fixture()
    equal(state.env.BINDING_HEADER_DYRESQUESTTARGETING, "Dyre's Quest Targeting")
    equal(state.env["BINDING_NAME_" .. click.name], "Press the target button")
    local run = {}
    for _, binding in ipairs(found) do
        equal(type(state.env["BINDING_NAME_" .. binding.name]), "string", binding.name .. " has a name to show")
        local chunk = assert(loadstring(binding.body))
        setfenv(chunk, state.env)
        run[binding.name] = chunk
    end
    run.DQT_ADD_TARGET()
    equal(state.last(), "DQT: Target a mob or type a name.", "no target: as /dqt add")
    state.target = "Mangy Wolf"
    run.DQT_ADD_TARGET()
    contains(state.macro(), "/tar Mangy Wolf\n")
    state.target = "Boar"
    run.DQT_ADD_TARGET_EXACT()
    contains(state.macro(), "/targetexact Boar\n")
    run.DQT_REMOVE_TARGET()
    lacks(state.macro(), "Boar")
    contains(state.macro(), "/tar Mangy Wolf\n", "only the target goes")
    state.combat = true
    state.target = "Kobold"
    run.DQT_ADD_TARGET()
    equal(state.env.DyresQuestTargetingDB.added[2].name, "Kobold", "in combat the hit list changes at once")
    lacks(state.macro(), "Kobold", "the macro waits for the end of combat")
    run.DQT_RESYNC()
    contains(state.last(), "DQT: Re-sync needs an active guide", "as /dqt resync")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    contains(state.macro(), "/tar Kobold\n")
    run.DQT_CLEAR_HIT_LIST()
    equal(#state.env.DyresQuestTargetingDB.added, 0, "as /dqt reset: the whole hit list goes")
    lacks(state.macro(), "Mangy Wolf")
    lacks(state.macro(), "Kobold")
end)

local BUTTON_BINDING = "CLICK DyresQuestTargetingButton:LeftButton"

-- Twelve hit list names of 20 letters: more than the macro's 255 letters hold.
local function longHitList(state)
    local names = {}
    for index = 1, 12 do
        names[index] = string.format("Long Mob Name Num %02d", index)
        state.slash("add_exact " .. names[index])
    end
    return names
end

test("target button: a named secure button holds the targeting lines", function()
    local state = fixture()
    local button = state.env.DyresQuestTargetingButton
    equal(button.template, "SecureActionButtonTemplate")
    equal(button:GetAttribute("type"), "macro")
    equal(button:GetAttribute("useOnKeyDown"), false, "acts on the release, as its binding")
    equal(button.shown, true, "shown by default, with Dyre's Toolkit")
    -- 1.9.0's bug (fixed at the measured 256 bytes, Dyre, 2026-11-29): with a long
    -- list, the client never ran the marker, opener, and go-back lines.
    equal(state.dqt.BUTTON_LIMIT, 256, "what the client runs")
    state.settings.DQT_OPENER:SetValue(state.dqt.OPENER_ATTACK)
    local names = longHitList(state)
    local text = button:GetAttribute("*macrotext1")
    equal(#text <= 256, true, "within what the client runs: " .. #text)
    equal(text:sub(1, 13), "/cleartarget\n")
    equal(text:sub(-24), "/targetlasttarget [dead]", "the go-back line last, so it runs")
    contains(text, "\n/tm [harm,nodead] !8; [exists,noharm,nodead] !4\n", "the marker line runs")
    contains(text, "\n/startattack [harm,nodead]\n", "the opener runs")
    -- The newest is the most wanted: first, with no condition. Group 1 holds the most
    -- wanted; the rest fill the next groups, each with every fixed line.
    contains(text, "/cleartarget\n/targetexact " .. names[#names] .. "\n")
    contains(text, "/targetexact [noexists][dead] " .. names[#names - 1] .. "\n")
    lacks(text, names[1], "the least wanted name is in a later group")
    equal(#state.dqt.current.kept, #names, "every name is in a group")
    equal(#state.dqt.current.dropped, 0)
    local count = button:GetAttribute("dqt-groups")
    equal(count >= 3, true, "groups " .. count)
    local all = {}
    for index = 1, count do
        local body = button:GetAttribute("dqt-group" .. index)
        equal(#body <= 255, true, "group " .. index .. " within 255")
        equal(body:sub(-24), "/targetlasttarget [dead]", "every group ends with the go-back line")
        contains(body, "\n/tm [harm,nodead] !8; [exists,noharm,nodead] !4\n", "and has the marker line")
        all[#all + 1] = body
    end
    contains(all[#all], names[1] .. "\n", "the least wanted is in the last group")
    equal(button:GetAttribute("dqt-group1"), text)
end)

test("target button: in combat its text and its showing wait for the end of combat", function()
    local state = fixture()
    local button = state.env.DyresQuestTargetingButton
    state.combat = true
    state.slash("add_exact Kobold Miner")
    lacks(button:GetAttribute("*macrotext1"), "Kobold Miner", "nothing secure changes in combat")
    state.slash("off")
    equal(button.shown, true)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    contains(button:GetAttribute("*macrotext1"), "/targetexact Kobold Miner\n")
    equal(button.shown, false, "off hides the button")
    state.slash("on")
    equal(button.shown, true)
end)

test("target button: it shows its key, on the button and in its tooltip", function()
    local state = fixture({bindingKeys = {[BUTTON_BINDING] = "SHIFT-F"}})
    local button = state.env.DyresQuestTargetingButton
    equal(button.hotKey.text, "S-F", "the game's short form")
    equal(button.hotKey.points[1][1], "BOTTOMRIGHT", "the icon's dark corner (Dyre)")
    -- Bold (Dyre): the object's own font file and size, thick smooth outline, white.
    equal(button.hotKey.font[1], "Fonts\\ARIALN.TTF", "the font object's file, for every language")
    equal(button.hotKey.font[2], 12, "the font object's own size (Dyre: shrink a touch)")
    equal(button.hotKey.font[3], "OUTLINE, THICKOUTLINE")
    equal(table.concat(button.hotKey.textColor, ","), "1,1,1")
    equal(button.hotKey.width, 32, "a long key is cut inside the gold edge")
    equal(button.hotKey.justifyH, "RIGHT")
    state.env.GameTooltip = {lines = {}}
    local tip = state.env.GameTooltip
    function tip:SetOwner(owner) self.owner = owner end
    function tip:SetText(text) self.text = text end
    function tip:AddLine(text) self.lines[#self.lines + 1] = text end
    function tip:Show() self.shown = true end
    function tip:Hide() self.shown = false end
    button.scripts.OnEnter(button)
    equal(tip.text, "Dyre's Quest Targeting")
    equal(tip.lines[#tip.lines], "Key: Shift-F")
    state.bindingKeys[BUTTON_BINDING] = "CTRL-G"
    state.emit("UPDATE_BINDINGS")
    equal(button.hotKey.text, "C-G", "a new key shows at once")
    state.bindingKeys[BUTTON_BINDING] = nil
    state.emit("UPDATE_BINDINGS")
    equal(button.hotKey.text, "")
    tip.lines = {}
    button.scripts.OnEnter(button)
    contains(tip.lines[#tip.lines], "No key bound. Set one in DQT's settings")
end)

test("settings: Target with, then the button's size and opacity lead the page; every key binding is last", function()
    local state = fixture()
    local list = state.registered.initializers
    local keys
    for index, object in ipairs(list) do
        equal(object.header == "Target Button", false, "no Target Button section any more")
        if object.header == "Key Bindings" then keys = index end
    end
    for _, object in ipairs(list) do
        equal(object.setting ~= nil and object.setting.variable == "DQT_ENABLED", false,
            "no on/off switch: /dqt on and /dqt off only")
    end
    for _, object in ipairs(list) do
        local text = (object.setting and (object.setting.name .. " " .. tostring(object.tooltip)) or "")
            .. " " .. tostring(object.header) .. " " .. tostring(object.button)
        local named = text:find("RestedXP's own targeting macro") ~= nil or (object.setting
            and object.setting.variable == "DQT_TARGET_WITH") or text:find("target with the macro only") ~= nil
        equal(text:lower():find("macro") == nil or named, true,
            "only Target with names the macro: " .. text)
    end
    for _, object in ipairs(list) do
        local variable = object.setting and object.setting.variable
        equal(variable ~= "DQT_TARGET_MODE" and variable ~= "DQT_ACCOUNT_MACRO", true, "no macro setting")
    end
    equal(list[1].setting.name, "Target with")
    equal(list[1].setting.variable, "DQT_TARGET_WITH")
    equal(list[2].setting.name, "Target button size")
    equal(list[2].setting.variable, "DYRE_DYRESQUESTTARGETING_BUTTON_SCALE", "the toolkit's variable name")
    equal(list[2].setting.default, 100, "the default tick at 100%")
    list[2].setting:SetValue(150)
    equal(state.dqt.targetButton:GetSetting("scale"), 150, "the slider sizes the button")
    equal(list[3].setting.name, "Target button opacity")
    equal(list[3].setting.variable, "DYRE_DYRESQUESTTARGETING_BUTTON_OPACITY")
    equal(list[4].setting.variable, "DQT_FADE_IN_COMBAT", "no Reset row: then the fade, next to opacity")
    equal(list[4].setting.name, "Fade in combat")
    equal(list[5].setting.variable, "DQT_MARK", "then what the button does")
    equal(list[5].setting.name, "Mark targets")
    local off = fixture({saved = {enabled = false}})
    equal(off.said("DQT: Off: targeting does not change. /dqt on turns it back on."), true,
        "off at login: chat says how to turn it back on")
    equal(list[keys + 1].bindingIndex, 6, "the target button's key first")
    for offset = 2, 6 do
        equal(list[keys + offset].bindingIndex, offset - 1, "then add, add exact, remove, clear, re-sync")
    end
    equal(list[keys + 7], nil, "the key bindings are last")
    local bare = fixture({noKeybindRow = true})
    for _, object in ipairs(bare.registered.initializers) do
        equal(object.bindingIndex, nil, "without the game's row, the key is set under Key Bindings only")
        equal(object.header == "Key Bindings", false, "and no heading")
    end
end)

test("target button: without Dyre's Toolkit it stays hidden, and its key still has the text", function()
    local state = fixture({noToolkit = true, quests = TWO_QUESTS, focus = 1})
    local button = state.env.DyresQuestTargetingButton
    equal(button.shown, false)
    contains(button:GetAttribute("*macrotext1"), "/targetexact Boar\n")
end)

test("target button: most wanted first, each later name only with no target or a corpse", function()
    local state = fixture({quests = TWO_QUESTS, focus = 2})
    state.slash("add_exact Kobold Miner")
    state.slash("add Defias")
    local text = state.env.DyresQuestTargetingButton:GetAttribute("*macrotext1")
    equal(text, table.concat({"/cleartarget", "/tar Defias", "/targetexact [noexists][dead] Kobold Miner",
        "/targetexact [noexists][dead] Wolf", "/targetexact [noexists][dead] Bear", "/tm [harm,nodead] !8; "
        .. "[exists,noharm,nodead] !4", "/targetlasttarget [dead]"}, "\n"))
    equal(state.macro(), table.concat({"/cleartarget", "/targetexact Bear", "/targetexact Wolf",
        "/targetexact Kobold Miner", "/tar Defias", "/tm [harm,nodead] !8; [exists,noharm,nodead] !4",
        "/targetlasttarget [dead]"}, "\n"), "the macro keeps its own order: the last line that finds a unit wins")
end)

test("target button: the build counts the condition when the button is full", function()
    local targets = {}
    for index = 1, 40 do
        targets[index] = {name = string.format("Long Mob Name Num %02d", index), exact = true}
    end
    local state = fixture()
    local built = state.dqt.BuildMacro(targets, state.env.DyresQuestTargetingDB, 1023, true)
    equal(#built.body <= 1023, true)
    equal(#built.dropped > 0, true, "40 names do not fit")
    equal(built.kept[#built.kept].name, "Long Mob Name Num 40", "the most wanted is kept")
    contains(built.body, "/cleartarget\n/targetexact Long Mob Name Num 40\n")
end)

test("target button: right-click adds your target, Shift-right-click removes it; a modified key still targets", function()
    local state = fixture()
    state.target = "Kobold Miner"
    local button = state.env.DyresQuestTargetingButton
    equal(button:GetAttribute("macrotext2"), "/dqt add")
    equal(button:GetAttribute("shift-macrotext2"), "/dqt remove")
    equal(button:GetAttribute("macrotext"), nil, "no text for every button: the left button's is *macrotext1")
    equal(button:GetAttribute("shift-macrotext1"), nil, "Shift with the left button (a Shift-F key) targets")
    state.slash((button:GetAttribute("macrotext2"):gsub("^/dqt ", "")))
    contains(button:GetAttribute("*macrotext1"), "Kobold Miner")
    state.slash((button:GetAttribute("shift-macrotext2"):gsub("^/dqt ", "")))
    lacks(button:GetAttribute("*macrotext1"), "Kobold Miner")
    state.env.GameTooltip = {lines = {}}
    local tip = state.env.GameTooltip
    function tip:SetOwner() end
    function tip:SetText() end
    function tip:AddLine(text) self.lines[#self.lines + 1] = text end
    function tip:Show() end
    button.scripts.OnEnter(button)
    local said = table.concat(tip.lines, "\n")
    contains(said, "Right-click: add your target to the hit list.")
    contains(said, "Shift-right-click: remove your target from the hit list.")
end)

test("texture paths in Lua strings use doubled backslashes", function()
    for _, file in ipairs({"Macro.lua", "Box.lua", "Options.lua", "Core.lua"}) do
        local handle = assert(io.open(file, "rb"))
        local text = handle:read("*a")
        handle:close()
        equal(text:find('"Interface\\[^\\]'), nil, file .. ": a single backslash drops out of the path")
    end
end)

test("without Dyre's Toolkit the button stays hidden, its key still targets, and no macro is made", function()
    local bare = fixture({noToolkit = true, quests = TWO_QUESTS, focus = 2})
    local button = bare.env.DyresQuestTargetingButton
    equal(button.shown, false, "hidden: no toolkit to place it")
    contains(bare.buttonText(), "/targetexact Wolf", "its key presses it, so its text is kept up to date")
    equal(#bare.character + #bare.account, 0, "no macro instead")
    equal(bare.said("needs Dyre's Toolkit"), true, "the existing line says what to install")
end)

test("old settings: the macro's choices are dropped on load, also from a profile", function()
    local state = fixture({saved = {showButton = false, targetMode = "macro", accountMacro = false}})
    local db = state.env.DyresQuestTargetingDB
    equal(db.targetMode, nil)
    equal(db.showButton, nil)
    equal(db.accountMacro, nil)
    equal(state.env.DyresQuestTargetingButton.shown, true, "the button shows")
    local part = state.dqt.SanitizeDB({targetMode = "both", accountMacro = true, showButton = true})
    equal(part.targetMode, nil)
    equal(part.accountMacro, nil)
    equal(part.showButton, nil)
    contains(table.concat(state.dqt.PROFILE_CHARACTER_KEYS, ","), "oldMacroRemoved,removeAccountMacro",
        "whether the old macro was deleted stays with the character")
end)

test("old macro: DQT's macros are deleted once, by exact name, with one chat line", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, characterMacros = {
        {name = "mine", body = "/say hi"}, {name = MACRO, body = "/cleartarget"},
        {name = OLD_MACRO, body = "/cleartarget"}, {name = "! Target (DQT) 2", body = "/say keep"}},
        accountMacros = {{name = MACRO, body = "/say account"}}})
    equal(#state.character, 2, "both of DQT's names deleted")
    equal(state.character[1].name, "mine")
    equal(state.character[2].name, "! Target (DQT) 2", "only the exact names")
    equal(state.account[1].body, "/say account", "the account macro is left alone without the account option")
    equal(state.said("DQT: The \"! Target (DQT)\" macro is gone, so press the target button or its key "
        .. "instead. To get it back, pick Macro under \"Target with\" in /dqt."), true)
    equal(state.env.DyresQuestTargetingDB.oldMacroRemoved, true)
    -- Once: a macro of that name made later is the player's own.
    state.clear()
    state.character[#state.character + 1] = {name = MACRO, body = "/say mine now"}
    state.slash("add Wolf")
    state.slash("on")
    equal(state.character[3].name, MACRO, "kept")
    equal(state.said("macro is gone"), false, "told once")
end)

test("old macro: the account macro goes too when this character used the account option", function()
    local state = fixture({saved = {accountMacro = true}, accountMacros = {{name = "a1", body = ""},
        {name = MACRO, body = "/cleartarget"}}})
    equal(#state.account, 1)
    equal(state.account[1].name, "a1")
    equal(state.said("macro is gone"), true)
    equal(state.env.DyresQuestTargetingDB.removeAccountMacro, nil, "done")
    equal(state.env.DyresQuestTargetingDB.accountMacro, nil)
end)

test("old macro: none there says nothing; in combat the delete waits for the end of combat", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    equal(state.said("macro is gone"), false, "nothing to delete, nothing said")
    equal(state.env.DyresQuestTargetingDB.oldMacroRemoved, true)
    local db = state.env.DyresQuestTargetingDB
    db.oldMacroRemoved = nil
    state.character[1] = {name = MACRO, body = "/cleartarget"}
    state.combat = true
    state.dqt.RemoveOldMacros()
    equal(#state.character, 1, "macros change only out of combat")
    equal(db.oldMacroRemoved, nil)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(#state.character, 0, "deleted when combat ends")
    equal(state.said("macro is gone"), true)
end)

-- The box's top edge, from its one CENTER point on UIParent's bottom left.
local function boxTop(state)
    local _, _, _, _, y = state.dqt.box:GetPoint(1)
    return y + state.dqt.box.height / 2
end

test("first place: with no saved place, the button goes left of the box, top edges level, saved once", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101,
        saved = {box = {position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 600, y = 500}}}})
    local db = state.env.DyresQuestTargetingDB
    local position = db.button.position
    equal(type(position), "table", "saved, as a drag saves it")
    equal(position.point .. " " .. position.relativePoint, "CENTER BOTTOMLEFT")
    equal(position.x, 600 - 120 - 20 - 18, "left of the box, the snap gap apart")
    equal(position.y, boxTop(state) - 18, "its top level with the box's top")
    local point = state.env.DyresQuestTargetingButton.points[1]
    equal(point[1] .. " " .. point[3], "CENTER BOTTOMLEFT")
    equal(point[4], position.x)
    equal(db.buttonPlaced, true)
    contains(table.concat(state.dqt.PROFILE_CHARACTER_KEYS, ","), "buttonPlaced")
    -- Once: the box moved later does not take the button with it.
    state.dqt.box:ClearAllPoints()
    state.dqt.box:SetPoint("CENTER", state.env.UIParent, "BOTTOMLEFT", 300, 300)
    state.slash("add Wolf")
    equal(db.button.position.x, 600 - 120 - 20 - 18, "stays where it is")
    -- /dqt reset_box: the box to its first place, the button beside it again.
    state.slash("reset_box")
    -- The box's first place: TOPRIGHT, 240 in and 220 down from the screen's top right.
    equal(db.button.position.x, 1000 - 240 - 240 - 20 - 18, "beside the box's first place")
    equal(db.button.position.y, 800 - 220 - 18)
end)

test("first place: the toolkit's own layout code counts the button and the box as snapped", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101,
        saved = {box = {position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 600, y = 500}}}})
    local button, box = state.env.DyresQuestTargetingButton, state.dqt.box
    -- Shift-drag the button, unlocked: Layout.lua's SnappedGroup finds the box, which
    -- then follows, anchored to the button.
    state.toolkit.Unlock()
    state.shift = true
    state.toolkit.BeginDrag(button)
    local point = box.points[#box.points]
    equal(point[2], button, "the box follows the button: snapped")
    state.toolkit.EndDrag(button)
    state.shift = false
    state.toolkit.Lock()
end)

test("first place: a button the player moved keeps its place", function()
    local saved = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 100, y = 120}
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = {button = {position = saved},
        box = {position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 600, y = 500}}}})
    local position = state.env.DyresQuestTargetingDB.button.position
    equal(position.x .. "," .. position.y, "100,120")
    equal(state.env.DyresQuestTargetingDB.buttonPlaced, true)
end)

test("first place: a box near the left edge puts the button on its right", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101,
        saved = {box = {position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 140, y = 500}}}})
    local position = state.env.DyresQuestTargetingDB.button.position
    equal(position.x, 140 + 120 + 20 + 18, "the left side would be off screen")
    equal(position.y, boxTop(state) - 18)
end)

test("first place: with the box hidden, the button keeps its fixed default, once", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = {showBox = false,
        box = {position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 600, y = 500}}}})
    local db = state.env.DyresQuestTargetingDB
    equal(db.button.position, nil, "the toolkit's fixed default")
    equal(db.buttonPlaced, true)
    state.settings.DQT_SHOW_BOX:SetValue(true)
    equal(db.button.position, nil, "the box shown later does not move it")
    -- In combat nothing secure moves; a fresh character waits for the next rebuild.
    local fresh = fixture({quests = CONDOR_QUEST, focus = 101,
        saved = {box = {position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 600, y = 500}}}})
    fresh.env.DyresQuestTargetingDB.buttonPlaced, fresh.env.DyresQuestTargetingDB.button.position = nil, nil
    fresh.combat = true
    fresh.dqt.PlaceTargetButton()
    equal(fresh.env.DyresQuestTargetingDB.button.position, nil, "not in combat")
    fresh.combat = false
    fresh.emit("PLAYER_REGEN_ENABLED")
    fresh.advance()
    equal(type(fresh.env.DyresQuestTargetingDB.button.position), "table", "placed at the next rebuild")
end)

test("target button: debug says its state", function()
    local state = fixture({bindingKeys = {[BUTTON_BINDING] = "SHIFT-F"}})
    state.slash("debug")
    equal(state.said("debug button shown=true widget=true key=Shift-F letters="), true)
end)

test("names with ; or too long to fit are refused", function()
    local state = fixture()
    state.slash("add Wolf; Boar")
    equal(state.last(), "DQT: A name cannot contain \";\" or a line break.")
    state.slash("add " .. string.rep("x", state.dqt.MaxNameLength() + 1))
    contains(state.last(), "is too long to target.")
    equal(#state.env.DyresQuestTargetingDB.added, 0)
    local longest = string.rep("y", state.dqt.MaxNameLength())
    state.env.DyresQuestTargetingDB.opener = string.rep("z", state.dqt.MAX_OPENER_LENGTH)
    state.slash("add_exact " .. longest)
    contains(state.macro(), longest, "the longest allowed name fits with every line on")
    contains(state.macro(), "/use [harm,nodead] " .. string.rep("z", state.dqt.MAX_OPENER_LENGTH))
    equal(#state.buttonText(), state.dqt.MACRO_LIMIT, "the limit follows the opener's prefix exactly")
end)

test("/dqt remove and /dqt reset take names off the hit list only", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.slash("add Goretusk")
    state.slash("add Boar")
    state.slash("remove goretusk")
    equal(state.last(), "DQT: Removed Goretusk from your hit list.")
    lacks(state.macro(), "Goretusk")
    state.slash("remove Goretusk")
    equal(state.last(), "DQT: Goretusk is not on your hit list.")
    state.target = "Boar"
    state.slash("remove")
    equal(state.last(), "DQT: Removed Boar from your hit list.")
    state.slash("add Wolf")
    state.slash("add Bear")
    state.slash("reset")
    equal(state.last(), "DQT: Cleared your hit list (2 names).")
    lacks(state.macro(), "/tar ")
    contains(state.macro(), "/targetexact Dire Condor", "quest names stay")
end)

test("macro conditions pick the command: add, or remove with Shift", function()
    local state = fixture({quests = THREE_QUESTS, focus = 2})
    state.target = "Mangy Wolf"
    state.slash("[mod:shift] remove; add")
    contains(state.macro(), "/tar Mangy Wolf")
    state.shift = true
    state.slash("[mod:shift] remove; add")
    lacks(state.macro(), "Mangy Wolf")
    state.target = "Bear"
    state.slash("[mod:shift] remove; add")
    equal(state.last(), "DQT: Bear is not on your hit list.", "quest names cannot be removed")
    contains(state.macro(), "/targetexact Bear")
    equal(#state.character, 0, "no macro is made")
end)

test("without the option parser, a bracketed command shows the usage", function()
    local state = fixture({noOptionParse = true})
    state.slash("[mod:shift] remove; add")
    contains(state.last(), "Use /dqt")
end)

test("adding past the limit drops the oldest added name", function()
    local state = fixture()
    for index = 1, state.dqt.MAX_ADDED + 1 do
        state.slash("add Mob" .. index)
    end
    contains(state.last(), "Removed the oldest, Mob1.")
    equal(#state.env.DyresQuestTargetingDB.added, state.dqt.MAX_ADDED)
end)

test("an added name in combat waits for combat to end", function()
    local state = fixture()
    state.combat = true
    state.slash("add Wolf")
    equal(state.last(), "DQT: Added Wolf to your hit list (any name containing it). The target button updates after combat.")
    lacks(state.macro(), "Wolf")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    contains(state.macro(), "/tar Wolf")
end)

-- A settings row by its setting's variable.
local function Initializer(state, variable)
    for _, object in ipairs(state.registered.initializers) do
        if object.setting and object.setting.variable == variable then
            return object
        end
    end
end

test("markers follow the settings, and the mark switch turns them off", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.settings.DQT_MOB_MARKER:SetValue(7)
    state.settings.DQT_NPC_MARKER:SetValue(0)
    contains(state.macro(), "\n/tm [harm,nodead] !7")
    lacks(state.macro(), "noharm")
    state.settings.DQT_MOB_MARKER:SetValue(42)
    equal(state.env.DyresQuestTargetingDB.mobMarker, 7, "a marker outside 0-8 is refused")
    state.settings.DQT_MOB_MARKER:SetValue(0)
    lacks(state.macro(), "/tm")
    state.settings.DQT_MOB_MARKER:SetValue(8)
    state.settings.DQT_MARK:SetValue(false)
    lacks(state.macro(), "/tm", "marking off for purists")
    local choices = state.settings.DQT_MOB_MARKER and Initializer(state, "DQT_MOB_MARKER").options()
    equal(choices[1].label, "None")
    equal(choices[5].label, "Triangle (green)")
    equal(choices[9].label, "Skull")
end)

local SPELLBOOK = {
    {name = "General", offset = 0, items = {
        {name = "Auto Shot", subName = "", itemType = 1},
        {name = "Attack", subName = "", itemType = 1},
        {name = "Dodge", subName = "", itemType = 1, isPassive = true},
    }},
    {name = "Balance", offset = 3, items = {
        {name = "Moonfire", subName = "Rank 3", itemType = 1},
        {name = "Wrath", subName = "Rank 1", itemType = 1},
        {name = "Entangling Roots", subName = "Rank 1", itemType = 1},
        {name = "Mark of the Wild", subName = "Rank 1", itemType = 1},
        {name = "Hidden Flyout", subName = "", itemType = 2},
    }},
    {name = "Guild", offset = 8, isGuild = true, items = {{name = "Guild Perk", subName = "", itemType = 1}}},
}

-- C_Spell's answers by "Name(Rank N)": harmful, and the cast time in ms.
local SPELL_INFO = {
    ["Auto Shot"] = {harmful = true, castTime = 0},
    ["Attack"] = {harmful = true, castTime = 0},
    ["Moonfire(Rank 1)"] = {harmful = true, castTime = 0},
    ["Moonfire(Rank 2)"] = {harmful = true, castTime = 0},
    ["Moonfire(Rank 3)"] = {harmful = true, castTime = 0},
    ["Wrath(Rank 1)"] = {harmful = true, castTime = 1500},
    ["Entangling Roots(Rank 1)"] = {harmful = true, castTime = 1000},
    ["Mark of the Wild(Rank 1)"] = {harmful = false, castTime = 0},
}

local function spellbookGlobals(noSpellInfo, book, info)
    book, info = book or SPELLBOOK, info or SPELL_INFO
    local function item(slot)
        for _, line in ipairs(book) do
            local entry = line.items[slot - line.offset]
            if entry then return entry end
        end
    end
    return {
        Enum = {SpellBookSpellBank = {Player = 0, Pet = 1}, SpellBookItemType = {None = 0, Spell = 1, Flyout = 2}},
        C_SpellBook = {
            GetNumSpellBookSkillLines = function() return #book end,
            GetSpellBookSkillLineInfo = function(index)
                local line = book[index]
                return {name = line.name, itemIndexOffset = line.offset, numSpellBookItems = #line.items,
                    isGuild = line.isGuild == true, shouldHide = false}
            end,
            GetSpellBookItemInfo = function(slot, bank)
                equal(bank, 0, "the player's spellbook")
                local entry = item(slot)
                return {name = entry.name, subName = entry.subName, itemType = entry.itemType,
                    isPassive = entry.isPassive == true, isOffSpec = false}
            end,
        },
        C_Spell = not noSpellInfo and {
            IsSpellHarmful = function(name) return info[name] ~= nil and info[name].harmful end,
            GetSpellInfo = function(name)
                local spell = info[name]
                return spell and {name = name, castTime = spell.castTime}
            end,
        } or nil,
    }
end

-- Classic Era and Anniversary's spellbook: the older tab API only.
local function oldSpellbookGlobals()
    local globals = spellbookGlobals()
    globals.C_SpellBook = nil
    local function item(slot)
        for _, line in ipairs(SPELLBOOK) do
            local entry = line.items[slot - line.offset]
            if entry then return entry end
        end
    end
    globals.GetNumSpellTabs = function() return #SPELLBOOK end
    globals.GetSpellTabInfo = function(tab)
        local line = SPELLBOOK[tab]
        return line.name, nil, line.offset, #line.items
    end
    globals.GetSpellBookItemName = function(slot, book)
        equal(book, "spell", "the player's spellbook")
        local entry = item(slot)
        return entry.name, entry.subName
    end
    globals.IsPassiveSpell = function(slot) return item(slot).isPassive == true end
    return globals
end

test("classic: the opener lists the spellbook through the older tab API", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, globals = oldSpellbookGlobals()})
    local labels = {}
    for _, object in ipairs(state.registered.initializers) do
        if object.setting and object.setting.variable == "DQT_OPENER" then
            for _, choice in ipairs(object.options()) do labels[#labels + 1] = choice.label end
        end
    end
    equal(table.concat(labels, ","), "Nothing,Start attacking (/startattack),Attack,Auto Shot,"
        .. "Entangling Roots(Rank 1),Moonfire(Rank 1),Moonfire(Rank 2),Moonfire(Rank 3)",
        "each rank, harmful spells of 1 second or less, no passives")
end)

test("the opener lists every spellbook spell and rank, and casts the one picked", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, globals = spellbookGlobals()})
    local opener = Initializer(state, "DQT_OPENER")
    equal(opener.setting.variable, "DQT_OPENER")
    local labels = {}
    for _, choice in ipairs(opener.options()) do labels[#labels + 1] = choice.label end
    equal(table.concat(labels, ","), "Nothing,Start attacking (/startattack),Attack,Auto Shot,"
        .. "Entangling Roots(Rank 1),Moonfire(Rank 1),Moonfire(Rank 2),Moonfire(Rank 3)",
        "harmful spells of 1 second or less only: no Wrath (1.5 s), no Mark of the Wild (helpful)")
    opener.setting:SetValue("Moonfire(Rank 1)")
    local body = lines(state.macro())
    equal(body[#body - 1], "/use [harm,nodead] Moonfire(Rank 1)", "the opener comes before the go-back line")
    equal(body[#body], "/targetlasttarget [dead]")
    opener.setting:SetValue("startattack")
    body = lines(state.macro())
    equal(body[#body - 1], "/startattack [harm,nodead]")
    opener.setting:SetValue("Bad; Spell")
    equal(state.env.DyresQuestTargetingDB.opener, "startattack", "an unsafe name is refused")
    opener.setting:SetValue("")
    lacks(state.macro(), "/startattack")
    lacks(state.macro(), "/use")
end)

-- A French client: the rank subtext is "Rang N", and /use takes it as it is.
test("the opener reads ranks in the client's language and casts its own words", function()
    local book = {{name = "Équilibre", offset = 0, items = {
        {name = "Éclat lunaire", subName = "Rang 3", itemType = 1},
        {name = "Racines", subName = "等级 2", itemType = 1},
        {name = "Attaque", subName = "", itemType = 1},
    }}}
    local info = {["Attaque"] = {harmful = true, castTime = 0}}
    for rank = 1, 3 do info["Éclat lunaire(Rang " .. rank .. ")"] = {harmful = true, castTime = 0} end
    for rank = 1, 2 do info["Racines(等级 " .. rank .. ")"] = {harmful = true, castTime = 0} end
    local state = fixture({quests = CONDOR_QUEST, focus = 101, globals = spellbookGlobals(false, book, info)})
    local opener = Initializer(state, "DQT_OPENER")
    local labels = {}
    for _, choice in ipairs(opener.options()) do labels[#labels + 1] = choice.label end
    equal(table.concat(labels, ","), "Nothing,Start attacking (/startattack),Attaque,"
        .. "Racines(等级 1),Racines(等级 2),Éclat lunaire(Rang 1),Éclat lunaire(Rang 2),Éclat lunaire(Rang 3)",
        "every rank, in the client's words")
    opener.setting:SetValue("Éclat lunaire(Rang 2)")
    local body = lines(state.macro())
    equal(body[#body - 1], "/use [harm,nodead] Éclat lunaire(Rang 2)")
end)

test("each dropdown sets its own label function, so a pooled frame's stale one is replaced", function()
    local state = fixture()
    for _, variable in ipairs({"DQT_MOB_MARKER", "DQT_NPC_MARKER", "DQT_OPENER"}) do
        local dropdown = Initializer(state, variable)
        equal(type(dropdown.getSelectionTextFunc), "function", dropdown.setting.variable)
        equal(dropdown.getSelectionTextFunc(), nil, "nil keeps the chosen option's own text")
    end
end)

test("without the spell info API, the opener lists every spell, as before", function()
    local state = fixture({globals = spellbookGlobals(true)})
    local labels = {}
    for _, choice in ipairs(Initializer(state, "DQT_OPENER").options()) do labels[#labels + 1] = choice.label end
    contains(table.concat(labels, ","), "Wrath(Rank 1)")
    contains(table.concat(labels, ","), "Mark of the Wild(Rank 1)")
end)

test("a spell picked earlier stays in the list after the spellbook loses it", function()
    local state = fixture({globals = spellbookGlobals(), saved = {opener = "Rake(Rank 2)"}})
    local choices = Initializer(state, "DQT_OPENER").options()
    equal(choices[#choices].label, "Rake(Rank 2)")
    local bare = fixture({saved = {opener = "Rake(Rank 2)"}})
    choices = Initializer(bare, "DQT_OPENER").options()
    equal(#choices, 3, "without the spellbook API, the saved spell and the two fixed choices")
end)

test("/dqt off leaves the macro as it is; /dqt on rebuilds it", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.slash("off")
    contains(state.last(), "Off:")
    local before = state.macro()
    state.slash("add Wolf")
    state.focus = nil
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.macro(), before)
    state.slash("list")
    contains(state.last(), "Off:")
    state.slash("on")
    contains(state.macro(), "/tar Wolf")
    lacks(state.macro(), "Condor")
end)

test("an account macro with the pre-release name is left alone without the account option", function()
    local state = fixture({accountMacros = {{name = OLD_MACRO, body = "/say mine"}}})
    equal(state.account[1].name, OLD_MACRO)
    equal(state.account[1].body, "/say mine")
    contains(state.macro(), "nothing to target")
end)

test("a client without a needed API turns DQT off, and debug still runs", function()
    local state = fixture({missingObjectives = true})
    equal(state.dqt.available, false)
    equal(state.said("This client lacks C_QuestLog.GetQuestObjectives"), true)
    equal(#state.character, 0)
    state.slash("add Wolf")
    equal(state.last(), "DQT: Dyre's Quest Targeting is unavailable. Check the DQT login message.")
    state.slash("debug")
    equal(state.said("debug: available=false"), true)
end)

test("bad commands show the usage; commands are not case sensitive", function()
    local state = fixture()
    state.slash("frobnicate")
    contains(state.last(), "Use /dqt (settings), /dqt list, /dqt add [name]")
    state.slash("on please")
    contains(state.last(), "Use /dqt")
    state.slash("OPTIONS")
    equal(state.opened, state.registered:GetID())
end)

test("/dqt alone opens the settings, out of combat only; /dqt list lists", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.slash("")
    equal(state.opened, state.registered:GetID())
    state.opened = nil
    state.combat = true
    state.slash("")
    equal(state.opened, nil, "no panel in combat")
    contains(state.last(), "The settings open out of combat.")
    state.slash("list")
    equal(state.said("The target button looks for, most wanted first:"), true, "the list works in combat")
    state.combat = false
end)

-- The Quest Target box -------------------------------------------------------------------------

local function strip(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The box's shown text rows (the header first), top to bottom.
local function boxRows(state)
    local list = {}
    for _, child in ipairs(state.dqt.box.children) do
        if child.kind == "Button" and child.rate and child.shown then list[#list + 1] = child end
    end
    table.sort(list, function(a, b) return a.points[1][5] > b.points[1][5] end)
    return list
end

-- Each row as text, with " | <rate>" when it has a rate column.
local function boxLines(state)
    local list = {}
    for _, row in ipairs(boxRows(state)) do
        local text = strip(row.label.text)
        if row.rate.shown then text = text .. " | " .. row.rate.text end
        list[#list + 1] = text
    end
    return list
end

local function boxRow(state, fragment)
    for _, row in ipairs(boxRows(state)) do
        if strip(row.label.text):find(fragment, 1, true) then return row end
    end
end

local FOOTER_TEXTURES = {add = "Interface\\Buttons\\UI-PlusButton-Up",
    clear = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"}

-- A footer icon: "add" or "clear".
-- The footer bar: the box's inset panel that holds the icons.
local function footerBar(state)
    for _, child in ipairs(state.dqt.box.children) do
        if child.kind == "Frame" and child.template == "BackdropTemplate" then
            for _, inner in ipairs(child.children) do
                if inner.tip then return child end
            end
        end
    end
end

-- The footer's middle: the hit list's title, which folds it.
local function footerTitle(state)
    for _, child in ipairs(footerBar(state).children) do
        if child.kind == "Button" and child.tip == "Show or hide the hit list." then return child end
    end
end

local function footerCount(state)
    for _, child in ipairs(footerTitle(state).children) do
        if child.kind == "FontString" then return strip(child.text) end
    end
end

local function footerIcon(state, which)
    for _, child in ipairs(footerBar(state).children) do
        if child.kind == "Button" and child.tip and child.icon and child.icon.texture == FOOTER_TEXTURES[which] then
            return child
        end
    end
end

-- Add your target: a click, or a Shift-click for the exact name.
local function addTarget(state, exact)
    state.shift = exact == true
    footerIcon(state, "add"):Click()
    state.shift = false
end

-- The red X on the row that shows a hit list name.
local function removeButton(state, name)
    for _, row in ipairs(boxRows(state)) do
        if row.remove.shown and row.remove.name == name then return row.remove end
    end
end

-- The box's top edge on screen.
local function boxTop(state)
    local _, y = state.absCenter(state.dqt.box)
    return y + state.dqt.box.height * state.dqt.box:GetEffectiveScale() / 2
end

local SILK_RATES = {db = DB, focus = 101, quests = {[101] = {title = "Silk", objectives = {
    objective("Dire Condor slain: 0/8"), objective("Tarantula Silk: 0/6", "item")}}},
    questie = {rates = {[50] = {[20] = 4, [21] = 30.3}}}}

test("box: a toolkit widget, a rounded panel with a thin gold edge and a rounded header inset", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local box = state.dqt.box
    equal(state.toolkit.Widgets(ADDON)[1], box)
    equal(box.name, "DyresQuestTargetingBox")
    equal(box.backdrop.edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border", "the tooltip's rounded edge")
    equal(box.backdrop.edgeSize, 14, "thin")
    equal(box.backdropColor[1], 0.28, "brown and gold by default")
    equal(box.backdropBorder[2], 0.82, "gold")
    local header = boxRows(state)[1]
    equal(header.template, "BackdropTemplate", "the header is its own panel")
    equal(header.backdrop.edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border", "rounded too")
    equal(header.backdropColor[1] < box.backdropColor[1], true, "a darker inset")
    equal(header.backdropBorder[2], 0.82, "a gold edge")
    for _, child in ipairs(box.children) do
        equal(child.template ~= "UIPanelCloseButtonNoScripts" and child.template ~= "UIPanelCloseButton", true,
            "no close button")
    end
    for _, child in ipairs(header.children) do
        if child.kind == "Button" then
            equal(child == header.fold or child == header.remove or child == header.resync, true,
                "the header's buttons: fold, and re-sync")
        end
    end
    equal(box.shown, true)
    equal(box.width, 240)
    equal(box:GetSetting("height"), 235, "Max height")
    equal(box.height < 235, true, "a short list: a shorter box")
end)

test("box: Style re-colors the box at once, also in combat; a bad saved style is repaired", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local box = state.dqt.box
    local header = boxRows(state)[1]
    local labels, dropdown = {}, nil
    for _, object in ipairs(state.registered.initializers) do
        if object.setting and object.setting.variable == "DQT_BOX_STYLE" then dropdown = object end
    end
    for _, choice in ipairs(dropdown.options()) do
        labels[#labels + 1] = choice.label
    end
    equal(table.concat(labels, ","), "Brown and gold,Black and gold")
    state.combat = true
    state.settings.DQT_BOX_STYLE:SetValue("black")
    equal(state.env.DyresQuestTargetingDB.boxStyle, "black")
    equal(box.backdropColor[1], 0.05, "near black, at once")
    equal(box.backdropColor[4], 0.9)
    equal(box.backdropBorder[2], 0.82, "the same gold edge")
    equal(header.backdropColor[1] > box.backdropColor[1], true, "the header a little lighter, so it reads")
    state.settings.DQT_BOX_STYLE:SetValue("pink")
    equal(state.env.DyresQuestTargetingDB.boxStyle, "black", "an unknown style is refused")
    state.settings.DQT_BOX_STYLE:SetValue("brown")
    equal(box.backdropColor[1], 0.28)
    state.combat = false
    local repaired = fixture({saved = {boxStyle = "pink"}})
    equal(repaired.env.DyresQuestTargetingDB.boxStyle, "brown")
    local black = fixture({quests = CONDOR_QUEST, focus = 101, saved = {boxStyle = "black"}})
    equal(black.dqt.box.backdropColor[1], 0.05, "a saved style applies at login")
end)

test("box: clicks pass through all but the buttons, the header, and the section titles", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = {added = {{name = "Goretusk"}}}})
    local box = state.dqt.box
    equal(box.mouse, false, "the box itself lets clicks through while locked")
    equal(footerIcon(state, "add").mouse, true, "its footer icons take clicks")
    equal(footerIcon(state, "clear").mouse, true)
    equal(footerIcon(state, "add").template, nil, "plain buttons, nothing secure")
    for _, child in ipairs(box.children) do
        equal(child.template ~= "UIPanelButtonTemplate", true, "no text buttons")
    end
    equal(boxRows(state)[1].mouseClicks, nil, "the header takes clicks (to fold)")
    local title = boxRow(state, "Targets, most wanted first")
    equal(title.mouseClicks, true, "a section title takes clicks")
    local target = boxRow(state, "Dire Condor")
    equal(target.mouseClicks, true, "a target row takes clicks, to drag it")
    equal(target.mouseMotion, true, "the mouse-over shows cut text")
    local hit = boxRow(state, "Goretusk")
    equal(hit.mouseClicks, true, "a hit list row takes clicks, to drag it")
    equal(hit.mouseMotion, true)
    equal(removeButton(state, "Goretusk").mouse, true, "the red X takes clicks")
    state.toolkit.Unlock()
    equal(box.mouse, true, "unlocked: the box drags")
    equal(box.dyre.mover.shown, true, "the toolkit's outline")
    state.toolkit.Lock()
    equal(box.mouse, false)
end)

test("box: the header, then the targets most wanted first, with a rate column", function()
    SILK_RATES.buttonLimit = WIDE
    local state = fixture(SILK_RATES)
    SILK_RATES.buttonLimit = nil
    state.settings.DQT_SMART_ORDER:SetValue(false)
    local lines = boxLines(state)
    equal(lines[1], "Silk (Focus)")
    equal(lines[2], "Targets, most wanted first (5)")
    equal(lines[3], "Dire Condor kill objective | -", "the first objective is most wanted; no rate")
    equal(lines[4], "Giant Tarantula drops Tarantula Silk | 30.3%")
    equal(lines[5], "Tarantula drops Tarantula Silk | 4.0%")
    equal(lines[6], "Cave Tarantula drops Tarantula Silk | -", "no rate known: a dash, never cut off")
end)

test("box: a Questie objective focus, a complete quest, and no focus", function()
    local state = fixture({quests = TWO_QUESTS, questie = {}})
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    local lines = boxLines(state)
    equal(lines[1], "Wolves (Questie)")
    equal(lines[2], "Objective: Bear slain: 0/2")
    equal(lines[4], "Bear kill objective | -")
    local quests = {[101] = {title = "Silk", complete = true, objectives = {objective("Dire Condor slain: 8/8",
        "monster", true)}}}
    local done = fixture({db = DB, focus = 101, quests = quests})
    lines = boxLines(done)
    equal(lines[1], "Silk (Focus) · ready to turn in")
    equal(lines[3], "Guard Parker turn-in | -")
    local none = fixture()
    equal(none.dqt.box.shown, true, "no focused quest: shown, for the hit list")
    lines = boxLines(none)
    equal(lines[1], "No focused quest")
    equal(lines[2], "Focus a quest in the quest log or on the map.", "how to focus one")
end)

test("box: with no focused quest it shows a hint, and the hit list stays usable", function()
    local forever = fixture({quests = TWO_QUESTS, questie = {}})
    equal(boxLines(forever)[2], "Focus a quest in the quest log, on the map, or in Questie's tracker.")
    local classic = fixture({classic = true, quests = TWO_QUESTS, questie = {}})
    equal(classic.dqt.box.shown, true)
    equal(boxLines(classic)[1], "No focused quest")
    equal(boxLines(classic)[2], "Focus a quest in Questie's tracker (right-click a quest).")
    -- The hit list starts folded on Dyre's characters: it can still be reached.
    local state = fixture({classic = true, quests = TWO_QUESTS, questie = {}, realDefaults = true})
    equal(state.env.DyresQuestTargetingDB.startHitListFolded, true)
    equal(state.dqt.box.shown, true)
    state.target = "Goretusk"
    addTarget(state)
    contains(state.env.DyresQuestTargetingButton:GetAttribute("*macrotext1"), "/tar Goretusk",
        "the target button targets the hit list with no quest")
    equal(footerCount(state), "Hit list: 1 (hidden)", "folded, but there")
    footerTitle(state):Click()
    equal(type(boxRow(state, "Goretusk")), "table", "opened, it shows the name")
    removeButton(state, "Goretusk"):Click()
    lacks(state.macro(), "Goretusk")
    equal(state.dqt.box.shown, true, "an empty hit list and no quest: still shown")
    -- A focus that comes later fills the quest's part and drops the hint.
    state.questieUtils:FocusQuest(2)
    state.advance()
    local lines = boxLines(state)
    equal(lines[1], "Wolves (Questie)")
    equal(lines[2], "Targets, most wanted first (2)", "the hint is gone")
    -- DQT off: only while frames are unlocked, as before.
    state.slash("off")
    equal(state.dqt.box.shown, false)
end)

test("box: names past the target button's room are greyed under Not targeted", function()
    local list = {}
    for index = 1, 30 do
        list[index] = objective("Very Long Named Creature Number " .. index .. " slain: 0/1")
    end
    local state = fixture({focus = 5, quests = {[5] = {title = "Many", objectives = list}},
        saved = {box = {height = 600}}})
    local lines = boxLines(state)
    local heading
    for index, line in ipairs(lines) do
        equal(line:find("macro") == nil, true, "the box never names a macro: " .. line)
        if line:find("^Not targeted") then heading = index end
    end
    contains(lines[heading], "Not targeted (no room) (")
    contains(lines[heading + 1], "Very Long Named Creature Number ")
end)

test("box: the hit list, newest first, with its kind, and the X, Clear, and Add buttons", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.target = "Goretusk"
    addTarget(state)
    state.target = "Defias Bandit"
    addTarget(state, true)
    contains(state.last(), "Added Defias Bandit to your hit list (exact name).")
    local lines = boxLines(state)
    equal(lines[#lines - 1], "Defias Bandit exact", "no title row: the footer is the hit list's title")
    equal(lines[#lines], "Goretusk similar")
    equal(footerCount(state), "Hit list: 2")
    contains(state.macro(), "/targetexact Defias Bandit")
    removeButton(state, "Goretusk"):Click()
    equal(state.last(), "DQT: Removed Goretusk from your hit list.")
    equal(removeButton(state, "Goretusk"), nil)
    lacks(state.macro(), "Goretusk")
    equal(footerIcon(state, "clear").enabled, true)
    equal(footerIcon(state, "clear").icon.desaturated, false)
    footerIcon(state, "clear"):Click()
    equal(state.last(), "DQT: Cleared your hit list (1 name).")
    equal(#state.env.DyresQuestTargetingDB.added, 0)
    equal(footerIcon(state, "clear").enabled, false, "nothing to clear")
    equal(footerIcon(state, "clear").icon.desaturated, true, "greyed out")
    state.target = nil
    addTarget(state)
    equal(state.dqt.box.input.shown, true, "no target: the name input opens instead")
    state.dqt.box.input.edit.scripts.OnEscapePressed(state.dqt.box.input.edit)
    state.target = secret()
    state.secrets[state.target] = true
    addTarget(state, true)
    contains(state.last(), "cannot be read right now")
    equal(#state.env.DyresQuestTargetingDB.added, 0, "a secret name is never kept")
end)

test("box: the plus with no target opens a name input under the box", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local input = state.dqt.box.input
    equal(input.shown, false, "closed at first")
    equal(input.points[1][2], state.dqt.box, "anchored to the box, not the middle of the screen")
    equal(input.edit.template, "InputBoxTemplate", "a one-line edit box")
    -- No target: it opens with the edit box focused; Enter adds the trimmed name.
    addTarget(state)
    equal(input.shown, true)
    equal(input.edit.focused, true, "typing goes straight into it")
    equal(strip(input.prompt.text), "Mob name to add")
    input.edit:SetText("  Defias Bandit  ")
    input.edit.scripts.OnEnterPressed(input.edit)
    equal(input.shown, false, "closed after adding")
    equal(state.env.DyresQuestTargetingDB.added[1].name, "Defias Bandit", "trimmed")
    equal(state.env.DyresQuestTargetingDB.added[1].exact, false, "a click: similar names, as /dqt add")
    contains(state.macro(), "/tar Defias Bandit")
    equal(state.last(), "DQT: Added Defias Bandit to your hit list (any name containing it).")
    -- Shift-click: the exact name; the Add button works as Enter.
    addTarget(state, true)
    equal(strip(input.prompt.text), "Mob name to add (exact name)")
    input.edit:SetText("Goretusk")
    input.add:Click()
    equal(state.env.DyresQuestTargetingDB.added[2].exact, true, "Shift-click: the exact name, as /dqt add_exact")
    -- Escape, Cancel, and an empty name close it without adding.
    addTarget(state)
    input.edit:SetText("Kobold")
    input.edit.scripts.OnEscapePressed(input.edit)
    equal(input.shown, false)
    addTarget(state)
    input.edit:SetText("Kobold")
    input.cancel:Click()
    addTarget(state)
    input.edit:SetText("   ")
    input.edit.scripts.OnEnterPressed(input.edit)
    equal(input.shown, false)
    equal(#state.env.DyresQuestTargetingDB.added, 2, "nothing added by Escape, Cancel, or an empty name")
    -- A name already there moves to the top; a bad name gets the usual message.
    addTarget(state)
    input.edit:SetText("defias bandit")
    input.edit.scripts.OnEnterPressed(input.edit)
    equal(#state.env.DyresQuestTargetingDB.added, 2, "no duplicate")
    addTarget(state)
    input.edit:SetText("Wolf; Boar")
    input.edit.scripts.OnEnterPressed(input.edit)
    equal(state.last(), "DQT: A name cannot contain \";\" or a line break.")
    -- With a target, the plus adds the target as before; no input.
    state.target = "Goretusk"
    addTarget(state)
    equal(input.shown, false)
end)

test("box: the name input respects the 20-name limit, never opens in combat, and combat closes it", function()
    local saved = {added = {}}
    for index = 1, 20 do
        saved.added[index] = {name = "Mob " .. index, exact = false}
    end
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = saved})
    local input = state.dqt.box.input
    addTarget(state)
    input.edit:SetText("Newcomer")
    input.edit.scripts.OnEnterPressed(input.edit)
    equal(#state.env.DyresQuestTargetingDB.added, 20)
    contains(state.last(), "Removed the oldest, Mob 1.", "the limit's usual message")
    -- In combat: no input; the chat line as before.
    state.combat = true
    addTarget(state)
    equal(input.shown, false, "no popups in combat")
    equal(state.last(), "DQT: Target a mob or type a name.")
    state.combat = false
    -- Combat starting while it is open closes it.
    addTarget(state)
    equal(input.shown, true)
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    equal(input.shown, false, "closed when combat starts")
    equal(input.edit.focused, false)
end)

test("box: in combat the buttons change the hit list at once, and the macro waits", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.combat = true
    state.target = "Goretusk"
    addTarget(state)
    equal(state.last(), "DQT: Added Goretusk to your hit list (any name containing it). The target button "
        .. "updates after combat.")
    local lines = boxLines(state)
    equal(lines[#lines], "Goretusk similar", "the box shows it at once")
    lacks(state.macro(), "Goretusk", "the macro waits")
    removeButton(state, "Goretusk"):Click()
    contains(state.last(), "The target button updates after combat.")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    state.advance()
    lacks(state.macro(), "Goretusk")
end)

test("box: box size and text size are independent; a long list is cut with \"+N more\"", function()
    local saved = {added = {}}
    for index = 1, 10 do
        saved.added[index] = {name = "Mob " .. index, exact = false}
    end
    local state = fixture({quests = TWO_QUESTS, focus = 2, saved = saved, buttonLimit = WIDE})
    local box = state.dqt.box
    local lines = boxLines(state)
    equal(lines[1], "Wolves (Focus)")
    equal(lines[2], "Targets, most wanted first (2)")
    equal(lines[5], "Mob 10 similar", "rows are shared: both targets, then the hit list, newest first")
    contains(lines[#lines], " more: /dqt list shows all")
    equal(box.height <= 235 and box.height > 235 - 15, true, "a long list: the last whole row under Max height")
    local rowsAtDefault = #lines
    box:SetSetting("textSize", 150)
    equal(box.height <= 235 and box.height > 235 - 21, true, "bigger text: still up to Max height")
    equal(box.width, 240)
    equal(boxRows(state)[2].label.font[2], 18, "150% of 12")
    equal(#boxLines(state) < rowsAtDefault, true, "bigger text: fewer rows")
    box:SetSetting("textSize", 100)
    box:SetSetting("height", 400)
    equal(boxRows(state)[2].label.font[2], 12, "a bigger box does not resize the text")
    equal(#boxLines(state) > rowsAtDefault, true, "a bigger box: more rows")
    equal(box.height <= 400, true)
    box:SetSetting("opacity", 50)
    box:ResetSize()
    equal(box:GetSetting("height"), 235)
    equal(box:GetSetting("textSize"), 100)
    equal(box:GetSetting("opacity"), 50, "Reset size keeps opacity")
end)

-- The empty strip: the backdrop frame without an edge.
local function boxStrip(state)
    for _, child in ipairs(state.dqt.box.children) do
        if child.kind == "Frame" and child.backdrop and child.backdrop.bgFile and not child.backdrop.edgeFile then
            return child
        end
    end
end

-- A frame's top, as an offset from the box's top.
local function topOffset(frame)
    return -frame.points[1][5]
end

test("box: the hit list bar sits over its names; it grows and shrinks; the empty strip", function()
    local state = fixture({quests = TWO_QUESTS, focus = 2})
    local box = state.dqt.box
    local top, height = boxTop(state), box.height
    local bar, stripFrame = footerBar(state), boxStrip(state)
    equal(stripFrame.shown, true, "open: the strip shows")
    equal(stripFrame.height, 11, "half a bar")
    equal(stripFrame.backdropColor[1], bar.backdropColor[1], "the bars' fill, no edge, no text")
    -- No hit list names: the quest rows, the bar, then the strip in its section.
    equal(topOffset(stripFrame) > topOffset(bar), true, "no names: the strip under the bar, in its section")
    equal(height, 5 + 21 + 3 + 3 * 15 + 3 * 2 + 11 + 21 + 5, "its content's height")
    state.target = "Goretusk"
    addTarget(state)
    -- With names: the quest rows, the bar (the hit list's title), its names, the strip.
    local name = boxRow(state, "Goretusk")
    local lastTarget = boxRow(state, "Bear")
    equal(topOffset(bar) > lastTarget.offset, true, "the bar under the targets")
    equal(name.offset > topOffset(bar), true, "the name under its bar")
    equal(topOffset(stripFrame) > name.offset, true, "the strip under the names")
    equal(box.height, height + 15 + 3, "one more row (and its gap): it grows")
    equal(math.abs(boxTop(state) - top) < 0.01, true, "the top edge stays")
    footerTitle(state):Click()
    equal(boxRow(state, "Goretusk"), nil, "hidden")
    equal(stripFrame.shown, false, "hidden: no strip")
    equal(box.height, height - 11 - 3, "the bar right under the targets")
    footerTitle(state):Click()
    removeButton(state, "Goretusk"):Click()
    equal(box.height, height, "it shrinks again")
    boxRows(state)[1].fold:Click()
    equal(stripFrame.shown, false, "all folded: no strip")
end)

test("box: a row whose text is cut shows the whole text on mouse-over", function()
    local state = fixture(SILK_RATES)
    state.env.GameTooltip = {}
    local tip = state.env.GameTooltip
    function tip:SetOwner(owner) self.owner = owner end
    function tip:GetOwner() return self.owner end
    function tip:SetText(text) self.text = text end
    function tip:Show() self.shown = true end
    function tip:Hide() self.shown = false end
    local row = boxRow(state, "Giant Tarantula")
    row.scripts.OnEnter(row)
    equal(tip.shown, nil, "not cut: no tooltip")
    row.label.truncated = true
    row.scripts.OnEnter(row)
    equal(tip.shown, true)
    equal(tip.text, "Giant Tarantula · drops Tarantula Silk, 30.3% drop rate")
    row.scripts.OnLeave(row)
    equal(tip.shown, false)
    local unknown = boxRow(state, "Cave Tarantula")
    unknown.label.truncated = true
    unknown.scripts.OnEnter(unknown)
    equal(tip.text, "Cave Tarantula · drops Tarantula Silk, drop rate unknown", "words, not the column's \"-\"")
    equal(unknown.rate.text, "-", "the column keeps the dash")
    local kill = boxRow(state, "Dire Condor")
    kill.label.truncated = true
    kill.scripts.OnEnter(kill)
    equal(tip.text, "Dire Condor · kill objective", "a kill has no drop rate")
    function tip:AddLine(text) self.lines = self.lines or {} self.lines[#self.lines + 1] = text end
    local header = boxRows(state)[1]
    header.scripts.OnEnter(header)
    equal(tip.text, "Dyre's Quest Targeting", "the header's tooltip names the AddOn, cut or not")
    equal(tip.lines[1], "Silk (Focus)", "then the whole header line")
    header.scripts.OnLeave(header)
    equal(tip.shown, false)
end)

test("box: each title folds its part, keeping the top edge; the folds are saved", function()
    local state = fixture({quests = TWO_QUESTS, questie = {}, saved = {added = {{name = "Goretusk"}}}})
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    local box = state.dqt.box
    local folded = state.env.DyresQuestTargetingDB.box.foldedSections
    local top, height = boxTop(state), box.height
    -- The quest's name (the header) folds the quest's part; the hit list stays.
    boxRows(state)[1]:Click()
    equal(folded.quest, true, "saved")
    equal(boxRow(state, "Targets, most wanted first"), nil, "the quest's rows hide")
    equal(boxRow(state, "Objective: Bear slain: 0/2") ~= nil, true, "the objective line stays")
    equal(type(boxRow(state, "Goretusk")), "table", "the hit list stays open")
    equal(box.height < height, true, "it shrinks")
    equal(math.abs(boxTop(state) - top) < 0.01, true, "the top edge stays")
    boxRows(state)[1]:Click()
    equal(folded.quest, nil)
    equal(box.height, height, "open again: its content's height")
    equal(math.abs(boxTop(state) - top) < 0.01, true, "the top edge stays")
    -- A section title folds that section.
    boxRow(state, "Targets, most wanted first"):Click()
    equal(folded.targets, true, "saved")
    equal(box.height < height, true, "a folded section shrinks the box")
    equal(boxRow(state, "Bear kill objective"), nil, "its rows are hidden")
    contains(strip(boxRow(state, "Targets, most wanted first").label.text), "(1)", "the title keeps its count")
    -- "Hit list" in the bar folds the hit list.
    footerTitle(state):Click()
    equal(folded.added, true)
    equal(boxRow(state, "Goretusk"), nil, "the bar's title folds the hit list")
    equal(footerCount(state), "Hit list: 1 (hidden)")
    boxRow(state, "Targets, most wanted first"):Click()
    equal(type(boxRow(state, "Bear kill objective")), "table")
    local again = fixture({quests = TWO_QUESTS, focus = 2,
        saved = {added = {{name = "Goretusk"}}, box = {foldedSections = {targets = true}}}})
    equal(boxRow(again, "Bear kill objective"), nil, "section folds are saved")
end)

test("box: a fold button at the header's right folds and opens, keeping the top edge", function()
    local state = fixture({quests = TWO_QUESTS, focus = 2})
    local header = boxRows(state)[1]
    local fold = header.fold
    equal(fold.kind, "Button")
    equal(fold.mouse, true, "it takes clicks")
    equal(fold.points[1][1], "RIGHT")
    equal(fold.points[1][3], "RIGHT", "at the header's right end")
    equal(fold.width, 17, "the same size as the footer icons")
    local right = header.label.points[#header.label.points]
    equal(right[1], "RIGHT")
    equal(right[2], fold, "the header text stops before the button")
    equal(fold.normalTexture, "Interface\\Buttons\\UI-MinusButton-Up", "open: minus")
    local top, height = boxTop(state), state.dqt.box.height
    local folded = state.env.DyresQuestTargetingDB.box.foldedSections
    folded.targets = true
    fold:Click()
    equal(folded.quest and folded.added, true, "the button folds all")
    equal(#boxLines(state), 1, "the header only")
    equal(state.dqt.box.height < height, true)
    equal(math.abs(boxTop(state) - top) < 0.01, true, "the top edge stays")
    equal(fold.normalTexture, "Interface\\Buttons\\UI-PlusButton-Up", "all folded: plus")
    fold:Click()
    equal(next(folded), nil, "and opens all, the sections too")
    equal(fold.normalTexture, "Interface\\Buttons\\UI-MinusButton-Up")
    equal(state.dqt.box.height, height)
    equal(math.abs(boxTop(state) - top) < 0.01, true)
    -- With only the quest's part folded, the button folds the rest.
    boxRows(state)[1]:Click()
    equal(fold.normalTexture, "Interface\\Buttons\\UI-MinusButton-Up", "the hit list still open: minus")
end)

test("box: two footer icons, bottom right, with tooltips; they drag the box and click safely", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local add, clear = footerIcon(state, "add"), footerIcon(state, "clear")
    equal(add.width, 17, "1.4 text sizes: the mark just under the title's letters")
    equal(clear.points[1][1], "RIGHT", "clear at the footer bar's right end")
    equal(clear.points[1][2], footerBar(state))
    equal(clear.points[1][4], -7, "inset as the fold button")
    equal(add.points[1][1], "LEFT", "add at the left end")
    equal(add.points[1][2], footerBar(state))
    equal(add.points[1][4], 7)
    state.env.GameTooltip = {}
    local tip = state.env.GameTooltip
    function tip:SetOwner(owner) self.owner = owner end
    function tip:GetOwner() return self.owner end
    function tip:SetText(text) self.text = text end
    function tip:Show() self.shown = true end
    function tip:Hide() self.shown = false end
    add.scripts.OnEnter(add)
    equal(tip.text, "Add your target to the hit list. Shift-click to match the exact name. With no target, type a "
        .. "name.")
    add.scripts.OnLeave(add)
    equal(tip.shown, false)
    clear.scripts.OnEnter(clear)
    equal(tip.text, "Clear the hit list.")
    -- The bound keys, one grey line each (Dyre); no key, no line.
    function tip:AddLine(text) self.lines[#self.lines + 1] = text end
    tip.lines = {}
    add.scripts.OnEnter(add)
    equal(#tip.lines, 0, "no key bound: no key line")
    state.bindingKeys.DQT_ADD_TARGET = "SHIFT-A"
    state.bindingKeys.DQT_ADD_TARGET_EXACT = "CTRL-A"
    state.bindingKeys.DQT_CLEAR_HIT_LIST = "SHIFT-C"
    tip.lines = {}
    add.scripts.OnEnter(add)
    equal(tip.lines[1], "Key: Shift-A")
    equal(tip.lines[2], "Exact name key: CTRL-A")
    tip.lines = {}
    clear.scripts.OnEnter(clear)
    equal(tip.lines[1], "Key: Shift-C")
    equal(#tip.lines, 1)
    state.bindingKeys = {}
    -- Ctrl-drag on an icon moves the box, and does not also add.
    state.target = "Goretusk"
    state.env.IsControlKeyDown = function() return true end
    add.scripts.OnMouseDown(add)
    add.scripts.OnDragStart(add)
    equal(state.dqt.box.moving, true, "a drag handle")
    add.scripts.OnDragStop(add)
    add.scripts.OnClick(add, "LeftButton")
    equal(#state.env.DyresQuestTargetingDB.added, 0, "a drag is not a click")
    state.env.IsControlKeyDown = function() return false end
    add.scripts.OnMouseDown(add)
    add:Click()
    equal(state.env.DyresQuestTargetingDB.added[1].name, "Goretusk")
    equal(state.env.DyresQuestTargetingDB.added[1].exact, false, "a click: similar names")
    state.shift = true
    add.scripts.OnMouseDown(add)
    add:Click()
    state.shift = false
    equal(state.env.DyresQuestTargetingDB.added[1].exact, true, "Shift-click: the exact name")
end)

test("box: a footer bar like the header, click-through, with the count; icons follow Text size", function()
    local state = fixture({quests = TWO_QUESTS, questie = {}, saved = {added = {{name = "Goretusk"},
        {name = "Boar"}}}})
    state.questieUtils:FocusObjective(2, 2)
    state.advance()
    local box, bar = state.dqt.box, footerBar(state)
    local header = boxRows(state)[1]
    equal(bar.backdrop.edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border", "the header's rounded inset")
    equal(bar.backdrop.edgeSize, header.backdrop.edgeSize)
    equal(bar.backdropColor[1], header.backdropColor[1], "the same dark fill")
    equal(bar.backdropBorder[4], header.backdropBorder[4], "the same softer gold edge")
    equal(bar.height, header.height, "as tall as the header bar")
    equal(bar.points[1][1], "TOPLEFT", "placed from the top, as the content grows")
    local title = footerTitle(state)
    equal(title.points[1][1], "TOPLEFT", "the hit list's title: the whole bar")
    equal(title.points[1][2], bar)
    equal(title.points[2][1], "BOTTOMRIGHT")
    equal(footerIcon(state, "add").level > title:GetFrameLevel(), true, "the icons above it, so they keep their clicks")
    equal(footerIcon(state, "clear").level > title:GetFrameLevel(), true)
    equal(footerCount(state), "Hit list: 2")
    for _, child in ipairs(bar.children) do
        if child.kind == "FontString" then equal(child.points[1][1], "CENTER", "the count in the middle") end
    end
    state.settings.DQT_BOX_STYLE:SetValue("black")
    equal(bar.backdropColor[1], header.backdropColor[1], "the style colors both bars")
    -- All folded: header, objective, bar, top to bottom, evenly spaced, at each text size.
    header.fold:Click()
    for _, percent in ipairs({80, 100, 150}) do
        box:SetSetting("textSize", percent)
        local size = 12 * percent / 100
        local line = math.floor(size + 3 + 0.5)
        local barHeight = line + 6
        local icon = math.floor(size * 1.4 + 0.5)
        equal(footerIcon(state, "add").width, icon, percent .. "%: the icon follows Text size")
        equal(header.fold.width, icon, percent .. "%: the fold button too")
        equal(icon < barHeight, true, percent .. "%: the icons fit their bar")
        equal(box.height, 5 * 2 + barHeight * 2 + line + 3 * 2, percent .. "%: a compact card")
        local objective = boxRow(state, "Objective:")
        equal(objective.points[1][5], -(5 + barHeight + 3), percent .. "%: one gap under the header")
    end
end)

-- The cursor over the box, at an offset from its top (in the box's units).
local function cursorAt(state, offset)
    local box = state.dqt.box
    local scale = box:GetEffectiveScale()
    local x = box:GetCenter()
    state.cursorX, state.cursorY = x * scale, (box:GetTop() - offset) * scale
end

-- Drags a hit list row and drops it at an offset from the box's top.
local function dragRow(state, name, offset)
    local row = boxRow(state, name)
    row.scripts.OnDragStart(row)
    equal(row.alpha, 0.5, "the dragged row dims")
    equal(type(row.scripts.OnUpdate), "function", "the insertion line follows the cursor while dragging")
    cursorAt(state, offset)
    row.scripts.OnUpdate(row)
    local line
    for _, child in ipairs(state.dqt.box.children) do
        if child.kind == "Texture" and child.height == 2 then line = child end
    end
    local shown = line.shown
    row.scripts.OnDragStop(row)
    equal(line.shown, false, "the insertion line hides on the drop")
    equal(row.scripts.OnUpdate, nil, "no OnUpdate after the drag")
    equal(row.alpha, 1)
    return shown
end

local function hitNames(state)
    local list = {}
    for index = #state.env.DyresQuestTargetingDB.added, 1, -1 do
        list[#list + 1] = state.env.DyresQuestTargetingDB.added[index].name
    end
    return table.concat(list, ",")
end

test("box: drag a hit list row to reorder it; the macro follows the new priority", function()
    -- Saved newest last: the box shows Wolfie, Boar, Goretusk (most wanted first).
    local saved = {added = {{name = "Goretusk"}, {name = "Boar"}, {name = "Wolfie"}}}
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = saved})
    equal(hitNames(state), "Wolfie,Boar,Goretusk")
    local first = boxRow(state, "Wolfie")
    -- Goretusk (3rd) to the top: dropped above the first row's middle.
    equal(dragRow(state, "Goretusk", first.offset + 1), true, "a gold insertion line while over the list")
    equal(hitNames(state), "Goretusk,Wolfie,Boar", "db.added: newest (most wanted) last")
    local macro = state.macro()
    equal(macro:find("/tar Goretusk", 1, true) > macro:find("/tar Boar", 1, true), true,
        "the macro: the most wanted line last, so it wins")
    equal(boxLines(state)[#boxLines(state) - 2], "Goretusk similar")
    -- Wolfie (2nd) to the bottom: below the last row.
    local last = boxRow(state, "Boar")
    dragRow(state, "Wolfie", last.offset + last.height * 1.2)
    equal(hitNames(state), "Goretusk,Boar,Wolfie")
    -- The drop area: the whole box. Above the first name (the bar, the
    -- targets, the header too) is the top; below the last name the bottom.
    local box = state.dqt.box
    local bottom = box.height - 5
    local barTop = topOffset(footerBar(state))
    dragRow(state, "Goretusk", bottom - 1)
    equal(hitNames(state), "Boar,Wolfie,Goretusk", "over the strip, just above the border: the bottom")
    dragRow(state, "Goretusk", barTop + footerBar(state).height + 1)
    equal(hitNames(state), "Goretusk,Boar,Wolfie", "just under the bar: the top")
    dragRow(state, "Wolfie", barTop + 3)
    equal(hitNames(state), "Wolfie,Goretusk,Boar", "on the hit list bar: the top")
    dragRow(state, "Boar", boxRow(state, "Dire Condor").offset + 2)
    equal(hitNames(state), "Boar,Wolfie,Goretusk", "over a target row: the top")
    equal(dragRow(state, "Goretusk", 2), true, "over the header: the insertion line stays at the top")
    equal(hitNames(state), "Goretusk,Boar,Wolfie", "on the header: the top")
    dragRow(state, "Wolfie", box.height - 1)
    equal(hitNames(state), "Goretusk,Boar,Wolfie", "on the bottom border: the bottom")
    equal(dragRow(state, "Boar", -3), false, "above the box: no line")
    equal(hitNames(state), "Goretusk,Boar,Wolfie", "above the box: cancelled")
    -- A drop next to itself changes nothing; a drop off the hit list cancels.
    dragRow(state, "Boar", boxRow(state, "Boar").offset + 2)
    equal(hitNames(state), "Goretusk,Boar,Wolfie")
    local row = boxRow(state, "Boar")
    row.scripts.OnDragStart(row)
    state.cursorX = -1000
    row.scripts.OnDragStop(row)
    equal(hitNames(state), "Goretusk,Boar,Wolfie", "a drop outside the box cancels")
    -- The X still removes.
    removeButton(state, "Boar"):Click()
    equal(hitNames(state), "Goretusk,Wolfie")
end)

-- The quest's own order: rare mobs, loot first, and the player's drag.
local ORDER_DB = {
    quests = {[301] = {objectives = {{{61, nil, 13}, {62, nil, 5}}, nil, {{70, nil, 1}}}}},
    npcs = {[61] = "Marine", [62] = "Sailor", [63] = "First Mate Snellig", [64] = "Anaya"},
    items = {[70] = {name = "Snuffbox", drops = {63}}},
    spawns = {[61] = {[1] = {{1, 1}, {2, 2}, {3, 3}, {4, 4}}}, [62] = {[1] = {{1, 1}, {2, 2}, {3, 3}, {4, 4}}},
        [63] = {[1] = {{5, 5}}}},
}
local CURSED_CREW = {[301] = {title = "The Cursed Crew", objectives = {objective("Marine slain: 0/13"),
    objective("Sailor slain: 0/5"), objective("Snuffbox: 0/1", "item")}}}

local function questTargets(state)
    local names = {}
    for _, line in ipairs(lines(state.macro())) do
        local name = line:match("^/targetexact (.+)$")
        if name then table.insert(names, 1, name) end
    end
    return table.concat(names, ",")
end

test("order: smart target order by default, droppers before kills; off, the quest's own order", function()
    local db = {quests = ORDER_DB.quests, npcs = ORDER_DB.npcs, items = ORDER_DB.items}
    local state = fixture({db = db, focus = 301, quests = CURSED_CREW})
    equal(state.env.DyresQuestTargetingDB.smartOrder, true, "on by default")
    equal(questTargets(state), "First Mate Snellig,Marine,Sailor", "most wanted first: the loot")
    state.settings.DQT_SMART_ORDER:SetValue(false)
    equal(questTargets(state), "Marine,Sailor,First Mate Snellig", "the quest's own order")
    local repaired = fixture({saved = {smartOrder = "yes"}})
    equal(repaired.env.DyresQuestTargetingDB.smartOrder, true, "repaired on load")
end)

test("order: a rare mob (QuestieDB's rank, or one to three spawn points) comes first", function()
    local quests = {[302] = {title = "Pendant", objectives = {objective("Marine slain: 0/8"),
        objective("Anaya slain: 0/1")}}}
    local db = {quests = {[302] = {objectives = {{{61}, {64}}}}}, npcs = ORDER_DB.npcs, items = {},
        spawns = ORDER_DB.spawns, ranks = {[64] = 4}}
    local state = fixture({db = db, focus = 302, quests = quests})
    equal(questTargets(state), "Anaya,Marine", "rank 4 (rare)")
    db.ranks = {}
    db.spawns = {[61] = ORDER_DB.spawns[61], [64] = {[1] = {{1, 1}}, [2] = {{2, 2}}}}
    state = fixture({db = db, focus = 302, quests = quests})
    equal(questTargets(state), "Anaya,Marine", "two spawn points in all")
    db.spawns = {[61] = ORDER_DB.spawns[61]}
    state = fixture({db = db, focus = 302, quests = quests})
    equal(questTargets(state), "Marine,Anaya", "no spawn data: not rare, the quest's order")
    -- A rare kill target comes before the droppers.
    local crew = fixture({db = {quests = ORDER_DB.quests, npcs = ORDER_DB.npcs, items = ORDER_DB.items,
        ranks = {[62] = 4}}, focus = 301, quests = CURSED_CREW})
    equal(questTargets(crew), "Sailor,First Mate Snellig,Marine", "the rare Sailor, then the dropper, then the kills")
    crew.settings.DQT_SMART_ORDER:SetValue(false)
    equal(questTargets(crew), "Marine,Sailor,First Mate Snellig", "off: the quest's own order, rare or not")
end)

test("order: smart order ranks every item's droppers together by drop rate", function()
    local quests = {[303] = {title = "Two items", objectives = {objective("Marine slain: 0/5"),
        objective("Snuffbox: 0/1", "item"), objective("Rum: 0/4", "item")}}}
    local db = {quests = {[303] = {objectives = {{{61}}, nil, {{70}, {71}}}}}, npcs = ORDER_DB.npcs,
        items = {[70] = {name = "Snuffbox", drops = {62, 65}}, [71] = {name = "Rum", drops = {66}}}}
    db.npcs = {[61] = "Marine", [62] = "Sailor", [65] = "Cook", [66] = "Drunk"}
    local state = fixture({db = db, focus = 303, quests = quests,
        questie = {rates = {[70] = {[62] = 5}, [71] = {[66] = 40}}}})
    equal(questTargets(state), "Drunk,Sailor,Cook,Marine",
        "40% (Rum) before 5% (Snuffbox), no known rate after them, then the kill")
    state.settings.DQT_SMART_ORDER:SetValue(false)
    equal(questTargets(state), "Marine,Sailor,Cook,Drunk", "off: objective by objective")
end)

-- The quest target names the box shows, most wanted first.
local function targetRows(state)
    local names = {}
    for _, line in ipairs(boxLines(state)) do
        local name = line:match("^(.-) kill objective") or line:match("^(.-) drops ")
        if name then names[#names + 1] = name end
    end
    return table.concat(names, ",")
end

test("order: drag a target row; the order is saved for that quest and wins over the defaults", function()
    local db = {quests = ORDER_DB.quests, npcs = ORDER_DB.npcs, items = ORDER_DB.items}
    local state = fixture({db = db, focus = 301, quests = CURSED_CREW, saved = {added = {{name = "Goretusk"}}}})
    equal(targetRows(state), "First Mate Snellig,Marine,Sailor")
    -- Sailor (3rd) to the top: dropped above the first target row's middle.
    equal(dragRow(state, "Sailor", boxRow(state, "First Mate Snellig").offset + 1), true, "the insertion line")
    equal(targetRows(state), "Sailor,First Mate Snellig,Marine")
    equal(questTargets(state), "Sailor,First Mate Snellig,Marine", "the macro follows")
    local body = state.macro()
    equal(body:find("/tar Goretusk", 1, true) > body:find("/targetexact Sailor", 1, true), true,
        "the hit list still wins (its line is last)")
    local saved = state.env.DyresQuestTargetingDB.targetOrder["301"]
    equal(table.concat(saved, ","), "Sailor,First Mate Snellig,Marine", "saved by quest ID, most wanted first")
    equal(hitNames(state), "Goretusk", "the hit list is not touched")
    -- The setting does not undo the player's order.
    state.settings.DQT_SMART_ORDER:SetValue(false)
    equal(targetRows(state), "Sailor,First Mate Snellig,Marine", "the player's order wins over the setting")
    -- Marine (3rd) below the last target row; a drop outside the box cancels.
    dragRow(state, "First Mate Snellig", boxRow(state, "Marine").offset + boxRow(state, "Marine").height * 0.9)
    equal(targetRows(state), "Sailor,Marine,First Mate Snellig")
    local row = boxRow(state, "Sailor")
    row.scripts.OnDragStart(row)
    state.cursorX = -1000
    row.scripts.OnDragStop(row)
    equal(targetRows(state), "Sailor,Marine,First Mate Snellig", "cancelled")
    -- A finished objective drops out; the others keep the player's order.
    CURSED_CREW[301].objectives[1] = objective("Marine slain: 13/13", "monster", true)
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(targetRows(state), "Sailor,First Mate Snellig")
    CURSED_CREW[301].objectives[1] = objective("Marine slain: 0/13")
end)

test("order: per character, repaired on load, and pruned when its quest leaves the log", function()
    local repaired = fixture({saved = {targetOrder = {["301"] = {"Marine", "Bad;Name", "marine", 5}, [7] = {"X"},
        ["9"] = "x", ["8"] = {}}}})
    local orders = repaired.env.DyresQuestTargetingDB.targetOrder
    equal(table.concat(orders["301"], ","), "Marine", "bad names and doubles dropped")
    equal(orders[7], nil)
    equal(orders["9"], nil)
    equal(orders["8"], nil, "an empty order is dropped")
    local db = {quests = ORDER_DB.quests, npcs = ORDER_DB.npcs, items = ORDER_DB.items}
    local state = fixture({db = db, focus = 301, quests = CURSED_CREW,
        saved = {targetOrder = {["999"] = {"Gone"}, ["zygor old"] = {"Old"}}}})
    dragRow(state, "Sailor", boxRow(state, "First Mate Snellig").offset + 1)
    orders = state.env.DyresQuestTargetingDB.targetOrder
    equal(orders["999"], nil, "a quest no longer in the log")
    equal(orders["zygor old"], nil, "another guide step")
    equal(orders["301"] ~= nil, true)
    local keys = state.dqt.PROFILE_CHARACTER_KEYS
    if keys then contains(table.concat(keys, ","), "targetOrder") end
end)

test("order: a name left out of the macro can be dragged up into the targets", function()
    local db = {quests = ORDER_DB.quests, npcs = ORDER_DB.npcs, items = ORDER_DB.items}
    local added = {}
    -- Strict order: the hit list (most wanted) fills group 1 first, with room left
    -- for a few of the quest's targets.
    for index = 1, 14 do
        added[#added + 1] = {name = string.format("Very Long Hit List Name For Number %02d", index)}
    end
    -- A limit where the hit list leaves room for some of the quest's targets.
    local state = fixture({db = db, focus = 301, quests = CURSED_CREW, buttonLimit = 1023, maxGroups = 1,
        saved = {added = added,
        box = {height = 600}, startHitListFolded = true}})
    local left = state.dqt.current.dropped
    equal(#left > 0, true, "the button is full")
    local name = left[#left].name
    local row = boxRow(state, name)
    equal(row.drag, "targets", "a left-out row is a target row to drag")
    dragRow(state, name, boxRow(state, "First Mate Snellig").offset + 1)
    equal(state.env.DyresQuestTargetingDB.targetOrder["301"][1], name, "saved most wanted first")
    contains(state.macro(), "/targetexact " .. name, "now on the button")
    for _, target in ipairs(state.dqt.current.dropped) do
        equal(target.name ~= name, true, "no longer left out")
    end
end)

test("order: a target reorder in combat changes the box at once; the macro waits", function()
    local db = {quests = ORDER_DB.quests, npcs = ORDER_DB.npcs, items = ORDER_DB.items}
    local state = fixture({db = db, focus = 301, quests = CURSED_CREW})
    local before = state.macro()
    state.combat = true
    dragRow(state, "Sailor", boxRow(state, "First Mate Snellig").offset + 1)
    equal(targetRows(state), "Sailor,First Mate Snellig,Marine")
    equal(state.last(), "DQT: Moved Sailor in the quest's targets. The target button updates after combat.")
    equal(state.macro(), before, "the macro waits")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(questTargets(state), "Sailor,First Mate Snellig,Marine")
end)


test("box: a reorder in combat changes the list at once; the macro waits", function()
    local saved = {added = {{name = "Goretusk"}, {name = "Boar"}}}
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = saved})
    local before = state.macro()
    state.combat = true
    dragRow(state, "Goretusk", boxRow(state, "Boar").offset + 1)
    equal(hitNames(state), "Goretusk,Boar")
    equal(state.last(), "DQT: Moved Goretusk in your hit list. The target button updates after combat.")
    equal(state.macro(), before, "the macro waits")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    state.advance()
    local macro = state.macro()
    equal(macro:find("/tar Goretusk", 1, true) > macro:find("/tar Boar", 1, true), true)
end)

test("box: Ctrl-drag on the header moves the box while locked; a plain click folds", function()
    local state = fixture({quests = TWO_QUESTS, focus = 2})
    local box, header = state.dqt.box, boxRows(state)[1]
    equal(state.toolkit.IsLocked(), true)
    -- A press, a drag without Ctrl: nothing moves, nothing folds.
    header.scripts.OnMouseDown(header)
    header.scripts.OnDragStart(header)
    equal(box.moving, nil, "locked, no Ctrl: no move")
    -- A press, a drag with Ctrl, a drop somewhere else.
    state.env.IsControlKeyDown = function() return true end
    header.scripts.OnMouseDown(header)
    header.scripts.OnDragStart(header)
    equal(box.moving, true, "locked with Ctrl: it moves")
    box:ClearAllPoints()
    box:SetPoint("CENTER", state.env.UIParent, "BOTTOMLEFT", 300, 300)
    header.scripts.OnDragStop(header)
    header.scripts.OnClick(header)
    equal(state.env.DyresQuestTargetingDB.box.foldedSections.quest, nil, "a drag does not also fold")
    local saved = state.env.DyresQuestTargetingDB.box.position
    equal(math.abs(saved.x - 300) < 1 and math.abs(saved.y - 300) < 1, true, "the free drop is saved")
    state.env.IsControlKeyDown = function() return false end
    header.scripts.OnMouseDown(header)
    header:Click()
    equal(state.env.DyresQuestTargetingDB.box.foldedSections.quest, true, "a plain click folds the quest's part")
end)

test("box: two settings fold the quest's part and the hit list at login", function()
    local defaults = fixture({quests = TWO_QUESTS, focus = 2, realDefaults = true,
        saved = {added = {{name = "Goretusk"}}}})
    local db = defaults.env.DyresQuestTargetingDB
    equal(db.startQuestFolded, false, "the quest's part opens by default")
    equal(db.startHitListFolded, true, "the hit list starts folded by default")
    equal(type(boxRow(defaults, "Targets, most wanted first")), "table")
    equal(boxRow(defaults, "Goretusk"), nil)
    equal(footerCount(defaults), "Hit list: 1 (hidden)")
    equal(defaults.settings.DQT_START_QUEST_FOLDED.default, false)
    equal(defaults.settings.DQT_START_HIT_LIST_FOLDED.default, true)
    local saved = {startQuestFolded = true, startHitListFolded = true, added = {{name = "Goretusk"}},
        box = {foldedSections = {targets = true}}}
    local state = fixture({quests = TWO_QUESTS, focus = 2, saved = saved})
    local folded = state.env.DyresQuestTargetingDB.box.foldedSections
    equal(folded.quest and folded.added, true, "both on: all folded at login")
    equal(#boxLines(state), 1, "the header only")
    local open = fixture({quests = TWO_QUESTS, focus = 2, saved = {startQuestFolded = false,
        startHitListFolded = false, added = {{name = "Goretusk"}},
        box = {foldedSections = {quest = true, added = true, targets = true}}}})
    local openFolds = open.env.DyresQuestTargetingDB.box.foldedSections
    equal(openFolds.quest or openFolds.added, nil, "both off: both open, whatever was saved")
    equal(openFolds.targets, true, "the targets keep their saved fold")
    equal(type(boxRow(open, "Goretusk")), "table")
    local old = fixture({saved = {startFolded = true}, realDefaults = true})
    equal(old.env.DyresQuestTargetingDB.startQuestFolded, true, "a test build's \"Start folded\" becomes the quest's")
    equal(old.env.DyresQuestTargetingDB.startFolded, nil)
end)

test("box: its settings, the show switch, and the off state", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local list = state.registered.initializers
    local heading
    for index, object in ipairs(list) do
        if object.header == "Target Box" then heading = index end
    end
    equal(list[heading + 1].setting.variable, "DQT_SHOW_BOX", "the show switch first")
    equal(list[heading + 1].setting.name, "Show the Target Box")
    equal(list[heading + 2].setting.variable, "DQT_START_QUEST_FOLDED", "then the two fold switches")
    equal(list[heading + 3].setting.variable, "DQT_START_HIT_LIST_FOLDED")
    equal(list[heading + 4].setting.variable, "DQT_BOX_STYLE", "then the style")
    for _, name in ipairs({"WIDTH", "HEIGHT", "TEXTSIZE", "OPACITY"}) do
        equal(type(state.settings["DYRE_DYRESQUESTTARGETING_BOX_" .. name]), "table", name)
    end
    equal(state.settings.DYRE_DYRESQUESTTARGETING_BOX_TEXTSIZE.name, "Text size", "no \"(%)\": the value shows it")
    equal(state.settings.DYRE_DYRESQUESTTARGETING_BOX_SCALE, nil, "no Size: it scaled the text too")
    equal(state.settings.DYRE_DYRESQUESTTARGETING_BOX_LINES, nil, "rows follow the height and text size")
    for _, object in ipairs(list) do
        equal(object.button, nil, "no Reset rows (author, 2026-11-28: the sliders' default ticks serve)")
    end
    equal(state.settings.DYRE_DYRESQUESTTARGETING_BOX_WIDTH.default, 240, "each slider keeps its default")
    equal(state.settings.DYRE_DYRESQUESTTARGETING_BOX_HEIGHT.name, "Max height")
    state.settings.DYRE_DYRESQUESTTARGETING_BOX_WIDTH:SetValue(300)
    equal(state.dqt.box:GetSetting("width"), 300, "the slider sizes the box")
    state.settings.DYRE_DYRESQUESTTARGETING_BOX_OPACITY:SetValue(50)
    equal(state.dqt.box.alpha, 0.5, "opacity fades the whole box")
    state.settings.DQT_SHOW_BOX:SetValue(false)
    equal(state.dqt.box.shown, false)
    state.toolkit.Unlock()
    equal(state.dqt.box.shown, false, "off: hidden, also unlocked")
    state.toolkit.Lock()
    state.settings.DQT_SHOW_BOX:SetValue(true)
    equal(state.dqt.box.shown, true)
    state.slash("off")
    equal(state.dqt.box.shown, false, "DQT off: hidden")
    state.toolkit.Unlock()
    contains(boxLines(state)[1], "Targeting off: /dqt on turns it back on")
end)

test("box: /dqt unlock and lock ask the toolkit, /dqt reset_box puts the box back, on and off stay", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local box = state.dqt.box
    state.clear()
    state.slash("unlock")
    equal(state.toolkit.IsLocked(), false)
    equal(#state.messages, 1, "one line, the toolkit's")
    contains(state.messages[1], "Dyre: ")
    equal(box.dyre.mover.shown, true, "the box's outline follows")
    state.clear()
    state.slash("LOCK")
    equal(state.toolkit.IsLocked(), true)
    equal(#state.messages, 1)
    contains(state.messages[1], "Dyre: ")
    equal(box.dyre.mover.shown, false)
    box.dyre.store.position = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 100, y = 100}
    state.slash("reset_box")
    equal(box.dyre.store.position, nil, "the saved place is gone")
    equal(box.points[1][1], "TOPRIGHT", "back in its first place")
    equal(state.last(), "DQT: The Target Box is back in its first place.")
    state.slash("off")
    equal(state.env.DyresQuestTargetingDB.enabled, false, "/dqt off is still the macro switch")
    equal(state.toolkit.IsLocked(), true)
    state.slash("on")
    equal(state.env.DyresQuestTargetingDB.enabled, true)
    local old = fixture({oldToolkit = true})
    old.slash("unlock")
    contains(old.last(), "needs Dyre's Toolkit 2.0 or later")
end)

local TOOLKIT_HINT = "The Target Box needs Dyre's Toolkit 2.0 or later"

test("toolkit: the TOC lists it as optional and nests under it; Box.lua loads before Options.lua", function()
    local state = fixture()
    equal(state.toc.Dependencies, nil, "no Dependencies line: DQT loads without it and says what to install")
    contains(state.toc.OptionalDeps, "DyresToolkit")
    contains(state.toc.OptionalDeps, "QuestieDB")
    equal(state.toc.Group, "DyresToolkit")
    local text = assert(io.open(ADDON .. ".toc")):read("*a")
    contains(text, "Macro.lua\nBox.lua\nOptions.lua")
end)

test("toolkit: the settings page sits under Dyre's AddOns and DQT joins its menu", function()
    local state = fixture()
    equal(state.registered.name, "Quest Targeting", "the toolkit says \"Dyre's \" once, in its heading")
    equal(state.registered.parent, state.home)
    equal(state.home.name, "Dyre's AddOns")
    local heading
    for index, object in ipairs(state.registered.initializers) do
        if object.header == "Integrations" then heading = index end
    end
    equal(type(heading), "number", "the Integrations heading is on the toolkit's page")
    local member
    for _, info in ipairs(state.toolkit.AddOns()) do
        if info.addon == ADDON then member = info end
    end
    equal(member.title, "Dyre's Quest Targeting")
    member.openSettings()
    equal(state.opened, state.registered:GetID())
    state.opened = nil
    state.slash("")
    equal(state.opened, state.registered:GetID(), "/dqt opens DQT's own page")
    equal(state.said(TOOLKIT_HINT), false, "no hint with the toolkit")
end)

test("toolkit: without Dyre's Toolkit 2, the button's key works, with its own page, no box, and one hint", function()
    for _, options in ipairs({{noToolkit = true}, {oldToolkit = true}}) do
        options.quests, options.focus = CONDOR_QUEST, 101
        local state = fixture(options)
        equal(state.registered.name, PAGE)
        equal(state.registered.parent, nil, "a top-level page")
        equal(state.dqt.box, nil, "no box")
        contains(state.macro(), "/targetexact Dire Condor")
        local count = 0
        for _, message in ipairs(state.messages) do
            if message:find(TOOLKIT_HINT, 1, true) then count = count + 1 end
        end
        equal(count, 1)
        contains(state.messages[3], "install or update it from CurseForge")
        state.clear()
        state.emit("PLAYER_ENTERING_WORLD")
        state.advance()
        equal(state.said(TOOLKIT_HINT), false, "said at login only")
    end
end)

test("toolkit: the loaded toolkit offers contract 2 and every function DQT calls", function()
    local state = fixture()
    local toolkit = state.toolkit.RequireContract(2)
    equal(type(toolkit), "table", "contract 2")
    for _, name in ipairs({"RegisterAddOn", "RegisterSettingsCategory", "CreateWidget", "AddWidgetSettings",
            "ResetWidgets", "Widgets", "Unlock", "Lock", "IsLocked", "AddOns"}) do
        equal(type(toolkit[name]), "function", name)
    end
    equal(type(state.dqt.box.SetContentSize), "function", "widgets have SetContentSize")
    equal(type(state.dqt.box.AddDragHandle), "function", "and AddDragHandle")
end)

test("a clash on /dqt is reported, with the backup command", function()
    local globals = {SLASH_OTHER1 = "/dqt"}
    local state = fixture({slashCmdList = {OTHER = function() end}, globals = globals})
    equal(state.said("Another AddOn (OTHER) also uses /dqt. Use /questtargeting instead."), true)
end)

test("without the settings API, /dqt options explains", function()
    local state = fixture({noSettings = true})
    state.slash("options")
    contains(state.last(), "settings page is unavailable")
end)

test("objective names come from English kill text in either order", function()
    local state = fixture()
    local name = state.dqt.ObjectiveName
    equal(name("Dire Condor slain: 0/8"), "Dire Condor")
    equal(name("0/8 Dire Condor slain"), "Dire Condor")
    equal(name("Defias Bandit killed: 1/10"), "Defias Bandit")
    equal(name("Kill the Ogre"), "Kill the Ogre")
    local hidden = secret()
    state.secrets[hidden] = true
    equal(name(hidden), nil)
end)

-- The client's own formats (Ketho/BlizzardInterfaceResources GlobalStrings).
local FRENCH = {QUEST_MONSTERS_KILLED = "%1$s\194\160: %2$d/%3$d |4personnage tué:personnages tués;",
    QUEST_OBJECTS_FOUND = "%1$s\194\160: %2$d/%3$d"}

test("objective names come from the client's French kill text", function()
    local state = fixture({globals = FRENCH})
    local name = state.dqt.ObjectiveName
    equal(name("Condor des falaises\194\160: 0/8 personnages tués"), "Condor des falaises")
    equal(name("Condor des falaises\194\160: 1/1 personnage tué"), "Condor des falaises")
    equal(name("Tarentule : 2/5 personnages tués"), "Tarentule", "a plain space too")
    equal(name("Pierre de lune\194\160: 0/1"), "Pierre de lune", "the objects format")
    equal(name("Tuer l'ogre"), "Tuer l'ogre", "text in no format stays as it is")
    equal(name("0/8 Dire Condor slain"), "Dire Condor", "the English fallback still works")
    local classic = fixture({globals = {QUEST_MONSTERS_KILLED = "%s tué\194\160: %d/%d",
        QUEST_OBJECTS_FOUND = "%s : %d/%d"}})
    equal(classic.dqt.ObjectiveName("Condor (élite) tué\194\160: 0/8"), "Condor (élite)",
        "Classic's French format, pattern characters escaped")
    local english = fixture({globals = {QUEST_MONSTERS_KILLED = "%2$d/%3$d %1$s slain",
        QUEST_OBJECTS_FOUND = "%2$d/%3$d %1$s"}})
    equal(english.dqt.ObjectiveName("0/8 Dire Condor slain"), "Dire Condor")
    equal(english.dqt.ObjectiveName("Dire Condor slain: 0/8"), "Dire Condor", "Classic text, by the fallback")
end)

test("a French kill objective targets its mob without QuestieDB", function()
    local globals = {QUEST_MONSTERS_KILLED = FRENCH.QUEST_MONSTERS_KILLED, QUEST_OBJECTS_FOUND = FRENCH.QUEST_OBJECTS_FOUND}
    local quests = {[101] = {title = "La chasse au condor", objectives = {
        objective("Condor des falaises\194\160: 0/8 personnages tués")}}}
    local state = fixture({quests = quests, focus = 101, globals = globals})
    contains(state.macro(), "/targetexact Condor des falaises\n")
end)

-- A Zygor goal: its status through GetStatus, as Goal:GetStatus answers.
local function zgoal(fields, status)
    fields.fakeStatus = status or "incomplete"
    function fields:GetStatus() return self.fakeStatus end
    return fields
end

local function zstep(num, goals)
    return {num = num, goals = goals}
end

-- Each name's line comes after the one before it in the macro.
local function inOrder(body, names)
    local last = 0
    for _, name in ipairs(names) do
        local at = body:find("/targetexact " .. name .. "\n", 1, true)
        equal(at ~= nil, true, name .. " is in the macro")
        equal(at > last, true, name .. " comes after the name before it")
        last = at
    end
end

local function zygorStepThree()
    return zstep(3, {
        zgoal({action = "talk", npc = "Marshal McBride", npcid = 197}, "passive"),
        zgoal({action = "kill", target = "Gnoll Runt", targetid = 40, questid = 2}),
        zgoal({action = "kill", targets = {{"Timber Wolf", 69}, {"Young Wolf", 299}}}, "passive"),
        zgoal({action = "collect", mobs = {{name = "Forest Spider", id = 30, pl = false}}}),
        zgoal({action = "avoid", mobs = {{name = "Hogger", id = 448, pl = false}}}),
        zgoal({action = "kill", target = "Done Mob"}, "complete"),
        zgoal({action = "kill", target = "Hidden Mob"}, "hidden"),
        zgoal({action = "kill", target = "Defias Thugs", targetid = 38, plural = true}),
    })
end

local ZYGOR_STICKY = zstep(9, {zgoal({action = "kill", target = "Gnoll Runt"}),
    zgoal({action = "kill", target = "Sticky Boar"})})

test("zygor: the step's open goals and its sticky steps become /targetexact lines, the sticky step's first goal last", function()
    local state = fixture({quests = TWO_QUESTS, questie = {focus = 1}, buttonLimit = WIDE,
        zygor = {step = zygorStepThree(), stickies = {ZYGOR_STICKY}}})
    local body = state.macro()
    inOrder(body, {"Forest Spider", "Timber Wolf", "Young Wolf", "Marshal McBride", "Sticky Boar", "Gnoll Runt"})
    local _, count = body:gsub("Gnoll Runt", "")
    equal(count, 1, "a name on two steps is one line, at its most important place")
    for _, name in ipairs({"Hogger", "Done Mob", "Hidden Mob", "Defias"}) do
        lacks(body, name, "avoid, complete, hidden, and a plural name without QuestieDB are left out")
    end
    lacks(body, "/targetexact Boar", "Zygor's step wins over Questie's focus at login")
    local lines = boxLines(state)
    equal(lines[1], "Wolves (Zygor)", "the step's first open quest, and the source")
    equal(lines[2], "Zygor: step 3 of Elwynn Forest (1-13)")
    equal(boxRow(state, "Marshal McBride talk to") ~= nil, true)
    state.slash("list")
    equal(state.said("Focused quest: Wolves (Zygor's step 3 of Elwynn Forest (1-13))"), true)
    equal(state.said("Marshal McBride (talk to)"), true)
    state.slash("add Hogger")
    inOrder(state.macro(), {"Marshal McBride"})
    contains(state.macro(), "/tar Hogger\n/tm ", "the hit list still goes last")
end)

test("zygor: a plural name is QuestieDB's name for its NPC; raw status fields count too", function()
    local db = {quests = {}, items = {}, npcs = {[38] = "Defias Thug"}}
    local step = zstep(5, {{action = "kill", target = "Defias Thugs", targetid = 38, plural = true,
        status = "incomplete"}, {action = "talk", npc = "Old Done", status = "complete"}})
    local state = fixture({quests = TWO_QUESTS, db = db, zygor = {step = step}})
    contains(state.macro(), "/targetexact Defias Thug\n")
    lacks(state.macro(), "Thugs")
    lacks(state.macro(), "Old Done")
    equal(boxLines(state)[1], "Guide step 5 of Elwynn Forest (1-13) (Zygor)", "no quest in the step")
end)

test("zygor: names come in the client's language, as Zygor targets them", function()
    local db = {quests = {}, items = {}, npcs = {[38] = "Defias Thug"}}
    local step = zstep(6, {
        zgoal({action = "talk", npc = "Auld Stonespire", npcid = 4451}, "passive"),
        zgoal({action = "kill", target = "Defias Thugs", targetid = 38, plural = true}),
        zgoal({action = "kill", targets = {{"Timber Wolf", 69}, {"Young Wolf", 299}}}),
        zgoal({action = "collect", mobs = {{name = "Forest Spider", id = 30, pl = false}}}),
        zgoal({action = "talk", npc = "No Id Guard"}, "passive"),
    })
    local state = fixture({quests = TWO_QUESTS, db = db, buttonLimit = WIDE, zygor = {step = step,
        translated = {[4451] = "Auld Pierre-Haute", [38] = "Malandrin défias", [69] = "Loup des bois",
            [30] = "Araignée forestière"}}})
    local body = state.macro()
    for _, name in ipairs({"Auld Pierre-Haute", "Malandrin défias", "Loup des bois", "Araignée forestière"}) do
        contains(body, name, "the translated name")
    end
    for _, name in ipairs({"Auld Stonespire", "Defias Thug", "Timber Wolf", "Forest Spider"}) do
        lacks(body, name, "not the guide's English name")
    end
    contains(body, "Young Wolf", "a name Zygor cannot translate keeps the guide's name")
    contains(body, "No Id Guard", "a goal with no NPC ID keeps the guide's name")
    -- Zygor without its translation for an NPC: the client's own name.
    local other = fixture({quests = TWO_QUESTS, db = db, buttonLimit = WIDE, clientNames = {[299] = "Jeune loup"},
        zygor = {step = step, translated = {}}})
    contains(other.macro(), "Jeune loup", "the client's name when Zygor has none")
    contains(other.macro(), "Auld Stonespire", "neither knows it: the guide's name")
end)

test("zygor: a Retrieving name or an error in Zygor's lookup is no translation", function()
    local db = {quests = {}, items = {}, npcs = {}}
    local step = zstep(6, {
        zgoal({action = "talk", npc = "Auld Stonespire", npcid = 4451}, "passive"),
        zgoal({action = "kill", targets = {{"Timber Wolf", 69}, {"Young Wolf", 299}}}),
    })
    local state = fixture({quests = TWO_QUESTS, db = db, buttonLimit = WIDE, clientNames = {[299] = "Jeune loup"},
        zygor = {step = step, translated = {[4451] = "Retrieving data", [69] = "Retrieving item information",
            [299] = "!error"}}})
    local body = state.macro()
    lacks(body, "Retrieving", "a name the client has not loaded is not a name")
    contains(body, "Auld Stonespire", "the guide's name instead")
    contains(body, "Timber Wolf", "the guide's name instead")
    contains(body, "Jeune loup", "an error in Zygor's lookup: the client's name")
end)

test("zygor: the latest focus wins among Zygor, Questie, and the game", function()
    local state = fixture({quests = THREE_QUESTS, questie = {}, zygor = {step = zygorStepThree()}})
    contains(state.macro(), "/targetexact Marshal McBride", "Zygor's step at login")
    state.questieUtils:FocusQuest(1)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "focusing in Questie's tracker wins")
    lacks(state.macro(), "Gnoll")
    state.zygorSend("ZGV_GOAL_PROGRESS", 3, 2)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "goal progress is not a focus change")
    state.clear()
    local four = zstep(4, {zgoal({action = "kill", target = "Murloc Forager", questid = 2}),
        zgoal({action = "kill", target = "Murloc Streamrunner", questid = 2})})
    state.zygorStep(four, nil, true)
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "a new step wins, also with Zygor's own game focus")
    lacks(state.macro(), "Boar")
    state.env.C_SuperTrack.SetSuperTrackedQuestID(0)
    state.env.C_SuperTrack.SetSuperTrackedQuestID(2)
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "a game focus on the step's quest keeps Zygor's")
    equal(state.said("Focused quest changed via Zygor (Wolves), targeting updated to Murloc Forager."), true)
    state.clear()
    four.goals[2].fakeStatus = "complete"
    state.zygorSend("ZGV_GOAL_COMPLETED", 4, 2)
    state.advance()
    lacks(state.macro(), "Streamrunner")
    equal(state.said("Murloc Streamrunner removed: Quest Wolves objective completed."), true)
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "focusing another quest in the game wins")
    state.zygorSend("ZGV_STEP_CHANGED", 4)
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "the same step again (Zygor's sticky update) is no change")
end)

test("zygor: a step that names no one, the switch off, and a step while the world loads", function()
    local state = fixture({quests = TWO_QUESTS, questie = {focus = 1}, zygor = {step = zygorStepThree()}})
    equal(state.env.DyresQuestTargetingDB.zygorFocus, true, "on by default")
    state.zygorStep(zstep(6, {zgoal({action = "goto"}), zgoal({action = "text"})}))
    state.advance()
    contains(state.macro(), "/targetexact Boar", "a travel step leaves the quest focus in charge")
    state.zygorStep(zygorStepThree())
    state.advance()
    contains(state.macro(), "/targetexact Gnoll Runt")
    state.settings.DQT_ZYGOR_FOCUS:SetValue(false)
    contains(state.macro(), "/targetexact Boar", "off: Zygor's step is ignored")
    state.settings.DQT_ZYGOR_FOCUS:SetValue(true)
    state.questieUtils:FocusQuest(1)
    state.advance()
    state.emit("PLAYER_LEAVING_WORLD")
    state.zygorStep(zstep(7, {zgoal({action = "kill", target = "Loading Mob"})}))
    state.emit("PLAYER_ENTERING_WORLD")
    state.advance(3)
    contains(state.macro(), "/targetexact Boar", "a step Zygor restores while the world loads is no change")
end)

test("zygor: changed or missing fields fall back to the quest focus; the setting is greyed out without it", function()
    local broken = fixture({quests = TWO_QUESTS, focus = 1, zygor = {step = "broken", stickies = 5}})
    contains(broken.macro(), "/targetexact Boar")
    broken.zygor.CurrentStep = {num = "x", goals = {"goal", 7, {action = "kill", target = 5},
        {action = "kill", targets = "none"}, {action = "from", mobs = {"bad", {name = {}}}},
        {action = "kill", target = "No Status"}, {action = "talk", npc = "Bad;Name", status = "incomplete"}}}
    broken.zygor.CurrentStickies = {"sticky", {goals = 3}}
    broken.zygorSend("ZGV_STEP_CHANGED", 1)
    broken.advance()
    contains(broken.macro(), "/targetexact Boar", "nothing usable: the quest focus")
    local none = fixture({quests = TWO_QUESTS, focus = 1, saved = {zygorFocus = true}})
    equal(settingRow(none, "DQT_ZYGOR_FOCUS"):Enabled(), false, "greyed out without Zygor")
    contains(settingRow(none, "DQT_ZYGOR_FOCUS").tooltip, "Needs Zygor Guides Viewer: greyed out")
    equal(none.env.DyresQuestTargetingDB.zygorFocus, true, "the saved value stays")
    local silent = fixture({quests = TWO_QUESTS, focus = 1, zygor = {step = zygorStepThree(), noMessages = true}})
    equal(settingRow(silent, "DQT_ZYGOR_FOCUS"):Enabled(), false, "without its message handlers")
    local zygor = fixture({quests = TWO_QUESTS, focus = 1, zygor = {}})
    equal(settingRow(zygor, "DQT_ZYGOR_FOCUS"):Enabled(), true)
end)

-- A RestedXP step: its number and elements (as its .mob, .target, .unitscan,
-- .complete, .turnin, .accept tags leave them).
local function rstep(index, elements, sticky)
    return {index = index, elements = elements, sticky = sticky, active = true}
end

local RXP_DB = {items = {[60] = {name = "Wolf Fang", drops = {41}}}, npcs = {[40] = "Gnoll Runt", [41] = "Timber Wolf",
    [42] = "Zenn Foulhoof", [43] = "Tenaron Stormgrip", [70] = "Name From ID"},
    quests = {[2] = {objectives = {{{40, "Gnoll Runt slain"}}, nil, {{60}}}, finishedBy = {{42}}, startedBy = {{43}}}}}
local RXP_SPAWNS = {[40] = {name = "Gnoll Runt", at = {10, 20}, zone = 141, far = 50},
    [41] = {name = "Timber Wolf", at = {30, 40}, zone = 141, far = 5},
    [42] = {name = "Zenn Foulhoof", at = {50, 60}, zone = 141, far = 9},
    [43] = {name = "Tenaron Stormgrip", at = {70, 80}, zone = 141, far = 7}}

test("guides: in smart mode a guide step's rare mobs come first; off, the guide's order", function()
    local rare = {quests = RXP_DB.quests, items = RXP_DB.items, npcs = RXP_DB.npcs, ranks = {[42] = 4}}
    local state = fixture({quests = TWO_QUESTS, questie = {focus = 1}, db = rare, buttonLimit = WIDE,
        rxp = {steps = {rstep(1, {{mobs = {"Sticky Spider"}}}), rstep(3, {{questId = 2}, {mobs = {"Gnoll Runt"}},
            {targets = {"Zenn Foulhoof"}}})}}})
    inOrder(state.macro(), {"Gnoll Runt", "Sticky Spider", "Zenn Foulhoof"})
    state.settings.DQT_SMART_ORDER:SetValue(false)
    inOrder(state.macro(), {"Zenn Foulhoof", "Gnoll Runt", "Sticky Spider"})
    local zygor = fixture({quests = TWO_QUESTS, questie = {focus = 1}, zygor = {step = zygorStepThree()},
        buttonLimit = WIDE, db = {quests = {}, items = {}, npcs = {[69] = "Timber Wolf"}, ranks = {[69] = 4}}})
    inOrder(zygor.macro(), {"Forest Spider", "Young Wolf", "Gnoll Runt", "Marshal McBride", "Timber Wolf"})
end)

local function rxpStepThree()
    return rstep(3, {{questId = 2}, {mobs = {"Gnoll Runt"}}, {unitscan = {"Rare Boar"}},
        {targets = {"Zenn Foulhoof", "70"}}, {mobs = nil, parent = {completed = true}}})
end

test("rxp: the active steps' tags become /targetexact lines, the sticky steps last (most wanted)", function()
    local sticky = rstep(1, {{mobs = {"Sticky Spider", "Gnoll Runt"}}})
    local state = fixture({quests = TWO_QUESTS, questie = {focus = 1}, db = RXP_DB, buttonLimit = WIDE,
        rxp = {steps = {sticky, rxpStepThree()}}})
    inOrder(state.macro(), {"Zenn Foulhoof", "Name From ID", "Rare Boar", "Sticky Spider", "Gnoll Runt"})
    local _, count = state.macro():gsub("Gnoll Runt", "")
    equal(count, 1, "one line per name, at its most important place")
    lacks(state.macro(), "/targetexact Boar", "RestedXP's step wins at login, over Questie's focus")
    lacks(state.macro(), "/targetexact 70", "a bare ID is QuestieDB's name")
    local lines = boxLines(state)
    equal(lines[1], "Wolves (RestedXP)")
    equal(lines[2], "RestedXP: step 3 of 1-10 Teldrassil")
    equal(boxRow(state, "Zenn Foulhoof talk to") ~= nil, true)
    state.slash("list")
    equal(state.said("Focused quest: Wolves (RestedXP's step 3 of 1-10 Teldrassil)"), true)
    state.clear()
    state.slash("debug")
    equal(state.said("debug RestedXP: step 1-10 Teldrassil#3, 2 active"), true)
    local bare = fixture({quests = TWO_QUESTS, rxp = {steps = {rstep(4, {{mobs = {"99"}}, {targets = {"Named"}}})}}})
    lacks(bare.macro(), "99", "a bare ID without QuestieDB is left out")
    contains(bare.macro(), "/targetexact Named")
    equal(boxLines(bare)[1], "Guide step 4 of 1-10 Teldrassil (RestedXP)", "no quest in the step")
end)

test("rxp: a new step wins; progress does not; its own game focus does not; a finished + tag leaves", function()
    local mobTag = {mobs = {"Gnoll Runt"}, parent = {completed = false}}
    local three = rstep(3, {{questId = 2}, mobTag, {targets = {"Zenn Foulhoof"}}})
    local state = fixture({quests = THREE_QUESTS, questie = {}, rxp = {steps = {three}}})
    contains(state.macro(), "/targetexact Gnoll Runt", "at login")
    equal(state.unitListUpdates, 0)
    state.questieUtils:FocusQuest(1)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "focusing in Questie's tracker wins")
    state.env.C_SuperTrack.SetSuperTrackedQuestID(2)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "RestedXP's own game focus on its quest does not beat Questie's")
    state.rxp.targeting:UpdateUnitList()
    state.advance()
    contains(state.macro(), "/targetexact Boar", "the same step again is no change")
    state.clear()
    state.rxpSteps({rstep(4, {{questId = 2}, {mobs = {"Murloc Forager"}}})})
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "a new step wins, through the hook")
    equal(state.said("Focused quest changed via RestedXP (Wolves), targeting updated to Murloc Forager."), true)
    state.env.C_SuperTrack.SetSuperTrackedQuestID(0)
    state.env.C_SuperTrack.SetSuperTrackedQuestID(2)
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "a game focus on the step's quest keeps RestedXP's")
    state.env.C_SuperTrack.SetSuperTrackedQuestID(3)
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "focusing another quest in the game wins")
    state.clear()
    state.rxpSteps({three})
    state.advance()
    contains(state.macro(), "/targetexact Gnoll Runt")
    mobTag.mobs = nil
    state.rxp.targeting:UpdateUnitList()
    state.advance()
    lacks(state.macro(), "Gnoll")
    equal(state.said("Gnoll Runt removed: Quest Wolves objective completed."), true)
end)

test("rxp: a step that names no one, the switch off, a step while the world loads, changed fields", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, rxp = {steps = {rxpStepThree()}}})
    equal(state.env.DyresQuestTargetingDB.rxpFocus, true, "on by default")
    state.rxpSteps({rstep(5, {{text = "Go north"}})})
    state.advance()
    contains(state.macro(), "/targetexact Boar", "no one named: the quest focus")
    state.rxpSteps({rxpStepThree()})
    state.advance()
    contains(state.macro(), "/targetexact Gnoll Runt")
    state.settings.DQT_RXP_FOCUS:SetValue(false)
    contains(state.macro(), "/targetexact Boar", "off: ignored")
    state.settings.DQT_RXP_FOCUS:SetValue(true)
    contains(state.macro(), "/targetexact Gnoll Runt", "on again: still the latest")
    state.env.C_SuperTrack.SetSuperTrackedQuestID(2)
    state.advance()
    contains(state.macro(), "/targetexact Gnoll Runt", "its own quest does not beat it")
    state.env.C_SuperTrack.SetSuperTrackedQuestID(1)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "another quest does")
    local quest = fixture({quests = THREE_QUESTS, focus = 1, rxp = {steps = {rxpStepThree()}}})
    quest.env.C_SuperTrack.SetSuperTrackedQuestID(3)
    quest.advance()
    contains(quest.macro(), "/targetexact Kobold")
    quest.emit("PLAYER_LEAVING_WORLD")
    quest.rxpSteps({rstep(7, {{mobs = {"Loading Mob"}}})})
    quest.emit("PLAYER_ENTERING_WORLD")
    quest.advance(3)
    contains(quest.macro(), "/targetexact Kobold", "a step restored while the world loads is no change")
    local broken = fixture({quests = TWO_QUESTS, focus = 1, rxp = {steps = {"step", 5, {index = 1, elements = "none"},
        rstep(2, {"element", {mobs = "none"}, {mobs = {7, {}}}, {targets = {"Bad;Name"}}, {questId = "x"}})}}})
    contains(broken.macro(), "/targetexact Boar", "nothing usable: the quest focus")
    broken.rxp.RXPFrame.activeSteps = "gone"
    broken.emit("QUEST_LOG_UPDATE")
    broken.advance()
    contains(broken.macro(), "/targetexact Boar")
    broken.rxp.RXPFrame = nil
    broken.emit("QUEST_LOG_UPDATE")
    broken.advance()
    contains(broken.macro(), "/targetexact Boar")
end)

test("rxp: the setting is greyed out without it, and without its fields; it hooks only what exists", function()
    local none = fixture({quests = TWO_QUESTS, focus = 1, saved = {rxpFocus = true}})
    equal(settingRow(none, "DQT_RXP_FOCUS"):Enabled(), false, "no RestedXP")
    contains(settingRow(none, "DQT_RXP_FOCUS").tooltip, "Needs RestedXP: greyed out")
    equal(none.env.DyresQuestTargetingDB.rxpFocus, true, "the saved value stays")
    local noFrame = fixture({quests = TWO_QUESTS, focus = 1, rxp = {noFrame = true}})
    equal(settingRow(noFrame, "DQT_RXP_FOCUS"):Enabled(), false)
    local rxp = fixture({quests = TWO_QUESTS, focus = 1, rxp = {}})
    equal(settingRow(rxp, "DQT_RXP_FOCUS"):Enabled(), true)
    equal(rxp.dqt.HookRxp(function() end), true)
    rxp.rxp.targeting.UpdateUnitList = nil
    equal(rxp.dqt.HookRxp(function() end), false)
    local macro = {name = "RXPTargeting", icon = 1, body = "/run RXP"}
    local leftAlone = fixture({quests = TWO_QUESTS, characterMacros = {macro}, rxp = {steps = {rxpStepThree()}}})
    equal(macro.body, "/run RXP", "RestedXP's own macro is left alone")
    contains(leftAlone.macro(), "/targetexact Gnoll Runt")
end)

test("rxp: with Zygor too, Zygor's step wins at login, then the latest new step", function()
    local state = fixture({quests = TWO_QUESTS, zygor = {step = zstep(3, {zgoal({action = "kill", target = "Zygor Mob"})})},
        rxp = {steps = {rstep(3, {{mobs = {"RestedXP Mob"}}})}}})
    contains(state.macro(), "/targetexact Zygor Mob")
    lacks(state.macro(), "RestedXP Mob")
    state.rxpSteps({rstep(4, {{mobs = {"New RestedXP Mob"}}})})
    state.advance()
    contains(state.macro(), "/targetexact New RestedXP Mob")
    state.zygorStep(zstep(4, {zgoal({action = "kill", target = "New Zygor Mob"})}))
    state.advance()
    contains(state.macro(), "/targetexact New Zygor Mob")
    local only = fixture({quests = TWO_QUESTS, zygor = {step = zstep(3, {zgoal({action = "goto"})})},
        rxp = {steps = {rstep(3, {{mobs = {"RestedXP Mob"}}})}}})
    contains(only.macro(), "/targetexact RestedXP Mob", "Zygor names no one: RestedXP's")
end)

test("oxp: OpenXP's step drives the macro as RestedXP's, with its own setting and name", function()
    local state = fixture({quests = THREE_QUESTS, focus = 1, db = RXP_DB, oxp = {steps = {rxpStepThree()}}})
    equal(state.env.DyresQuestTargetingDB.oxpFocus, true, "on by default")
    equal(state.dqt.OxpAvailable(), true)
    equal(state.dqt.RxpAvailable(), false, "RestedXP itself is not loaded")
    contains(state.macro(), "/targetexact Gnoll Runt", "its step at login")
    equal(boxLines(state)[1], "Wolves (OpenXP)")
    equal(boxLines(state)[2], "OpenXP: step 3 of 21-30 Ashenvale")
    equal(settingRow(state, "DQT_RXP_FOCUS"):Enabled(), false, "the RestedXP switch stays greyed")
    equal(settingRow(state, "DQT_OXP_FOCUS"):Enabled(), true)
    state.clear()
    state.oxpSteps({rstep(4, {{questId = 2}, {mobs = {"Murloc Forager"}}})})
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "a new step wins, through the hook")
    equal(state.said("Focused quest changed via OpenXP (Wolves), targeting updated to Murloc Forager."), true)
    state.env.C_SuperTrack.SetSuperTrackedQuestID(2)
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "its own game focus on the step's quest changes nothing")
    state.settings.DQT_OXP_FOCUS:SetValue(false)
    contains(state.macro(), "/targetexact Wolf", "off: ignored, the game's focus (Wolves) counts")
    lacks(state.macro(), "Murloc")
    state.slash("debug")
    equal(state.said("debug OpenXP: not followed"), true)
    local none = fixture({quests = TWO_QUESTS, focus = 1, saved = {oxpFocus = true}})
    equal(settingRow(none, "DQT_OXP_FOCUS"):Enabled(), false, "greyed out without OpenXP")
    contains(settingRow(none, "DQT_OXP_FOCUS").tooltip, "Needs OpenXP 1.3.66 or earlier: greyed out")
    equal(none.env.DyresQuestTargetingDB.oxpFocus, true, "the saved value stays")
    local repaired = fixture({saved = {oxpFocus = "yes"}})
    equal(repaired.env.DyresQuestTargetingDB.oxpFocus, true, "repaired on load")
end)

test("rxp: classic without Questie follows RestedXP's step, with no line about a missing focus", function()
    local state = fixture({quests = TWO_QUESTS, classic = true, rxp = {steps = {rxpStepThree()}}})
    equal(state.dqt.available, true)
    contains(state.macro(), "/targetexact Gnoll Runt")
    equal(state.said("no quest focus of its own"), false)
    equal(boxLines(state)[1], "Wolves (RestedXP)")
end)

test("rxp: TomTom finds IDs through QuestieDB; never at login; no match uses a real quest or stays", function()
    local function rxpTomTom(steps)
        return fixture({quests = TWO_QUESTS, db = RXP_DB, questie = {npcs = RXP_SPAWNS}, tomtom = true,
            saved = {tomtom = true}, rxp = {steps = steps}})
    end
    local state = rxpTomTom({rstep(3, {{questId = 2}, {mobs = {"Gnoll Runt"}}})})
    equal(#state.waypoints, 0, "the step RestedXP restores at login leaves your waypoint alone")
    state.rxpSteps({rstep(4, {{questId = 2}, {mobs = {"Gnoll Runt", "Timber Wolf"}}})})
    state.advance()
    equal(state.waypoints[#state.waypoints], "Timber Wolf 141 30,40", "a dropper of the quest's item, the nearest")
    state.rxpSteps({rstep(5, {{questId = 2}, {targets = {"Zenn Foulhoof"}}})})
    state.advance()
    equal(state.waypoints[#state.waypoints], "Zenn Foulhoof 141 50,60", "who finishes the quest")
    state.rxpSteps({rstep(6, {{questId = 2}, {targets = {"Tenaron Stormgrip"}}})})
    state.advance()
    equal(state.waypoints[#state.waypoints], "Tenaron Stormgrip 141 70,80", "who starts the quest")
    state.rxpSteps({rstep(7, {{questId = 2}, {mobs = {"Unknown Mob"}}})})
    state.advance()
    equal(state.waypoints[#state.waypoints], "quest 2", "no match: a real quest of the step")
    local count = #state.waypoints
    state.rxpSteps({rstep(8, {{mobs = {"Other Mob"}}})})
    state.advance()
    state.rxpSteps({rstep(9, {{questId = 999}, {mobs = {"Third Mob"}}})})
    state.advance()
    equal(#state.waypoints, count, "no quest in your log: the waypoint stays")
    for _, waypoint in ipairs(state.waypoints) do
        lacks(waypoint, "rxp", "DQT's key never reaches Questie")
    end
end)

local ZYGOR_NPCS = {[40] = {name = "Gnoll Runt", at = {10, 20}, zone = 12, far = 50},
    [41] = {name = "Murloc Forager", at = {30, 40}, zone = 12, far = 5},
    [42] = {name = "Zenn Foulhoof", at = {50, 60}, zone = 141, far = 9}}

local function zygorTomTom(options)
    options.quests = options.quests or TWO_QUESTS
    options.questie = options.questie or {npcs = ZYGOR_NPCS}
    options.tomtom, options.saved = true, {tomtom = true}
    return fixture(options)
end

local function zkill(name, id, questid)
    return zgoal({action = "kill", target = name, targetid = id, questid = questid})
end

test("zygor: TomTom points at the step's mobs and NPCs, and again when they change, not at login", function()
    local gnolls = zstep(3, {zkill("Gnoll Runt", 40, 2)})
    local state = zygorTomTom({zygor = {step = gnolls}})
    equal(#state.waypoints, 0, "the step Zygor restores at login leaves your waypoint alone")
    state.zygorSend("ZGV_GOAL_PROGRESS", 3, 1)
    state.advance()
    equal(#state.waypoints, 0, "progress changes nothing")
    state.zygorStep(zstep(4, {zkill("Murloc Forager", 41), zkill("Gnoll Runt", 40)}))
    state.advance()
    equal(state.waypoints[#state.waypoints], "Murloc Forager 12 30,40", "a new step: its nearest mob")
    local count = #state.waypoints
    state.zygor.CurrentStep.goals[1].fakeStatus = "complete"
    state.zygorSend("ZGV_GOAL_COMPLETED", 4, 1)
    state.advance()
    equal(#state.waypoints, count + 1, "the macro's mobs changed")
    equal(state.waypoints[#state.waypoints], "Gnoll Runt 12 10,20")
    state.zygorStep(zstep(5, {zgoal({action = "talk", npc = "Zenn Foulhoof", npcid = 42}, "passive")}))
    state.advance()
    equal(state.waypoints[#state.waypoints], "Zenn Foulhoof 141 50,60", "an NPC to talk to, too")
end)

test("zygor: without spawn data, TomTom uses the step's quest in your log, or stays; never DQT's own key", function()
    local state = zygorTomTom({zygor = {step = zstep(3, {zkill("Gnoll Runt", 40)})}})
    state.zygorStep(zstep(4, {zkill("Forever Mob", 261306, 2)}))
    state.advance()
    equal(state.waypoints[#state.waypoints], "quest 2", "the step's quest, a real ID")
    local count = #state.waypoints
    state.zygorStep(zstep(5, {zkill("Forever Mob", 261306, 999), zkill("Other Mob", 261307)}))
    state.advance()
    state.zygorStep(zstep(6, {zgoal({action = "kill", target = "No ID Mob"})}))
    state.advance()
    equal(#state.waypoints, count, "no quest in your log: the waypoint stays")
    for _, waypoint in ipairs(state.waypoints) do
        lacks(waypoint, "zygor", "DQT's key never reaches Questie")
    end
end)

test("zygor: a step Zygor restores after login does not point TomTom; a travel step counts as the first", function()
    local late = zygorTomTom({focus = 1, zygor = {}})
    equal(#late.waypoints, 0)
    late.zygorStep(zstep(3, {zkill("Gnoll Runt", 40)}))
    late.advance()
    contains(late.macro(), "/targetexact Gnoll Runt", "Zygor's step wins")
    equal(#late.waypoints, 0, "the restored step, seconds after login")
    late.zygorStep(zstep(4, {zkill("Murloc Forager", 41)}))
    late.advance()
    equal(late.waypoints[#late.waypoints], "Murloc Forager 12 30,40")
    local travel = zygorTomTom({zygor = {step = zstep(3, {zgoal({action = "goto"})})}})
    equal(#travel.waypoints, 0)
    travel.zygorStep(zstep(4, {zkill("Murloc Forager", 41)}))
    travel.advance()
    equal(travel.waypoints[#travel.waypoints], "Murloc Forager 12 30,40", "a real step change")
end)

local function rxpLocationState(options)
    options.quests = options.quests or TWO_QUESTS
    options.db = options.db or RXP_DB
    options.tomtomApi, options.saved = true, options.saved or {tomtom = true}
    return fixture(options)
end

-- An element of RestedXP's arrow list: x and y are 0 to 100.
local function rway(step, x, y, fields)
    local element = fields or {}
    element.step, element.zone, element.x, element.y = step, 1438, x, y
    if element.arrow == nil then
        element.arrow = true
    end
    return element
end

test("rxp location: the arrow's choice, in RestedXP's order, a low-priority one last", function()
    local step = rstep(3, {{mobs = {"Gnoll Runt"}}})
    local state = rxpLocationState({questie = {npcs = RXP_SPAWNS}, rxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    equal(#state.tomtomPoints, 0, "the step RestedXP restores at login does not point")
    local nextStep = rstep(4, {{mobs = {"Gnoll Runt"}}})
    local sticky = rstep(nil, {{text = "sticky"}})
    state.rxpSteps({sticky, nextStep})
    state.rxpMap({
        rway(nextStep, 1, 1, {hidden = true}),
        rway(nextStep, 2, 2, {skip = true}),
        rway(nextStep, 3, 3, {parent = {completed = true}}),
        rway(nextStep, 4, 4, {arrow = false}),
        rway(nextStep, 5, 5, {text = "done", completed = true}),
        rway(rstep(9, {}), 6, 6),
        rway(nextStep, 7, 7, {lowPrio = true}),
        rway(sticky, 62, 42),
        rway(nextStep, 50, 60),
    })
    state.rxp.activeWaypoints[6].step.active = false
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1438 0.62,0.42", "the first it may take; a sticky step first")
    equal(#state.waypoints, 0, "not the mob's spawn: the step has a location")
    state.rxpMap({rway(nextStep, 7, 7, {lowPrio = true})})
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1438 0.07,0.07", "low priority, when no other is left")
    equal(state.tomtomPoints[#state.tomtomPoints].opts.crazy, true, "the arrow goes there")
    state.rxpMap({rway(nextStep, 3, 3, {generated = 1, arrow = false})})
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1438 0.03,0.03", "a generated point")
end)

test("rxp location: a waypoint reached within a step moves the arrow; no change does not", function()
    local step = rstep(3, {{mobs = {"Gnoll Runt"}}})
    local state = rxpLocationState({questie = {npcs = RXP_SPAWNS}, rxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    state.advance()
    local nextStep = rstep(4, {{mobs = {"Gnoll Runt"}}})
    local first, second = rway(nextStep, 30, 40), rway(nextStep, 50, 60)
    state.rxpSteps({nextStep})
    state.rxpMap({first, second})
    state.advance()
    equal(#state.tomtomPoints, 1)
    equal(state.tomtomPoints[1].text, "1438 0.3,0.4")
    state.rxp.activeWaypoints = {second}
    state.rxp.UpdateMap()
    state.advance()
    equal(#state.tomtomPoints, 1, "UpdateMap() only sets RestedXP's flag: no rebuild yet")
    first.skip = true
    state.rxpMap({second})
    state.advance()
    equal(#state.tomtomPoints, 2, "the signal alone moves it")
    equal(state.tomtomPoints[2].text, "1438 0.5,0.6")
    equal(state.tomtomRemoved[1], state.tomtomPoints[1], "the earlier waypoint goes")
    equal(state.env.Questie.db.char._tom_waypoint, state.tomtomPoints[2], "Questie's next waypoint replaces this one")
    state.rxpMap({second})
    state.advance()
    equal(#state.tomtomPoints, 2, "the same location is not set again")
end)

test("rxp location: appearing after login is not a change; a step that names no one points; old path without one", function()
    local step = rstep(3, {{mobs = {"Gnoll Runt"}}})
    local late = rxpLocationState({questie = {npcs = RXP_SPAWNS}, focus = 1, rxp = {steps = {step}, waypoints = {}}})
    late.advance()
    late.rxpMap({rway(step, 10, 20)})
    late.advance()
    equal(#late.tomtomPoints, 0, "RestedXP's list fills a moment after login")
    equal(#late.waypoints, 0)

    local travel = rstep(4, {{text = "Go north"}})
    late.rxpSteps({travel})
    late.rxpMap({rway(travel, 70, 80)})
    late.advance()
    equal(late.tomtomPoints[#late.tomtomPoints].text, "1438 0.7,0.8", "the guide is the latest focus")
    contains(late.macro(), "/targetexact Boar", "the macro follows the quest focus")
    lacks(late.macro(), "Go north")

    local noWay = rstep(5, {{mobs = {"Gnoll Runt", "Timber Wolf"}}, {questId = 2}})
    local count = #late.tomtomPoints
    late.rxpSteps({noWay})
    late.rxpMap({})
    late.advance()
    equal(#late.tomtomPoints, count, "no location")
    equal(late.waypoints[#late.waypoints], "Timber Wolf 141 30,40", "today's path: the nearest spawn")
end)

test("rxp location: without Questie it still points, unsaved; the switch and TomTom's calls gate it", function()
    local step = rstep(3, {{mobs = {"Gnoll Runt"}}})
    local state = rxpLocationState({rxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    state.advance()
    local nextStep = rstep(4, {{mobs = {"Gnoll Runt"}}})
    state.rxpSteps({nextStep})
    state.rxpMap({rway(nextStep, 30, 40)})
    state.advance()
    equal(state.tomtomPoints[1].text, "1438 0.3,0.4")
    equal(state.tomtomPoints[1].opts.persistent, false, "nothing would remove it after a /reload")
    local thirdStep = rstep(5, {{mobs = {"Gnoll Runt"}}})
    state.rxpSteps({thirdStep})
    state.rxpMap({rway(thirdStep, 50, 60)})
    state.advance()
    equal(state.tomtomRemoved[1], state.tomtomPoints[1], "DQT removes its own")

    local off = rxpLocationState({saved = {tomtom = false}, rxp = {steps = {step}, waypoints = {}}})
    off.advance()
    off.rxpSteps({nextStep})
    off.rxpMap({rway(nextStep, 30, 40)})
    off.advance()
    equal(#off.tomtomPoints, 0, "the setting is off")
    equal(off.mapUpdates, 1)

    local notFollowed = rxpLocationState({saved = {tomtom = true, rxpFocus = false}, focus = 1,
        rxp = {steps = {step}, waypoints = {}}})
    notFollowed.advance()
    notFollowed.rxpSteps({nextStep})
    notFollowed.rxpMap({rway(nextStep, 30, 40)})
    notFollowed.advance()
    equal(#notFollowed.tomtomPoints, 0, "RestedXP is not followed")

    local oldTomTom = fixture({quests = TWO_QUESTS, db = RXP_DB, questie = {npcs = RXP_SPAWNS}, tomtom = true,
        saved = {tomtom = true}, rxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    oldTomTom.advance()
    local killStep = rstep(6, {{questId = 2}, {mobs = {"Gnoll Runt"}}})
    oldTomTom.rxpSteps({killStep})
    oldTomTom.rxpMap({rway(killStep, 30, 40)})
    oldTomTom.advance()
    equal(oldTomTom.waypoints[#oldTomTom.waypoints], "Gnoll Runt 141 10,20", "no AddWaypoint: the old path")
    local noQuest = fixture({quests = TWO_QUESTS, questie = {npcs = RXP_SPAWNS}, tomtom = true, saved = {tomtom = true},
        rxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    noQuest.advance()
    local travelStep = rstep(7, {{text = "Go north"}})
    noQuest.rxpSteps({travelStep})
    noQuest.rxpMap({rway(travelStep, 30, 40)})
    noQuest.advance()
    equal(#noQuest.waypoints, 0, "no AddWaypoint and no focused quest: nothing to do, and no error")
end)

test("rxp location: a quest focus chosen after the step takes the arrow back", function()
    local step = rstep(3, {{mobs = {"Gnoll Runt"}}})
    local state = rxpLocationState({questie = {npcs = RXP_SPAWNS}, focus = 1,
        rxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    state.advance()
    local nextStep = rstep(4, {{mobs = {"Gnoll Runt"}}})
    state.rxpSteps({nextStep})
    state.rxpMap({rway(nextStep, 30, 40)})
    state.advance()
    equal(#state.tomtomPoints, 1)
    local before = #state.waypoints
    state.questieUtils:FocusQuest(2)
    state.advance()
    equal(#state.tomtomPoints, 1, "not the step's location")
    equal(#state.waypoints, before + 1, "the quest's own path, unchanged")
end)

local QTR_QUESTS = {[1] = TWO_QUESTS[1], [2] = TWO_QUESTS[2],
    [5] = {title = "Done Deal", complete = true, objectives = {objective("Thing: 1/1", true)}}}
local QTR_DB = {items = {[60] = {name = "Wolf Fang", drops = {41}}, [61] = {name = "Strange Note", drops = {44}}},
    npcs = {[40] = "Gnoll Runt", [41] = "Timber Wolf", [42] = "Zenn Foulhoof", [43] = "Tenaron Stormgrip",
        [44] = "Note Carrier"},
    quests = {[2] = {objectives = {{{41, "Wolf slain"}}}},
        [5] = {finishedBy = {{42}}},
        [7] = {startedBy = {{43}}}, [8] = {startedBy = {nil, nil, {61}}}}}

local function qtrState(options)
    options.quests = options.quests or QTR_QUESTS
    options.db = options.db or QTR_DB
    options.questtrail = options.questtrail or {}
    return fixture(options)
end

test("questtrail: an objective step targets that objective; the game focus it sets is not a change", function()
    local state = qtrState({focus = 1})
    contains(state.macro(), "/targetexact Boar", "no step yet: the quest focus")
    state.qtrStep({kind = "progress", q = 2, oi = 2, key = "x"})
    state.advance()
    contains(state.macro(), "/targetexact Bear")
    lacks(state.macro(), "Wolf", "only the step's objective")
    equal(boxLines(state)[1], "Wolves (QuestTrail)")
    equal(state.said("Focused quest changed via QuestTrail (Wolves)"), true)
    state.slash("list")
    equal(state.said("QuestTrail's objective step"), true)
    state.qtrStep({kind = "progress", q = 2, key = "y"})
    state.advance()
    contains(state.macro(), "/targetexact Timber Wolf", "no objective: every open one")
    contains(state.macro(), "/targetexact Bear")
    state.qtr.Arrow.current = {kind = "progress", q = 2, oi = 1}
    state.qtr.Arrow.AdvanceDone()
    state.advance()
    lacks(state.macro(), "Bear", "its compass moves on within the quest")
end)

test("questtrail: a take step targets who gives the quest, or an item's droppers; a turn-in step the turn-in", function()
    local state = qtrState({focus = 1})
    state.qtrStep({kind = "start", q = 7})
    state.advance()
    contains(state.macro(), "/targetexact Tenaron Stormgrip")
    lacks(state.macro(), "Boar", "a quest not in the log: the game's focus cleared, the step counts")
    equal(boxLines(state)[1], "quest 7 (QuestTrail)")
    state.qtrStep({kind = "dropstart", q = 8})
    state.advance()
    contains(state.macro(), "/targetexact Note Carrier", "the item that starts it")
    state.qtrStep({kind = "finish", q = 5})
    state.advance()
    contains(state.macro(), "/targetexact Zenn Foulhoof")
    contains(boxLines(state)[1], "ready to turn in")
end)

test("questtrail: Questie's focus changed last wins; its next step wins back; other kinds and bad fields do not", function()
    local state = qtrState({focus = 1, questie = {}})
    state.qtrStep({kind = "progress", q = 2, oi = 1})
    state.advance()
    contains(state.macro(), "/targetexact Timber Wolf")
    state.questieUtils:FocusQuest(1)
    state.advance()
    contains(state.macro(), "/targetexact Boar")
    state.qtrStep({kind = "progress", q = 2, oi = 2})
    state.advance()
    contains(state.macro(), "/targetexact Bear", "a new step")
    for _, current in ipairs({{kind = "hearth", q = 0}, {kind = "progress", q = "2"}, {kind = "start", q = 99}}) do
        state.qtrStep(current)
        state.advance()
        contains(state.macro(), "/targetexact Boar", "no step to follow: the quest focus")
    end
end)

test("questtrail: the game focus it sets is not copied to Questie; its first plan, late, does not point TomTom", function()
    local state = qtrState({focus = 1, questie = {}, saved = {syncFocus = true}})
    state.qtrStep({kind = "progress", q = 2, oi = 2})
    state.advance()
    contains(state.macro(), "/targetexact Bear")
    equal(state.env.Questie.db.char.TrackerFocus, nil, "the sync leaves Questie's focus alone, as for a guide")

    local late = qtrState({focus = 1, tomtomApi = true, saved = {tomtom = true}, questie = {npcs = RXP_SPAWNS}})
    late.advance()
    late.qtrStep({kind = "progress", q = 2, oi = 2, cm = 1438, mx = 0.7, my = 0.8})
    late.advance()
    equal(#late.tomtomPoints, 0, "QuestTrail's first plan comes well after login")
    late.qtrStep({kind = "progress", q = 2, oi = 1, cm = 1438, mx = 0.1, my = 0.2})
    late.advance()
    equal(late.tomtomPoints[1].text, "1438 0.1,0.2", "its next step")
end)

test("questtrail: off or missing, the game focus it sets counts as before; the setting is greyed without it", function()
    local off = qtrState({focus = 1, saved = {qtrFocus = false}})
    off.qtrStep({kind = "progress", q = 2, oi = 2})
    off.advance()
    contains(off.macro(), "/targetexact Timber Wolf", "the game's focus, all objectives")
    equal(boxLines(off)[1], "Wolves (Focus)")
    equal(settingRow(off, "DQT_QTR_FOCUS"):Enabled(), true)
    local none = fixture({quests = QTR_QUESTS, focus = 1})
    equal(settingRow(none, "DQT_QTR_FOCUS"):Enabled(), false)
    contains(settingRow(none, "DQT_QTR_FOCUS").tooltip, "Needs QuestTrail")
    local noArrow = fixture({quests = QTR_QUESTS, focus = 1})
    noArrow.env.LibStub = {GetLibrary = function() return {ns = {}} end}
    equal(settingRow(noArrow, "DQT_QTR_FOCUS"):Enabled(), false, "a namespace without its Arrow")
    equal(qtrState({}).qtrHooks, 0)
end)

test("questtrail: TomTom points silently at its step, never at login; Questie's points are silent too", function()
    local step = {kind = "progress", q = 2, oi = 1, cm = 1438, mx = 0.5, my = 0.6, ax = 0.4, ay = 0.3}
    local state = qtrState({tomtomApi = true, saved = {tomtom = true}, questie = {npcs = RXP_SPAWNS},
        questtrail = {current = step}})
    state.advance()
    equal(#state.tomtomPoints, 0, "the plan QuestTrail restores at login")
    state.qtrStep({kind = "progress", q = 2, oi = 2, cm = 1438, mx = 0.7, my = 0.8})
    state.advance()
    equal(state.tomtomPoints[1].text, "1438 0.7,0.8")
    equal(state.tomtomPoints[1].opts.silent, true, "QuestTrail's compass keeps its plan")
    state.qtrStep({kind = "progress", q = 2, oi = 1, cm = 1438, mx = 0.9, my = 0.9, ax = 0.2, ay = 0.1})
    state.advance()
    equal(state.tomtomPoints[2].text, "1438 0.2,0.1", "where the plan sent you, not the marker tour")
    state.questieUtils:FocusQuest(2)
    state.advance()
    equal(state.tomtomPoints[3].text, "1438 0.3,0.4", "a quest focus: Questie's spawn, through TomTom")
    equal(state.tomtomPoints[3].opts.silent, true)
    equal(#state.waypoints, 0, "not Questie's own call, which is not silent")
end)

test("questtrail: \"on the way\" objectives come before the step's, all on the route last; each name once", function()
    local quests = {[1] = TWO_QUESTS[1], [2] = TWO_QUESTS[2],
        [3] = {title = "Kobolds", objectives = {objective("Kobold slain: 0/5"), objective("Rat slain: 0/5")}}}
    local state = qtrState({quests = quests, focus = 1})
    state.qtr.Arrow.onTheWay = {
        {q = 3, i = 2, full = true},
        {q = 1, i = 1, full = false},
        {q = 2, i = 2, full = false, step = true},
        {q = 99, i = 1, full = true},
        {q = 3, i = "1"},
    }
    state.qtrStep({kind = "progress", q = 2, oi = 2})
    state.advance()
    inOrder(state.macro(), {"Boar", "Rat", "Bear"})
    lacks(state.macro(), "Kobold", "only the objective that is on the way")
    local _, count = state.macro():gsub("/targetexact Bear\n", "")
    equal(count, 1, "the step's objective once, as the step's")
    state.qtr.Arrow.onTheWay = nil
    state.qtrStep({kind = "progress", q = 2, oi = 1})
    state.advance()
    lacks(state.macro(), "Boar", "a new plan with nothing on the way")
    state.qtr.Arrow.onTheWay = {{q = 1, i = 1, full = true}}
    state.qtr.Arrow.current = {kind = "progress", q = 99, oi = 1}
    state.qtr.Arrow.SavePlan()
    state.advance()
    lacks(state.macro(), "Boar", "a step DQT cannot follow brings no \"on the way\" names alone")
end)

local KOBOLDS = {title = "Kobolds", objectives = {objective("Kobold slain: 0/5")}}

-- The choices the "Active guide" dropdown lists now.
local function guideChoices(state)
    local labels = {}
    for _, choice in ipairs(settingRow(state, "DQT_ACTIVE_GUIDE").options()) do labels[#labels + 1] = choice.label end
    return table.concat(labels, ", ")
end

test("active guide: Most Recent Focus is the default, so the focus Questie sets on accept still wins", function()
    local state = fixture({quests = {[1] = TWO_QUESTS[1], [2] = TWO_QUESTS[2]}, questie = {superTrack = true},
        zygor = {step = zygorStepThree()}})
    equal(state.env.DyresQuestTargetingDB.activeGuide, "recent")
    contains(state.macro(), "/targetexact Gnoll Runt")
    state.focus = 0
    state.accept(3, KOBOLDS)
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "as before: the newest focus change wins")
    equal(boxRows(state)[1].resync.shown, false, "no re-sync button")
end)

test("active guide: Zygor's step drives the macro and Questie's focus; the focus on accept is ignored", function()
    local state = fixture({quests = {[1] = TWO_QUESTS[1], [2] = TWO_QUESTS[2]}, questie = {focus = 1, superTrack = true},
        saved = {activeGuide = "zygor"}, zygor = {step = zygorStepThree()}})
    contains(state.macro(), "/targetexact Gnoll Runt", "Zygor's step at login")
    equal(state.env.Questie.db.char.TrackerFocus, 2, "the step's quest goes to Questie's tracker")
    equal(state.focus, 2, "and Questie sets the game's focus to it")
    equal(state.notes, 1, "as Questie's tracker menu does")
    state.clear()
    state.focus = 0
    state.accept(3, KOBOLDS)
    state.advance()
    contains(state.macro(), "/targetexact Gnoll Runt", "the automatic focus on accept is ignored")
    lacks(state.macro(), "Kobold")
    equal(state.env.Questie.db.char.TrackerFocus, 2, "and undone: Zygor's quest goes back to Questie")
    equal(state.said("Focused quest changed"), false, "no change to announce")
    state.advance(5)
    state.questieUtils:FocusQuest(3)
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "a quest you focus yourself wins")
    equal(state.env.Questie.db.char.TrackerFocus, 3, "and stays in Questie's tracker")
    state.zygorSend("ZGV_GOAL_PROGRESS", 3, 2)
    state.advance()
    contains(state.macro(), "/targetexact Kobold", "until the next step: progress is not one")
    local four = zstep(4, {zgoal({action = "kill", target = "Murloc Forager", questid = 1})})
    state.zygorStep(four)
    state.advance()
    contains(state.macro(), "/targetexact Murloc Forager", "Zygor's next step takes over again")
    equal(state.env.Questie.db.char.TrackerFocus, 1, "its quest goes to Questie's tracker")
    state.questieUtils:FocusQuest(3)
    state.advance()
    contains(state.macro(), "/targetexact Kobold")
    state.clear()
    state.slash("resync")
    contains(state.macro(), "/targetexact Murloc Forager", "re-sync: Zygor's current step again")
    equal(state.env.Questie.db.char.TrackerFocus, 1, "and its quest in Questie's tracker")
    equal(state.said("DQT: Re-synced with Zygor's current step."), true)
end)

test("active guide: the box's re-sync button shows only with a guide chosen; the setting lists what is followed",
    function()
    local state = fixture({quests = THREE_QUESTS, questie = {}, zygor = {step = zygorStepThree()},
        rxp = {steps = {}}, db = RXP_DB})
    equal(guideChoices(state), "Most Recent Focus, Questie, RestedXP, Zygor")
    local header = boxRows(state)[1]
    equal(header.resync.shown, false, "Most Recent Focus: no button")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("zygor")
    equal(header.resync.shown, true, "a guide chosen")
    contains(header.resync.tip, "Re-sync with Zygor: ", "the tip names the guide")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("rxp")
    contains(header.resync.tip, "Re-sync with RestedXP: ")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("zygor")
    state.questieUtils:FocusQuest(3)
    state.advance()
    contains(state.macro(), "/targetexact Kobold")
    header.resync:Click()
    contains(state.macro(), "/targetexact Gnoll Runt", "the button re-syncs")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("questie")
    equal(header.resync.shown, false, "Questie chosen: no button")
    state.settings.DQT_ZYGOR_FOCUS:SetValue(false)
    state.env.DyresQuestTargetingDB.activeGuide = "zygor"
    equal(guideChoices(state), "Most Recent Focus, Questie, RestedXP, Zygor (not loaded or not followed)",
        "a saved choice not followed stays listed")
    equal(state.dqt.ActiveGuide(), "recent", "and counts as Most Recent Focus")
    state.slash("resync")
    contains(state.last(), "Re-sync needs an active guide")
end)

test("oxp: with RestedXP too, the newest step wins, unless one is the active guide", function()
    local function both(saved)
        return fixture({quests = THREE_QUESTS, questie = {focus = 1}, db = RXP_DB, saved = saved,
            rxp = {steps = {rstep(3, {{mobs = {"RestedXP Mob"}}})}},
            oxp = {steps = {rstep(3, {{mobs = {"OpenXP Mob"}}})}}})
    end
    local state = both()
    contains(state.macro(), "/targetexact RestedXP Mob", "at login, RestedXP's first")
    equal(state.dqt.HookRxp(function() end), true)
    state.oxpSteps({rstep(4, {{mobs = {"New OpenXP Mob"}}})})
    state.advance()
    contains(state.macro(), "/targetexact New OpenXP Mob", "OpenXP's new step wins")
    lacks(state.macro(), "RestedXP Mob")
    state.rxpSteps({rstep(4, {{mobs = {"New RestedXP Mob"}}})})
    state.advance()
    contains(state.macro(), "/targetexact New RestedXP Mob", "then RestedXP's newer one")
    equal(guideChoices(state), "Most Recent Focus, Questie, RestedXP, OpenXP")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("oxp")
    contains(state.macro(), "/targetexact New OpenXP Mob", "choosing OpenXP puts it in charge")
    state.rxpSteps({rstep(5, {{mobs = {"Ignored RestedXP Mob"}}})})
    state.advance()
    lacks(state.macro(), "Ignored RestedXP Mob", "RestedXP's new step is ignored")
    contains(state.macro(), "/targetexact New OpenXP Mob")
    local chosen = both({activeGuide = "oxp"})
    contains(chosen.macro(), "/targetexact OpenXP Mob", "OpenXP chosen: its step at login")
    lacks(chosen.macro(), "RestedXP Mob")
end)

test("oxp location: TomTom follows OpenXP's arrow list as RestedXP's", function()
    local step = rstep(3, {{mobs = {"Gnoll Runt"}}})
    local state = rxpLocationState({questie = {npcs = RXP_SPAWNS}, oxp = {steps = {step}, waypoints = {rway(step, 10, 20)}}})
    equal(#state.tomtomPoints, 0, "the step OpenXP restores at login does not point")
    local nextStep = rstep(4, {{mobs = {"Gnoll Runt"}}})
    state.oxpSteps({nextStep})
    state.oxpMap({rway(nextStep, 30, 40)})
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1438 0.3,0.4")
end)

test("active guide: Questie chosen ignores guide steps; RestedXP chosen ignores Zygor's", function()
    local state = fixture({quests = THREE_QUESTS, questie = {focus = 1}, saved = {activeGuide = "questie"},
        zygor = {step = zygorStepThree()}})
    contains(state.macro(), "/targetexact Boar", "Questie's focus, not Zygor's step, at login")
    state.zygorStep(zstep(4, {zgoal({action = "kill", target = "Murloc Forager", questid = 2})}))
    state.advance()
    contains(state.macro(), "/targetexact Boar", "a new Zygor step is ignored")
    lacks(state.macro(), "Murloc")
    local rxp = fixture({quests = THREE_QUESTS, questie = {focus = 1}, db = RXP_DB, saved = {activeGuide = "rxp"},
        rxp = {steps = {rxpStepThree()}}, zygor = {step = zygorStepThree()}})
    contains(rxp.macro(), "/targetexact Zenn Foulhoof", "RestedXP's step at login, not Zygor's")
    lacks(rxp.macro(), "Marshal McBride")
    rxp.zygorStep(zstep(4, {zgoal({action = "kill", target = "Murloc Forager", questid = 2})}))
    rxp.advance()
    lacks(rxp.macro(), "Murloc", "Zygor's new step is ignored")
    equal(rxp.env.Questie.db.char.TrackerFocus, 2, "RestedXP's quest goes to Questie's tracker")
end)

test("active guide: QuestTrail's step drives Questie's focus; a focus while the world loads is no change", function()
    local state = qtrState({focus = 1, questie = {focus = 1}, saved = {activeGuide = "qtr"}})
    state.qtrStep({kind = "progress", q = 2, oi = 2})
    state.advance()
    contains(state.macro(), "/targetexact Bear")
    equal(state.env.Questie.db.char.TrackerFocus, 2, "the step's quest goes to Questie's tracker")
    local calls = state.questieFocusCalls
    state.qtrStep({kind = "progress", q = 2, oi = 2})
    state.advance()
    equal(state.questieFocusCalls, calls, "the same step is not pushed again")
    state.emit("PLAYER_LEAVING_WORLD")
    state.questieUtils:FocusQuest(1)
    state.emit("PLAYER_ENTERING_WORLD")
    state.advance(3)
    contains(state.macro(), "/targetexact Bear", "Questie restoring its focus while loading is not yours")
    state.clear()
    state.slash("resync")
    equal(state.env.Questie.db.char.TrackerFocus, 2, "re-sync puts the step's quest back")
    equal(state.said("Re-synced with QuestTrail's current step."), true)
end)

-- Dyre's Toolkit Profile: DQT's part.
local OTHER = "Alt - Forever"

local function otherProfile(part)
    return {profiles = {[OTHER] = {class = "Warrior", seen = 1, parts = {DyresQuestTargeting = part}, pending = {}}}}
end

test("profile: DQT joins the toolkit's profile; without RegisterProfilePart nothing changes", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1})
    local parts = state.toolkit.ProfileParts()
    equal(parts[#parts], "DyresQuestTargeting", "registered")
    local old = fixture({quests = TWO_QUESTS, focus = 1, noProfiles = true})
    equal(old.toolkit.RegisterProfilePart, nil)
    contains(old.macro(), "/targetexact Boar", "an older toolkit: the macro works as before")
    equal(old.said("error"), false)
end)

test("profile: sanitize({}) gives DQT's defaults and repairs anything", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1})
    local defaults = state.dqt.SanitizeDB({})
    equal(defaults.enabled, true)
    equal(defaults.activeGuide, "recent")
    equal(defaults.boxStyle, "brown")
    equal(defaults.startHitListFolded, true)
    equal(#defaults.added, 0)
    local repaired = state.dqt.SanitizeDB({enabled = "x", activeGuide = 5, box = 7, added = {"bad", {name = 3}},
        mobMarker = 99, opener = {}, future = {deep = true}})
    equal(repaired.enabled, true)
    equal(repaired.activeGuide, "recent")
    equal(type(repaired.box.foldedSections), "table")
    equal(#repaired.added, 0)
    equal(repaired.mobMarker, state.dqt.DEFAULT_MOB_MARKER)
    equal(repaired.opener, state.dqt.OPENER_NONE)
end)

test("profile: a copy from another character applies live and keeps the hit list and opener", function()
    local part = {enabled = true, mark = true, mobMarker = 2, npcMarker = 3, boxStyle = "black",
        activeGuide = "recent", startQuestFolded = true, box = {width = 300, foldedSections = {}},
        added = {{name = "Alt Mob", exact = true}}, opener = "Charge"}
    local state = fixture({quests = TWO_QUESTS, focus = 1, toolkitDB = otherProfile(part),
        saved = {added = {{name = "Kobold", exact = false}}, opener = "Fireball(Rank 1)"}})
    local db = state.env.DyresQuestTargetingDB
    local box, store = state.dqt.box, db.box
    local ok, reload = state.toolkitNS.profile:CopyFrom(OTHER)
    equal(ok, true)
    equal(#reload, 0, "live: no reload asked")
    equal(state.env.DyresQuestTargetingDB, db, "the same live table")
    equal(db.box, store, "nested tables kept, so the widget's store sees the new values")
    equal(db.mobMarker, 2)
    equal(db.boxStyle, "black")
    equal(db.box.width, 300)
    equal(db.added[1].name, "Kobold", "the hit list stays this character's")
    equal(db.opener, "Fireball(Rank 1)", "the opener stays this character's")
    contains(state.macro(), "!2", "the macro has the new mob marker")
    contains(state.macro(), "/tar Kobold")
    lacks(state.macro(), "Alt Mob")
    equal(box.backdropColor[1], state.dqt.BOX_STYLES.black.panel[1], "the box has the new style")
    equal(box.width, 300, "and the new width")
end)

test("profile: a part DQT cannot take changes nothing; Defaults keep the hit list", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, toolkitDB = otherProfile({mobMarker = 2}),
        saved = {mobMarker = 5, added = {{name = "Kobold", exact = true}}}})
    local db = state.env.DyresQuestTargetingDB
    local sanitize = state.dqt.SanitizeDB
    state.dqt.SanitizeDB = function() error("broken") end
    local ok, why = state.toolkitNS.profile:CopyFrom(OTHER)
    equal(ok, nil)
    contains(why, "Dyre's Quest Targeting cannot take those settings")
    equal(db.mobMarker, 5, "nothing changed")
    state.dqt.SanitizeDB = sanitize
    equal(state.toolkitNS.profile:CopyFrom(state.toolkit.PROFILE_DEFAULTS), true)
    equal(db.mobMarker, state.dqt.DEFAULT_MOB_MARKER, "Defaults")
    equal(db.added[1].name, "Kobold", "the hit list stays")
end)

test("profile: export and import carry DQT's settings, not the hit list", function()
    local state = fixture({quests = TWO_QUESTS, focus = 1, saved = {mobMarker = 6, added = {{name = "Kobold",
        exact = true}}}})
    local line = state.toolkitNS.profile:Export()
    lacks(line, "Kobold", "the hit list is not exported")
    local db = state.env.DyresQuestTargetingDB
    db.mobMarker = 1
    equal(state.toolkitNS.profile:Import(line), true)
    equal(db.mobMarker, 6)
    contains(state.macro(), "!6")
end)

test("profile: the target order stays with the character", function()
    local part = {targetOrder = {["301"] = {"Marine"}}}
    local state = fixture({quests = TWO_QUESTS, focus = 1, toolkitDB = otherProfile(part),
        saved = {targetOrder = {["1"] = {"Boar"}}}})
    equal(state.toolkitNS.profile:CopyFrom(OTHER), true)
    local orders = state.env.DyresQuestTargetingDB.targetOrder
    equal(orders["1"][1], "Boar", "this character's order stays")
    equal(orders["301"], nil, "the other character's is not copied")
    lacks(state.toolkitNS.profile:Export(), "Boar", "nor exported")
end)

local function zway(x, y, fields)
    local goal = zgoal(fields or {})
    goal.action, goal.map, goal.x, goal.y = goal.action or "goto", 1429, x, y
    return goal
end

test("active guide: choosing a guide or re-syncing points TomTom at its step; the old waypoint goes", function()
    local function guides(saved, tomtomApi)
        local rxpStep = rstep(3, {{mobs = {"Gnoll Runt"}}})
        return fixture({quests = TWO_QUESTS, db = RXP_DB, questie = {npcs = ZYGOR_NPCS}, tomtomApi = tomtomApi,
            saved = saved, zygor = {step = zstep(3, {zway(0.1, 0.2)})},
            rxp = {steps = {rxpStep}, waypoints = {rway(rxpStep, 30, 40)}}})
    end
    local state = guides({tomtom = true}, true)
    state.advance()
    equal(#state.tomtomPoints, 0, "the steps the guides restore at login do not point")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("rxp")
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1438 0.3,0.4", "RestedXP chosen: its step's location")
    state.settings.DQT_ACTIVE_GUIDE:SetValue("zygor")
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1429 0.1,0.2", "Zygor chosen: its step's location")
    equal(state.tomtomRemoved[#state.tomtomRemoved], state.tomtomPoints[#state.tomtomPoints - 1],
        "RestedXP's waypoint goes")
    local count = #state.tomtomPoints
    state.slash("resync")
    equal(#state.tomtomPoints, count + 1, "re-sync points again at the same step")
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1429 0.1,0.2")
    equal(state.tomtomRemoved[#state.tomtomRemoved], state.tomtomPoints[count], "the earlier one goes")
    state.advance()
    equal(#state.tomtomPoints, count + 1, "a rebuild after it does not point again")

    local off = guides({tomtom = false, activeGuide = "zygor"}, true)
    off.advance()
    off.settings.DQT_ACTIVE_GUIDE:SetValue("rxp")
    off.slash("resync")
    equal(#off.tomtomPoints, 0, "the setting off: re-sync leaves TomTom alone")
    equal(#off.tomtomRemoved, 0)

    local none = guides({tomtom = true, activeGuide = "zygor"}, false)
    none.advance()
    none.settings.DQT_ACTIVE_GUIDE:SetValue("rxp")
    none.slash("resync")
    equal(none.said("Re-synced with RestedXP's current step."), true, "without TomTom: no error")
end)

test("zygor location: the current waypoint goal, or the next it can point at; not sticky steps", function()
    local state = fixture({quests = TWO_QUESTS, questie = {npcs = ZYGOR_NPCS}, tomtomApi = true, saved = {tomtom = true},
        zygor = {step = zstep(3, {zway(0.1, 0.2)})}})
    equal(#state.tomtomPoints, 0, "not the step Zygor restores at login")
    state.advance()
    local hidden = zway(0.3, 0.3)
    function hidden:IsVisible() return false end
    state.zygorStep(zstep(4, {
        hidden,
        zway(0.4, 0.4, {force_noway = true}),
        zway(0.5, 0.5, {action = "mapmarker"}),
        zgoal({action = "kill", target = "Gnoll Runt", targetid = 40}),
        zway(0.6, 0.7),
        zway(0.8, 0.9),
    }))
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1429 0.6,0.7", "the first it can point at")
    equal(#state.waypoints, 0, "not the mob's spawn")
    local count = #state.tomtomPoints
    local step = zstep(5, {zway(0.11, 0.12), zway(0.13, 0.14)})
    step.current_waypoint_goal_num = 2
    state.zygorStep(step)
    state.advance()
    equal(#state.tomtomPoints, count + 1)
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1429 0.13,0.14", "Zygor's current waypoint goal")
    step.current_waypoint_goal_num = 1
    state.zygorSend("ZGV_STEP_WAYPOINT_CHANGED", step, 1)
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1429 0.11,0.12", "its own message moves the arrow")
    equal(state.tomtomRemoved[#state.tomtomRemoved], state.tomtomPoints[#state.tomtomPoints - 1], "the earlier one goes")
    local sticky = zstep(90, {zway(0.5, 0.5)})
    state.env.ZygorGuidesViewer.CurrentStickies = {sticky}
    count = #state.tomtomPoints
    state.zygorSend("ZGV_GOAL_PROGRESS", 5, 1)
    state.advance()
    equal(#state.tomtomPoints, count, "a sticky step does not take Zygor's arrow, nor this one")
end)

test("zygor location: without one, today's path; bad fields count as none; a quest focus takes it back", function()
    local state = fixture({quests = TWO_QUESTS, questie = {npcs = ZYGOR_NPCS}, tomtomApi = true, saved = {tomtom = true},
        zygor = {step = zstep(3, {zway(0.1, 0.2)})}})
    state.advance()
    state.zygorStep(zstep(4, {zkill("Murloc Forager", 41)}))
    state.advance()
    equal(state.waypoints[#state.waypoints], "Murloc Forager 12 30,40", "no location")
    equal(#state.tomtomPoints, 0)
    local stringMap = zway(0.2, 0.2)
    stringMap.map = "Elwynn Forest"
    state.zygorStep(zstep(5, {stringMap, zkill("Gnoll Runt", 40)}))
    state.advance()
    equal(#state.tomtomPoints, 0, "a map that is no number")
    equal(state.waypoints[#state.waypoints], "Gnoll Runt 12 10,20")
    state.zygorStep(zstep(6, {zway(0.3, 0.4)}))
    state.advance()
    equal(state.tomtomPoints[#state.tomtomPoints].text, "1429 0.3,0.4", "a travel step that names no one")
    local count, before = #state.tomtomPoints, #state.waypoints
    state.questieUtils:FocusQuest(1)
    state.advance()
    equal(#state.tomtomPoints, count, "Questie's focus changed last")
    equal(#state.waypoints, before + 1)
end)

test("zygor: TomTom needs its switch, TomTom, and Questie", function()
    local off = fixture({quests = TWO_QUESTS, questie = {npcs = ZYGOR_NPCS}, tomtom = true,
        zygor = {step = zstep(3, {zkill("Gnoll Runt", 40)})}})
    off.zygorStep(zstep(4, {zkill("Murloc Forager", 41)}))
    off.advance()
    equal(#off.waypoints, 0, "off by default")
    off.settings.DQT_TOMTOM:SetValue(true)
    equal(off.waypoints[#off.waypoints], "Murloc Forager 12 30,40", "turning it on points now")
    local none = fixture({quests = TWO_QUESTS, questie = {npcs = ZYGOR_NPCS}, saved = {tomtom = true},
        zygor = {step = zstep(3, {zkill("Gnoll Runt", 40)})}})
    none.zygorStep(zstep(4, {zkill("Murloc Forager", 41)}))
    none.advance()
    equal(#none.waypoints, 0, "no TomTom")
    local bare = fixture({quests = TWO_QUESTS, tomtom = true, saved = {tomtom = true},
        zygor = {step = zstep(3, {zkill("Gnoll Runt", 40)})}})
    bare.zygorStep(zstep(4, {zkill("Murloc Forager", 41)}))
    bare.advance()
    contains(bare.macro(), "/targetexact Murloc Forager", "no Questie: the macro still follows")
end)

test("with sync on, a focus from the game's journal says (Focus), not (Questie), also with a guide chosen", function()
    -- Dyre, 1.9.0: "it says questie even if I select in the in-game journal". DQT's own
    -- copy to Questie's tracker ran its Questie hook, which took the focus as Questie's.
    local state = fixture({quests = THREE_QUESTS, focus = 1, questie = {focus = 1, superTrack = true},
        saved = {syncFocus = true}})
    state.advance(3)
    state.focus = 3
    state.emit("SUPER_TRACKING_CHANGED")
    state.advance()
    equal(state.env.Questie.db.char.TrackerFocus, 3, "copied to Questie's tracker")
    contains(state.macro(), "/targetexact Kobold")
    contains(boxLines(state)[1], "(Focus)")
    state.advance(5)
    contains(boxLines(state)[1], "(Focus)", "and stays so")
    -- RestedXP chosen as the active guide: your journal focus still wins over its step.
    local rxp = fixture({quests = THREE_QUESTS, focus = 2, questie = {focus = 2, superTrack = true}, db = RXP_DB,
        saved = {syncFocus = true, activeGuide = "rxp"}, rxp = {steps = {rxpStepThree()}}})
    contains(rxp.macro(), "/targetexact Zenn Foulhoof", "RestedXP's step at login")
    rxp.advance(3)
    rxp.focus = 3
    rxp.emit("SUPER_TRACKING_CHANGED")
    rxp.advance()
    contains(rxp.macro(), "/targetexact Kobold", "your focus wins until the guide's next step")
    equal(rxp.env.Questie.db.char.TrackerFocus, 3)
    contains(boxLines(rxp)[1], "(Focus)")
    rxp.advance(5)
    contains(boxLines(rxp)[1], "(Focus)")
end)

-- "Target with" (Dyre, 2026-11-29): real quest mob names, as a player's hit list.
local TYPICAL_NAMES = {"Moonstalker Runt", "Rabid Thistle Bear", "Darkshore Thresher", "Blackwood Pathfinder",
    "Greymist Coastrunner", "Moonstalker Sire", "Blackwood Windtalker", "Encrusted Tide Crawler"}
local SHORT_NAMES = {"Mangy Wolf", "Timber Wolf", "Kobold Vermin", "Defias Thug", "Young Wolf", "Gnoll Runt",
    "Kobold Worker", "Forest Spider"}

local function addAll(state, names)
    for _, name in ipairs(names) do
        state.slash("add_exact " .. name)
    end
end

local function initializerFor(state, variable)
    for _, object in ipairs(state.registered.initializers) do
        if object.setting and object.setting.variable == variable then
            return object
        end
    end
end

local function bindingRow(state, action)
    for _, object in ipairs(state.registered.initializers) do
        if object.bindingIndex and state.bindingList[object.bindingIndex] == action then
            return object
        end
    end
end

test("capacity: the macro (255) and the button (256) each hold 2 to 4 real quest names", function()
    local state = fixture()
    local function count(names, opener, limit)
        local targets = {}
        for round = 0, 2 do
            for _, name in ipairs(names) do
                targets[#targets + 1] = {name = round > 0 and (name .. " " .. round) or name, exact = true}
            end
        end
        local settings = {mark = true, mobMarker = 8, npcMarker = 4, opener = opener}
        local built = state.dqt.BuildMacro(targets, settings, limit)
        equal(#built.body <= limit, true, "within the limit")
        return #built.kept
    end
    local none, attack, long = state.dqt.OPENER_NONE, state.dqt.OPENER_ATTACK, string.rep("x", 40)
    equal(count(TYPICAL_NAMES, none, 255), 3, "typical names, default markers, no opener")
    equal(count(TYPICAL_NAMES, attack, 255), 3)
    equal(count(TYPICAL_NAMES, long, 255), 2, "a 40-letter spell opener")
    equal(count(SHORT_NAMES, none, 255), 4, "short names")
    equal(count(SHORT_NAMES, long, 255), 2)
    equal(state.dqt.MACRO_TARGETS_ESTIMATE, 3, "the measured estimate")
    -- The button, at the measured 256: the same counts.
    local limit = state.dqt.BUTTON_LIMIT
    equal(count(TYPICAL_NAMES, none, limit), 3)
    equal(count(TYPICAL_NAMES, attack, limit), 3)
    equal(count(TYPICAL_NAMES, long, limit), 2)
    equal(count(SHORT_NAMES, none, limit), 4)
    equal(count(SHORT_NAMES, long, limit), 2)
end)

test("target with: Button is the default; a choice saved before 1.9.0 does not come back", function()
    local state = fixture({saved = {targetMode = "macro"}, quests = CONDOR_QUEST, focus = 101})
    local db = state.env.DyresQuestTargetingDB
    equal(db.targetWith, "button")
    equal(db.targetMode, nil)
    equal(#state.character, 0, "no macro")
    equal(state.env.DyresQuestTargetingButton.shown, true)
    equal(state.settings.DQT_TARGET_WITH:GetValue(), "button")
    local tip = initializerFor(state, "DQT_TARGET_WITH").tooltip
    equal(tip, "Target with the target button, the \"! Target (DQT)\" macro, or both. You put the macro on an "
        .. "action bar from the Macros window (/macro).", "no capacity claim")
    local labels = state.dqt.TARGET_WITH_LABELS
    equal(labels.button .. "," .. labels.macro .. "," .. labels.both, "Button,Macro,Both", "plain labels")
    local macro = fixture({saved = {targetWith = "macro"}})
    equal(macro.said("DQT:   Ready. Press the \"! Target (DQT)\" macro; /dqt list shows what it targets, /dqt opens "
        .. "the settings."), true, "the login line names the macro")
    local broken = fixture({saved = {targetWith = "both please"}})
    equal(broken.env.DyresQuestTargetingDB.targetWith, "button", "repaired on load")
end)

test("target with: Macro writes the macro, hides the button, and lists only what fits", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    addAll(state, TYPICAL_NAMES)
    local button = state.env.DyresQuestTargetingButton
    equal(#state.dqt.current.kept, 10, "the button's groups hold all 10")
    equal(#state.dqt.current.dropped, 0)
    state.clear()
    state.settings.DQT_TARGET_WITH:SetValue("macro")
    equal(#state.character, 1)
    local macro = state.character[1]
    equal(macro.name, MACRO)
    equal(macro.icon, 132177)
    equal(#macro.body <= 255, true)
    equal(macro.body, state.buttonText(), "the button's key does what the macro does")
    contains(macro.body, "/targetexact [noexists][dead] ", "live first, as the button")
    equal(#state.dqt.current.kept, 3, "3 of the names fit")
    equal(state.said("DQT: Made the macro \"! Target (DQT)\". Put it on an action bar from the Macros window "
        .. "(/macro)."), true)
    equal(button.shown, false, "the button hides")
    -- The box and /dqt list show the macro's limit.
    local lines = table.concat(boxLines(state), "\n")
    contains(lines, state.dqt.LEFT_OUT_TITLE)
    state.clear()
    state.slash("list")
    equal(state.said("DQT: The macro looks for, most wanted first:"), true)
    equal(state.said("DQT: " .. state.dqt.LEFT_OUT_TITLE .. ":"), true)
    -- The button's rows grey out, never hidden; the other key rows stay live.
    equal(initializerFor(state, "DYRE_DYRESQUESTTARGETING_BUTTON_SCALE"):Enabled(), false)
    equal(initializerFor(state, "DYRE_DYRESQUESTTARGETING_BUTTON_OPACITY"):Enabled(), false)
    equal(bindingRow(state, BUTTON_BINDING):Enabled(), false)
    for _, action in ipairs({"DQT_ADD_TARGET", "DQT_ADD_TARGET_EXACT", "DQT_REMOVE_TARGET", "DQT_CLEAR_HIT_LIST",
            "DQT_RESYNC"}) do
        equal(bindingRow(state, action):Enabled(), true, action)
    end
    -- Progress rewrites it; an unchanged text is not written again.
    local writes = state.writes
    state.slash("list")
    equal(state.writes, writes, "written only when the text changes")
    state.slash("remove Encrusted Tide Crawler")
    equal(state.writes, writes + 1)
    lacks(state.character[1].body, "Encrusted")
    equal(#state.character, 1, "one macro")
end)

test("target with: Both keeps the button and writes the macro, each with about the same names", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    addAll(state, TYPICAL_NAMES)
    state.settings.DQT_TARGET_WITH:SetValue("both")
    equal(state.env.DyresQuestTargetingButton.shown, true)
    equal(#state.dqt.current.kept, 10, "the box and the list show the button's: all of them")
    equal(state.character[1].body, state.buttonText(), "the macro is group 1")
    local lines = table.concat(boxLines(state), "\n")
    contains(lines, "Not in the macro (7)", "what the macro misses, which the button still reaches")
    lacks(lines, state.dqt.LEFT_OUT_TITLE)
    equal(#state.character[1].body <= 255, true)
    equal(#state.buttonText() <= 256, true)
    contains(state.character[1].body, "/targetexact Encrusted Tide Crawler", "the most wanted name first")
    equal(initializerFor(state, "DYRE_DYRESQUESTTARGETING_BUTTON_SCALE"):Enabled(), true)
    equal(bindingRow(state, BUTTON_BINDING):Enabled(), true)
    equal(state.dqt.AfterCombatText(), " The target button and the macro update after combat.")
end)

test("target with: back to Button deletes our macro by exact name, out of combat", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101,
        characterMacros = {{name = "! Target (DQT) 2", body = "/say mine"}}})
    state.settings.DQT_TARGET_WITH:SetValue("macro")
    equal(#state.character, 2)
    state.clear()
    state.combat = true
    state.settings.DQT_TARGET_WITH:SetValue("button")
    equal(#state.character, 2, "macros change only out of combat")
    equal(state.dqt.TargetsPending(), true)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(#state.character, 1)
    equal(state.character[1].name, "! Target (DQT) 2", "only the exact name")
    equal(state.said("DQT: Deleted the \"! Target (DQT)\" macro: the target button does the targeting now."), true)
    equal(state.env.DyresQuestTargetingButton.shown, true, "the button is back")
    -- Button at login deletes nothing: a macro of that name made then is the player's.
    state.character[2] = {name = MACRO, body = "/say mine now"}
    state.slash("add Wolf")
    equal(#state.character, 2, "kept")
end)

test("target with: in combat, Macro waits; the button hides when combat ends", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local button = state.env.DyresQuestTargetingButton
    state.combat = true
    state.settings.DQT_TARGET_WITH:SetValue("macro")
    equal(#state.character, 0)
    equal(button.shown, true, "nothing secure changes in combat")
    state.clear()
    state.slash("add Wolf")
    equal(state.said("The macro updates after combat."), true)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(#state.character, 1)
    contains(state.character[1].body, "/tar Wolf")
    equal(button.shown, false)
end)

test("target with: the one-time delete of the old macro never takes one made by choosing Macro", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.settings.DQT_TARGET_WITH:SetValue("macro")
    local db = state.env.DyresQuestTargetingDB
    equal(db.oldMacroRemoved, true)
    -- /reload: the macro stays, and nothing says it is gone.
    local again = fixture({saved = db, characterMacros = state.character, quests = CONDOR_QUEST, focus = 101})
    equal(#again.character, 1)
    equal(again.said("macro is gone"), false)
    -- A character that never ran the delete, given Macro by a profile copy: kept too.
    local copied = fixture({saved = {targetWith = "macro"}, quests = CONDOR_QUEST, focus = 101,
        characterMacros = {{name = MACRO, body = "/cleartarget"}}})
    equal(#copied.character, 1)
    contains(copied.character[1].body, "Dire Condor", "now DQT's macro again")
    equal(copied.said("macro is gone"), false)
    equal(copied.env.DyresQuestTargetingDB.oldMacroRemoved, true)
end)

test("target button opacity: 80% by default, at least 80% under the mouse, fully shown while unlocked", function()
    local state = fixture()
    local button = state.env.DyresQuestTargetingButton
    local setting = state.settings.DYRE_DYRESQUESTTARGETING_BUTTON_OPACITY
    state.env.GameTooltip = {SetOwner = function() end, SetText = function() end, AddLine = function() end,
        Show = function() end, Hide = function() end}
    equal(setting.default, 80, "the gold default mark")
    equal(button.alpha, 0.8)
    setting:SetValue(0)
    equal(button.alpha, 0, "0% is allowed")
    button.scripts.OnEnter(button)
    equal(button.alpha, 0.8, "never clicked unseen")
    button.scripts.OnLeave(button)
    equal(button.alpha, 0)
    setting:SetValue(95)
    button.scripts.OnEnter(button)
    equal(button.alpha, 0.95, "the setting, when higher")
    button.scripts.OnLeave(button)
    setting:SetValue(20)
    state.toolkit.Unlock()
    equal(button.alpha, 1, "unlocked: fully shown")
    state.toolkit.Lock()
    equal(button.alpha, 0.2)
    state.combat = true
    setting:SetValue(40)
    equal(button.alpha, 0.4, "SetAlpha is fine in combat")
end)

-- /dqt button_probe (Dyre, 2026-11-29): finds the button's real text limit in client.
local function probeLines(text)
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    return lines
end

test("button probe: exactly n letters, filler DQT ignores, and a ruler on the last line", function()
    local state = fixture()
    for _, n in ipairs({40, 41, 55, 56, 255, 256, 257, 260, 270, 271, 272, 273, 510, 511, 1023, 1024, 2047,
            2048, 4095, 4096, 8191}) do
        local text, ruler, start = state.dqt.ProbeText(n)
        equal(#text, n, "exactly " .. n)
        local lines = probeLines(text)
        equal(lines[#lines], "/dqt probe_hit " .. ruler, "the ruler line last")
        equal(text:sub(start), ruler, "the ruler runs to the end")
        equal(ruler:find("^[0-9]+$") ~= nil, true)
        equal(#lines[#lines] <= 255, true)
        for index = 1, #lines - 1 do
            equal(#lines[index] <= 255, true, "a chat line's limit")
            equal(lines[index]:find("^/dqt probe_fill") ~= nil, true, "filler: " .. lines[index])
        end
    end
    equal(#state.dqt.ProbeText(255), 255)
    equal(probeLines(state.dqt.ProbeText(255))[2], nil, "up to 255 letters, one line")
    -- The filler does nothing.
    state.clear()
    state.slash("probe_fill xxxx")
    equal(#state.messages, 0, "silent")
    state.slash("probe_hit 123")
    contains(state.last(), "no probe is running", "a press after off or /reload")
end)

-- What a press prints when the client runs only the first `ran` letters.
local function pressProbe(state, ran)
    local text = state.buttonText():sub(1, ran)
    local lines = probeLines(text)
    local last = lines[#lines]
    state.clear()
    if last:find("^/dqt probe_hit") then
        state.slash((last:gsub("^/dqt ", "")))
    end
    return state.messages[#state.messages]
end

test("button probe: a press says all letters ran, or exactly how many did", function()
    local state = fixture()
    state.slash("button_probe 260")
    equal(pressProbe(state, 260), "DQT: button probe: all 260 letters ran.")
    -- Dyre's client: only the first 256 letters ran.
    equal(pressProbe(state, 256), "DQT: button probe: cut. The client ran only 256 of the 260 letters.")
    equal(pressProbe(state, 33), "DQT: button probe: cut. The client ran only 33 of the 260 letters.")
    -- "/dqt probe_hit" alone: its space may have been trimmed.
    local _, _, start = state.dqt.ProbeText(260)
    equal(pressProbe(state, start - 1), "DQT: button probe: cut. The client ran only " .. (start - 2) .. " or "
        .. (start - 1) .. " of the 260 letters.")
    equal(pressProbe(state, start - 2), "DQT: button probe: cut. The client ran only " .. (start - 2) .. " or "
        .. (start - 1) .. " of the 260 letters.")
    state.slash("button_probe 512")
    equal(pressProbe(state, 300), "DQT: button probe: cut. The client ran only 300 of the 512 letters.")
    equal(pressProbe(state, 256), nil, "a cut before the last line prints nothing")
    state.slash("button_probe 100")
    equal(pressProbe(state, 100), "DQT: button probe: all 100 letters ran.")
    state.clear()
    state.slash("probe_hit 99x")
    contains(state.last(), "the last line arrived changed")
end)

test("button probe: default 1023, read back, refusals, and combat", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    local before = state.buttonText()
    state.clear()
    state.slash("button_probe")
    equal(#state.buttonText(), 1023)
    equal(state.said("DQT: button probe: asked 1023, set 1023, read back 1023."), true)
    equal(state.said("Press the target button now: chat says whether all 1023 letters ran"), true)
    state.slash("button_probe 2048")
    equal(#state.buttonText(), 2048)
    for _, bad in ipairs({"39", "8192", "abc", "12.5", "-50"}) do
        state.clear()
        state.slash("button_probe " .. bad)
        equal(#state.buttonText(), 2048, "refused: " .. bad)
        contains(state.last(), "Use /dqt button_probe [n]")
    end
    state.combat = true
    state.clear()
    state.slash("button_probe 1500")
    equal(state.last(), "DQT: The button probe starts out of combat only. Nothing changed.")
    state.slash("button_probe off")
    equal(state.last(), "DQT: The button probe ends out of combat. Nothing changed.")
    equal(#state.buttonText(), 2048, "off waits for the end of combat too")
    state.combat = false
    state.slash("button_probe off")
    equal(state.buttonText(), before, "the targeting is back")
end)

test("button probe: rebuilds wait; off writes the skipped rebuild; debug says so", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.slash("button_probe 1100")
    state.slash("add Goretusk")
    state.advance()
    equal(#state.buttonText(), 1100, "a rebuild does not overwrite the probe")
    state.clear()
    state.slash("debug")
    equal(state.said("DQT: debug button probe active: 1100 letters; /dqt button_probe off ends it."), true)
    state.clear()
    state.slash("button_probe off")
    equal(state.said("DQT: Button probe off: the target button targets again."), true)
    contains(state.buttonText(), "/cleartarget\n/tar Goretusk\n", "the skipped rebuild")
    lacks(state.buttonText(), "probe")
    state.clear()
    state.slash("button_probe off")
    equal(state.last(), "DQT: No button probe is running.")
end)

test("button probe: shows the button with Macro only, and hides it again at off", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = {targetWith = "macro"}})
    local button = state.env.DyresQuestTargetingButton
    equal(button.shown, false)
    state.slash("button_probe 600")
    equal(button.shown, true, "shown for the test")
    state.slash("add Wolf")
    equal(button.shown, true)
    state.slash("button_probe off")
    equal(button.shown, false)
    local bare = fixture({noToolkit = true})
    bare.slash("button_probe")
    equal(bare.last(), "DQT: The button probe needs the target button, which needs Dyre's Toolkit.")
end)

-- /dqt cycle_probe and /dqt scan_probe (Dyre, 2026-11-29: "build the probes from your
-- design"). The secure wrap is simulated as SecureHandlers.lua's Wrapped_Click runs
-- it: the pre-snippet, then the button's action (the macro text, run here line by
-- line), then the post-snippet when the pre-snippet returned a message, then PostClick.
local function withWrap(state)
    state.env.SecureHandlerWrapScript = function(frame, script, header, pre, post)
        equal(script, "OnClick")
        equal(header.template, "SecureHandlerBaseTemplate")
        state.wrap = {frame = frame, pre = pre, post = post}
    end
end

-- "Keep my target in combat": the stop line's conditions, in combat with a live hostile.
local function keepHolds(state)
    return state.combat == true and state.target ~= nil and not state.targetDead and not state.targetFriendly
end

local function readTarget(state)
    return function(text)
        if text == "[combat,exists,harm,nodead] hold" then
            return keepHolds(state) and "hold" or nil
        end
        equal(text, "[@target,exists,nodead] live; [@target,exists] dead; none")
        if not state.target then return "none" end
        return state.targetDead and "dead" or "live"
    end
end

local function runMacroText(state, text)
    for line in (text .. "\n"):gmatch("(.-)\n") do
        if line == "/stopmacro [combat,exists,harm,nodead]" then
            if keepHolds(state) then
                state.stopped = (state.stopped or 0) + 1
                return
            end
        elseif line:find("^/dqt ") then
            state.slash(line:sub(6))
        elseif line == "/cleartarget" then
            state.target, state.targetDead = nil, nil
        elseif line:find("^/targetexact ") then
            local rest = line:sub(14)
            local live = state.target and not state.targetDead
            local conditional = rest:find("^%[noexists%]%[dead%]")
            local name = rest:gsub("^%[noexists%]%[dead%] ?", "")
            if not (conditional and live) and state.near and state.near[name] then
                state.target, state.targetDead = name, nil
                state.emit("PLAYER_TARGET_CHANGED")
            end
        end
    end
end

local function pressWrapped(state, mouse, down)
    mouse = mouse or "LeftButton"
    local button = state.env.DyresQuestTargetingButton
    local handle = {}
    function handle:GetAttribute(key) return button:GetAttribute(key) end
    -- Restricted code may change its own protected button in combat (RestrictedFrames.lua
    -- HANDLE:SetAttribute), so this skips the mock's insecure-code guard.
    function handle:SetAttribute(key, value)
        button.attributes = button.attributes or {}
        button.attributes[key] = value
    end
    local function run(snippet, signature, ...)
        local chunk = assert(loadstring("local " .. signature .. " = ...\n" .. snippet))
        setfenv(chunk, {SecureCmdOptionParse = readTarget(state),
            GetMouseButtonClicked = function() return state.mouseClick end})
        return chunk(handle, ...)
    end
    local newButton, message = run(state.wrap.pre, "self, button, down", mouse, down)
    equal(newButton, nil, "the pre-snippet never changes the mouse button")
    -- As SecureActionButton_OnClick: the action on the release; with pressAndHoldAction,
    -- a key also acts on the press ("type") and its release runs "typerelease".
    local holds = button:GetAttribute("pressAndHoldAction") and not state.mouseClick
    if mouse == "LeftButton" and (not down or holds) then
        runMacroText(state, button:GetAttribute("*macrotext1"))
    end
    if message ~= nil then
        run(state.wrap.post, "self, message, button, down", message, mouse, down)
    end
    if button.scripts.PostClick then
        button.scripts.PostClick(button, mouse, down)
    end
end

test("cycle probe: each press runs the next group, in combat too, and wraps", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    withWrap(state)
    local before = state.buttonText()
    state.slash("cycle_probe 4 Mangy Wolf")
    contains(state.last(), "cycle probe: 4 groups set, group 2 and 3 target Mangy Wolf.")
    local groups = state.dqt.CycleGroupTexts(4, "Mangy Wolf")
    equal(groups[1], "/dqt probe_group 1")
    equal(groups[2], "/dqt probe_group 2\n/cleartarget\n/targetexact Mangy Wolf")
    equal(groups[3], "/dqt probe_group 3\n/cleartarget\n/targetexact [noexists][dead]Mangy Wolf", "no space")
    equal(groups[4], "/dqt probe_group 4\n/tm [harm,nodead]!8;[exists,nodead]!4", "the spaceless marker line")
    state.near = {["Mangy Wolf"] = true}
    state.clear()
    pressWrapped(state)
    equal(state.messages[1], "DQT: cycle probe: group 1 ran.", "the swap takes effect on the same press")
    equal(state.messages[2], "DQT: cycle probe: press 1 chose group 1; target before none, after none.")
    state.clear()
    pressWrapped(state)
    equal(state.messages[1], "DQT: cycle probe: group 2 ran.")
    equal(state.messages[2], "DQT: cycle probe: press 2 chose group 2; target before none, after live.",
        "the post-snippet sees the target this press found")
    state.targetDead = true
    state.combat = true
    state.clear()
    pressWrapped(state)
    equal(state.messages[1], "DQT: cycle probe: group 3 ran.")
    equal(state.messages[2], "DQT: cycle probe: press 3 chose group 3; target before dead, after live, in combat.")
    pressWrapped(state)
    state.clear()
    pressWrapped(state)
    equal(state.messages[1], "DQT: cycle probe: group 1 ran.", "the counter wraps")
    -- The right button and the press's down half change nothing.
    state.clear()
    pressWrapped(state, "LeftButton", true)
    pressWrapped(state, "RightButton")
    equal(state.env.DyresQuestTargetingButton:GetAttribute("dqt-probe-index"), 1)
    -- Rebuilds wait; off puts the targeting back, out of combat.
    state.slash("add Goretusk")
    equal(state.env.DyresQuestTargetingButton:GetAttribute("dqt-probe-count"), 4)
    state.slash("cycle_probe off")
    equal(state.last(), "DQT: The cycle probe ends out of combat. Nothing changed.")
    state.combat = false
    state.slash("cycle_probe off")
    equal(state.said("DQT: Cycle probe off: the target button targets again."), true)
    equal(state.env.DyresQuestTargetingButton:GetAttribute("dqt-probe-count"), 0)
    equal(state.env.DyresQuestTargetingButton:GetAttribute("dqt-probe-group1"), nil)
    contains(state.buttonText(), "/tar Goretusk", "the skipped rebuild")
    lacks(state.buttonText(), "probe")
    equal(before ~= state.buttonText(), true)
    -- With the count at 0, the wrap does nothing to a normal press.
    local text = state.buttonText()
    pressWrapped(state)
    equal(state.buttonText(), text)
end)

test("cycle probe updown: a key-down runs a group; the key-up runs the next, or nothing after a find", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    withWrap(state)
    state.slash("cycle_probe updown 4 Mangy Wolf")
    contains(state.last(), "key-down and key-up each run")
    local button = state.env.DyresQuestTargetingButton
    equal(button:GetAttribute("pressAndHoldAction"), true)
    equal(button:GetAttribute("typerelease"), "macro")
    state.near = {}
    -- Key press 1: down runs group 1 (finds nothing), up runs group 2 (no wolf near).
    state.clear()
    pressWrapped(state, "LeftButton", true)
    pressWrapped(state, "LeftButton", false)
    equal(state.messages[1], "DQT: cycle probe: group 1 ran.")
    equal(state.messages[2], "DQT: cycle probe: press 1 (down, mouse none) chose group 1; target before none, "
        .. "after none.")
    equal(state.messages[3], "DQT: cycle probe: group 2 ran.")
    equal(state.messages[4], "DQT: cycle probe: press 2 (up, mouse none) chose group 2; target before none, "
        .. "after none.")
    -- Key press 2: down runs group 3 and finds the wolf, so up runs nothing.
    state.near = {["Mangy Wolf"] = true}
    state.clear()
    pressWrapped(state, "LeftButton", true)
    pressWrapped(state, "LeftButton", false)
    equal(state.messages[1], "DQT: cycle probe: group 3 ran.")
    contains(state.messages[2], "chose group 3; target before none, after live.")
    equal(state.messages[3], "DQT: cycle probe: the key-up ran nothing.")
    contains(state.messages[4], "(up, mouse none) skipped (the key-down found a mob); target before live, after live.")
    equal(state.target, "Mangy Wolf", "the find stays")
    -- A mouse click acts once, on the release: its down half runs nothing.
    state.mouseClick = "LeftButton"
    state.clear()
    pressWrapped(state, "LeftButton", true)
    pressWrapped(state, "LeftButton", false)
    equal(#state.messages, 2)
    equal(state.messages[1], "DQT: cycle probe: group 4 ran.")
    contains(state.messages[2], "(up, mouse LeftButton) chose group 4")
    state.mouseClick = nil
    state.slash("cycle_probe off")
    equal(button:GetAttribute("pressAndHoldAction"), nil)
    equal(button:GetAttribute("typerelease"), nil)
end)

test("cycle probe: limits, the name, combat, and a client without the wrap", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    state.slash("cycle_probe")
    equal(state.last(), "DQT: The cycle probe needs SecureHandlerWrapScript, which this client lacks.")
    withWrap(state)
    for _, bad in ipairs({"1", "9"}) do
        state.slash("cycle_probe " .. bad)
        contains(state.last(), "Use /dqt cycle_probe [updown] [n] [name]")
    end
    state.slash("cycle_probe 3 Bad;Name")
    equal(state.last(), "DQT: A name cannot contain \";\" or a line break.")
    state.target = "Kobold Vermin"
    state.slash("cycle_probe")
    contains(state.last(), "4 groups set, group 2 and 3 target Kobold Vermin.", "the target's name by default")
    -- "%t" typed in chat is not expanded by the client: the probe reads the target.
    state.slash("cycle_probe 4 %T")
    contains(state.last(), "4 groups set, group 2 and 3 target Kobold Vermin.", "%T is the target")
    state.slash("cycle_probe %t")
    contains(state.last(), "group 2 and 3 target Kobold Vermin.")
    state.target = nil
    state.slash("cycle_probe 4 %t")
    equal(state.last(), "DQT: Target a mob, or type its name.", "no target: one line")
    state.slash("cycle_probe 2")
    contains(state.last(), "2 groups set, no name")
    equal(state.env.DyresQuestTargetingButton:GetAttribute("dqt-probe-group3"), nil, "old groups cleared")
    state.combat = true
    state.slash("cycle_probe 3")
    equal(state.last(), "DQT: The cycle probe starts out of combat only. Nothing changed.")
end)

-- Units the scan probe reads: state.units[token] = {guid, id, name, dead, player, near, far, plate}.
local function withUnits(state)
    local env = state.env
    state.units = {}
    local function unit(token)
        if token == "target" and state.target then
            return state.units.target or {name = state.target}
        end
        return state.units[token]
    end
    env.UnitExists = function(token) return unit(token) ~= nil end
    env.UnitName = function(token)
        if token == "player" then return "Dyre" end
        local u = unit(token)
        return u and u.name
    end
    env.UnitGUID = function(token) local u = unit(token) return u and u.guid end
    env.UnitIsPlayer = function(token) local u = unit(token) return u and u.player or false end
    env.UnitIsDead = function(token) local u = unit(token) return u and u.dead or false end
    env.C_CreatureInfo = {GetCreatureID = function(guid)
        equal(state.secrets[guid], nil, "never a secret GUID")
        for _, u in pairs(state.units) do if u.guid == guid then return u.id end end
    end}
    env.CheckInteractDistance = function(token, index)
        local u = unit(token)
        if state.tierRefused then error("blocked") end
        return u and ((index == 3 and u.near) or (index == 4 and (u.near or u.far))) or false
    end
    env.C_NamePlate = {GetNamePlateForUnit = function(token) local u = unit(token) return u and u.plate or nil end}
    env.C_CVar = {GetCVar = function(name) equal(name, "nameplateMaxDistance") return "45" end}
end

test("scan probe: one line per new unit, secrets named, a summary, and a saved log", function()
    local state = fixture({db = DB, focus = 101, quests = CONDOR_QUEST})
    withUnits(state)
    state.slash("scan_probe")
    contains(state.last(), "scan probe on: nameplateMaxDistance 45, events 6 of 6.")
    state.units.nameplate1 = {guid = "Creature-1", id = 2033, name = "Dire Condor", far = true, plate = {}}
    state.clear()
    state.emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    equal(state.last(), "DQT: scan probe: plate nameplate1, guid ok, id 2033, name Dire Condor, dead no, "
        .. "within 28 yd, plate yes, sought yes, combat no.")
    state.emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    equal(#state.messages, 1, "a unit seen before gives no line")
    state.units.nameplate2 = {guid = "Creature-2", name = "Kobold", plate = {}}
    state.secrets["Creature-2"], state.secrets.Kobold = true, true
    state.combat = true
    state.emit("NAME_PLATE_UNIT_ADDED", "nameplate2")
    equal(state.last(), "DQT: scan probe: plate nameplate2, guid secret, id none, name secret, dead no, "
        .. "beyond 28 yd, plate yes, sought no, combat yes.")
    state.units.mouseover = {guid = "Creature-3", id = 99, name = "Old Bear", dead = true, near = true}
    state.tierRefused = true
    state.emit("UPDATE_MOUSEOVER_UNIT")
    equal(state.last(), "DQT: scan probe: mouseover mouseover, guid ok, id 99, name Old Bear, dead yes, "
        .. "tier refused, plate no, sought no, combat yes.")
    state.units.player2 = {guid = "Player-1", name = "Someone", player = true, plate = {}}
    state.emit("NAME_PLATE_UNIT_ADDED", "player2")
    equal(state.last():find("Someone"), nil, "players are skipped")
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    state.emit("UNIT_DIED", "Creature-1")
    state.combat = false
    state.clear()
    state.slash("scan_probe off")
    equal(state.last(), "DQT: scan probe off: plates at start 0, plates added 4, removed 1, forbidden 0, "
        .. "mouseover 1, target 0, died 1 (GUID secret 0); reads 3: GUID readable 2, secret 1, none 0; names readable 2; sought 1; "
        .. "nameplateMaxDistance 45. Saved: DyresQuestTargetingDB.scanProbeLog.")
    local log = state.env.DyresQuestTargetingDB.scanProbeLog
    equal(#log, 3)
    equal(log[2].guid, "secret")
    equal(type(log[1].at), "number", "each read has its time since the probe started")
    contains(table.concat(state.dqt.PROFILE_CHARACTER_KEYS, ","), "scanProbeLog", "kept with the character")
    state.slash("scan_probe off")
    equal(state.last(), "DQT: No scan probe is running.")
end)

test("scan probe: the chat lines stop at a cap per kind; a client without an event skips it", function()
    local state = fixture()
    withUnits(state)
    state.unknownEvents = {FORBIDDEN_NAME_PLATE_UNIT_ADDED = true}
    state.slash("scan_probe on")
    contains(state.last(), "events 5 of 6. Not on this client: FORBIDDEN_NAME_PLATE_UNIT_ADDED.")
    state.clear()
    -- 25 mouseover reads first: they must not use up the plates' lines (run 1).
    for index = 1, 25 do
        state.units.mouseover = {guid = "Creature-m" .. index, id = index, name = "Hover " .. index}
        state.emit("UPDATE_MOUSEOVER_UNIT")
    end
    equal(#state.messages, 21, "20 mouseover lines and one that says the rest are saved")
    state.clear()
    for index = 1, 25 do
        state.units["nameplate" .. index] = {guid = "Creature-" .. index, id = index, name = "Mob " .. index}
        state.emit("NAME_PLATE_UNIT_ADDED", "nameplate" .. index)
    end
    equal(#state.messages, 21, "the plates get their own 20 lines")
    contains(state.messages[1], "scan probe: plate nameplate1,")
    equal(#state.env.DyresQuestTargetingDB.scanProbeLog, 50)
end)

test("scan probe: a plate for a mob first read by mouseover, plates shown at the start, and status", function()
    local state = fixture()
    withUnits(state)
    -- A plate already shown when the probe starts.
    state.units.nameplate3 = {guid = "Creature-30", id = 30, name = "Early Wolf", plate = {}}
    state.slash("scan_probe")
    equal(state.last(), "DQT: scan probe: plate at start nameplate3, guid ok, id 30, name Early Wolf, dead no, "
        .. "beyond 28 yd, plate yes, sought no, combat no.")
    -- Run 1 (Dyre, 2026-11-29): the mouseover read came first, and the plate line for
    -- the same mob was dropped as already seen.
    state.units.mouseover = {guid = "Creature-7", id = 7, name = "Wildthorn Stalker", plate = {}}
    state.emit("UPDATE_MOUSEOVER_UNIT")
    state.units.nameplate1 = state.units.mouseover
    state.clear()
    state.emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    equal(state.last(), "DQT: scan probe: plate nameplate1, guid ok, id 7, name Wildthorn Stalker, dead no, "
        .. "beyond 28 yd, plate yes, sought no, combat no.", "its own line")
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    state.slash("scan_probe status")
    equal(state.last(), "DQT: scan probe status: plates at start 1, plates added 1, removed 1, forbidden 0, "
        .. "mouseover 1, target 0, died 0; reads 3.")
    state.slash("scan_probe")
    contains(state.last(), "scan probe status:", "on while running gives the status")
    state.slash("scan_probe off")
    state.slash("scan_probe status")
    equal(state.last(), "DQT: No scan probe is running.")
end)

test("scan probe: target <name> sets the button and says whether a press made it the target", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    withUnits(state)
    withWrap(state)
    local before = state.buttonText()
    state.slash("scan_probe target Moonstalker Runt")
    equal(state.buttonText(), "/cleartarget\n/targetexact Moonstalker Runt")
    state.units.target = {guid = "Creature-9", id = 2070, name = "Moonstalker Runt"}
    state.near = {["Moonstalker Runt"] = true}
    state.clear()
    runMacroText(state, state.buttonText())
    equal(state.said("DQT: scan probe: Moonstalker Runt became the target, beyond 28 yd, plate no."), true)
    state.slash("add Goretusk")
    equal(state.buttonText(), "/cleartarget\n/targetexact Moonstalker Runt", "rebuilds wait")
    state.slash("scan_probe off")
    equal(state.said("DQT: Scan probe's target test off: the target button targets again."), true)
    contains(state.buttonText(), "/tar Goretusk")
    equal(before ~= state.buttonText(), true)
    state.combat = true
    state.slash("scan_probe target Kobold")
    equal(state.last(), "DQT: The scan probe's target test starts out of combat only. Nothing changed.")
    state.combat = false
    state.target = "Moonstalker Runt"
    state.slash("scan_probe target %T")
    equal(state.buttonText(), "/cleartarget\n/targetexact Moonstalker Runt", "%T is the target")
    state.slash("scan_probe off")
    state.target, state.units.target = nil, nil
    state.slash("scan_probe target")
    equal(state.last(), "DQT: Target a mob, or type its name.")
end)

-- Cycling target groups and the scan (built, Dyre, 2026-11-29).
local function groupCount(state)
    return state.env.DyresQuestTargetingButton:GetAttribute("dqt-groups")
end

local function nextGroup(state)
    return state.env.DyresQuestTargetingButton:GetAttribute("dqt-next")
end

-- Twelve hit list names with the wrap installed (it installs at a write after the
-- client has SecureHandlerWrapScript).
local function cyclingState(options)
    local state = fixture(options or {})
    withWrap(state)
    local names = longHitList(state)
    equal(state.wrap ~= nil, true, "the cycling wrap is installed")
    equal(state.wrap.pre, state.dqt.CYCLE_GROUP_PRE)
    return state, names
end

test("groups: strict priority, each filled to 255, past the cap left out, one group with nothing", function()
    local state = fixture()
    local settings = {mark = true, mobMarker = 8, npcMarker = 4, opener = ""}
    local targets = {}
    for index = 1, 40 do
        targets[index] = {name = (index % 2 == 0) and ("Long Mob Name Number " .. index) or ("Mob " .. index),
            exact = true}
    end
    local packed = state.dqt.PackGroups(targets, settings, 255, 3)
    equal(#packed.groups, 3, "capped")
    local order = {}
    for _, group in ipairs(packed.groups) do
        equal(#group.body <= 255, true)
        for _, target in ipairs(group.names) do order[#order + 1] = target.name end
    end
    -- Strict: names in exact priority order (most wanted, the last, first), no gaps.
    for index, name in ipairs(order) do
        equal(name, targets[#targets - index + 1].name, "strict order at " .. index)
    end
    equal(#packed.kept + #packed.dropped, 40)
    equal(packed.dropped[1].name, targets[#targets - #order].name, "left out from the first that did not fit")
    -- Each group full: the next name would not have fit.
    local first = packed.groups[1]
    equal(#first.body + #("\n/targetexact [noexists][dead] " .. packed.groups[2].names[1].name) > 255, true)
    local empty = state.dqt.PackGroups({}, settings, 255, 3)
    equal(#empty.groups, 1)
    contains(empty.groups[1].body, "nothing to target")
end)

test("cycling: each press runs the next group, back to group 1 after a find, in combat too", function()
    local state, names = cyclingState()
    local count = groupCount(state)
    equal(count >= 3, true)
    equal(nextGroup(state), 1)
    state.near = {}
    pressWrapped(state)
    equal(nextGroup(state), 2, "a miss moves on")
    pressWrapped(state)
    equal(nextGroup(state), 3)
    -- A mob of group 3 is near: that press finds it, and the next starts over.
    local group3 = state.env.DyresQuestTargetingButton:GetAttribute("dqt-group3")
    local wanted = group3:match("/targetexact ([^\n]+)")
    state.near[wanted] = true
    state.combat = true
    pressWrapped(state)
    equal(state.target, wanted, "the press found it, in combat")
    equal(nextGroup(state), 1, "back to group 1 after a find")
    -- With that live target already there, the next press cannot tell a find: a miss.
    state.near[wanted] = nil
    pressWrapped(state)
    equal(nextGroup(state), 2)
    -- Misses wrap.
    state.target = nil
    for _ = 1, count - 1 do pressWrapped(state) end
    equal(nextGroup(state), 1, "wraps")
    -- The end of a fight starts again at group 1; so does a rebuild.
    pressWrapped(state)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(nextGroup(state), 1, "each fight starts at group 1")
    pressWrapped(state)
    state.slash("add_exact Another Mob")
    equal(nextGroup(state), 1, "a rebuild starts at group 1")
    -- The right button and a press's down half change nothing.
    pressWrapped(state, "RightButton")
    pressWrapped(state, "LeftButton", true)
    equal(nextGroup(state), 1)
end)

test("cycling: one group does not cycle; a probe stops it; the macro is plain group 1", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    withWrap(state)
    state.slash("add_exact Kobold")
    equal(groupCount(state), 1)
    local text = state.buttonText()
    pressWrapped(state)
    equal(state.buttonText(), text, "no swap with one group")
    local cycling, names = cyclingState()
    cycling.slash("button_probe 300")
    equal(groupCount(cycling), 0, "no cycling while a probe holds the button")
    cycling.slash("button_probe off")
    equal(groupCount(cycling) >= 3, true, "back after off")
    cycling.settings.DQT_TARGET_WITH:SetValue("both")
    equal(cycling.character[1].body, cycling.env.DyresQuestTargetingButton:GetAttribute("dqt-group1"),
        "the macro is group 1")
    equal(#cycling.character[1].body <= 255, true)
    cycling.settings.DQT_TARGET_WITH:SetValue("macro")
    equal(groupCount(cycling), 1, "Macro alone: one group, what fits in the macro")
    equal(#cycling.dqt.current.dropped > 0, true, "the rest under Not targeted")
end)

-- A plate find for a unit; withUnits mocks the unit APIs.
local function plate(state, token, unit)
    state.units[token] = unit
    state.emit("NAME_PLATE_UNIT_ADDED", token)
    state.advance(1)
end

test("scan: a seen sought mob goes first in group 1 and the button glows; the box keeps its order", function()
    local state, names = cyclingState()
    withUnits(state)
    local boxBefore = table.concat(boxLines(state), "\n")
    local seenName = names[2] -- one of the least wanted, in the last group
    equal(state.dqt.TargetButtonGlowing(), false)
    plate(state, "nameplate1", {guid = "Creature-5", id = 5, name = seenName, plate = {}})
    equal(state.dqt.TargetButtonGlowing(), true, "glows while a sought mob is seen")
    contains(state.buttonText(), "/cleartarget\n/targetexact " .. seenName .. "\n", "the seen mob first")
    equal(nextGroup(state), 1, "the next press gets it")
    contains(state.buttonText(), "/targetexact [noexists][dead] " .. names[#names] .. "\n",
        "then the most wanted of the rest")
    equal(table.concat(boxLines(state), "\n"), boxBefore, "the box stays the priority list")
    -- A press finds it.
    state.near = {[seenName] = true}
    pressWrapped(state)
    equal(state.target, seenName)
    -- Killed: its corpse targeted and its plate gone: back to the plain list, glow off.
    state.units.target = {name = seenName, dead = true}
    state.emit("PLAYER_TARGET_CHANGED")
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    state.advance(1)
    equal(state.dqt.TargetButtonGlowing(), false)
    contains(state.buttonText(), "/cleartarget\n/targetexact " .. names[#names] .. "\n", "the plain list")
end)

test("scan: matches by NPC ID and as the lines target; corpses, secrets, players, and expiry", function()
    local state = fixture({db = DB, focus = 101, quests = CONDOR_QUEST})
    withWrap(state)
    withUnits(state)
    state.slash("add Wolf")
    state.slash("add_exact Old Bear")
    -- A similar entry matches a name containing it, as /tar does.
    plate(state, "nameplate1", {guid = "Creature-1", id = 1, name = "Mangy Wolf"})
    equal(state.dqt.TargetButtonGlowing(), true, "Wolf matches Mangy Wolf")
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    -- An exact entry matches only the whole name.
    plate(state, "nameplate2", {guid = "Creature-2", id = 2, name = "Old Bear Cub"})
    equal(state.dqt.TargetButtonGlowing(), false, "not Old Bear Cub")
    -- The quest's mob by NPC ID, whatever the name reads.
    local condor
    for _, target in ipairs(state.dqt.current.kept) do
        if target.name == "Dire Condor" then condor = target end
    end
    equal(type(condor.id), "number", "QuestieDB gives the ID")
    state.secrets.Hidden = true
    plate(state, "nameplate3", {guid = "Creature-3", id = condor.id, name = "Hidden"})
    equal(state.dqt.TargetButtonGlowing(), true, "by ID with a secret name")
    -- UNIT_DIED drops it.
    state.emit("UNIT_DIED", "Creature-3")
    state.advance(1)
    equal(state.dqt.TargetButtonGlowing(), false)
    -- Secret GUID and name, a player, a dead unit: no find.
    state.secrets["Creature-4"], state.secrets.Ghost = true, true
    plate(state, "nameplate4", {guid = "Creature-4", name = "Ghost"})
    plate(state, "nameplate5", {guid = "Player-5", name = "Mangy Wolf", player = true})
    plate(state, "nameplate6", {guid = "Creature-6", id = 6, name = "Mangy Wolf", dead = true})
    equal(state.dqt.TargetButtonGlowing(), false)
    -- A mouseover find expires after 30 s; a dead target read drops it at once.
    state.units.mouseover = {guid = "Creature-7", id = 7, name = "Mangy Wolf"}
    state.emit("UPDATE_MOUSEOVER_UNIT")
    equal(state.dqt.TargetButtonGlowing(), true)
    state.advance(31)
    equal(state.dqt.TargetButtonGlowing(), false, "expired")
    state.emit("UPDATE_MOUSEOVER_UNIT")
    state.target = "Mangy Wolf"
    state.units.target = {guid = "Creature-7", id = 7, name = "Mangy Wolf", dead = true}
    state.emit("PLAYER_TARGET_CHANGED")
    equal(state.dqt.TargetButtonGlowing(), false, "its corpse targeted drops it")
end)

test("scan: in combat nothing secure changes; the glow shows whenever near; the end of combat applies it", function()
    local state, names = cyclingState()
    withUnits(state)
    local seenName = names[2]
    local plainFirst = state.buttonText()
    state.combat = true
    plate(state, "nameplate1", {guid = "Creature-5", id = 5, name = seenName})
    equal(state.buttonText(), plainFirst, "no secure change in combat")
    equal(state.dqt.TargetButtonGlowing(), true, "glows at once in combat (Dyre: \"Glow whenever near\")")
    -- Presses run the groups as they stand; the glow stays while it is seen.
    state.near = {}
    pressWrapped(state)
    equal(nextGroup(state), 2)
    equal(state.dqt.TargetButtonGlowing(), true)
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    contains(state.buttonText(), "/cleartarget\n/targetexact " .. seenName .. "\n", "applied after combat")
    equal(nextGroup(state), 1)
    equal(state.dqt.TargetButtonGlowing(), true)
end)

test("debug lists the groups, the counter, and the seen set; /dqt list stays the priority list", function()
    local state, names = cyclingState()
    withUnits(state)
    plate(state, "nameplate1", {guid = "Creature-5", id = 5, name = names[2]})
    state.clear()
    state.slash("debug")
    equal(state.said("debug groups=" .. groupCount(state) .. " next=1 wrap=true glow=true"), true)
    equal(state.said("debug group 1 ("), true)
    equal(state.said("debug seen: " .. names[2]:lower() .. " (finds 1)"), true)
    state.clear()
    state.slash("list")
    equal(state.messages[3], "DQT:   " .. names[#names] .. " (hit list, exact)", "most wanted first, as before")
    lacks(table.concat(state.messages, "\n"), "group", "no groups in the player's view")
end)

-- The seen set's names, sorted, for comparing.
local function seenKey(seen)
    local names = {}
    for name in pairs(seen) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end

test("scan counts: random plates, reads, deaths, expiry, and list changes match a full recount", function()
    local state, names = cyclingState({db = DB, focus = 101, quests = CONDOR_QUEST})
    withUnits(state)
    state.slash("add Wolf")
    local condorId
    for _, target in ipairs(state.dqt.current.kept) do
        if target.name == "Dire Condor" then condorId = target.id end
    end
    equal(type(condorId), "number")
    local pool = {
        {guid = "Creature-1", id = 1, name = names[1]},
        {guid = "Creature-2", id = 2, name = names[5]},
        {guid = "Creature-3", id = 3, name = "Mangy Wolf"},
        {guid = "Creature-4", id = condorId, name = "Odd Name"},
        {guid = "Creature-5", id = 5, name = "Grunt"},
        {guid = "Creature-6", id = 6, name = "Wolf"},
        {guid = "Player-7", name = names[2], player = true},
        {guid = "Creature-8", id = 8, name = names[12]},
    }
    math.randomseed(1130)
    local checks = 0
    for step = 1, 600 do
        local roll = math.random(10)
        local u = pool[math.random(#pool)]
        local copy = {guid = u.guid, id = u.id, name = u.name, player = u.player, dead = math.random(6) == 1}
        if roll <= 3 then
            state.units["nameplate" .. math.random(6)] = copy
            state.emit("NAME_PLATE_UNIT_ADDED", "nameplate" .. math.random(6))
        elseif roll == 4 then
            state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate" .. math.random(6))
        elseif roll == 5 then
            state.units.mouseover = copy
            state.emit("UPDATE_MOUSEOVER_UNIT")
        elseif roll == 6 then
            state.units.target = copy
            state.emit("PLAYER_TARGET_CHANGED")
        elseif roll == 7 then
            state.emit("UNIT_DIED", u.guid)
        elseif roll == 8 then
            state.advance(math.random(2) == 1 and 31 or 1)
        elseif roll == 9 then
            -- A target list change: one name in or out of the hit list.
            local name = names[math.random(#names)]
            state.slash((math.random(2) == 1 and "remove " or "add_exact ") .. name)
            state.advance(1)
        else
            state.emit("PLAYER_REGEN_DISABLED")
        end
        local full = seenKey(state.dqt.SeenSetFull())
        equal(seenKey(state.dqt.SeenSet(state.dqt.allTargets)), full, "step " .. step)
        equal(state.dqt.TargetButtonGlowing(), full ~= "", "the glow at step " .. step)
        if full ~= "" then checks = checks + 1 end
    end
    equal(checks > 50, true, "the run saw mobs often")
end)

test("scan counts: a new target list recounts the finds already kept; equal lists keep the counts", function()
    local state = fixture({db = DB, focus = 101, quests = CONDOR_QUEST})
    withWrap(state)
    withUnits(state)
    plate(state, "nameplate1", {guid = "Creature-1", id = 99001, name = "Odd Beast"})
    equal(state.dqt.TargetButtonGlowing(), false, "not sought yet")
    state.slash("add Odd")
    state.advance(1)
    equal(state.dqt.TargetButtonGlowing(), true, "the plate up before counts")
    equal(seenKey(state.dqt.SeenSet(state.dqt.allTargets)), "odd")
    local work = state.dqt.ScanWork()
    state.dqt.RequestRefresh()
    state.advance(1)
    equal(state.dqt.ScanWork(), work, "the same names: no recount")
    state.slash("remove Odd")
    state.advance(1)
    equal(state.dqt.TargetButtonGlowing(), false)
    equal(seenKey(state.dqt.SeenSet(state.dqt.allTargets)), "")
end)

test("scan counts: a player's plate and an empty read do no work and ask for no rebuild", function()
    local state, names = cyclingState()
    withUnits(state)
    state.advance(1)
    local work, timers = state.dqt.ScanWork(), #state.timers
    state.units.nameplate1 = {guid = "Player-1", name = names[1], player = true}
    state.emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    state.emit("PLAYER_TARGET_CHANGED")
    equal(state.dqt.ScanWork(), work, "no matching")
    equal(#state.timers, timers, "no rebuild asked for")
    -- A mob's plate: one find matched once.
    plate(state, "nameplate2", {guid = "Creature-2", id = 2, name = names[1]})
    equal(state.dqt.ScanWork(), work + 1)
end)

test("glow: the button shows at least 80% while it glows, then goes back to its setting", function()
    local state, names = cyclingState()
    withUnits(state)
    state.env.GameTooltip = {SetOwner = function() end, SetText = function() end, AddLine = function() end,
        Show = function() end, Hide = function() end}
    local button = state.env.DyresQuestTargetingButton
    local setting = state.settings.DYRE_DYRESQUESTTARGETING_BUTTON_OPACITY
    setting:SetValue(0)
    equal(button.alpha, 0)
    state.combat = true
    plate(state, "nameplate1", {guid = "Creature-5", id = 5, name = names[2]})
    equal(state.dqt.TargetButtonGlowing(), true)
    equal(button.alpha, 0.8, "80% when glowing (Dyre), in combat too")
    setting:SetValue(95)
    equal(button.alpha, 0.95, "the setting, when higher")
    setting:SetValue(0)
    -- The mouse over it, then the glow ends: still 80% while the mouse stays.
    button.scripts.OnEnter(button)
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    equal(state.dqt.TargetButtonGlowing(), false)
    equal(button.alpha, 0.8, "the mouse-over rule")
    button.scripts.OnLeave(button)
    equal(button.alpha, 0, "back to the setting")
    state.combat = false
    plate(state, "nameplate2", {guid = "Creature-6", id = 6, name = names[3]})
    state.toolkit.Unlock()
    equal(button.alpha, 1, "unlocked: fully shown")
    state.toolkit.Lock()
    equal(button.alpha, 0.8)
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate2")
    equal(button.alpha, 0)
end)

-- Dyre, 2026-11-30: "Add an option to DQT to fade to 20% opacity in combat".
test("fade in combat: on by default; on, 20% in combat unless glowing, hovered, or unlocked", function()
    local state, names = cyclingState()
    withUnits(state)
    state.env.GameTooltip = {SetOwner = function() end, SetText = function() end, AddLine = function() end,
        Show = function() end, Hide = function() end}
    local button = state.env.DyresQuestTargetingButton
    local opacity = state.settings.DYRE_DYRESQUESTTARGETING_BUTTON_OPACITY
    local fade = state.settings.DQT_FADE_IN_COMBAT
    equal(fade.default, true, "on by default (Dyre, 2026-12-07)")
    equal(state.env.DyresQuestTargetingDB.fadeInCombat, true)
    -- Off: combat changes nothing.
    fade:SetValue(false)
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    equal(button.alpha, 0.8)
    -- On, in combat: 20% at once, with no rebuild.
    fade:SetValue(true)
    equal(state.env.DyresQuestTargetingDB.fadeInCombat, true)
    equal(button.alpha, 0.2)
    -- An opacity under 20% keeps its own value.
    opacity:SetValue(10)
    equal(button.alpha, 0.1, "the setting, when lower")
    opacity:SetValue(80)
    -- The glow and the mouse still show 80% (the listing's promise).
    plate(state, "nameplate1", {guid = "Creature-5", id = 5, name = names[2]})
    equal(state.dqt.TargetButtonGlowing(), true)
    equal(button.alpha, 0.8, "the glow wins over the fade")
    state.emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    equal(button.alpha, 0.2)
    button.scripts.OnEnter(button)
    equal(button.alpha, 0.8, "the mouse wins over the fade")
    button.scripts.OnLeave(button)
    equal(button.alpha, 0.2)
    state.toolkit.Unlock()
    equal(button.alpha, 1, "unlocked: fully shown")
    state.toolkit.Lock()
    equal(button.alpha, 0.2)
    -- Out of combat: the setting again.
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(button.alpha, 0.8, "the setting after combat")
    -- Off again in combat: the setting at once.
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    equal(button.alpha, 0.2)
    fade:SetValue(false)
    equal(button.alpha, 0.8)
end)

-- Dyre, 2026-11-30: "it should apply to both the button and the targeting list panel".
test("fade in combat: the Target Box fades too; its own lower opacity stays; the mouse shows it", function()
    local state = fixture()
    local box = state.dqt.box
    local opacity = state.settings.DYRE_DYRESQUESTTARGETING_BOX_OPACITY
    local fade = state.settings.DQT_FADE_IN_COMBAT
    fade:SetValue(false)
    opacity:SetValue(90)
    equal(box.alpha, 0.9)
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    equal(box.alpha, 0.9, "off: combat changes nothing")
    fade:SetValue(true)
    equal(box.alpha, 0.2, "on, in combat: 20% at once")
    opacity:SetValue(15)
    equal(box.alpha, 0.15, "its own opacity, when lower")
    opacity:SetValue(90)
    equal(box.alpha, 0.2, "a slider change keeps the fade")
    -- The mouse over any part: its own opacity, also across the gaps between parts.
    box.mouseOver = true
    box.hoverCover.scripts.OnEnter(box.hoverCover)
    equal(box.alpha, 0.9, "the mouse shows it")
    box.hoverCover.scripts.OnLeave(box.hoverCover)
    equal(box.alpha, 0.9, "still over the box (a row took the mouse)")
    local row
    for _, child in ipairs(box.children) do
        if child.kind == "Button" and child.scripts.OnLeave and child ~= box.hoverCover then
            row = child
            break
        end
    end
    row.scripts.OnEnter(row)
    box.mouseOver = false
    row.scripts.OnLeave(row)
    equal(box.alpha, 0.2, "the mouse left the box")
    equal(box.hoverCover.mouseClicks, false, "the cover never takes clicks")
    -- Unlocked: its own opacity; the cover steps aside.
    state.toolkit.Unlock()
    equal(box.alpha, 0.9, "unlocked: no fade")
    equal(box.hoverCover.mouseMotion, false)
    state.toolkit.Lock()
    equal(box.alpha, 0.2)
    equal(box.hoverCover.mouseMotion, true)
    -- Combat ends: its own opacity.
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(box.alpha, 0.9, "after combat")
    state.combat = true
    state.emit("PLAYER_REGEN_DISABLED")
    equal(box.alpha, 0.2)
    fade:SetValue(false)
    equal(box.alpha, 0.9, "off in combat: at once")
end)

test("fade in combat: a /reload in combat starts faded; a bad saved value is on", function()
    local state = fixture({saved = {fadeInCombat = true}, fightAtLogin = true})
    local button = state.env.DyresQuestTargetingButton
    equal(button.alpha, 0.2, "in combat at login")
    equal(state.dqt.box.alpha, 0.2, "the Target Box too")
    local bad = fixture({saved = {fadeInCombat = "yes", switchedOn = 1}})
    equal(bad.env.DyresQuestTargetingDB.fadeInCombat, true, "the default")
end)

test("keep target: on by default, after the opener; the stop line starts each set only while on", function()
    local real = fixture({quests = CONDOR_QUEST, focus = 101, realDefaults = true})
    equal(real.env.DyresQuestTargetingDB.keepTarget, true, "on by default")
    local order = {}
    for _, object in ipairs(real.registered.initializers) do
        if object.setting then order[#order + 1] = object.setting.variable end
    end
    local joined = table.concat(order, " ")
    contains(joined, "DQT_OPENER DQT_KEEP_TARGET DQT_SMART_ORDER", "right after the opener")
    equal(real.buttonText():sub(1, 52), "/stopmacro [combat,exists,harm,nodead]\n/cleartarget\n")
    local repaired = fixture({saved = {keepTarget = "yes"}})
    equal(repaired.env.DyresQuestTargetingDB.keepTarget, true, "repaired on load")
    local state = fixture({quests = CONDOR_QUEST, focus = 101})
    lacks(state.buttonText(), "/stopmacro", "off: no line")
    local before = state.dqt.MaxNameLength()
    local plain = state.buttonText()
    state.settings.DQT_KEEP_TARGET:SetValue(true)
    equal(state.buttonText(), "/stopmacro [combat,exists,harm,nodead]\n" .. plain, "on: first, before /cleartarget")
    equal(#state.buttonText() - #plain, 39, "39 bytes per set")
    equal(state.dqt.MaxNameLength(), before, "the longest name does not change with the setting")
    -- The "! Target (DQT)" macro has it too (no wrap: the stop line alone).
    state.settings.DQT_TARGET_WITH:SetValue("both")
    equal(state.character[1].body:sub(1, 39), "/stopmacro [combat,exists,harm,nodead]\n")
    state.settings.DQT_KEEP_TARGET:SetValue(false)
    lacks(state.character[1].body, "/stopmacro")
end)

test("keep target: every set fits, with the line; a press in a fight with a live enemy keeps it and holds the set",
        function()
    local state, names = cyclingState({saved = {keepTarget = true}})
    local groups = groupCount(state)
    equal(groups >= 3, true)
    local button = state.env.DyresQuestTargetingButton
    for index = 1, groups do
        local body = button:GetAttribute("dqt-group" .. index)
        equal(body:sub(1, 39), "/stopmacro [combat,exists,harm,nodead]\n", "set " .. index)
        equal(#body <= 255, true, "set " .. index .. " fits")
    end
    local plain = cyclingState()
    equal(groupCount(plain) <= groups, true, "the line can cost a set more, never fewer")
    -- Out of combat: the press runs and the set moves on.
    state.target = "Some Wolf"
    pressWrapped(state)
    equal(nextGroup(state), 2, "out of combat, as before")
    -- In combat with a live hostile target: nothing runs, the set stays.
    state.combat = true
    state.target, state.targetDead = "Some Wolf", nil
    local text = button:GetAttribute("*macrotext1")
    pressWrapped(state)
    pressWrapped(state)
    equal(state.stopped, 2, "the press stopped")
    equal(state.target, "Some Wolf", "the target stays")
    equal(nextGroup(state), 2, "held: no name skipped")
    equal(button:GetAttribute("*macrotext1"), text, "nothing swapped")
    -- In combat on a corpse or with no target: it runs and moves on.
    state.targetDead = true
    pressWrapped(state)
    equal(nextGroup(state), 3, "a corpse: on to the next set")
    state.target, state.targetDead = nil, nil
    pressWrapped(state)
    equal(nextGroup(state), groups >= 4 and 4 or 1, "no target: on")
    -- A friendly target (an NPC) does not hold either.
    state.target, state.targetFriendly = "Zenn Foulhoof", true
    local at = nextGroup(state)
    pressWrapped(state)
    equal(nextGroup(state) ~= at, true, "an NPC: on")
    state.targetFriendly = nil
    -- A find in combat still sends the next press to set 1 (the reset after a hit).
    state.target = nil
    state.near = {}
    for _, name in ipairs(names) do state.near[name] = true end
    pressWrapped(state)
    equal(state.target ~= nil, true, "found one")
    equal(nextGroup(state), 1, "a find: back to set 1")
    -- Now holding a live one: held at set 1.
    pressWrapped(state)
    equal(nextGroup(state), 1)
end)

test("keep target: off, the wrap never holds", function()
    local state = cyclingState()
    state.combat = true
    state.target = "Some Wolf"
    pressWrapped(state)
    equal(nextGroup(state), 2)
    equal(state.stopped, nil)
    equal(state.env.DyresQuestTargetingButton:GetAttribute("dqt-keep"), nil)
end)

test("ping: on by default; on, one line after the marker where the client has /ping", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101,
        globals = {SLASH_PING1 = "/anpingen", SLASH_PING2 = "/ping"}})
    equal(state.env.DyresQuestTargetingDB.ping, true, "on by default (Dyre, 2026-12-07)")
    equal(state.settings.DQT_PING.default, true)
    state.settings.DQT_PING:SetValue(false)
    lacks(state.buttonText(), "ping")
    local before = state.dqt.MaxNameLength()
    state.settings.DQT_PING:SetValue(true)
    equal(state.env.DyresQuestTargetingDB.ping, true)
    local line = "/ping [@target,harm,nodead] attack; [@target,exists,nodead] onmyway"
    contains(state.buttonText(), "/tm [harm,nodead] !8; [exists,noharm,nodead] !4\n" .. line .. "\n",
        "the shortest of the client's words, right after the marker: attack on a mob, on my way on an NPC")
    contains(state.buttonText(), line .. "\n/targetlasttarget [dead]", "before the go-back line")
    equal(state.dqt.MaxNameLength(), before, "the longest name already allows for the ping")
    equal(before, 66, "it allows for the 1.11.0 line, so saved hit list names stay")
    equal(#("\n" .. line), 68, "the cost per set of names")
    -- Without marking, the ping still runs.
    state.settings.DQT_MARK:SetValue(false)
    contains(state.buttonText(), "\n" .. line .. "\n")
    -- The macro has it too.
    state.settings.DQT_TARGET_WITH:SetValue("both")
    contains(state.character[1].body, line)
end)

test("ping: no line where the client has no /ping (Classic Era), and a bad saved value is repaired", function()
    local state = fixture({quests = CONDOR_QUEST, focus = 101, saved = {ping = "yes", switchedOn = 1}})
    equal(state.env.DyresQuestTargetingDB.ping, true, "repaired to the default")
    state.settings.DQT_PING:SetValue(true)
    equal(state.dqt.PingCommand(), nil)
    lacks(state.buttonText(), "ping")
    local korean = fixture({quests = CONDOR_QUEST, focus = 101,
        globals = {SLASH_PING1 = "/\236\139\160\237\152\184", SLASH_PING2 = "/\236\139\160\237\152\184"}})
    equal(korean.dqt.PingCommand(), "/\236\139\160\237\152\184", "a client with no English word uses its own")
end)

-- Dyre, 2026-12-07: "let's enable 'Fade in combat' and 'Ping targets' by default", then
-- "Switch on once": older saves hold false for both (the old cleanup wrote it).
test("defaults: ping and fade start on; an old save turns both on once; a later off stays off", function()
    local fresh = fixture()
    local db = fresh.env.DyresQuestTargetingDB
    equal(db.ping, true, "a new install: ping on")
    equal(db.fadeInCombat, true, "a new install: fade on")
    equal(db.switchedOn, fresh.dqt.SWITCH_ON_VERSION)
    local old = fixture({saved = {ping = false, fadeInCombat = false}})
    db = old.env.DyresQuestTargetingDB
    equal(db.ping, true, "an old save's false: on once")
    equal(db.fadeInCombat, true)
    equal(db.switchedOn, 1)
    -- The player turns both off; the next load keeps that.
    old.settings.DQT_PING:SetValue(false)
    old.settings.DQT_FADE_IN_COMBAT:SetValue(false)
    local saved = {}
    for key, value in pairs(old.env.DyresQuestTargetingDB) do
        saved[key] = value
    end
    local again = fixture({saved = saved})
    db = again.env.DyresQuestTargetingDB
    equal(db.ping, false, "turned off after the switch-on: stays off")
    equal(db.fadeInCombat, false)
    -- The cleanup itself, run again on the same table, changes nothing.
    again.dqt.SanitizeDB(db)
    equal(db.ping, false)
    equal(db.fadeInCombat, false)
end)

-- "Target nearby quest mobs" (Dyre, 2026-12-13: "obviously make it an option, off by
-- default"). Four quests: Boars focused; Wolves 50 yd away, Kobolds 30, Murlocs 300.
local NEARBY_DB = {quests = {[201] = {objectives = {{{20, "Boar"}}}}, [202] = {objectives = {{{21, "Wolf"}}}},
    [203] = {objectives = {{{22, "Kobold"}}}}, [204] = {objectives = {{{23, "Murloc"}}}}},
    npcs = {[20] = "Boar", [21] = "Wolf", [22] = "Kobold", [23] = "Murloc"}, items = {}}

local function nearbyState(saved)
    local quests = {[201] = {title = "Boars", objectives = {objective("Boar slain: 0/5")}},
        [202] = {title = "Wolves", objectives = {objective("Wolf slain: 0/5")}},
        [203] = {title = "Kobolds", objectives = {objective("Kobold slain: 0/5")}},
        [204] = {title = "Murlocs", objectives = {objective("Murloc slain: 0/5")}}}
    local npcs = {[20] = {name = "Boar", at = {1, 1}, zone = 40, far = 10},
        [21] = {name = "Wolf", at = {1, 1}, zone = 40, far = 50},
        [22] = {name = "Kobold", at = {1, 1}, zone = 40, far = 30},
        [23] = {name = "Murloc", at = {1, 1}, zone = 40, far = 300}}
    local state = fixture({db = NEARBY_DB, focus = 201, quests = quests, buttonLimit = WIDE, saved = saved,
        questie = {npcs = npcs}})
    state.npcs = npcs
    local log = {201, 202, 203, 204}
    state.env.C_QuestLog.GetNumQuestLogEntries = function() return #log + 1 end
    state.env.C_QuestLog.GetInfo = function(index)
        if index == 1 then return {isHeader = true, questID = 0} end
        return log[index - 1] and {questID = log[index - 1]}
    end
    state.position = {10, 20, 0, 1}
    state.env.UnitPosition = function() return unpack(state.position) end
    return state
end

local function keptNames(state)
    local names = {}
    for _, target in ipairs(state.dqt.current.kept) do names[#names + 1] = target.name end
    return table.concat(names, ",")
end

test("nearby: off by default; on adds other quests' mobs within 90 yd, least wanted, nearest first", function()
    local state = nearbyState()
    equal(state.env.DyresQuestTargetingDB.nearby, false, "off by default")
    equal(keptNames(state), "Boar", "off: the focused quest only")
    state.settings.DQT_NEARBY:SetValue(true)
    equal(keptNames(state), "Wolf,Kobold,Boar", "the focused quest wins; Kobold (30 yd) over Wolf (50 yd)")
    lacks(state.macro(), "Murloc", "300 yd: out of range")
    state.slash("list")
    equal(state.said("Wolf (nearby: Wolves)"), true)
    -- The hit list still wins over everything.
    state.slash("add Bandit")
    equal(keptNames(state), "Wolf,Kobold,Boar,Bandit")
    state.settings.DQT_NEARBY:SetValue(false)
    equal(keptNames(state), "Boar,Bandit", "off again: gone")
end)

test("nearby: measured again after a move of 20 yd or a quest change, never in combat", function()
    local state = nearbyState({nearby = true})
    -- At login the quest log was empty here; the first quest event measures.
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(keptNames(state), "Wolf,Kobold,Boar")
    state.npcs[21].far = 200
    state.position = {10, 30, 0, 1}
    state.emit("PLAYER_STOPPED_MOVING")
    state.advance()
    equal(keptNames(state), "Wolf,Kobold,Boar", "10 yd: the last list")
    state.position = {10, 45, 0, 1}
    state.combat = true
    state.emit("PLAYER_STOPPED_MOVING")
    state.advance()
    state.dqt.Refresh()
    equal(keptNames(state), "Wolf,Kobold,Boar", "in combat: the last list")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    state.advance()
    equal(keptNames(state), "Kobold,Boar", "after combat, 25 yd moved: Wolf is out of range")
    state.npcs[21].far = 40
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(keptNames(state), "Wolf,Kobold,Boar", "a quest change: measured again, Wolf at 40 yd")
    -- A finished objective's mob leaves.
    state.quests[203].objectives[1].finished = true
    state.emit("QUEST_LOG_UPDATE")
    state.advance()
    equal(keptNames(state), "Wolf,Boar")
end)

test("nearby: greyed out without Questie, and nothing added", function()
    local state = fixture({db = NEARBY_DB, focus = 201, quests = {[201] = {title = "Boars",
        objectives = {objective("Boar slain: 0/5")}}}, saved = {nearby = true}})
    equal(settingRow(state, "DQT_NEARBY"):Enabled(), false)
    equal(keptNames(state), "Boar")
    local questie = nearbyState()
    equal(settingRow(questie, "DQT_NEARBY"):Enabled(), true)
end)

-- Dyre, 2026-12-13: "Add an option to set nameplateMaxDistance CVar with a checkbox", then
-- "The one owner is the Toolkit, but users can set it in either addon".
local function FarPlatesFlow(variable, options, savedOn)
    local cvars = {nameplateMaxDistance = "41"}
    local cvar = {GetCVar = function(name) return cvars[name] end,
        SetCVar = function(name, value) cvars[name] = value end}
    local function make(extra)
        local merged = {globals = {C_CVar = cvar}}
        for key, value in pairs(options) do merged[key] = value end
        for key, value in pairs(extra or {}) do
            if key == "globals" then
                for name, item in pairs(value) do merged.globals[name] = item end
            else
                merged[key] = value
            end
        end
        return fixture(merged)
    end
    local state = make()
    local setting = state.settings[variable]
    equal(type(setting), "table", variable .. " on DQT's page")
    equal(setting.name, "Show nameplates farther away")
    equal(cvars.nameplateMaxDistance, "41", "off by default: left alone")
    state.combat = true
    setting:SetValue(true)
    equal(cvars.nameplateMaxDistance, "41", "in combat: no change yet")
    state.combat = false
    state.emit("PLAYER_REGEN_ENABLED")
    equal(cvars.nameplateMaxDistance, "80", "after combat: 80")
    setting:SetValue(false)
    equal(cvars.nameplateMaxDistance, "41", "off: the old value comes back")
    setting:SetValue(true)
    cvars.nameplateMaxDistance = "60"
    setting:SetValue(false)
    equal(cvars.nameplateMaxDistance, "60", "a value set by someone else stays")
    cvars.nameplateMaxDistance = "45"
    make(savedOn)
    equal(cvars.nameplateMaxDistance, "80", "on at login: 80")
end

test("far plates: with Dyre's Toolkit 2.28.0, the toolkit's checkbox on DQT's page", function()
    local probe = fixture()
    if not (probe.toolkit and probe.toolkit.AddNameplateRangeSetting) then
        return -- the vendored toolkit copy is older; the fallback test covers it
    end
    FarPlatesFlow("DYRE_FAR_PLATES_DyresQuestTargeting", {},
        {globals = {DyresToolkitCharDB = {farPlates = true}}})
end)

test("far plates: without the toolkit's setting, DQT's own copy", function()
    FarPlatesFlow("DQT_FAR_PLATES", {noToolkit = true}, {saved = {farPlates = true}})
    local bad = fixture({noToolkit = true, saved = {farPlates = "yes", farPlatesOld = 3}})
    equal(bad.env.DyresQuestTargetingDB.farPlates, false)
    equal(bad.env.DyresQuestTargetingDB.farPlatesOld, nil)
end)

-- Polestar (Dyre, 2026-11-30: "Yes, build it"). Only the fields DQT reads; no guide text.
local function pstData()
    return {
        guide = {id = "teldrassil", title = "Teldrassil", steps = {
            [1] = {goals = {{t = "kill", npc = 41, fromNpcs = {{npc = 40, npcName = "Gnoll"}}}, {t = "kill", npc = 45}}},
            [2] = {goals = {{t = "complete", quest = 2}, {t = "turnin", quest = 5, npc = 42}}},
            [3] = {goals = {{t = "accept", quest = 7, npc = 43}, {t = "turnin", quest = 5, npc = 42}}},
            [4] = {goals = {{t = "goto"}}},
            [5] = {goals = {{t = "collect", quest = 9, item = 60}}},
        }},
        index = 1,
        views = {
            [1] = {current = 2, goals = {{t = "kill", status = "active", npc = 41, quest = 2},
                {t = "kill", status = "active", npc = 45, quest = 2, subject = "Old Murk-Eye"}}},
            [2] = {goals = {{t = "complete", status = "active", quest = 2},
                {t = "turnin", status = "active", quest = 5, npc = 42}}},
            [3] = {goals = {{t = "accept", status = "active", quest = 7, npc = 43},
                {t = "turnin", status = "active", quest = 5, npc = 42}}},
            [4] = {goals = {{t = "goto", status = "active"}}},
            [5] = {goals = {{t = "collect", status = "active", quest = 9, item = 60}}},
        },
        names = {[41] = "Loup des bois"},
    }
end

local function pstState(options)
    options.quests = options.quests or QTR_QUESTS
    options.db = options.db or QTR_DB
    options.polestar = options.polestar or pstData()
    return fixture(options)
end

test("polestar: a kill step targets its mobs, the arrow's goal first; names from Polestar, QuestieDB, its text", function()
    local state = pstState({focus = 1, buttonLimit = WIDE})
    state.advance(3)
    inOrder(state.macro(), {"Gnoll Runt", "Loup des bois", "Old Murk-Eye"})
    lacks(state.macro(), "Boar", "the step names someone: it wins at login")
    equal(boxLines(state)[1], "Wolves (Polestar)")
    state.slash("list")
    equal(state.said("Polestar's step 1 of Teldrassil"), true)
    equal(state.pstFollow, 0, "never Nav.API.Follow (it starts a ticker)")
    local count = 0
    for _, handlers in pairs(state.pstHandlers) do count = count + #handlers end
    equal(count, 4, "STEP_CHANGED, STEP_UPDATED, WAYPOINT_CHANGED, WHILE_HERE_CHANGED")
end)

test("polestar: its names in another language than the client's are skipped", function()
    local function Run(native)
        local data = pstData()
        data.native = native
        local state = pstState({focus = 1, buttonLimit = WIDE, polestar = data})
        state.advance(3)
        return state.macro()
    end
    contains(Run(nil), "Loup des bois", "without Names.Native (older Polestar), its name")
    contains(Run(true), "Loup des bois", "Polestar shows the client's language")
    local other = Run(false)
    lacks(other, "Loup des bois", "Polestar shows another language")
    contains(other, "Gnoll Runt", "the step still targets")
    local data = pstData()
    data.native = false
    local state = pstState({focus = 1, buttonLimit = WIDE, polestar = data, clientNames = {[41] = "Loup gris"}})
    state.advance(3)
    contains(state.macro(), "Loup gris", "the client's own name instead")
end)

test("polestar: a complete goal's mobs come from QuestieDB; NPCs only when the step names no mob", function()
    local state = pstState({focus = 1, buttonLimit = WIDE})
    state.advance(3)
    state.pstStep(2)
    state.advance()
    contains(state.macro(), "/targetexact Timber Wolf")
    contains(state.macro(), "/targetexact Bear")
    lacks(state.macro(), "Zenn Foulhoof", "a mob is named: no turn-in NPC")
    equal(state.said("Focused quest changed via Polestar (Wolves)"), true)
    state.pstStep(3)
    state.advance()
    inOrder(state.macro(), {"Zenn Foulhoof", "Tenaron Stormgrip"})
    state.pstStep(5)
    state.advance()
    contains(state.macro(), "/targetexact Timber Wolf", "a collect goal's item droppers")
    state.pstStep(4)
    state.advance()
    contains(state.macro(), "/targetexact Boar", "a step that names no one: the quest focus")
end)

test("polestar: its While you're here kill and collect lines come after the step's own mobs; goal progress rebuilds", function()
    local data = pstData()
    data.here = {{t = "kill", status = "active", npc = 44, step = 9, index = 1},
        {t = "turnin", status = "active", npc = 42, step = 9, index = 2},
        {t = "collect", status = "active", step = 9, index = 3},
        {t = "collect", status = "done", step = 9, index = 4}}
    data.along = {["9:1"] = {fromNpcs = {{npc = 40}}},
        ["9:3"] = {fromNpcs = {{npc = 9901, npcName = "Moonstalker Sire"}}},
        ["9:4"] = {fromNpcs = {{npc = 9902, npcName = "Done Dropper"}}}}
    local state = pstState({focus = 1, buttonLimit = WIDE, polestar = data})
    state.advance(3)
    inOrder(state.macro(), {"Moonstalker Sire", "Note Carrier", "Loup des bois", "Old Murk-Eye"})
    lacks(state.macro(), "Zenn", "only kill and collect lines")
    lacks(state.macro(), "Done Dropper", "a done collect line leaves")
    data.views[1].goals[2].status = "done"
    state.pstFire("STEP_UPDATED", 1)
    state.advance()
    lacks(state.macro(), "Old Murk-Eye", "a done goal leaves")
end)

test("polestar: Questie's focus changed last wins; its next step wins back; TomTom is left to Polestar", function()
    local state = pstState({focus = 1, questie = {npcs = RXP_SPAWNS}, tomtomApi = true, saved = {tomtom = true}})
    state.advance(3)
    state.pstStep(2)
    state.advance()
    equal(#state.tomtomPoints + #state.waypoints, 0, "Polestar sets its own TomTom waypoint")
    state.questieUtils:FocusQuest(1)
    state.advance()
    contains(state.macro(), "/targetexact Boar")
    state.pstStep(3)
    state.advance()
    contains(state.macro(), "/targetexact Tenaron Stormgrip", "a new step")
    equal(#state.tomtomPoints + #state.waypoints, 0, "while Polestar leads, still nothing")
end)

test("polestar: off, missing, or another version: the quest focus, greyed, and one chat line", function()
    local off = pstState({focus = 1, saved = {pstFocus = false}})
    off.advance(3)
    contains(off.macro(), "/targetexact Boar")
    equal(settingRow(off, "DQT_PST_FOCUS"):Enabled(), true)
    local none = fixture({quests = QTR_QUESTS, focus = 1})
    equal(settingRow(none, "DQT_PST_FOCUS"):Enabled(), false)
    contains(settingRow(none, "DQT_PST_FOCUS").tooltip, "Needs Polestar")
    local data = pstData()
    data.version = 2
    local other = pstState({focus = 1, polestar = data})
    other.advance(3)
    contains(other.macro(), "/targetexact Boar", "not a version DQT reads")
    equal(other.said("This version of Polestar shares its steps in a way DQT doesn't know"), true)
    equal(settingRow(other, "DQT_PST_FOCUS"):Enabled(), false)
    equal(other.pstHandlers ~= nil and next(other.pstHandlers), nil, "nothing hooked")
    other.slash("debug")
    equal(other.said("debug Polestar: not a version DQT reads"), true)
end)

test("active guide: Polestar's step drives Questie's focus", function()
    local state = pstState({focus = 1, questie = {focus = 1}, saved = {activeGuide = "pst"}})
    state.advance(3)
    state.pstStep(2)
    state.advance()
    contains(state.macro(), "/targetexact Bear")
    equal(state.env.Questie.db.char.TrackerFocus, 2, "the step's quest goes to Questie's tracker")
    state.clear()
    state.slash("resync")
    equal(state.said("Re-synced with Polestar's current step."), true)
end)

local failed = 0
for index, entry in ipairs(tests) do
    local ok, message = xpcall(entry.body, debug.traceback)
    if ok then
        io.write("ok ", index, " - ", entry.name, "\n")
    else
        failed = failed + 1
        io.write("not ok ", index, " - ", entry.name, "\n", tostring(message), "\n")
    end
end
io.write(string.format("\n%d tests: %d passed, %d failed\n", #tests, #tests - failed, failed))
io.write("Mock results do not establish in-client compatibility.\n")
os.exit(failed == 0 and 0 or 1)
