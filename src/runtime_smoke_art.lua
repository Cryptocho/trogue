-- Bounded, smoke-only visual fixture. It uses live ECS prototypes, RuleEngine,
-- the regular world/HUD draw path, and RuntimeSmokeExtended's screenshot queue.
local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Layout = require("src.ui.layout_2k")
local Names = require("src.ui.names")
local RuntimeSmokeArt = {}

local MAP_CENTER = 30
local OFFSCREEN_DISTANCE = 15
local STATUS_DURATION = 90
local NEIGHBORS = {
    {dx = 1, dy = 0}, {dx = -1, dy = 0}, {dx = 0, dy = 1}, {dx = 0, dy = -1},
    {dx = 1, dy = 1}, {dx = 1, dy = -1}, {dx = -1, dy = 1}, {dx = -1, dy = -1},
}

local function check(condition, message)
    if not condition then error(message, 2) end
end

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do result[copy(key, seen)] = copy(child, seen) end
    return result
end

local function positionKey(position)
    return tostring(position.x) .. "," .. tostring(position.y)
end

local function mapData(game)
    local map = game:getSystem("MapRenderer")
    check(map and map.savedMapData and map.width > 0 and map.height > 0,
        "art fixture requires the live forest map")
    check(game.currentMapType == "forest", "art fixture must run on the forest map")
    return map, map.savedMapData
end

local function validFloor(map, rows, x, y)
    local row = rows[y]
    if not row or x < 1 or x > #row then return false end
    local tile = row:sub(x, x)
    return (tile == "." or tile == ",") and not map:isSolid(x, y)
end

local function captureComponent(world, entityId, name)
    local component = world:getComponent(entityId, name)
    return component and copy(component) or nil
end

local function restoreComponent(world, entityId, name, value)
    if value ~= nil then
        world:setComponent(entityId, name, copy(value))
    else
        world:removeComponent(entityId, name)
    end
end

local function saveOriginalState(game)
    local world = game.world
    local state = {
        entities = {},
        spawned = {},
        visibleBoss = copy(game.visibleBoss),
        bossSighted = game.bossSighted,
        selectedAbility = game.selectedAbility,
    }
    local feedback = game.combatFeedback or game.feedback
    if feedback then
        state.feedback = {
            log = copy(feedback.log),
            labels = copy(feedback.labels),
            pendingTicks = copy(feedback.pendingTicks),
            handledDeaths = copy(feedback.handledDeaths),
            bossSighted = feedback.bossSighted,
            bossHintLogged = feedback.bossHintLogged,
        }
    end
    for _, result in ipairs(world:query({"Position"})) do
        if result.components.Actor or result.components.Player then
            local id = result.id
            state.entities[id] = {
                Position = captureComponent(world, id, "Position"),
                PositionTween = captureComponent(world, id, "PositionTween"),
                AIState = captureComponent(world, id, "AIState"),
                Stats = captureComponent(world, id, "Stats"),
                Buffs = captureComponent(world, id, "Buffs"),
            }
        end
    end
    local playerId = game:getPlayerId()
    check(playerId, "art fixture could not find the live player")
    state.playerId = playerId
    state.player = {
        Player = captureComponent(world, playerId, "Player"),
        Ability = captureComponent(world, playerId, "Ability"),
        Stats = captureComponent(world, playerId, "Stats"),
        Buffs = captureComponent(world, playerId, "Buffs"),
    }
    return state
end

local function actorIds(game)
    local result = {}
    for _, actor in ipairs(game.world:query({"Actor", "Position"})) do
        result[#result + 1] = actor.id
    end
    return result
end

local function findActor(game, predicate)
    for _, result in ipairs(game.world:query({"Actor", "Position"})) do
        if predicate(result.components.Actor, result.components) then return result.id end
    end
    return nil
end

local function findPrototypeActor(game, prototypeId)
    return findActor(game, function(actor)
        return actor and actor.prototypeId == prototypeId
    end)
end

local function freezeActorAI(game)
    for _, id in ipairs(actorIds(game)) do
        game.world:removeComponent(id, "AIState")
    end
end

local function spawnPrototype(game, state, prototypeId, position)
    check(game.prototypes and type(game.prototypes.spawn) == "function" and
        game.prototypes:has(prototypeId),
        "art fixture prototype is unavailable: " .. prototypeId)
    local id = game.prototypes:spawn(prototypeId, {Position = copy(position)})
    check(id, "art fixture could not spawn prototype: " .. prototypeId)
    state.spawned[id] = true
    return id
end

local function setPosition(game, entityId, position)
    game.world:setComponent(entityId, "Position", copy(position))
    if type(game._resetPositionTween) == "function" then
        game:_resetPositionTween(entityId, position)
    else
        local tween = game.world:getComponent(entityId, "PositionTween")
        if tween then
            tween.active = false
            tween.visualX, tween.visualY = position.x, position.y
            tween.startX, tween.startY = position.x, position.y
            tween.targetX, tween.targetY = position.x, position.y
        end
    end
end

local function findGrassScene(game)
    local map, rows = mapData(game)
    local best, bestScore
    for y, row in ipairs(rows) do
        for x = 1, #row do
            if row:sub(x, x) == "," then
                local human = {x = x, y = y}
                for _, playerOffset in ipairs(NEIGHBORS) do
                    local player = {x = x + playerOffset.dx, y = y + playerOffset.dy}
                    if validFloor(map, rows, player.x, player.y) then
                        for _, ratOffset in ipairs(NEIGHBORS) do
                            local rat = {x = player.x + ratOffset.dx, y = player.y + ratOffset.dy}
                            if (rat.x ~= human.x or rat.y ~= human.y) and
                                validFloor(map, rows, rat.x, rat.y) then
                                local score = math.abs(player.x - MAP_CENTER) +
                                    math.abs(player.y - MAP_CENTER) +
                                    math.abs(human.x - MAP_CENTER) +
                                    math.abs(human.y - MAP_CENTER)
                                if not bestScore or score < bestScore then
                                    bestScore = score
                                    best = {player = player, rat = rat, human = human}
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    check(best, "art fixture could not find a grass tile beside a visible actor cluster")
    return best
end

local function findFoliageScene(game)
    local map, rows = mapData(game)
    local best, bestScore
    local variants = map.treeVariants or {}
    check(#variants > 0, "forest foliage variants are unavailable")
    for y = 1, map.height do
        for x = 1, map.width do
            if map.tiles[y] and map.tiles[y][x] == 8 then
                local variantId = map.treeVariantMap[y] and map.treeVariantMap[y][x] or 1
                local variant = variants[variantId] or variants[1]
                if variant and variant.regionW >= 60 then
                    for _, side in ipairs({-1, 1}) do
                        local human = {x = x + side, y = y}
                        if validFloor(map, rows, human.x, human.y) then
                            for _, playerOffset in ipairs(NEIGHBORS) do
                                local player = {x = human.x + playerOffset.dx,
                                    y = human.y + playerOffset.dy}
                                if (player.x ~= human.x or player.y ~= human.y) and
                                    validFloor(map, rows, player.x, player.y) then
                                    local score = math.abs(player.x - MAP_CENTER) +
                                        math.abs(player.y - MAP_CENTER)
                                    if not bestScore or score < bestScore then
                                        bestScore = score
                                        best = {player = player, human = human,
                                            tree = {x = x, y = y}, variant = variantId}
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    check(best, "art fixture could not find a walkable tile beside a broad forest tree")
    return best
end

local function findNearbyFloor(game, center, reserved, minDistance, maxDistance)
    local map, rows = mapData(game)
    for radius = minDistance, maxDistance do
        for y = math.max(1, center.y - radius), math.min(map.height, center.y + radius) do
            for x = math.max(1, center.x - radius), math.min(map.width, center.x + radius) do
                if math.max(math.abs(x - center.x), math.abs(y - center.y)) == radius and
                    validFloor(map, rows, x, y) and
                    not reserved[positionKey({x = x, y = y})] then
                    return {x = x, y = y}
                end
            end
        end
    end
    error("art fixture could not find an open adjacent actor tile")
end
local function liveViewport(game)
    check(love.graphics and type(love.graphics.getDimensions) == "function",
        "art fixture cannot query the real drawable size")
    local width, height = love.graphics.getDimensions()
    local scale = game.lastWorldScale
    check(type(scale) == "number" and scale > 0 and
        game.lastWorldWidth == width and game.lastWorldHeight == height,
        "art fixture viewport does not match the latest presented world frame")
    return {width = width, height = height, scale = scale}
end

local function tileBounds(viewport, cameraCenter, position)
    local x, y = Coordinates.tileToScreen(position.x, position.y,
        cameraCenter.x, cameraCenter.y, viewport.width, viewport.height, viewport.scale)
    return {
        left = x * viewport.scale,
        top = y * viewport.scale,
        right = (x + Config.TILE_SIZE) * viewport.scale,
        bottom = (y + Config.TILE_SIZE) * viewport.scale,
    }
end

local function spriteBounds(viewport, cameraCenter, position, renderable)
    local x, y = Coordinates.tileToScreen(position.x, position.y,
        cameraCenter.x, cameraCenter.y, viewport.width, viewport.height, viewport.scale)
    local width = renderable.drawWidth or Config.TILE_SIZE
    local height = renderable.drawHeight or Config.TILE_SIZE
    local left = x + Config.TILE_SIZE / 2 - width / 2
    local top = y + Config.TILE_SIZE - height
    return {
        left = left * viewport.scale,
        top = top * viewport.scale,
        right = (left + width) * viewport.scale,
        bottom = (top + height) * viewport.scale,
    }
end

local function boundsInside(bounds, viewport)
    return bounds.left >= 0 and bounds.top >= 0 and
        bounds.right <= viewport.width and bounds.bottom <= viewport.height
end

local function chooseOrcGround(game, state)
    local map, rows = mapData(game)
    local scene = state.foliageScene
    local prototype = game.prototypes and game.prototypes:get("orc")
    check(scene and scene.tree and prototype and prototype.Actor and
        prototype.Actor.prototypeId == "orc" and prototype.Renderable and
        prototype.Renderable.sprite == "assets/sprites/orc.png",
        "art fixture has no actual Orc prototype for viewport selection")
    local viewport = liveViewport(game)
    local best, bestScore
    for _, side in ipairs({-1, 1}) do
        local candidate = {x = scene.tree.x + side, y = scene.tree.y}
        if validFloor(map, rows, candidate.x, candidate.y) and
            Coordinates.chebyshevDistance(scene.player.x, scene.player.y,
                candidate.x, candidate.y) <= 2 and
            boundsInside(spriteBounds(viewport, scene.player, candidate, prototype.Renderable), viewport) then
            local terrain = rows[candidate.y]:sub(candidate.x, candidate.x)
            local distance = Coordinates.chebyshevDistance(scene.player.x, scene.player.y,
                candidate.x, candidate.y)
            local score = distance * 10 + (terrain == "," and 0 or 1)
            if not bestScore or score < bestScore then
                best, bestScore = candidate, score
            end
        end
    end
    check(best, string.format(
        "art fixture found no unoccupied-tree-side Orc ground inside the actual %dx%d viewport",
        viewport.width, viewport.height))
    return scene.player, best
end

local function assertOrcFrame(game, state)
    local world = game.world
    local orcId = state.orcId
    local actor = world:getComponent(orcId, "Actor")
    local renderable = world:getComponent(orcId, "Renderable")
    local orcPosition = world:getComponent(orcId, "Position")
    local playerPosition = world:getComponent(state.playerId, "Position")
    check(actor and actor.prototypeId == "orc" and renderable and
        renderable.sprite == "assets/sprites/orc.png",
        "art-orc frame is not the actual Orc prototype and sprite")
    check(orcPosition and playerPosition and
        Coordinates.chebyshevDistance(playerPosition.x, playerPosition.y,
            orcPosition.x, orcPosition.y) <= 2,
        "art-orc actor is not on unoccupied near-player ground")

    local map, rows = mapData(game)
    check(validFloor(map, rows, orcPosition.x, orcPosition.y),
        "art-orc actor is not standing on actual open forest ground")
    for _, result in ipairs(world:query({"Position"})) do
        local position = result.components.Position
        if result.id ~= orcId and position and
            (result.components.Actor or result.components.Player or result.components.Solid) then
            check(position.x ~= orcPosition.x or position.y ~= orcPosition.y,
                "art-orc ground is occupied by another live entity")
        end
    end

    local fog = game:getSystem("FogOfWar")
    check(fog and fog:isVisible(orcPosition.x, orcPosition.y),
        "art-orc entity is outside current FogOfWar visibility")
    local camera = game.inputSystem and game.inputSystem.renderedCamera
    local viewport = liveViewport(game)
    check(camera and camera.screenWidth == viewport.width and
        camera.screenHeight == viewport.height and camera.scale == viewport.scale and
        camera.x == playerPosition.x and camera.y == playerPosition.y,
        "art-orc assertion lacks the actual player-centered presented camera")
    local bounds = spriteBounds(viewport, camera, orcPosition, renderable)
    check(boundsInside(bounds, viewport),
        string.format("actual Orc sprite bounds leave the %dx%d camera rectangle",
            viewport.width, viewport.height))

    local tree = state.foliageScene.tree
    check(orcPosition.y == tree.y and math.abs(orcPosition.x - tree.x) == 1 and
        map.tiles[tree.y] and map.tiles[tree.y][tree.x] == 8 and
        fog:isVisible(tree.x, tree.y) and
        boundsInside(tileBounds(viewport, camera, tree), viewport),
        "actual broad forest tree is not visible beside the Orc")
    print(string.format(
        "Runtime smoke art-orc verified: prototype=orc sprite=%s tile=%d,%d tree=%d,%d viewport=%dx%d scale=%d",
        renderable.sprite, orcPosition.x, orcPosition.y, tree.x, tree.y,
        viewport.width, viewport.height, viewport.scale))
end



local function placeScene(game, state, playerPosition, keepPositions, keepActorIds)
    local map, rows = mapData(game)
    local reserved = {[positionKey(playerPosition)] = true}
    for _, position in pairs(keepPositions) do reserved[positionKey(position)] = true end

    for _, id in ipairs(actorIds(game)) do
        if id ~= state.playerId and not keepActorIds[id] then
            local offscreen
            for y = 1, map.height do
                for x = 1, map.width do
                    local candidate = {x = x, y = y}
                    if math.max(math.abs(x - playerPosition.x), math.abs(y - playerPosition.y)) >= OFFSCREEN_DISTANCE and
                        validFloor(map, rows, x, y) and not reserved[positionKey(candidate)] then
                        offscreen = candidate
                        break
                    end
                end
                if offscreen then break end
            end
            check(offscreen, "art fixture ran out of offscreen actor staging tiles")
            reserved[positionKey(offscreen)] = true
            setPosition(game, id, offscreen)
        end
    end

    setPosition(game, state.playerId, playerPosition)
    for id, position in pairs(keepPositions) do setPosition(game, id, position) end
    game.visibleBoss = nil
end
local function setupOrcScene(game, state)
    local playerPosition, orcPosition = chooseOrcGround(game, state)
    local orcId = findPrototypeActor(game, "orc")
    if not orcId then orcId = spawnPrototype(game, state, "orc", orcPosition) end
    check(orcId ~= state.playerId and orcId ~= state.ratId and
        orcId ~= state.humanId and orcId ~= state.bossId,
        "art fixture requires a distinct live Orc beyond player, Rat, Goblin, and boss")
    state.orcId = orcId

    for name, value in pairs(state.player) do
        restoreComponent(game.world, state.playerId, name, value)
    end
    local feedback = game.combatFeedback or game.feedback
    if feedback and state.feedback then
        for name, value in pairs(state.feedback) do feedback[name] = copy(value) end
    end
    game.selectedAbility = state.selectedAbility
    freezeActorAI(game)
    placeScene(game, state, playerPosition,
        {[orcId] = orcPosition}, {[orcId] = true})
    state.orcPosition = orcPosition
    state.phase = "orc_wait"
end


local function ensureActors(game, state, grass)
    local ratId = findPrototypeActor(game, "rat")
    local goblinId = findPrototypeActor(game, "goblin")
    local bossId = findActor(game, function(actor)
        return actor and actor.isBoss == true
    end)
    if not ratId then ratId = spawnPrototype(game, state, "rat", grass.rat) end
    if not goblinId then goblinId = spawnPrototype(game, state, "goblin", grass.human) end
    if not bossId then bossId = spawnPrototype(game, state, "mad_blue_wolf", grass.rat) end
    check(ratId ~= goblinId and ratId ~= bossId and goblinId ~= bossId,
        "art fixture requires separate live Rat, Goblin, and boss actors")
    return ratId, goblinId, bossId
end

local function setupGrass(game, state)
    local scene = findGrassScene(game)
    local ratId, humanId, bossId = ensureActors(game, state, scene)
    state.ratId, state.humanId, state.bossId = ratId, humanId, bossId
    freezeActorAI(game)
    placeScene(game, state, scene.player,
        {[ratId] = scene.rat, [humanId] = scene.human},
        {[ratId] = true, [humanId] = true})
    state.grassScene = scene
    state.phase = "grass_wait"
    local human = game.world:getComponent(humanId, "Actor")
    print("Runtime smoke art: live player, Rat, and " ..
        tostring(human and human.displayName or "humanoid actor") .. " staged on generated grass")
end

local function setupFoliage(game, state)
    local scene = findFoliageScene(game)
    freezeActorAI(game)
    placeScene(game, state, scene.player,
        {[state.humanId] = scene.human}, {[state.humanId] = true})
    state.foliageScene = scene
    local human = game.world:getComponent(state.humanId, "Actor")
    print("Runtime smoke art: live " ..
        tostring(human and human.displayName or "humanoid actor") ..
        " staged beside forest tree " .. state.foliageScene.tree.x .. "," ..
        state.foliageScene.tree.y)
    state.phase = "foliage_wait"
end

local function setupStatusScene(game, state)
    local playerPosition = state.grassScene.player
    local reserved = {[positionKey(playerPosition)] = true}
    local bossPosition = findNearbyFloor(game, playerPosition, reserved, 2, 3)
    freezeActorAI(game)
    placeScene(game, state, playerPosition,
        {[state.bossId] = bossPosition}, {[state.bossId] = true})
    state.bossPosition = bossPosition
    state.phase = "status_wait"
end

local function assertSceneVisible(game, ids)
    local fog = game:getSystem("FogOfWar")
    check(fog, "art fixture FogOfWar is unavailable")
    for _, id in ipairs(ids) do
        local position = game.world:getComponent(id, "Position")
        local renderable = game.world:getComponent(id, "Renderable")
        local actor = game.world:getComponent(id, "Actor")
        local player = game.world:getComponent(id, "Player")
        check(position and renderable and (actor or player),
            "art fixture entity is not a rendered player or actor")
        check(fog:isVisible(position.x, position.y),
            "art fixture actor is outside current FogOfWar visibility")
        check(renderable.sprite and renderable.sprite ~= "assets/sprites/__runtime_smoke_missing__.png",
            "art fixture must use the actor's existing sprite asset")
    end
end

local function applyStatus(game, sourceId, targetId, effectId, buffId)
    local result = game.ruleEngine:applyEffect(effectId, sourceId, targetId,
        {duration = STATUS_DURATION, cannotMiss = true})
    check(result and result.success == true,
        "RuleEngine did not apply visual status effect " .. effectId)
    local buffs = game.world:getComponent(targetId, "Buffs")
    local active = buffs and buffs.activeBuffs and buffs.activeBuffs[buffId]
    check(active and active.duration > 0 and active.definition,
        "RuleEngine status is missing its live buff definition: " .. buffId)
end

local function setupStatuses(game, state)
    local playerId, bossId = state.playerId, state.bossId
    local player = game.world:getComponent(playerId, "Player")
    local ability = game.world:getComponent(playerId, "Ability")
    check(player and ability and game.progression and game.ruleEngine and game.inputSystem,
        "art fixture lacks live progression, skill, or input APIs")
    check(game.turnSystem and game.turnSystem:isInputAllowed(),
        "art fixture cannot use the real skill outside the player's turn")

    player.skillPoints = math.max(1, player.skillPoints or 0)
    ability.skillPoints = player.skillPoints
    if not ability.abilities.gs_stance then
        local unlocked, reason = game.progression:unlockSkill(playerId, "gs_stance")
        check(unlocked, "art fixture could not unlock the real greatsword stance: " .. tostring(reason))
    end
    check(game.inputSystem:getHotbarAbility(4) == "gs_stance",
        "greatsword stance is not in its real fixed hotbar slot")
    love.keypressed("4", "4", false)

    local playerBuffs = game.world:getComponent(playerId, "Buffs")
    check(playerBuffs and playerBuffs.activeBuffs and playerBuffs.activeBuffs.gs_stance_buff,
        "normal hotbar input did not apply the live greatsword stance")
    applyStatus(game, playerId, playerId, "bleeding", "bleeding")
    applyStatus(game, playerId, playerId, "stunned", "stunned")
    applyStatus(game, playerId, playerId, "confused", "confused")
    applyStatus(game, playerId, bossId, "bleeding", "bleeding")

    for _, buffId in ipairs({"bleeding", "stunned", "confused", "gs_stance_buff"}) do
        local active = playerBuffs.activeBuffs[buffId]
        check(active and active.duration > 0 and active.definition,
            "player HUD status is not backed by a live RuleEngine buff: " .. buffId)
    end
    local bossActor = game.world:getComponent(bossId, "Actor")
    local bossBuffs = game.world:getComponent(bossId, "Buffs")
    check(bossActor and bossActor.isBoss and bossBuffs and
        bossBuffs.activeBuffs and bossBuffs.activeBuffs.bleeding,
        "visible boss does not have the real bleeding debuff")
    print("Runtime smoke art: live HUD statuses (bleeding, stunned, confused, greatsword stance) " ..
        "and bleeding mad_blue_wolf boss")
end

local function restoreState(game, state)
    local world = game.world
    for id in pairs(state.spawned) do
        if world.entities[id] then world:despawn(id, "runtime smoke art fixture complete") end
    end
    world:processDespawns()

    for id, components in pairs(state.entities) do
        if world.entities[id] then
            restoreComponent(world, id, "Position", components.Position)
            restoreComponent(world, id, "PositionTween", components.PositionTween)
            restoreComponent(world, id, "AIState", components.AIState)
            restoreComponent(world, id, "Stats", components.Stats)
            restoreComponent(world, id, "Buffs", components.Buffs)
        end
    end
    for name, value in pairs(state.player) do
        restoreComponent(world, state.playerId, name, value)
    end
    game.visibleBoss = copy(state.visibleBoss)
    game.bossSighted = state.bossSighted
    game.selectedAbility = state.selectedAbility
    local feedback = game.combatFeedback or game.feedback
    if feedback and state.feedback then
        for name, value in pairs(state.feedback) do feedback[name] = copy(value) end
    end
end

function RuntimeSmokeArt.start(game, smoke)
    if not smoke.captureDir then return false end
    check(smoke.captureInFlight ~= true, "art fixture started while another screenshot was pending")
    check(game.gameState == "playing" and game.currentMapType == "forest",
        "art fixture requires the final fresh forest run")
    local state = saveOriginalState(game)
    smoke.artFixture = state
    setupGrass(game, state)
    smoke.phase = "post_art_fixture"
    return true
end
function RuntimeSmokeArt.afterDraw(game, smoke)
    local state = smoke.artFixture
    if not state or state.phase ~= "status_overflow_hover_pending" then return end
    local x, y = love.mouse.getPosition()
    local active = Names.statuses(game.world:getComponent(state.playerId, "Buffs"))
    check(x == Layout.STATUS.x + 276 and y == Layout.STATUS.y + 55 and
        Layout.hitTest(x, y, "hud") == "status" and #active > Layout.STATUS_MAX,
        "real HUD draw did not hover the live status overflow +N entry")
    state.statusOverflowHoverDrawn = true
    print("Runtime smoke status overflow +N hover drawn")
end


function RuntimeSmokeArt.afterUpdate(game, smoke, requestCapture)
    local state = smoke.artFixture
    check(state and type(requestCapture) == "function",
        "art fixture update contract is incomplete")

    if state.phase == "grass_wait" then
        assertSceneVisible(game, {state.playerId, state.ratId, state.humanId})
        requestCapture(smoke, "art-actors-grass")
        state.phase = "grass_capture_pending"
    elseif state.phase == "grass_capture_pending" then
        setupFoliage(game, state)
    elseif state.phase == "foliage_wait" then
        assertSceneVisible(game, {state.playerId, state.humanId})
        check(state.foliageScene.tree and state.foliageScene.variant,
            "human actor is not staged beside an actual forest foliage tile")
        requestCapture(smoke, "art-actors-foliage")
        state.phase = "foliage_capture_pending"
    elseif state.phase == "foliage_capture_pending" then
        setupStatusScene(game, state)
    elseif state.phase == "status_wait" then
        assertSceneVisible(game, {state.playerId, state.bossId})
        local selected = game.visibleBoss
        local visibleId = type(selected) == "table"
            and (selected.entity or selected.id or selected.entityId) or selected
        check(visibleId == state.bossId,
            "normal game update did not select the visible boss for its HUD")
        setupStatuses(game, state)
        requestCapture(smoke, "hud_status")
        state.phase = "status_capture_pending"
    elseif state.phase == "status_capture_pending" then
        local active = Names.statuses(game.world:getComponent(state.playerId, "Buffs"))
        check(#active > Layout.STATUS_MAX,
            "status hover capture needs the live overflow +N entry")
        local x, y = Layout.STATUS.x + 276, Layout.STATUS.y + 55
        local kind = Layout.hitTest(x, y, "hud")
        check(kind == "status", "status overflow hover point misses the live status region")
        check(love.mouse and type(love.mouse.setPosition) == "function" and
            type(love.mouse.getPosition) == "function",
            "LÖVE pointer API unavailable for the real status overflow hover")
        love.mouse.setPosition(x, y)
        local actualX, actualY = love.mouse.getPosition()
        check(actualX == x and actualY == y, "pointer did not reach the status overflow hover")
        requestCapture(smoke, "hud_status_overflow_hover")
        state.phase = "status_overflow_hover_pending"
    elseif state.phase == "status_overflow_hover_pending" then
        check(state.statusOverflowHoverDrawn == true,
            "status overflow hover capture was not verified after a real HUD draw")
        love.mouse.setPosition(Layout.PLAYER_TILE.x + Layout.PLAYER_TILE.w / 2,
            Layout.PLAYER_TILE.y + Layout.PLAYER_TILE.h / 2)
        setupOrcScene(game, state)
    elseif state.phase == "orc_wait" then
        assertOrcFrame(game, state)
        requestCapture(smoke, "art-orc")
        state.phase = "orc_capture_pending"
    elseif state.phase == "orc_capture_pending" then
        restoreState(game, state)
        smoke.artFixture = nil
        smoke.phase = "post_action_e2e_prepare"
    else
        error("unknown runtime smoke art fixture phase: " .. tostring(state.phase))
    end
end

return RuntimeSmokeArt
