local RuntimeSmokeExtended = require("src.runtime_smoke_extended")
local StoryView = require("src.ui.story_view")
local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local Layout = require("src.ui.layout_2k")

local StorySmoke = {}
local AREAS = {village = true, convoy = true, forest = true, church = true}
local BODY_IDS = {"soldier1", "soldier2", "soldier3", "driver"}
local TRAVEL_COST = {
    village = {convoy = 180, forest = 240},
    convoy = {village = 180, forest = 60},
    forest = {convoy = 60, church = 0},
    church = {forest = 0},
}
local function check(ok, message)
    if not ok then error(message, 2) end
end

local function key(name)
    check(type(love.keypressed) == "function" and type(love.keyreleased) == "function",
        "LÖVE key callbacks are unavailable")
    love.keypressed(name, name, false)
    love.keyreleased(name, name)
end

local function mouse(x, y, button)
    check(type(love.mousepressed) == "function", "LÖVE mouse callback is unavailable")
    if type(love.mousemoved) == "function" then love.mousemoved(x, y, 0, 0) end
    love.mousepressed(x, y, button or 1)
end

local function clickViewAction(game, kind)
    check(type(StoryView.target) == "function" and type(StoryView.hitTest) == "function",
        "StoryView mouse target/hitTest API is unavailable")
    local x, y = StoryView.target(game, kind)
    local actualKind = StoryView.hitTest(game, x, y)
    check(actualKind == kind, "StoryView target did not hit the " .. kind .. " action")
    mouse(x, y)
end

local function flow(smoke)
    check(smoke.storyFlow, "story smoke flow was not initialized")
    return smoke.storyFlow
end

local function story(game)
    check(type(game.story) == "table", "game.story is unavailable")
    return game.story
end

local function panel(game, kind)
    local current = story(game).panel
    check(current and (not kind or current.kind == kind),
        "expected story panel " .. tostring(kind) .. ", found " .. tostring(current and current.kind))
    return current
end

local function choicesOf(current)
    return current and current.choices or {}
end

local function findChoice(current, id)
    for index, choice in ipairs(choicesOf(current)) do
        if choice.id == id then return index, choice end
    end
    return nil, nil
end

local function choiceIndex(current, ids)
    for _, id in ipairs(ids) do
        local index = findChoice(current, id)
        if index then return index, id end
    end
    return nil, nil
end

local function panelText(current)
    local parts = {}
    local function append(value)
        if type(value) == "table" then
            for _, child in pairs(value) do append(child) end
        elseif value ~= nil then
            parts[#parts + 1] = tostring(value)
        end
    end
    if current then
        append(current.title)
        append(current.speaker)
        append(current.text)
    end
    for _, choice in ipairs(choicesOf(current)) do
        append(choice.label)
        append(choice.detail)
    end
    return table.concat(parts, " "):lower()
end

local function selectChoice(game, current, id, useMouse)
    local index = findChoice(current, id)
    check(index, "story panel " .. tostring(current.kind) .. " has no choice " .. tostring(id))
    if useMouse then
        check(type(StoryView.target) == "function" and type(StoryView.hitTest) == "function",
            "StoryView mouse target/hitTest API is unavailable")
        local x, y = StoryView.target(game, "choice", index)
        local kind, actualIndex = StoryView.hitTest(game, x, y)
        check(kind == "choice" and actualIndex == index,
            "StoryView target did not hit the drawn story choice " .. tostring(id))
        mouse(x, y)
    else
        local selected = current.selected or 1
        local difference = index - selected
        local horizontal = current.kind == "selection" and selected <= 2 and index <= 2
        local direction = horizontal
            and (difference < 0 and "left" or "right")
            or (difference < 0 and "up" or "down")
        for _ = 1, math.abs(difference) do key(direction) end
        key("enter")
    end
end

local function captureNext(smoke, name)
    local state = flow(smoke)
    if state.captured[name] then return end
    state.captureNext = name
end

local function captured(smoke, name)
    local state = flow(smoke)
    if state.runCaptured[name] or state.captured[name] then return true end
    captureNext(smoke, name)
    return false
end

local function saveCapture(game, smoke)
    local state = flow(smoke)
    local name = state.captureNext
    if not name or smoke.captureInFlight then return end
    if name == "camp_village" then
        local audio = game.storyAudio
        local voices = audio and audio.voices
        check(audio and audio.ready == true and voices and
            voices.howl and voices.howl.voices and voices.howl.voices[1] and
            voices.fire_bed and voices.hammer and voices.hammer.voices and voices.hammer.voices[1],
            "live camp did not instantiate howl/fire/hammer story voices")
        local fire = voices.fire_bed
        local firstVoice = fire.voices and fire.voices[1]
        check(firstVoice and type(firstVoice.isPlaying) == "function" and firstVoice:isPlaying(),
            "campfire bed did not start playing on the first live camp draw")
        local fade = audio.loopLevels and audio.loopLevels.fire_bed
        check(type(fade) == "number" and fade > 0 and fade < 0.72,
            "campfire bed was not in its authored 0-to-0.72 fade-in on the first camp draw")
    elseif name == "wolf_howl" or name == "wolf_strike" then
        local action = game.storyAction
        local expected = name == "wolf_howl" and "howl" or nil
        local progress = action and action.duration and action.elapsed / action.duration or 0
        check(action and ((expected and action.action == expected) or
            (name == "wolf_strike" and (action.action == "claw" or action.action == "pounce"))) and
            progress >= (name == "wolf_howl" and 0.5 or 0.7) and progress < 1,
            name .. " capture was not requested on its real mid-action in-world frame")
    end
    RuntimeSmokeExtended.requestCapture(smoke, name)
    state.captured[name] = true
    state.runCaptured[name] = true
    state.captureNext = nil
    if state.pendingWolfCapture and state.pendingWolfCapture.name == name then
        state.pendingWolfCapture = nil
    end
end

local function findObject(game, id)
    local objects = game.storyScene and game.storyScene.objects or {}
    for _, object in ipairs(objects) do
        if object.id == id then return object end
    end
    return nil
end

local function position(game, entityId)
    return entityId and game.world and game.world:getComponent(entityId, "Position") or nil
end

local function playerId(game)
    return type(game.getPlayerId) == "function" and game:getPlayerId() or nil
end

local function playerPosition(game)
    local pos = position(game, playerId(game))
    check(pos, "story smoke has no live player position")
    return pos
end

local function focusId(game)
    local focus = game.storyFocus
    if type(focus) == "table" then
        return focus.id or focus.objectId or (focus.object and focus.object.id)
    end
    return focus
end

local function canAct(game)
    local turn = game.turnSystem
    return (not turn or type(turn.isInputAllowed) ~= "function" or turn:isInputAllowed())
        and game.storyAction == nil
end

local function recoverAtVillage(game, smoke, nextStep)
    local state = flow(smoke)
    local current = story(game)
    check(current.area == "village", "safe recovery must happen in the village")
    check(not current.panel and not game.inventoryVisible,
        "safe recovery began with a modal panel open")
    local input = game.inputSystem
    check(input and type(input.hasEnemyInSight) == "function" and not input:hasEnemyInSight(),
        "safe recovery was not out of enemy sight")
    local id = playerId(game)
    local stats = id and game.world:getComponent(id, "Stats")
    check(stats and stats.current and stats.max, "safe recovery cannot read survivor health")
    local buffs = game.world:getComponent(id, "Buffs")
    local activeBuffs = buffs and buffs.activeBuffs or {}
    if activeBuffs.bleeding then
        local inventory = game.world:getComponent(id, "Inventory")
        local bandageKey, bandage
        for keyName, item in pairs(inventory and inventory.items or {}) do
            if item.itemId == "consumable_bandage" and item.row and item.row > 0 then
                bandageKey, bandage = keyName, item
                break
            end
        end
        check(bandageKey, "survivor is bleeding with no real bandage available")
        check(canAct(game), "player turn was not ready for a real bandage")
        local hpBefore = stats.current.hp
        key("tab")
        check(game.inventoryVisible == true, "Tab did not open inventory for safe bandaging")
        local cell = Layout.bagCell(bandage.row, bandage.col)
        mouse(cell.x + cell.w / 2, cell.y + cell.h / 2, 2)
        local updatedInventory = game.world:getComponent(id, "Inventory")
        local updatedBuffs = game.world:getComponent(id, "Buffs")
        check(not (updatedInventory and updatedInventory.items[bandageKey]),
            "real right-click did not consume the bandage")
        check(not (updatedBuffs and updatedBuffs.activeBuffs and updatedBuffs.activeBuffs.bleeding),
            "real bandage failed to cure bleeding")
        check(stats.current.hp >= hpBefore, "real bandage unexpectedly reduced survivor health")
        key("tab")
        check(not game.inventoryVisible, "Tab did not close inventory after bandaging")
        return false
    end

    if stats.current.hp < stats.max.hp then
        check(canAct(game), "player turn was not ready for safe Space recovery")
        key("space")
        state.recoveryActions = (state.recoveryActions or 0) + 1
        check(state.recoveryActions <= 24,
            "normal Space recovery in safe village did not restore full health within 24 turns")
        return false
    end

    state.recoveryActions = 0
    state.step = nextStep
    return true
end

local function screenPointForTile(game, tileX, tileY)
    local input = game.inputSystem
    local rendered = input and input.renderedCamera
    check(rendered, "world callback click lacks the real drawn camera transform")
    local x, y = Coordinates.tileToScreen(tileX, tileY, rendered.x, rendered.y,
        rendered.screenWidth, rendered.screenHeight, rendered.scale)
    return math.floor((x + Config.TILE_SIZE / 2) * rendered.scale),
        math.floor((y + Config.TILE_SIZE / 2) * rendered.scale)
end

local function clickStoryObject(game, object)
    check(type(love.mousemoved) == "function", "LÖVE mouse-move callback is unavailable")
    local x, y = screenPointForTile(game, object.x, object.y)
    love.mousemoved(x, y)
    mouse(x, y)
end

local function openTile(game, x, y)
    local map = game:getSystem("MapRenderer")
    if not map or map:isSolid(x, y) then return false end
    for _, result in ipairs(game.world:query({"Position"})) do
        local pos = result.components.Position
        if pos and pos.x == x and pos.y == y and
            (result.components.Player or result.components.Actor or result.components.Solid) then
            return false
        end
    end
    return true
end

local function mapWithoutChurchEntrance(map)
    local entrance = map and map.entrancePos
    if not entrance then return map end
    local safe = setmetatable({width = map.width, height = map.height}, {__index = map})
    safe.isSolid = function(_, x, y)
        if x == entrance.x and y == entrance.y then return true end
        return map:isSolid(x, y)
    end
    return safe
end

local function exploreForestInteriorOneStep(game, smoke)
    local input = game.inputSystem
    local map = game:getSystem("MapRenderer")
    local player = playerPosition(game)
    check(input and type(input.findPath) == "function" and map and game.currentMapType == "forest",
        "forest exploration requires the live forest map and normal pathfinder")
    local safeMap = mapWithoutChurchEntrance(map)
    local centerX, centerY = math.floor(map.width / 2), math.floor(map.height / 2)
    local fog = game:getSystem("FogOfWar")
    local state = flow(smoke)
    local blockedSteps = state.deathSearchBlockedSteps or {}
    local bestPath, bestScore
    for radius = 0, 8 do
        for dy = -radius, radius do
            for dx = -radius, radius do
                if math.max(math.abs(dx), math.abs(dy)) == radius then
                    local x, y = centerX + dx, centerY + dy
                    if x >= 1 and x <= map.width and y >= 1 and y <= map.height
                        and openTile(game, x, y)
                        and (not map.entrancePos or x ~= map.entrancePos.x or y ~= map.entrancePos.y) then
                        local path = input:findPath(player.x, player.y, x, y, playerId(game), safeMap)
                        local first = path and path[2]
                        local knownFirstStep = first and
                            (not fog or fog:isVisible(first.x, first.y) or fog:isExplored(first.x, first.y))
                        if knownFirstStep and not blockedSteps[first.x .. "," .. first.y] then
                            local score = #path + (math.abs(dx) + math.abs(dy)) * 0.05
                            if not bestScore or score < bestScore then bestPath, bestScore = path, score end
                        end
                    end
                end
            end
        end
        if bestPath then break end
    end
    check(bestPath and #bestPath >= 2,
        "no legal explored forest step could continue searching for living actors")
    local nextTile = bestPath[2]
    check(math.max(math.abs(nextTile.x - player.x), math.abs(nextTile.y - player.y)) == 1 and
        not map:isSolid(nextTile.x, nextTile.y) and
        (not map.entrancePos or nextTile.x ~= map.entrancePos.x or nextTile.y ~= map.entrancePos.y),
        "forest exploration selected a blocked tile or church passage")
    local x, y = screenPointForTile(game, nextTile.x, nextTile.y)
    mouse(x, y)
    state.lastDeathSearchMove = {
        fromX = player.x, fromY = player.y,
        targetX = nextTile.x, targetY = nextTile.y,
    }
    state.deathSearchActions = (state.deathSearchActions or 0) + 1
    check(state.deathSearchActions <= 60,
        "legal forest exploration exceeded the bounded search budget before finding a visible enemy")
    return true
end

local function approachTile(game, object)
    local map = game:getSystem("MapRenderer")
    local player = playerPosition(game)
    local best, bestCost
    for radius = 1, 3 do
        for dy = -radius, radius do
            for dx = -radius, radius do
                if math.max(math.abs(dx), math.abs(dy)) == radius then
                    local x, y = object.x + dx, object.y + dy
                    if x >= 1 and x <= map.width and y >= 1 and y <= map.height and openTile(game, x, y) then
                        local cost = math.max(math.abs(x - player.x), math.abs(y - player.y)) + radius * 0.05
                        if not bestCost or cost < bestCost then
                            best, bestCost = {x = x, y = y}, cost
                        end
                    end
                end
            end
        end
        if best then return best end
    end
    error("no passable adjacent smoke route to scene object " .. tostring(object.id))
end

local function interactWith(game, smoke, id, nextStep)
    local state = flow(smoke)
    local object = findObject(game, id)
    check(object, "story scene is missing interactable " .. tostring(id))
    local player = playerPosition(game)
    local distance = math.max(math.abs(player.x - object.x), math.abs(player.y - object.y))
    if focusId(game) == id then
        if not canAct(game) then return false end
        key("f")
        state.interacting = id
        state.interactionWait = 0
        state.approachWait = 0
        state.step = nextStep
        return true
    end
    if not canAct(game) then return false end
    local input = game.inputSystem
    if input and input.autoMoveActive then return false end
    if distance <= 1 or game.currentMapType == "village" then
        clickStoryObject(game, object)
        state.interacting = id
        state.interactionWait = 0
        state.approachWait = 0
        state.step = nextStep
        return true
    end
    local target = approachTile(game, object)
    local x, y = screenPointForTile(game, target.x, target.y)
    mouse(x, y)
    state.approachWait = (state.approachWait or 0) + 1
    check(state.approachWait < 300, "real callback pathing timed out approaching " .. tostring(id))
    return false
end

local function waitForInteraction(game, smoke, expectedKind, retryStep)
    local state = flow(smoke)
    local current = story(game).panel
    if current then
        check(not expectedKind or current.kind == expectedKind,
            "interacting with " .. tostring(state.interacting) .. " opened " .. tostring(current.kind))
        state.approachWait = 0
        state.interactionWait = 0
        state.interactionRetries = 0
        return true
    end
    state.interactionWait = (state.interactionWait or 0) + 1
    check(state.interactionWait <= 300,
        "story interaction timed out waiting for " .. tostring(state.interacting) .. " to open")
    local input = game.inputSystem
    if state.interactionWait > 30 and canAct(game) and not (input and input.autoMoveActive) then
        state.interactionRetries = (state.interactionRetries or 0) + 1
        check(state.interactionRetries <= 3,
            "real object click/F input did not open " .. tostring(state.interacting) .. " after three retries")
        state.step = retryStep
        state.interactionWait = 0
    end
    return false
end

local function closePanel(smoke)
    local state = flow(smoke)
    key("escape")
    state.closeWait = 0
end

local function checkArea(game, expected)
    check(story(game).area == expected and game.currentMapType == expected,
        "travel did not arrive in " .. expected .. " (story=" .. tostring(story(game).area) ..
        ", map=" .. tostring(game.currentMapType) .. ")")
end

local function beginTravel(game, smoke, area, resumeStep)
    check(AREAS[area], "invalid smoke destination " .. tostring(area))
    local state = flow(smoke)
    check(not story(game).panel, "map travel started while another story panel was open")
    if area == "forest" then state.visitedForest = true end
    state.travelTarget = area
    state.travelFrom = story(game).area
    state.timeBeforeTravel = story(game).timeMinutes
    state.resumeStep = resumeStep
    state.travelUseMouse = state.run == 2 and not state.mapMouseUsed
    if state.travelUseMouse then
        clickViewAction(game, "map")
        state.mapMouseUsed = true
    else
        key("m")
    end
    state.step = "travel_select"
end

local function chooseTravelRow(game, smoke)
    local state = flow(smoke)
    local mapPanel = panel(game, "map")
    local index = choiceIndex(mapPanel, {state.travelTarget})
    check(index, "world map did not show known destination " .. tostring(state.travelTarget))
    local expectedCost = TRAVEL_COST[state.travelFrom] and TRAVEL_COST[state.travelFrom][state.travelTarget]
    check(expectedCost ~= nil, "smoke attempted an un-authored travel edge")
    if mapPanel.travelCostMinutes ~= nil then
        check(mapPanel.travelCostMinutes == expectedCost,
            "map did not show the authored travel cost before destination confirmation")
    end
    local _, choice = findChoice(mapPanel, state.travelTarget)
    if choice and choice.travelCostMinutes ~= nil then
        check(choice.travelCostMinutes == expectedCost,
            "destination row displayed the wrong travel cost")
    end
    if not state.captured.world_map and not captured(smoke, "world_map") then return end
    if state.travelUseMouse then
        selectChoice(game, mapPanel, state.travelTarget, true)
    else
        local selected = mapPanel.selected or 1
        for _ = 1, math.abs(index - selected) do
            key(index < selected and "up" or "down")
        end
        key("enter")
    end
    state.travelUseMouse = false
    state.step = "travel_confirm"
end

local function finishTravel(game, smoke)
    local state = flow(smoke)
    if story(game).area == state.travelTarget then
        checkArea(game, state.travelTarget)
        local expectedCost = TRAVEL_COST[state.travelFrom] and TRAVEL_COST[state.travelFrom][state.travelTarget]
        check(story(game).timeMinutes == state.timeBeforeTravel + expectedCost,
            "world-map arrival did not advance exactly its displayed travel minutes")
        state.travelTarget = nil
        state.step = state.resumeStep
        return true
    end
    local current = story(game).panel
    check(current and current.kind == "map" and current.context == "travel_confirm" and
        current.destination == state.travelTarget,
        "destination selection did not open the matching travel confirmation panel")
    local expectedCost = TRAVEL_COST[state.travelFrom] and TRAVEL_COST[state.travelFrom][state.travelTarget]
    check(story(game).pendingTravelCostMinutes == nil,
        "travel time was committed before the player confirmed departure")
    local costLabel = expectedCost == 0 and "不耗时" or tostring(math.floor(expectedCost / 60)) .. "小时"
    check(panelText(current):find(costLabel, 1, true),
        "travel confirmation did not show its authored journey cost before departure")
    local index = findChoice(current, "travel_confirm")
    check(index, "world map did not offer travel_confirm after destination selection")
    selectChoice(game, current, "travel_confirm", false)
    state.step = "travel_arrive"
    return false
end

local function resetForRun(smoke, runIndex)
    local state = flow(smoke)
    state.run = runIndex
    state.survivor = runIndex == 1 and "sword" or "guard"
    state.branch = runIndex == 1 and "news_expired" or "timber_depart"
    state.step = "intro"
    state.waits = {}
    state.approachWait = 0
    state.interactionWait = 0
    state.interactionRetries = 0
    state.interacting = nil
    state.closeWait = 0
    state.playerId = nil
    state.travelTarget = nil
    state.travelFrom = nil
    state.resumeStep = nil
    state.timeBeforeTravel = nil
    state.bodyIndex = nil
    state.bodyEvidence = nil
    state.lastConvoyAction = nil
    state.convoyNoProgress = 0
    state.convoyCombatActions = 0
    state.wolfId = nil
    state.wolfRunId = nil
    state.wolfActions = 0
    state.wolfRouteActions = 0
    state.wolfRouteNoProgress = 0
    state.lastWolfBlockerAction = nil
    state.pendingWolfCapture = nil
    state.wolfEvents = nil
    state.wolfVictoryUntil = nil
    state.wolfSeen = nil
    state.recoveryActions = 0
    state.deathActions = 0
    state.deathSearchActions = 0
    state.deathSearchBlockedSteps = {}
    state.deathSearchNoProgress = 0
    state.lastDeathSearchMove = nil
    state.deathNoProgress = 0
    state.lastDeathCombatAction = nil
    state.enemyId = nil
    state.deathSeekTarget = nil
    state.lastDeathSearchPos = nil
    state.deathSummary = nil
    state.campCaptureQueued = false
    state.runCaptured = {}
    state.captureNext = nil
    state.runIndex = runIndex
    state.visitedForest = false
    state.introStartTime = nil
    state.mapMouseUsed = false
    state.lastLoggedStep = nil
    -- `captured` is intentionally smoke-global: it deduplicates shared image
    -- filenames across the restarted run; runCaptured resets per-run checks.
end

local function waitFrame(smoke, name, reason, limit)
    local state = flow(smoke)
    state.waits[name] = (state.waits[name] or 0) + 1
    check(state.waits[name] <= (limit or 300), reason)
    return false
end

local function verifySurvivor(game, smoke)
    local state = flow(smoke)
    local current = story(game)
    check(current.area == "village" and current.phase == "camp" and
        current.survivor == state.survivor,
        "survivor confirmation did not enter the playable Thorsby camp")
    check(current.panel == nil or (current.panel.kind == "dialogue" and
        current.panel.context == "omi_offer"),
        "survivor confirmation opened an unexpected first-camp panel")
    local id = playerId(game)
    local stats = id and game.world:getComponent(id, "Stats")
    local ability = id and game.world:getComponent(id, "Ability")
    check(stats and ability, "confirmed survivor lacks live ECS stats/abilities")
    if state.survivor == "sword" then
        check(stats.max.energy == 50 and ability.abilities.gs_step_slash == true,
            "sword survivor did not retain 50 energy and Greatsword starter capability")
    else
        check(stats.max.energy == 40 and ability.abilities.passive_strength == true,
            "guard survivor did not retain 40 energy and passive_strength")
        check((stats.computed and stats.computed.physicalDamageBonus or 0) >= 3 or
            (game.world:getComponent(id, "Buffs") or {}).activeBuffs.passive_strength_buff,
            "guard survivor did not receive the documented +3 physical damage passive")
    end
    state.playerId = id
    state.goldAtStart = current.gold or 0
    state.repAtStart = current.reputation or 0
    return id
end

local function checkVillageScene(game)
    local expected = {"omi", "elder", "smith", "carpenter", "fire"}
    for _, id in ipairs(expected) do
        check(findObject(game, id), "first camp scene lacks distinct story object " .. id)
    end
end

local function checkConvoyScene(game)
    local required = {"cart", "driver", "soldier1", "soldier2", "soldier3"}
    for _, id in ipairs(required) do
        check(findObject(game, id), "convoy scene is missing authored object " .. id)
    end
end

local function playerAbility(game, id)
    local ability = id and game.world:getComponent(id, "Ability")
    return ability
end

local function nearestLivingHostile(game, visibleOnly)
    local player = playerPosition(game)
    local fog = game:getSystem("FogOfWar")
    local best, bestDistance
    for _, result in ipairs(game.world:query({"Actor", "Position"})) do
        local actor = result.components.Actor
        local stats = game.world:getComponent(result.id, "Stats")
        local pos = result.components.Position
        if actor and actor.isBoss ~= true and stats and stats.current and stats.current.hp > 0
            and (not visibleOnly or not fog or fog:isVisible(pos.x, pos.y)) then
            local distance = math.max(math.abs(pos.x - player.x), math.abs(pos.y - player.y))
            if not bestDistance or distance < bestDistance then best, bestDistance = result.id, distance end
        end
    end
    return best, bestDistance
end

local function nearestHostile(game)
    return nearestLivingHostile(game, true)
end

local function bindWolfActions(game, smoke, wolfId)
    local state = flow(smoke)
    local bus = game.events or game.eventBus or (game.world and game.world.eventBus)
    check(bus and type(bus.on) == "function", "wolf smoke cannot observe real resolved AbilityUsed events")
    state.wolfEvents = {}
    bus:on("AbilityUsed", function(data)
        if not data or data.entity ~= wolfId then return end
        if data.abilityId == "wolf_howl" then
            state.wolfEvents.howl = (state.wolfEvents.howl or 0) + 1
            if not state.captured.wolf_howl then
                state.pendingWolfCapture = {name = "wolf_howl", threshold = 0.5}
            end
        elseif data.abilityId == "wolf_claw" or data.abilityId == "wolf_pounce" then
            state.wolfEvents.strike = (state.wolfEvents.strike or 0) + 1
            if not state.captured.wolf_strike then
                state.pendingWolfCapture = {name = "wolf_strike", threshold = 0.7}
            end
        end
    end)
end

local function findWolf(game)
    for _, result in ipairs(game.world:query({"Actor", "Position"})) do
        local actor = result.components.Actor
        if actor and (actor.prototypeId == "mad_blue_wolf" or actor.isBoss == true) then
            local stats = game.world:getComponent(result.id, "Stats")
            if stats and stats.current and stats.current.hp > 0 then return result.id end
        end
    end
    return nil
end

local function wolfVisible(game, pos)
    local fog = game:getSystem("FogOfWar")
    return not fog or fog:isVisible(pos.x, pos.y)
end

local function approachWolf(game, smoke, wolfPos)
    local input = game.inputSystem
    local map = game:getSystem("MapRenderer")
    local player = playerPosition(game)
    check(input and type(input.findPathToAdjacent) == "function" and map,
        "smoke lacks normal pathfinding toward the wolf's audible clue")
    check(game.currentMapType == "forest", "wolf approach attempted outside the active forest map")
    local entrance = map.entrancePos
    -- E is the automatic church passage; it is not a pathing waypoint.
    local pathMap = mapWithoutChurchEntrance(map)
    local path = input:findPathToAdjacent(
        player.x, player.y, wolfPos.x, wolfPos.y, playerId(game), pathMap)
    if not path or #path < 2 then return false end
    local nextTile = path[2]
    check(math.max(math.abs(nextTile.x - player.x), math.abs(nextTile.y - player.y)) == 1 and
        not map:isSolid(nextTile.x, nextTile.y),
        "wolf approach path did not yield one real adjacent move")
    check(not entrance or nextTile.x ~= entrance.x or nextTile.y ~= entrance.y,
        "wolf approach selected the automatic church passage instead of forest ground")
    local x, y = screenPointForTile(game, nextTile.x, nextTile.y)
    mouse(x, y)
    flow(smoke).wolfActions = (flow(smoke).wolfActions or 0) + 1
    return true
end

function StorySmoke.start(game, smoke)
    check(game.story and game.story.area == "village" and game.story.phase == "intro" and
        game.story.panel and game.story.panel.kind == "intro",
        "graphical smoke must start at the real Thorsby intro panel")
    check(type(StoryView.hitTest) == "function" and type(StoryView.target) == "function",
        "StoryView real mouse choice API is unavailable")
    RuntimeSmokeExtended.configure(game, smoke)
    smoke.storyFlow = {captured = {}, runIndex = 1}
    resetForRun(smoke, 1)
end

function StorySmoke.afterDraw(game, smoke)
    local state = flow(smoke)
    if smoke.phase ~= "story" then return end
    local pending = state.pendingWolfCapture
    if pending and not state.captured[pending.name] and not smoke.captureInFlight then
        local action = game.storyAction
        local isHowl = pending.name == "wolf_howl" and action and action.action == "howl"
        local isStrike = pending.name == "wolf_strike" and action and
            (action.action == "claw" or action.action == "pounce")
        local progress = action and action.duration and action.elapsed / action.duration or 0
        if (isHowl or isStrike) and progress >= pending.threshold and progress < 1 then
            state.captureNext = pending.name
        end
    end
    if state.captureNext then saveCapture(game, smoke) end
end

function StorySmoke.resume(game, smoke)
    local state = flow(smoke)
    check(smoke.phase == "story_resume", "technical regression handoff is not ready")
    local snapshot = smoke.storyPlayerSnapshot
    local id = playerId(game)
    local player = id and game.world:getComponent(id, "Player")
    local stats = id and game.world:getComponent(id, "Stats")
    local ability = id and game.world:getComponent(id, "Ability")
    local equipment = id and game.world:getComponent(id, "Equipment")
    local inventory = id and game.world:getComponent(id, "Inventory")
    local function itemCount(items)
        local count = 0
        for _ in pairs(items or {}) do count = count + 1 end
        return count
    end
    check(snapshot and snapshot.Player and snapshot.Stats and snapshot.Ability and
        snapshot.Equipment and snapshot.Inventory and player and stats and ability and equipment and inventory and
        stats.current.hp == snapshot.Stats.current.hp and
        player.skillPoints == snapshot.Player.skillPoints and
        ability.abilities.gs_heavy_cleave == snapshot.Ability.abilities.gs_heavy_cleave and
        equipment.slots.armor == snapshot.Equipment.slots.armor and
        inventory.nextKey == snapshot.Inventory.nextKey and
        itemCount(inventory.items) == itemCount(snapshot.Inventory.items),
        "technical UI/combat fixtures leaked stats, progression, armor, or items into the story run")
    smoke.phase = "story"
    state.technicalDone = true
    state.step = "after_carpenter_mark"
    state.approachWait = 0
end

function StorySmoke.afterUpdate(game, smoke)
    if smoke.captureInFlight then return end
    local state = flow(smoke)
    if state.pendingWolfCapture and not state.captured[state.pendingWolfCapture.name] then return end
    local current = story(game)
    local step = state.step
    if state.lastLoggedStep ~= step then
        print(string.format("Runtime smoke story run %d: %s", state.run, step))
        state.lastLoggedStep = step
    end

    if step == "intro" then
        check(current.area == "village" and current.phase == "intro", "smoke restart lost the Thorsby intro")
        state.introStartTime = state.introStartTime or game.storyClock
        local introElapsed = game.storyClock - state.introStartTime
        local intro = panel(game, "intro")
        check(findChoice(intro, "continue"), "intro panel did not offer the authored continue action")
        if introElapsed < 0.35 then
            waitFrame(smoke, "intro_present", "in-world prologue intro did not reach its first visual beat")
            return
        end
        if not captured(smoke, state.run == 1 and "prologue_intro" or "restart_intro") then return end
        if introElapsed < 1 then
            waitFrame(smoke, "intro_dispatch", "prologue call-and-response did not finish its one-second dispatch")
            return
        end
        key("enter")
        state.step = "selection"

    elseif step == "selection" then
        local selection = panel(game, "selection")
        check(selection.context == "survivor_selection",
            "identity selection panel lost its survivor_selection context")
        local swordIndex, sword = findChoice(selection, "sword")
        local guardIndex, guard = findChoice(selection, "guard")
        check(swordIndex and guardIndex and sword.label and guard.label and
            sword.detail and guard.detail,
            "survivor selection did not draw both labeled/detail-bearing choices")
        check(tostring(sword.detail):find("50", 1, true) and
            tostring(guard.detail):find("40", 1, true) and tostring(guard.detail):find("3", 1, true),
            "survivor details omit their authored energy/passive distinction")
        if not captured(smoke, state.run == 1 and "prologue_selection" or "restart_selection") then return end
        local selectedId = state.survivor
        if state.run == 2 then
            selectChoice(game, selection, selectedId, true)
        else
            local selected = selection.selected or 1
            local target = selectedId == "sword" and swordIndex or guardIndex
            for _ = 1, math.abs(target - selected) do key(target < selected and "up" or "down") end
            key("enter")
        end
        if current.panel and current.panel.kind == "selection" then
            local confirmIndex = findChoice(current.panel, "confirm_survivor")
            if confirmIndex then
                selectChoice(game, current.panel, "confirm_survivor", state.run == 2)
            else
                key("enter")
            end
        end
        state.step = "camp"

    elseif step == "camp" then
        if current.phase == "camp" then
            verifySurvivor(game, smoke)
            checkVillageScene(game)
            state.carverStart = findObject(game, "carpenter")
            state.carpenterStart = {x = state.carverStart.x, y = state.carverStart.y}
            state.step = "camp_offer"
        else
            waitFrame(smoke, "camp", "survivor confirmation did not render the live camp")
        end

    elseif step == "camp_offer" then
        check(current.phase == "camp", "initial Omi offer changed the prologue phase")
        if current.panel then
            check(current.panel.kind == "dialogue" and current.panel.context == "omi_offer" and
                findChoice(current.panel, "camp_leave"),
                "survivor confirmation did not show the three-day invitation before free exploration")
            selectChoice(game, current.panel, "camp_leave", false)
            state.step = "camp_offer_closed"
        else
            state.step = "camp_offer_closed"
        end
    elseif step == "camp_offer_closed" then
        if current.panel then waitFrame(smoke, "camp_offer_closed", "Omi's offer did not close")
        elseif not state.campCaptureQueued then
            captureNext(smoke, "camp_village")
            state.campCaptureQueued = true
            state.step = "camp_draw"
        else
            state.step = state.run == 1 and "elder_interact" or "carpenter_interact"
        end
    elseif step == "camp_draw" then
        if not state.captured.camp_village then return end
        state.step = state.run == 1 and "elder_interact" or "carpenter_interact"

    elseif step == "elder_interact" then
        interactWith(game, smoke, "elder", "elder_panel")
    elseif step == "elder_panel" then
        if waitForInteraction(game, smoke, nil, "elder_interact") then
            check(panel(game).kind == "dialogue", "village elder did not open a conversation")
            selectChoice(game, panel(game), "elder_wood", true)
            check(current.jobStatus == "requested",
                "elder did not start the first village job before the carpenter's map mark")
            state.step = "elder_close"
        end
    elseif step == "elder_close" then
        if current.panel then closePanel(smoke) else state.step = "carpenter_interact" end

    elseif step == "carpenter_interact" then
        interactWith(game, smoke, "carpenter", "carpenter_panel")
    elseif step == "carpenter_panel" then
        if waitForInteraction(game, smoke, "dialogue", "carpenter_interact") then
            if state.run == 2 then
                check(current.jobStatus == "requested",
                    "going straight to the carpenter did not start the same first village job")
            end
            if not captured(smoke, "carpenter_conversation") then return end
            local idx = findChoice(panel(game), "carpenter_map")
            check(idx, "carpenter conversation did not offer the authored map request")
            selectChoice(game, panel(game), "carpenter_map", state.run == 1)
            state.step = "carpenter_marked"
        end
    elseif step == "carpenter_marked" then
        check(current.jobStatus == "marked", "carpenter did not mark the convoy route")
        check(current.panel == nil or current.panel.kind == "map" or current.panel.kind == "dialogue",
            "carpenter map request opened an unexpected panel")
        if current.panel then closePanel(smoke) else state.step = "after_carpenter_mark" end
    elseif step == "after_carpenter_mark" then
        check(current.jobStatus == "marked", "first village job/map mark was not retained")
        if state.run == 2 then clickViewAction(game, "map") else key("m") end
        state.step = "map_panel"

    elseif step == "map_panel" then
        local mapPanel = panel(game, "map")
        local convoyIndex, convoyChoice = findChoice(mapPanel, "convoy")
        check(convoyIndex and convoyChoice.travelCostMinutes == 180 and
            convoyChoice.detail:find("3格", 1, true) and convoyChoice.detail:find("3小时", 1, true),
            "marked route did not show the three-cell road and its three-hour journey cost")
        if not captured(smoke, "world_map") then return end
        key("escape")
        state.step = "journal_open"
    elseif step == "journal_open" then
        check(not current.panel, "map did not close before journal input")
        if state.run == 2 then clickViewAction(game, "journal") else key("j") end
        state.step = "journal_panel"
    elseif step == "journal_panel" then
        local journal = panel(game, "journal")
        local text = panelText(journal)
        check(#text > 0 and (text:find("木料", 1, true) or text:find("carpenter", 1, true) or
            text:find("erlenbach", 1, true)), "journal omitted the carpenter's independent timber request")
        check(text:find("期限", 1, true) or text:find("三天", 1, true),
            "journal did not track Omi's invitation independently from the timber request")
        check(current.wolfTrailKnown == false and
            not text:find("狼", 1, true) and not text:find("wolf", 1, true),
            "journal revealed the wolf before the player inspected the claw-mark evidence")
        if not captured(smoke, "story_journal") then return end
        key("escape")
        state.step = "technical_start"
    elseif step == "technical_start" then
        if current.panel then waitFrame(smoke, "journal_close", "journal did not close")
        elseif state.run == 1 and not state.technicalDone then
            check(game.gameState == "playing" and playerId(game), "technical regression did not start in live camp")
            state.technicalStarted = true
            smoke.phase = "post_setup"
        else
            state.step = "convoy_travel_start"
        end

    elseif step == "convoy_travel_start" then
        beginTravel(game, smoke, "convoy", "convoy_arrived")
    elseif step == "travel_select" then
        chooseTravelRow(game, smoke)
    elseif step == "travel_confirm" then
        if finishTravel(game, smoke) then return end
    elseif step == "travel_arrive" then
        if story(game).area == state.travelTarget then
            checkArea(game, state.travelTarget)
            local expectedCost = TRAVEL_COST[state.travelFrom] and TRAVEL_COST[state.travelFrom][state.travelTarget]
            check(story(game).timeMinutes == state.timeBeforeTravel + expectedCost,
                "world-map arrival did not advance exactly its displayed travel minutes")
            state.step = state.resumeStep
            state.travelTarget = nil
            return
        end
        waitFrame(smoke, "travel_arrive_" .. tostring(state.travelTarget),
            "confirmed world-map travel did not arrive through Runtime")

    elseif step == "convoy_arrived" then
        checkArea(game, "convoy")
        checkConvoyScene(game)
        captureNext(smoke, "convoy_scene")
        state.convoyKillsBefore = game.enemiesKilled or 0
        state.convoyCombatActions = 0
        state.step = "convoy_clear"

    elseif step == "convoy_clear" then
        check(game.gameState == "playing", "player died while clearing the convoy scene")
        local hostileId = nearestHostile(game)
        if not hostileId then
            local expectedKills = 4
            check((game.enemiesKilled or 0) - state.convoyKillsBefore >= expectedKills,
                "convoy scene did not clear enough real hostile souls before close inspection")
            state.bodyIndex = 1
            state.step = "body_interact"
        else
            local enemyPos = position(game, hostileId)
            local playerPos = playerPosition(game)
            local input = game.inputSystem
            local movement = game.world:getComponent(playerId(game), "PositionTween")
            if not canAct(game) or (movement and movement.active) or
                (input and input.autoMoveActive) then
                waitFrame(smoke, "convoy_hostile_turn", "convoy defense did not settle after a real action")
            else
                local previous = state.lastConvoyAction
                if previous then
                    local previousPos = position(game, previous.id)
                    local previousStats = game.world:getComponent(previous.id, "Stats")
                    local hpNow = previousStats and previousStats.current and previousStats.current.hp or 0
                    local moved = playerPos.x ~= previous.playerX or playerPos.y ~= previous.playerY
                        or (previousPos and
                            (previousPos.x ~= previous.enemyX or previousPos.y ~= previous.enemyY))
                    if hpNow >= previous.enemyHp and previousPos and not moved then
                        state.convoyNoProgress = (state.convoyNoProgress or 0) + 1
                        check(state.convoyNoProgress <= 2,
                            "real click made no progress against a visible convoy soul twice")
                    else
                        state.convoyNoProgress = 0
                    end
                    state.lastConvoyAction = nil
                end
                check(enemyPos, "visible convoy soul disappeared without a recorded gameplay kill")
                local enemyStats = game.world:getComponent(hostileId, "Stats")
                state.lastConvoyAction = {
                    id = hostileId,
                    enemyHp = enemyStats and enemyStats.current and enemyStats.current.hp or 0,
                    enemyX = enemyPos.x, enemyY = enemyPos.y,
                    playerX = playerPos.x, playerY = playerPos.y,
                }
                local x, y = screenPointForTile(game, enemyPos.x, enemyPos.y)
                mouse(x, y)
                state.convoyCombatActions = state.convoyCombatActions + 1
                check(state.convoyCombatActions <= 24,
                    "visible convoy souls exceeded the bounded real-click defense action budget")
            end
        end

    elseif step == "body_interact" then
        local id = BODY_IDS[state.bodyIndex]
        if not id then state.step = "cart_interact"
        else interactWith(game, smoke, id, "body_panel") end
    elseif step == "body_panel" then
        if waitForInteraction(game, smoke, nil, "body_interact") then
            local body = panel(game)
            check(body.kind == "inspect" or body.kind == "dialogue",
                "convoy body inspection did not open an inspect/conversation panel")
            local text = panelText(body)
            check(#text > 0, "convoy body inspection had no authored evidence")
            state.bodyEvidence = state.bodyEvidence or {}
            state.bodyEvidence[BODY_IDS[state.bodyIndex]] = text
            if state.bodyIndex == 1 then
                check(text:find("爪", 1, true) or text:find("抓", 1, true) or
                    current.wolfTrailKnown == true,
                    "first soldier inspection omitted the authored claw-mark clue")
                check(current.wolfTrailKnown == true,
                    "inspecting soldiers did not reveal the eastward wolf trail")
            elseif state.bodyIndex == #BODY_IDS then
                check(state.bodyEvidence.soldier1 ~= text,
                    "driver inspection did not distinguish the driver from the soldier escort")
            end
            if not captured(smoke, "convoy_inspection") then return end
            closePanel(smoke)
            state.step = "body_close"
        end
    elseif step == "body_close" then
        if not current.panel then
            state.bodyIndex = state.bodyIndex + 1
            state.approachWait = 0
            state.step = "body_interact"
        else
            waitFrame(smoke, "body_close", "body inspection did not close")
        end

    elseif step == "cart_interact" then
        interactWith(game, smoke, "cart", "cart_panel")
    elseif step == "cart_panel" then
        if waitForInteraction(game, smoke, nil, "cart_interact") then
            check(panel(game).kind == "dialogue" or panel(game).kind == "inspect",
                "cart did not open an authored interaction panel")
            check(findChoice(panel(game), "cart_inspect"), "cart did not offer a separate inspect action")
            if not captured(smoke, "cart_inspection") then return end
            selectChoice(game, panel(game), "cart_inspect", false)
            state.step = "cart_inspected"
        end
    elseif step == "cart_inspected" then
        check(current.shipmentFound == true, "cart inspection did not establish the missing shipment")
        if current.panel and choiceIndex(current.panel, {"timber_take", "timber_leave"}) then
            state.step = "timber_choice"
        elseif current.panel then
            closePanel(smoke)
            state.step = "cart_close"
        else
            state.step = "cart_reopen"
        end
    elseif step == "cart_close" then
        if not current.panel then state.step = "cart_reopen"
        else waitFrame(smoke, "cart_close", "cart inspect panel did not close") end
    elseif step == "cart_reopen" then
        if current.panel then waitFrame(smoke, "cart_reopen", "cart was reopened before its inspection closed")
        else interactWith(game, smoke, "cart", "cart_second_panel") end
    elseif step == "cart_second_panel" then
        if waitForInteraction(game, smoke, nil, "cart_reopen") then
            state.step = "timber_choice"
        end
    elseif step == "timber_choice" then
        local desired = state.run == 1 and "timber_leave" or "timber_take"
        local choicePanel = panel(game)
        check(findChoice(choicePanel, desired), "cart did not offer the selected separate timber outcome")
        selectChoice(game, choicePanel, desired, state.run == 1)
        state.step = "timber_chosen"
    elseif step == "timber_chosen" then
        check(current.shipmentFound == true, "cart evidence was lost after choosing timber")
        check(current.timberTaken == (state.run == 2),
            "timber take/leave outcome did not match the selected branch")
        if current.panel then closePanel(smoke) else state.step = "cart_done" end
    elseif step == "cart_done" then
        if current.panel then waitFrame(smoke, "cart_done", "cart choice panel did not close")
        else beginTravel(game, smoke, "village", "village_report_arrived") end

    elseif step == "village_report_arrived" then
        checkArea(game, "village")
        checkVillageScene(game)
        state.goldBeforeReport = current.gold or 0
        state.repBeforeReport = current.reputation or 0
        state.step = "report_interact"
    elseif step == "report_interact" then
        interactWith(game, smoke, "carpenter", "report_panel")
    elseif step == "report_panel" then
        if waitForInteraction(game, smoke, "dialogue", "report_interact") then
            if not captured(smoke, "carpenter_report") then return end
            local id = state.run == 1 and "report_scene" or "report_done"
            check(findChoice(panel(game), id), "carpenter did not offer the matching convoy report")
            selectChoice(game, panel(game), id, state.run == 1)
            state.step = state.run == 1 and "report_scene_selected" or "report_reward_check"
        end
    elseif step == "report_scene_selected" then
        check(current.convoyReported ~= true,
            "report_scene awarded the news branch before report_done confirmation")
        check(current.panel, "report_scene did not open the report confirmation")
        check(findChoice(current.panel, "report_done"), "news report did not offer report_done confirmation")
        selectChoice(game, current.panel, "report_done", false)
        state.step = "report_reward_check"
    elseif step == "report_reward_check" then
        if state.run == 1 then
            check(current.convoyReported == true and current.timberHandedIn ~= true,
                "news-only report did not retain its mutually exclusive outcome")
            check(current.timberStatus == "reported" and current.jobStatus == "reported_news" and
                current.wolfDefeated ~= true,
                "news-only report was not complete before any wolf encounter")
            check((current.gold or 0) == state.goldBeforeReport + 50 and
                (current.reputation or 0) == state.repBeforeReport + 50,
                "news-only report reward was not exactly +50 G/+50 reputation")
        else
            check(current.timberHandedIn == true and current.convoyReported ~= true,
                "recovered timber hand-in did not remain mutually exclusive from news-only")
            check(current.timberStatus == "handed_in" and current.jobStatus == "reported_timber",
                "timber report did not set its independent delivery status")
            check((current.gold or 0) == state.goldBeforeReport + 200 and
                (current.reputation or 0) == state.repBeforeReport + 150,
                "timber hand-in reward was not exactly +200 G/+150 reputation")
        end
        check(not current.building, "building started before a post-report village return")
        state.rewardGold, state.rewardRep = current.gold, current.reputation
        if current.panel then closePanel(smoke) else state.step = "report_close" end
    elseif step == "report_close" then
        if current.panel then waitFrame(smoke, "report_close", "carpenter report panel did not close")
        else state.delayCycle = 0; state.step = "delay_leave" end

    elseif step == "delay_leave" then
        if current.area == "village" then
            local target = state.delayCycle == 0 and "convoy" or "convoy"
            beginTravel(game, smoke, target, "delay_arrived_convoy")
        else checkArea(game, "village") end
    elseif step == "delay_arrived_convoy" then
        checkArea(game, "convoy")
        beginTravel(game, smoke, "village", "delay_returned")
    elseif step == "delay_returned" then
        checkArea(game, "village")
        state.delayCycle = state.delayCycle + 1
        if state.run == 1 and state.delayCycle == 1 then
            check(not current.building, "no-timber branch rebuilt on its first post-report village return")
            check((current.gold or 0) == state.rewardGold and
                (current.reputation or 0) == state.rewardRep,
                "revisiting the village duplicated the news-only reward")
            state.step = "delay_leave"
        else
            check(current.building == true,
                state.run == 1 and "news-only branch failed to rebuild on its second return" or
                    "timber hand-in failed to rebuild on its first return")
            check(current.jobStatus == "building",
                "village-return counter did not advance the timber job into construction")
            check((current.gold or 0) == state.rewardGold and
                (current.reputation or 0) == state.rewardRep,
                "rebuilding visit duplicated the carpenter's reward")
            local carpenter = findObject(game, "carpenter")
            local worksite = findObject(game, "worksite")
            check(carpenter and worksite and worksite.art == "frame",
                "building state did not raise the authored timber frame on the ruined-house footprint")
            check(carpenter.x ~= state.carpenterStart.x or carpenter.y ~= state.carpenterStart.y,
                "carpenter did not move from the fire to the rebuilding site")
            captureNext(smoke, "rebuilding")
            state.step = "axe_interact"
        end
    elseif step == "axe_interact" then
        interactWith(game, smoke, "carpenter", "axe_panel")
    elseif step == "axe_panel" then
        if waitForInteraction(game, smoke, "dialogue", "axe_interact") then
            check(findChoice(panel(game), "axe_referral"), "carpenter did not refer the player to the blacksmith")
            selectChoice(game, panel(game), "axe_referral", false)
            state.step = "axe_close"
        end
    elseif step == "axe_close" then
        if current.panel then closePanel(smoke) else state.step = "smith_interact" end
    elseif step == "smith_interact" then
        interactWith(game, smoke, "smith", "smith_panel")
    elseif step == "smith_panel" then
        if waitForInteraction(game, smoke, "dialogue", "smith_interact") then
            check(#panelText(panel(game)) > 0, "blacksmith referral conversation had no authored content")
            if current.panel then
                closePanel(smoke)
                state.step = "smith_close"
            else
                state.step = state.run == 1 and "wolf_recover" or "omi_interact"
            end
        end
    elseif step == "smith_close" then
        if current.panel then closePanel(smoke)
        else state.step = state.run == 1 and "wolf_recover" or "omi_interact" end

    elseif step == "wolf_recover" then
        recoverAtVillage(game, smoke, "wolf_travel_start")
    elseif step == "wolf_travel_start" then
        beginTravel(game, smoke, "convoy", "wolf_convoy_arrived")
    elseif step == "wolf_convoy_arrived" then
        checkArea(game, "convoy")
        beginTravel(game, smoke, "forest", "wolf_arrived")
    elseif step == "wolf_arrived" then
        checkArea(game, "forest")
        check(current.wolfTrailKnown == true, "soldier claw marks did not unlock the eastern wolf trail")
        local wolfId = findWolf(game)
        check(wolfId, "forest one cell east of the convoy did not contain its authored living wolf")
        state.wolfId = wolfId
        state.wolfRunId = game.runId
        bindWolfActions(game, smoke, wolfId)
        state.step = "wolf_fight"

    elseif step == "wolf_fight" then
        local wolfPos = position(game, state.wolfId)
        if game.gameState == "playing" and game.bossDefeated == true and not wolfPos then
            check(current.wolfDefeated == true, "gameplay wolf death did not update the authored story outcome")
            check(type(game.storyVictoryUntil) == "number" and
                type(game.storyClock) == "number" and game.storyVictoryUntil > game.storyClock,
                "real boss death did not show its live nonterminal story-victory banner")
            check(state.wolfSeen == true, "wolf was defeated without entering ordinary visible range")
            check(state.wolfEvents and state.wolfEvents.howl and state.wolfEvents.strike,
                "wolf did not use both its real howl and a real strike before defeat")
            captureNext(smoke, "wolf_victory")
            state.wolfVictoryUntil = game.storyVictoryUntil
            state.step = "wolf_continue"
        elseif game.gameState == "gameover" then
            error("sword survivor died before completing the real wolf encounter")
        elseif game.gameState ~= "playing" then
            error("real optional wolf encounter unexpectedly entered terminal state " .. tostring(game.gameState))
        else
            check(game.currentMapType == "forest" and current.area == "forest",
                "Wolf encounter input ran after the player left the active forest map")
            local wolfActor = game.world:getComponent(state.wolfId, "Actor")
            check(wolfActor and wolfActor.prototypeId == "mad_blue_wolf",
                "Wolf fight target ID became stale after an area transition")
            local playerPos = playerPosition(game)
            if not wolfPos then
                waitFrame(smoke, "wolf_death", "wolf left the world without a gameplay victory")
            elseif not canAct(game) or (game.world:getComponent(state.playerId, "PositionTween") or {}).active then
                waitFrame(smoke, "wolf_turn", "player/enemy turn did not settle during the real wolf fight")
            else
                local distance = math.max(math.abs(wolfPos.x - playerPos.x), math.abs(wolfPos.y - playerPos.y))
                local buffs = game.world:getComponent(state.playerId, "Buffs")
                local activeBuffs = buffs and buffs.activeBuffs or {}
                if activeBuffs.stunned or activeBuffs.confused then
                    key("space")
                    state.wolfActions = (state.wolfActions or 0) + 1
                elseif not wolfVisible(game, wolfPos) then
                    local previous = state.lastWolfBlockerAction
                    if previous then
                        local previousPos = position(game, previous.id)
                        local previousStats = game.world:getComponent(previous.id, "Stats")
                        local hpNow = previousStats and previousStats.current and previousStats.current.hp or 0
                        local moved = playerPos.x ~= previous.playerX or playerPos.y ~= previous.playerY
                            or (previousPos and
                                (previousPos.x ~= previous.enemyX or previousPos.y ~= previous.enemyY))
                        if hpNow >= previous.enemyHp and previousPos and not moved then
                            state.wolfRouteNoProgress = (state.wolfRouteNoProgress or 0) + 1
                            check(state.wolfRouteNoProgress <= 2,
                                "real clicks made no progress against visible forest route blockers twice")
                        else
                            state.wolfRouteNoProgress = 0
                        end
                        state.lastWolfBlockerAction = nil
                    end
                    if not approachWolf(game, smoke, wolfPos) then
                        local blockerId = nearestHostile(game)
                        local blockerPos = blockerId and position(game, blockerId)
                        check(blockerId and blockerPos,
                            string.format("no forest path to the live wolf and no visible blocker can be fought; player=%d,%d wolf=%d,%d entrance=%s",
                                playerPos.x, playerPos.y, wolfPos.x, wolfPos.y,
                                game:getSystem("MapRenderer").entrancePos and
                                    (game:getSystem("MapRenderer").entrancePos.x .. "," ..
                                        game:getSystem("MapRenderer").entrancePos.y) or "none"))
                        local blockerStats = game.world:getComponent(blockerId, "Stats")
                        state.lastWolfBlockerAction = {
                            id = blockerId,
                            enemyHp = blockerStats and blockerStats.current and blockerStats.current.hp or 0,
                            enemyX = blockerPos.x, enemyY = blockerPos.y,
                            playerX = playerPos.x, playerY = playerPos.y,
                        }
                        local x, y = screenPointForTile(game, blockerPos.x, blockerPos.y)
                        mouse(x, y)
                        state.wolfActions = (state.wolfActions or 0) + 1
                        state.wolfRouteActions = (state.wolfRouteActions or 0) + 1
                        check(state.wolfRouteActions <= 24,
                            "visible forest path blockers exceeded the bounded real-click action budget")
                    end
                else
                    local visible = game.visibleBoss
                    local visibleId = type(visible) == "table" and
                        (visible.entity or visible.id or visible.entityId) or visible
                    check(visibleId == state.wolfId,
                        "visible wolf did not resolve as the real HUD boss target")
                    state.wolfSeen = true
                    local ability = playerAbility(game, state.playerId)
                    local heavy = ability and ability.abilities.gs_heavy_cleave and
                        game.ruleEngine:canUse(state.playerId, "gs_heavy_cleave")
                    if distance == 1 and heavy then
                        key("3")
                        check(game.inputSystem.aimMode, "real Greatsword Heavy Cleave did not enter mouse aim mode")
                    end
                    local x, y = screenPointForTile(game, wolfPos.x, wolfPos.y)
                    mouse(x, y)
                    state.wolfActions = (state.wolfActions or 0) + 1
                end
                check(state.wolfActions < 90, "wolf gameplay encounter exceeded its action guard")
            end
        end
    elseif step == "wolf_continue" then
        check(game.gameState == "playing" and game.bossDefeated == true and
            game.runId == state.wolfRunId and current.wolfDefeated == true,
            "real Wolf defeat did not continue the same nonterminal story run")
        check(game.storyVictoryUntil == state.wolfVictoryUntil and
            game.storyVictoryUntil > game.storyClock,
            "story-victory banner expired before the player continued ordinary gameplay")
        state.step = "wolf_return_start"
    elseif step == "wolf_return_start" then
        beginTravel(game, smoke, "convoy", "wolf_return_convoy")
    elseif step == "wolf_return_convoy" then
        checkArea(game, "convoy")
        beginTravel(game, smoke, "village", "wolf_return_village")
    elseif step == "wolf_return_village" then
        checkArea(game, "village")
        check(current.wolfTrailKnown == true and current.timberHandedIn ~= true,
            "wolf victory corrupted the independent news-only timber outcome")
        state.step = "wolf_recover_after"
    elseif step == "wolf_recover_after" then
        recoverAtVillage(game, smoke, "rest_start")

    elseif step == "rest_start" then
        check(current.area == "village" and current.timeMinutes <= current.deadlineMinutes,
            "fire rest began outside Thorsby or after the deadline")
        if current.timeMinutes >= current.deadlineMinutes then
            state.step = "expiry_check"
        else
            interactWith(game, smoke, "fire", "fire_panel")
        end
    elseif step == "fire_panel" then
        if waitForInteraction(game, smoke, "dialogue", "rest_start") then
            check(findChoice(panel(game), "rest_confirm"), "campfire did not offer explicit eight-hour rest confirmation")
            local nextTime = current.timeMinutes + 480
            if nextTime >= current.deadlineMinutes then
                local warning = panelText(panel(game))
                check(warning:find("4320", 1, true) or warning:find("72", 1, true) or
                    warning:find("三天", 1, true) or
                    warning:find("期限", 1, true),
                    "deadline-crossing fire confirmation did not warn about Omi's three-day invitation")
            end
            state.timeBeforeRest = current.timeMinutes
            selectChoice(game, panel(game), "rest_confirm", true)
            state.step = "rest_completed"
        end
    elseif step == "rest_completed" then
        check(current.timeMinutes == state.timeBeforeRest + 480,
            "confirmed campfire rest did not advance exactly 480 world-minutes")
        if current.timeMinutes >= current.deadlineMinutes then
            state.step = "expiry_check"
        else
            if current.panel then closePanel(smoke) else state.step = "rest_start" end
        end
    elseif step == "expiry_check" then
        check(current.timeMinutes >= current.deadlineMinutes and current.invitationStatus == "missed" and
            current.omiPresent == false and current.noteAvailable == true and current.omiAtChurch == true,
            "three-day invitation expiry did not leave Omi's note and church meeting")
        state.step = "note_interact"
    elseif step == "note_interact" then
        interactWith(game, smoke, "note", "note_panel")
    elseif step == "note_panel" then
        if waitForInteraction(game, smoke, "note", "note_interact") then
            check(findChoice(panel(game), "note_read"), "Omi's discoverable table note has no read action")
            if not captured(smoke, "omi_note") then return end
            selectChoice(game, panel(game), "note_read", true)
            state.step = "note_read"
        end
    elseif step == "note_read" then
        check(current.noteRead == true and current.noteAvailable == true,
            "real note_read choice did not record the persistent note")
        if current.panel then closePanel(smoke) else state.step = "forest_travel_start" end
    elseif step == "forest_travel_start" then
        if current.panel then closePanel(smoke)
        else beginTravel(game, smoke, "forest", "forest_church_arrived") end
    elseif step == "forest_church_arrived" then
        checkArea(game, "forest")
        state.step = "church_travel_start"
    elseif step == "church_travel_start" then
        beginTravel(game, smoke, "church", "church_arrived")
    elseif step == "church_arrived" then
        checkArea(game, "church")
        check(current.omiAtChurch == true, "expired Omi was not present at the church")
        captureNext(smoke, "church_scene")
        state.step = "church_omi_interact"
    elseif step == "church_omi_interact" then
        interactWith(game, smoke, "omi", "church_omi_panel")
    elseif step == "church_omi_panel" then
        if waitForInteraction(game, smoke, nil, "church_omi_interact") then
            check(findChoice(panel(game), "church_meet"), "church Omi encounter did not offer church_meet")
            if not captured(smoke, "church_meeting") then return end
            selectChoice(game, panel(game), "church_meet", false)
            state.step = "church_reunion"
        end
    elseif step == "church_reunion" then
        check(current.churchReunion == true and current.invitationStatus == "reunited" and
            current.omiAtChurch == true,
            "church_meet did not reunite the expired invitation branch")
        if current.panel then closePanel(smoke) else state.step = "death_forest_start" end
    elseif step == "death_forest_start" then
        if current.panel then closePanel(smoke)
        else
            checkArea(game, "church")
            local map = game:getSystem("MapRenderer")
            local exit = map and map.exitPos
            check(exit, "church passage exit tile is unavailable")
            if not canAct(game) or (game.inputSystem and game.inputSystem.autoMoveActive) then
                waitFrame(smoke, "church_exit", "church passage movement did not settle")
            else
                local x, y = screenPointForTile(game, exit.x, exit.y)
                mouse(x, y)
                state.step = "death_forest_arrived"
            end
        end
    elseif step == "death_forest_arrived" then
        if current.area == "forest" then
            checkArea(game, "forest")
            check(current.wolfDefeated == true and not findWolf(game),
                "church passage restored a defeated wolf after the real fight")
            state.enemyId = nearestHostile(game)
            state.deathActions = 0
            if state.enemyId then
                state.step = "death_combat"
            else
                state.deathSeekTarget = nearestLivingHostile(game, false)
                check(state.deathSeekTarget,
                    "forest had no living non-boss actor remaining for the real gameplay death/restart check")
                state.deathSearchActions = 0
                state.deathSearchBlockedSteps = {}
                state.deathSearchNoProgress = 0
                state.step = "death_seek_enemy"
            end
        else
            waitFrame(smoke, "church_exit_arrival", "real movement did not use the free church passage")
        end
    elseif step == "death_seek_enemy" then
        checkArea(game, "forest")
        local visibleId = nearestHostile(game)
        if visibleId then
            state.enemyId = visibleId
            state.step = "death_combat"
        else
            state.deathSeekTarget = nearestLivingHostile(game, false)
            check(state.deathSeekTarget,
                "all standard forest enemies disappeared before the real death check")
            local movement = game.world:getComponent(playerId(game), "PositionTween")
            local input = game.inputSystem
            if not canAct(game) or (movement and movement.active) or
                (input and input.autoMoveActive) then
                waitFrame(smoke, "death_seek_turn", "forest exploration turn did not settle")
            else
                local previous = state.lastDeathSearchMove
                if previous then
                    local playerPos = playerPosition(game)
                    if playerPos.x == previous.fromX and playerPos.y == previous.fromY then
                        local blocked = previous.targetX .. "," .. previous.targetY
                        state.deathSearchBlockedSteps[blocked] = true
                        state.deathSearchNoProgress = (state.deathSearchNoProgress or 0) + 1
                        check(state.deathSearchNoProgress <= 6,
                            "legal forest exploration made no progress on six real adjacent clicks")
                    else
                        state.deathSearchNoProgress = 0
                        state.deathSearchBlockedSteps = {}
                    end
                    state.lastDeathSearchMove = nil
                end
                exploreForestInteriorOneStep(game, smoke)
            end
        end
    elseif step == "death_combat" then
        if game.gameState == "gameover" then
            check(#game.world:query({"Player"}) == 0,
                "real death did not remove the Player component")
            check(game.runSummary and game.runSummary.gameState == "gameover" and
                game.runSummary.turnsSurvived > 0 and game.runSummary.bossDefeated == true,
                "real forest death did not preserve the same run's boss-aware lifecycle summary")
            state.deathSummary = game.runSummary
            captureNext(smoke, "death")
            state.step = "death_restart"
        else
            local enemyPos = position(game, state.enemyId)
            local playerPos = playerPosition(game)
            local enemyStats = game.world:getComponent(state.enemyId, "Stats")
            local fog = game:getSystem("FogOfWar")
            local liveAndVisible = enemyPos and enemyStats and enemyStats.current and
                enemyStats.current.hp > 0 and (not fog or fog:isVisible(enemyPos.x, enemyPos.y))
            if not liveAndVisible then
                state.enemyId = nearestHostile(game)
                if not state.enemyId then
                    state.deathSeekTarget = nearestLivingHostile(game, false)
                    check(state.deathSeekTarget,
                        "no living standard forest actor remained to complete the real death check")
                    state.step = "death_seek_enemy"
                end
            elseif not canAct(game) or
                (game.world:getComponent(playerId(game), "PositionTween") or {}).active then
                waitFrame(smoke, "death_turn", "forest turn did not settle during genuine death check")
            else
                local previous = state.lastDeathCombatAction
                if previous then
                    local oldEnemyPos = position(game, previous.enemyId)
                    local oldEnemyStats = game.world:getComponent(previous.enemyId, "Stats")
                    local enemyHp = oldEnemyStats and oldEnemyStats.current and oldEnemyStats.current.hp or 0
                    local playerStats = game.world:getComponent(playerId(game), "Stats")
                    local playerHp = playerStats and playerStats.current and playerStats.current.hp or 0
                    local moved = playerPos.x ~= previous.playerX or playerPos.y ~= previous.playerY
                        or (oldEnemyPos and
                            (oldEnemyPos.x ~= previous.enemyX or oldEnemyPos.y ~= previous.enemyY))
                    if state.enemyId ~= previous.enemyId or not oldEnemyPos or enemyHp < previous.enemyHp
                        or playerHp < previous.playerHp or moved then
                        state.deathNoProgress = 0
                    else
                        state.deathNoProgress = (state.deathNoProgress or 0) + 1
                        check(state.deathNoProgress <= 12,
                            "real forest death actions made no health, movement, or target progress 12 times")
                    end
                    state.lastDeathCombatAction = nil
                end
                local distance = math.max(math.abs(enemyPos.x - playerPos.x), math.abs(enemyPos.y - playerPos.y))
                local playerStats = game.world:getComponent(playerId(game), "Stats")
                state.lastDeathCombatAction = {
                    enemyId = state.enemyId,
                    enemyHp = enemyStats.current.hp,
                    enemyX = enemyPos.x, enemyY = enemyPos.y,
                    playerX = playerPos.x, playerY = playerPos.y,
                    playerHp = playerStats and playerStats.current and playerStats.current.hp or 0,
                }
                if distance > 1 then
                    local x, y = screenPointForTile(game, enemyPos.x, enemyPos.y)
                    mouse(x, y)
                else
                    key("space")
                end
                state.deathActions = state.deathActions + 1
                check(state.deathActions <= 180,
                    "real forest attackers did not end the run within the 180-action gameplay death guard")
            end
        end
    elseif step == "death_restart" then
        if game.gameState == "gameover" and not smoke.captureInFlight then
            check(game.runSummary ~= nil, "run lifecycle did not publish the genuine death summary")
            local oldWorld, oldRunId, oldStory = game.world, game.runId, current
            key("r")
            check(game.gameState == "playing" and game.world ~= oldWorld and game.runId ~= oldRunId and
                game.story ~= oldStory and game.story.area == "village" and game.story.phase == "intro" and
                game.story.panel and game.story.panel.kind == "intro" and not playerId(game),
                "R after genuine death did not create a fresh Thorsby run through RunLifecycle")
            resetForRun(smoke, 2)
            state.technicalDone = true
        else
            waitFrame(smoke, "death_restart", "death frame/capture was not presented before R", 180)
        end

    elseif step == "omi_interact" then
        check(current.area == "village" and current.timeMinutes < current.deadlineMinutes and
            current.omiPresent == true,
            "in-time invitation path did not reach Omi before the deadline")
        interactWith(game, smoke, "omi", "omi_panel")
    elseif step == "omi_panel" then
        if waitForInteraction(game, smoke, "dialogue", "omi_interact") then
            check(findChoice(panel(game), "omi_leave") and findChoice(panel(game), "omi_ask"),
                "Omi conversation did not distinguish information from leaving")
            state.timeBeforeOmiQuestion = current.timeMinutes
            selectChoice(game, panel(game), "omi_ask", false)
            state.step = "omi_answer"
        end
    elseif step == "omi_answer" then
        check(current.panel and current.panel.context == "omi_answer" and
            current.invitationStatus == "offered" and current.timeMinutes == state.timeBeforeOmiQuestion,
            "asking Omi for information unexpectedly committed or advanced time")
        check(findChoice(current.panel, "camp_leave") and findChoice(current.panel, "omi_leave"),
            "Omi's answer did not preserve the separate departure choice")
        selectChoice(game, current.panel, "camp_leave", true)
        state.step = "omi_answer_close"
    elseif step == "omi_answer_close" then
        if current.panel then waitFrame(smoke, "omi_answer_close", "Omi information panel did not close")
        else state.step = "omi_revisit" end
    elseif step == "omi_revisit" then
        interactWith(game, smoke, "omi", "omi_second_panel")
    elseif step == "omi_second_panel" then
        if waitForInteraction(game, smoke, "dialogue", "omi_revisit") then
            check(findChoice(panel(game), "omi_leave") and findChoice(panel(game), "omi_ask"),
                "Omi did not remain available after a noncommittal information exchange")
            selectChoice(game, panel(game), "omi_leave", false)
            state.step = "depart_confirm"
        end
    elseif step == "depart_confirm" then
        local endingChoice = findChoice(current.panel, "depart_confirm")
        if endingChoice then
            selectChoice(game, current.panel, "depart_confirm", true)
            state.step = "departed_check"
        else
            check(current.panel and findChoice(current.panel, "depart_confirm"),
                "omi_leave did not open the explicit departure confirmation")
        end
    elseif step == "departed_check" then
        check(current.phase == "departed" and current.invitationStatus == "departed" and
            current.panel and current.panel.kind == "ending",
            "confirmed in-time departure did not reach the authored ending panel")
        check(not state.visitedForest and current.timberHandedIn == true and
            current.invitationStatus ~= "missed",
            "timber/departure branch unexpectedly entered the wolf's forest or missed Omi")
        local ids = {}
        for _, choice in ipairs(choicesOf(current.panel)) do ids[choice.id] = true end
        check(ids.restart and ids.quit, "departure ending omitted restart/quit choices")
        captureNext(smoke, "departure_ending")
        state.step = "ending_back"
    elseif step == "ending_back" then
        check(current.panel and current.panel.kind == "ending" and current.phase == "departed",
            "the departure ending disappeared before its authored quit choice")
        if not state.captured.departure_ending then return end
        print("Runtime smoke passed")
        selectChoice(game, current.panel, "quit", true)
        smoke.phase = "escape_exit_requested"

    else
        error("unknown prologue smoke step: " .. tostring(step))
    end
end

return StorySmoke
