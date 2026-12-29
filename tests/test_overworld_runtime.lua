local Terrain = require("src.core.terrain")
local Config = require("src.config")
local OverworldWalking = require("src.runtime.overworld_walking")
local AreaTransitions = require("src.runtime.area_transitions")
local InteriorTransitions = require("src.runtime.interior_transitions")
local StoryCommands = require("src.runtime.story_commands")

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function() end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.smokeMode = true
    assert(game:initializeFreshRun())
    game.storyIntro.phase = "ready"
    game.storyIntro.elapsed = game.storyIntro.duration
    return game, env
end

local function startWorld(game, survivor)
    game.story.phase = "camp"
    game.story.survivor = survivor
    game.story.area = "village"
    game.story.timeMinutes = 0
    game.story.deadlineMinutes = 3 * 24 * 60
    game.story.invitationStatus = "offered"
    game.story.omiPresent = true
    game.story.panel = nil
    assert(game:startStorySurvivor(survivor))
    assert(game.currentMapType == "overworld")
    assert(game.storyScene and game.storyScene.mapData)
end

local function findClearSeam(game)
    local playerId = game:getPlayerId()
    local terrain = assert(Terrain.get(game.world))
    for y = 6, terrain.height - 5 do
        local clear = true
        for x = 59, 62 do
            if terrain:isSolid(x, y) then clear = false end
            for _, result in ipairs(game.world:query({"Position"})) do
                local pos, components = result.components.Position, result.components
                if result.id ~= playerId and pos.x == x and pos.y == y
                    and (components.Actor or components.Player or components.Solid or components.Trap) then
                    clear = false
                    break
                end
            end
            if not clear then break end
        end
        if clear then return y end
    end
    error("no clear four-tile lane across the first chunk seam")
end

local function settleEnemyTurn(game)
    if game.turnSystem:getPhase() == "enemy" then game.world:update(0) end
    assert(game.turnSystem:getPhase() == "player")
end

local function withGuaranteedCombatHit(run)
    local random = math.random
    math.random = function(lower, upper)
        if upper ~= nil then return lower end
        if lower ~= nil then return 1 end
        return 0
    end
    local ok, reason = pcall(run)
    math.random = random
    if not ok then error(reason, 0) end
end

local function movePlayer(game, dx, dy)
    local playerId = game:getPlayerId()
    local before = game.world:getComponent(playerId, "Position")
    local x, y = before.x + dx, before.y + dy
    game.events:emit("MoveAttempt", {
        entity = playerId, dx = dx, dy = dy, isPlayer = true,
    })
    local after = game.world:getComponent(playerId, "Position")
    assert(after.x == x and after.y == y, "real MoveAttempt should cross the open seam")
    settleEnemyTurn(game)
    OverworldWalking.update(game)
end

local function stageTravel(game, destination, from, minutes)
    game.story.pendingTravelArea = destination
    game.story.pendingTravelCostMinutes = minutes
    game.story.pendingTravelFrom = from
    local arrived, reason = game:arriveStoryArea(destination)
    assert(arrived, reason)
end

local function chooseStory(game, choiceId)
    for index, option in ipairs(game.story.panel and game.story.panel.choices or {}) do
        if option.id == choiceId then return game:chooseStory(index) end
    end
    error("missing story choice: " .. tostring(choiceId))
end

local function walkIntoFrancis(game)
    local playerId = game:getPlayerId()
    game.world:setComponent(playerId, "Position", {x = 271, y = 31})
    game:_resetPositionTween(playerId, {x = 271, y = 31})
    game:getSystem("FogOfWar"):update(game.world, 0)
    OverworldWalking.update(game)
    assert(game.story.area == "old_bridge" and not game.story.panel,
        "the staging tile is in the bridge area but outside Francis's greeting range")

    local before = game.story.timeMinutes
    game.inputSystem:startAutoMove({
        {x = 271, y = 31}, {x = 271, y = 30}, {x = 271, y = 29},
    }, playerId)
    assert(game.world:getComponent(playerId, "Position").y == 30,
        "auto-walk takes one real northward movement step")
    game.world:update(0)
    OverworldWalking.update(game)
    local tween = assert(game.world:getComponent(playerId, "PositionTween"))
    assert(not game.inputSystem.autoMoveActive,
        "Francis proximity cancels the remaining auto-walk path immediately")
    assert(game.story.panel == nil and tween.active,
        "conversation waits for the final movement tween instead of freezing the old pose")
    assert(game.story.timeMinutes == before + 3,
        "the single movement step costs exactly three minutes")

    game.world:update(Config.MOVE_DURATION)
    OverworldWalking.update(game)
    assert(not tween.active and tween.visualX == 271 and tween.visualY == 30,
        "the player reaches the actual final tile before dialogue opens")
    assert(game.story.panel and game.story.panel.context == "road_service_francis")
    assert(game.story.francisMet == true)
    return playerId, before
end

local function findEntity(world, predicate)
    for _, result in ipairs(world:query({"Position"})) do
        if predicate(result.components, result.id) then return result end
    end
end

return function(register)
    register("resident overworld crossing keeps one terrain and AI pursuit across a chunk seam", function()
        local game = makeGame()
        startWorld(game, "sword")
        local world, renderer = game.world, game:getSystem("MapRenderer")
        local loads, loadMap = 0, renderer.loadMap
        renderer.loadMap = function(self, ...)
            loads = loads + 1
            return loadMap(self, ...)
        end
        local function worksiteArt()
            for _, object in ipairs(game.storyScene.objects) do
                if object.id == "worksite" then return object.art end
            end
        end
        assert(worksiteArt() == "ruin")

        game.story:interact("carpenter")
        chooseStory(game, "carpenter_map")
        chooseStory(game, "convoy")
        chooseStory(game, "travel_confirm")
        assert(game.story.area == "convoy" and game.currentMapType == "overworld")
        game.story:interact("cart")
        chooseStory(game, "cart_inspect")
        chooseStory(game, "timber_take")
        chooseStory(game, "close")
        game.story:openMap()
        chooseStory(game, "village")
        chooseStory(game, "travel_confirm")
        game.story:interact("carpenter")
        chooseStory(game, "report_done")
        chooseStory(game, "close")
        assert(game.story.timber.returnsUntilBuild == 1 and not game.story.building,
            "a completed timber report schedules construction for the next village return")

        local beforeWalk = game.story.timeMinutes
        local playerId = game:getPlayerId()
        local y = findClearSeam(game)
        world:setComponent(playerId, "Position", {x = 60, y = y})
        game:_resetPositionTween(playerId, {x = 60, y = y})
        OverworldWalking.update(game)
        movePlayer(game, 1, 0)
        assert(game.story.area == "village_woods")
        movePlayer(game, -1, 0)
        assert(game.story.area == "village")
        assert(game.story.building and game.story.timber.returnsUntilBuild == 0
            and game.story.timber.returnsSinceReport == 1,
            "walking out and back runs the shared Story:walkInto arrival effects")
        assert(worksiteArt() == "frame", "the real return refreshes the rebuilt village worksite")
        assert(game.story.timeMinutes == beforeWalk + 6,
            "only the two real movement turns are charged; the region return adds no travel fee")
        assert(loads == 0, "a village layout refresh keeps the resident terrain loaded")

        y = findClearSeam(game)
        world:setComponent(playerId, "Position", {x = 59, y = y})
        game:_resetPositionTween(playerId, {x = 59, y = y})
        OverworldWalking.update(game)

        movePlayer(game, 1, 0)
        assert(world:getComponent(playerId, "Position").x == 60)
        assert(game.story.area == "village", "the last village column remains in the village")
        movePlayer(game, 1, 0)
        assert(world:getComponent(playerId, "Position").x == 61)
        assert(game.story.area == "village_woods")
        assert(game.story.discovered.village_woods == true)
        assert(game.currentMapType == "overworld")
        local fog = game:getSystem("FogOfWar")
        assert(fog.width == 360 and fog.height == 60 and fog:isVisible(61, y),
            "FOV follows the global coordinates without resetting at the seam")
        assert(loads == 0, "walking across a logical area boundary must not reload the map")

        local pursuer = world:spawn({
            Actor = {prototypeId = "runtime_pursuer"},
            Position = {x = 59, y = y},
            AIState = {state = "chasing", targetX = 61, targetY = y},
            Stats = {
                base = {strength = 10, agility = 10, sensing = 10, spirit = 10, magic = 10, tenacity = 10},
                current = {hp = 10},
                max = {hp = 10},
                computed = {fieldOfView = 10},
                modifiers = {},
            },
        })
        game.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
        settleEnemyTurn(game)
        assert(world:getComponent(pursuer, "Position").x == 60,
            "the resident pursuer moves toward the player on the same global terrain")
        movePlayer(game, 1, 0)
        local pursuerPosition = world:getComponent(pursuer, "Position")
        assert(pursuerPosition.x == 61,
            "AI pursuit should cross the seam without a region transition or entity respawn")
        assert(world:getComponent(pursuer, "AIState").state == "chasing")
        assert(game.currentMapType == "overworld")
        assert(loads == 0, "AI and player movement do not rebuild the resident terrain")
    end)

    register("distant idle overworld souls stay resident until the player approaches", function()
        local game = makeGame()
        startWorld(game, "sword")
        local world, playerId = game.world, game:getPlayerId()
        local remote = findEntity(world, function(components)
            local pos = components.Position
            return components.Actor and components.Actor.prototypeId == "soul"
                and components.AIState and components.AIState.state == "idle"
                and pos.x > 180
        end)
        assert(remote, "the translated convoy has a remote idle soul")
        local initial = {
            x = remote.components.Position.x,
            y = remote.components.Position.y,
        }
        for _ = 1, 8 do
            game.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
            settleEnemyTurn(game)
        end
        local current = world:getComponent(remote.id, "Position")
        assert(current.x == initial.x and current.y == initial.y,
            "far idle residents should not drift while the player is elsewhere")
        assert(world:getComponent(remote.id, "AIState").state == "idle",
            "the parked soul stays idle rather than being reset or removed")
    end)

    register("real bandit attacks cross the chunk seam only with clear global LOS", function()
        local game = makeGame()
        startWorld(game, "sword")
        local world, playerId = game.world, game:getPlayerId()
        local terrain = assert(Terrain.get(world))
        local y = findClearSeam(game)
        world:setComponent(playerId, "Position", {x = 61, y = y})
        game:_resetPositionTween(playerId, {x = 61, y = y})
        OverworldWalking.update(game)
        assert(game.story.area == "village_woods")

        local archer = assert(game.prototypes:spawn("bandit_archer_a", {
            Position = {x = 59, y = y},
        }))
        local aiState = assert(world:getComponent(archer, "AIState"))
        aiState.state, aiState.targetX, aiState.targetY = "chasing", 61, y
        assert(game:getSystem("AISystem"):_canSeePlayer(59, y, 61, y, archer),
            "the resident terrain grants LOS across the chunk edge")
        local playerStats = assert(world:getComponent(playerId, "Stats"))
        local initialHp = playerStats.current.hp
        local shots, damageEvents = 0, 0
        game.events:on("AbilityUsed", function(data)
            if data.entity == archer and data.abilityId == "bandit_bow_shot" then
                shots = shots + 1
            end
        end)
        game.events:on("DamageDealt", function(data)
            if data.source == archer and data.target == playerId then damageEvents = damageEvents + 1 end
        end)
        withGuaranteedCombatHit(function()
            game.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
            settleEnemyTurn(game)
        end)
        assert(shots == 1 and damageEvents > 0 and playerStats.current.hp < initialHp,
            "the actual bandit bow ability resolves damage across logical regions")

        local row = terrain.mapData[y]
        terrain.mapData[y] = row:sub(1, 59) .. "#" .. row:sub(61)
        assert(not game:getSystem("AISystem"):_canSeePlayer(59, y, 61, y, archer),
            "a global terrain wall blocks cross-seam LOS")
        local shotsBefore, damageBefore = shots, damageEvents
        game.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
        settleEnemyTurn(game)
        assert(shots == shotsBefore and damageEvents == damageBefore,
            "the real AI does not shoot through a wall across a region seam")
    end)

    register("side-area roundtrip preserves one overworld snapshot, fog, actors and loot", function()
        local game = makeGame()
        startWorld(game, "sword")
        local world = game.world
        local playerId = game:getPlayerId()
        local renderer = game:getSystem("MapRenderer")
        local fog = game:getSystem("FogOfWar")
        world:setComponent(playerId, "Position", {x = 25, y = 13})
        game:_resetPositionTween(playerId, {x = 25, y = 13})
        world:spawn({Position = {x = 20, y = 13}, Solid = {}})
        local loot = world:spawn({
            Position = {x = 35, y = 30},
            InventoryItem = {itemId = "overworld_snapshot_test", quantity = 2},
        })
        local resident = world:spawn({
            Actor = {prototypeId = "runtime_snapshot_actor"},
            Position = {x = 42, y = 30},
            AIState = {state = "chasing", targetX = 47, targetY = 30},
            Stats = {
                base = {strength = 10, agility = 10, sensing = 10, spirit = 10, magic = 10, tenacity = 10},
                current = {hp = 10}, max = {hp = 10}, computed = {}, modifiers = {},
            },
        })
        fog.explored[30][42] = true
        local entry = {x = 25, y = 13}

        stageTravel(game, "oak_hollow", "village", 120)
        assert(game.currentMapType == "oak_hollow")
        local oakResident = findEntity(world, function(components)
            return components.Actor and components.Actor.prototypeId == "soul"
        end)
        assert(oakResident, "the side area has a living actor to persist")
        oakResident.components.AIState.state = "chasing"
        oakResident.components.AIState.targetX = 321
        oakResident.components.AIState.targetY = 322
        local snapshot = assert(game.storyAreaStates.overworld)
        assert(#snapshot.mapData == 60 and #snapshot.mapData[1] == 360)
        assert(snapshot.entryPos.x == entry.x and snapshot.entryPos.y == entry.y)
        assert(snapshot.explored[30][42] == true)
        assert(snapshot.entityIds and #snapshot.entityIds > 0)
        assert(game.storyAreaStates.overworld == snapshot,
            "all global residents and exploration share one physical world snapshot")

        stageTravel(game, "village", "oak_hollow", 120)
        assert(game.world == world, "side-area transitions keep the same ECS world instance")
        assert(game.currentMapType == "overworld")
        assert(game.storyAreaStates.overworld == nil, "restoring the resident world consumes its snapshot")
        local restoredPlayer = assert(world:getComponent(playerId, "Position"))
        assert(not (restoredPlayer.x == 20 and restoredPlayer.y == 13),
            "fast travel must not land on a restored blocking entity")
        assert(require("src.story.overworld").areaAt(restoredPlayer.x, restoredPlayer.y) == "village",
            "a safe fallback must remain inside the selected travel destination")
        assert(renderer.mapType == "overworld" and renderer.width == 360 and renderer.height == 60)
        assert(fog.explored[30][42] == true, "world exploration survives the side-area roundtrip")
        assert(findEntity(world, function(components, id)
            return id ~= loot and components.InventoryItem
                and components.InventoryItem.itemId == "overworld_snapshot_test"
                and components.InventoryItem.quantity == 2
                and components.Position.x == 35 and components.Position.y == 30
        end), "loose world loot retains its global position and stack")
        local restoredActor = findEntity(world, function(components)
            return components.Actor and components.Actor.prototypeId == "runtime_snapshot_actor"
        end)
        assert(restoredActor and restoredActor.components.AIState.targetX == 47,
            "AI state is restored rather than regenerated at the area boundary")
        local restoredActorCount = 0
        for _, result in ipairs(world:query({"Actor"})) do
            if result.components.Actor.prototypeId == "runtime_snapshot_actor" then
                restoredActorCount = restoredActorCount + 1
            end
        end
        assert(restoredActorCount == 1, "restoration must not duplicate resident entities")
        assert(findEntity(world, function(components)
            return components.Solid and components.Position.x == 20 and components.Position.y == 13
        end), "the restored blocker remains in the world at its authored position")

        stageTravel(game, "oak_hollow", "village", 120)
        assert(game.world == world)
        assert(game.currentMapType == "oak_hollow")
        local oakActor = findEntity(world, function(components)
            return components.Actor and components.Actor.prototypeId == "soul"
                and components.AIState and components.AIState.targetX == 321
        end)
        assert(oakActor and oakActor.components.AIState.targetY == 322,
            "re-entering a side area restores saved AI state without regenerating actors")

        local worldState = assert(game.storyAreaStates.overworld)
        local originalRows = {}
        for y, row in ipairs(worldState.mapData) do originalRows[y] = row end
        for y = 1, #worldState.mapData do worldState.mapData[y] = ("#"):rep(360) end
        local sidePlayerPosition = game.world:getComponent(playerId, "Position")
        local before = {x = sidePlayerPosition.x, y = sidePlayerPosition.y}
        local beforeTime, beforeArea = game.story.timeMinutes, game.story.area
        game.story.pendingTravelArea = "village"
        game.story.pendingTravelCostMinutes = 120
        game.story.pendingTravelFrom = "oak_hollow"
        local arrived = game:arriveStoryArea("village")
        assert(not arrived, "a blocked destination world must reject fast travel")
        assert(game.currentMapType == "oak_hollow" and game.story.area == beforeArea)
        assert(game.story.timeMinutes == beforeTime and game.story.pendingTravelArea == "village",
            "failed safe travel must not consume time or clear the pending route")
        sidePlayerPosition = game.world:getComponent(playerId, "Position")
        assert(sidePlayerPosition.x == before.x and sidePlayerPosition.y == before.y,
            "failed safe travel leaves the player and side-area ECS intact")
        worldState.mapData = originalRows
        stageTravel(game, "village", "oak_hollow", 120)
        assert(game.currentMapType == "overworld")

        game.story.omiAtChurch = true
        stageTravel(game, "forest", "village", 240)
        assert(game.currentMapType == "forest")
        assert(game.storyAreaStates.overworld, "the forest side area keeps one global world snapshot")
        stageTravel(game, "church", "forest", 0)
        assert(game.currentMapType == "church")
        local forestReturn = game.storyAreaStates.forest.entryPos
        assert(game:arriveStoryArea("forest"))
        local afterChurch = world:getComponent(playerId, "Position")
        assert(game.currentMapType == "forest")
        assert(afterChurch.x == forestReturn.x and afterChurch.y == forestReturn.y,
            "church interior return preserves the original forest entry tile")
        stageTravel(game, "village", "forest", 240)
        assert(game.currentMapType == "overworld")
        assert(game.storyAreaStates.overworld == nil,
            "leaving the side area restores and consumes the only overworld snapshot")
    end)

    register("Francis greeting waits for the final step and his first strike only enrages him", function()
        local game = makeGame()
        startWorld(game, "guard")
        local playerId, before = walkIntoFrancis(game)
        local closeIndex
        for index, option in ipairs(game.story.panel.choices) do
            if option.id == "close" then closeIndex = index end
        end
        assert(closeIndex and game:chooseStory(closeIndex))
        assert(game.story.panel == nil)
        assert(game.story.timeMinutes == before + 3,
            "closing the greeting does not charge another turn")
        movePlayer(game, 0, 1)
        assert(game.world:getComponent(playerId, "Position").y == 31)
        assert(game.story.panel == nil and game.story.timeMinutes == before + 6,
            "walking continues normally after closing the dialogue")
        OverworldWalking.update(game)
        assert(game.story.panel == nil, "a met Francis does not automatically reopen dialogue")

        game = makeGame()
        startWorld(game, "sword")
        playerId = walkIntoFrancis(game)
        local attackIndex
        for index, option in ipairs(game.story.panel.choices) do
            if option.id == "francis_attack" then attackIndex = index end
        end
        assert(attackIndex, "Francis offers the deliberate attack choice")
        local stats = assert(game.world:getComponent(playerId, "Stats"))
        local beforeHp = stats.current.hp
        local deaths = 0
        game.events:on("EntityDied", function(data)
            if data.entity == playerId then deaths = deaths + 1 end
        end, 10000)
        local function francisEntity()
            return findEntity(game.world, function(components)
                return components.StoryObject and components.StoryObject.id == "francis"
            end)
        end
        local function francisObject()
            for _, object in ipairs(game.storyScene.objects) do
                if object.id == "francis" then return object end
            end
        end
        local francis = assert(francisEntity())
        local francisHp = assert(francis.components.Stats).current.hp
        withGuaranteedCombatHit(function()
            assert(game:chooseStory(attackIndex))
        end)
        francis = assert(francisEntity())
        assert(game.story.neutralUnits.francis.hostile == true,
            "attacking Francis marks him hostile immediately")
        assert(francis.components.Stats.current.hp < francisHp,
            "the first strike is a free hit on a neutral Francis")
        assert(francis.components.AIState and francis.components.AIState.state == "alerted",
            "Francis starts in the one-turn hostile transition")
        assert(stats.current.hp == beforeHp and deaths == 0,
            "Francis no longer retaliates instantly on the attack turn")
        assert(game.story.panel == nil and not francisObject().interactive,
            "the attack closes the greeting and removes dialogue interaction")

        settleEnemyTurn(game)
        assert(stats.current.hp == beforeHp, "the transition turn gives the player a free first hit")
        assert(assert(francisEntity()).components.AIState.state == "alerted",
            "Francis still waits during the attacked turn's enemy phase")

        withGuaranteedCombatHit(function()
            game.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
            settleEnemyTurn(game)
        end)
        assert(stats.current.hp < beforeHp, "Francis joins combat after one turn")
        assert(assert(francisEntity()).components.AIState.state == "chasing")
    end)

    register("town neutral guards take a free first strike then join combat after one turn", function()
        local game = makeGame()
        startWorld(game, "sword")
        stageTravel(game, "rothenforst", "village", 300)
        local world, playerId = game.world, game:getPlayerId()
        local function guardEntity()
            return findEntity(world, function(components)
                return components.StoryObject and components.StoryObject.id == "town_guard_1"
            end)
        end
        local function guardObject()
            for _, object in ipairs(game.storyScene.objects) do
                if object.id == "town_guard_1" then return object end
            end
        end
        local guard = assert(guardEntity(), "town guards exist as neutral story units")
        local guardId = guard.id
        local guardStats = assert(world:getComponent(guardId, "Stats"))
        assert(world:hasComponent(guardId, "Actor") and not world:hasComponent(guardId, "AIState"))
        assert(guardObject().interactive, "an unprovoked guard still offers guard dialogue")
        local guardHp = guardStats.current.hp
        local playerStats = assert(world:getComponent(playerId, "Stats"))
        local playerHp = playerStats.current.hp
        world:setComponent(playerId, "Position", {x = 313, y = 29})
        game:_resetPositionTween(playerId, {x = 313, y = 29})
        game:getSystem("FogOfWar"):update(world, 0)
        OverworldWalking.update(game)
        assert(not game.inputSystem:hasEnemyInSight(),
            "unprovoked town neutrals do not count as enemies in sight")

        withGuaranteedCombatHit(function()
            game.events:emit("AbilityUse", {
                entity = playerId, abilityId = "basic_attack", targetX = 314, targetY = 29,
            })
        end)
        guardStats = assert(world:getComponent(guardId, "Stats"))
        assert(guardStats.current.hp > 0 and guardStats.current.hp < guardHp,
            "the free first strike damages the neutral guard")
        assert(game.story.neutralUnits.town_guard_1.hostile == true)
        assert(world:hasComponent(guardId, "Neutral"))
        assert(assert(world:getComponent(guardId, "AIState")).state == "alerted")
        assert(game.inputSystem:hasEnemyInSight(), "a provoked guard counts as a threat")
        assert(not guardObject().interactive, "a provoked guard refuses dialogue")
        assert(not game:interactStoryObject("town_guard_1"))

        settleEnemyTurn(game)
        assert(playerStats.current.hp == playerHp and game.story.panel == nil,
            "the guard spends the transition turn without fighting back")
        assert(assert(world:getComponent(guardId, "AIState")).state == "alerted")

        withGuaranteedCombatHit(function()
            game.turnSystem:consumePlayerAction({entity = playerId, action = "wait"})
            settleEnemyTurn(game)
        end)
        assert(assert(world:getComponent(guardId, "AIState")).state == "chasing")
        assert(not world:hasComponent(guardId, "Neutral"))
        assert(playerStats.current.hp < playerHp, "the guard attacks on the next enemy phase")
        assert(world:getComponent(guardId, "AIState")).state = "idle"
        assert(game.inputSystem:hasEnemyInSight(),
            "a provoked guard stays hostile after losing sight and returning idle")
    end)

    register("killing a neutral guard persists across a story scene refresh", function()
        local game = makeGame()
        startWorld(game, "sword")
        stageTravel(game, "rothenforst", "village", 300)
        local world, playerId = game.world, game:getPlayerId()
        local function guardEntity()
            return findEntity(world, function(components)
                return components.StoryObject and components.StoryObject.id == "town_guard_1"
            end)
        end
        local function guardObject()
            for _, object in ipairs(game.storyScene.objects) do
                if object.id == "town_guard_1" then return object end
            end
        end
        local guard = assert(guardEntity())
        local guardId = guard.id
        assert(world:getComponent(guardId, "Stats")).current.hp = 1
        world:setComponent(playerId, "Position", {x = 313, y = 29})
        game:_resetPositionTween(playerId, {x = 313, y = 29})
        withGuaranteedCombatHit(function()
            game.events:emit("AbilityUse", {
                entity = playerId, abilityId = "basic_attack", targetX = 314, targetY = 29,
            })
        end)
        assert(game.story.neutralUnits.town_guard_1.dead == true)
        assert(game.story.neutralUnits.town_guard_1.hostile == true)
        world:processDespawns()
        assert(not guardEntity())
        assert(not guardObject(), "dead neutral units are removed from the scene")
        assert(game:refreshStoryScene(true))
        assert(not guardEntity() and not guardObject(),
            "a dead neutral unit is not resurrected by a full overworld refresh")
    end)

    register("neutral residents show profession names and attack only through a selected skill", function()
        local game, env = makeGame()
        startWorld(game, "sword")
        stageTravel(game, "rothenforst", "village", 300)
        local world, playerId = game.world, game:getPlayerId()
        local input, fog = game.inputSystem, game:getSystem("FogOfWar")
        local guardObject, villagerObject
        for _, object in ipairs(game.storyScene.objects) do
            if object.id == "town_guard_1" then guardObject = object end
            if object.id == "townsfolk_1" then villagerObject = object end
        end
        assert(guardObject and guardObject.label == "守卫" and guardObject.interactive,
            "the town guard displays its profession and remains conversational")
        assert(villagerObject and villagerObject.label == "村民"
            and villagerObject.staticLabel and not villagerObject.interactive,
            "the ordinary resident displays a static profession name")

        local function findNeutral(id)
            return assert(findEntity(world, function(components)
                return components.StoryObject and components.StoryObject.id == id
            end), id .. " should exist as a neutral ECS unit")
        end
        local function place(x, y)
            world:setComponent(playerId, "Position", {x = x, y = y})
            game:_resetPositionTween(playerId, {x = x, y = y})
            fog:update(world, 0)
            OverworldWalking.update(game)
        end

        local guard, villager = findNeutral("town_guard_1"), findNeutral("townsfolk_1")
        assert(world:getComponent(guard.id, "Actor").displayName == "守卫")
        assert(world:getComponent(villager.id, "Actor").displayName == "村民")
        local villagerHp = assert(world:getComponent(villager.id, "Stats")).current.hp

        -- A plain mouse click on a non-functional villager must not attack.
        place(329, 28)
        input._screenToWorldTile = function() return 330, 28 end
        withGuaranteedCombatHit(function() env.love.mousepressed(1280, 720, 1) end)
        assert(world:getComponent(villager.id, "Stats").current.hp == villagerHp,
            "plain click must not damage a neutral villager")
        assert(not (game.story.neutralUnits.townsfolk_1
            and game.story.neutralUnits.townsfolk_1.hostile))
        assert(game.story.panel == nil, "static villagers do not open dialogue")
        assert(game.turnSystem:isInputAllowed(),
            "clicking a neutral villager must not consume the player turn")

        -- Clicking an interactive guard opens dialogue instead of attacking.
        place(313, 29)
        input._screenToWorldTile = function() return 314, 29 end
        withGuaranteedCombatHit(function() env.love.mousepressed(1280, 720, 1) end)
        assert(game.story.panel
            and game.story.panel.context == "road_service_town_guard_1",
            "clicking an unprovoked guard should open guard dialogue")
        assert(not (game.story.neutralUnits.town_guard_1
            and game.story.neutralUnits.town_guard_1.hostile),
            "the dialogue click must not provoke the guard")
        assert(game:backStoryPanel())

        -- Selecting the basic attack skill first, then clicking, attacks.
        place(313, 29)
        input._screenToWorldTile = function() return 314, 29 end
        env.love.keypressed("1")
        assert(input:isInAimMode() and input:getPendingAbility() == "basic_attack",
            "the basic attack skill enters aim mode before targeting")
        guard = findNeutral("town_guard_1")
        local guardHp = assert(world:getComponent(guard.id, "Stats")).current.hp
        withGuaranteedCombatHit(function() env.love.mousepressed(1280, 720, 1) end)
        assert(game.story.neutralUnits.town_guard_1
            and game.story.neutralUnits.town_guard_1.hostile == true,
            "a skill-targeted click provokes the neutral guard")
        assert(assert(world:getComponent(guard.id, "Stats")).current.hp < guardHp,
            "the selected basic attack damages the neutral guard")
        assert(not input:isInAimMode(), "committing the attack clears aim mode")
    end)

    register("town service purchases, rest and deadline changes use live player state", function()
        local Layout = require("src.ui.layout_2k")
        local ShopUI = require("src.ui.shop_ui")
        local MerchantStock = require("src.story.merchant_stock")
        local game = makeGame()
        startWorld(game, "guard")
        game.story.gold = 200
        stageTravel(game, "rothenforst", "village", 300)
        local travelTime = game.story.timeMinutes
        local playerId = game:getPlayerId()
        local function approach(x, y, id)
            game.world:setComponent(playerId, "Position", {x = x, y = y})
            game:_resetPositionTween(playerId, {x = x, y = y})
            game:getSystem("FogOfWar"):update(game.world, 0)
            assert(game:interactStoryObject(id), "adjacent live service should open")
        end

        local inventory = assert(game.world:getComponent(playerId, "Inventory"))
        local freeRow, freeCol = MerchantStock.firstFreeSlot(inventory, 1, 1)
        assert(freeRow, "starter bag should leave room for a purchased bandage")

        approach(351, 44, "market_vendor")
        local session = assert(game.shopSession, "market vendor should open the warehouse overlay")
        assert(session.shopId == "market" and game.story.panel == nil)
        local source = Layout.shopCell(1, 1)
        local target = Layout.bagCell(freeRow, freeCol)
        assert(ShopUI.handleMousePress(source.x + 20, source.y + 20, 1, game),
            "pressing a warehouse item should start a drag")
        assert(ShopUI.handleMouseMoved(target.x + 20, target.y + 20, game))
        assert(ShopUI.handleMouseRelease(target.x + 20, target.y + 20, 1, game),
            "releasing over the bag should buy the item")
        assert(game.story.gold == 190)
        assert(session.message and session.message:find("购得", 1, true))
        assert(inventory.slots[freeRow][freeCol]
            and inventory.items[inventory.slots[freeRow][freeCol]].itemId == "consumable_bandage",
            "the bought bandage lands on the exact dropped backpack cells")
        assert(MerchantStock.remainingCount(game.story, "market") == 6,
            "one bandage leaves the market warehouse")
        assert(ShopUI.handleKey("escape", game) and game.shopSession == nil)

        approach(351, 44, "market_vendor")
        assert(game.shopSession and game.shopSession.cursorRow == 1
            and game.shopSession.cursorCol == 2,
            "the next visit starts on the first remaining warehouse item")
        assert(ShopUI.handleKey("return", game))
        assert(game.story.gold == 180, "Enter buys into the first free bag slot")
        assert(game.shopSession.message
            and game.shopSession.message:find("购得", 1, true))
        assert(ShopUI.handleKey("escape", game) and game.shopSession == nil)
        local bought = 0
        for _, item in pairs(inventory.items) do
            if item.itemId == "consumable_bandage" then bought = bought + 1 end
        end
        assert(bought >= 3, "both purchases are present in the live inventory")

        game.story.panel = nil
        local stats = assert(game.world:getComponent(playerId, "Stats"))
        stats.current.hp, stats.current.energy = 1, 0
        approach(321, 54, "chapel")
        choiceIndex = nil
        for index, option in ipairs(game.story.panel.choices) do
            if option.id == "chapel_pray" then choiceIndex = index end
        end
        assert(choiceIndex and game:chooseStory(choiceIndex))
        assert(stats.current.hp == 13 and stats.current.energy == 6,
            "chapel restoration is resolved through the normal capped heal/energy pipeline")
        assert(game.story.timeMinutes == travelTime + 60)
        assert(game.story.panel.context == "road_service_chapel")

        game.story.panel = nil
        stats.current.hp, stats.current.energy = 1, 0
        game.story.timeMinutes = game.story.deadlineMinutes - 1
        game.story.invitationStatus = "offered"
        game.story.omiPresent, game.story.omiAtChurch = true, false
        approach(321, 43, "tavern")
        choiceIndex = nil
        for index, option in ipairs(game.story.panel.choices) do
            if option.id == "tavern_rest" then choiceIndex = index end
        end
        assert(choiceIndex and game:chooseStory(choiceIndex))
        assert(game.story.timeMinutes == game.story.deadlineMinutes - 1 + 480)
        assert(game.story.omiPresent == false and game.story.noteAvailable == true,
            "crossing the deadline retains the prologue's expiry state changes")
        assert(game.story.panel.context == "road_service_tavern"
            and game.story.panel.text:find("休息了 480 分钟", 1, true),
            "rest feedback may reopen the service without erasing deadline outcomes")

        game.story.phase = "departed"
        game.story.panel = {kind = "ending", context = "departure_ending", text = "ending remains"}
        assert(StoryCommands.handle(game, {
            type = "rest", minutes = 0, hp = 0, energy = 0, serviceId = "tavern",
        }))
        assert(game.story.panel.text == "ending remains",
            "a service response never overwrites an existing ending panel")
    end)

    register("enterable Rothenforst shops switch to an interior and return to the street", function()
        local Layout = require("src.ui.layout_2k")
        local ShopUI = require("src.ui.shop_ui")
        local MerchantStock = require("src.story.merchant_stock")
        local game = makeGame()
        startWorld(game, "guard")
        game.story.gold = 200
        stageTravel(game, "rothenforst", "village", 300)
        local playerId = game:getPlayerId()
        local function place(x, y)
            game.world:setComponent(playerId, "Position", {x = x, y = y})
            game:_resetPositionTween(playerId, {x = x, y = y})
            game:getSystem("FogOfWar"):update(game.world, 0)
        end

        place(322, 24)
        assert(game:interactStoryObject("blacksmith"), "the blacksmith door opens its interior")
        assert(game.currentMapType == "rothenforst_blacksmith"
            and game.story.area == "rothenforst_blacksmith")
        assert(game.storyScene and #game.storyScene.mapData == 16)
        local pos = assert(game.world:getComponent(playerId, "Position"))
        assert(pos.x == 8 and pos.y == 14, "the player lands inside the doorway")
        local merchantEntity
        for _, result in ipairs(game.world:query({"StoryObject", "Position"})) do
            if result.components.StoryObject.id == "shopkeeper" then
                merchantEntity = result.id
                break
            end
        end
        assert(merchantEntity, "the interior merchant is a solid story object")

        place(10, 9)
        assert(game:interactStoryObject("shopkeeper"), "talking to the merchant opens stock")
        assert(game.shopSession and game.shopSession.shopId == "blacksmith")
        local inventory = assert(game.world:getComponent(playerId, "Inventory"))
        local freeRow, freeCol = MerchantStock.firstFreeSlot(inventory, 2, 2)
        assert(freeRow, "room for chainmail")
        local source = Layout.shopCell(1, 1)
        local target = Layout.bagCell(freeRow, freeCol)
        assert(ShopUI.handleMousePress(source.x + 20, source.y + 20, 1, game))
        assert(ShopUI.handleMouseMoved(target.x + 20, target.y + 20, game))
        assert(ShopUI.handleMouseRelease(target.x + 20, target.y + 20, 1, game))
        assert(game.story.gold == 90)
        assert(MerchantStock.remainingCount(game.story, "blacksmith") == 1,
            "chainmail is removed from the blacksmith warehouse")
        assert(ShopUI.handleKey("escape", game) and game.shopSession == nil)

        place(8, 15)
        assert(game:interactStoryObject("interior_exit"), "the doorway interaction leaves the shop")
        assert(game.currentMapType == "overworld" and game.story.area == "rothenforst")
        pos = assert(game.world:getComponent(playerId, "Position"))
        assert(pos.x == 322 and pos.y == 24,
            "the player returns to the street tile used to enter")
        assert(#game.storyScene.mapData == 60 and #game.storyScene.mapData[1] == 360,
            "the full continuous overworld is restored")

        place(322, 24)
        assert(game:interactStoryObject("blacksmith"))
        assert(game.currentMapType == "rothenforst_blacksmith")
        place(8, 16)
        local doorwayPos = game.world:getComponent(playerId, "Position")
        assert(InteriorTransitions.updateDoorway(game, doorwayPos),
            "stepping into the painted doorway leaves the shop")
        assert(game.currentMapType == "overworld" and game.story.area == "rothenforst")
    end)

    register("Three Saints church keeps its whole interior visible with interactive Amanda", function()
        local game = makeGame()
        startWorld(game, "sword")
        game.story.noteRead, game.story.omiAtChurch = true, true
        stageTravel(game, "forest", "village", 240)
        stageTravel(game, "church", "forest", 0)
        assert(game.currentMapType == "church" and game.story.area == "church")

        local fog = game:getSystem("FogOfWar")
        assert(fog.viewRange >= 49, "the authored church interior is revealed as one room")
        local playerId = game:getPlayerId()
        local pos = game.world:getComponent(playerId, "Position")
        assert(pos.x == 25 and pos.y == 33, "the south door lands on the restored central axis")
        local map = assert(game.storyScene.mapData)
        assert(#map == 35 and #map[1] == 49)

        local objects = {}
        for _, object in ipairs(game.storyScene.objects) do objects[object.id] = object end
        assert(objects.amanda and objects.amanda.art == "church/amanda"
            and objects.amanda.interactive and not objects.amanda.staticLabel,
            "Amanda can be spoken to about the sealed oak hollow door")
        assert(objects.isobel and objects.isobel.art == "church/isobel"
            and objects.isobel.staticLabel and not objects.isobel.interactive,
            "Isobel is staged without interaction")
        assert(objects.omi and objects.omi.interactive, "Omi still appears for the reunion")
        local solids = 0
        for _, result in ipairs(game.world:query({"StoryObject", "Solid"})) do
            local id = result.components.StoryObject.id
            if id == "amanda" or id == "isobel" then solids = solids + 1 end
        end
        assert(solids == 2, "both static residents block movement")

        -- Leaving through the south exit and stepping back onto the forest
        -- gate must land inside the nave, not on the church exit trigger.
        local exit = assert(Terrain.get(game.world).exitPos)
        game.world:setComponent(playerId, "Position", {x = exit.x, y = exit.y})
        assert(game:arriveStoryArea("forest"))
        assert(game.currentMapType == "forest")
        assert(fog.viewRange == 7, "leaving the church restores the forest view radius")
        local forestTerrain = assert(Terrain.get(game.world))
        local entrance = assert(forestTerrain.entrancePos)
        game.world:setComponent(playerId, "Position", {x = entrance.x, y = entrance.y})
        AreaTransitions.update(game)
        assert(game.currentMapType == "church" and game.story.area == "church")
        local reentered = game.world:getComponent(playerId, "Position")
        local churchTerrain = assert(Terrain.get(game.world))
        assert(not churchTerrain:isExitTile(reentered.x, reentered.y),
            "re-entering the church must not land on its exit trigger")
        assert(reentered.x == 25 and reentered.y == 33,
            "the south door lands one tile north of the exit")
    end)
end
