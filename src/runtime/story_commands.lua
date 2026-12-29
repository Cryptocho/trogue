-- Story commands and the runtime services they coordinate.
local StoryCommands = {}
local ShopUI = require("src.ui.shop_ui")
local RothenforstInteriors = require("src.story.rothenforst_interiors")

function StoryCommands.attach(game, loveApi)
    function game:handleStoryCommand(command)
        if type(command) ~= "table" then return false end
        if command.type == "survivor" then return self:startStorySurvivor(command.id) end
        if command.type == "enter_interior" then return self:enterInterior(command.area) end
        if command.type == "exit_interior" then return self:exitInterior() end
        if command.type == "open_shop" then return self:openMerchantShop(command.shopId) end
        if command.type == "rest" then return self:restAtStoryService(command) end
        if command.type == "drink_well" then return self:drinkStoryWell(command) end
        if command.type == "attack_story_unit" then return self:attackStoryUnit(command.id) end
        if command.type == "church_portal" then
            local story = self.story
            if not story or story.area ~= "village" then return false end
            story.pendingTravelArea = "church"
            story.pendingTravelCostMinutes = 0
            story.pendingTravelFrom = "forest"
            local arrived, reason = self:arriveStoryArea("church")
            if not arrived then
                story.pendingTravelArea = nil
                story.pendingTravelCostMinutes = nil
                story.pendingTravelFrom = nil
                print("教堂传送门失败: " .. tostring(reason))
            end
            return arrived
        end
        if command.type == "travel" then
            local arrived, reason = self:arriveStoryArea(command.area)
            if arrived then return true end
            if self.story then
                if self.story.pendingTravelArea == command.area then
                    self.story.pendingTravelCostMinutes = nil
                    self.story.pendingTravelArea = nil
                    self.story.pendingTravelFrom = nil
                end
                if self.story.openMap then
                    self.story:openMap()
                    if self.story.panel then
                        self.story.panel.warning = reason or "行程无法完成，当前地点没有改变。"
                        self.story.panel.text = "行程未能完成；你仍在原地，未扣除旅途时间。"
                    end
                end
            end
            return false
        end
        if command.type == "depart" then
            self.storyRunStarted = false
            self:playStoryCue("depart")
            return true
        end
        if command.type == "restart" then
            if self.runLifecycle then
                self.gameState = "gameover"
                return self.runLifecycle:restartRun()
            end
            return self:initializeFreshRun()
        end
        if command.type == "quit" then
            loveApi.event.quit(0)
            return true
        end
        return false
    end

    function game:openMerchantShop(shopId)
        if not self.story or self.story.panel or self.shopSession then return false end
        if self.inventoryVisible then self:setInventoryVisible(false) end
        self:cancelWorldInput()
        return ShopUI.open(self, shopId) ~= nil
    end

    function game:enterInterior(areaId)
        if not self.story or not RothenforstInteriors.isInterior(areaId) then return false end
        local def = RothenforstInteriors.areas[areaId]
        if self.story.area ~= def.parent then return false end
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not position then return false end
        local previous = self.interiorReturn
        self.interiorReturn = {area = def.parent, x = position.x, y = position.y}
        local arrived, reason = self:arriveStoryArea(areaId, {spawn = def.spawn})
        if not arrived then
            self.interiorReturn = previous
            return false, reason
        end
        return true
    end

    function game:exitInterior()
        if not self.story then return false end
        local areaId = self.currentMapType
        if not RothenforstInteriors.isInterior(areaId) then return false end
        local def = RothenforstInteriors.areas[areaId]
        local returnTo = self.interiorReturn
        local targetArea = returnTo and returnTo.area or def.parent
        local spawn = returnTo and {x = returnTo.x, y = returnTo.y}
            or {x = def.returnPos.x, y = def.returnPos.y}
        local arrived, reason = self:arriveStoryArea(targetArea, {spawn = spawn})
        if arrived then self.interiorReturn = nil end
        return arrived, reason
    end

    function game:updateInteriorDoorway(terrain, position)
        if not RothenforstInteriors.isInterior(self.currentMapType) then return false end
        if not RothenforstInteriors.isExitTile(self.currentMapType, position.x, position.y) then
            self._blockedInteriorExit = false
            return false
        end
        if self._blockedInteriorExit then return false end
        local exited = self:exitInterior()
        self._blockedInteriorExit = not exited
        return exited
    end

    function game:reopenStoryService(serviceId, message)
        local story = self.story
        if not story then return false end
        local opened = false
        if serviceId then
            local services = require("src.story.road_services")
            opened = services.interact and services.interact(story, serviceId) == true or false
        end
        if opened and story.panel and message then story.panel.text = message end
        return opened
    end

    function game:restAtStoryService(command)
        local story = self.story
        if not story then return false end
        local playerId = self:getPlayerId()
        if not playerId then return false end
        local minutes = math.max(0, tonumber(command.minutes) or 0)
        if minutes > 0 and story.advanceTime then story:advanceTime(minutes) end
        local hp, energy = tonumber(command.hp) or 0, tonumber(command.energy) or 0
        local healed, restored = 0, 0
        if hp > 0 then
            local result = {}
            self.events:emit("HealRequest", {
                source = playerId, target = playerId, effectId = "service_rest",
                baseValue = hp, result = result,
            })
            healed = result.restored or result.actualHeal or 0
        end
        if energy > 0 then
            local result = {}
            self.events:emit("EnergyRestoreRequest", {
                source = playerId, target = playerId, effectId = "service_rest",
                baseValue = energy, result = result,
            })
            restored = result.restored or result.actualAmount or 0
        end
        local message = "你休息了 " .. minutes .. " 分钟。"
        if healed > 0 then message = message .. " 生命恢复 " .. healed .. " 点。" end
        if restored > 0 then message = message .. " 精力恢复 " .. restored .. " 点。" end
        self:reopenStoryService(command.serviceId, message)
        self:refreshStoryScene()
        return true
    end

    function game:attackStoryUnit(id)
        if not self.story or not self.storyScene or not self.events then return false end
        local storyNeutralUnits = require("src.story.neutral_units")
        local object
        for _, candidate in ipairs(self.storyScene.objects or {}) do
            if candidate.id == id then object = candidate; break end
        end
        if not object or not object.interactive or not object.neutral
            or storyNeutralUnits.isHostile(self.story, id) then
            return false
        end
        local playerId = self:getPlayerId()
        local position = playerId and self.world:getComponent(playerId, "Position")
        if not position or math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)) ~= 1 then
            return false
        end
        if self.turnSystem and not self.turnSystem:isInputAllowed() then return false end
        self.events:emit("AbilityUse", {
            entity = playerId,
            abilityId = "basic_attack",
            targetX = object.x,
            targetY = object.y,
        })
        return storyNeutralUnits.isHostile(self.story, id)
    end

    function game:drinkStoryWell(command)
        local playerId = self:getPlayerId()
        if not playerId then return false end
        local healed, restored = 0, 0
        if (command.hp or 0) > 0 then
            local result = {}
            self.events:emit("HealRequest", {
                source = playerId, target = playerId, effectId = "well_water",
                baseValue = command.hp, result = result,
            })
            healed = result.restored or result.actualHeal or 0
        end
        if (command.energy or 0) > 0 then
            local result = {}
            self.events:emit("EnergyRestoreRequest", {
                source = playerId, target = playerId, effectId = "well_water",
                baseValue = command.energy, result = result,
            })
            restored = result.restored or result.actualAmount or 0
        end
        local panel = self.story and self.story.panel
        if panel and panel.context == "well" then
            self:playStoryCue("drink")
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
end

return StoryCommands
