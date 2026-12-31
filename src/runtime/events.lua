-- Concrete runtime event listeners installed for each newly built run.
local RuntimeEvents = {}

local function registerRunEvents(game)
    local events = game.events
    events:on("EntityDied", function(data)
        if not data or not data.entity then return end
        for _, result in ipairs(game.world:query({"FootprintBlocker"})) do
            local blocker = result.components.FootprintBlocker
            if blocker and blocker.owner == data.entity then
                game.world:despawn(result.id, "footprint_owner_died")
            end
        end
        game.ruleEngine:removePassiveAbilities(data.entity)
        game.world:despawn(data.entity, "death")
    end, 5000)
    events:on("StoryItemUseRequest", function(data)
        if game.handleStoryItemUse then return game:handleStoryItemUse(data) end
        return require("src.runtime.story_interaction").handleStoryItemUse(game, data)
    end, 0)
    -- Resolve after the player turn's PlayerTurnEnd work so deadline relayouts
    -- rebuild the scene before search reads it.
    events:on("SearchRequest", function(data)
        game._pendingSearchRequest = data
    end, 0)
    events:on("AbilityUsed", function(data)
        if not data or data.abilityId ~= "search" then return end
        local pending = game._pendingSearchRequest
        game._pendingSearchRequest = nil
        if not pending then return end
        if game.handleSearchRequest then return game:handleSearchRequest(pending) end
        return require("src.runtime.story_interaction").handleSearchRequest(game, pending)
    end, 200)
    events:on("AbilityUseFailed", function(data)
        if data and data.abilityId == "search" then game._pendingSearchRequest = nil end
    end, 200)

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
