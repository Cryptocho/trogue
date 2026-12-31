local Events = require("src.core.events")
local ECS = require("src.core.ecs")
local RunLifecycle = require("src.core.run_lifecycle")
local RuntimeEvents = require("src.runtime.events")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

return function(register)
    register("story wolf quest uses prototype identity while lifecycle keeps any boss actor", function()
        local world = ECS.createWorld()
        local events = Events.createEventBus()
        local playerId = world:spawn({Player = {}, Position = {x = 1, y = 1}})
        local captain = world:spawn({
            Actor = {
                isBoss = true, prototypeId = "bandit_barha", storyArt = "wolf",
                displayName = "巴尔哈",
            },
            Position = {x = 2, y = 1},
        })
        local wolf = world:spawn({
            Actor = {isBoss = true, prototypeId = "mad_blue_wolf", bossEmblem = "boss"},
            Position = {x = 3, y = 1},
        })
        local game = {
            world = world,
            events = events,
            playerId = playerId,
            gameState = "playing",
            storyClock = 1,
            story = {wolfDefeated = false},
            ruleEngine = {removePassiveAbilities = function() end},
            playStoryCue = function() end,
        }
        RuntimeEvents.attach(game)
        events:on("EntityDied", function() world:processDespawns() end, 6000)
        local lifecycle = RunLifecycle.createRunLifecycle(game, world, events, {playerId = playerId})

        events:emit("EntityDied", {entity = captain, killer = playerId})
        equal(game.story.wolfDefeated, false, "wolf art does not make another actor the story wolf")
        equal(game.storyVictoryActor.prototypeId, "bandit_barha")
        equal(game.gameState, "playing", "story boss encounters are optional")

        events:emit("EntityDied", {entity = wolf, killer = playerId})
        equal(game.story.wolfDefeated, true, "the actual wolf prototype completes the quest")
        equal(game.storyVictoryActor.prototypeId, "mad_blue_wolf")
        equal(game.bossDefeated, true)
        equal(game.gameState, "playing")
        equal(lifecycle:getTerminalSnapshot(), nil)
    end)

    register("story action animation comes from ability metadata, not actor art", function()
        local world = ECS.createWorld()
        local events = Events.createEventBus()
        local wolf = world:spawn({
            Actor = {isBoss = true, prototypeId = "mad_blue_wolf"},
            Position = {x = 2, y = 3},
        })
        local cues = {}
        local game = {
            world = world,
            events = events,
            story = {},
            ruleEngine = {
                removePassiveAbilities = function() end,
                getAbilityDef = function(_, abilityId)
                    if abilityId == "wolf_pounce" then
                        return {storyAction = {action = "pounce", duration = 0.82, impactAt = 0.70}}
                    end
                end,
            },
            playStoryCue = function(_, cue) cues[#cues + 1] = cue end,
        }
        RuntimeEvents.attach(game)
        events:emit("AbilityUse", {
            entity = wolf, abilityId = "wolf_pounce", targetX = 7, targetY = 8,
        })
        world:setComponent(wolf, "Position", {x = 6, y = 7})
        events:emit("AbilityUsed", {
            entity = wolf, abilityId = "wolf_pounce", targetX = 7, targetY = 8,
        })
        equal(game.storyAction.action, "pounce")
        equal(game.storyAction.duration, 0.82)
        equal(game.storyAction.impactAt, 0.70)
        equal(game.storyAction.startX, 2)
        equal(game.storyAction.startY, 3)
        equal(game.storyAction.landingX, 6)
        equal(game.storyAction.landingY, 7)
        equal(cues[1], "pounce")
    end)
end
