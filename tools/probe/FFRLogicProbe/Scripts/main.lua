-- FFRLogicProbe: a test-only UE4SS mod for key-item logic and Open World.
-- Not shipped. Everything goes to FFRLogicProbe.txt next to this folder.
--   At load:   the tables that gate the world (airship, islands, flags, New
--              Game), then the classes that hold flags, progress and saves.
--   Each map:  doors, keys, chests, barriers and airships with their
--              conditions, 5 seconds after the world changes. F7 repeats it.
--   Airship:   logs its saved state whenever that changes. While you fly, marks
--              it as already spawned, so the game shouldn't reset its spot.
--              After fast travel on the world map, brings it to you.
--   Ctrl+F8:   on the world map, on foot: brings the airship to you.
--   Ctrl+F10:  in game: marks one major town per region as visited, for fast travel.
--              An armed New Game does this by itself.
--   Ctrl+F11:  enemy balance on or off. On brings enemies down to the party's
--              level. Ctrl+F9 turns it on.
--   Ctrl+F5:   logs everything near you, for finding what a prompt belongs to.
--   Ctrl+F6:   gives a Crystal Shard, to test the tower without the hunt.
--   Ctrl+F9:   TITLE SCREEN ONLY. Arms the Open World test for the next New
--              Game. Nothing is changed until it's pressed. Restarting the
--              game undoes it (but not a save made during the test).

local DIR = debug.getinfo(1, "S").source:match("^@(.*[\\/])Scripts[\\/]main%.lua$") or "ue4ss/Mods/FFRLogicProbe/"
local file = io.open(DIR .. "FFRLogicProbe.txt", "a")

local function write(line)
    if file then
        file:write(line, "\n")
        file:flush()
    end
end

local function say(line)
    write(line)
    print("[FFRLogicProbe] " .. line .. "\n")
end

-- Reflection ------------------------------------------------------------------

local function nameOf(object)
    return object:GetFName():ToString()
end

local propCache = {}
-- Every property of a struct or class, parents included, stopping at the
-- engine's own Actor and Object.
local function propsOf(struct)
    local key = struct:GetFullName()
    if propCache[key] then
        return propCache[key]
    end
    local list = {}
    pcall(function()
        local s = struct
        while s ~= nil and s:IsValid() do
            local n = nameOf(s)
            if n == "Actor" or n == "Object" then
                break
            end
            s:ForEachProperty(function(p)
                list[#list + 1] = { prop = p, name = nameOf(p), kind = p:GetClass():GetFName():ToString() }
            end)
            s = s:GetSuperStruct()
        end
    end)
    propCache[key] = list
    return list
end

local function plain(value)
    if type(value) ~= "userdata" then
        return tostring(value)
    end
    local text
    if pcall(function() text = value:ToString() end) and type(text) == "string" then
        return '"' .. text .. '"'
    end
    if pcall(function() text = value:GetFullName() end) and type(text) == "string" then
        return text
    end
    return "?"
end

local show

local function showStruct(struct, value, depth)
    local parts = {}
    for _, p in ipairs(propsOf(struct)) do
        local v
        pcall(function() v = value[p.name] end)
        parts[#parts + 1] = p.name .. "=" .. show(p.prop, p.kind, v, depth - 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

show = function(prop, kind, value, depth)
    if value == nil then
        return "nil"
    end
    if kind == "StructProperty" then
        local s
        pcall(function() s = prop:GetStruct() end)
        if s and depth > 0 then
            return showStruct(s, value, depth)
        end
        return "{..}"
    end
    if kind == "ArrayProperty" then
        local items, n, inner, innerKind = {}, 0, nil, nil
        pcall(function() n = #value end)
        pcall(function()
            inner = prop:GetInner()
            innerKind = inner:GetClass():GetFName():ToString()
        end)
        for i = 1, math.min(n, 300) do
            local e
            pcall(function() e = value[i] end)
            items[i] = inner and show(inner, innerKind, e, depth) or plain(e)
        end
        return "[" .. table.concat(items, "; ") .. "]"
    end
    if kind == "MapProperty" then
        local items = {}
        pcall(function()
            value:ForEach(function(k, v)
                items[#items + 1] = plain(k:get()) .. ":" .. plain(v:get())
            end)
        end)
        return "<" .. table.concat(items, "; ") .. ">"
    end
    return plain(value)
end

-- Tables ----------------------------------------------------------------------

local ROOT = "/Game/Datatable/"
local GATES = { "Asset/Map/DT_MapAirShip", "Map/DT_MapReleaseConditionData", "Map/DT_MapIslandData",
    "Map/DT_MapRegionData", "Flag/CDT_FlagCondition", "Flag/DT_FlagCondition_System",
    "Map/DT_MapUnitPlayableData", "Map/DT_MapPingerData", "SaveData/DT_InitGameSaveData",
    "DLC/DT_DLCItemData", "Scenario/DT_MainScenario" }
-- For the map table, only the fields that decide access.
local MAP_FIELDS = { ID = true, island = true, regionId = true, GroupId = true, sameMapId = true,
    developmentName = true, mainProgressLoadLevelList = true, hiddenLevels = true, attachedLevels = true }

local function findTable(short)
    local path = ROOT .. short .. "." .. short:match("[^/]+$")
    local dt
    pcall(function() dt = StaticFindObject(path) end)
    if dt ~= nil and dt:IsValid() then
        return dt
    end
    -- Not in memory yet: ask the game for it. Only ever called in the game thread.
    pcall(function()
        LoadAsset(path)
        dt = StaticFindObject(path)
    end)
    if dt ~= nil and dt:IsValid() then
        return dt
    end
    return nil
end

local function dumpTable(short, only)
    local dt = findTable(short)
    if dt == nil then
        write("## " .. short .. ": not loaded")
        return
    end
    write("## " .. short)
    local ok, err = pcall(function()
        local struct = dt.RowStruct
        for _, name in ipairs(dt:GetRowNames()) do
            local rowName = type(name) == "string" and name or name:ToString()
            local row = dt:FindRow(rowName)
            local parts = {}
            for _, p in ipairs(propsOf(struct)) do
                if only == nil or only[p.name] then
                    local v
                    pcall(function() v = row[p.name] end)
                    parts[#parts + 1] = p.name .. "=" .. show(p.prop, p.kind, v, 3)
                end
            end
            write("  " .. rowName .. " | " .. table.concat(parts, ", "))
        end
    end)
    if not ok then
        write("  failed: " .. tostring(err))
    end
end

-- Classes ---------------------------------------------------------------------

local PATTERNS = { "flag", "progress", "scenario", "savedata", "savegame", "airship", "vehicle", "island",
    "inventory", "partymanager", "gamedata", "fasttravel", "teleport", "talkeventmanager", "eventmanager",
    "eventsubsystem", "cpp_bfl", "cheat", "newgame", "title" }

local function dumpClasses()
    local found = 0
    ForEachUObject(function(object)
        pcall(function()
            local kind = object:GetClass():GetFName():ToString()
            if kind ~= "Class" and kind ~= "BlueprintGeneratedClass" then
                return
            end
            local full = object:GetFullName()
            if not (full:find("/Script/mucha", 1, true) or full:find("/Game/", 1, true)) then
                return
            end
            local lower = nameOf(object):lower()
            for _, p in ipairs(PATTERNS) do
                if lower:find(p, 1, true) then
                    found = found + 1
                    write(full)
                    pcall(function()
                        object:ForEachFunction(function(fn)
                            local params = {}
                            pcall(function()
                                fn:ForEachProperty(function(x)
                                    params[#params + 1] = x:GetClass():GetFName():ToString() .. " " .. nameOf(x)
                                end)
                            end)
                            write("    " .. nameOf(fn) .. "(" .. table.concat(params, ", ") .. ")")
                        end)
                    end)
                    pcall(function()
                        object:ForEachProperty(function(x)
                            write("    field " .. x:GetClass():GetFName():ToString() .. " " .. nameOf(x))
                        end)
                    end)
                    return
                end
            end
        end)
    end)
    write("== " .. found .. " classes ==")
end

-- Maps ------------------------------------------------------------------------

local GIMMICKS = { "CPP_MapGimmick_FieldItem", "CPP_MapGimmick_TreasureBox", "CPP_MapGimmick_Object_DoorBase",
    "CPP_MapGimmick_Trigger_DoorBase", "CPP_MapGimmick_NoEntry", "CPP_MapGimmick_InteractEventTrigger",
    "CPP_MapGimmick_TriggerWall", "CPP_MapGimmick_VisionSmallShrine", "CPP_MapGimmick_AirShip",
    "CPP_MapGimmick_Object_AirShip", "CPP_MapGimmick_Warp", "CPP_MapGimmick_ProgressEffect" }
local FIELDS = { m_Id = true, m_IsOpen = true, m_UniqueId = true, m_FlagCondition = true, m_VisiblFlagCondition = true,
    m_EventList = true, m_DeactiveEventList = true, m_EventData = true, m_ItemId = true, m_ItemNum = true,
    m_OnFlagList = true, m_IslandType = true, m_CheckUseKeyItem = true, m_KeyItemList = true,
    m_IsHaveAnyOfThese = true, m_NotHaveItemEvent = true, m_OpenDoorEventList = true,
    m_DefaultEventList = true, m_OpenDoorCondition = true, m_TransitionDataList = true,
    m_TreasureBoxData = true }

local function dumpMap(label)
    local seen, count = {}, 0
    say("== Map scan: " .. label .. " ==")
    for _, class in ipairs(GIMMICKS) do
        local actors
        pcall(function() actors = FindAllOf(class) end)
        for _, actor in ipairs(actors or {}) do
            pcall(function()
                local full = actor:GetFullName()
                if seen[full] or full:find("Default__", 1, true) then
                    return
                end
                seen[full] = true
                local parts = {}
                for _, p in ipairs(propsOf(actor:GetClass())) do
                    if FIELDS[p.name] then
                        local v
                        pcall(function() v = actor[p.name] end)
                        parts[#parts + 1] = p.name .. "=" .. show(p.prop, p.kind, v, 2)
                    end
                end
                count = count + 1
                write("  " .. full .. " | " .. table.concat(parts, ", "))
            end)
        end
    end
    say("== Map scan done: " .. count .. " objects ==")
end

-- Open World test -------------------------------------------------------------
-- A New Game plays C01_001_01, then C01_001A (the prologue). The test sends it
-- to C06_601_Trigger instead: the game's own cutscene-free jump to the airship,
-- changed to leave story progress at 7090 (Chapter 7 done) and to arrive where
-- C07_721_02 does. C07_721_02 itself plays the chapter-end title, which stuck.

local START_EVENT, AFTER_START, TARGET_EVENT = "C01_001_01", "C01_001A", "C06_601_Trigger"
-- Flags left on after Chapters 1 to 7 (replayed from the event table), plus
-- the ones the game's own Setup start has, fast travel and the airship tutorial.
local FLAGS = { 10, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    90, 102, 103, 105, 106, 107, 108, 110, 112, 124, 125, 140, 200, 201, 202, 203, 205, 213, 300, 301, 302,
    305, 306, 307, 308, 400, 401, 402, 403, 404, 405, 406, 429, 430, 431, 432, 500, 501, 502, 503, 504, 505,
    506, 507, 508, 553, 617, 618, 619, 620, 1180, 1195, 1223, 1225, 1226, 1363, 1364 }
local START_PROGRESS, START_MAP, START_POINT = 7090, 20001, 22
local PARTY = { 1001, 1002, 1003, 1004 }
local TEST_LEVEL = 10

-- A table and, for a composite, the tables it was built from.
local function tablesOf(short)
    local list, seen = {}, {}
    local function visit(dt)
        if dt == nil or not dt:IsValid() or seen[dt:GetFullName()] then
            return
        end
        seen[dt:GetFullName()] = true
        list[#list + 1] = dt
        pcall(function()
            local parents = dt.ParentTables
            for i = 1, #parents do
                visit(parents[i])
            end
        end)
    end
    visit(findTable(short))
    return list
end

local function eventTables()
    return tablesOf("Event/TalkEvent/CDT_TalkEventData_Prod")
end

local function step(label, fn)
    local ok, err = pcall(fn)
    say((ok and "  ok   " or "  FAIL ") .. label .. (ok and "" or (": " .. tostring(err))))
    return ok
end

-- Adds the missing numbers to an int array, then reads it back.
local function addNumbers(array, numbers)
    local have = {}
    for i = 1, #array do
        have[array[i]] = true
    end
    for _, n in ipairs(numbers) do
        if not have[n] then
            array[#array + 1] = n
            have[n] = true
        end
    end
    local after = {}
    for i = 1, #array do
        after[array[i]] = true
    end
    for _, n in ipairs(numbers) do
        if not after[n] then
            error("array holds " .. #array .. " entries and is missing " .. n)
        end
    end
end

local armed = false
local balanceOn = false
local startHunt
local function armOpenWorld()
    if armed then
        say("Open World test is already armed.")
        return
    end
    say("== Arming the Open World test ==")
    local redirected, landing = 0, 0
    for _, dt in ipairs(eventTables()) do
        local start, target
        pcall(function() start = dt:FindRow(START_EVENT) end)
        pcall(function() target = dt:FindRow(TARGET_EVENT) end)
        if target ~= nil and step("airship start in " .. nameOf(dt), function()
            local progress, place = target.ProgressList[1], target.TransitionLocation
            progress.Value = START_PROGRESS
            place.mapId, place.pointId = START_MAP, START_POINT
            place.bDoAutoSave = true
            target.IsRecover = true
            local p, t = target.ProgressList[1], target.TransitionLocation
            if #target.ProgressList ~= 1 or p.ID ~= 0 or p.Value ~= START_PROGRESS or t.mapId ~= START_MAP or t.pointId ~= START_POINT then
                error("progress " .. tostring(p.Value) .. ", map " .. tostring(t.mapId) .. ", point " .. tostring(t.pointId))
            end
        end) then
            landing = landing + 1
            step("story flags in " .. nameOf(dt), function() addNumbers(target.OnFlagList, FLAGS) end)
        end
        if start ~= nil then
            step("skip the prologue in " .. nameOf(dt), function()
                local entry = start.ContinuousEventList[1]
                if entry.EventId:ToString() ~= AFTER_START then
                    error("expected " .. AFTER_START .. ", found " .. entry.EventId:ToString())
                end
                if not pcall(function() entry.EventId = FName(TARGET_EVENT) end) then
                    entry.EventId = TARGET_EVENT
                end
                local now = start.ContinuousEventList[1].EventId:ToString()
                if now ~= TARGET_EVENT then
                    error("still " .. now)
                end
                redirected = redirected + 1
            end)
        end
    end
    local init = findTable("SaveData/DT_InitGameSaveData")
    step("everyone joined, level " .. TEST_LEVEL, function()
        local new, setup = init:FindRow("NewGame"), init:FindRow("Setup")
        local join = setup.unitDataList[1].JoinStatus
        for i = 1, #new.unitDataList do
            new.unitDataList[i].JoinStatus = join
            new.unitDataList[i].Level = TEST_LEVEL
            -- Archwitch Fina starts with her prologue whip; a Leather Whip suits level 10.
            if new.unitDataList[i].EquipWeaponId == 10699 then
                new.unitDataList[i].EquipWeaponId = 10601
            end
        end
        if new.unitDataList[1].JoinStatus ~= join then
            error("JoinStatus didn't change")
        end
    end)
    step("starting party", function()
        local list = init:FindRow("NewGame").Party.partyList
        for i, id in ipairs(PARTY) do
            list[i] = id
        end
        for i, id in ipairs(PARTY) do
            if list[i] ~= id then
                error("slot " .. i .. " is " .. tostring(list[i]))
            end
        end
    end)
    armed = redirected > 0 and landing > 0
    if armed then
        step("ask the randomizer to stop reapplying", function()
            ModRef:SetSharedVariable("FFROpenWorldTest", true)
            if ModRef:GetSharedVariable("FFROpenWorldTest") ~= true then
                error("the request didn't stick")
            end
        end)
        armed = startHunt()
        balanceOn = armed
    end
    say(armed and "Armed. Start a New Game, or load an Open World save." or "NOT armed. Don't start a New Game; send the log.")
end

-- Airship ---------------------------------------------------------------------
-- The saved state lives behind static functions on CPP_BFL_SaveDataMap.

local function lib()
    local found = StaticFindObject("/Script/mucha.Default__CPP_BFL_SaveDataMap")
    if found ~= nil and found:IsValid() then
        return found
    end
    error("CPP_BFL_SaveDataMap not found")
end

local function spot(v)
    return string.format("(%.0f, %.0f, %.0f)", v.X, v.Y, v.Z)
end

-- The parked airship on the world map, if there is one.
local function parkedShip()
    for _, ship in ipairs(FindAllOf("CPP_MapGimmick_AirShip") or {}) do
        if ship:IsValid() and not ship:GetFullName():find("Default__", 1, true) then
            return ship
        end
    end
    return nil
end

local function onWorldMap()
    local manager = FindFirstOf("CPP_MapManager")
    return manager ~= nil and manager:IsValid() and manager:GetWorld():GetFullName():find("/Wld_PL", 1, true) ~= nil
end

local lastState
local openFastTravel
local function watchAirship()
    local air = lib()
    local riding, spawned = air:IsRidingAirShip(), air:IsAlreadySpawnAirship()
    local saved = "?"
    pcall(function() saved = spot(air:GetAirShipLocation()) end)
    local parked = "none"
    -- The parked ship only matters on the world map, on foot.
    if not riding and onWorldMap() then
        pcall(function()
            local ship = parkedShip()
            if ship then
                parked = spot(ship:K2_GetActorLocation())
            end
        end)
    end
    local island, inside = "?", "?"
    pcall(function() island = tostring(air:GetAirShipIslandType()) end)
    pcall(function() inside = tostring(air:IsIntoTheAirShip()) end)
    local state = string.format("riding=%s inside=%s spawned=%s island=%s saved=%s parked=%s",
        tostring(riding), inside, tostring(spawned), island, saved, parked)
    if state ~= lastState then
        lastState = state
        say("Airship: " .. state)
    end
    if riding == true and spawned == false then
        air:SetAlreadySpawnAirship(true)
        say("Airship: marked as already spawned, now " .. tostring(air:IsAlreadySpawnAirship()))
        -- Only a fresh save flies unspawned, so this is a new Open World game.
        if armed then
            local ok, err = pcall(openFastTravel)
            if not ok then
                say("Fast travel failed: " .. tostring(err))
            end
        end
    end
end

local function callAirship()
    local air = lib()
    if not onWorldMap() or air:IsRidingAirShip() then
        say("Ctrl+F8 works on the world map, on foot.")
        return
    end
    local ship = parkedShip()
    if ship == nil then
        say("No airship on this map to bring.")
        return
    end
    local pawn = FindFirstOf("PlayerController").Pawn
    local at = pawn:K2_GetActorLocation()
    -- Exactly where the player stands, as after a landing, where the airship
    -- sits about 9 above the player's own height. Anywhere else the ground may
    -- be higher and bury it.
    local to = { X = at.X, Y = at.Y, Z = at.Z + 9.0 }
    ship:K2_SetActorLocation(to, false, {}, true)
    air:SetAirShipLocation(to)
    pcall(function() air:SetAlreadySpawnAirship(true) end)
    say("Airship brought to " .. spot(to) .. ", player at " .. spot(at))
end

-- Fast travel leaves the airship behind. When the player turns up far from
-- where they last were on the world map, and far from the airship, bring it.
-- Walking off from the airship never looks like that: each step is short.
local lastSpot, gap, travelled = nil, false, false
local JUMP, JUMP_AFTER_LOAD, SHIP_FAR = 3000, 1200, 1500

local function apart(a, b)
    return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2)
end

local function followShip()
    local ship = onWorldMap() and parkedShip() or nil
    local riding = lib():IsRidingAirShip()
    if ship == nil and not riding then
        gap = true
        return
    end
    if not onWorldMap() then
        gap = true
        return
    end
    local at = FindFirstOf("PlayerController").Pawn:K2_GetActorLocation()
    local here = { X = at.X, Y = at.Y }
    local moved = lastSpot and apart(here, lastSpot) or 0
    if moved > (gap and JUMP_AFTER_LOAD or JUMP) then
        travelled = true
        say(string.format("Moved %.0f on the world map%s.", moved, gap and " after a load" or ""))
    end
    local settled = lastSpot ~= nil and moved < 600
    lastSpot, gap = here, false
    if riding or not travelled or not settled then
        return
    end
    travelled = false
    local distance = apart(here, ship:K2_GetActorLocation())
    say(string.format("Airship is %.0f away after that.", distance))
    if distance > SHIP_FAR then
        callAirship()
    end
end

-- Fast travel -----------------------------------------------------------------
-- The save keeps known and visited marks per map. One major town per region.

local TOWNS = { { 2017, "Grandshelt" }, { 2011, "Grandshelt (map group)" }, { 2030, "Grandport" },
    { 2040, "Nashat" }, { 2060, "Dilmagia" }, { 2070, "Olderion" }, { 2110, "Zoldaad" },
    { 2130, "Mysidia" }, { 2150, "Gronoa underground town" }, { 2170, "Pharm town" } }

openFastTravel = function()
    say("== Fast travel ==")
    local maps = StaticFindObject("/Script/mucha.Default__CPP_BFL_SaveData_PerMap")
    if maps == nil or not maps:IsValid() then
        error("CPP_BFL_SaveData_PerMap not found")
    end
    pcall(function()
        local progress = StaticFindObject("/Script/mucha.Default__CPP_BFL_SaveDataProgress")
        say("  flag 13=" .. tostring(progress:GetFlag(13)) .. " flag 34=" .. tostring(progress:GetFlag(34)))
    end)
    for _, town in ipairs(TOWNS) do
        step(town[2] .. " (" .. town[1] .. ")", function()
            local before = maps:IsVisited(town[1])
            maps:AddKnownMap(town[1])
            maps:AddVisitedMap(town[1])
            local after = maps:IsVisited(town[1])
            say("  visited " .. town[1] .. ": " .. tostring(before) .. " -> " .. tostring(after))
            if after ~= true then
                error("still not visited")
            end
        end)
    end
    say("== Fast travel done ==")
end

-- Enemy balance ---------------------------------------------------------------
-- Enemies stronger than the party come down to just above its average level.
-- Weaker ones stay as they are, and so does anything FULL_STRENGTH or higher.
-- Stats move along the game's own level curve by ratio, so a tough enemy is
-- still tough for its new level. EXP and Gil come down the same way.

local ENEMY, BOSS = 2, 3
local ABOVE = { [ENEMY] = 2, [BOSS] = 3 }
local FULL_STRENGTH = 60
-- Typical values by level, rounded from the medians of the random encounter
-- enemies and of the bosses.
local CURVES = {
    [ENEMY] = {
        levels = { 1, 5, 10, 15, 20, 27, 32, 37, 42, 47, 55 },
        MaxHitPoint = { 110, 300, 650, 1300, 2475, 5000, 8500, 10550, 13900, 19100, 30000 },
        MaxBreakPoint = { 50, 50, 60, 110, 120, 140, 190, 195, 210, 270, 500 },
        Attack = { 45, 62, 105, 150, 167, 200, 260, 271, 335, 500, 560 },
        Defence = { 25, 45, 90, 130, 160, 200, 270, 300, 330, 390, 430 },
        Intelligence = { 20, 32, 63, 110, 145, 180, 260, 270, 335, 380, 570 },
        Mind = { 25, 45, 90, 130, 160, 200, 270, 300, 330, 390, 430 },
        Agility = { 12, 28, 57, 79, 104, 120, 165, 168, 172, 210, 285 },
        Experience = { 10, 28, 50, 90, 212, 400, 525, 630, 1000, 3000, 6000 },
        Money = { 20, 50, 70, 95, 180, 500, 1040, 1300, 1600, 1800, 4000 },
    },
    [BOSS] = {
        levels = { 1, 5, 15, 25, 35, 45, 55 },
        MaxHitPoint = { 1200, 2500, 21000, 45500, 78000, 177500, 240000 },
        MaxBreakPoint = { 150, 200, 600, 800, 850, 1350, 1800 },
        Attack = { 80, 100, 180, 280, 380, 560, 600 },
        Defence = { 40, 50, 70, 180, 250, 350, 480 },
        Intelligence = { 50, 65, 165, 275, 330, 560, 570 },
        Mind = { 40, 50, 70, 180, 250, 350, 480 },
        Agility = { 30, 39, 62, 100, 170, 295, 300 },
        Experience = { 100, 250, 700, 1800, 9000, 14500, 15000 },
        Money = { 50, 90, 2000, 2100, 8000, 12000, 14000 },
    },
}
local BALANCE_FIELDS = { "MaxHitPoint", "MaxBreakPoint", "Attack", "Defence", "Intelligence", "Mind", "Agility",
    "Experience", "Money" }

local function curveAt(curve, field, level)
    local levels, values = curve.levels, curve[field]
    if level <= levels[1] then
        return values[1]
    end
    for i = 2, #levels do
        if level <= levels[i] then
            local t = (level - levels[i - 1]) / (levels[i] - levels[i - 1])
            return values[i - 1] + (values[i] - values[i - 1]) * t
        end
    end
    return values[#values]
end

-- Level fields by unit ID from one of the save's unit lists, if it has them.
local function levelsIn(save, listName)
    local levels, found, shape = {}, false, nil
    for _, e in ipairs(propsOf(save:GetClass())) do
        if e.name == listName and e.kind == "ArrayProperty" then
            local names = {}
            for _, f in ipairs(propsOf(e.prop:GetInner():GetStruct())) do
                names[f.name:lower()] = f.name
                shape = (shape and shape .. ", " or "") .. f.name
            end
            local idField = names.unitid or names.id
            if names.level and idField then
                local list = save[listName]
                for i = 1, #list do
                    levels[list[i][idField]] = list[i][names.level]
                    found = true
                end
            end
        end
    end
    return found and levels or nil, shape
end

local LEVEL_TABLES = { [1001] = "Rain", [1002] = "Lasswell", [1003] = "Fina", [1004] = "Lid", [1005] = "Nichol",
    [1006] = "Darkfina", [1007] = "Jake", [1008] = "Sakura" }
local function levelTable(unit)
    return findTable("Unit/LevelParameter/Playable/DT_UnitLevelParameter" .. LEVEL_TABLES[unit])
end

-- The save has no level, only total EXP. RequiredExperience is what each level
-- costs on its own, so add them up.
local function levelFromExperience(unit)
    local units = StaticFindObject("/Script/mucha.Default__CPP_BFL_SaveDataUnit")
    local exp = units:GetSaveDataUnitExperience(unit)
    local dt, total, best = levelTable(unit), 0, nil
    for n = 1, 99 do
        local row = dt and dt:FindRow(tostring(n))
        if not row then
            break
        end
        total = total + row.RequiredExperience
        if total > exp then
            break
        end
        best = n
    end
    return best
end

local toldLevels = false
local function partyLevel()
    local party = StaticFindObject("/Script/mucha.Default__CPP_BFL_SaveDataParty")
    local levels, how, shapes = nil, "EXP", {}
    pcall(function()
        local save = FindFirstOf("CPP_MuchaSaveDataManager").m_pGameSaveData
        for _, listName in ipairs({ "unitParameterList", "unitList" }) do
            local got, shape = levelsIn(save, listName)
            shapes[#shapes + 1] = listName .. ": " .. tostring(shape)
            if got and not levels then
                levels, how = got, listName
            end
        end
    end)
    local total, count, detail = 0, 0, {}
    -- Covers slots numbered from 0 or from 1.
    local seen = {}
    for slot = 0, 4 do
        local id
        pcall(function() id = party:GetPartyUnitIdFromIndex(slot) end)
        if id and LEVEL_TABLES[id] and not seen[id] then
            seen[id] = true
            local level = levels and levels[id]
            if type(level) ~= "number" or level < 1 then
                pcall(function() level = levelFromExperience(id) end)
            end
            if type(level) == "number" and level >= 1 then
                total, count = total + level, count + 1
                detail[#detail + 1] = LEVEL_TABLES[id] .. " " .. level
            end
        end
    end
    if not toldLevels and count > 0 then
        toldLevels = true
        for _, shape in ipairs(shapes) do
            write("  save " .. shape)
        end
        say("Party levels from " .. how .. ": " .. table.concat(detail, ", "))
    end
    return count > 0 and math.floor(total / count) or nil
end

local originals, balancedFor
-- Sets every enemy for a party of this level, or back to normal with nil.
local function balanceEnemies(level)
    local units = findTable("Unit/DT_UnitParameter")
    if units == nil then
        error("DT_UnitParameter not loaded")
    end
    if originals == nil then
        local read = {}
        for _, name in ipairs(units:GetRowNames()) do
            local rowName = type(name) == "string" and name or name:ToString()
            local row = units:FindRow(rowName)
            -- 299 to 304 are Magic Pots, which aren't fought.
            if CURVES[row.Category] and row.Level < FULL_STRENGTH and not (row.ID >= 299 and row.ID <= 304) then
                local was = { name = rowName, id = row.ID, category = row.Category, Level = row.Level }
                for _, field in ipairs(BALANCE_FIELDS) do
                    was[field] = row[field]
                end
                read[#read + 1] = was
            end
        end
        originals = read
    end
    local changed, bad = 0, 0
    for _, was in ipairs(originals) do
        local row = units:FindRow(was.name)
        local target = level and math.min(was.Level, level + ABOVE[was.category]) or was.Level
        row.Level = target
        was.set = { Level = target }
        for _, field in ipairs(BALANCE_FIELDS) do
            local value = was[field]
            if target < was.Level and value > 0 then
                local curve = CURVES[was.category]
                value = math.max(1, math.floor(value * curveAt(curve, field, target) / curveAt(curve, field, was.Level) + 0.5))
            end
            row[field] = value
            was.set[field] = value
            if row[field] ~= value then
                bad = bad + 1
            end
        end
        if target < was.Level then
            changed = changed + 1
            if changed % 60 == 1 then
                write(string.format("    unit %d: level %d -> %d, HP %d -> %d, Attack %d -> %d, EXP %d -> %d", was.id, was.Level,
                    row.Level, was.MaxHitPoint, row.MaxHitPoint, was.Attack, row.Attack, was.Experience, row.Experience))
            end
        end
    end
    say(string.format("Enemy balance: party level %s, %d of %d enemies lowered, %d failed writes.",
        tostring(level), changed, #originals, bad))
end

local function keepBalance()
    local level = nil
    if balanceOn then
        local manager = FindFirstOf("CPP_MapManager")
        if manager == nil or not manager:IsValid() then
            return
        end
        level = partyLevel()
        if level == nil then
            return
        end
    end
    local undone = 0
    if level ~= nil and level == balancedFor then
        local units = findTable("Unit/DT_UnitParameter")
        for _, was in ipairs(originals) do
            local row = units:FindRow(was.name)
            if row.Level ~= was.set.Level or row.MaxHitPoint ~= was.set.MaxHitPoint then
                undone = undone + 1
            end
        end
        if undone > 0 then
            say("Enemy balance: something put back " .. undone .. " enemies.")
        end
    end
    if level ~= balancedFor or undone > 0 then
        balanceEnemies(level)
        balancedFor = level
    end
end

-- Crystal Shard hunt ----------------------------------------------------------
-- SHARDS_HIDDEN chests hold a Crystal Shard: at least one in every region, no
-- two in one place, always the same chests for the same randomizer seed. The
-- Crystal Tower's island stays off the world map until SHARDS_NEEDED are found.
-- The shard is a jail key the game made but never gives out.

local SHARD, SHARDS_HIDDEN, SHARDS_NEEDED = 20018, 12, 8
local CHEST_TABLE, MAP_TABLE = "Map/Gimmick/TreasureBox/CDT_MapGimmickTreasureBox", "Map/CDT_MapData_Prod"
local TOWER_LEVEL, TOWER_CONDITION = "Wld_10Cry_BG", "{progress:0}>=7090"
-- Places with chests that the world map leads straight into at progress 7090.
local HUNT_MAPS = { 2000, 2020, 2030, 2040, 2050, 2060, 2070, 2090, 2110, 2120, 2130, 2140, 2150, 2160, 2170, 3001,
    3010, 3030, 3040, 3050, 3060, 3070, 3080, 3100, 3110, 3180, 3200, 3220, 3230, 3240, 3250, 3260, 3271, 10001, 10031 }

local function text(value)
    if type(value) == "string" then
        return value
    end
    return value:ToString()
end

local function randomizerSeed()
    local f = io.open((DIR:gsub("FFRLogicProbe", "FFRRandomizer")) .. "Randomizer.txt", "r")
    local seed
    if f then
        seed = f:read("a"):match("seed=(%d+)")
        f:close()
    end
    return seed or "1"
end

-- Picks the chests from { row =, map =, region = } entries.
local function pickChests(chests, seed)
    local state = 7
    for c in ("shards" .. seed):gmatch(".") do
        state = (state * 31 + c:byte()) % 2147483647
    end
    local function roll(n)
        state = state * 48271 % 2147483647
        return state % n + 1
    end
    for _ = 1, 10 do
        roll(2)
    end
    for i = #chests, 2, -1 do
        local j = roll(i)
        chests[i], chests[j] = chests[j], chests[i]
    end
    local picked, maps, regions = {}, {}, {}
    for pass = 1, 2 do
        for _, c in ipairs(chests) do
            if #picked < SHARDS_HIDDEN and not maps[c.map] and (pass == 2 or not regions[c.region]) then
                picked[#picked + 1] = c
                maps[c.map], regions[c.region] = true, true
            end
        end
    end
    return picked
end

local huntChests
-- Puts the shards in their chests; returns how many writes it took.
local function placeShards()
    local writes = 0
    for _, dt in ipairs(tablesOf(CHEST_TABLE)) do
        for _, c in ipairs(huntChests) do
            local row
            pcall(function() row = dt:FindRow(c.row) end)
            if row ~= nil and (row.ItemId ~= SHARD or row.ItemNum ~= 1) then
                row.ItemId, row.ItemNum = SHARD, 1
                writes = writes + 1
            end
        end
    end
    return writes
end

startHunt = function()
    local ok = step("hide " .. SHARDS_HIDDEN .. " Crystal Shards", function()
        local allowed, chests = {}, {}
        for _, id in ipairs(HUNT_MAPS) do
            allowed[id] = true
        end
        local dt = findTable(CHEST_TABLE)
        local names = {}
        for _, name in ipairs(dt:GetRowNames()) do
            names[#names + 1] = text(name)
        end
        table.sort(names)
        for _, name in ipairs(names) do
            local row = dt:FindRow(name)
            -- Key items, artifacts and Gil stay where they are.
            if allowed[row.mapId] and row.ItemId > 0 and row.ItemId < 20000 then
                chests[#chests + 1] = { row = name, map = row.mapId, region = name:match("_(%d%d)%a+_") or "?" }
            end
        end
        if not huntChests then
            huntChests = pickChests(chests, randomizerSeed())
        end
        placeShards()
        for _, c in ipairs(huntChests) do
            local row = dt:FindRow(c.row)
            if row.ItemId ~= SHARD then
                error(c.row .. " still holds " .. tostring(row.ItemId))
            end
            write("    shard in " .. c.row)
        end
        if #huntChests ~= SHARDS_HIDDEN then
            error("only " .. #huntChests .. " chests found")
        end
    end)
    local gated = 0
    ok = step("Crystal Tower needs " .. SHARDS_NEEDED .. " shards", function()
        local condition = TOWER_CONDITION .. "&{item:" .. SHARD .. "}>=" .. SHARDS_NEEDED
        for _, dt in ipairs(tablesOf(MAP_TABLE)) do
            local row
            pcall(function() row = dt:FindRow("Wld") end)
            if row ~= nil then
                local list = row.mainProgressLoadLevelList
                for i = 1, #list do
                    if #list[i].subLevelNameList > 0 and text(list[i].subLevelNameList[1]) == TOWER_LEVEL then
                        local now = text(list[i].Condition)
                        if now ~= TOWER_CONDITION and now ~= condition then
                            error("unexpected condition " .. now)
                        end
                        list[i].Condition = condition
                        if text(list[i].Condition) ~= condition then
                            error("still " .. text(list[i].Condition))
                        end
                        gated = gated + 1
                    end
                end
            end
        end
        if gated == 0 then
            error("the tower's entry wasn't found")
        end
    end) and ok
    -- Only looks, so a failure here doesn't stop the test.
    step("name the Crystal Shard", function()
        local dt = findTable("Item/DT_ValuableItemData")
        for _, name in ipairs(dt:GetRowNames()) do
            local row = dt:FindRow(text(name))
            if row.ID == SHARD then
                row.Name = FText("Crystal Shard")
                row.Description = FText("Find " .. SHARDS_NEEDED .. " to reveal the Crystal Tower.")
                for field, value in pairs({ nameSg = "Crystal Shard", namePl = "Crystal Shards",
                    nameDetSg = "a Crystal Shard", nameDetPl = "Crystal Shards" }) do
                    pcall(function() row[field] = FText(value) end)
                end
                write("    named " .. text(row.Name))
            end
        end
    end)
    return ok
end

local function inventory()
    return StaticFindObject("/Script/mucha.Default__CPP_BFL_SaveDataInventory")
end

-- The tower can be entered from the air even with its island hidden, so until
-- the shards are found: take it off the landmark list, and sink whatever near
-- it on the world map could start the trip.
local TOWER_MAP, TOWER_SPOT, TOWER_RADIUS, SINK = 3280, { X = -4080.0, Y = -8495.0 }, 3000, 60000.0
local TOWER_ACTORS = { "BP_MapTransitionTrigger_C", "CPP_MapTransitionTrigger", "BP_MapLandmarkPoint_C",
    "CPP_MapLandmarkPoint", "BP_MapAirShipLandingPoint_C", "CPP_MapAirShipLandingPoint", "BP_MapGimmick_EventTrigger_C",
    "CPP_MapGimmick_TriggerBase", "CPP_MapGimmick_InteractEventTrigger" }
local sunk, describedActors, towerOpen = {}, {}, nil

local function setLandmark(open)
    local changed = 0
    for _, path in ipairs({ "/Game/Datatable/Map/DA_MapLandmark.DA_MapLandmark",
        "/Game/Field/Landmark/Data/DA_LandmarkList.DA_LandmarkList" }) do
        pcall(function()
            local asset = StaticFindObject(path)
            local list = path:find("DA_MapLandmark", 1, true) and asset.landmarkDataList or asset.DataList
            for i = 1, #list do
                local inner = list[i].landmarkDataList
                local near = list[i].Location
                if math.sqrt((near.X - TOWER_SPOT.X) ^ 2 + (near.Y - TOWER_SPOT.Y) ^ 2) < TOWER_RADIUS then
                    for j = 1, #inner do
                        inner[j].mapId = open and TOWER_MAP or -1
                        changed = changed + 1
                    end
                end
            end
        end)
    end
    return changed
end

local function describe(actor)
    local parts = {}
    for _, e in ipairs(propsOf(actor:GetClass())) do
        local v
        pcall(function() v = actor[e.name] end)
        local shown = "?"
        pcall(function() shown = show(e.prop, e.kind, v, 2) end)
        parts[#parts + 1] = e.name .. "=" .. shown
    end
    return table.concat(parts, ", ")
end

local function lockTower(open)
    if open ~= towerOpen then
        -- Tries again next time if the landmarks aren't loaded yet.
        local set = setLandmark(open)
        if set > 0 then
            towerOpen = open
            say("Crystal Tower " .. (open and "unlocked" or "locked") .. ": " .. set .. " landmarks set.")
        end
    end
    if not onWorldMap() then
        return
    end
    if open then
        for full, was in pairs(sunk) do
            pcall(function()
                if was.actor:IsValid() then
                    was.actor:SetActorEnableCollision(true)
                    was.actor:K2_SetActorLocation(was.at, false, {}, true)
                    say("  raised " .. full)
                end
            end)
        end
        sunk = {}
        return
    end
    for _, class in ipairs(TOWER_ACTORS) do
        for _, actor in ipairs(FindAllOf(class) or {}) do
            pcall(function()
                local full = actor:IsValid() and actor:GetFullName()
                if not full or full:find("Default__", 1, true) or not full:find("/Game/Map/Wld", 1, true) then
                    return
                end
                local at = actor:K2_GetActorLocation()
                if at.Z < -SINK / 2 or apart(at, TOWER_SPOT) > TOWER_RADIUS then
                    return
                end
                local first = not describedActors[full]
                if first then
                    describedActors[full] = true
                    write("  near the tower: " .. full .. " " .. spot(at) .. " | " .. describe(actor))
                end
                sunk[full] = { actor = actor, at = { X = at.X, Y = at.Y, Z = at.Z } }
                actor:K2_SetActorLocation({ X = at.X, Y = at.Y, Z = at.Z - SINK }, false, {}, true)
                actor:SetActorEnableCollision(false)
                if first then
                    say("  sank " .. full .. ", now " .. spot(actor:K2_GetActorLocation()))
                end
            end)
        end
    end
end

-- If neither works, the log should say what is near the party at the prompt.
local function listNearby()
    local at = FindFirstOf("PlayerController").Pawn:K2_GetActorLocation()
    say("== Near " .. spot(at) .. " ==")
    local count = 0
    for _, actor in ipairs(FindAllOf("Actor") or {}) do
        pcall(function()
            local full = actor:GetFullName()
            if actor:IsValid() and not full:find("StaticMesh", 1, true) and not full:find("Niagara", 1, true) then
                local there = actor:K2_GetActorLocation()
                if apart(there, at) < TOWER_RADIUS then
                    count = count + 1
                    write("  " .. full .. " " .. spot(there))
                end
            end
        end)
    end
    say("== " .. count .. " things nearby ==")
end

local putBack = 0
local lastShards
local function watchShards()
    if not huntChests then
        return
    end
    local writes = placeShards()
    if writes > 0 and putBack < 5 then
        putBack = putBack + 1
        say("Crystal Shards put back in " .. writes .. " chest rows.")
    end
    local count = inventory():FindInventory(SHARD)
    if count ~= lastShards then
        lastShards = count
        say("Crystal Shards: " .. tostring(count) .. " (need " .. SHARDS_NEEDED .. ")")
    end
    lockTower(type(count) == "number" and count >= SHARDS_NEEDED)
end

-- Run -------------------------------------------------------------------------

say("FFRLogicProbe started " .. os.date("%Y-%m-%d %H:%M") .. ".")

local dumped, lastWorld, quiet = false, nil, 0
local lastFollowError, lastBalanceError, lastShardError
LoopAsync(2500, function()
    ExecuteInGameThread(function()
        local ok, err = pcall(watchAirship)
        if not ok and tostring(err) ~= lastState then
            lastState = tostring(err)
            write("Airship watch: " .. lastState)
        end
        local balanced, problem = pcall(keepBalance)
        if not balanced and problem ~= lastBalanceError then
            lastBalanceError = problem
            say("Enemy balance failed: " .. tostring(problem))
        end
        local watched, trouble = pcall(watchShards)
        if not watched and trouble ~= lastShardError then
            lastShardError = trouble
            say("Crystal Shards failed: " .. tostring(trouble))
        end
        local followed, why = pcall(followShip)
        if not followed and why ~= lastFollowError then
            lastFollowError = why
            write("Airship follow: " .. tostring(why))
        end
        pcall(function()
            if not dumped then
                local ready = StaticFindObject(ROOT .. "Event/TalkEvent/CDT_TalkEventData_Prod.CDT_TalkEventData_Prod")
                if ready == nil or not ready:IsValid() then
                    return
                end
                dumped = true
                for _, short in ipairs(GATES) do
                    dumpTable(short)
                end
                dumpTable("Map/CDT_MapData_Prod", MAP_FIELDS)
                dumpClasses()
                say("Tables and classes written. Ctrl+F9 here arms the Open World test.")
            end
            local manager = FindFirstOf("CPP_MapManager")
            if manager == nil or not manager:IsValid() then
                return
            end
            local world = manager:GetWorld():GetFullName() .. " " .. tostring(manager:GetAddress())
            if world ~= lastWorld then
                lastWorld, quiet = world, 0
            else
                quiet = quiet + 1
                if quiet == 2 then
                    dumpMap(world)
                end
            end
        end)
    end)
    return false
end)

pcall(function()
    RegisterKeyBind(Key.F7, function()
        ExecuteInGameThread(function() dumpMap("F7 " .. tostring(lastWorld)) end)
    end)
end)
pcall(function()
    RegisterKeyBind(Key.F9, { ModifierKey.CONTROL }, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(armOpenWorld)
            if not ok then
                say("Arming failed: " .. tostring(err))
            end
        end)
    end)
end)
pcall(function()
    RegisterKeyBind(Key.F5, { ModifierKey.CONTROL }, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(listNearby)
            if not ok then
                say("Listing failed: " .. tostring(err))
            end
        end)
    end)
end)
pcall(function()
    RegisterKeyBind(Key.F6, { ModifierKey.CONTROL }, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(function()
                if not huntChests then
                    error("press Ctrl+F9 on the title screen first")
                end
                inventory():AddInventory(SHARD, 1)
            end)
            say(ok and "Gave a Crystal Shard." or "Giving a shard failed: " .. tostring(err))
        end)
    end)
end)
pcall(function()
    RegisterKeyBind(Key.F11, { ModifierKey.CONTROL }, function()
        balanceOn = not balanceOn
        say("Enemy balance " .. (balanceOn and "on." or "off."))
    end)
end)
pcall(function()
    RegisterKeyBind(Key.F10, { ModifierKey.CONTROL }, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(openFastTravel)
            if not ok then
                say("Fast travel failed: " .. tostring(err))
            end
        end)
    end)
end)
pcall(function()
    RegisterKeyBind(Key.F8, { ModifierKey.CONTROL }, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(callAirship)
            if not ok then
                say("Bringing the airship failed: " .. tostring(err))
            end
        end)
    end)
end)
