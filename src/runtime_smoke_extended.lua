-- Run graphical smoke only through tests/run_isolated_smoke.sh; never launch LÖVE directly.
-- Native production smoke: tests/run_isolated_smoke.sh --artifacts-dir="$(pwd -P)/artifacts/.native-smoke" --smoke --smoke-captures="$(pwd -P)/artifacts/.native-smoke/captures"
-- The isolated display, exclusive fullscreen mode, drawable and captures are always 2560x1440.
-- Captures: hud_calm, aim_in_motion, hud_missing_sprite_fallback, hud_combat,
-- hud_hover_enemy, hud_hover_item, hud_hotbar_unlock_hover, hud_status,
-- hud_status_overflow_hover, hud_boss, k_initial, k_allocated, bag_items,
-- bag_tooltip, victory and death.
-- Actor artwork fixtures add art-actors-grass, art-actors-foliage and art-orc.
-- Without --smoke-captures, smoke writes no images. --preflight validates only the private display.
local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local ItemDefinitions = require("src.data.definitions.item")
local InventoryUI = require("src.systems.inventory_ui")
local RenderSystem = require("src.systems.render")
local Viewport = require("src.ui.viewport")
local RuntimeSmokeArt = require("src.runtime_smoke_art")
local Layout = require("src.ui.layout_2k")
local CharacterModal = require("src.ui.character_modal")

local RuntimeSmokeExtended = {}
local MISSING_SPRITE_PATH = "assets/sprites/__runtime_smoke_missing__.png"
local DIRECTIONS = {
    {dx = 1, dy = 0, key = "right"},
    {dx = -1, dy = 0, key = "left"},
    {dx = 0, dy = 1, key = "down"},
    {dx = 0, dy = -1, key = "up"},
}

local function eventAttackResultCount(trace)
    return trace.damage + trace.misses
end

local function check(condition, message)
    if not condition then error(message, 2) end
end

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, child in pairs(value) do result[copy(key, seen)] = copy(child, seen) end
    return result
end

local function playerId(game)
    if game.playerId then return game.playerId end
    if type(game.getPlayerId) == "function" then return game:getPlayerId() end
    local players = game.world and game.world:query({"Player"}) or {}
    return players[1] and players[1].id or nil
end

local function busOf(game)
    return game.eventBus or game.events or (game.world and game.world.eventBus)
end

local function feedbackOf(game)
    return game.combatFeedback or game.feedback
end

local function key(keyName)
    check(type(love.keypressed) == "function" and type(love.keyreleased) == "function",
        "LÖVE key callbacks are unavailable")
    love.keypressed(keyName, keyName, false)
    love.keyreleased(keyName, keyName)
end

local function mouse(x, y, button)
    check(type(love.mousepressed) == "function", "LÖVE mouse callback is unavailable")
    love.mousepressed(x, y, button or 1)
end

local function numberOfKeys(tableValue)
    local count = 0
    for _ in pairs(tableValue or {}) do count = count + 1 end
    return count
end

local function optionValue(flag, args)
    local prefix = flag .. "="
    for index, value in ipairs(args or {}) do
        if type(value) == "string" then
            if value:sub(1, #prefix) == prefix then return value:sub(#prefix + 1) end
            if value == flag then return args[index + 1] end
        end
    end
    for index, value in ipairs(arg or {}) do
        if type(value) == "string" then
            if value:sub(1, #prefix) == prefix then return value:sub(#prefix + 1) end
            if value == flag then return arg[index + 1] end
        end
    end
    return nil
end


local function captureDirectory(args)
    local value = optionValue("--smoke-captures", args)
    if value and value ~= "" then return value end
    return nil
end



function RuntimeSmokeExtended.assertNativeFullscreen(context)
    context = context or "native fullscreen"
    check(love.window and type(love.window.getMode) == "function",
        context .. " cannot query the real LÖVE window mode")
    local clientWidth, clientHeight, flags = love.window.getMode()
    check(clientWidth == Layout.W and clientHeight == Layout.H and
        type(flags) == "table" and flags.fullscreen == true and
        flags.fullscreentype == "exclusive" and flags.resizable == false,
        string.format(
            "%s real window mode must be exclusive fullscreen 2560x1440 and non-resizable (got %sx%s, fullscreen=%s, type=%s, resizable=%s)",
            context, tostring(clientWidth), tostring(clientHeight),
            tostring(flags and flags.fullscreen), tostring(flags and flags.fullscreentype),
            tostring(flags and flags.resizable)))
    check(love.graphics and type(love.graphics.getDimensions) == "function",
        context .. " cannot query the actual LÖVE drawable")
    local drawableWidth, drawableHeight = love.graphics.getDimensions()
    check(drawableWidth == Layout.W and drawableHeight == Layout.H,
        string.format("%s drawable must be 2560x1440 (got %sx%s)",
            context, tostring(drawableWidth), tostring(drawableHeight)))
end

function RuntimeSmokeExtended.assertPresentedViewport(game, context)
    context = context or "presented native smoke viewport"
    RuntimeSmokeExtended.assertNativeFullscreen(context)
    check(game.lastWorldWidth == Layout.W and game.lastWorldHeight == Layout.H,
        string.format("%s world draw dimensions mismatch (expected %dx%d, drew %sx%s)",
            context, Layout.W, Layout.H, tostring(game.lastWorldWidth),
            tostring(game.lastWorldHeight)))
    check(game.lastWorldScale == Layout.WORLD_SCALE,
        string.format("%s world zoom mismatch (expected %d, drew %s)",
            context, Layout.WORLD_SCALE, tostring(game.lastWorldScale)))
    local input = game.inputSystem
    local rendered = input and input.renderedCamera
    check(rendered and rendered.scale == Layout.WORLD_SCALE and
        rendered.screenWidth == Layout.W and rendered.screenHeight == Layout.H,
        context .. " input transform does not match the presented native viewport")
    print(string.format("Runtime smoke viewport verified: %dx%d worldScale=%d",
        Layout.W, Layout.H, Layout.WORLD_SCALE))
end

function RuntimeSmokeExtended.configure(game, smoke, args)
    smoke.captureDir = captureDirectory(args)
    smoke.captureQueue = {}
    smoke.captureInFlight = false
    smoke.captureManifest = {}
    for _, name in ipairs({
        "hud_calm", "aim_in_motion", "hud_missing_sprite_fallback", "hud_combat",
        "hud_hover_enemy", "hud_hover_item", "hud_hotbar_unlock_hover",
        "hud_status", "hud_status_overflow_hover", "hud_boss",
        "k_initial", "k_allocated", "bag_items", "bag_tooltip", "victory", "death",
    }) do
        smoke.captureManifest[name] = "not-requested"
    end
    RuntimeSmokeExtended.assertNativeFullscreen("initial smoke startup")
    check(type(Viewport.worldScale) == "function" and
        Viewport.worldScale(Layout.W, Layout.H) == Layout.WORLD_SCALE and
        Config.TILE_SIZE * Layout.WORLD_SCALE == Layout.TILE,
        "production viewport does not use fixed native world scale or 80px tiles")
    local violations = Layout.violations()
    check(type(violations) == "table" and #violations == 0,
        "native 2K layout has persistent HUD/viewport overlap: " ..
        table.concat(violations or {}, "; "))
    if smoke.captureDir then
        print("Runtime smoke captures enabled: " .. smoke.captureDir)
    end
end

local function capturePath(directory, name)
    local suffix = directory:sub(-1) == "/" and "" or "/"
    return directory .. suffix .. name .. ".png"
end

local function writeCaptureManifest(smoke)
    if not smoke.captureDir then return end
    local names = {}
    for name in pairs(smoke.captureManifest or {}) do names[#names + 1] = name end
    table.sort(names)
    local suffix = smoke.captureDir:sub(-1) == "/" and "" or "/"
    local file, reason = io.open(smoke.captureDir .. suffix .. "manifest.txt", "wb")
    check(file, "cannot write capture manifest: " .. tostring(reason))
    for _, name in ipairs(names) do
        local written, writeError = file:write(name, "\t", smoke.captureManifest[name], "\n")
        if not written then file:close(); error(writeError or "capture manifest write failed", 2) end
    end
    file:close()
end

local function manifestStatus(smoke, name, status)
    smoke.captureManifest = smoke.captureManifest or {}
    if smoke.captureManifest[name] ~= "pending-platform" then
        smoke.captureManifest[name] = status
    end
end

function RuntimeSmokeExtended.markCapturePendingPlatform(smoke, name)
    smoke.captureManifest = smoke.captureManifest or {}
    smoke.captureManifest[name] = "pending-platform"
end

function RuntimeSmokeExtended.requestCapture(smoke, name)
    if not smoke.captureDir then return end
    smoke.captureQueue = smoke.captureQueue or {}
    smoke.captureQueue[#smoke.captureQueue + 1] = name
    manifestStatus(smoke, name, "queued")
end

local validateCombatFloatDraw
function RuntimeSmokeExtended.afterDraw(game, smoke)
    if validateCombatFloatDraw then validateCombatFloatDraw(game, smoke) end
    if smoke.phase == "post_hotbar_hover_draw" then
        local x, y = love.mouse.getPosition()
        local slot = Layout.hotbarSlot(3)
        local kind, index = Layout.hitTest(x, y, "hud")
        local ability = game.world:getComponent(playerId(game), "Ability")
        check(Layout.inside(slot, x, y) and kind == "hotbar" and index == 3 and
            ability.abilities.gs_heavy_cleave and ability.hotbar[3] == "gs_heavy_cleave",
            "captured hotbar hover is not the real unlocked Greatsword slot 3")
        smoke.phase = "post_hotbar_hover_capture_pending"
    end
    if smoke.artFixture then RuntimeSmokeArt.afterDraw(game, smoke) end
    local queue = smoke.captureQueue
    if not smoke.captureDir or not queue or #queue == 0 or smoke.captureInFlight then return end
    RuntimeSmokeExtended.assertNativeFullscreen("screenshot frame")
    check(love.graphics and type(love.graphics.captureScreenshot) == "function",
        "this LÖVE build does not support requested real frame captures")

    local names = queue
    smoke.captureQueue = {}
    smoke.captureInFlight = true
    local function finishFailure(message)
        smoke.captureInFlight = false
        for _, name in ipairs(names) do manifestStatus(smoke, name, "failed") end
        pcall(writeCaptureManifest, smoke)
        game:failRuntimeSmoke("screenshot capture failed: " .. tostring(message))
    end
    local function writeCaptures(imageData)
        local ok, message = pcall(function()
            check(imageData and type(imageData.getWidth) == "function" and
                type(imageData.getHeight) == "function",
                "screenshot returned no image dimensions")
            local imageWidth, imageHeight = imageData:getWidth(), imageData:getHeight()
            check(imageWidth == Layout.W and imageHeight == Layout.H,
                string.format("capture pixel dimensions mismatch (expected 2560x1440, got %sx%s)",
                    tostring(imageWidth), tostring(imageHeight)))
            for _, name in ipairs(names) do
                local encoded = imageData:encode("png")
                local file = assert(io.open(capturePath(smoke.captureDir, name), "wb"))
                local written, writeError = file:write(encoded:getString())
                file:close()
                assert(written, writeError or ("could not write " .. name))
            end
        end)
        if not ok then
            finishFailure(message)
            return
        end
        smoke.captureInFlight = false
        for _, name in ipairs(names) do
            manifestStatus(smoke, name, "captured")
            print("Runtime smoke capture saved: " .. capturePath(smoke.captureDir, name))
        end
        local manifestOK, manifestError = pcall(writeCaptureManifest, smoke)
        if not manifestOK then
            game:failRuntimeSmoke("capture manifest write failed: " .. tostring(manifestError))
        elseif smoke.hoverPendingFailure then
            local failure = smoke.hoverPendingFailure
            smoke.hoverPendingFailure = nil
            game:failRuntimeSmoke(failure)
        end
    end

    local ok, reason = pcall(love.graphics.captureScreenshot, writeCaptures)
    if not ok then finishFailure(reason) end
end
local function findNewDamageFloat(feedback, previousLabels, entityId, position)
    for _, label in ipairs(feedback.labels or {}) do
        if not previousLabels[label] and label.entity == entityId and
            label.tileX == position.x and label.tileY == position.y and
            type(label.duration) == "number" and label.duration > 0 and
            type(label.elapsed) == "number" and label.elapsed < label.duration then
            return label
        end
    end
    return nil
end

validateCombatFloatDraw = function(game, smoke)
    if smoke.phase ~= "post_combat_float_draw" then return end
    local feedback = feedbackOf(game)
    local fog = game:getSystem("FogOfWar")
    local drawnPositions = {}
    for _, fixture in ipairs(smoke.combatFloatFixtures or {}) do
        local position = game.world:getComponent(fixture.entityId, "Position")
        local liveLabel = false
        for _, label in ipairs(feedback and feedback.labels or {}) do
            if label == fixture.label and label.entity == fixture.entityId and position and
                label.tileX == position.x and label.tileY == position.y and
                label.duration > 0 and label.elapsed < label.duration and
                label.drawn == true and type(label.drawX) == "number" and
                type(label.drawY) == "number" then
                liveLabel = true
                drawnPositions[#drawnPositions + 1] = {x = label.drawX, y = label.drawY}
                break
            end
        end
        check(liveLabel and fog and fog:isVisible(position.x, position.y),
            "native combat float was not printed over its live visible actor")
    end
    check(#(smoke.combatFloatFixtures or {}) == 2 and
        (drawnPositions[1].x ~= drawnPositions[2].x or drawnPositions[1].y ~= drawnPositions[2].y),
        "real draw did not print distinct floats over both adjacent actors")
    smoke.phase = "post_hover_enemy_prepare"
    print("Runtime smoke combat floats drawn over two adjacent live actors")
end
local function resetWait(smoke)
    smoke.waitPhase = nil
    smoke.waitFrames = 0
end

local function waitFrame(smoke, phase, reason)
    if smoke.waitPhase ~= phase then
        smoke.waitPhase = phase
        smoke.waitFrames = 0
    end
    smoke.waitFrames = smoke.waitFrames + 1
    check(smoke.waitFrames <= 180, reason or (phase .. " timed out waiting for a real game frame"))
end

local function getPosition(game, entityId)
    return game.world:getComponent(entityId, "Position")
end

local function occupiedForActor(game, x, y, ignoredId)
    for _, result in ipairs(game.world:query({"Position"})) do
        if result.id ~= ignoredId then
            local pos = result.components.Position
            if pos and pos.x == x and pos.y == y and
               (result.components.Player or result.components.Actor or result.components.Solid) then
                return true
            end
        end
    end
    return false
end

local function passable(game, x, y)
    local map = game:getSystem("MapRenderer")
    return map and x >= 1 and x <= map.width and y >= 1 and y <= map.height and not map:isSolid(x, y)
end

local function findCorridor(game, playerPosition)
    local map = game:getSystem("MapRenderer")
    local entrance = game.churchEntrancePos or (map and map.entrancePos)
    local function isEntrance(x, y)
        return entrance and entrance.x == x and entrance.y == y
    end
    for _, direction in ipairs(DIRECTIONS) do
        local firstX, firstY = playerPosition.x + direction.dx, playerPosition.y + direction.dy
        local secondX, secondY = playerPosition.x + direction.dx * 2, playerPosition.y + direction.dy * 2
        if direction.dx ~= 0 and not isEntrance(firstX, firstY) and not isEntrance(secondX, secondY) and
           passable(game, firstX, firstY) and passable(game, secondX, secondY) and
           not occupiedForActor(game, firstX, firstY) and not occupiedForActor(game, secondX, secondY) then
            return direction, {x = firstX, y = firstY}, {x = secondX, y = secondY}
        end
    end
    error("smoke could not find a clear two-tile forest corridor")
end
local function spawnPrototypeActor(game, prototypeId, position)
    check(game.prototypes and game.prototypes:has(prototypeId),
        "smoke actor prototype is unavailable: " .. tostring(prototypeId))
    local id = game.prototypes:spawn(prototypeId, {Position = copy(position)})
    check(id, "smoke could not spawn prototype actor: " .. tostring(prototypeId))
    game.world:removeComponent(id, "AIState")
    return id
end

local function findFreeActorTile(game, ignoredId)
    local id = playerId(game)
    local position = id and getPosition(game, id)
    local map = game:getSystem("MapRenderer")
    check(position and map, "smoke could not locate player or map for a local fixture")
    for radius = 1, 4 do
        for y = math.max(1, position.y - radius), math.min(map.height, position.y + radius) do
            for x = math.max(1, position.x - radius), math.min(map.width, position.x + radius) do
                if math.max(math.abs(x - position.x), math.abs(y - position.y)) == radius and
                   passable(game, x, y) and not occupiedForActor(game, x, y, ignoredId) then
                    return {x = x, y = y}
                end
            end
        end
    end
    error("smoke could not find a passable local actor fixture tile")
end

local function fixtureStats(hp, dodge)
    return {
        base = {strength = 10, agility = 0, sensing = 0, spirit = 0, magic = 0, tenacity = 0},
        current = {hp = hp, energy = 0},
        max = {hp = hp, energy = 0},
        computed = {
            physicalDamageBonus = 0, blockChance = 0, blockPower = 0,
            dodge = dodge or 0, hitRate = 0, critChance = 0,
            critMultiplier = 1.5, defense = 0, damageReduction = 0,
            armorPenetration = 0,
        },
        modifiers = {},
    }
end

local function spawnDamageTarget(game, position)
    local id = game.world:spawn({
        Position = copy(position),
        Actor = {prototypeId = "runtime_smoke_target", displayName = "Smoke Target", xpReward = 0},
        Renderable = {tileIndex = 3, sprite = MISSING_SPRITE_PATH, drawWidth = 24, drawHeight = 24},
        Stats = fixtureStats(500, -1000),
        Buffs = {activeBuffs = {}},
    })
    return id
end
local function findAdjacentActorTile(game, position)
    for _, direction in ipairs(DIRECTIONS) do
        local x, y = position.x + direction.dx, position.y + direction.dy
        if passable(game, x, y) and not occupiedForActor(game, x, y) then
            return {x = x, y = y}
        end
    end
    error("smoke could not find an open tile beside the combat-float actors")
end

local function getInputBufferSize(game)
    local input = game.inputSystem
    return input and numberOfKeys(input.keyBuffer) or 0
end

local function traceTargetEvents(game, smoke, targetId)
    local bus = busOf(game)
    check(bus and type(bus.on) == "function", "smoke could not observe the live game event bus")
    smoke.attackTrace = {uses = 0, damage = 0, misses = 0}
    bus:on("AbilityUsed", function(data)
        if data and data.entity == smoke.playerId and data.abilityId == "basic_attack" then
            smoke.attackTrace.uses = smoke.attackTrace.uses + 1
            smoke.attackTrace.targetX = data.targetX
            smoke.attackTrace.targetY = data.targetY
        end
    end)
    bus:on("DamageDealt", function(data)
        if data and data.target == targetId then smoke.attackTrace.damage = smoke.attackTrace.damage + 1 end
    end)
    bus:on("AttackMissed", function(data)
        if data and data.target == targetId then smoke.attackTrace.misses = smoke.attackTrace.misses + 1 end
    end)
end

local function logCount(feedback)
    return feedback and #(feedback.log or {}) or 0
end

local function assertCombatFeedback(game, smoke, minUses)
    local trace = smoke.attackTrace
    local feedback = feedbackOf(game)
    check(trace and trace.uses >= minUses,
        "real input did not resolve the expected starter basic-attack action")
    check(trace.damage + trace.misses > 0,
        "RuleEngine emitted neither target damage nor an attack miss for the real attack")
    check(feedback and #feedback.log > smoke.feedbackLogBeforeAttack,
        "CombatFeedback did not record the real attack result")
end

local function findItem(inv, itemId)
    for key, item in pairs(inv.items or {}) do
        if item.itemId == itemId then return key, item end
    end
    return nil, nil
end

local function ensureInventoryFixture(game, smoke)
    local id = playerId(game)
    local inventory = game.world:getComponent(id, "Inventory")
    local equipment = game.world:getComponent(id, "Equipment")
    local inventorySystem = game.world:getSystem("InventorySystem")
    check(inventory and equipment and inventorySystem, "player inventory/equipment systems are unavailable")

    local potionKey, potion = findItem(inventory, "consumable_health_potion")
    if not potionKey then
        local definition = ItemDefinitions.builtin.consumable_health_potion
        local row, col = inventorySystem:findFreeSlot(inventory, definition.gridWidth, definition.gridHeight)
        check(row and col, "smoke could not seed a real health potion into the player inventory")
        potionKey = inventorySystem:placeItem(inventory, definition.id, row, col, definition.gridWidth, definition.gridHeight)
        potion = inventory.items[potionKey]
    end

    local armorKey, armor = findItem(inventory, "equipment_leather_armor")
    if not armorKey then
        local definition = ItemDefinitions.builtin.equipment_leather_armor
        local row, col = inventorySystem:findFreeSlot(inventory, definition.gridWidth, definition.gridHeight)
        check(row and col, "smoke could not seed a real armor item into the player inventory")
        armorKey = inventorySystem:placeItem(inventory, definition.id, row, col, definition.gridWidth, definition.gridHeight)
        armor = inventory.items[armorKey]
    end

    -- A second, visually different potion so the captured inventory proves that
    -- each consumable draws its own dedicated icon.
    local energyKey, energy = findItem(inventory, "consumable_energy_potion")
    if not energyKey then
        local definition = ItemDefinitions.builtin.consumable_energy_potion
        local row, col = inventorySystem:findFreeSlot(inventory, definition.gridWidth, definition.gridHeight)
        check(row and col, "smoke could not seed a real energy potion into the player inventory")
        energyKey = inventorySystem:placeItem(inventory, definition.id, row, col, definition.gridWidth, definition.gridHeight)
        energy = inventory.items[energyKey]
    end
    check(energy and energy.row > 0 and energy.col > 0,
        "smoke energy potion is not in the inventory grid")
    local nonCommonDef = ItemDefinitions.builtin.weapon_battle_axe
    check(nonCommonDef and nonCommonDef.rarity == "uncommon",
        "smoke non-common rarity fixture is not a real uncommon built-in item")
    local nonCommonKey, nonCommon = findItem(inventory, nonCommonDef.id)
    if not nonCommonKey then
        local row, col = inventorySystem:findFreeSlot(inventory,
            nonCommonDef.gridWidth, nonCommonDef.gridHeight)
        check(row and col, "smoke could not seed the real uncommon battle axe into the player inventory")
        nonCommonKey = inventorySystem:placeItem(inventory, nonCommonDef.id,
            row, col, nonCommonDef.gridWidth, nonCommonDef.gridHeight)
        nonCommon = inventory.items[nonCommonKey]
    end
    check(nonCommon and nonCommon.row > 0 and nonCommon.col > 0,
        "smoke uncommon battle axe is not displayed in the inventory grid")
    check(equipment.slots.main_hand ~= nonCommonKey and equipment.slots.off_hand ~= nonCommonKey and
        equipment.slots.armor ~= nonCommonKey and equipment.slots.helmet ~= nonCommonKey,
        "smoke rarity fixture unexpectedly occupies an equipment slot")
    check(ItemDefinitions.builtin.consumable_health_potion.rarity == "common" and
        ItemDefinitions.builtin.equipment_leather_armor.rarity == "common",
        "smoke inventory fixture lost its actual common rarity examples")
    check(potion and potion.row > 0 and potion.col > 0, "smoke health potion is not in the inventory grid")
    check(armor and armor.row > 0 and armor.col > 0, "smoke armor is not in the inventory grid")
    check(potionKey ~= energyKey and
        (potion.row ~= energy.row or potion.col ~= energy.col),
        "the two visually distinct real potions must occupy separate inventory cells")

    local stats = game.world:getComponent(id, "Stats")
    check(stats and stats.current and stats.max, "player stats are unavailable for consumable fixture")
    stats.current.hp = math.max(1, stats.max.hp - 25)
    smoke.playerId = id
    smoke.potionKey = potionKey
    smoke.potionCell = {row = potion.row, col = potion.col}
    smoke.energyKey = energyKey
    smoke.energyCell = {row = energy.row, col = energy.col}
    smoke.armorKey = armorKey
    smoke.armorCell = {row = armor.row, col = armor.col}
    smoke.nonCommonItemKey = nonCommonKey
    smoke.nonCommonItemCell = {row = nonCommon.row, col = nonCommon.col}
    smoke.hpBeforePotion = stats.current.hp
end

local function navigateInventoryCursor(game, row, col)
    local cursorRow, cursorCol = InventoryUI.cursorRow, InventoryUI.cursorCol
    check(cursorRow and cursorCol, "inventory keyboard cursor is unavailable")
    local expectedBuffer = getInputBufferSize(game)
    local function press(direction)
        key(direction)
        check(getInputBufferSize(game) == expectedBuffer,
            "inventory key leaked into gameplay movement input")
    end
    while cursorRow < row do press("down"); cursorRow = InventoryUI.cursorRow end
    while cursorRow > row do press("up"); cursorRow = InventoryUI.cursorRow end
    while cursorCol < col do press("right"); cursorCol = InventoryUI.cursorCol end
    while cursorCol > col do press("left"); cursorCol = InventoryUI.cursorCol end
    check(InventoryUI.cursorRow == row and InventoryUI.cursorCol == col,
        "real inventory keyboard navigation did not select the fixture item")
end

local function allActors(game)
    return game.world:query({"Actor", "Position"})
end

local function isBossActor(actor)
    return actor and (actor.isBoss == true or actor.prototypeId == "mad_blue_wolf" or actor.id == "mad_blue_wolf")
end

local function spawnBossFromPrototype(game, position)
    local prototype = game.prototypes and game.prototypes:get("mad_blue_wolf")
    check(prototype and prototype.Actor and prototype.Actor.isBoss == true,
        "mad_blue_wolf boss prototype is unavailable for the deterministic smoke fixture")
    local components = copy(prototype)
    components.Position = copy(position)
    components.AIState = nil
    return game.world:spawn(components)
end

local function moveOrSpawnVisibleBoss(game, smoke, makeNew)
    local position = findFreeActorTile(game)
    local bossId
    if not makeNew then
        for _, result in ipairs(allActors(game)) do
            if isBossActor(result.components.Actor) then
                bossId = result.id
                break
            end
        end
    end
    if bossId then
        game.world:setComponent(bossId, "Position", copy(position))
        game.world:removeComponent(bossId, "AIState")
        local actor = game.world:getComponent(bossId, "Actor")
        check(actor and actor.isBoss == true, "relocated world boss lost its boss identity")
    else
        bossId = spawnBossFromPrototype(game, position)
    end
    smoke.bossId = bossId
    smoke.bossPosition = position
    return bossId
end

local function assertVisibleBoss(game, smoke)
    local bossId = smoke.bossId
    local actor = game.world:getComponent(bossId, "Actor")
    local position = getPosition(game, bossId)
    local fog = game.world:getSystem("FogOfWar")
    local stats = game.world:getComponent(bossId, "Stats")
    check(isBossActor(actor) and position and stats, "visible boss fixture lacks real actor, position, or stats")
    check(fog and fog:isVisible(position.x, position.y), "boss fixture is not visible in current FogOfWar")
    if game.visibleBoss ~= nil then
        local visibleId = type(game.visibleBoss) == "table"
            and (game.visibleBoss.entity or game.visibleBoss.id or game.visibleBoss.entityId)
            or game.visibleBoss
        check(visibleId == bossId, "game HUD's visibleBoss does not identify the visible boss fixture")
    else
        error("game.visibleBoss is not exposed for the real Boss HUD assertion")
    end
    check(stats.current and stats.max and stats.max.hp > 0 and stats.current.hp > 0,
        "Boss HUD fixture has no live health state")
    local bossBounds = Layout.BOSS
    check(Layout.hitTest(bossBounds.x + bossBounds.w / 2,
        bossBounds.y + bossBounds.h / 2, "hud") == "boss",
        "visible boss status has no authored HUD hit target")
end

local function killWithRuleEngine(game, sourceId, targetId)
    check(game.ruleEngine and type(game.ruleEngine.applyEffect) == "function",
        "live RuleEngine.applyEffect is unavailable")
    local result = game.ruleEngine:applyEffect("damage_fire", sourceId, targetId, {
        baseValue = 100000,
        cannotMiss = true,
    })
    check(result and result.success == true and result.actualDamage > 0,
        "live RuleEngine did not resolve deterministic fixture damage")
    return result
end

local function containsLog(feedback, fragment)
    for _, entry in ipairs(feedback and feedback.log or {}) do
        local value = entry.text or entry.message or ""
        if value:find(fragment, 1, true) then return true end
    end
    return false
end

local function runReferences(game)
    local world = game.world
    return {
        world = world,
        bus = busOf(game),
        ruleEngine = game.ruleEngine,
        fog = world and world:getSystem("FogOfWar"),
        feedback = feedbackOf(game),
        runId = game.runId,
    }
end

local function assertFreshRun(game, previous, context)
    local current = runReferences(game)
    check(current.world and current.world ~= previous.world, context .. ": world was reused")
    check(current.bus and current.bus ~= previous.bus, context .. ": event bus was reused")
    check(current.world.eventBus == current.bus, context .. ": new world is not bound to the new event bus")
    check(current.ruleEngine and current.ruleEngine ~= previous.ruleEngine and
        current.ruleEngine.world == current.world, context .. ": RuleEngine was not recreated for the new world")
    check(current.fog and current.fog ~= previous.fog and current.fog.world == current.world,
        context .. ": FogOfWar was not recreated for the new world")
    check(current.feedback and current.feedback ~= previous.feedback and
        current.feedback.world == current.world and current.feedback.bus == current.bus,
        context .. ": CombatFeedback was not recreated on the new event bus")
    if game.events ~= nil then check(game.events == current.bus, context .. ": game.events kept a stale bus") end
    if game.eventBus ~= nil then check(game.eventBus == current.bus, context .. ": game.eventBus kept a stale bus") end
    check(type(current.runId) == "number" and current.runId == previous.runId + 1,
        context .. ": runId did not advance exactly once")
    check(game.gameState == "playing", context .. ": restart did not return to playing")
    check(playerId(game) ~= nil, context .. ": fresh world has no player")
    local position = getPosition(game, playerId(game))
    check(position and type(current.fog.explored) == "table", context .. ": fresh fog has no player or explored map")
    for y, row in ipairs(current.fog.explored) do
        for x, explored in ipairs(row) do
            if explored then
                check(math.max(math.abs(x - position.x), math.abs(y - position.y)) <= current.fog.viewRange,
                    context .. ": stale explored cell leaked outside fresh player vision at " .. x .. "," .. y)
            end
        end
    end
    return current
end

local function assertFreshHintOnly(game, current, context)
    local feedback = current.feedback
    check(type(feedback.log) == "table" and #feedback.log == 1,
        context .. ": fresh feedback contains stale or unexpected log entries")
    check((feedback.log[1].text or ""):find("远处传来狼嚎", 1, true) ~= nil,
        context .. ": the only fresh feedback entry is not the new-run BossHint")
    check(type(feedback.labels) == "table" and #feedback.labels == 0,
        context .. ": fresh feedback contains stale floating labels")
    check(next(feedback.handledDeaths or {}) == nil,
        context .. ": fresh feedback retained handled death entries")
    check(next(feedback.pendingTicks or {}) == nil,
        context .. ": fresh feedback retained pending status ticks")
end

local function isInputAllowed(game)
    local turn = game.turnSystem
    return not turn or type(turn.isInputAllowed) ~= "function" or turn:isInputAllowed()
end

local function screenPointForTile(game, tileX, tileY, cameraOverride)
    local width, height = love.graphics.getDimensions()
    local input = game.inputSystem
    local rendered = input and input.renderedCamera
    check(rendered, "screen targeting has no completed world draw transform")
    check(rendered.screenWidth == width and rendered.screenHeight == height,
        "screen targeting dimensions differ from the latest presented world frame")
    local scale = rendered.scale
    check(scale == game.lastWorldScale, "screen targeting scale differs from the last world draw")
    local cameraX = cameraOverride and cameraOverride.x or rendered.x
    local cameraY = cameraOverride and cameraOverride.y or rendered.y
    local x, y = Coordinates.tileToScreen(tileX, tileY, cameraX, cameraY,
        rendered.screenWidth, rendered.screenHeight, scale)
    return math.floor((x + Config.TILE_SIZE / 2) * scale),
        math.floor((y + Config.TILE_SIZE / 2) * scale)
end
function RuntimeSmokeExtended.setPointerToTileForCamera(game, tileX, tileY, cameraX, cameraY)
    local x, y = screenPointForTile(game, tileX, tileY, {x = cameraX, y = cameraY})
    check(love.mouse and type(love.mouse.setPosition) == "function" and
        type(love.mouse.getPosition) == "function",
        "LÖVE pointer API unavailable for the capture-only aim preview")
    love.mouse.setPosition(x, y)
    local actualX, actualY = love.mouse.getPosition()
    check(actualX == x and actualY == y, "aim preview pointer did not reach the actual target tile")
    return x, y
end

function RuntimeSmokeExtended.assertTileTransform(game, tileX, tileY, context)
    local input = game.inputSystem
    check(input and type(input._screenToWorldTile) == "function",
        (context or "smoke tile transform") .. " lacks the live input tile conversion")
    local x, y = screenPointForTile(game, tileX, tileY)
    local actualX, actualY = input:_screenToWorldTile(x, y)
    check(actualX == tileX and actualY == tileY,
        string.format("%s mapped source tile %d,%d to %s,%s",
            context or "smoke tile transform", tileX, tileY,
            tostring(actualX), tostring(actualY)))
end

local EXPECTED_K_SKILLS = {
    "basic_attack",
    "gs_step_slash",
    "gs_heavy_cleave",
    "gs_stance",
    "gs_wolf_leap",
    "gs_brutal_training",
}
local LEGACY_SKILL_IDS = {
    punch = true, heal = true, fireball = true, passive_strength = true,
}

local function assertDrawnKSkillRows(modal)
    check(type(CharacterModal.getButtons) == "function" and
        type(modal.getButtons) == "function",
        "character modal public drawn-button API is unavailable")
    local buttons = CharacterModal.getButtons()
    check(type(buttons) == "table" and buttons == modal:getButtons(),
        "module and live character modal did not publish the same drawn hitboxes")

    local rows = {}
    for _, button in ipairs(buttons) do
        check(not LEGACY_SKILL_IDS[button.id],
            "K modal exposed a legacy skill id: " .. tostring(button.id))
        if button.kind == "skill_action" then
            check(button.index and not rows[button.index],
                "K modal has duplicate skill action index " .. tostring(button.index))
            rows[button.index] = button
        end
    end
    for index, skillId in ipairs(EXPECTED_K_SKILLS) do
        local button = rows[index]
        local expected = Layout.skillAction(index)
        check(button and button.id == skillId,
            string.format("K modal row %d must be %s", index, skillId))
        check(button.x == expected.x and button.y == expected.y and
            button.w == expected.w and button.h == expected.h,
            string.format("K modal row %d hitbox differs from Layout.skillAction", index))
        local x, y = button.x + button.w / 2, button.y + button.h / 2
        local kind, hitIndex = Layout.hitTest(x, y, "k")
        check(kind == "skill_action" and hitIndex == index,
            string.format("K modal row %d drawn hitbox resolves to %s/%s",
                index, tostring(kind), tostring(hitIndex)))
    end
    local count = 0
    for _ in pairs(rows) do count = count + 1 end
    check(count == #EXPECTED_K_SKILLS,
        string.format("K modal must expose exactly %d fixed Greatsword skill rows, got %d",
            #EXPECTED_K_SKILLS, count))
    return rows
end

local function clickLayoutTarget(rect, state, expectedKind, expectedIndex, context)
    check(rect and rect.x and rect.y and rect.w and rect.h,
        (context or "native UI click") .. " has no authored rectangle")
    local x, y = rect.x + rect.w / 2, rect.y + rect.h / 2
    check(Layout.inside(rect, x, y), (context or "native UI click") .. " center is outside its drawn target")
    local kind, index = Layout.hitTest(x, y, state)
    check(kind == expectedKind and index == expectedIndex,
        string.format("%s resolves to %s/%s rather than %s/%s",
            context or "native UI click", tostring(kind), tostring(index),
            tostring(expectedKind), tostring(expectedIndex)))
    mouse(x, y, 1)
end
local function setPointerToLayoutRect(rect, state, expectedKind, expectedA, expectedB, context)
    check(rect and rect.x and rect.y and rect.w and rect.h,
        (context or "native UI hover") .. " has no authored rectangle")
    local x, y = rect.x + rect.w / 2, rect.y + rect.h / 2
    local kind, a, b = Layout.hitTest(x, y, state)
    check(kind == expectedKind and a == expectedA and b == expectedB,
        string.format("%s resolves to %s/%s/%s rather than %s/%s/%s",
            context or "native UI hover", tostring(kind), tostring(a), tostring(b),
            tostring(expectedKind), tostring(expectedA), tostring(expectedB)))
    check(love.mouse and type(love.mouse.setPosition) == "function" and
        type(love.mouse.getPosition) == "function",
        "LÖVE pointer position API is unavailable for native UI hover")
    love.mouse.setPosition(x, y)
    local actualX, actualY = love.mouse.getPosition()
    check(actualX == x and actualY == y,
        string.format("%s pointer moved to %s,%s instead of its designed target",
            context or "native UI hover", tostring(actualX), tostring(actualY)))
    if type(love.mousemoved) == "function" then love.mousemoved(x, y, 0, 0) end
    return x, y
end

local function selectDrawnSkillUnlock(modal)
    local rows = assertDrawnKSkillRows(modal)
    local button = rows[3]
    check(button.id == "gs_heavy_cleave" and button.enabled == true,
        "drawn Greatsword heavy cleave action is not enabled for the smoke skill-point fixture")
    return {id = button.id, slot = 3, button = button}
end
local function setPointerToTile(game, tileX, tileY)
    local x, y = screenPointForTile(game, tileX, tileY)
    check(love.mouse and type(love.mouse.setPosition) == "function" and
        type(love.mouse.getPosition) == "function",
        "LÖVE pointer position API is unavailable for real hover smoke")
    love.mouse.setPosition(x, y)
    local actualX, actualY = love.mouse.getPosition()
    check(actualX == x and actualY == y,
        string.format("real pointer warp moved to %s,%s instead of %d,%d",
            tostring(actualX), tostring(actualY), x, y))
    return x, y
end
local function tileHasGroundItem(game, x, y)
    for _, result in ipairs(game.world:query({"Position", "InventoryItem"})) do
        local position = result.components.Position
        if position and position.x == x and position.y == y then return result.id end
    end
    return nil
end

local function canHoverWorldTile(game, x, y)
    local fog = game:getSystem("FogOfWar")
    if not passable(game, x, y) or not fog or not fog:isVisible(x, y) or
        occupiedForActor(game, x, y) then
        return false
    end
    local screenX, screenY = screenPointForTile(game, x, y)
    return not Layout.inside(Layout.DOCK, screenX, screenY) and
        not Layout.inside(Layout.CONSOLE, screenX, screenY)
end

local function findVisibleOpenTile(game, excluded)
    local id = playerId(game)
    local center = id and getPosition(game, id)
    check(center, "smoke could not locate player for a visible hover fixture")
    for radius = 1, 8 do
        for y = center.y - radius, center.y + radius do
            for x = center.x - radius, center.x + radius do
                local key = x .. "," .. y
                if math.max(math.abs(x - center.x), math.abs(y - center.y)) == radius and
                    not (excluded and excluded[key]) and canHoverWorldTile(game, x, y) and
                    not tileHasGroundItem(game, x, y) then
                    return {x = x, y = y}
                end
            end
        end
    end
    error("smoke could not find a visible, passable open tile for a real hover fixture")
end

local function findOrSpawnVisibleGroundItem(game)
    local playerPosition = getPosition(game, playerId(game))
    local candidates = {}
    for _, result in ipairs(game.world:query({"Position", "InventoryItem"})) do
        local position = result.components.Position
        if position and canHoverWorldTile(game, position.x, position.y) then
            candidates[#candidates + 1] = {
                id = result.id,
                position = copy(position),
                distance = math.abs(position.x - playerPosition.x) +
                    math.abs(position.y - playerPosition.y),
            }
        end
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)
    if candidates[1] then return candidates[1].position, candidates[1].id end

    local position = findVisibleOpenTile(game)
    local potionId = ItemDefinitions.builtin.consumable_health_potion.id
    check(type(game.spawnGroundItems) == "function" and
        game:spawnGroundItems({{x = position.x, y = position.y, itemId = potionId}}) == 1,
        "smoke could not seed a real potion on a visible open tile")
    local entityId = tileHasGroundItem(game, position.x, position.y)
    check(entityId, "smoke ground-item seed did not produce a live inventory item")
    return position, entityId
end



local function beginHoverCapture(game, smoke, kind, position, entityId, captureName, nextPhase)
    local fog = game:getSystem("FogOfWar")
    check(position and fog and fog:isVisible(position.x, position.y),
        "hover smoke target is not on a visible tile")
    check(game.gameState == "playing" and not game.inventoryVisible and
        not (game.characterModal and game.characterModal:isOpen()),
        "hover smoke requires active gameplay with bag and modal closed")
    if kind == "entity" then
        local actor = entityId and game.world:getComponent(entityId, "Actor")
        local actorPosition = entityId and game.world:getComponent(entityId, "Position")
        check(actor and not game.world:getComponent(entityId, "Player") and actorPosition and
            actorPosition.x == position.x and actorPosition.y == position.y,
            "hover smoke enemy target is not a directly visible non-player actor")
    elseif kind == "tile" then
        local itemEntityId = entityId
        if itemEntityId then
            local itemPosition = game.world:getComponent(itemEntityId, "Position")
            check(game.world:getComponent(itemEntityId, "InventoryItem") and itemPosition and
                itemPosition.x == position.x and itemPosition.y == position.y,
                "hover smoke item id does not match the live ground item position")
        else
            for _, result in ipairs(game.world:query({"Position", "InventoryItem"})) do
                local itemPos = result.components.Position
                if itemPos and itemPos.x == position.x and itemPos.y == position.y then
                    itemEntityId = result.id
                    break
                end
            end
        end
        check(itemEntityId, "hover smoke tile has no live ground item")
        smoke.hoverItemEntityId = itemEntityId
        entityId = itemEntityId
    else
        error("unknown smoke hover target kind: " .. tostring(kind))
    end
    local x, y = setPointerToTile(game, position.x, position.y)
    check(not Layout.inside(Layout.DOCK, x, y) and
        not Layout.inside(Layout.CONSOLE, x, y),
        "real world hover pointer overlaps an authored HUD input region")
    smoke.hoverFixture = {
        kind = kind,
        position = copy(position),
        entityId = entityId,
        captureName = captureName,
        nextPhase = nextPhase,
        screenX = x,
        screenY = y,
        frames = 0,
    }
    smoke.phase = "post_hover_draw"
end

local function hoverWasPublished(game, fixture)
    local hoveredEntity = game.hoveredEntity
    local hoveredEntityId = type(hoveredEntity) == "table" and hoveredEntity.id or hoveredEntity
    if hoveredEntityId ~= fixture.entityId then return false end
    if fixture.kind == "entity" then return true end
    local hoveredTile = game.hoveredTile
    return type(hoveredTile) == "table" and hoveredTile.x == fixture.position.x and
        hoveredTile.y == fixture.position.y
end

function RuntimeSmokeExtended.finishHoverFrame(game, smoke)
    local fixture = smoke.hoverFixture
    if smoke.phase ~= "post_hover_draw" or not fixture then return end
    local x, y = love.mouse.getPosition()
    check(x == fixture.screenX and y == fixture.screenY,
        "pointer moved away from its real smoke hover target before draw")
    if hoverWasPublished(game, fixture) then
        print("Runtime smoke hover published: " .. fixture.captureName)
    else
        fixture.frames = fixture.frames + 1
        if fixture.frames < 30 then return end
        RuntimeSmokeExtended.markCapturePendingPlatform(smoke, fixture.captureName)
        print("Runtime smoke capture pending-platform: " .. fixture.captureName)
        smoke.hoverPendingFailure = "required live hover was not published: " .. fixture.captureName
        if not smoke.captureDir then game:failRuntimeSmoke(smoke.hoverPendingFailure) end
    end
    RuntimeSmokeExtended.requestCapture(smoke, fixture.captureName)
    smoke.phase = fixture.nextPhase
    smoke.hoverFixture = nil
end

local function prepareProgressionPoint(game, id)
    local player = game.world:getComponent(id, "Player")
    check(player, "player progression component is unavailable")
    player.skillPoints = math.max(1, player.skillPoints or 0)
end

local function seedDeathAttacker(game)
    local position = findFreeActorTile(game)
    return game.world:spawn({
        Position = copy(position),
        Actor = {prototypeId = "runtime_smoke_attacker", displayName = "Smoke Attacker", xpReward = 0},
        Renderable = {tileIndex = 3, sprite = MISSING_SPRITE_PATH, drawWidth = 24, drawHeight = 24},
        Stats = fixtureStats(100, 0),
        Buffs = {activeBuffs = {}},
    })
end

local function triggerBossFixture(game, smoke, makeNew)
    local position = findFreeActorTile(game)
    if makeNew then
        smoke.bossId = spawnBossFromPrototype(game, position)
        smoke.bossPosition = position
    else
        moveOrSpawnVisibleBoss(game, smoke, false)
    end
    smoke.bossFixtureCount = (smoke.bossFixtureCount or 0) + 1
    smoke.phase = "post_boss_visibility_wait"
    resetWait(smoke)
end

local function captureOldRun(game)
    local current = runReferences(game)
    check(current.world and current.bus and current.ruleEngine and current.fog and current.feedback,
        "smoke cannot snapshot live run references before restart")
    return current
end

local function restartThroughCallback(game, smoke, context)
    smoke.previousRun = captureOldRun(game)
    key("r")
    smoke.freshRun = assertFreshRun(game, smoke.previousRun, context)
    resetWait(smoke)
end
local function findEmptyLeapLanding(game, origin)
    local map = game:getSystem("MapRenderer")
    local fog = game:getSystem("FogOfWar")
    local entrance = game.churchEntrancePos or (map and map.entrancePos)
    for _, direction in ipairs(DIRECTIONS) do
        local x, y = origin.x + direction.dx * 2, origin.y + direction.dy * 2
        local isEntrance = entrance and entrance.x == x and entrance.y == y
        if not isEntrance and passable(game, x, y) and not occupiedForActor(game, x, y) and
            not tileHasGroundItem(game, x, y) and (not fog or fog:isVisible(x, y)) and
            Coordinates.hasLineOfSight(origin.x, origin.y, x, y,
                function(tx, ty) return map:isSolid(tx, ty) end) then
            return {x = x, y = y}
        end
    end
    error("smoke could not find a legal empty, visible two-tile Wolf Leap landing")
end

local STEP_SLASH_DIRECTIONS = {
    {dx = 1, dy = 0}, {dx = -1, dy = 0}, {dx = 0, dy = 1}, {dx = 0, dy = -1},
}

local function findStepSlashFormation(game, origin)
    local map = game:getSystem("MapRenderer")
    local fog = game:getSystem("FogOfWar")
    local entrance = game.churchEntrancePos or (map and map.entrancePos)
    for _, direction in ipairs(STEP_SLASH_DIRECTIONS) do
        local step = {x = origin.x + direction.dx, y = origin.y + direction.dy}
        local center = {x = step.x + direction.dx, y = step.y + direction.dy}
        local flankX, flankY = -direction.dy, direction.dx
        local targets = {
            center,
            {x = center.x + flankX, y = center.y + flankY},
            {x = center.x - flankX, y = center.y - flankY},
        }
        local stepIsEntrance = entrance and entrance.x == step.x and entrance.y == step.y
        local valid = not stepIsEntrance and passable(game, step.x, step.y) and
            not occupiedForActor(game, step.x, step.y) and not tileHasGroundItem(game, step.x, step.y) and
            (not fog or fog:isVisible(step.x, step.y))
        for _, target in ipairs(targets) do
            if not passable(game, target.x, target.y) or occupiedForActor(game, target.x, target.y) or
                tileHasGroundItem(game, target.x, target.y) or
                (fog and not fog:isVisible(target.x, target.y)) or
                not Coordinates.hasLineOfSight(step.x, step.y, target.x, target.y,
                    function(tx, ty) return map:isSolid(tx, ty) end) then
                valid = false
                break
            end
            local pushX = target.x + (target.x > step.x and 1 or target.x < step.x and -1 or 0)
            local pushY = target.y + (target.y > step.y and 1 or target.y < step.y and -1 or 0)
            if not passable(game, pushX, pushY) or occupiedForActor(game, pushX, pushY) or
                tileHasGroundItem(game, pushX, pushY) then
                valid = false
                break
            end
        end
        if valid then return {step = step, center = center, targets = targets} end
    end
    error("smoke could not find an empty adjacent Step Slash tile with a visible center/flank arc")
end

local function bindSkillE2ETrace(game, smoke)
    if smoke.skillE2ETraceListenersBound then return end
    local bus = busOf(game)
    check(bus and type(bus.on) == "function", "skill E2E smoke cannot observe the live event bus")
    local function current(data)
        local trace = smoke.skillE2ETrace
        return trace and data and data.entity == trace.playerId and data.abilityId == trace.abilityId
            and trace or nil
    end
    bus:on("AbilityUse", function(data)
        local trace = current(data)
        if trace then
            trace.requests[#trace.requests + 1] = {x = data.targetX, y = data.targetY}
        end
    end)
    bus:on("AbilityUsed", function(data)
        local trace = current(data)
        if trace then
            trace.successes[#trace.successes + 1] = {
                x = data.targetX, y = data.targetY, castId = data.castId,
            }
        end
    end)
    bus:on("AbilityUseFailed", function(data)
        local trace = current(data)
        if trace then trace.failures[#trace.failures + 1] = data.reason end
    end)
    bus:on("PlayerTurnEnd", function()
        local trace = smoke.skillE2ETrace
        if trace then trace.playerTurnEnds = trace.playerTurnEnds + 1 end
    end)
    bus:on("TurnEnd", function()
        local trace = smoke.skillE2ETrace
        if trace then trace.turnEnds = trace.turnEnds + 1 end
    end)
    bus:on("EnergyRestored", function(data)
        local trace = smoke.skillE2ETrace
        if trace and data and data.target == trace.playerId and data.effectId == "turn_end_regen" then
            trace.turnEndEnergyRestores = trace.turnEndEnergyRestores + 1
            trace.turnEndEnergyRestored = trace.turnEndEnergyRestored + (data.actualAmount or data.amount or 0)
        end
    end)
    local function recordTargetResult(data, outcome)
        local trace = smoke.skillE2ETrace
        if not trace or not data or data.source ~= trace.playerId or data.abilityId ~= trace.abilityId then
            return
        end
        if not trace.expectedTargets or not trace.expectedTargets[data.target] then
            trace.unexpectedTargetEvents = trace.unexpectedTargetEvents + 1
            return
        end
        local result = trace.targetResults[data.target]
        result[outcome] = result[outcome] + 1
        if outcome == "damage" then result.actualDamage = result.actualDamage + (data.actualDamage or 0) end
    end
    bus:on("DamageDealt", function(data) recordTargetResult(data, "damage") end)
    bus:on("AttackMissed", function(data) recordTargetResult(data, "miss") end)
    smoke.skillE2ETraceListenersBound = true
end

local function beginSkillE2EAction(game, smoke, abilityId, targetIds)
    local stats = game.world:getComponent(smoke.playerId, "Stats")
    local ability = game.world:getComponent(smoke.playerId, "Ability")
    local definition = game.ruleEngine:getAbilityDef(abilityId)
    check(stats and ability and definition, "skill E2E action lacks actual stats, ability, or definition")
    local expectedTargets
    local targetResults = {}
    if targetIds then
        expectedTargets = {}
        for _, id in ipairs(targetIds) do
            expectedTargets[id] = true
            targetResults[id] = {damage = 0, miss = 0, actualDamage = 0}
        end
    end
    smoke.skillE2ETrace = {
        playerId = smoke.playerId,
        abilityId = abilityId,
        expectedTargets = expectedTargets,
        targetResults = targetResults,
        requests = {},
        successes = {},
        failures = {},
        playerTurnEnds = 0,
        turnEnds = 0,
        unexpectedTargetEvents = 0,
        turnCountBefore = game.turnSystem:getTurnCount(),
        energyBefore = stats.current.energy,
        energyMaximum = stats.max.energy,
        turnEndEnergyRestores = 0,
        turnEndEnergyRestored = 0,
        cooldownBefore = ability.cooldowns[abilityId] or 0,
        definition = definition,
    }
end

local function assertSkillActionEvents(trace, requestTarget, resolvedTarget)
    check(#trace.requests == 1 and #trace.successes == 1 and #trace.failures == 0,
        trace.abilityId .. " must resolve exactly one successful real AbilityUse")
    check(trace.requests[1].x == requestTarget.x and trace.requests[1].y == requestTarget.y,
        trace.abilityId .. " AbilityUse did not use the clicked tile")
    check(trace.successes[1].x == resolvedTarget.x and trace.successes[1].y == resolvedTarget.y,
        trace.abilityId .. " AbilityUsed did not report its actual resolved target")
    check(trace.playerTurnEnds == 1 and trace.turnEnds <= 1 and trace.unexpectedTargetEvents == 0,
        trace.abilityId .. " emitted duplicate turn ends or unrelated target results")
end
local function dispatchSkillE2EClick(game, smoke, abilityId, keyName, clickTile, resolvedTile, targetIds)
    check(isInputAllowed(game) and not (game.characterModal and game.characterModal:isOpen()) and
        not game.inventoryVisible and game.gameState == "playing",
        "skill E2E input started outside normal gameplay")
    local tween = game.world:getComponent(smoke.playerId, "PositionTween")
    check(not (tween and tween.active), "skill E2E mouse click must not occur during a position tween")
    local input = game.inputSystem
    local slot = tonumber(keyName)
    check(input:getHotbarAbility(slot) == abilityId,
        abilityId .. " is not available on its real fixed keyboard hotbar slot")
    local before = copy(getPosition(game, smoke.playerId))
    beginSkillE2EAction(game, smoke, abilityId, targetIds)
    local trace = smoke.skillE2ETrace
    local x, y = screenPointForTile(game, clickTile.x, clickTile.y)
    local mappedX, mappedY = input:_screenToWorldTile(x, y)
    check(mappedX == clickTile.x and mappedY == clickTile.y and
        not Layout.inside(Layout.DOCK, x, y) and not Layout.inside(Layout.CONSOLE, x, y),
        abilityId .. " E2E mouse click does not map to its legal world tile")
    key(keyName)
    check(input.aimMode and input:getPendingAbility() == abilityId and
        #trace.requests == 0 and #trace.successes == 0 and trace.playerTurnEnds == 0 and
        game.turnSystem:getTurnCount() == trace.turnCountBefore,
        abilityId .. " keyboard activation did not enter aim without consuming a turn")
    mouse(x, y, 1)
    check(not input.aimMode and not input.pendingAbilityId,
        abilityId .. " real mouse callback did not release its aim")
    assertSkillActionEvents(trace, clickTile, resolvedTile)
    check(game.turnSystem:getTurnCount() == trace.turnCountBefore and trace.turnEnds == 0,
        abilityId .. " ended a turn more than once before normal enemy-turn completion")
    local ability = game.world:getComponent(smoke.playerId, "Ability")
    local stats = game.world:getComponent(smoke.playerId, "Stats")
    local cost = (trace.definition.cost or {}).energy or 0
    check(stats.current.energy == trace.energyBefore - cost and
        ability.cooldowns[abilityId] == (trace.definition.cooldown or 0),
        abilityId .. " failed to apply exactly one immediate cost/cooldown")
    local position = getPosition(game, smoke.playerId)
    check(position and position.x == clickTile.x and position.y == clickTile.y and
        (position.x ~= before.x or position.y ~= before.y),
        abilityId .. " successful input did not move the player to its legal clicked tile")
    for _, targetId in ipairs(targetIds or {}) do
        local result = trace.targetResults[targetId]
        check(result and result.damage + result.miss == 1 and
            (result.miss == 1 or result.actualDamage > 0),
            abilityId .. " did not emit exactly one damage-or-miss result for target " .. tostring(targetId))
    end
    check(trace.unexpectedTargetEvents == 0,
        abilityId .. " emitted damage-or-miss feedback for an unexpected target")
    return trace
end

local function abilityTurnComplete(game, smoke, trace, reason)
    local turnSystem = game.turnSystem
    if trace.turnEnds == 0 or not isInputAllowed(game) or
        turnSystem:getTurnCount() < trace.turnCountBefore + 1 then
        waitFrame(smoke, smoke.phase, reason)
        return false
    end
    check(trace.turnEnds == 1 and turnSystem:getTurnCount() == trace.turnCountBefore + 1,
        trace.abilityId .. " did not consume exactly one complete turn")
    check(trace.playerTurnEnds == 1 and isInputAllowed(game),
        trace.abilityId .. " did not return exactly once to the player turn")
    local ability = game.world:getComponent(smoke.playerId, "Ability")
    local stats = game.world:getComponent(smoke.playerId, "Stats")
    local expectedCooldown = math.max(0,
        trace.cooldownBefore + (trace.definition.cooldown or 0) - 1)
    check(ability.cooldowns[trace.abilityId] == expectedCooldown,
        trace.abilityId .. " cooldown did not advance exactly once at TurnEnd")
    local cost = (trace.definition.cost or {}).energy or 0
    local expectedEnergy = math.min(trace.energyMaximum,
        trace.energyBefore - cost + trace.turnEndEnergyRestored)
    check(trace.turnEndEnergyRestores == 1 and stats.current.energy == expectedEnergy,
        trace.abilityId .. " did not charge once and apply only its actual TurnEnd energy restore")
    return true
end

function RuntimeSmokeExtended.afterUpdate(game, smoke)
    if smoke.captureInFlight and smoke.phase ~= "post_aim_click" then return end
    if smoke.artFixture then
        RuntimeSmokeArt.afterUpdate(game, smoke, RuntimeSmokeExtended.requestCapture)
        return
    end
    local id = playerId(game)

    if smoke.phase == "post_setup" then
        check(game.currentMapType == "forest", "extended smoke did not begin after the forest round trip")
        check(game.gameState == "playing", "game did not start smoke interactions in playing state")
        check(id and game.world and game.inputSystem, "live player/input system is unavailable")
        local ability = game.world:getComponent(id, "Ability")
        check(ability and ability.hotbar and ability.hotbar[1] == "basic_attack" and
            ability.abilities and ability.abilities.basic_attack,
            "starter hotbar slot 1 is not the unlocked real basic attack")
        smoke.playerId = id
        local playerPosition = getPosition(game, id)
        local direction, first, target = findCorridor(game, playerPosition)
        smoke.moveDirection = direction
        smoke.positionBeforeMove = copy(playerPosition)
        smoke.movedPosition = first
        smoke.targetPosition = target
        smoke.targetId = spawnPrototypeActor(game, "orc", target)
        local excluded = {
            [first.x .. "," .. first.y] = true,
            [target.x .. "," .. target.y] = true,
        }
        local fallbackPosition = findVisibleOpenTile(game, excluded)
        smoke.missingSpriteId = spawnDamageTarget(game, fallbackPosition)
        smoke.missingSpritePath = MISSING_SPRITE_PATH
        traceTargetEvents(game, smoke, smoke.targetId)
        smoke.feedbackLogBeforeAttack = logCount(feedbackOf(game))
        key(direction.key)
        smoke.phase = "post_move_wait"
        resetWait(smoke)

    elseif smoke.phase == "post_move_wait" then
        local position = getPosition(game, smoke.playerId)
        if position and position.x == smoke.movedPosition.x and position.y == smoke.movedPosition.y then
            if smoke.captureDir then RuntimeSmokeExtended.requestCapture(smoke, "hud_missing_sprite_fallback") end
            smoke.phase = "post_aim_dispatch"
            resetWait(smoke)
        else
            waitFrame(smoke, smoke.phase, "real key movement did not move the player through MovementSystem")
        end

    elseif smoke.phase == "post_aim_dispatch" then
        local renderer = game.world:getSystem("RenderSystem")
        local targetPosition = getPosition(game, smoke.targetId)
        check(targetPosition, "canonical Orc target disappeared before aim preview setup")
        check(renderer and RenderSystem.MISSING_SPRITE and
            renderer.spriteCache[smoke.missingSpritePath] == RenderSystem.MISSING_SPRITE,
            "real visible entity draw did not cache the missing sprite for fallback rendering")
        local fallbackPosition = getPosition(game, smoke.missingSpriteId)
        check(fallbackPosition, "isolated missing-sprite fallback entity disappeared before its real draw")
        local fog = game.world:getSystem("FogOfWar")
        check(fog and fog:isVisible(fallbackPosition.x, fallbackPosition.y),
            "isolated missing-sprite fallback actor was not visible during its actual rendered frame")
        local fallbackRendered = false
        local targetRendered = false
        for _, entity in ipairs(renderer:getEntityPositions(game.world)) do
            if entity.entityId == smoke.missingSpriteId then fallbackRendered = true end
            if entity.entityId == smoke.targetId then targetRendered = true end
        end
        check(fallbackRendered, "isolated missing-sprite actor was not included in the live render list")
        check(targetRendered, "canonical Orc target was not included in the live render list")
        game.world:despawn(smoke.missingSpriteId, "isolated smoke fallback verified")
        game.world:processDespawns()
        check(isInputAllowed(game), "player turn did not return after real movement")
        local input = game.inputSystem
        clickLayoutTarget(Layout.hotbarSlot(1), "hud", "hotbar", 1, "basic attack HUD aim toggle")
        check(input.aimMode and input:getPendingAbility() == "basic_attack",
            "mouse hotbar click did not enter basic-attack aim mode")
        clickLayoutTarget(Layout.hotbarSlot(1), "hud", "hotbar", 1, "basic attack HUD aim cancel")
        check(not input.aimMode and not input:getPendingAbility(),
            "second mouse hotbar click did not cancel aim mode")
        key("1")
        check(game.selectedAbility == "basic_attack" and input.aimMode and
            input:getPendingAbility() == "basic_attack",
            "keyboard hotbar callback did not focus basic attack and enter aim mode")
        local tweenSystem = game.world:getSystem("TweenSystem")
        local startPosition = smoke.positionBeforeMove
        check(tweenSystem and type(tweenSystem.startTween) == "function" and startPosition,
            "smoke cannot re-arm the live movement tween for a high-resolution aim frame")
        tweenSystem:startTween(smoke.playerId, startPosition.x, startPosition.y)
        local tween = game.world:getComponent(smoke.playerId, "PositionTween")
        check(tween and tween.active and tween.targetX == getPosition(game, smoke.playerId).x and
            tween.targetY == getPosition(game, smoke.playerId).y,
            "smoke live tween re-arm did not target the player's logical destination")
        if smoke.captureDir then
            local logical = getPosition(game, smoke.playerId)
            local cameraX, cameraY = Viewport.cameraPosition(logical, tween)
            check(cameraX ~= logical.x and cameraY == logical.y,
                "shared viewport camera lost the horizontal re-armed tween delta")
            smoke.aimPreviewPointer = {
                RuntimeSmokeExtended.setPointerToTileForCamera(game, targetPosition.x, targetPosition.y,
                    cameraX, cameraY)
            }
        end
        smoke.phase = "post_aim_click"

    elseif smoke.phase == "post_aim_click" then
        local targetPosition = getPosition(game, smoke.targetId)
        local targetStats = game.world:getComponent(smoke.targetId, "Stats")
        check(targetPosition and targetStats and isInputAllowed(game), "aim target is not ready for a real mouse dispatch")
        local clickFrame = smoke.aimClickPresentedFrame
        check(clickFrame and clickFrame.tweenActive,
            "aim source-tile click was not tested against a completed camera tween frame")
        local input = game.inputSystem
        local rendered = input and input.renderedCamera
        check(rendered and rendered.x == clickFrame.cameraX and rendered.y == clickFrame.cameraY and
            rendered.scale == clickFrame.scale and rendered.screenWidth == clickFrame.width and
            rendered.screenHeight == clickFrame.height and
            clickFrame.cameraX == clickFrame.expectedCameraX and
            clickFrame.cameraY == clickFrame.expectedCameraY and
            clickFrame.cameraX ~= clickFrame.logicalX and clickFrame.cameraY == clickFrame.logicalY,
            "aim source-tile click did not use the shared viewport camera presented during the tween")
        check(math.abs(clickFrame.cameraX - clickFrame.logicalX) > 0.000001 and
            math.abs(clickFrame.tweenX - clickFrame.logicalX) > 0.000001,
            "aim source-tile click used a frame without real horizontal tween/camera delta")
        local playerPosition = getPosition(game, smoke.playerId)
        check(playerPosition and clickFrame.logicalX == playerPosition.x and
            clickFrame.logicalY == playerPosition.y,
            "aim tween source frame did not target the player's current logical position")
        smoke.targetHpBeforeAim = targetStats.current.hp
        local x, y = screenPointForTile(game, targetPosition.x, targetPosition.y)
        local mappedX, mappedY = input:_screenToWorldTile(x, y)
        check(mappedX == targetPosition.x and mappedY == targetPosition.y,
            string.format("aim mouse point mapped to %s,%s instead of source tile %d,%d",
                tostring(mappedX), tostring(mappedY), targetPosition.x, targetPosition.y))
        mouse(x, y, 1)
        check(not input.aimMode and not input.pendingAbilityId,
            "real aim click did not release the focused ability")
        check(smoke.attackTrace.uses >= 1, "aim click did not resolve AbilityUsed through RuleEngine")
        check(smoke.attackTrace.targetX == targetPosition.x and smoke.attackTrace.targetY == targetPosition.y,
            string.format("real aim click routed to tile %s,%s instead of source tile %d,%d",
                tostring(smoke.attackTrace.targetX), tostring(smoke.attackTrace.targetY),
                targetPosition.x, targetPosition.y))
        check(targetStats.current.hp < smoke.targetHpBeforeAim or smoke.attackTrace.misses > 0,
            "focused aim click produced neither damage nor an attack miss")
        smoke.actualAimClickTile = {x = smoke.attackTrace.targetX, y = smoke.attackTrace.targetY}
        print(string.format("Runtime smoke aim click routed to source tile %d,%d at worldScale=%d during camera tween",
            smoke.actualAimClickTile.x, smoke.actualAimClickTile.y, clickFrame.scale))
        assertCombatFeedback(game, smoke, 1)
        smoke.phase = "post_bump_turn_wait"
        resetWait(smoke)

    elseif smoke.phase == "post_bump_turn_wait" then
        if isInputAllowed(game) then
            local targetStats = game.world:getComponent(smoke.targetId, "Stats")
            check(targetStats and targetStats.current.hp > 0, "aim strike killed the bump-attack fixture unexpectedly")
            smoke.feedbackLogBeforeBump = logCount(feedbackOf(game))
            smoke.targetResultsBeforeBump = eventAttackResultCount(smoke.attackTrace)
            key(smoke.moveDirection.key)
            smoke.phase = "post_bump_wait"
            resetWait(smoke)
        else
            waitFrame(smoke, smoke.phase, "enemy turn did not return control after the aimed attack")
        end

    elseif smoke.phase == "post_bump_wait" then
        if smoke.attackTrace.uses >= 2 then
            check(eventAttackResultCount(smoke.attackTrace) > smoke.targetResultsBeforeBump,
                "movement bump did not resolve target damage/miss through RuleEngine")
            local position = getPosition(game, smoke.playerId)
            check(position.x == smoke.movedPosition.x and position.y == smoke.movedPosition.y,
                "bump attack moved the player into its hostile target")
            check(logCount(feedbackOf(game)) > smoke.feedbackLogBeforeBump,
                "CombatFeedback did not record the movement bump attack")
            local feedback = feedbackOf(game)
            check(game.ruleEngine and type(game.ruleEngine.applyEffect) == "function",
                "live RuleEngine is unavailable for the real simultaneous-float fixture")
            local neighborPosition = findAdjacentActorTile(game, getPosition(game, smoke.targetId))
            local neighborId = spawnPrototypeActor(game, "orc", neighborPosition)
            smoke.floatNeighborId = neighborId
            local previousLabels = {}
            for _, label in ipairs(feedback.labels) do previousLabels[label] = true end
            local floatFixtures = {}
            for _, targetId in ipairs({smoke.targetId, neighborId}) do
                local targetPosition = getPosition(game, targetId)
                local result = game.ruleEngine:applyEffect("damage_fire", smoke.playerId,
                    targetId, {baseValue = 2, cannotMiss = true})
                check(result and result.success == true and result.actualDamage > 0,
                    "RuleEngine failed to create a live combat-float fixture")
                local label = findNewDamageFloat(feedback, previousLabels, targetId, targetPosition)
                check(label and label.text == "-" .. tostring(math.floor(result.actualDamage + 0.5)),
                    "RuleEngine damage label does not reflect the actual damage to its target id")
                previousLabels[label] = true
                floatFixtures[#floatFixtures + 1] = {entityId = targetId, label = label}
            end
            local firstPosition = getPosition(game, smoke.targetId)
            local fog = game:getSystem("FogOfWar")
            check(fog and fog:isVisible(firstPosition.x, firstPosition.y) and
                fog:isVisible(neighborPosition.x, neighborPosition.y),
                "combat-float actors must both be visible for the native HUD capture")
            smoke.combatFloatFixtures = floatFixtures
            RuntimeSmokeExtended.requestCapture(smoke, "hud_combat")
            smoke.phase = "post_combat_float_draw"
            resetWait(smoke)
        else
            waitFrame(smoke, smoke.phase, "movement key did not bump-attack the adjacent actor")
        end

    elseif smoke.phase == "post_hover_enemy_prepare" then
        beginHoverCapture(game, smoke, "entity", getPosition(game, smoke.targetId),
            smoke.targetId, "hud_hover_enemy", "post_hover_item_prepare")

    elseif smoke.phase == "post_hover_item_prepare" then
        smoke.hoverItemPosition, smoke.hoverItemEntityId = findOrSpawnVisibleGroundItem(game)
        beginHoverCapture(game, smoke, "tile", smoke.hoverItemPosition, smoke.hoverItemEntityId,
            "hud_hover_item", "post_inventory_setup")

    elseif smoke.phase == "post_inventory_setup" then
        if isInputAllowed(game) then
            ensureInventoryFixture(game, smoke)
            local playerPosition = getPosition(game, smoke.playerId)
            setPointerToTile(game, playerPosition.x, playerPosition.y)
            key("tab")
            check(game.inventoryVisible == true, "Tab callback did not open the inventory/equipment panel")
            smoke.phase = "post_inventory_draw"
            RuntimeSmokeExtended.requestCapture(smoke, "bag_items")
        else
            waitFrame(smoke, smoke.phase, "enemy turn did not return control before inventory interaction")
        end

    elseif smoke.phase == "post_inventory_draw" then
        check(game.inventoryVisible == true, "inventory panel closed before its real frame draw")
        local inventory = game.world:getComponent(smoke.playerId, "Inventory")
        check(inventory.gridCols == Layout.BAG.cols and inventory.gridRows == Layout.BAG.rows and
            inventory.gridCols == 10 and inventory.gridRows == 8,
            "real inventory draw must use the fixed 10x8 backpack grid")
        local equipment = game.world:getComponent(smoke.playerId, "Equipment")
        local mainHand = equipment.slots.main_hand
        check(mainHand and inventory.items[mainHand] and inventory.items[mainHand].itemId == "weapon_greatsword",
            "starter equipment panel does not show the equipped greatsword")
        check(not equipment.slots.off_hand and not equipment.slots.armor and not equipment.slots.helmet,
            "inventory capture does not show the empty off-hand, armor, and helmet slots")
        local commonPotion = inventory.items[smoke.potionKey]
        local energyPotion = inventory.items[smoke.energyKey]
        local commonArmor = inventory.items[smoke.armorKey]
        local uncommonWeapon = inventory.items[smoke.nonCommonItemKey]
        check(commonPotion and energyPotion and commonPotion.itemId == "consumable_health_potion" and
            energyPotion.itemId == "consumable_energy_potion" and smoke.potionKey ~= smoke.energyKey and
            commonArmor and uncommonWeapon and uncommonWeapon.itemId == "weapon_battle_axe" and
            uncommonWeapon.row > 0 and uncommonWeapon.col > 0 and
            ItemDefinitions.builtin[commonPotion.itemId].rarity == "common" and
            ItemDefinitions.builtin[energyPotion.itemId].rarity == "common" and
            ItemDefinitions.builtin[commonArmor.itemId].rarity == "common" and
            ItemDefinitions.builtin[uncommonWeapon.itemId].rarity == "uncommon",
            "bag capture must show two distinct potions plus common and uncommon item cells")
        check(inventory.slots[smoke.energyCell.row][smoke.energyCell.col] == smoke.energyKey,
            "energy potion is not stored at its authored bag grid cell")
        check(InventoryUI.cursorRow == 1 and InventoryUI.cursorCol == 1,
            "bag_items capture must retain the first-cell keyboard cursor")
        local armorDef = ItemDefinitions.builtin.equipment_leather_armor
        check(armorDef.gridWidth == 2 and armorDef.gridHeight == 2,
            "bag tooltip dual-focus fixture requires the real 2x2 leather armor")
        for row = smoke.armorCell.row, smoke.armorCell.row + 1 do
            for col = smoke.armorCell.col, smoke.armorCell.col + 1 do
                check(inventory.slots[row] and inventory.slots[row][col] == smoke.armorKey,
                    "leather armor does not occupy its actual 2x2 bag footprint")
            end
        end
        local bagCell = Layout.bagCell(smoke.armorCell.row, smoke.armorCell.col)
        setPointerToLayoutRect(bagCell, "bag", "bag_cell",
            smoke.armorCell.row, smoke.armorCell.col, "real leather-armor tooltip target")
        smoke.phase = "post_bag_tooltip_draw"
        RuntimeSmokeExtended.requestCapture(smoke, "bag_tooltip")

    elseif smoke.phase == "post_bag_tooltip_draw" then
        check(game.inventoryVisible == true, "bag closed before its real hovered-item frame")
        local mx, my = love.mouse.getPosition()
        local expected = Layout.bagCell(smoke.armorCell.row, smoke.armorCell.col)
        local inventory = game.world:getComponent(smoke.playerId, "Inventory")
        check(Layout.inside(expected, mx, my) and
            inventory.slots[smoke.armorCell.row][smoke.armorCell.col] == smoke.armorKey,
            "bag tooltip frame is not hovering the real 2x2 leather armor")
        check(InventoryUI.cursorRow == smoke.armorCell.row and
            InventoryUI.cursorCol == smoke.armorCell.col,
            "real mousemoved callback did not select hovered leather armor")
        mouse(mx, my, 1)
        check(InventoryUI:isHolding() and InventoryUI.heldItemKey == smoke.armorKey,
            "left-click did not lift the hovered leather armor")
        mouse(mx, my, 1)
        check(not InventoryUI:isHolding() and inventory.items[smoke.armorKey] and
            inventory.slots[smoke.armorCell.row][smoke.armorCell.col] == smoke.armorKey,
            "left-click did not place the leather armor back into its original bag cells")
        local posBefore = copy(getPosition(game, smoke.playerId))
        local potionCell = Layout.bagCell(smoke.potionCell.row, smoke.potionCell.col)
        mouse(potionCell.x + potionCell.w / 2, potionCell.y + potionCell.h / 2, 2)
        local stats = game.world:getComponent(smoke.playerId, "Stats")
        check(inventory.items[smoke.potionKey] == nil, "right-click did not consume the real health potion")
        check(stats.current.hp > smoke.hpBeforePotion, "real health potion did not heal the player")
        check(containsLog(feedbackOf(game), "恢复"), "CombatFeedback did not record the real consumable healing")

        navigateInventoryCursor(game, smoke.armorCell.row, smoke.armorCell.col)
        key("e")
        local equipment = game.world:getComponent(smoke.playerId, "Equipment")
        check(equipment.slots.armor == smoke.armorKey and inventory.items[smoke.armorKey],
            "real inventory selection did not equip the fixture leather armor")
        local socket = Layout.equipSocket("armor")
        clickLayoutTarget(socket, "bag", "equip_socket", "armor", "mouse unequip")
        check(not equipment.slots.armor, "left-click on the armor socket did not unequip")
        local armor = inventory.items[smoke.armorKey]
        clickLayoutTarget(Layout.bagCell(armor.row, armor.col), "bag", "bag_cell", armor.row, "mouse lift armor")
        clickLayoutTarget(socket, "bag", "equip_socket", "armor", "mouse equip")
        check(equipment.slots.armor == smoke.armorKey and not InventoryUI:isHolding(),
            "left-clicking the matching socket did not equip the held leather armor")
        check(getPosition(game, smoke.playerId).x == posBefore.x and
            getPosition(game, smoke.playerId).y == posBefore.y,
            "gameplay movement was not blocked while inventory was open")
        key("i")
        check(game.inventoryVisible == false, "I callback did not close the inventory panel")
        smoke.phase = "post_inventory_i_closed"
        resetWait(smoke)

    elseif smoke.phase == "post_inventory_i_closed" then
        check(game.inventoryVisible == false, "inventory did not stay closed between real I presses")
        clickLayoutTarget(Layout.BAG_HINT, "hud", "bag_hint", nil, "I HUD reopen")
        check(game.inventoryVisible == true, "backpack HUD click did not reopen the inventory panel")
        key("i")
        check(game.inventoryVisible == false, "I callback did not close the inventory panel")
        key("i")
        check(game.inventoryVisible == true, "I callback did not reopen the inventory panel")
        smoke.phase = "post_inventory_i_opened"

    elseif smoke.phase == "post_inventory_i_opened" then
        check(game.inventoryVisible == true, "inventory did not stay open before the Tab close")
        local inventory = game.world:getComponent(smoke.playerId, "Inventory")
        local energy = inventory.items[smoke.energyKey]
        check(energy and inventory.slots[smoke.energyCell.row][smoke.energyCell.col] == smoke.energyKey,
            "final inventory hold fixture lost the original real energy potion")
        navigateInventoryCursor(game, smoke.energyCell.row, smoke.energyCell.col)
        key("return")
        check(InventoryUI:isHolding() and InventoryUI.heldItemKey == smoke.energyKey and
            InventoryUI.heldItemId == energy.itemId and inventory.items[smoke.energyKey] == energy and
            inventory.slots[smoke.energyCell.row][smoke.energyCell.col] == smoke.energyKey,
            "Enter did not lift the real potion while preserving its owned grid cell")
        key("tab")
        check(game.inventoryVisible == false, "Tab callback did not close the inventory panel")
        check(not InventoryUI:isHolding() and inventory.items[smoke.energyKey] == energy and
            inventory.slots[smoke.energyCell.row][smoke.energyCell.col] == smoke.energyKey,
            "closing the inventory did not cancel the real held item without moving it")
        smoke.phase = "post_modal_open"
        resetWait(smoke)

    elseif smoke.phase == "post_modal_open" then
        if isInputAllowed(game) then
            prepareProgressionPoint(game, smoke.playerId)
            local modal = game.characterModal
            check(modal and type(modal.isOpen) == "function", "character modal public API is unavailable")
            key("k")
            check(modal:isOpen(), "K callback did not open the real character modal")
            smoke.skillPointsBefore = game.world:getComponent(smoke.playerId, "Player").skillPoints
            smoke.positionBeforeModal = copy(getPosition(game, smoke.playerId))
            smoke.phase = "post_modal_draw"
            RuntimeSmokeExtended.requestCapture(smoke, "k_initial")
        else
            waitFrame(smoke, smoke.phase, "enemy turn did not return control before character modal test")
        end

    elseif smoke.phase == "post_modal_draw" then
        local modal = game.characterModal
        check(modal and modal:isOpen(),
            "character modal was not open after its real native draw")
        assertDrawnKSkillRows(modal)
        local inputBuffer = getInputBufferSize(game)
        key("right")
        check(modal:isOpen() and getInputBufferSize(game) == inputBuffer,
            "character modal play input was not blocked while open")

        local hitbox = selectDrawnSkillUnlock(modal)
        smoke.unlockFixture = hitbox
        smoke.expectedSkill = hitbox.id
        smoke.expectedSlot = hitbox.slot
        clickLayoutTarget(hitbox.button, "k", "skill_action", 3,
            "drawn Greatsword heavy cleave action")
        local player = game.world:getComponent(smoke.playerId, "Player")
        local ability = game.world:getComponent(smoke.playerId, "Ability")
        check(player.skillPoints == smoke.skillPointsBefore - 1,
            "real character-modal skill click did not spend one player skill point")
        check(ability.abilities[smoke.expectedSkill] == true and
            ability.hotbar[smoke.expectedSlot] == smoke.expectedSkill,
            "real character-modal click did not unlock the fixed hotbar slot in ECS")
        RuntimeSmokeExtended.requestCapture(smoke, "k_allocated")
        smoke.phase = "post_modal_unlock_capture"

    elseif smoke.phase == "post_modal_unlock_capture" then
        check(game.characterModal:isOpen(),
            "K modal closed before its allocated-skill frame was captured")
        clickLayoutTarget(Layout.BADGE, "hud", "badge", nil, "K HUD close")
        check(not game.characterModal:isOpen(), "K badge click did not close the character modal")
        key("k")
        check(game.characterModal:isOpen(), "K callback did not reopen the character modal")
        key("k")
        check(not game.characterModal:isOpen(), "K callback did not close the character modal")
        print("Runtime smoke: boss ID restore, HUD mouse toggles, aim cancel, bag lift/place, quick use and socket equip verified")
        if smoke.captureDir then
            local slot = Layout.hotbarSlot(3)
            setPointerToLayoutRect(slot, "hud", "hotbar", 3, nil, "unlocked Greatsword hotbar slot 3")
            smoke.phase = "post_hotbar_hover_draw"
            RuntimeSmokeExtended.requestCapture(smoke, "hud_hotbar_unlock_hover")
        else
            triggerBossFixture(game, smoke, false)
        end

    elseif smoke.phase == "post_hotbar_hover_capture_pending" then
        local playerPosition = getPosition(game, smoke.playerId)
        setPointerToTile(game, playerPosition.x, playerPosition.y)
        triggerBossFixture(game, smoke, false)

    elseif smoke.phase == "post_boss_visibility_wait" then
        local position = getPosition(game, smoke.bossId)
        local fog = game.world:getSystem("FogOfWar")
        local visible = position and fog and fog:isVisible(position.x, position.y)
        local selected = game.visibleBoss
        local visibleId = type(selected) == "table" and (selected.entity or selected.id or selected.entityId) or selected
        if visible and visibleId == smoke.bossId then
            assertVisibleBoss(game, smoke)
            smoke.phase = "post_boss_capture"
            if smoke.bossFixtureCount == 1 then RuntimeSmokeExtended.requestCapture(smoke, "hud_boss") end
            resetWait(smoke)
        else
            waitFrame(smoke, smoke.phase, "visible boss selection did not reach the HUD")
        end


    elseif smoke.phase == "post_boss_capture" then
        assertVisibleBoss(game, smoke)
        local feedback = feedbackOf(game)
        smoke.feedbackBeforeBossDeath = feedback
        smoke.bossDeathLogBefore = logCount(feedback)
        local result = killWithRuleEngine(game, smoke.playerId, smoke.bossId)
        check(result.newHealth == 0 or game.world:getComponent(smoke.bossId, "Stats").current.hp == 0,
            "RuleEngine boss fixture damage was not lethal")
        check(game.gameState == "victory", "legitimate RuleEngine boss death did not set Victory")
        check(feedback.handledDeaths[smoke.bossId] == true and containsLog(feedback, "狂怒蓝狼已被击败"),
            "CombatFeedback did not capture boss death before despawn")
        check(logCount(feedback) > smoke.bossDeathLogBefore, "boss death did not append combat feedback")
        smoke.phase = smoke.bossFixtureCount == 1 and "post_first_victory" or "post_second_victory"
        if smoke.bossFixtureCount == 1 then RuntimeSmokeExtended.requestCapture(smoke, "victory") end

    elseif smoke.phase == "post_first_victory" then
        check(game.gameState == "victory", "Victory overlay state was not preserved for a full draw frame")
        local card = Layout.END_CARD
        check(Layout.hitTest(card.x + card.w / 2, card.y + card.h / 2, "end") == "end_card",
            "victory overlay has no authored end-card hit target")
        local world, runId = game.world, game.runId
        key("return")
        check(game.gameState == "playing" and game.world == world and game.runId == runId and
            game.bossDefeated == true,
            "Enter did not continue exploring in the same defeated run")
        triggerBossFixture(game, smoke, true)

    elseif smoke.phase == "post_second_victory" then
        check(game.gameState == "victory", "second isolated boss fixture did not produce Victory")
        restartThroughCallback(game, smoke, "victory R restart")
        smoke.phase = "post_fresh_victory_run"

    elseif smoke.phase == "post_fresh_victory_run" then
        check(game.gameState == "playing", "R from Victory did not continue into a fresh run")
        assertFreshHintOnly(game, smoke.freshRun, "victory R restart")
        local freshPlayer = playerId(game)
        smoke.deathAttackerId = seedDeathAttacker(game)
        local deathResult = killWithRuleEngine(game, smoke.deathAttackerId, freshPlayer)
        check(deathResult.newHealth == 0 or game.world:getComponent(freshPlayer, "Stats").current.hp == 0,
            "RuleEngine death fixture did not reduce player health to zero")
        check(game.gameState == "gameover", "legitimate RuleEngine player death did not set gameover")
        check(smoke.freshRun.feedback.handledDeaths[freshPlayer] == true and
            containsLog(smoke.freshRun.feedback, "你已倒下"),
            "CombatFeedback did not record the real player death")
        smoke.phase = "post_gameover_draw"
        RuntimeSmokeExtended.requestCapture(smoke, "death")

    elseif smoke.phase == "post_gameover_draw" then
        check(game.gameState == "gameover", "gameover overlay state was not preserved for a full draw frame")
        check(#game.world:query({"Player"}) == 0, "real player death did not remove the Player from the ECS")
        local card = Layout.END_CARD
        check(Layout.hitTest(card.x + card.w / 2, card.y + card.h / 2, "end") == "end_card",
            "death overlay has no authored end-card hit target")
        restartThroughCallback(game, smoke, "gameover R restart")
        smoke.phase = "post_fresh_gameover_run"

    elseif smoke.phase == "post_fresh_gameover_run" then
        assertFreshHintOnly(game, smoke.freshRun, "gameover R restart")
        if not RuntimeSmokeArt.start(game, smoke) then
            smoke.phase = "post_action_e2e_prepare"
            resetWait(smoke)
        end

    elseif smoke.phase == "post_action_e2e_prepare" then
        if isInputAllowed(game) then
            check(game.gameState == "playing" and game.currentMapType == "forest",
                "post-restart ability E2E requires the final fresh forest run")
            local id = playerId(game)
            local player = game.world:getComponent(id, "Player")
            local ability = game.world:getComponent(id, "Ability")
            check(player and ability and player.level == 1 and player.currentXP == 0 and
                player.skillPoints == 0 and ability.abilities.gs_step_slash and
                not ability.abilities.gs_wolf_leap,
                "ability E2E did not start from the verified clean starter progression")
            local xpNeeded = player.nextLevelXP - player.currentXP
            check(xpNeeded > 0 and game.progression and
                type(game.progression.awardExperience) == "function",
                "ability E2E cannot earn a real skill point through progression")
            local awarded, reason = game.progression:awardExperience(id, xpNeeded, id, nil)
            check(awarded and player.level == 2 and player.skillPoints == 1 and
                ability.skillPoints == 1 and player.currentXP == 0,
                "normal Progression level-up did not award exactly one Wolf Leap skill point: " ..
                tostring(reason))
            smoke.playerId = id
            for _, result in ipairs(allActors(game)) do
                if result.components.AIState then game.world:removeComponent(result.id, "AIState") end
            end
            bindSkillE2ETrace(game, smoke)
            local modal = game.characterModal
            check(modal and not modal:isOpen() and not game.inventoryVisible,
                "ability E2E must open the normal K modal from gameplay")
            key("k")
            check(modal:isOpen(), "K callback did not open for the real Wolf Leap unlock")
            smoke.phase = "post_action_e2e_unlock_draw"
            resetWait(smoke)
        else
            waitFrame(smoke, smoke.phase, "player turn did not return before ability E2E progression")
        end

    elseif smoke.phase == "post_action_e2e_unlock_draw" then
        local modal = game.characterModal
        check(modal and modal:isOpen(), "K modal closed before its real Wolf Leap unlock draw")
        local rows = assertDrawnKSkillRows(modal)
        local button = rows[5]
        check(button.id == "gs_wolf_leap" and button.enabled == true,
            "real progression point did not enable Wolf Leap's fixed hotbar slot 5")
        local points = game.world:getComponent(smoke.playerId, "Player").skillPoints
        clickLayoutTarget(button, "k", "skill_action", 5, "drawn Wolf Leap unlock action")
        local ability = game.world:getComponent(smoke.playerId, "Ability")
        local player = game.world:getComponent(smoke.playerId, "Player")
        check(player.skillPoints == points - 1 and ability.abilities.gs_wolf_leap == true and
            ability.hotbar[5] == "gs_wolf_leap",
            "real K modal mouse callback did not spend the earned point and unlock Wolf Leap")
        key("k")
        check(not modal:isOpen(), "K callback did not close after the real Wolf Leap unlock")
        smoke.e2eLeapOrigin = copy(getPosition(game, smoke.playerId))
        smoke.e2eLeapLanding = findEmptyLeapLanding(game, smoke.e2eLeapOrigin)
        smoke.phase = "post_action_e2e_leap_dispatch"
        resetWait(smoke)

    elseif smoke.phase == "post_action_e2e_leap_dispatch" then
        local tween = game.world:getComponent(smoke.playerId, "PositionTween")
        if not isInputAllowed(game) or (tween and tween.active) then
            waitFrame(smoke, smoke.phase, "Wolf Leap click is waiting for a legal idle player frame")
        else
            local trace = dispatchSkillE2EClick(game, smoke, "gs_wolf_leap", "5",
                smoke.e2eLeapLanding, smoke.e2eLeapLanding, nil)
            check(trace.targetResults and next(trace.targetResults) == nil,
                "empty-tile Wolf Leap unexpectedly emitted entity damage/miss results")
            smoke.phase = "post_action_e2e_leap_wait"
            resetWait(smoke)
        end

    elseif smoke.phase == "post_action_e2e_leap_wait" then
        local trace = smoke.skillE2ETrace
        if abilityTurnComplete(game, smoke, trace, "Wolf Leap TurnEnd did not complete") then
            local position = getPosition(game, smoke.playerId)
            check(position and position.x == smoke.e2eLeapLanding.x and
                position.y == smoke.e2eLeapLanding.y and
                trace.successes[1].x == smoke.e2eLeapLanding.x and
                trace.successes[1].y == smoke.e2eLeapLanding.y,
                "real Wolf Leap did not relocate the ECS player and resolve to the empty landing tile")
            local tween = game.world:getComponent(smoke.playerId, "PositionTween")
            if tween and tween.active then
                waitFrame(smoke, smoke.phase, "Wolf Leap position tween did not finish before Step Slash")
            else
                smoke.phase = "post_action_e2e_step_prepare"
                resetWait(smoke)
            end
        end

    elseif smoke.phase == "post_action_e2e_step_prepare" then
        if not isInputAllowed(game) then
            waitFrame(smoke, smoke.phase, "player turn did not return before Step Slash fixture setup")
        else
            local position = getPosition(game, smoke.playerId)
            local fixture = findStepSlashFormation(game, position)
            fixture.targetIds = {}
            for _, targetPosition in ipairs(fixture.targets) do
                fixture.targetIds[#fixture.targetIds + 1] =
                    spawnPrototypeActor(game, "rat", targetPosition)
            end
            smoke.e2eStepSlash = fixture
            smoke.phase = "post_action_e2e_step_dispatch"
            resetWait(smoke)
        end

    elseif smoke.phase == "post_action_e2e_step_dispatch" then
        local fixture = smoke.e2eStepSlash
        local tween = game.world:getComponent(smoke.playerId, "PositionTween")
        if not isInputAllowed(game) or (tween and tween.active) then
            waitFrame(smoke, smoke.phase, "Step Slash click is waiting for a legal idle player frame")
        else
            local trace = dispatchSkillE2EClick(game, smoke, "gs_step_slash", "2",
                fixture.step, fixture.center, fixture.targetIds)
            smoke.phase = "post_action_e2e_step_wait"
            resetWait(smoke)
        end

    elseif smoke.phase == "post_action_e2e_step_wait" then
        local trace = smoke.skillE2ETrace
        if abilityTurnComplete(game, smoke, trace, "Step Slash TurnEnd did not complete") then
            local position = getPosition(game, smoke.playerId)
            check(position and position.x == smoke.e2eStepSlash.step.x and
                position.y == smoke.e2eStepSlash.step.y,
                "real Step Slash did not move the ECS player into its empty adjacent step tile")
            for _, targetId in ipairs(smoke.e2eStepSlash.targetIds) do
                local result = trace.targetResults[targetId]
                check(result and result.damage + result.miss == 1 and
                    (result.miss == 1 or result.actualDamage > 0),
                    "Step Slash center/flank arc missed its real target result for id " .. tostring(targetId))
            end
            print("Runtime smoke ability E2E passed: empty two-tile Wolf Leap and empty-step center/flank Step Slash")
            smoke.phase = "done"
            resetWait(smoke)
        end
end
end

return RuntimeSmokeExtended
