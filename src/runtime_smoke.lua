local ItemDefinitions = require("src.data.definitions.item")
local RuntimeSmokeExtended = require("src.runtime_smoke_extended")
local Viewport = require("src.ui.viewport")

local RuntimeSmoke = {}
local REQUIRED_CONSUMABLES = {
    "consumable_bandage",
    "consumable_health_potion",
    "consumable_energy_potion",
}

local function check(condition, message)
    if not condition then
        error(message, 2)
    end
end

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end

    local result = {}
    seen[value] = result
    for key, child in pairs(value) do
        result[copy(key, seen)] = copy(child, seen)
    end
    return result
end

local function canonical(value, seen)
    local valueType = type(value)
    if valueType ~= "table" then
        if valueType == "string" then return string.format("%q", value) end
        return tostring(value)
    end

    seen = seen or {}
    if seen[value] then return "<cycle>" end
    seen[value] = true
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = canonical(key, seen) .. "=" .. canonical(value[key], seen)
    end
    seen[value] = nil
    return "{" .. table.concat(parts, ",") .. "}"
end

local function entitySignatures(world, componentNames, excludedComponent)
    local signatures = {}
    for _, result in ipairs(world:query(componentNames)) do
        if not result.components.Player then
            local components = copy(world.entities[result.id] or result.components)
            components.ShouldDespawn = nil
            components.PositionTween = nil
            if excludedComponent then components[excludedComponent] = nil end
            signatures[#signatures + 1] = canonical(components)
        end
    end
    table.sort(signatures)
    return signatures
end

local function stashedEntitySignatures(entities, componentNames)
    local signatures = {}
    for _, source in ipairs(entities or {}) do
        local matches = true
        for _, componentName in ipairs(componentNames) do
            if not source[componentName] then matches = false; break end
        end
        if matches then
            local components = copy(source)
            components.ShouldDespawn = nil
            components.PositionTween = nil
            signatures[#signatures + 1] = canonical(components)
        end
    end
    table.sort(signatures)
    return signatures
end

local function signaturesEqual(actual, expected)
    if #actual ~= #expected then
        return false, string.format("expected %d entities, found %d", #expected, #actual)
    end
    for index = 1, #expected do
        if actual[index] ~= expected[index] then
            return false, string.format("signature %d differs: expected=%s actual=%s",
                index, expected[index], actual[index])
        end
    end
    return true, "all entity signatures match"
end

local function actorStateDifferences(stashedEntities, world)
    local function actorMap(entities)
        local actors = {}
        for _, components in ipairs(entities) do
            if components.Actor and components.Position then
                local pos = components.Position
                local weaponId = components.Weapon and components.Weapon.weaponId or "unknown"
                actors[weaponId .. "@" .. tostring(pos.x) .. "," .. tostring(pos.y)] = components
            end
        end
        return actors
    end

    local expected = actorMap(stashedEntities)
    local actualEntities = {}
    for _, result in ipairs(world:query({"Actor", "Position"})) do
        actualEntities[#actualEntities + 1] = world.entities[result.id] or result.components
    end
    local actual = actorMap(actualEntities)
    local keys = {}
    for key in pairs(expected) do keys[key] = true end
    for key in pairs(actual) do keys[key] = true end

    local differences = {}
    for key in pairs(keys) do
        local before, after = expected[key], actual[key]
        if not before then
            differences[#differences + 1] = key .. ": unexpected restored actor"
        elseif not after then
            differences[#differences + 1] = key .. ": actor missing after restore"
        else
            local names = {}
            for name in pairs(before) do names[name] = true end
            for name in pairs(after) do names[name] = true end
            for name in pairs(names) do
                if canonical(before[name]) ~= canonical(after[name]) then
                    differences[#differences + 1] = key .. "." .. name ..
                        " expected=" .. canonical(before[name]) ..
                        " actual=" .. canonical(after[name])
                end
            end
        end
    end
    table.sort(differences)
    if #differences == 0 then return "no component-level difference found" end
    return table.concat(differences, "; ")
end
local function findVisibleFixtureTiles(game, playerPosition, mapData)
    local mapRenderer = game:getSystem("MapRenderer")
    local occupied = {}
    for _, result in ipairs(game.world:query({"Position"})) do
        local pos = result.components.Position
        if pos and (result.components.Player or result.components.Actor or result.components.Solid) then
            occupied[pos.x .. "," .. pos.y] = true
        end
    end

    local candidates = {}
    for radius = 1, 3 do
        for y = math.max(1, playerPosition.y - radius), math.min(#mapData, playerPosition.y + radius) do
            for x = math.max(1, playerPosition.x - radius), math.min(#mapData[y], playerPosition.x + radius) do
                local distance = math.max(math.abs(x - playerPosition.x), math.abs(y - playerPosition.y))
                local tile = mapData[y]:sub(x, x)
                local key = x .. "," .. y
                if distance == radius and (tile == "." or tile == ",") and
                   not mapRenderer:isSolid(x, y) and not occupied[key] then
                    candidates[#candidates + 1] = {x = x, y = y}
                end
            end
        end
        if #candidates >= #REQUIRED_CONSUMABLES then break end
    end

    check(#candidates > 0, "smoke fixture could not find a visible floor tile")
    while #candidates < #REQUIRED_CONSUMABLES do
        candidates[#candidates + 1] = copy(candidates[1])
    end
    return candidates
end

local function findHiddenFixtureTile(game, playerPosition, mapData)
    local mapRenderer = game:getSystem("MapRenderer")
    local fogOfWar = game:getSystem("FogOfWar")
    for y, row in ipairs(mapData) do
        for x = 1, #row do
            local tile = row:sub(x, x)
            if (tile == "." or tile == ",") and not mapRenderer:isSolid(x, y) and
               math.max(math.abs(x - playerPosition.x), math.abs(y - playerPosition.y)) > fogOfWar.viewRange then
                return {x = x, y = y}
            end
        end
    end
    error("smoke fixture could not find a hidden floor tile")
end

local function visibleItemCount(game)
    local fogOfWar = game:getSystem("FogOfWar")
    local count = 0
    for _, result in ipairs(game.world:query({"Position", "InventoryItem"})) do
        local pos = result.components.Position
        if pos and fogOfWar:isVisible(pos.x, pos.y) then count = count + 1 end
    end
    return count
end

local function checkDrawCount(game)
    local renderer = game:getSystem("RenderSystem")
    local expected = visibleItemCount(game)
    check(renderer and renderer.lastGroundItemDrawCount == expected,
        string.format("ground-item draw count mismatch (expected %d, drew %s)", expected,
            tostring(renderer and renderer.lastGroundItemDrawCount)))
end

local function checkExploredPreserved(expected, actual, playerPosition, viewRange)
    for y, row in ipairs(expected) do
        for x, explored in ipairs(row) do
            local isExplored = actual[y] and actual[y][x] or false
            if explored then
                check(isExplored, "forest explored tile was lost at " .. x .. "," .. y)
            elseif isExplored then
                local distance = math.max(math.abs(x - playerPosition.x), math.abs(y - playerPosition.y))
                check(distance <= viewRange,
                    "unexpected forest explored tile outside the player's return vision at " .. x .. "," .. y)
            end
        end
    end
end

function RuntimeSmoke.start(game)
    local playerId = game:getPlayerId()
    local playerPosition = playerId and game.world:getComponent(playerId, "Position")
    local mapRenderer = game:getSystem("MapRenderer")
    local fogOfWar = game:getSystem("FogOfWar")
    check(playerId and playerPosition and mapRenderer and fogOfWar, "game systems did not initialize")
    check(game.initialItemSpawnCount and game.initialItemSpawnCount > 0,
        "forest generator returned no item spawns")

    for _, itemId in ipairs(REQUIRED_CONSUMABLES) do
        check(ItemDefinitions.builtin[itemId], "missing item definition: " .. itemId)
        local inPool = false
        for _, candidate in ipairs(game.forestItemTypes or {}) do
            if candidate == itemId then inPool = true; break end
        end
        check(inPool, "forest spawn pool is missing " .. itemId)
    end

    local smoke = {
        phase = "initial_draw",
        expectedPlayerId = playerId,
        spawnPosition = copy(playerPosition),
    }

    -- Preserve a far-away explored bit through entry and exit.
    if fogOfWar.explored[1] and fogOfWar.explored[1][1] ~= nil then
        fogOfWar.explored[1][1] = true
    end

    local visibleTiles = findVisibleFixtureTiles(game, playerPosition, mapRenderer.savedMapData)
    local hiddenTile = findHiddenFixtureTile(game, playerPosition, mapRenderer.savedMapData)
    local fixtureSpawns = {}
    for index, itemId in ipairs(REQUIRED_CONSUMABLES) do
        fixtureSpawns[#fixtureSpawns + 1] = {
            x = visibleTiles[index].x,
            y = visibleTiles[index].y,
            itemId = itemId,
        }
    end
    fixtureSpawns[#fixtureSpawns + 1] = {
        x = hiddenTile.x,
        y = hiddenTile.y,
        itemId = REQUIRED_CONSUMABLES[1],
    }
    check(type(game.spawnGroundItems) == "function",
        "smoke cannot seed its real ground-loot fixture")
    local addedItems = game:spawnGroundItems(fixtureSpawns)
    check(addedItems == #fixtureSpawns, "smoke ground-loot fixtures were not all spawned")

    smoke.hiddenTile = hiddenTile
    smoke.visibleTiles = visibleTiles
    RuntimeSmokeExtended.configure(game, smoke)
    game.runtimeSmoke = smoke
end

local function completeInitialDraw(game, smoke)
    RuntimeSmokeExtended.requestCapture(smoke, "hud_calm")
    local fogOfWar = game:getSystem("FogOfWar")
    check(not fogOfWar:isVisible(smoke.hiddenTile.x, smoke.hiddenTile.y),
        "hidden fixture tile unexpectedly became visible")
    for _, tile in ipairs(smoke.visibleTiles) do
        check(fogOfWar:isVisible(tile.x, tile.y), "visible pickup fixture was hidden")
    end
    local mapRenderer = game:getSystem("MapRenderer")
    local entrance = mapRenderer.entrancePos
    check(entrance, "forest church entrance was not generated")
    game.world:setComponent(smoke.expectedPlayerId, "Position", copy(entrance))
    game:_resetPositionTween(smoke.expectedPlayerId, entrance)
    smoke.phase = "entry_queued"
end

function RuntimeSmoke.afterDraw(game)
    local smoke = game.runtimeSmoke
    if not smoke then return end

    local ok, message = pcall(function()
        if smoke.phase == "initial_draw" then
            RuntimeSmokeExtended.assertPresentedViewport(game, "initial presented smoke frame")
            completeInitialDraw(game, smoke)
        elseif smoke.phase == "post_aim_click" then
            local input = game.inputSystem
            local rendered = input and input.renderedCamera
            local tween = game.world:getComponent(smoke.expectedPlayerId, "PositionTween")
            local logical = game.world:getComponent(smoke.expectedPlayerId, "Position")
            check(tween and tween.active and rendered and logical,
                "smoke did not present the re-armed live player tween")
            local cameraX, cameraY = Viewport.cameraPosition(logical, tween)
            check(rendered.x == cameraX and rendered.y == cameraY,
                "smoke presented camera differs from the shared viewport camera transform")
            check(math.abs(cameraX - logical.x) > 0.000001 and cameraY == logical.y and
                tween.visualX ~= logical.x and tween.visualY == logical.y,
                "horizontal tween frame lost its real shared-camera delta")
            smoke.aimClickPresentedFrame = {
                tweenActive = tween.active == true,
                cameraX = rendered.x,
                cameraY = rendered.y,
                expectedCameraX = cameraX,
                expectedCameraY = cameraY,
                scale = rendered.scale,
                width = rendered.screenWidth,
                height = rendered.screenHeight,
                tweenX = tween.visualX,
                tweenY = tween.visualY,
                logicalX = logical.x,
                logicalY = logical.y,
            }
            if smoke.captureDir then
                local hovered = game.hoveredEntity
                local hoveredId = type(hovered) == "table" and hovered.id or hovered
                check(hoveredId == smoke.targetId,
                    "aim-in-motion frame did not preview the actual Orc target")
                RuntimeSmokeExtended.requestCapture(smoke, "aim_in_motion")
            end
        elseif smoke.phase == "return_draw" then
            checkDrawCount(game)
            smoke.phase = "post_setup"
        end
        RuntimeSmokeExtended.finishHoverFrame(game, smoke)
        RuntimeSmokeExtended.afterDraw(game, smoke)
    end)

    if not ok then game:failRuntimeSmoke(message) end
end

function RuntimeSmoke.afterUpdate(game)
    local smoke = game.runtimeSmoke
    if not smoke then return end

    local ok, message = pcall(function()
        local playerId = game:getPlayerId()
        if smoke.phase == "entry_queued" then
            check(game.currentMapType == "church", "forest entrance did not load the church")
            local mapRenderer = game:getSystem("MapRenderer")
            check(mapRenderer.isChurchMap, "church map renderer was not loaded")
            check(#game.world:query({"Position", "InventoryItem"}) == 0,
                "forest ground items leaked into the church")
            check(#game.world:query({"Actor", "Position"}) == 0,
                "forest enemies leaked into the church")
            local state = game.forestState
            check(state and #state.entities > 0 and state.explored,
                "forest ECS entities or explored fog were not stashed")
            check(mapRenderer.exitPos, "church exit tile was not detected")

            -- Snapshot the exact state stashed by the real transition.
            smoke.mapData = copy(state.mapData)
            smoke.treeVariantMap = copy(state.treeVariantMap)
            smoke.grassVariantMap = copy(state.grassVariantMap)
            smoke.bushVariantMap = copy(state.bushVariantMap)
            smoke.actors = stashedEntitySignatures(state.entities, {"Actor", "Position"})
            smoke.items = stashedEntitySignatures(state.entities, {"Position", "InventoryItem"})
            smoke.bossIdBeforeChurch = state.bossId
            check(smoke.bossIdBeforeChurch,
                "forest transition did not preserve its boss entity ID")
            smoke.playerStats = canonical(game.world:getComponent(playerId, "Stats"))
            smoke.actorComponents = copy(state.entities)
            smoke.exploredAtEntry = copy(state.explored)

            game.world:setComponent(playerId, "Position", copy(mapRenderer.exitPos))
            game:_resetPositionTween(playerId, mapRenderer.exitPos)
            smoke.phase = "exit_queued"
        elseif smoke.phase == "exit_queued" then
            check(game.currentMapType == "forest", "church exit did not restore the forest")
            local mapRenderer = game:getSystem("MapRenderer")
            local pos = game.world:getComponent(playerId, "Position")
            local entrance = game.churchEntrancePos
            check(pos and math.abs(pos.x - entrance.x) + math.abs(pos.y - entrance.y) == 1,
                "player did not return on an adjacent forest tile")
            check(not mapRenderer:isSolid(pos.x, pos.y), "player returned inside a solid tile")
            check(not (pos.x == entrance.x and pos.y == entrance.y),
                "player returned onto the church entrance trigger")
            local row = game.lastMapData[pos.y]
            check(row and (row:sub(pos.x, pos.x) == "." or row:sub(pos.x, pos.x) == ","),
                "return tile is not passable forest terrain")
            check(canonical(mapRenderer.savedMapData) == canonical(smoke.mapData),
                "forest map data changed during the church round trip")
            check(canonical(mapRenderer.treeVariantMap) == canonical(smoke.treeVariantMap) and
                  canonical(mapRenderer.grassVariantMap) == canonical(smoke.grassVariantMap) and
                  canonical(mapRenderer.bushVariantMap) == canonical(smoke.bushVariantMap),
                "forest visual variant layout changed during the church round trip")
            local actualActors = entitySignatures(game.world, {"Actor", "Position"})
            local sameActors, actorSignatureEvidence = signaturesEqual(actualActors, smoke.actors)
            check(sameActors,
                "forest actor ECS state changed during the church round trip: " ..
                actorStateDifferences(smoke.actorComponents, game.world) ..
                "; " .. actorSignatureEvidence)
            local restoredBossId = game.bossSpawn and game.bossSpawn.entity
            check(smoke.bossIdBeforeChurch and restoredBossId and
                restoredBossId ~= smoke.bossIdBeforeChurch and
                game.bossSpawn.entityId == restoredBossId,
                "church return did not replace both stored boss references with a new entity ID")
            local restoredBoss = game.world:getComponent(restoredBossId, "Actor")
            check(restoredBoss and restoredBoss.isBoss == true and
                game.world:getComponent(restoredBossId, "Position"),
                "stored restored boss ID does not resolve to its live boss actor")
            local actualItems = entitySignatures(game.world, {"Position", "InventoryItem"})
            local sameItems, itemSignatureEvidence = signaturesEqual(actualItems, smoke.items)
            check(sameItems, "forest ground item ECS state changed during the church round trip: " ..
                itemSignatureEvidence)
            check(canonical(game.world:getComponent(playerId, "Stats")) == smoke.playerStats,
                "player stats changed during the church round trip")
            local fogOfWar = game:getSystem("FogOfWar")
            checkExploredPreserved(smoke.exploredAtEntry, fogOfWar.explored, pos, fogOfWar.viewRange)
            check(not game.world:getComponent(playerId, "PositionTween") or
                  not game.world:getComponent(playerId, "PositionTween").active,
                "player retained a stale transition tween")
            local input = game.inputSystem
            check(not game.selectedAbility and not game.inventoryVisible and
                  (not input or (not input.aimMode and not input.pendingAbilityId and not input.autoMoveActive)),
                "transient input state leaked across the transition")

            -- Thorsby round trip through the forest trailhead.
            local villageEntrance = mapRenderer.villageEntrancePos
            check(villageEntrance, "forest village entrance was not generated")
            check(game.villageEntrancePos and game.villageEntrancePos.x == villageEntrance.x
                  and game.villageEntrancePos.y == villageEntrance.y,
                "village entrance state does not match the forest map")
            local villageRow = game.lastMapData[villageEntrance.y]
            check(villageRow and villageRow:sub(villageEntrance.x, villageEntrance.x) == "V",
                "village entrance tile is missing from the forest map")
            local spawnPosition = smoke.spawnPosition
            local spawnDistance = math.abs(villageEntrance.x - spawnPosition.x)
                + math.abs(villageEntrance.y - spawnPosition.y)
            check(spawnDistance >= 3 and spawnDistance <= 10,
                "forest village entrance is not near the player spawn: " .. spawnDistance)
            smoke.forestBeforeVillage = {
                map = canonical(mapRenderer.savedMapData),
                actors = copy(smoke.actors),
                items = copy(smoke.items),
                explored = copy(fogOfWar.explored),
                viewRange = fogOfWar.viewRange,
            }
            game.world:setComponent(playerId, "Position", copy(villageEntrance))
            game:_resetPositionTween(playerId, villageEntrance)
            smoke.phase = "village_entry_queued"
        elseif smoke.phase == "village_entry_queued" then
            check(game.currentMapType == "village", "forest village entrance did not load Thorsby")
            local mapRenderer = game:getSystem("MapRenderer")
            check(mapRenderer.isVillageMap and mapRenderer.exitPos,
                "village map renderer or exit tile was not loaded")
            local fogOfWar = game:getSystem("FogOfWar")
            check(fogOfWar and fogOfWar.viewRange >= mapRenderer.width and
                  fogOfWar:isVisible(1, 1) and fogOfWar:isVisible(mapRenderer.width, mapRenderer.height),
                "Thorsby is not fully revealed on entry")
            local npcs = game.world:query({"Npc", "Position", "Solid"})
            check(#npcs == 10, "Thorsby villagers were not all spawned")
            local firstNpc = npcs[1]
            local firstNpcPos = firstNpc.components.Position
            local movement = game:getSystem("MovementSystem")
            check(firstNpcPos and not mapRenderer:isSolid(firstNpcPos.x, firstNpcPos.y) and
                  movement:checkCollision(playerId, firstNpcPos.x, firstNpcPos.y) == firstNpc.id,
                "a Thorsby villager does not block its tile through Solid")
            check(#game.world:query({"Actor", "Position"}) == 0, "forest enemies leaked into Thorsby")
            check(#game.world:query({"InventoryItem"}) == 0, "forest loot leaked into Thorsby")
            check(game.forestState and #game.forestState.entities > 0,
                "forest state was not stashed in Thorsby")
            -- The frame spent standing on the trailhead legitimately explored
            -- its 15x15 view; that is the baseline the return must preserve.
            smoke.villageEntryExplored = copy(game.forestState.explored)
            local pos = game.world:getComponent(playerId, "Position")
            check(pos.x == mapRenderer.exitPos.x and pos.y == mapRenderer.exitPos.y - 1,
                "player did not enter Thorsby above the trailhead exit")
            check(not mapRenderer:isSolid(pos.x, pos.y), "Thorsby spawn is inside a solid tile")
            check(#mapRenderer.villageScenery >= 30 and #mapRenderer.villageGlows == 1,
                "Thorsby props or campfire glow were not loaded")
            local fire = mapRenderer.villageGlows[1]
            check(mapRenderer:isSolid(fire.x, fire.y), "the Thorsby campfire is not solid")
            RuntimeSmokeExtended.requestCapture(smoke, "thorsby_entrance")
            smoke.phase = "village_entrance_draw"
        elseif smoke.phase == "village_entrance_draw" then
            -- Step to the clear ground in front of the big tent for the camp vista.
            local mapRenderer = game:getSystem("MapRenderer")
            local campPos = {x = 27, y = 20}
            check(not mapRenderer:isSolid(campPos.x, campPos.y), "Thorsby camp viewpoint is solid")
            game.world:setComponent(playerId, "Position", campPos)
            game:_resetPositionTween(playerId, campPos)
            smoke.phase = "village_camp_draw"
        elseif smoke.phase == "village_camp_draw" then
            -- Let one frame present the camp before the capture so the real
            -- camera and hover state are settled (not the entrance frame).
            local inputSystem = game.inputSystem
            local rendered = inputSystem and inputSystem.renderedCamera
            check(rendered and rendered.x == 27 and rendered.y == 20,
                "Thorsby camp camera did not follow the player")
            RuntimeSmokeExtended.requestCapture(smoke, "thorsby_camp")
            smoke.phase = "village_camp_capture"
        elseif smoke.phase == "village_camp_capture" then
            local mapRenderer = game:getSystem("MapRenderer")
            game.world:setComponent(playerId, "Position", copy(mapRenderer.exitPos))
            game:_resetPositionTween(playerId, mapRenderer.exitPos)
            smoke.phase = "village_exit_queued"
        elseif smoke.phase == "village_exit_queued" then
            check(game.currentMapType == "forest", "village exit did not restore the forest")
            local mapRenderer = game:getSystem("MapRenderer")
            local fogOfWar = game:getSystem("FogOfWar")
            check(not mapRenderer.isVillageMap and mapRenderer.entrancePos and
                  mapRenderer.villageEntrancePos,
                "forest passages were not restored after leaving Thorsby")
            local pos = game.world:getComponent(playerId, "Position")
            local entrance = game.villageEntrancePos
            check(pos and math.abs(pos.x - entrance.x) + math.abs(pos.y - entrance.y) == 1,
                "player did not return beside the Thorsby trailhead")
            check(not mapRenderer:isSolid(pos.x, pos.y), "player returned inside a solid tile")
            check(not (pos.x == entrance.x and pos.y == entrance.y),
                "player returned onto the Thorsby trailhead trigger")
            check(#game.world:query({"Npc"}) == 0, "Thorsby villagers leaked into the forest")
            check(canonical(mapRenderer.savedMapData) == smoke.forestBeforeVillage.map,
                "forest map data changed during the Thorsby round trip")
            local actualActors = entitySignatures(game.world, {"Actor", "Position"})
            local sameActors, actorEvidence = signaturesEqual(actualActors, smoke.forestBeforeVillage.actors)
            check(sameActors, "forest actor ECS state changed during the Thorsby round trip: " ..
                actorEvidence)
            local actualItems = entitySignatures(game.world, {"Position", "InventoryItem"})
            local sameItems, itemEvidence = signaturesEqual(actualItems, smoke.forestBeforeVillage.items)
            check(sameItems, "forest ground item ECS state changed during the Thorsby round trip: " ..
                itemEvidence)
            check(game.bossSpawn and game.bossSpawn.entity and
                  game.world:getComponent(game.bossSpawn.entity, "Actor") and
                  game.bossSpawn.entityId == game.bossSpawn.entity,
                "Thorsby return did not restore the live boss references")
            check(fogOfWar and fogOfWar.viewRange == smoke.forestBeforeVillage.viewRange,
                "forest fog view range was not restored after Thorsby")
            checkExploredPreserved(smoke.villageEntryExplored, fogOfWar.explored,
                pos, fogOfWar.viewRange)
            smoke.phase = "return_draw"
        elseif smoke.phase == "done" then
            local input = game.inputSystem
            check(game.gameState == "playing"
                and not game.inventoryVisible
                and not (game.characterModal and game.characterModal:isOpen())
                and (not input or (not input.aimMode and not input.pendingAbilityId)),
                "smoke Escape exit must be outside gameplay overlays and aiming")
            print("Runtime smoke passed")
            smoke.phase = "escape_exit_requested"
            love.keypressed("escape", "escape", false)
        elseif smoke.phase == "escape_exit_requested" then
            error("Escape callback returned to update without exiting")
        elseif smoke.phase:sub(1, 5) == "post_" then
            RuntimeSmokeExtended.afterUpdate(game, smoke)
        end
    end)

    if not ok then game:failRuntimeSmoke(message) end
end

return RuntimeSmoke
