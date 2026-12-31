-- Runtime input exposes gameplay gates and installs the modal-aware callbacks.
local RuntimeInput = {}
local Layout2K = require("src.ui.layout_2k")
local Keyboard = require("src.runtime.input.keyboard")
local Pointer = require("src.runtime.input.pointer")

function RuntimeInput.isGameplayAllowed(game)
    if game.gameState ~= "playing" then return false end
    if game.runLifecycle then
        return game.runLifecycle:isGameplayActionAllowed() == true
    end
    return true
end

function RuntimeInput.storyOverlayBlocksWorld(game)
    return game.story ~= nil and (
        game.story.panel ~= nil
        or game.shopSession ~= nil
        or (game.storyIntro and game.storyIntro.phase == "dispatch")
        or game.storyAction ~= nil
        or game.story.phase == "departed"
    )
end

function RuntimeInput.cancelMovement(game)
    local input = game.inputSystem
    if not input then return end
    if input.stopAutoMove then input:stopAutoMove()
    elseif input.cancelHeldMovement then input:cancelHeldMovement() end
end

function RuntimeInput.canWorldInput(game)
    if not RuntimeInput.isGameplayAllowed(game)
        or RuntimeInput.storyOverlayBlocksWorld(game) then
        return false
    end
    if game.inventoryVisible or (game.characterModal and game.characterModal:isOpen()) then
        return false
    end
    if game.turnSystem and not game.turnSystem:isInputAllowed() then return false end
    return true
end

function RuntimeInput.activeTarget(game)
    if game.devOverlay and game.devOverlay:isOpen() then return "dev" end
    if not RuntimeInput.isGameplayAllowed(game) then return "terminal" end
    if game.shopSession then return "shop" end
    if game.story and game.story.panel then return "story" end
    if game.characterModal and game.characterModal:isOpen() then return "character" end
    if game.inventoryVisible then return "inventory" end
    return "world"
end

function RuntimeInput.isWorldPointerBlocked(x, y)
    return Layout2K.inside(Layout2K.CONSOLE, x, y)
end

function RuntimeInput.updateHeld(game, love)
    if RuntimeInput.storyOverlayBlocksWorld(game) then
        game._down_tab, game._down_i, game._down_p = false, false, false
        return
    end
    for _, key in ipairs({"tab", "i"}) do
        if love.keyboard.isDown(key) then
            if not game["_down_" .. key] then
                game["_down_" .. key] = true
                if game.characterModal and game.characterModal:isOpen() then
                    if key == "tab" then game.characterModal:handleKey("tab") end
                elseif RuntimeInput.isGameplayAllowed(game) then
                    game:setInventoryVisible(not game.inventoryVisible)
                end
            end
        else
            game["_down_" .. key] = false
        end
    end
    if love.keyboard.isDown("p") then
        if not game._down_p then
            game._down_p = true
            if RuntimeInput.isGameplayAllowed(game) and not game.inventoryVisible
                and not (game.characterModal and game.characterModal:isOpen())
                and game.inputSystem then
                game.inputSystem:handlePickup()
            end
        end
    else
        game._down_p = false
    end
end

function RuntimeInput.install(game, love)
    Keyboard.install(game, love, RuntimeInput)
    Pointer.install(game, love, RuntimeInput)
end

return RuntimeInput
