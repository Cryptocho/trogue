local InventoryUI = require("src.systems.inventory_ui")

local TransitionCleanup = {}

function TransitionCleanup.clear(game)
    game:cancelWorldInput()
    if game.combatFeedback and game.combatFeedback.clearLabels then
        game.combatFeedback:clearLabels()
    end
    game.inventoryVisible = false
    game.shopSession = nil
    game._blockedChurchEntry = false
    game._blockedVillageEntry = false
    game._blockedInteriorExit = false
    game._down_p = false
    game._down_tab = false
    game._down_i = false
    game.lastCameraX = nil
    game.lastCameraY = nil
    game.lastWorldScale = nil
    game.lastWorldWidth = nil
    game.lastWorldHeight = nil
    if game.inputSystem then
        local input = game.inputSystem
        input.pendingClickTarget = nil
        input.showInventoryUI = false
        input:clearRenderedCamera()
    end
    if game.characterModal then game.characterModal:reset() end
    InventoryUI:resetCursor()
end

return TransitionCleanup
