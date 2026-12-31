local StoryInteraction = {}
local Clone = require("src.core.definition_copy")
local StoryNeutralUnits = require("src.story.neutral_units")
local RunSetup = require("src.runtime.run_setup")
local OverworldArea = require("src.runtime.overworld_area")
local StoryCommands = require("src.runtime.story_commands")
local IntroCutscene = require("src.story.intro_cutscene")
local Overworld = require("src.story.overworld")
local StoryCommon = require("src.story.common")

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

local function saveScene(game)
    local state = game.storyAreaStates and game.storyAreaStates[game.currentMapType]
    if state then state.scene = Clone.clone(game.storyScene) end
end

local function findOakDoor(scene)
    for _, object in ipairs(scene and scene.objects or {}) do
        if object.id == "oak_hidden_door" then return object end
    end
    return nil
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

function StoryInteraction.revealVisibleTrapsAndDoors(game, playerId)
    local summary = {traps = 0, doors = 0, discoveries = 0, found = 0}
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position then return summary end
    local fog = game:getSystem("FogOfWar")
    local stats = playerId and game.world:getComponent(playerId, "Stats")
    local fallbackRange = stats and stats.computed and stats.computed.fieldOfView or 8
    local function inView(x, y)
        if fog and fog.isVisible then return fog:isVisible(x, y) end
        return math.max(math.abs(position.x - x), math.abs(position.y - y)) <= fallbackRange
    end

    local traps = {}
    for _, result in ipairs(game.world:query({"Position", "Trap"})) do
        local trap, trapPosition = result.components.Trap, result.components.Position
        if trap and trap.hidden == true and trap.detected ~= true
            and not result.components.ShouldDespawn
            and inView(trapPosition.x, trapPosition.y) then
            traps[#traps + 1] = result.id
        end
    end
    local discovered = {}
    for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if object.hidden == true and type(object.id) == "string"
            and type(object.x) == "number" and type(object.y) == "number"
            and (object.door == true or type(object.searchReveal) == "table")
            and inView(object.x, object.y) then
            discovered[#discovered + 1] = object
        end
    end
    for _, entityId in ipairs(traps) do
        local trap = game.world:getComponent(entityId, "Trap")
        if trap then trap.detected = true end
    end

    local cues, details, grouped = {}, {}, {}
    local doorCount = 0
    for _, object in ipairs(discovered) do
        local reveal = type(object.searchReveal) == "table" and object.searchReveal or {}
        object.hidden = false
        object.discovered = true
        if object.door == true then doorCount = doorCount + 1 end
        if object.id == "oak_hidden_door" and game.story then
            game.story.oakDoorDiscovered = true
        end
        if reveal.cue and not cues[reveal.cue] then
            cues[reveal.cue] = true
            game:playStoryCue(reveal.cue)
        end
        local label = reveal.label or object.label or (object.door and "石门") or "线索"
        local unit = reveal.unit or (object.door and "道") or "处"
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
    if #discovered > 0 and game.storyScene then
        local state = game.storyAreaStates and game.storyAreaStates[game.currentMapType]
        if state then
            state.scene = Clone.clone(game.storyScene)
            state.mapData = Clone.clone(game.storyScene.mapData)
        end
    end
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
    game:updateStoryFocus()
    summary.traps = #traps
    summary.doors = doorCount
    summary.discoveries = #discovered
    summary.found = #traps + #discovered
    return summary
end

function StoryInteraction.handleSearchRequest(game, data)
    data = data or {}
    local result = data.result or {}
    data.result = result
    local summary = StoryInteraction.revealVisibleTrapsAndDoors(game, data.source or data.target)
    result.success = true
    result.traps = summary.traps
    result.doors = summary.doors
    result.discoveries = summary.discoveries
    result.door = summary.doors > 0
    result.found = summary.found
    game.lastSearchResult = result
    return result
end

function StoryInteraction.searchNearby(game)
    local input = game.inputSystem
    if input and (input:isInAimMode() or input.autoMoveActive) then return false end
    local playerId = game:getPlayerId()
    local turn = game.turnSystem
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not game.story or not position or not turn or not turn:isInputAllowed() then return false end
    game.lastSearchResult = nil
    local used, reason = game.ruleEngine:tryUseAbility(playerId, "search", position.x, position.y)
    if not used then return false, reason end
    return true, game.lastSearchResult or {traps = 0, doors = 0, discoveries = 0, found = 0}
end

function StoryInteraction.isOakDoorTarget(game, object)
    return object ~= nil and game.currentMapType == "oak_hollow"
        and object.id == "oak_hidden_door" and object.hidden ~= true
        and not object.opened and object.door == true
end

function StoryInteraction.startOakDoorOpening(game, door)
    if not door or door.opened or not game.story then return false end
    if game.storyAction then return false end
    game.storyAction = {
        action = "oak_door_open", elapsed = 0, duration = 0.9,
        doorId = door.id, doorX = door.x, doorY = door.y,
    }
    return true
end

function StoryInteraction.finishOakDoorOpen(game, action)
    if not game.story or not game.storyScene then return false end
    local door = findOakDoor(game.storyScene)
    if not door then return false end
    local mapData = game.storyScene.mapData
    if mapData and mapData[door.y] then
        local row = mapData[door.y]
        mapData[door.y] = row:sub(1, door.x - 1) .. "." .. row:sub(door.x + 1)
    end
    door.opened = true
    door.discovered = true
    door.hidden = false
    door.interactive = false
    game.story.oakDoorOpened = true
    game.story.oakDoorDiscovered = true
    game.story.oakDoorHits = door.hits or door.hitsRequired or 15
    StoryCommon.upsertJournal(game.story, "oak-seal-open",
        "石门已经开启，门后的石室中盘踞着神造物。")
    local state = game.storyAreaStates and game.storyAreaStates.oak_hollow
    if state then
        state.scene = Clone.clone(game.storyScene)
        state.mapData = Clone.clone(mapData)
    end
    game:refreshStoryScene(true)
    if game.combatFeedback and game.combatFeedback.addLog then
        game.combatFeedback:addLog("石门轰然开启，后方的石室露了出来。", {1, 0.83, 0.32, 1})
    end
    return true
end

function StoryInteraction.attackOakDoor(game, object)
    if not StoryInteraction.isOakDoorTarget(game, object) then return false end
    if game.storyAction then return false end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) > 1 then
        return false
    end
    local turn = game.turnSystem
    if not turn or not turn:isInputAllowed() then return false end
    if game.ruleEngine and game.ruleEngine.checkActionControl then
        local allowed, reason, control = game.ruleEngine:checkActionControl(
            playerId, "melee", {isPlayerTurn = true})
        if not allowed then
            if control and control.consumesTurn then
                turn:consumePlayerAction({entity = playerId, action = "skip", reason = reason})
            end
            return false
        end
    end
    if not turn:consumePlayerAction({entity = playerId, action = "attack", target = object.id}) then
        return false
    end
    local needed = object.hitsRequired or 15
    object.hits = math.min(needed, (object.hits or 0) + 1)
    game.story.oakDoorHits = object.hits
    game.story.oakDoorDiscovered = true
    local state = game.storyAreaStates and game.storyAreaStates.oak_hollow
    if state then state.scene = Clone.clone(game.storyScene) end
    game:playStoryCue("hammer")
    if object.hits >= needed then
        StoryInteraction.startOakDoorOpening(game, object)
    elseif game.combatFeedback and game.combatFeedback.addLog then
        game.combatFeedback:addLog("你挥动武器劈向石门，石屑簌簌落下。")
    end
    return true
end

function StoryInteraction.handleStoryItemUse(game, data)
    data = data or {}
    local result = data.result or {}
    data.result = result
    local function reject(reason)
        result.success = false
        result.reason = reason
        if game.combatFeedback and game.combatFeedback.addLog then
            game.combatFeedback:addLog(reason)
        end
        return false
    end
    if data.itemId ~= "oak_seal_scroll" then return reject("这个物品现在无法使用。") end
    if not game.story or game.currentMapType ~= "oak_hollow" or not game.storyScene then
        return reject("这里无法使用破坏封印的卷轴。")
    end
    local door = findOakDoor(game.storyScene)
    if not door or door.hidden == true then
        return reject("这里没有需要破坏的封印。")
    end
    if door.opened or game.story.oakDoorOpened then
        return reject("石门已经打开了。")
    end
    local playerId = data.entity
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - door.x), math.abs(position.y - door.y)) > 1 then
        return reject("需要站在石门前使用卷轴。")
    end
    if game.storyAction then return reject("现在无法使用卷轴。") end
    result.success = true
    result.reason = nil
    game.story.oakScrollUsed = true
    StoryInteraction.startOakDoorOpening(game, door)
    if game.combatFeedback and game.combatFeedback.addLog then
        game.combatFeedback:addLog("卷轴在石门前展开，封印开始崩解。", {1, 0.83, 0.32, 1})
    end
    return true
end

function StoryInteraction.exitOakHollow(game)
    if not game.story or game.currentMapType ~= "oak_hollow" then return false end
    local target = game.story.sideReturnArea or "village"
    if target == game.story.area then return false end
    local setPending = game.story.sideReturnArea == nil and game.story.pendingTravelArea == nil
    if setPending then
        game.story.pendingTravelArea = target
        game.story.pendingTravelCostMinutes = 0
        game.story.pendingTravelFrom = game.story.area
    end
    local arrived, reason = game:arriveStoryArea(target)
    if not arrived then
        if setPending and game.story.pendingTravelArea == target then
            game.story.pendingTravelArea = nil
            game.story.pendingTravelCostMinutes = nil
            game.story.pendingTravelFrom = nil
        end
        return false, reason
    end
    return true
end

function StoryInteraction.grantOakScroll(game)
    if not game.story then return false end
    local function showPanel(title, text)
        game.story.panel = {
            kind = "inspect", title = title, text = text,
            choices = {{id = "close", label = "离开"}},
            selected = 1, context = "amanda_scroll_result",
            inspectArt = {image = "church/amanda", scale = 5},
        }
    end
    local playerId = game:getPlayerId()
    local inventorySystem = game:getSystem("InventorySystem")
    local inventory = playerId and game.world:getComponent(playerId, "Inventory")
    if not inventory or not inventorySystem then
        showPanel("破坏封印的卷轴", "你一时无法收好卷轴；阿曼达把卷轴留在手边，稍后再来。")
        return false
    end
    for _, item in pairs(inventory.items or {}) do
        if item.itemId == "oak_seal_scroll" then
            showPanel("破坏封印的卷轴", "卷轴已经在你手里了。到橡木洞的石门前展开它。")
            return true
        end
    end
    local definition = inventorySystem:getItemDef("oak_seal_scroll")
    if not definition then return false end
    local staged = Clone.clone(inventory)
    local row, col = inventorySystem:findFreeSlot(staged, definition.gridWidth, definition.gridHeight)
    if not row or not inventorySystem:placeItem(
        staged, "oak_seal_scroll", row, col, definition.gridWidth, definition.gridHeight) then
        showPanel("背包已满", "背包里没有空位放卷轴。腾出一格后再来找阿曼达。")
        return true
    end
    game.world:setComponent(playerId, "Inventory", staged)
    game.story.oakScrollGranted = true
    StoryCommon.upsertJournal(game.story, "oak-seal-scroll",
        "阿曼达给了一张破坏封印的卷轴，可以让橡木洞的石门开启。")
    showPanel("破坏封印的卷轴",
        "阿曼达把一张绘着古老纹路的卷轴放进你手里。到橡木洞的石门前展开它，可以破坏封印。")
    if game.combatFeedback and game.combatFeedback.addLog then
        game.combatFeedback:addLog("获得：破坏封印的卷轴", {1, 0.83, 0.32, 1})
    end
    return true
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
    local command = game.story:interact(id)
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
        if StoryInteraction.isOakDoorTarget(game, object) then
            return StoryInteraction.attackOakDoor(game, object)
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
        if StoryInteraction.isOakDoorTarget(game, object) then
            interacted = StoryInteraction.attackOakDoor(game, object)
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
    if pluginChoice then saveScene(game) end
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
    game.revealVisibleTrapsAndDoors = StoryInteraction.revealVisibleTrapsAndDoors
    game.handleSearchRequest = StoryInteraction.handleSearchRequest
    game.searchNearby = StoryInteraction.searchNearby
    game.isOakDoorTarget = StoryInteraction.isOakDoorTarget
    game.startOakDoorOpening = StoryInteraction.startOakDoorOpening
    game.finishOakDoorOpen = StoryInteraction.finishOakDoorOpen
    game.attackOakDoor = StoryInteraction.attackOakDoor
    game.handleStoryItemUse = StoryInteraction.handleStoryItemUse
    game.exitOakHollow = StoryInteraction.exitOakHollow
    game.grantOakScroll = StoryInteraction.grantOakScroll
    game.startStorySurvivor = StoryInteraction.startStorySurvivor
    game.interactStoryObject = StoryInteraction.interactStoryObject
    game.approachStoryObject = StoryInteraction.approachStoryObject
    game.openStoryJournal = StoryInteraction.openStoryJournal
    game.chooseStory = StoryInteraction.chooseStory
    game.skipStoryIntro = StoryInteraction.skipStoryIntro
end

return StoryInteraction
