local StoryCommands = {}
local ShopUI = require("src.ui.shop_ui")
local InteriorTransitions = require("src.runtime.interior_transitions")
local AreaTransitions = require("src.runtime.area_transitions")
local StoryNeutralUnits = require("src.story.neutral_units")

local function openShop(game, shopId)
    if not game.story or game.story.panel or game.shopSession then return false end
    if game.inventoryVisible then game:setInventoryVisible(false) end
    game:cancelWorldInput()
    return ShopUI.open(game, shopId) ~= nil
end

local function reopenStoryService(game, serviceId, message)
    local story = game.story
    if not story then return false end
    local opened = false
    if serviceId then
        local services = require("src.story.road_services")
        opened = services.interact and services.interact(story, serviceId) == true or false
    end
    if opened and story.panel and message then story.panel.text = message end
    return opened
end

local function restoreVitals(game, playerId, hp, energy, effectId)
    local healed, restored = 0, 0
    if hp > 0 then
        local result = {}
        game.events:emit("HealRequest", {
            source = playerId, target = playerId, effectId = effectId,
            baseValue = hp, result = result,
        })
        healed = result.restored or result.actualHeal or 0
    end
    if energy > 0 then
        local result = {}
        game.events:emit("EnergyRestoreRequest", {
            source = playerId, target = playerId, effectId = effectId,
            baseValue = energy, result = result,
        })
        restored = result.restored or result.actualAmount or 0
    end
    return healed, restored
end

local function restAtService(game, command)
    local story = game.story
    if not story then return false end
    local playerId = game:getPlayerId()
    if not playerId then return false end
    local minutes = math.max(0, tonumber(command.minutes) or 0)
    if minutes > 0 and story.advanceTime then story:advanceTime(minutes) end
    local hp, energy = tonumber(command.hp) or 0, tonumber(command.energy) or 0
    local healed, restored = restoreVitals(game, playerId, hp, energy, "service_rest")
    local message = "你休息了 " .. minutes .. " 分钟。"
    if healed > 0 then message = message .. " 生命恢复 " .. healed .. " 点。" end
    if restored > 0 then message = message .. " 精力恢复 " .. restored .. " 点。" end
    reopenStoryService(game, command.serviceId, message)
    game:refreshStoryScene()
    return true
end

local function attackStoryUnit(game, id)
    if not game.story or not game.storyScene or not game.events then return false end
    local object
    for _, candidate in ipairs(game.storyScene.objects or {}) do
        if candidate.id == id then object = candidate; break end
    end
    if not object or not object.interactive or not object.neutral
        or StoryNeutralUnits.isHostile(game.story, id) then
        return false
    end
    local playerId = game:getPlayerId()
    local position = playerId and game.world:getComponent(playerId, "Position")
    if not position or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) ~= 1 then
        return false
    end
    if game.turnSystem and not game.turnSystem:isInputAllowed() then return false end
    game.events:emit("AbilityUse", {
        entity = playerId,
        abilityId = "basic_attack",
        targetX = object.x,
        targetY = object.y,
    })
    return StoryNeutralUnits.isHostile(game.story, id)
end

local function drinkWell(game, command)
    local playerId = game:getPlayerId()
    if not playerId then return false end
    local healed, restored = restoreVitals(
        game, playerId, command.hp or 0, command.energy or 0, "well_water")
    local panel = game.story and game.story.panel
    if panel and panel.context == "well" then
        game:playStoryCue("drink")
        local parts = {}
        if healed > 0 then parts[#parts + 1] = "生命恢复 " .. healed .. " 点" end
        if restored > 0 then parts[#parts + 1] = "精力恢复 " .. restored .. " 点" end
        if #parts > 0 then
            panel.text = "你摇起辘轳，掬起一捧清凉的井水喝下。井水下肚，"
                .. table.concat(parts, "，") .. "。"
        else
            panel.text = "你摇起辘轳，掬起一捧清凉的井水喝下。生命与精力本已充盈。"
        end
    end
    return true
end

local function travel(game, area)
    local arrived, reason = game:arriveStoryArea(area)
    if arrived then return true end
    if game.story then
        if game.story.pendingTravelArea == area then
            game.story.pendingTravelCostMinutes = nil
            game.story.pendingTravelArea = nil
            game.story.pendingTravelFrom = nil
        end
        if game.story.openMap then
            game.story:openMap()
            if game.story.panel then
                game.story.panel.warning = reason or "行程无法完成，当前地点没有改变。"
                game.story.panel.text = "行程未能完成；你仍在原地，未扣除旅途时间。"
            end
        end
    end
    return false
end

local function returnStoryArea(game, area)
    local story = game.story
    if not story or type(area) ~= "string" or area == "" or area == story.area then return false end
    if story.sideReturnArea and story.sideReturnArea ~= area then return false end

    local priorArea = story.pendingTravelArea
    local priorCost = story.pendingTravelCostMinutes
    local priorFrom = story.pendingTravelFrom
    if priorArea ~= nil and priorArea ~= area then return false end
    local staged = priorArea == nil and story.sideReturnArea == nil
    if staged then
        story.pendingTravelArea = area
        story.pendingTravelCostMinutes = 0
        story.pendingTravelFrom = story.area
    end
    local arrived, reason = AreaTransitions.arriveStoryArea(game, area)
    if not arrived and staged and game.story then
        game.story.pendingTravelArea = priorArea
        game.story.pendingTravelCostMinutes = priorCost
        game.story.pendingTravelFrom = priorFrom
    end
    if not arrived and reason and game.combatFeedback and game.combatFeedback.addLog then
        game.combatFeedback:addLog("暂时无法返回原路。")
    end
    return arrived
end

function StoryCommands.handle(game, command)
    if type(command) ~= "table" then return false end
    if command.type == "survivor" then return game:startStorySurvivor(command.id) end
    if command.type == "enter_interior" then return InteriorTransitions.enter(game, command.area) end
    if command.type == "exit_interior" then return InteriorTransitions.exit(game) end
    if command.type == "open_shop" then return openShop(game, command.shopId) end
    if command.type == "rest" then return restAtService(game, command) end
    if command.type == "drink_well" then return drinkWell(game, command) end
    if command.type == "attack_story_unit" then return attackStoryUnit(game, command.id) end
    if command.type == "return_story_area" then return returnStoryArea(game, command.area) end
    if command.type == "church_portal" then return AreaTransitions.enterChurchPortal(game) end
    if command.type == "travel" then return travel(game, command.area) end
    if command.type == "depart" then
        game.storyRunStarted = false
        game:playStoryCue("depart")
        return true
    end
    if command.type == "restart" then
        if game.runLifecycle then
            game.gameState = "gameover"
            return game.runLifecycle:restartRun()
        end
        return game:initializeFreshRun()
    end
    if command.type == "quit" then
        game.quitApplication(0)
        return true
    end
    return false
end

return StoryCommands
