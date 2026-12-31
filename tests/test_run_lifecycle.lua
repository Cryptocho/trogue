local Events = require("src.core.events")
local RunLifecycle = require("src.core.run_lifecycle")
local Terrain = require("src.core.terrain")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function makeWorld()
    return {
        components = {
            Player = {[1] = {level = 3}},
            Actor = {
                [2] = {prototypeId = "rat"},
                [3] = {prototypeId = " MAD_BLUE_WOLF ", isBoss = true},
            },
        },
    }
end

local function makeLifecycle(options)
    options = options or {}
    local game = {
        world = options.world or makeWorld(),
        events = options.events or Events.createEventBus(),
        playerId = 1,
        gameState = "playing",
        enemiesKilled = 0,
        bossDefeated = false,
        turnSystem = {
            turns = 12,
            getTurnCount = function(self) return self.turns end,
        },
    }
    local lifecycle = RunLifecycle.createRunLifecycle(
        game, game.world, game.events,
        {playerId = game.playerId, initializeFreshRun = options.initializeFreshRun}
    )
    return game, lifecycle
end

-- Run the real update and map-switch callbacks without loading graphics.
local function makeForest(rows)
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    env.love = {keyboard = {isDown = function() return false end}}
    local game = assert(loadfile("src/main.lua", "t", env))()
    local map = assert(loadfile("src/systems/map_renderer.lua", "t", env))()
    local fog = assert(loadfile("src/systems/fog_of_war.lua", "t", env))()
    map.init = nil
    map:loadMap(rows, "forest")
    map.savedMapData = rows
    local world = require("src.core.ecs").createWorld()
    world.eventBus = Events.createEventBus()
    world:addSystem(map)
    world:addSystem(fog)
    fog.viewRange = 2
    fog:loadMap(map.width, map.height)
    game.world, game.events = world, world.eventBus
    game.churchEntrancePos = assert(map.entrancePos)
    game.playerId = world:spawn({
        Player = {level = 3}, Position = {x = map.entrancePos.x, y = map.entrancePos.y},
        Stats = {current = {hp = 42}}, Buffs = {activeBuffs = {}}, PositionTween = {active = true},
    })
    fog:update(world, 0)
    return game, env.love, map, fog
end

local function leaveChurch(game, callbacks, map)
    equal(game.currentMapType, "church")
    equal(Terrain.get(game.world), map.terrain)
    equal(Terrain.get(game.world).mapType, "church")
    game.world:setComponent(game.playerId, "Position", {x = map.exitPos.x, y = map.exitPos.y})
    callbacks.update(0)
    equal(game.currentMapType, "forest")
    if not game.story then equal(game.storyAreaStates.forest, nil) end
    equal(Terrain.get(game.world), map.terrain)
    equal(Terrain.get(game.world).mapType, "forest")
    local position = game.world:getComponent(game.playerId, "Position")
    equal(map:isSolid(position.x, position.y), false)
    callbacks.update(0)
    equal(game.currentMapType, "forest", "return must not immediately re-enter the church")
    return position
end

return function(register)
    register("player death is idempotent and summary survives missing player components", function()
        local game, lifecycle = makeLifecycle()
        game.events:emit("EntityDied", {entity = 1, killer = 2})
        equal(game.gameState, "gameover")
        equal(lifecycle:isGameplayActionAllowed(), false)
        local summary = lifecycle:getSummary()
        equal(summary.gameState, "gameover")
        equal(summary.turnsSurvived, 12)
        equal(summary.levelReached, 3)

        game.world.components.Player[1] = nil
        game.turnSystem.turns = 99
        game.events:emit("EntityDied", {entity = 1, killer = 2})
        local terminal = lifecycle:getTerminalSnapshot()
        equal(terminal.turnsSurvived, 12, "repeated death must not replace frozen turn count")
        equal(terminal.levelReached, 3, "snapshot must not dereference a removed player")
        equal(terminal.enemiesSlain, 0)
    end)

    register("boss death counts once and freezes a victory summary", function()
        local game, lifecycle = makeLifecycle()
        -- A default-priority progression listener can update the player before
        -- the lifecycle's late-priority summary snapshot is taken.
        game.events:on("EntityDied", function(data)
            if data.entity == 3 then game.world.components.Player[1].level = 4 end
        end, 0)

        game.events:emit("EntityDied", {entity = 3, killer = 1})
        game.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(game.gameState, "victory")
        equal(game.bossDefeated, true)
        equal(game.enemiesKilled, 1)
        equal(game.storyVictoryActor, game.world.components.Actor[3],
            "legacy victory summaries retain the defeated actor metadata")
        local summary = lifecycle:getSummary()
        equal(summary.levelReached, 4)
        equal(summary.enemiesSlain, 1)
        equal(summary.bossDefeated, true)
        equal(lifecycle:isGameplayActionAllowed(), false)
        summary.enemiesSlain = 999
        equal(lifecycle:getSummary().enemiesSlain, 1, "summary callers must receive a copy")
    end)

    register("prototype names do not grant boss lifecycle behavior", function()
        local world = makeWorld()
        world.components.Actor[3].isBoss = false
        local game, lifecycle = makeLifecycle({world = world})
        game.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(game.gameState, "playing", "a matching prototype ID alone is not a boss marker")
        equal(game.bossDefeated, false)
        equal(game.enemiesKilled, 1)
        equal(lifecycle:getTerminalSnapshot(), nil)
    end)

    register("non-wolf bosses are discovered per entity without taking the wolf slot", function()
        local game, _, _, fog = makeForest({".,.", ".E.", "..."})
        local sightings = {}
        game.events:on("BossSighted", function(data)
            sightings[#sightings + 1] = data.entity
        end)
        local nonWolf = game.world:spawn({
            Actor = {isBoss = true, prototypeId = "bandit_barha", displayName = "巴尔哈"},
            Position = {x = 3, y = 2},
        })
        fog:update(game.world, 0)
        equal(game:updateVisibleBoss(), nil, "the visibleBoss slot remains specific to the wolf")
        equal(game:updateVisibleBoss(), nil)
        equal(#sightings, 1, "non-wolf discovery is emitted only once")
        equal(sightings[1], nonWolf)

        local wolf = game.world:spawn({
            Actor = {isBoss = true, prototypeId = "mad_blue_wolf", storyArt = "wolf"},
            Position = {x = 2, y = 3},
        })
        fog:update(game.world, 0)
        equal(game:updateVisibleBoss().id, wolf)
        equal(#sightings, 2, "another boss entity gets its own discovery")
    end)

    register("story boss identity is captured for the banner without wolf-specific guessing", function()
        local world = makeWorld()
        local events = Events.createEventBus()
        local captain = {isBoss = true, storyArt = "captain"}
        local wolf = {isBoss = true, storyArt = "wolf"}
        world.components.Actor[4] = captain
        world.components.Actor[5] = wolf
        local game, lifecycle = makeLifecycle({
            world = world,
            events = events,
        })
        game.story = {wolfDefeated = false}
        -- Mirror the runtime's death listener order: the lifecycle snapshots
        -- the actor before the entity is removed, then resolves it late.
        events:on("EntityDied", function(data)
            world.components.Actor[data.entity] = nil
        end, 5000)
        events:emit("EntityDied", {entity = 4, killer = 1})
        equal(game.gameState, "playing", "story bosses do not end the exploration run")
        equal(game.storyVictoryActor, captain, "non-wolf story bosses still name the victory banner")
        equal(game.story.wolfDefeated, false, "another boss cannot complete the wolf quest")
        events:emit("EntityDied", {entity = 5, killer = 1})
        equal(game.storyVictoryActor, wolf)
        equal(game.story.wolfDefeated, false,
            "generic lifecycle must not infer the story quest from art or prototype")
        equal(game.bossDefeated, true)
        equal(lifecycle:getTerminalSnapshot(), nil)
    end)

    register("victory continuation is one-shot and does not restart the run", function()
        local initializeCalls = 0
        local game, lifecycle = makeLifecycle({initializeFreshRun = function()
            initializeCalls = initializeCalls + 1
        end})
        game.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(lifecycle:handleKey("enter"), true)
        equal(game.gameState, "playing")
        equal(game.bossDefeated, true)
        equal(lifecycle:isGameplayActionAllowed(), true)
        equal(lifecycle:handleKey("enter"), false)
        equal(initializeCalls, 0, "continuation must not invoke fresh-run initializer")
        equal(lifecycle:getTerminalSnapshot().gameState, "victory")
    end)

    register("restart is restricted to terminal states and binds a fresh run", function()
        local newEvents = Events.createEventBus()
        local newWorld = {components = {Player = {[10] = {level = 1}}, Actor = {}}}
        local initializeCalls = 0
        local game, lifecycle = makeLifecycle({initializeFreshRun = function(currentGame)
            initializeCalls = initializeCalls + 1
            currentGame.world = newWorld
            currentGame.events = newEvents
            currentGame.playerId = 10
            currentGame.turnSystem = {getTurnCount = function() return 0 end}
            return {world = newWorld, events = newEvents, playerId = 10}
        end})

        equal(lifecycle:handleKey("r"), false, "R must not restart a live run")
        equal(initializeCalls, 0)
        game.events:emit("EntityDied", {entity = 2, killer = 1})
        equal(lifecycle:handleKey("r"), false, "R is still restricted before a terminal state")
        -- Rat death alone does not end a run.
        equal(game.gameState, "playing")
        game.events:emit("EntityDied", {entity = 1, killer = 2})
        equal(lifecycle:handleKey("r"), true)
        equal(initializeCalls, 1)
        equal(game.gameState, "playing")
        equal(game.enemiesKilled, 0)
        equal(game.bossDefeated, false)
        equal(game.storyVictoryActor, nil)
        equal(lifecycle:getTerminalSnapshot(), nil)
        newEvents:emit("EntityDied", {entity = 10, killer = 2})
        equal(game.gameState, "gameover", "lifecycle must listen on the fresh event bus")
    end)

    register("failed restart restores terminal state and a later boss death is fresh", function()
        local nextWorld = {
            components = {
                Player = {[10] = {level = 1}},
                Actor = {[3] = {isBoss = true, prototypeId = "unrelated_boss"}},
            },
        }
        local nextEvents = Events.createEventBus()
        local attempts = 0
        local game, lifecycle = makeLifecycle({initializeFreshRun = function(currentGame)
            attempts = attempts + 1
            currentGame.gameState = "playing"
            currentGame.temporaryRunField = true
            if attempts == 1 then return false, "setup failed" end
            currentGame.world = nextWorld
            currentGame.events = nextEvents
            currentGame.playerId = 10
            return {world = nextWorld, events = nextEvents, playerId = 10}
        end})
        game.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(game.gameState, "victory")
        local restarted = lifecycle:restartRun()
        equal(restarted, false)
        equal(game.gameState, "victory", "failed setup leaves the terminal run intact")
        equal(game.temporaryRunField, nil, "failed setup removes newly introduced fields")
        equal(game.bossDefeated, true)
        equal(lifecycle:restartRun(), true)
        equal(game.gameState, "playing")
        equal(game.bossDefeated, false)
        equal(game.storyVictoryActor, nil)
        equal(game.enemiesKilled, 0)
        nextEvents:emit("EntityDied", {entity = 3, killer = 10})
        equal(game.gameState, "victory", "the next run handles its own second boss")
        equal(game.enemiesKilled, 1)
    end)

    register("failed fresh-run construction restores every prior run reference", function()
        local game = makeForest({"...", ".E.", "..."})
        local world, events = game.world, game.events
        local oldStory, oldScene = {keep = true}, {name = "prior scene"}
        game.story, game.storyScene = oldStory, oldScene
        game.currentMapType = "forest"
        game.gameState = "gameover"
        game.runId = 9
        local RunSystems = require("src.core.run_systems")
        local originalInstallContent = RunSystems.installContent
        RunSystems.installContent = function() error("forced setup failure") end

        local ok, reason = pcall(function() game:initializeFreshRun() end)
        RunSystems.installContent = originalInstallContent
        equal(ok, false)
        assert(tostring(reason):find("forced setup failure", 1, true), tostring(reason))
        equal(game.world, world)
        equal(game.events, events)
        equal(game.story, oldStory)
        equal(game.storyScene, oldScene)
        equal(game.currentMapType, "forest")
        equal(game.gameState, "gameover")
        equal(game.runId, 9)
    end)

    register("player death has priority over boss victory in either event order", function()
        local firstGame, firstLifecycle = makeLifecycle()
        firstGame.events:emit("EntityDied", {entity = 3, killer = 1})
        firstGame.events:emit("EntityDied", {entity = 1, killer = 3})
        equal(firstGame.gameState, "gameover")
        equal(firstLifecycle:getSummary().bossDefeated, true)
        equal(firstLifecycle:getSummary().enemiesSlain, 1)

        local secondGame, secondLifecycle = makeLifecycle()
        secondGame.events:emit("EntityDied", {entity = 1, killer = 3})
        secondGame.events:emit("EntityDied", {entity = 3, killer = 1})
        equal(secondGame.gameState, "gameover")
        equal(secondLifecycle:getSummary().bossDefeated, true)
        equal(secondLifecycle:getSummary().enemiesSlain, 1)
    end)

    register("church return prefers an adjacent grass tile even with loose loot on it", function()
        local game, callbacks, map = makeForest({".,.", ".E.", "..."})
        local world = game.world
        world:spawn({Position = {x = 2, y = 1}, InventoryItem = {itemId = "consumable_bandage", quantity = 2}})
        callbacks.update(0)
        equal(#world:query({"InventoryItem"}), 0)
        local pos = leaveChurch(game, callbacks, map)
        equal(pos.x, 2)
        equal(pos.y, 1)
        equal(#world:getSpatialHash():getAt(pos.x, pos.y), 2, "loot remains under the player")
        equal(world:query({"InventoryItem"})[1].components.InventoryItem.quantity, 2)
    end)

    register("blocked church return restores forest actors, fog and all buff source identities", function()
        local rows = {".......", ".......", "...^,..", "...E...", "...+...", ".......", "......."}
        local game, callbacks, map, fog = makeForest(rows)
        local world, player = game.world, game.playerId
        fog.explored[7][1] = true
        map.treeVariantMap[3] = {[4] = 7}
        local boss = world:spawn({
            Position = {x = 5, y = 4},
            Actor = {isBoss = true, prototypeId = "mad_blue_wolf", storyArt = "wolf"},
            Stats = {current = {hp = 73}}, Ability = {cooldowns = {wolf_pounce = 2}},
            Buffs = {activeBuffs = {}},
        })
        local rat = world:spawn({
            Position = {x = 3, y = 4}, Actor = {prototypeId = "rat"}, AIState = {state = "alert"},
            Buffs = {activeBuffs = {bleeding = {source = boss, duration = 3, stacks = 2}}},
        })
        -- Northwest is occupied, so northeast grass is the first free diagonal.
        world:spawn({Position = {x = 3, y = 3}, Solid = {}, InventoryItem = {itemId = "blocked"},
            Buffs = {activeBuffs = {test = {source = rat}}}})
        world:getComponent(boss, "Buffs").activeBuffs = {
            self = {source = boss}, other = {source = rat}, attacker = {source = player},
        }
        local playerBuffs = world:getComponent(player, "Buffs").activeBuffs
        playerBuffs.bleeding = {source = boss, duration = 4}
        playerBuffs.self = {source = player}
        game.bossSpawn = {entity = boss, entityId = boss, direction = "e", x = 5, y = 4}
        equal(game:updateVisibleBoss().id, boss)

        for round = 1, 2 do
            world:setComponent(player, "Position", {x = 4, y = 4})
            callbacks.update(0)
            equal(game.currentMapType, "church")
            equal(game.visibleBoss, nil)
            equal(#world:query({"Position"}), 1, "forest entities leaked into the church")
            local state = game.storyAreaStates.forest
            equal(#state.entities, 3)
            for index, components in ipairs(state.entities) do
                assert(components.Position and not components.id, "snapshot must remain plain components")
                if components.Actor and components.Actor.isBoss then equal(state.entityIds[index], boss) end
            end
            playerBuffs.bleeding.duration = 4 - round
            local pos = leaveChurch(game, callbacks, map)
            equal(pos.x, 5)
            equal(pos.y, 3)
            equal(#world:getSpatialHash():getAt(pos.x, pos.y), 1)
            equal(game:getPlayerId(), player)
            equal(world:getComponent(player, "Stats").current.hp, 42)
            equal(world:getComponent(player, "PositionTween").active, false)
            equal(table.concat(map.savedMapData), table.concat(rows))
            equal(map.treeVariantMap[3][4], 7)
            equal(fog.explored[7][1], true)
            equal(fog:isVisible(5, 3), true)
            equal(#world:query({"Actor"}), 2)
            equal(world:getComponent(boss, "Actor"), nil)
            equal(world:getComponent(rat, "Actor"), nil)
            boss = assert(game.bossSpawn.entity)
            rat = world:getSpatialHash():getAt(3, 4)[1]
            equal(game.bossSpawn.entityId, boss)
            equal(game.bossSpawn.direction, "e")
            equal(game.visibleBoss.id, boss)
            equal(game.visibleBoss.entityId, boss)
            equal(game.visibleBoss.entity, boss)
            equal(world:getComponent(boss, "Stats").current.hp, 73)
            equal(world:getComponent(boss, "Ability").cooldowns.wolf_pounce, 2)
            equal(world:getComponent(rat, "AIState").state, "alert")
            local bossBuffs = world:getComponent(boss, "Buffs").activeBuffs
            equal(bossBuffs.self.source, boss)
            equal(bossBuffs.other.source, rat)
            equal(bossBuffs.attacker.source, player)
            local bleeding = world:getComponent(rat, "Buffs").activeBuffs.bleeding
            equal(bleeding.source, boss)
            equal(bleeding.stacks, 2)
            equal(world:query({"Solid"})[1].components.Buffs.activeBuffs.test.source, rat)
            equal(playerBuffs.bleeding.source, boss)
            equal(playerBuffs.bleeding.duration, 4 - round)
            equal(playerBuffs.self.source, player)
        end
    end)

    register("blocked forest church entry retries only after leaving the entrance", function()
        local game, callbacks, map = makeForest({"^^^", "^E.", "^^^"})
        local world = game.world
        local rat = world:spawn({Position = {x = 3, y = 2}, Actor = {prototypeId = "rat"}})
        local nextId = world.nextEntityId
        for _ = 1, 3 do callbacks.update(0) end
        equal(game.currentMapType, "forest")
        equal(game.storyAreaStates.forest, nil, "failed entry must not snapshot or reserve a return cell")
        equal(Terrain.get(world), map.terrain, "failed entry must leave forest terrain active")
        equal(world.nextEntityId, nextId)
        equal(world:getComponent(rat, "Actor").prototypeId, "rat")
        equal(world:getSpatialHash():getAt(3, 2)[1], rat)
        world:despawn(rat, "test")
        callbacks.update(0)
        equal(game.currentMapType, "forest",
            "making the landing valid while standing on the gate does not retry")
        equal(game.storyAreaStates.forest, nil, "suppressed retries still have no transition side effects")
        equal(Terrain.get(world), map.terrain)
        equal(world.nextEntityId, nextId, "suppressed retries must not spawn transition entities")
        equal(world:getComponent(rat, "Actor"), nil, "the return tile is now available")
        world:setComponent(game.playerId, "Position", {x = 3, y = 2})
        callbacks.update(0)
        equal(game.currentMapType, "forest")
        world:setComponent(game.playerId, "Position", {x = 2, y = 2})
        callbacks.update(0)
        equal(game.currentMapType, "church", "re-entering the gate should retry and succeed")
        local pos = leaveChurch(game, callbacks, map)
        equal(pos.x, 3)
        equal(pos.y, 2)
    end)

    register("story church exit uses the forest snapshot's reserved landing without re-entering", function()
        local rows = {".....", "..E..", "....."}
        local game, callbacks, map, fog = makeForest(rows)
        game.story = require("src.story.prologue").create()
        game.story.area, game.story.phase, game.story.panel = "forest", "camp", nil
        game.storyScene = {mapData = rows, objects = {}, enemies = {}}
        local world = game.world
        local loot = world:spawn({Position = {x = 3, y = 1},
            InventoryItem = {itemId = "consumable_bandage", quantity = 2}})
        equal(Terrain.get(world), nil, "renderer init is disabled in this fixture")
        callbacks.update(0)
        equal(game.story.area, "church")
        equal(world:getComponent(loot, "InventoryItem"), nil)
        local saved = assert(game.storyAreaStates.forest)
        equal(saved.entryPos.x, 3)
        equal(saved.entryPos.y, 1)
        local position = leaveChurch(game, callbacks, map)
        equal(game.story.area, "forest")
        equal(position.x, saved.entryPos.x)
        equal(position.y, saved.entryPos.y)
        equal(#world:query({"InventoryItem"}), 1)
        equal(world:query({"InventoryItem"})[1].components.InventoryItem.quantity, 2)
        equal(fog.viewRange, 2)
    end)
end
