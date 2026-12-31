local StoryInteraction = {}
local Clone = require("src.core.definition_copy")
local StoryNeutralUnits = require("src.story.neutral_units")
local RunSetup = require("src.runtime.run_setup")
local OverworldArea = require("src.runtime.overworld_area")
local StoryCommands = require("src.runtime.story_commands")
local IntroCutscene = require("src.story.intro_cutscene")
local Overworld = require("src.story.overworld")
local StoryObjectActions = require("src.runtime.story_object_actions")

local function visibleObject(game, object, fog, villageBypass)
    if villageBypass and game.currentMapType == "village" then return true end
    return not fog or fog:isVisible(object.x, object.y)
end

local function validInteraction(game, object)
    return object and object.hidden ~= true and object.interactive == true
        and not (object.neutral and StoryNeutralUnits.isHostile(game.story, object.id))
end

local function availableInteraction(game, object, fog)
    return validInteraction(game, object) and visibleObject(game, object, fog, true)
end

function StoryInteraction.updateStoryFocus(game)
    game.storyFocus = nil
    if not game.story or not game.storyScene then return nil end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position then return nil end
    local best, bestDistance
    local fog = game:getSystem("FogOfWar")
    for _, object in ipairs(game.storyScene.objects or {}) do
        if object.hidden ~= true and object.interactive == true then
            local distance = math.max(math.abs(position.x - object.x), math.abs(position.y - object.y))
            local visible = visibleObject(game, object, fog, true)
            if visible and distance <= 1 and (not best or distance < bestDistance
                or (distance == bestDistance and tostring(object.id) < tostring(best.id))) then
                best, bestDistance = object, distance
            end
        end
    end
    game.storyFocus = best
    return best
end

function StoryInteraction.handleSearchRequest(game, data)
    data = data or {}
    local response = data.result or {}
    data.result = response
    local playerId = data.source or data.target or game:getPlayerId()
    local position = playerId and game.world and game.world:getComponent(playerId, "Position")
    if not position then
        response.success = false
        response.reason = "探查目标不可用。"
        return response
    end
    local fog = game:getSystem("FogOfWar")
    local stats = game.world:getComponent(playerId, "Stats")
    local fallbackRange = stats and stats.computed and stats.computed.fieldOfView or 8
    local function visible(x, y)
        if fog and type(fog.isVisible) == "function" then return fog:isVisible(x, y) end
        return math.max(math.abs(position.x - x), math.abs(position.y - y)) <= fallbackRange
    end

    local traps = {}
    for _, result in ipairs(game.world:query({"Position", "Trap"})) do
        local trap, trapPosition = result.components.Trap, result.components.Position
        if trap and trap.hidden == true and trap.detected ~= true
            and not result.components.ShouldDespawn
            and visible(trapPosition.x, trapPosition.y) then
            trap.detected = true
            traps[#traps + 1] = result.id
        end
    end
    local discoveries = {}
    for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if object.hidden == true and type(object.searchReveal) == "table"
            and type(object.id) == "string"
            and type(object.x) == "number" and type(object.y) == "number"
            and visible(object.x, object.y) then
            discoveries[#discoveries + 1] = object
        end
    end

    local cues, details, grouped = {}, {}, {}
    for _, object in ipairs(discoveries) do
        local reveal = object.searchReveal
        object.hidden = false
        object.discovered = true
        if type(object.onReveal) == "function" then
            object.onReveal(game.story, object, StoryObjectActions.context(game))
        end
        if reveal.cue and not cues[reveal.cue] then
            cues[reveal.cue] = true
            game:playStoryCue(reveal.cue)
        end
        local label, unit = reveal.label or object.label or "线索", reveal.unit or "处"
        local key = label .. "\0" .. unit
        local detail = grouped[key]
        if detail then
            detail.count = detail.count + 1
        else
            detail = {label = label, unit = unit, count = 1}
            grouped[key] = detail
            details[#details + 1] = detail
        end
    end
    if #discoveries > 0 then StoryObjectActions.saveScene(game) end
    local messages = {}
    if #traps > 0 then messages[#messages + 1] = "铁刺陷阱 " .. #traps .. " 处" end
    for _, detail in ipairs(details) do
        messages[#messages + 1] = detail.label .. " " .. detail.count .. " " .. detail.unit
    end
    local feedback = game.combatFeedback
    if feedback and feedback.addLog then
        if #messages > 0 then
            feedback:addLog("探查：" .. table.concat(messages, "、") .. "。")
        else
            feedback:addLog("你仔细探查四周，没有发现新的踪迹。")
        end
    end
    if game.updateStoryFocus then game:updateStoryFocus() end
    response.success = true
    response.traps = #traps
    response.doors = #discoveries
    response.discoveries = #discoveries
    response.door = #discoveries > 0
    response.found = #traps + #discoveries
    return response
end

function StoryInteraction.startStorySurvivor(game, id)
    if not game.story or (id ~= "sword" and id ~= "guard") then return false end
    if game:getPlayerId() then return false end
    if game.story.walkInto then game.story:walkInto(game.story.area or "village") end
    local scene = OverworldArea.buildScene(game)
    if not scene then return false end
    local preferred = scene.spawn
        or (scene.spawns and scene.spawns[game.story.area or "village"])
        or {x = 20, y = 13}
    local position = OverworldArea.findLanding(game, scene, nil, preferred, game.story.area)
    if not position then return false end

    local playerId = game.prototypes:spawn("player", {Position = Clone.clone(position)})
    if not playerId then return false end
    game.playerId = playerId
    RunSetup.setPlayerEnergy(game.world, playerId, id == "guard" and 40 or 50)
    local inventorySystem = game:getSystem("InventorySystem")
    if not inventorySystem:initializePlayerLoadout(playerId, require("src.story.starter_loadout")) then
        game.world:despawn(playerId, "invalid_story_survivor")
        game.world:processDespawns()
        game.playerId = nil
        return false
    end
    if id == "guard" then
        local ability = game.world:getComponent(playerId, "Ability")
        ability.abilities.passive_strength = true
        game.ruleEngine:applyPassiveAbilities(playerId)
    end
    game.ruleEngine:recalculateStats(playerId)
    game.storyRunStarted = true
    game.lastCameraX, game.lastCameraY = nil, nil
    for _, result in ipairs(game.world:query({"Position"})) do
        if result.id ~= playerId then
            local components = result.components
            if components.StoryObject or components.Actor or components.InventoryItem then
                game.world:despawn(result.id, "intro_dispatch_complete")
            end
        end
    end
    game.world:processDespawns()
    game.storyAreaStates = {}
    if not OverworldArea.activate(game, scene, playerId, nil, position) then
        game.world:despawn(playerId, "overworld_activation_failed")
        game.world:processDespawns()
        game.playerId = nil
        return false
    end
    local area = Overworld.areaAt(position.x, position.y)
    if area and game.story.walkInto then game.story:walkInto(area) end
    game._storySceneSignature = nil
    game:updateStoryFocus()
    return true
end

function StoryInteraction.interactStoryObject(game, id)
    if not game.story or not game.story.interact or not id then return false end
    local object
    for _, candidate in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if candidate.id == id then object = candidate; break end
    end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    local fog = game:getSystem("FogOfWar")
    if not availableInteraction(game, object, fog) or not position
        or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) > 1 then
        return false
    end
    game.pendingStoryInteraction = nil
    local command
    if type(object.onInteract) == "function" then
        command = object.onInteract(game.story, object, StoryObjectActions.context(game))
    else
        command = game.story:interact(id)
    end
    if game.story.area == "village" and id == "note" then game:playStoryCue("page")
    elseif game.story.area == "village" and id == "fire" then game:playStoryCue("fire") end
    StoryCommands.handle(game, command)
    game:refreshStoryScene()
    game:updateStoryFocus()
    return true
end

function StoryInteraction.approachStoryObject(game, id)
    if not game.story or not game.inputSystem or not id then return false end
    local fog = game:getSystem("FogOfWar")
    local object
    for _, candidate in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if candidate.id == id and availableInteraction(game, candidate, fog) then
            object = candidate
            break
        end
    end
    if not object then return false end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position then return false end
    game.inputSystem.moveMarker = nil
    local distance = math.max(math.abs(position.x - object.x), math.abs(position.y - object.y))
    if distance <= 1 then
        if type(object.onAttack) == "function" then
            return StoryObjectActions.attack(game, id)
        end
        return game:interactStoryObject(id)
    end
    local path = game.inputSystem:findPathToAdjacent(
        position.x, position.y, object.x, object.y, playerId)
    if not path or #path < 2 then return false end
    game.pendingStoryInteraction = id
    game.inputSystem:startAutoMove(path, playerId)
    return true
end

function StoryInteraction.updatePending(game)
    local pendingId = game.pendingStoryInteraction
    if not pendingId then return false end
    local input = game.inputSystem
    if input and not input.autoMoveActive and input.autoMoveStopReason ~= "arrived" then
        game.pendingStoryInteraction = nil
        return false
    end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    local fog = game:getSystem("FogOfWar")
    local object
    for _, candidate in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if candidate.id == pendingId then object = candidate; break end
    end
    if not position or not validInteraction(game, object) then
        game.pendingStoryInteraction = nil
        return false
    end
    if input and input.autoMoveActive then return false end
    if not visibleObject(game, object, fog, true) then
        game.pendingStoryInteraction = nil
        return false
    end
    if math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) <= 1
        and (not game.turnSystem or game.turnSystem:isInputAllowed()) then
        local interacted
        if type(object.onAttack) == "function" then
            interacted = StoryObjectActions.attack(game, pendingId)
        else
            interacted = game:interactStoryObject(pendingId)
        end
        if not interacted then game.pendingStoryInteraction = nil end
        return interacted
    end
    game.pendingStoryInteraction = nil
    return false
end

function StoryInteraction.openStoryJournal(game)
    if not game.story or not game.story.openJournal then return false end
    game:cancelWorldInput()
    game.story:openJournal()
    game:playStoryCue("page")
    return true
end

function StoryInteraction.chooseStory(game, index)
    if not game.story or not game.story.panel or not game.story.choose then return false end
    if index then game.story.panel.selected = index end
    local panel = game.story.panel
    local option = panel.choices and panel.choices[game.story.panel.selected or 1]
    local choiceId, panelContext = option and option.id, panel.context
    local goldBefore, reputationBefore = game.story.gold or 0, game.story.reputation or 0
    local timberBefore = game.story.timber and game.story.timber.timberTaken == true
    local inventorySystem = game:getSystem("InventorySystem")
    local choiceContext = {
        scene = game.storyScene,
        giveItems = function(itemIds)
            local playerId = game:getPlayerId()
            if not playerId or not inventorySystem or type(inventorySystem.giveItems) ~= "function" then
                return false, "unavailable"
            end
            return inventorySystem:giveItems(playerId, itemIds)
        end,
        playCue = function(cue, options) return game:playStoryCue(cue, options) end,
    }
    local pluginChoice = panel.pluginInteraction or type(option and option.onChoose) == "function"
    local command = game.story:choose(game.story.panel.selected or 1, choiceContext)
    StoryCommands.handle(game, command)
    if not timberBefore and game.story.timber and game.story.timber.timberTaken then
        game:playStoryCue("timber")
    end
    if (game.story.gold or 0) > goldBefore or (game.story.reputation or 0) > reputationBefore then
        game:playStoryCue("reward")
    end
    if panelContext == "fire_rest" and choiceId == "rest_confirm" then game:playStoryCue("fire") end
    if pluginChoice then StoryObjectActions.saveScene(game) end
    game:refreshStoryScene()
    game:updateStoryFocus()
    return true
end

function StoryInteraction.skipStoryIntro(game)
    if not game.storyIntro or game.storyIntro.phase ~= "dispatch" then return false end
    return IntroCutscene.skip(game)
end

function StoryInteraction.install(game)
    game.updateStoryFocus = StoryInteraction.updateStoryFocus
    game.startStorySurvivor = StoryInteraction.startStorySurvivor
    game.interactStoryObject = StoryInteraction.interactStoryObject
    game.approachStoryObject = StoryInteraction.approachStoryObject
    game.openStoryJournal = StoryInteraction.openStoryJournal
    game.chooseStory = StoryInteraction.chooseStory
    game.skipStoryIntro = StoryInteraction.skipStoryIntro
end

return StoryInteraction
