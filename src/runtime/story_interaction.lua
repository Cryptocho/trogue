-- Player-facing story interactions, nearby search, and survivor dispatch.
local StoryInteraction = {}
local StoryNeutralUnits = require("src.story.neutral_units")
local RunSetup = require("src.runtime.run_setup")
local IntroCutscene = require("src.story.intro_cutscene")

local function copyTable(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do
        result[copyTable(key, seen)] = copyTable(child, seen)
    end
    return result
end

function StoryInteraction.install(game)
    function game:updateStoryFocus()
        self.storyFocus = nil
        if not self.story or not self.storyScene then return nil end
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not position then return nil end
        local best, bestDistance
        local fog = self:getSystem("FogOfWar")
        local safeVillage = self.currentMapType == "village"
        for _, object in ipairs(self.storyScene.objects or {}) do
            if object.hidden ~= true and object.interactive == true then
                local distance = math.max(math.abs(position.x - object.x), math.abs(position.y - object.y))
                local visible = safeVillage or not fog or fog:isVisible(object.x, object.y)
                if visible and distance <= 1 and (not best or distance < bestDistance
                    or (distance == bestDistance and tostring(object.id) < tostring(best.id))) then
                    best, bestDistance = object, distance
                end
            end
        end
        self.storyFocus = best
        return best
    end

    function game:searchNearby()
        local input = self.inputSystem
        if input and (input:isInAimMode() or input.autoMoveActive) then return false end
        local playerId = self:getPlayerId()
        local turn = self.turnSystem
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not self.story or not position or not turn or not turn:isInputAllowed() then return false end
        if input and input._checkWaitControl
            and not input:_checkWaitControl(playerId, "wait") then return false end

        local fog = self:getSystem("FogOfWar")
        local function nearby(x, y)
            return math.max(math.abs(position.x - x), math.abs(position.y - y)) <= 5
                and (not fog or fog:isVisible(x, y))
        end
        local traps = {}
        for _, result in ipairs(self.world:query({"Position", "Trap"})) do
            local trap, trapPosition = result.components.Trap, result.components.Position
            if trap and trap.hidden == true and trap.detected ~= true
                and not result.components.ShouldDespawn and nearby(trapPosition.x, trapPosition.y) then
                traps[#traps + 1] = result.id
            end
        end
        local door
        if self.currentMapType == "oak_hollow" then
            for _, object in ipairs(self.storyScene and self.storyScene.objects or {}) do
                if object.id == "oak_hidden_door" and object.hidden == true
                    and nearby(object.x, object.y) then
                    door = object
                    break
                end
            end
        end
        if not turn:consumePlayerAction({entity = playerId, action = "search"}) then return false end
        for _, entityId in ipairs(traps) do
            local trap = self.world:getComponent(entityId, "Trap")
            if trap then trap.detected = true end
        end
        if door then
            door.hidden = false
            door.discovered = true
            self:playStoryCue("door")
            local state = self.storyAreaStates and self.storyAreaStates.oak_hollow
            if state then state.scene = copyTable(self.storyScene) end
        end
        local details = {}
        if #traps > 0 then details[#details + 1] = "铁刺陷阱 " .. #traps .. " 处" end
        if door then details[#details + 1] = "石门 1 道" end
        local feedback = self.combatFeedback
        if feedback and feedback.addLog then
            feedback:addLog(#details == 0 and "你仔细探查四周，没有发现新的踪迹。"
                or "探查：" .. table.concat(details, "、") .. "。")
        end
        self:updateStoryFocus()
        return true, {traps = #traps, door = door ~= nil}
    end

    function game:startStorySurvivor(id)
        if not self.story or (id ~= "sword" and id ~= "guard") then return false end
        if self:getPlayerId() then return false end
        if self.story.walkInto then self.story:walkInto(self.story.area or "village") end
        local scene = self:_buildOverworldScene()
        if not scene then return false end
        local preferred = scene.spawn
            or (scene.spawns and scene.spawns[self.story.area or "village"])
            or {x = 20, y = 13}
        local position = self:_findOverworldLanding(
            scene.mapData, scene, nil, preferred, nil, false, self.story.area)
        if not position then return false end

        local playerId = self.prototypes:spawn("player", {Position = copyTable(position)})
        if not playerId then return false end
        self.playerId = playerId
        RunSetup.setPlayerEnergy(self.world, playerId, id == "guard" and 40 or 50)
        local inventorySystem = self:getSystem("InventorySystem")
        if not inventorySystem:initializePlayerLoadout(playerId, require("src.story.starter_loadout")) then
            self.world:despawn(playerId, "invalid_story_survivor")
            self.world:processDespawns()
            self.playerId = nil
            return false
        end
        if id == "guard" then
            local ability = self.world:getComponent(playerId, "Ability")
            ability.abilities.passive_strength = true
            self.ruleEngine:applyPassiveAbilities(playerId)
        end
        self.ruleEngine:recalculateStats(playerId)
        self.storyRunStarted = true
        self.lastCameraX, self.lastCameraY = nil, nil
        for _, result in ipairs(self.world:query({"Position"})) do
            if result.id ~= playerId then
                local components = result.components
                if components.StoryObject or components.Actor or components.InventoryItem then
                    self.world:despawn(result.id, "intro_dispatch_complete")
                end
            end
        end
        self.world:processDespawns()
        self.storyAreaStates = {}
        if not self:_activateOverworld(scene, playerId, nil, position) then
            self.world:despawn(playerId, "overworld_activation_failed")
            self.world:processDespawns()
            self.playerId = nil
            return false
        end
        local area = require("src.story.overworld").areaAt(position.x, position.y)
        if area and self.story.walkInto then self.story:walkInto(area) end
        self._storySceneSignature = nil
        self:updateStoryFocus()
        return true
    end

    function game:_hasNearbyCombatThreat(position)
        if not position or not self.world then return false end
        for _, result in ipairs(self.world:query({"Actor", "Position", "AIState"})) do
            local state, target = result.components.AIState, result.components.Position
            if state and state.state ~= "idle" and target
                and math.max(math.abs(target.x - position.x), math.abs(target.y - position.y)) <= 8 then
                local stats = result.components.Stats
                if not stats or not stats.current or (stats.current.hp or 0) > 0 then return true end
            end
        end
        return false
    end

    function game:interactStoryObject(id)
        if not self.story or not self.story.interact or not id then return false end
        local object
        for _, candidate in ipairs(self.storyScene and self.storyScene.objects or {}) do
            if candidate.id == id then object = candidate; break end
        end
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not object or object.hidden == true or not object.interactive or not position
            or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) > 1 then
            return false
        end
        if object.neutral and StoryNeutralUnits.isHostile(self.story, object.id) then return false end
        local fog = self:getSystem("FogOfWar")
        if self.currentMapType ~= "village" and fog and not fog:isVisible(object.x, object.y) then
            return false
        end
        self.pendingStoryInteraction = nil
        local command = self.story:interact(id)
        if id == "note" then self:playStoryCue("page")
        elseif id == "fire" then self:playStoryCue("fire") end
        self:handleStoryCommand(command)
        self:refreshStoryScene()
        self:updateStoryFocus()
        return true
    end

    function game:approachStoryObject(id)
        if not self.story or not self.inputSystem or not id then return false end
        local object
        for _, candidate in ipairs(self.storyScene and self.storyScene.objects or {}) do
            if candidate.id == id and candidate.hidden ~= true and candidate.interactive then
                object = candidate
                break
            end
        end
        if not object or (object.neutral and StoryNeutralUnits.isHostile(self.story, object.id)) then
            return false
        end
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not position then return false end
        self.inputSystem.moveMarker = nil
        local fog = self:getSystem("FogOfWar")
        if self.currentMapType ~= "village" and fog and not fog:isVisible(object.x, object.y) then
            return false
        end
        local distance = math.max(math.abs(position.x - object.x), math.abs(position.y - object.y))
        if distance <= 1 then return self:interactStoryObject(id) end
        local path = self.inputSystem:findPathToAdjacent(
            position.x, position.y, object.x, object.y, playerId)
        if not path or #path < 2 then return false end
        self.pendingStoryInteraction = id
        self.inputSystem:startAutoMove(path, playerId)
        return true
    end

    function game:updatePendingStoryInteraction()
        local pendingId = self.pendingStoryInteraction
        if not pendingId then return false end
        local input = self.inputSystem
        if input and not input.autoMoveActive and input.autoMoveStopReason ~= "arrived" then
            self.pendingStoryInteraction = nil
            return false
        end
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        local object
        for _, candidate in ipairs(self.storyScene and self.storyScene.objects or {}) do
            if candidate.id == pendingId then object = candidate; break end
        end
        if not position or not object or object.hidden == true then
            self.pendingStoryInteraction = nil
            return false
        end
        if input and input.autoMoveActive then return false end
        if math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) <= 1
            and (not self.turnSystem or self.turnSystem:isInputAllowed()) then
            local interacted = self:interactStoryObject(pendingId)
            if not interacted then self.pendingStoryInteraction = nil end
            return interacted
        end
        self.pendingStoryInteraction = nil
        return false
    end

    function game:openStoryJournal()
        if not self.story or not self.story.openJournal then return false end
        self:cancelWorldInput()
        self.story:openJournal()
        self:playStoryCue("page")
        return true
    end

    function game:chooseStory(index)
        if not self.story or not self.story.panel or not self.story.choose then return false end
        if index then self.story.panel.selected = index end
        local panel = self.story.panel
        local option = panel.choices and panel.choices[self.story.panel.selected or 1]
        local choiceId, panelContext = option and option.id, panel.context
        local goldBefore, reputationBefore = self.story.gold or 0, self.story.reputation or 0
        local timberBefore = self.story.timber and self.story.timber.timberTaken == true
        local inventorySystem = self:getSystem("InventorySystem")
        local choiceContext = {
            scene = self.storyScene,
            giveItems = function(itemIds)
                local playerId = self:getPlayerId()
                if not playerId or not inventorySystem or type(inventorySystem.giveItems) ~= "function" then
                    return false, "unavailable"
                end
                return inventorySystem:giveItems(playerId, itemIds)
            end,
            playCue = function(cue, options) return self:playStoryCue(cue, options) end,
        }
        local pluginChoice = panel.pluginInteraction or type(option and option.onChoose) == "function"
        local command = self.story:choose(self.story.panel.selected or 1, choiceContext)
        self:handleStoryCommand(command)
        if not timberBefore and self.story.timber and self.story.timber.timberTaken then
            self:playStoryCue("timber")
        end
        if (self.story.gold or 0) > goldBefore or (self.story.reputation or 0) > reputationBefore then
            self:playStoryCue("reward")
        end
        if panelContext == "fire_rest" and choiceId == "rest_confirm" then self:playStoryCue("fire") end
        if pluginChoice then
            local state = self.storyAreaStates and self.storyAreaStates[self.currentMapType]
            if state then state.scene = copyTable(self.storyScene) end
        end
        self:refreshStoryScene()
        self:updateStoryFocus()
        return true
    end

    function game:skipStoryIntro()
        if not self.storyIntro or self.storyIntro.phase ~= "dispatch" then return false end
        return IntroCutscene.skip(self)
    end
end

return StoryInteraction
