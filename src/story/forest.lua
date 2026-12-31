-- Rothenforst forest content: generation constraints and the authored wolf encounter.
local MapGenerator = require("src.utils.map_generator")
local BossPlacement = require("src.core.boss_placement")
local ForestPassage = require("src.core.forest_passage")
local Coordinates = require("src.core.coordinates")
local Clone = require("src.core.definition_copy")

local Forest = {}
local BOSS_PROTOTYPE = "mad_blue_wolf"
local GENERATION_ATTEMPTS = 5
local ITEM_TYPES = {
    "weapon_shortsword",
    "weapon_battle_axe",
    "equipment_leather_armor",
    "equipment_iron_helmet",
    "consumable_bandage",
    "consumable_health_potion",
    "consumable_energy_potion",
}

local function snarePosition(mapData, spawnX, spawnY, entrance, boss, occupied)
    local reserved = {[boss.x .. "," .. boss.y] = true}
    for _, spawn in ipairs(occupied) do reserved[spawn.x .. "," .. spawn.y] = true end
    local function open(x, y)
        return mapData[y] and x >= 1 and mapData[y]:sub(x, x) == "." and not reserved[x .. "," .. y]
    end
    local function hasBypass(x, y)
        for _, dx in ipairs({-1, 1}) do
            for _, dy in ipairs({-1, 1}) do
                if open(x + dx, y) and open(x, y + dy) and open(x + dx, y + dy) then return true end
            end
        end
        return false
    end
    for radius = 3, 8 do
        for y = spawnY - radius, spawnY + radius do
            for x = spawnX - radius, spawnX + radius do
                if Coordinates.chebyshevDistance(spawnX, spawnY, x, y) == radius
                    and Coordinates.chebyshevDistance(entrance.x, entrance.y, x, y) > 2
                    and open(x, y) and hasBypass(x, y)
                    and Coordinates.hasLineOfSight(spawnX, spawnY, x, y, function(px, py)
                        local row = mapData[py]
                        return not row or px < 1 or px > #row or row:sub(px, px):find("[#%^+]") ~= nil
                    end) then
                    return {x = x, y = y}
                end
            end
        end
    end
end

function Forest.generateCandidate(smokeMode, mapGenerator)
    mapGenerator = mapGenerator or MapGenerator
    local lastReason = "unknown generation failure"
    local basePoissonSeed = smokeMode and 1337 or math.random(1, 2147000000)
    for attempt = 1, GENERATION_ATTEMPTS do
        local mapData, enemySpawns, itemSpawns = mapGenerator.generateMap("forest", 60, 60, {
            treeMinDist = 2.24,
            densityThreshold = 0.5,
            fbmOctaves = 6,
            fbmPersistence = 0.5,
            fbmScale = 4.0,
            poissonMaxAttempts = 5,
            itemTypes = ITEM_TYPES,
            poissonSeed = basePoissonSeed + attempt - 1,
        })

        local entrance = ForestPassage.placeEntrance(mapData, enemySpawns)
        if not entrance then
            lastReason = "generated forest has no safe church entrance"
        else
            local bestX, bestY, bestDistance = nil, nil, math.huge
            for y = 1, 60 do
                for x = 1, 60 do
                    if mapData[y]:sub(x, x) == "." then
                        local distance = math.abs(x - 30) + math.abs(y - 30)
                        if distance < bestDistance then
                            bestDistance, bestX, bestY = distance, x, y
                        end
                    end
                end
            end
            local villageEntrance = bestX and ForestPassage.placeVillageEntrance(
                mapData, enemySpawns, entrance, {x = bestX, y = bestY}) or nil
            if not bestX then
                lastReason = "generated forest has no passable player spawn tile"
            elseif not villageEntrance then
                lastReason = "generated forest has no safe Thorsby entrance"
            else
                local occupiedPositions = {}
                for _, spawn in ipairs(enemySpawns or {}) do
                    occupiedPositions[#occupiedPositions + 1] = {x = spawn.x, y = spawn.y}
                end
                for _, spawn in ipairs(itemSpawns or {}) do
                    occupiedPositions[#occupiedPositions + 1] = {x = spawn.x, y = spawn.y}
                end
                local bossSpawn, bossReason = BossPlacement.select(
                    mapData, {x = bestX, y = bestY}, {occupiedPositions = occupiedPositions})
                if not bossSpawn then
                    bossSpawn, bossReason = BossPlacement.select(
                        mapData, {x = bestX, y = bestY}, {occupiedPositions = enemySpawns or {}})
                end
                if bossSpawn then
                    bossSpawn.type = BOSS_PROTOTYPE
                    return {
                        mapData = mapData,
                        enemySpawns = enemySpawns,
                        itemSpawns = itemSpawns,
                        entrance = entrance,
                        villageEntrance = villageEntrance,
                        playerX = bestX,
                        playerY = bestY,
                        bossSpawn = bossSpawn,
                        snare = snarePosition(
                            mapData, bestX, bestY, entrance, bossSpawn, occupiedPositions),
                    }
                end
                lastReason = "generated forest cannot place a reachable boss: " .. tostring(bossReason)
            end
        end
    end
    return nil, string.format(
        "Unable to generate a valid forest after %d attempts: %s", GENERATION_ATTEMPTS, lastReason)
end

function Forest.buildScene(smokeMode, mapGenerator)
    local candidate, reason = Forest.generateCandidate(smokeMode, mapGenerator)
    if not candidate then return nil, reason end
    return {
        mapData = candidate.mapData,
        spawn = {x = candidate.playerX, y = candidate.playerY},
        objects = {},
        enemies = candidate.enemySpawns or {},
        items = candidate.itemSpawns or {},
        entrance = candidate.entrance,
        villageEntrance = candidate.villageEntrance,
        bossSpawn = Clone.clone(candidate.bossSpawn),
    }, candidate
end

function Forest.isWolfActor(actor)
    return type(actor) == "table" and actor.prototypeId == BOSS_PROTOTYPE
end

function Forest.attach(game)
    if not game.story or not game.events then return end
    game.events:on("EntityDied", function(data)
        if type(data) ~= "table" or not data.entity then return end
        local actor = data.actor or game.world:getComponent(data.entity, "Actor")
        if not data.actor then data.actor = actor end
        if actor and actor.isBoss == true and Forest.isWolfActor(actor) then
            game.story.wolfDefeated = true
        end
    end, 4000)
end

return Forest
