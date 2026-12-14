-- Open World, the open_world option: a New Game starts on the airship with
-- Chapters 1 to 7 done, everyone joined at the starting level and the major
-- towns open for fast travel. Enemies come down to the party's level, and the
-- Crystal Tower stays locked until enough hidden Crystal Shards are found.
-- Signposts on the world map can name places with a shard.
--
-- Tables change for every save while the option is on. Everything else only
-- touches saves holding MARK, a story flag the game never uses, which the
-- Open World start sets along with the rest of its flags.
--
-- main.lua calls this with the settings and its helpers: placeName, log, fail,
-- newRng, addPatch, addSpoiler, sortedRowNames, nameText, tableFamily.
return function(api)
local M = {}
local log, nameText, tableFamily = api.log, api.nameText, api.tableFamily

local MARK = 1343
local LEVEL = api.settings.startLevel
local SHARD, SHARDS_HIDDEN, SHARDS_NEEDED = 20018, api.settings.shardsHidden, api.settings.shardsNeeded

-- Helpers ---------------------------------------------------------------------

local function valid(object)
    return object ~= nil and object:IsValid()
end

local function findTable(short)
    local path = "/Game/Datatable/" .. short .. "." .. short:match("[^/]+$")
    local found = StaticFindObject(path)
    if not valid(found) then
        -- Not in memory yet: ask the game for it. Only runs in the game thread.
        pcall(function() LoadAsset(path) end)
        found = StaticFindObject(path)
    end
    return valid(found) and found or nil
end

-- A row, or nil when this table of the family doesn't hold it.
local function findRow(dataTable, name)
    local ok, row = pcall(function() return dataTable:FindRow(name) end)
    return ok and row or nil
end

-- The game's saved state sits behind static functions on these classes.
local function lib(name)
    local found = StaticFindObject("/Script/mucha.Default__CPP_BFL_" .. name)
    if not valid(found) then
        error("CPP_BFL_" .. name .. " not found")
    end
    return found
end

local function mapManager()
    local manager = FindFirstOf("CPP_MapManager")
    return valid(manager) and manager or nil
end

local function onWorldMap()
    local manager = mapManager()
    return manager ~= nil and manager:GetWorld():GetFullName():find("/Wld_PL", 1, true) ~= nil
end

local function isOpenSave()
    return lib("SaveDataProgress"):GetFlag(MARK) == true
end

local function playerSpot()
    local controller = FindFirstOf("PlayerController")
    local pawn = valid(controller) and controller.Pawn or nil
    return valid(pawn) and pawn:K2_GetActorLocation() or nil
end

local function apart(a, b)
    return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2)
end

-- New Game --------------------------------------------------------------------
-- A New Game plays C01_001_01, then C01_001A (the prologue). Open World sends
-- it to C06_601_Trigger instead: the game's own cutscene-free jump to the
-- airship, changed to leave story progress at 7090 (Chapter 7 done).

local START_EVENT, AFTER_START, TARGET_EVENT = "C01_001_01", "C01_001A", "C06_601_Trigger"
-- Flags left on after Chapters 1 to 7 (replayed from the event table), plus
-- the ones the game's own Setup start has, fast travel and the airship tutorial.
local FLAGS = { 10, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    90, 102, 103, 105, 106, 107, 108, 110, 112, 124, 125, 140, 200, 201, 202, 203, 205, 213, 300, 301, 302,
    305, 306, 307, 308, 400, 401, 402, 403, 404, 405, 406, 429, 430, 431, 432, 500, 501, 502, 503, 504, 505,
    506, 507, 508, 553, 617, 618, 619, 620, 1180, 1195, 1223, 1225, 1226, 1363, 1364 }
FLAGS[#FLAGS + 1] = MARK
local START_PROGRESS, START_MAP, START_POINT = 7090, 20001, 22
local PARTY = { 1001, 1002, 1003, 1004 }

-- Adds the missing numbers to an int array, then checks they're all there.
local function addNumbers(array, numbers)
    local function read()
        local have = {}
        for i = 1, #array do
            have[array[i]] = true
        end
        return have
    end
    local have, added = read(), false
    for _, n in ipairs(numbers) do
        if not have[n] then
            array[#array + 1] = n
            added = true
        end
    end
    have = added and read() or have
    for _, n in ipairs(numbers) do
        if not have[n] then
            error("flag " .. n .. " wasn't added")
        end
    end
end

local function setLanding(row)
    local progress, place = row.ProgressList[1], row.TransitionLocation
    progress.Value = START_PROGRESS
    place.mapId, place.pointId, place.bDoAutoSave = START_MAP, START_POINT, true
    row.IsRecover = true
    progress, place = row.ProgressList[1], row.TransitionLocation
    if #row.ProgressList ~= 1 or progress.ID ~= 0 or progress.Value ~= START_PROGRESS
            or place.mapId ~= START_MAP or place.pointId ~= START_POINT then
        error("the airship start didn't take")
    end
    addNumbers(row.OnFlagList, FLAGS)
end

local function setParty()
    local init = findTable("SaveData/DT_InitGameSaveData")
    if init == nil then
        error("DT_InitGameSaveData not loaded")
    end
    local new = init:FindRow("NewGame")
    local join = init:FindRow("Setup").unitDataList[1].JoinStatus
    for i = 1, #new.unitDataList do
        local unit = new.unitDataList[i]
        unit.JoinStatus = join
        unit.Level = LEVEL
        -- Archwitch Fina starts with her prologue whip; a Leather Whip suits level 10.
        if unit.EquipWeaponId == 10699 then
            unit.EquipWeaponId = 10601
        end
    end
    for i, id in ipairs(PARTY) do
        new.Party.partyList[i] = id
        if new.Party.partyList[i] ~= id then
            error("the starting party didn't take")
        end
    end
    if new.unitDataList[1].JoinStatus ~= join or new.unitDataList[1].Level ~= LEVEL then
        error("the starting characters didn't take")
    end
end

local started = false
-- Rechecked every tick. The redirect comes last, so a New Game never skips the
-- prologue unless everything it skips to is ready.
local function setStart()
    local starts, landings = {}, 0
    for _, dataTable in ipairs(tableFamily(findTable("Event/TalkEvent/CDT_TalkEventData_Prod"))) do
        local target = findRow(dataTable, TARGET_EVENT)
        if target ~= nil then
            setLanding(target)
            landings = landings + 1
        end
        local start = findRow(dataTable, START_EVENT)
        if start ~= nil then
            starts[#starts + 1] = start
        end
    end
    if landings == 0 or #starts == 0 then
        error("the New Game events weren't found")
    end
    setParty()
    for _, start in ipairs(starts) do
        local entry = start.ContinuousEventList[1]
        local now = nameText(entry.EventId)
        if now ~= TARGET_EVENT then
            if now ~= AFTER_START then
                error("New Game leads to " .. now)
            end
            if not pcall(function() entry.EventId = FName(TARGET_EVENT) end) then
                entry.EventId = TARGET_EVENT
            end
            if nameText(start.ContinuousEventList[1].EventId) ~= TARGET_EVENT then
                error("New Game still leads to " .. now)
            end
        end
    end
    if not started then
        started = true
        log("Open World: ready. A New Game starts on the airship.")
    end
end

-- Crystal Shards --------------------------------------------------------------
-- Some chests hold a Crystal Shard: one in every region before any gets a
-- second, and no two in one place. The shard is a jail key the game made but never gives out.

-- Places with chests that the world map leads straight into at progress 7090.
local HUNT_MAPS = { 2000, 2020, 2030, 2040, 2050, 2060, 2070, 2090, 2110, 2120, 2130, 2140, 2150, 2160, 2170, 3001,
    3010, 3030, 3040, 3050, 3060, 3070, 3080, 3100, 3110, 3180, 3200, 3220, 3230, 3240, 3250, 3260, 3271, 10001, 10031 }

-- Picks from { row =, map =, region = } entries, already shuffled.
local function pickChests(chests)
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

-- The shard's name in the game. Set directly rather than through the plan, so
-- a field this game version lacks doesn't stop the plan's other text changes.
local SHARD_TEXTS = { Name = "Crystal Shard", nameSg = "Crystal Shard", namePl = "Crystal Shards",
    nameDetSg = "a Crystal Shard", nameDetPl = "Crystal Shards",
    Description = "Find " .. SHARDS_NEEDED .. " to reveal the Crystal Tower." }
local shardRow

local function nameShard()
    local dataTable = findTable("Item/DT_ValuableItemData")
    if dataTable == nil then
        return
    end
    if shardRow == nil then
        for _, name in ipairs(api.sortedRowNames(dataTable)) do
            if dataTable:FindRow(name).ID == SHARD then
                shardRow = name
            end
        end
    end
    local row = dataTable:FindRow(shardRow)
    for field, value in pairs(SHARD_TEXTS) do
        pcall(function()
            if row[field]:ToString() ~= value then
                row[field] = FText(value)
            end
        end)
    end
end

-- The maps with a shard, in the order the signs name them.
local shardMaps = {}

-- Adds the shards to the plan, after every shuffle that moves chest items.
-- canReplace(id) says whether a chest's item can be given up.
function M.plan(plan, settings, tables, canReplace)
    local allowed, chests = {}, {}
    for _, id in ipairs(HUNT_MAPS) do
        allowed[id] = true
    end
    for _, name in ipairs(api.sortedRowNames(tables.chests)) do
        local row = tables.chests:FindRow(name)
        local patch = plan.patchIndex[table.concat({ "chests", name, "nil", "nil", "ItemId", "nil" }, "|")]
        local item = patch and patch.value or row.ItemId
        if allowed[row.mapId] and row.ItemId > 0 and canReplace(row.ItemId) and canReplace(item) then
            chests[#chests + 1] = { row = name, map = row.mapId, region = name:match("_(%d%d)%a+_") or "?" }
        end
    end
    api.newRng(settings.seed, "crystal shards").shuffle(chests)
    local picked = pickChests(chests)
    if #picked < SHARDS_NEEDED then
        error("only " .. #picked .. " chests can hold a Crystal Shard")
    end
    shardMaps = {}
    for i, c in ipairs(picked) do
        shardMaps[i] = c.map
    end
    api.newRng(settings.seed, "shard hints").shuffle(shardMaps)
    table.sort(picked, function(a, b) return a.row < b.row end)
    local isShard = {}
    api.addSpoiler(plan, "Crystal Shards", string.format("%d hidden, %d needed for the Crystal Tower", #picked, SHARDS_NEEDED))
    for _, c in ipairs(picked) do
        isShard[c.row] = true
        api.addPatch(plan, "chests", c.row, "ItemId", SHARD)
        api.addPatch(plan, "chests", c.row, "ItemNum", 1)
        api.addSpoiler(plan, "Crystal Shards", c.row)
    end
    -- The chest list's own lines for these chests no longer hold.
    local lines = plan.spoiler.Chests or {}
    for i, line in ipairs(lines) do
        local row = line:match("^%S+")
        if isShard[row] then
            lines[i] = string.format("%-22s Crystal Shard x1", row)
        end
    end
    log(string.format("Open World: %d Crystal Shards hidden, from %d possible chests.", #picked, #chests))
end

-- Hints -----------------------------------------------------------------------
-- Every signpost on the world map gets a line naming a place with a shard,
-- under its own directions. They all read from one table, which the game may
-- unload and load again, so this is rechecked every tick.

local signTexts, toldSigns = {}, false

local function numberIn(name)
    return tonumber(name:match("(%d+)$") or "-1")
end

local function setSigns()
    local dataTable = findTable("Event/Text/GimmickEvent/DT_GimEV_Guide")
    if dataTable == nil or #shardMaps == 0 then
        return
    end
    -- Two kinds of row, GimEv_Guide_001 and NewRow_0; each counts on its own.
    local kinds = { {}, {} }
    for _, name in ipairs(api.sortedRowNames(dataTable)) do
        local kind = name:find("^GimEv_Guide") and kinds[1] or kinds[2]
        kind[#kind + 1] = name
    end
    for _, names in ipairs(kinds) do
        table.sort(names, function(a, b) return numberIn(a) < numberIn(b) end)
        local count = 0
        for _, name in ipairs(names) do
            local row = dataTable:FindRow(name)
            local now = row.ContentText:ToString()
            if signTexts[name] == nil then
                local text = now
                if now:match("%S") then
                    count = count + 1
                    local map = shardMaps[(count - 1) % #shardMaps + 1]
                    text = now .. "\nCrystal Shard: " .. (api.placeName(map) or "map " .. map)
                end
                signTexts[name] = text
                if not toldSigns then
                    log("Open World sign " .. name .. ": " .. (text:gsub("%s*\n%s*", " / ")))
                end
            end
            if now ~= signTexts[name] then
                row.ContentText = FText(signTexts[name])
            end
        end
    end
    toldSigns = true
end

-- Crystal Tower ---------------------------------------------------------------
-- Its island only loads with the shards in hand. The tower can be entered from
-- the air even so, so its landmark and the two world map actors that start the
-- trip are put out of reach as well.

local TOWER_LEVEL, TOWER_CONDITION = "Wld_10Cry_BG", "{progress:0}>=7090"
local LOCKED_CONDITION = TOWER_CONDITION .. "&{item:" .. SHARD .. "}>=" .. SHARDS_NEEDED
local TOWER_MAP, TOWER_SPOT, TOWER_RADIUS, SINK = 3280, { X = -4080.0, Y = -8495.0 }, 3000, 60000.0
local TOWER_ACTORS = { "BP_MapTransitionTrigger_C", "BP_MapLandmarkPoint_C" }

local function setIsland(condition)
    local found = false
    for _, dataTable in ipairs(tableFamily(findTable("Map/CDT_MapData_Prod"))) do
        local row = findRow(dataTable, "Wld")
        local list = row ~= nil and row.mainProgressLoadLevelList or {}
        for i = 1, #list do
            local entry = list[i]
            if #entry.subLevelNameList > 0 and nameText(entry.subLevelNameList[1]) == TOWER_LEVEL then
                found = true
                local now = nameText(entry.Condition)
                if now ~= condition then
                    if now ~= TOWER_CONDITION and now ~= LOCKED_CONDITION then
                        error("unexpected tower condition " .. now)
                    end
                    entry.Condition = condition
                end
            end
        end
    end
    if not found then
        error("the tower's island wasn't found")
    end
end

local landmarkLocked, sunk = false, {}

local function setLandmark(locked)
    local asset = StaticFindObject("/Game/Datatable/Map/DA_MapLandmark.DA_MapLandmark")
    if not valid(asset) then
        return false
    end
    local changed = false
    local list = asset.landmarkDataList
    for i = 1, #list do
        if apart(list[i].Location, TOWER_SPOT) < TOWER_RADIUS then
            local inner = list[i].landmarkDataList
            for j = 1, #inner do
                inner[j].mapId = locked and -1 or TOWER_MAP
                changed = true
            end
        end
    end
    return changed
end

local function lockTower(locked)
    if locked ~= landmarkLocked and setLandmark(locked) then
        landmarkLocked = locked
        log("Open World: Crystal Tower " .. (locked and "locked." or "unlocked."))
    end
    if not onWorldMap() then
        return
    end
    if not locked then
        for _, was in pairs(sunk) do
            pcall(function()
                if was.actor:IsValid() then
                    was.actor:SetActorEnableCollision(true)
                    was.actor:K2_SetActorLocation(was.at, false, {}, true)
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
                sunk[full] = { actor = actor, at = { X = at.X, Y = at.Y, Z = at.Z } }
                actor:K2_SetActorLocation({ X = at.X, Y = at.Y, Z = at.Z - SINK }, false, {}, true)
                actor:SetActorEnableCollision(false)
            end)
        end
    end
end

-- Airship ---------------------------------------------------------------------

-- Major towns, one per region.
local TOWNS = { { 2017, "Grandshelt" }, { 2011, "Grandshelt (map group)" }, { 2030, "Grandport" },
    { 2040, "Nashat" }, { 2060, "Dilmagia" }, { 2070, "Olderion" }, { 2110, "Zoldaad" },
    { 2130, "Mysidia" }, { 2150, "Gronoa underground town" }, { 2170, "Pharm town" } }

-- Only a fresh Open World save flies without the airship marked as spawned.
-- Unmarked, the game would put it back at its story spot.
local function firstFlight()
    local air = lib("SaveDataMap")
    if air:IsRidingAirShip() ~= true or air:IsAlreadySpawnAirship() ~= false then
        return
    end
    local maps = lib("SaveData_PerMap")
    for _, town in ipairs(TOWNS) do
        maps:AddKnownMap(town[1])
        maps:AddVisitedMap(town[1])
    end
    air:SetAlreadySpawnAirship(true)
    log("Open World: new game, towns opened for fast travel.")
end

local function parkedShip()
    for _, ship in ipairs(FindAllOf("CPP_MapGimmick_AirShip") or {}) do
        if ship:IsValid() and not ship:GetFullName():find("Default__", 1, true) then
            return ship
        end
    end
    return nil
end

-- Brings the parked airship to the player. It lands exactly where they stand,
-- a little up, as after a landing: anywhere else the ground may bury it.
local function callAirship()
    local air = lib("SaveDataMap")
    if not onWorldMap() or air:IsRidingAirShip() then
        return
    end
    local ship, at = parkedShip(), playerSpot()
    if ship == nil or at == nil then
        return
    end
    local to = { X = at.X, Y = at.Y, Z = at.Z + 9.0 }
    ship:K2_SetActorLocation(to, false, {}, true)
    air:SetAirShipLocation(to)
    air:SetAlreadySpawnAirship(true)
    log("Open World: airship brought to you.")
end

-- Fast travel leaves the airship behind. When the player turns up far from
-- where they last were on the world map, and far from the airship, bring it.
-- Walking off from the airship never looks like that: each step is short.
local JUMP, JUMP_AFTER_LOAD, SHIP_FAR, SETTLED = 3000, 1200, 1500, 600
local lastSpot, gap, travelled = nil, false, false

local function followShip()
    local at = onWorldMap() and playerSpot() or nil
    local ship = at and parkedShip()
    local riding = lib("SaveDataMap"):IsRidingAirShip()
    if at == nil or (ship == nil and not riding) then
        gap = true
        return
    end
    local here = { X = at.X, Y = at.Y }
    local moved = lastSpot and apart(here, lastSpot) or 0
    if moved > (gap and JUMP_AFTER_LOAD or JUMP) then
        travelled = true
    end
    local settled = lastSpot ~= nil and moved < SETTLED
    lastSpot, gap = here, false
    if riding or not travelled or not settled then
        return
    end
    travelled = false
    if apart(here, ship:K2_GetActorLocation()) > SHIP_FAR then
        callAirship()
    end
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

local LEVEL_TABLES = { [1001] = "Rain", [1002] = "Lasswell", [1003] = "Fina", [1004] = "Lid", [1005] = "Nichol",
    [1006] = "Darkfina", [1007] = "Jake", [1008] = "Sakura" }

-- The save has no level, only total EXP. RequiredExperience is what each level
-- costs on its own, so add them up.
local function unitLevel(unit)
    local exp = lib("SaveDataUnit"):GetSaveDataUnitExperience(unit)
    local dataTable = findTable("Unit/LevelParameter/Playable/DT_UnitLevelParameter" .. LEVEL_TABLES[unit])
    local total, best = 0, nil
    for n = 1, 99 do
        local row = dataTable and findRow(dataTable, tostring(n))
        if row == nil then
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

-- The active party's average level, or nil when it can't be read.
local function partyLevel()
    local party = lib("SaveDataParty")
    local total, count, seen = 0, 0, {}
    -- Covers slots numbered from 0 or from 1.
    for slot = 0, 4 do
        local ok, id = pcall(function() return party:GetPartyUnitIdFromIndex(slot) end)
        if ok and id ~= nil and LEVEL_TABLES[id] and not seen[id] then
            seen[id] = true
            local level = unitLevel(id)
            if level then
                total, count = total + level, count + 1
            end
        end
    end
    return count > 0 and math.floor(total / count) or nil
end

local BALANCED = { Level = true }
for _, field in ipairs(BALANCE_FIELDS) do
    BALANCED[field] = true
end
-- Every enemy as the plan left it, by row name, and the party level they're
-- set for (nil: untouched).
local originals, balancedFor

local function readOriginals(units)
    local read = {}
    for _, name in ipairs(api.sortedRowNames(units)) do
        local row = units:FindRow(name)
        -- 299 to 304 are Magic Pots, which aren't fought.
        if CURVES[row.Category] and row.Level < FULL_STRENGTH and not (row.ID >= 299 and row.ID <= 304) then
            -- A swapped-in boss may be in another category than the stats it took.
            local category = api.statCategory(name)
            local was = { category = CURVES[category] and category or row.Category, Level = row.Level }
            for _, field in ipairs(BALANCE_FIELDS) do
                was[field] = row[field]
            end
            read[name] = was
        end
    end
    return read
end

-- Sets every enemy for a party of this level, or back to normal with nil.
local function balanceEnemies(units, level)
    local lowered, total = 0, 0
    for name, was in pairs(originals) do
        local row = units:FindRow(name)
        local target = level and math.min(was.Level, level + ABOVE[was.category]) or was.Level
        was.set = { Level = target }
        for _, field in ipairs(BALANCE_FIELDS) do
            local value = was[field]
            if target < was.Level and value > 0 then
                local curve = CURVES[was.category]
                value = math.max(1, math.floor(value * curveAt(curve, field, target) / curveAt(curve, field, was.Level) + 0.5))
            end
            was.set[field] = value
        end
        for field, value in pairs(was.set) do
            row[field] = value
        end
        total = total + 1
        if target < was.Level then
            lowered = lowered + 1
        end
    end
    balancedFor = level
    log(level and string.format("Open World: party level %d, %d of %d enemies lowered.", level, lowered, total)
        or "Open World: enemies back to normal.")
end

local function keepBalance(open)
    local level
    if open then
        level = partyLevel()
        if level == nil then
            return
        end
    elseif balancedFor == nil then
        return
    end
    local units = findTable("Unit/DT_UnitParameter")
    if units == nil then
        return
    end
    originals = originals or readOriginals(units)
    local undone = false
    if level ~= nil and level == balancedFor then
        for name, was in pairs(originals) do
            local row = units:FindRow(name)
            if row.Level ~= was.set.Level or row.MaxHitPoint ~= was.set.MaxHitPoint then
                undone = true
                break
            end
        end
    end
    if level ~= balancedFor or undone then
        balanceEnemies(units, level)
    end
end

-- Whether the balance owns this patch's field right now, so the plan leaves it.
function M.holds(patch)
    return balancedFor ~= nil and patch.family == "units" and patch.array == nil
        and BALANCED[patch.field] == true and originals[patch.row] ~= nil
end

-- Run -------------------------------------------------------------------------

-- Failures here stop Open World from working, so the app shows them.
local function must(what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        api.fail("open world " .. what, "Open World, " .. what .. ": " .. tostring(err))
    end
end

-- These can fail for a moment while the game loads, so they're only logged.
local lastTrouble = {}
local function try(what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and lastTrouble[what] ~= tostring(err) then
        lastTrouble[what] = tostring(err)
        log("Open World, " .. what .. ": " .. tostring(err))
    end
end

local lastShards, wasOpen

local function watchTower()
    local count = lib("SaveDataInventory"):FindInventory(SHARD)
    if count ~= lastShards then
        lastShards = count
        log("Open World: " .. tostring(count) .. " of " .. SHARDS_NEEDED .. " Crystal Shards.")
    end
    lockTower(not (type(count) == "number" and count >= SHARDS_NEEDED))
end

-- Called in the game thread each tick, after the plan is applied.
function M.tick()
    must("New Game", setStart)
    try("shard name", nameShard)
    if api.settings.shardHints then
        try("signs", setSigns)
    end
    -- No map: the title screen or a load. The tower stays as the last save
    -- left it, and gated until there has been one.
    if mapManager() == nil then
        gap = true
        if wasOpen == nil then
            must("Crystal Tower", setIsland, LOCKED_CONDITION)
        end
        return
    end
    local read, open = pcall(isOpenSave)
    if not read then
        return
    end
    if open ~= wasOpen then
        wasOpen = open
        log(open and "Open World: this is an Open World save."
            or "Open World: this isn't an Open World save, so it's left alone.")
    end
    must("Crystal Tower", setIsland, open and LOCKED_CONDITION or TOWER_CONDITION)
    try("enemy balance", keepBalance, open)
    if open then
        try("first flight", firstFlight)
        try("tower lock", watchTower)
        try("airship", followShip)
    else
        try("tower lock", lockTower, false)
        lastSpot, travelled = nil, false
    end
end

-- Ctrl+F8 brings the airship, in case it's ever out of reach.
function M.bindKeys()
    RegisterKeyBind(Key.F8, { ModifierKey.CONTROL }, function()
        ExecuteInGameThread(function()
            try("airship call", function()
                if isOpenSave() then
                    callAirship()
                end
            end)
        end)
    end)
end

return M
end
