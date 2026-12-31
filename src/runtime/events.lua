-- Concrete runtime event listeners installed for each newly built run.
local RuntimeEvents = {}
local Occupancy = require("src.core.occupancy")
local StoryObjectActions = require("src.runtime.story_object_actions")

local function registerRunEvents(game)
    local events = game.events
    local pendingSearches = {}
    events:on("EntityDied", function(data)
        if not data or not data.entity then return end
        Occupancy.removeFootprint(game.world, data.entity)
        game.ruleEngine:removePassiveAbilities(data.entity)
        game.world:despawn(data.entity, "death")
    end, 5000)
    events:on("StoryItemUseRequest", function(data)
        StoryObjectActions.handleItemUseRequest(game, data)
    end, 0)
    events:on("SearchRequest", function(data)
        if type(data) ~= "table" or data.castId == nil then
            require("src.runtime.story_interaction").handleSearchRequest(game, data)
            return
        end
        local source = data.source
        local turn = game.turnSystem
        if source and game.world:hasComponent(source, "Player")
            and turn and not turn:isInputAllowed() then
            local result = data.result or {}
            data.result = result
            result.success = false
            result.reason = "当前不是你的行动阶段。"
            return
        end
        pendingSearches[data.castId] = data
    end, 0)
    events:on("AbilityUsed", function(data)
        local request = data and data.castId ~= nil and pendingSearches[data.castId]
        if request then
            pendingSearches[data.castId] = nil
            require("src.runtime.story_interaction").handleSearchRequest(game, request)
        end
    end, 50)

    events:on("AbilityUsed", function(data)
        if data and data.abilityId then print("Used ability: " .. data.abilityId) end
    end)
    events:on("AbilityUseFailed", function(data)
        if data and data.reason then print("Ability failed: " .. data.reason) end
    end)
    events:on("BuffAdded", function(data)
        if data and data.buffId then print("Buff added: " .. data.buffId) end
    end)

    if not game.story then return end
    game._storyAbilityStarts = {}
    require("src.story.forest").attach(game)
    require("src.story.oak_hollow").attach(game)
    events:on("PlayerTurnEnd", function()
        if not game.story or not game.story.advanceTurn then return end
        local wasPresent = game.story.omiPresent
        game.story:advanceTurn()
        if wasPresent ~= game.story.omiPresent and game.refreshStoryScene then
            game:refreshStoryScene()
        end
    end, 10000)
    events:on("AbilityUse", function(data)
        if not data or not data.entity or not data.abilityId then return end
        local actor = game.world:getComponent(data.entity, "Actor")
        local ability = game.ruleEngine:getAbilityDef(data.abilityId)
        if not actor or not ability or not ability.storyAction then return end
        local position = game.world:getComponent(data.entity, "Position")
        if position then
            game._storyAbilityStarts[data.entity] = {x = position.x, y = position.y}
        end
    end, -100)
    events:on("AbilityUsed", function(data)
        local entityId = data and data.entity
        local actor = entityId and game.world:getComponent(entityId, "Actor")
        local ability = data and data.abilityId
            and game.ruleEngine:getAbilityDef(data.abilityId)
        local storyAction = ability and ability.storyAction
        if not actor or type(storyAction) ~= "table" then return end
        local start = game._storyAbilityStarts[entityId]
        game._storyAbilityStarts[entityId] = nil
        local position = game.world:getComponent(entityId, "Position")
        game.storyAction = {
            entity = entityId,
            action = storyAction.action,
            elapsed = 0,
            duration = storyAction.duration,
            startX = start and start.x or (position and position.x),
            startY = start and start.y or (position and position.y),
            targetX = data.targetX,
            targetY = data.targetY,
            landingX = position and position.x,
            landingY = position and position.y,
            impactAt = storyAction.impactAt,
        }
        game:playStoryCue(storyAction.action)
    end, 100)
    events:on("AbilityUseFailed", function(data)
        if data and data.entity then game._storyAbilityStarts[data.entity] = nil end
    end, 100)

    require("src.story.neutral_units").attach(game)
end

function RuntimeEvents.attach(game)
    registerRunEvents(game)
    if game.bossSpawn and game.bossSpawn.direction then
        game.events:emit("BossHint", {
            entity = game.bossSpawn.entity,
            direction = game.bossSpawn.direction,
        })
    end
end

return RuntimeEvents
