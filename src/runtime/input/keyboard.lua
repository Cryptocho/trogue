local InventoryUI = require("src.systems.inventory_ui")
local ShopUI = require("src.ui.shop_ui")
local RothenforstInteriors = require("src.story.rothenforst_interiors")

local Keyboard = {}

function Keyboard.install(game, love, RuntimeInput)
    local function canWorldInput()
        return RuntimeInput.canWorldInput(game)
    end
    local function handleWorldKey(key, scancode, isrepeat)
        if game.inputSystem then
            game.inputSystem:handleKey(key, scancode, isrepeat)
            game.selectedAbility = game.inputSystem:getPendingAbility()
        end
    end
    local function keypressed(key, scancode, isrepeat)
        if key == "f1" then
            if isrepeat then return end
            RuntimeInput.cancelMovement(game)
            if game.devOverlay then
                if game.devOverlay:isOpen() then game.devOverlay:close()
                else game.devOverlay:open() end
            end
            return
        end
        local target = RuntimeInput.activeTarget(game)
        if target ~= "world" then RuntimeInput.cancelMovement(game) end
        if target == "dev" then
            if isrepeat then return end
            local entry = game.devOverlay:keypressed(key)
            if entry then
                local started = game:launchDevScenario(entry)
                if started then game.devOverlay:close() end
            end
            return
        end
        if key == "escape" and isrepeat then return end
        if target == "terminal" then
            if isrepeat then return end
            if key == "escape" then
                love.event.quit(0)
                return
            end
            if game.runLifecycle and (key == "r" or key == "enter" or key == "return") then
                local lifecycleKey = key == "return" and "enter" or key
                local handled, reason = game.runLifecycle:handleKey(lifecycleKey)
                if not handled and reason then print(reason) end
            end
            return
        end

        if target == "shop" then
            if not isrepeat then ShopUI.handleKey(key, game) end
            return
        end
        if target == "story" then
            local kind = game.story.panel.kind
            if key == "escape" and (kind == "intro" or kind == "ending") then
                love.event.quit(0)
                return
            end
            if key == "backspace" and kind == "ending" then return end
            local navigationKey = key == "up" or key == "down" or key == "left" or key == "right"
                or key == "w" or key == "a" or key == "s" or key == "d"
            if isrepeat and not navigationKey then return end
            game:handleStoryPanelKey(key)
            return
        end

        local toggleKey = key == "tab" or key == "i"
        local toggleLatch = toggleKey and ("_down_" .. key) or nil
        local toggleWasDown = toggleLatch and game[toggleLatch] or false
        if toggleLatch and not isrepeat then game[toggleLatch] = true end
        local characterOpen = target == "character"
        if key == "escape" then
            if game.gameState ~= "playing" then
                love.event.quit(0)
                return
            end
            if characterOpen then
                game.characterModal:close()
                return
            end
            if game.inventoryVisible then
                game:setInventoryVisible(false)
                return
            end
            if game.inputSystem and game.inputSystem:isInAimMode() then
                game.inputSystem:cancelAim()
                game.selectedAbility = nil
                return
            end
            love.event.quit(0)
            return
        end

        if target == "character" then
            if key == "k" then game.characterModal:close()
            else game.characterModal:handleKey(key) end
            return
        end
        if target == "inventory" and key == "k" then
            game:openCharacterModal()
            return
        end
        if target == "inventory" then
            if toggleKey then
                if not isrepeat and not toggleWasDown then game:setInventoryVisible(false) end
            else
                InventoryUI:handleKey(key, game.world)
            end
            return
        end

        if isrepeat then return end
        if toggleKey then
            if toggleWasDown then return end
            if canWorldInput() then game:setInventoryVisible(true) end
            return
        elseif key == "p" then
            local alreadyDown = game._down_p
            game._down_p = true
            if alreadyDown then return end
        end
        if game.story and canWorldInput() then
            if key == "m" then
                if game.currentMapType ~= "thorsby"
                    and not RothenforstInteriors.isInterior(game.currentMapType) then
                    game:openStoryMap()
                end
                return
            end
            if key == "j" then
                game:openStoryJournal()
                return
            end
            if key == "f" then
                RuntimeInput.cancelMovement(game)
                game:updateStoryFocus()
                if game.storyFocus then game:interactStoryObject(game.storyFocus.id) end
                return
            end
        end
        if game.story and not canWorldInput() then
            local movementKey = game.inputSystem and game.inputSystem.KEY_MOVEMENTS[key]
            local turnLockOnly = movementKey and RuntimeInput.isGameplayAllowed(game)
                and not RuntimeInput.storyOverlayBlocksWorld(game)
            if not turnLockOnly then return end
        end
        if key == "k" then
            game:openCharacterModal()
            return
        end
        handleWorldKey(key, scancode, isrepeat)
    end

    local function keyreleased(key)
        if RuntimeInput.activeTarget(game) ~= "world" then
            RuntimeInput.cancelMovement(game)
        elseif game.inputSystem and game.inputSystem.handleKeyReleased then
            game.inputSystem:handleKeyReleased(key)
        end
        if key == "tab" or key == "i" then
            game["_down_" .. key] = false
        elseif key == "p" then
            game._down_p = false
        end
    end

    local function focus(focused)
        if focused then return end
        RuntimeInput.cancelMovement(game)
    end

    love.keypressed = keypressed
    love.keyreleased = keyreleased
    love.focus = focus
end

return Keyboard
