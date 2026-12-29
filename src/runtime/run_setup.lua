-- Fresh-run construction swaps one isolated run state into the stable app facade.
local GameState = require("src.runtime.game_state")
local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local PrototypeManager = require("src.utils.prototype")
local RuleEngine = require("src.core.rule_engine")
local RunSystems = require("src.core.run_systems")
local Content = require("src.core.content")
local Progression = require("src.core.progression")
local Recovery = require("src.systems.recovery")
local CombatFeedback = require("src.systems.combat_feedback")
local RuntimeEvents = require("src.runtime.events")
local StarterLoadout = require("src.story.starter_loadout")
local Clone = require("src.core.definition_copy")
local AreaMap = require("src.runtime.area_map")
local ScenePopulation = require("src.runtime.scene_population")
local TransitionCleanup = require("src.runtime.transition_cleanup")

local RunSetup = {}

function RunSetup.setPlayerEnergy(world, entityId, value)
    local stats = entityId and world:getComponent(entityId, "Stats")
    if not stats then return false end
    stats.max = stats.max or {}
    stats.current = stats.current or {}
    stats.max.energy = value
    stats.current.energy = value
    return true
end

function RunSetup.buildWorld(game, candidate, mapRenderer, renderSystem)
    local mapData, enemySpawns, itemSpawns = candidate.mapData,
        candidate.enemySpawns, candidate.itemSpawns
    local playerX, playerY = candidate.playerX, candidate.playerY
    local bossSpawn = candidate.bossSpawn
    local isStoryArea = candidate.storyArea ~= nil
    local playerId

    if isStoryArea then
        game.currentMapType = candidate.storyArea
        game.storyScene = candidate.scene
        game.bossSpawn = nil
        game.churchEntrancePos = candidate.entrance
        game.villageEntrancePos = candidate.villageEntrance
        game.lastEnemySpawns = Clone.clone(enemySpawns or {})
        ScenePopulation.spawnStoryObjects(game.world, candidate.scene.objects)
        ScenePopulation.spawnStoryActors(game.prototypes, enemySpawns)
        if candidate.bossSpawn then
            local bossType = candidate.bossSpawn.type or candidate.bossSpawn.prototypeId
            if type(bossType) ~= "string" or bossType == "" then
                error("Story boss spawn is missing its actor prototype")
            end
            local bossId = game.prototypes:spawn(bossType, {
                Position = {x = candidate.bossSpawn.x, y = candidate.bossSpawn.y},
            })
            local actor = bossId and game.world:getComponent(bossId, "Actor")
            if not actor or actor.isBoss ~= true then
                error("Missing or invalid story boss prototype: " .. tostring(bossType))
            end
            game.bossSpawn = Clone.clone(candidate.bossSpawn)
            game.bossSpawn.entity, game.bossSpawn.entityId = bossId, bossId
        end
        if game.story and game.story.survivor then
            playerId = game.prototypes:spawn("player", {Position = {x = playerX, y = playerY}})
            game.playerId = playerId
        else
            game.playerId = nil
        end
        game.initialItemSpawnCount = ScenePopulation.spawnGroundItems(game.world, itemSpawns)
    else
        game.churchEntrancePos = candidate.entrance
        ScenePopulation.spawnForestSnare(game.world, candidate.snare)
        game.villageEntrancePos = candidate.villageEntrance
        game.bossSpawn = {
            type = bossSpawn.type,
            x = bossSpawn.x,
            y = bossSpawn.y,
            direction = bossSpawn.direction,
            distance = bossSpawn.distance,
            hasClearing = bossSpawn.hasClearing,
            usedDistanceFallback = bossSpawn.usedDistanceFallback,
        }
        game.lastEnemySpawns = Clone.clone(enemySpawns or {})

        game.prototypes:spawn("player", {Position = {x = playerX, y = playerY}})
        playerId = game:getPlayerId()
        if not playerId then error("Unable to spawn player in the generated forest") end
        game.playerId = playerId
        for _, spawn in ipairs(enemySpawns or {}) do
            game.prototypes:spawn(spawn.type, {Position = {x = spawn.x, y = spawn.y}})
        end
        local bossType = bossSpawn.type
        if type(bossType) ~= "string" or bossType == "" then
            error("Forest boss spawn is missing its actor prototype")
        end
        local bossId = game.prototypes:spawn(bossType, {
            Position = {x = bossSpawn.x, y = bossSpawn.y},
        })
        local actor = bossId and game.world:getComponent(bossId, "Actor")
        if not actor or actor.isBoss ~= true then
            error("Missing or invalid boss prototype: " .. tostring(bossType))
        end
        game.bossSpawn.entity, game.bossSpawn.entityId = bossId, bossId
        game.initialItemSpawnCount = ScenePopulation.spawnGroundItems(game.world, itemSpawns)
    end

    for entityId in pairs(game.world.components.Stats or {}) do
        game.ruleEngine:recalculateStats(entityId)
    end
    local systems = RunSystems.installSystems(
        game.world, game.ruleEngine, Content.get(),
        {MapRenderer = mapRenderer, RenderSystem = renderSystem}, Clone.clone)
    local terrain = AreaMap.load(game, systems.MapRenderer, candidate.storyArea or "forest", mapData)
    systems.FogOfWar:loadMap(terrain.width, terrain.height)
    game.turnSystem = systems.TurnSystem
    game.inputSystem = systems.InputSystem
    game.weaponSystem = systems.WeaponSystem

    if playerId then
        local initialized = systems.InventorySystem:initializePlayerLoadout(playerId, StarterLoadout)
        if not initialized then error("Unable to initialize the player starter loadout") end
    end
    game.progression = Progression.create(game.world, game.events, game.ruleEngine)
    game.recovery = Recovery.create(game.world, game.events)
    game.inputSystem:setRecovery(game.recovery)
    game.combatFeedback = CombatFeedback.createCombatFeedback(game.world, game.events)
    RuntimeEvents.attach(game)
end

function RunSetup.initialize(game, mapRenderer, renderSystem)
    local previous = GameState.snapshotRunState(game)
    local run = GameState.newRun()
    run.runId = (previous.runId or 0) + 1
    GameState.replaceRun(game, run)

    local ok, runtime, reason = pcall(function()
        local StoryPrologue = require("src.story.prologue")
        local StoryScenes = require("src.story.scenes")
        local IntroCutscene = require("src.story.intro_cutscene")
        local StoryNeutralUnits = require("src.story.neutral_units")
        if game.smokeMode then math.randomseed(4122026 + run.runId)
        else math.randomseed(os.time() + run.runId) end

        local story = StoryPrologue.create()
        local scene = StoryScenes.build(story)
        if type(scene) ~= "table" or type(scene.mapData) ~= "table" or #scene.mapData == 0 then
            return false, "Story scene builder did not provide a village map"
        end
        StoryNeutralUnits.decorateScene(scene, story)
        game.story = story
        game.storyScene = scene
        game.storyAreaStates = {}
        game.storyClock = 0
        game.storyIntro = IntroCutscene.new()
        game.currentMapType = story.area or "village"

        game.world = ECS.createWorld()
        game.events = EventBus.createEventBus()
        game.world.eventBus = game.events
        game.prototypes = PrototypeManager.createPrototypeManager(game.world)
        game.ruleEngine = RuleEngine.createRuleEngine(game.world, game.events)
        game.world.ruleEngine = game.ruleEngine
        local candidate = {
            storyArea = game.currentMapType,
            scene = scene,
            mapData = scene.mapData,
            enemySpawns = scene.enemies or {},
            itemSpawns = scene.items or {},
            playerX = scene.spawn and scene.spawn.x or 20,
            playerY = scene.spawn and scene.spawn.y or 13,
        }
        game.prototypes:load("src.data.prototypes.entities")
        RunSystems.installContent(game.ruleEngine, Content.get())
        RunSetup.buildWorld(game, candidate, mapRenderer, renderSystem)
        return {
            world = game.world,
            events = game.events,
            turnSystem = game.turnSystem,
            playerId = game.playerId,
        }
    end)

    if not ok or runtime == false then
        GameState.restoreRunState(game, previous)
        if not ok then error(runtime, 0) end
        return false, reason
    end

    TransitionCleanup.clear(game)
    if game.storyAudio and game.storyAudio.stop then game.storyAudio:stop() end
    if game.storyAudio and game.storyAudio.attach then game.storyAudio:attach(game) end
    return runtime
end

return RunSetup
