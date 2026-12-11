-- Run graphical smoke only through tests/run_isolated_smoke.sh; never launch LÖVE directly.
-- QHD: tests/run_isolated_smoke.sh --server-size=2560x1440 --artifacts-dir="$(pwd -P)/.smoke-artifacts" --smoke --smoke-size=2560x1440 --smoke-resize --smoke-captures="$(pwd -P)/.smoke-artifacts/qhd"
-- Other fixed smoke sizes: --smoke-size=640x480 or --smoke-size=320x240.
-- Startup check: tests/run_isolated_smoke.sh --server-size=2560x1440 --artifacts-dir="$(pwd -P)/.smoke-artifacts" --smoke --smoke-startup-window --smoke-resize --smoke-captures="$(pwd -P)/.smoke-artifacts/startup" (no --smoke-size; QHD startup is 2176x1224).
-- Artifacts and captures must use absolute paths inside the repository artifact tree.
-- Captures: forest-hud, character, inventory, character-modal, character-skills, boss, victory, death,
-- and with a capture directory the post-run art fixture adds art-actors-grass, art-actors-foliage, art-status-chips, art-orc.
-- Without --smoke-captures or TROGUE_SMOKE_CAPTURE_DIR, smoke writes no images.
-- Explicit sizes set the real LÖVE window before its first draw.
-- Resize assertions follow actual setMode, update, and draw; the original size is restored before forest-hud capture.
-- The wrapper also supports --preflight, which validates the isolated display without starting LÖVE.
local Config = require("src.config")
local Coordinates = require("src.core.coordinates")
local ItemDefinitions = require("src.data.definitions.item")
local InventoryUI = require("src.systems.inventory_ui")
local RenderSystem = require("src.systems.render")
local Viewport = require("src.ui.viewport")
local RuntimeSmokeArt = require("src.runtime_smoke_art")

local RuntimeSmokeExtended = {}
local MISSING_SPRITE_PATH = "assets/sprites/__runtime_smoke_missing__.png"
local DIRECTIONS = {
    {dx = 1, dy = 0, key = "right"},
    {dx = -1, dy = 0, key = "left"},
    {dx = 0, dy = 1, key = "down"},
    {dx = 0, dy = -1, key = "up"},
}
local SUPPORTED_WINDOW_SIZES = {
    {key = "2560x1440", width = 2560, height = 1440, worldScale = 6},
    {key = "640x480", width = 640, height = 480, worldScale = 2},
    {key = "320x240", width = 320, height = 240, worldScale = 1},
}
local function findWindowSize(width, height)
    for _, size in ipairs(SUPPORTED_WINDOW_SIZES) do
        if size.width == width and size.height == height then return size end
    end
    return nil
end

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
    check(type(love.keypressed) == "function", "LÖVE key callback is unavailable")
    love.keypressed(keyName, keyName, false)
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

local function hasFlag(flag, args)
    for _, value in ipairs(args or {}) do
        if value == flag then return true end
    end
    for _, value in ipairs(arg or {}) do
        if value == flag then return true end
    end
    return false
end

local function captureDirectory(args)
    local value = optionValue("--smoke-captures", args)
    if value and value ~= "" then return value end
    if os and os.getenv then
        local envValue = os.getenv("TROGUE_SMOKE_CAPTURE_DIR")
        if envValue and envValue ~= "" then return envValue end
    end
    return nil
end

local function requestedSize(args)
    local value = optionValue("--smoke-size", args)
    if value and value ~= "" then return value end
    if os and os.getenv then
        local envValue = os.getenv("TROGUE_SMOKE_SIZE")
        if envValue and envValue ~= "" then return envValue end
    end
    return nil
end

local function assertClientSize(width, height, context)
    check(love.graphics and type(love.graphics.getDimensions) == "function",
        "LÖVE drawable dimensions are unavailable")
    local drawableWidth, drawableHeight = love.graphics.getDimensions()
    check(drawableWidth == width and drawableHeight == height,
        string.format("%s drawable size mismatch (expected %dx%d, got %sx%s)",
            context, width, height, tostring(drawableWidth), tostring(drawableHeight)))
    if love.window and type(love.window.getMode) == "function" then
        local clientWidth, clientHeight = love.window.getMode()
        check(clientWidth == width and clientHeight == height,
            string.format("%s real client size mismatch (expected %dx%d, got %sx%s)",
                context, width, height, tostring(clientWidth), tostring(clientHeight)))
    end
end

function RuntimeSmokeExtended.setWindowSize(width, height, context)
    local supported = findWindowSize(width, height)
    local validOriginalRestore = context == "restore original smoke size" and
        type(width) == "number" and type(height) == "number" and width > 0 and height > 0
    check(supported or validOriginalRestore,
        string.format("%s requested unsupported smoke size %sx%s",
            context or "resize", tostring(width), tostring(height)))
    check(love.window and type(love.window.setMode) == "function",
        "LÖVE window mode control is unavailable for requested smoke size")
    local ok, result, reason = pcall(love.window.setMode, width, height,
        {resizable = true, minwidth = 320, minheight = 240})
    check(ok and result ~= false,
        string.format("%s could not set actual smoke window size: %s",
            context or "resize", tostring(ok and reason or result)))
    assertClientSize(width, height, context or "setMode")
end

function RuntimeSmokeExtended.assertPresentedViewport(game, width, height, context)
    context = context or "presented smoke viewport"
    assertClientSize(width, height, context)
    local expectedScale = Viewport.worldScale(width, height)
    local supported = findWindowSize(width, height)
    check(not supported or expectedScale == supported.worldScale,
        context .. " does not match its expected world zoom")
    check(game.lastWorldWidth == width and game.lastWorldHeight == height,
        string.format("%s world draw dimensions mismatch (expected %dx%d, drew %sx%s)",
            context, width, height, tostring(game.lastWorldWidth), tostring(game.lastWorldHeight)))
    check(game.lastWorldScale == expectedScale,
        string.format("%s world zoom mismatch (expected %d, drew %s)",
            context, expectedScale, tostring(game.lastWorldScale)))
    local input = game.inputSystem
    local rendered = input and input.renderedCamera
    check(rendered and rendered.scale == expectedScale and
        rendered.screenWidth == width and rendered.screenHeight == height,
        context .. " input transform does not match the presented viewport")
    print(string.format("Runtime smoke viewport verified: %dx%d worldScale=%d",
        width, height, expectedScale))
end

function RuntimeSmokeExtended.configure(game, smoke, args)
    smoke.captureDir = captureDirectory(args)
    smoke.captureQueue = {}
    smoke.captureInFlight = false

    local size = requestedSize(args)
    local startupWindow = hasFlag("--smoke-startup-window", args)
    smoke.resizeEnabled = hasFlag("--smoke-resize", args)
    check(not (startupWindow and size),
        "--smoke-startup-window cannot be combined with --smoke-size or TROGUE_SMOKE_SIZE")
    if startupWindow then
        check(type(Viewport.startupSize) == "function",
            "production startup viewport sizing API is unavailable")
        check(love.window and type(love.window.getDesktopDimensions) == "function",
            "LÖVE desktop dimensions are unavailable for startup viewport smoke")
        local desktopWidth, desktopHeight = love.window.getDesktopDimensions()
        local expectedWidth, expectedHeight = Viewport.startupSize(desktopWidth, desktopHeight)
        check(type(expectedWidth) == "number" and type(expectedHeight) == "number",
            "production startup viewport sizing returned invalid dimensions")
        assertClientSize(expectedWidth, expectedHeight, "production startup viewport")
        smoke.startupWindow = true
        smoke.startupWindowWidth = expectedWidth
        smoke.startupWindowHeight = expectedHeight
    elseif size then
        local widthText, heightText = size:match("^(%d+)x(%d+)$")
        local width, height = tonumber(widthText), tonumber(heightText)
        check(findWindowSize(width, height),
            "--smoke-size accepts only 2560x1440, 640x480, or 320x240")
        RuntimeSmokeExtended.setWindowSize(width, height, "requested smoke size")
    end

    local width, height = love.graphics.getDimensions()
    assertClientSize(width, height, "initial smoke window")
    smoke.originalWindowSize = {width = width, height = height}
    if smoke.resizeEnabled then
        check(startupWindow or findWindowSize(width, height),
            "--smoke-resize requires a supported original size or --smoke-startup-window")
        smoke.resizeTargets = {}
        for _, supported in ipairs(SUPPORTED_WINDOW_SIZES) do
            if supported.width ~= width or supported.height ~= height then
                smoke.resizeTargets[#smoke.resizeTargets + 1] = supported
            end
        end
    end

    if smoke.captureDir then
        print("Runtime smoke captures enabled: " .. smoke.captureDir)
    end
end

function RuntimeSmokeExtended.requestCapture(smoke, name)
    if not smoke.captureDir then return end
    smoke.captureQueue = smoke.captureQueue or {}
    smoke.captureQueue[#smoke.captureQueue + 1] = name
end

local function capturePath(directory, name)
    local suffix = directory:sub(-1) == "/" and "" or "/"
    return directory .. suffix .. name .. ".png"
end

function RuntimeSmokeExtended.afterDraw(game, smoke)
    local queue = smoke.captureQueue
    if not smoke.captureDir or not queue or #queue == 0 or smoke.captureInFlight then return end
    check(love.graphics and type(love.graphics.captureScreenshot) == "function",
        "this LÖVE build does not support requested real frame captures")

    local names = queue
    smoke.captureQueue = {}
    smoke.captureInFlight = true
    local function finishFailure(message)
        smoke.captureInFlight = false
        game:failRuntimeSmoke("screenshot capture failed: " .. tostring(message))
    end
    local function writeCaptures(imageData)
        local ok, message = pcall(function()
            local expected = smoke.originalWindowSize
            check(expected and imageData and type(imageData.getWidth) == "function" and
                type(imageData.getHeight) == "function",
                "screenshot returned no image dimensions or original smoke size")
            local imageWidth, imageHeight = imageData:getWidth(), imageData:getHeight()
            check(imageWidth == expected.width and imageHeight == expected.height,
                string.format("capture dimension mismatch (expected %dx%d, got %sx%s)",
                    expected.width, expected.height, tostring(imageWidth), tostring(imageHeight)))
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
            print("Runtime smoke capture saved: " .. capturePath(smoke.captureDir, name))
        end
    end

    local ok, reason = pcall(love.graphics.captureScreenshot, writeCaptures)
    if not ok then finishFailure(reason) end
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
        if not isEntrance(firstX, firstY) and not isEntrance(secondX, secondY) and
           passable(game, firstX, firstY) and passable(game, secondX, secondY) and
           not occupiedForActor(game, firstX, firstY) and not occupiedForActor(game, secondX, secondY) then
            return direction, {x = firstX, y = firstY}, {x = secondX, y = secondY}
        end
    end
    error("smoke could not find a clear two-tile forest corridor")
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

    local stats = game.world:getComponent(id, "Stats")
    check(stats and stats.current and stats.max, "player stats are unavailable for consumable fixture")
    stats.current.hp = math.max(1, stats.max.hp - 25)
    smoke.playerId = id
    smoke.potionKey = potionKey
    smoke.potionCell = {row = potion.row, col = potion.col}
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

local function screenPointForTile(game, tileX, tileY)
    local width, height = love.graphics.getDimensions()
    local input = game.inputSystem
    local rendered = input and input.renderedCamera
    check(rendered, "screen targeting has no completed world draw transform")
    check(rendered.screenWidth == width and rendered.screenHeight == height,
        "screen targeting dimensions differ from the latest presented world frame")
    local scale = rendered.scale
    check(scale == game.lastWorldScale, "screen targeting scale differs from the last world draw")
    local x, y = Coordinates.tileToScreen(tileX, tileY, rendered.x, rendered.y,
        rendered.screenWidth, rendered.screenHeight, scale)
    return math.floor((x + Config.TILE_SIZE / 2) * scale),
        math.floor((y + Config.TILE_SIZE / 2) * scale)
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

local function selectDrawnSkillUnlock(modal, progression, playerId)
    local options = progression:getSkillOptions(playerId)
    local slotByAbility = {}
    for _, option in ipairs(options or {}) do
        if option.slot then slotByAbility[option.id] = option.slot end
    end
    for _, button in ipairs(modal._buttons or {}) do
        if button.kind == "unlock" and button.enabled == true and slotByAbility[button.value] then
            return {
                id = button.value,
                slot = slotByAbility[button.value],
                x = button.x + button.width / 2,
                y = button.y + button.height / 2,
            }
        end
    end
    return nil
end

local function armDrawnUnlockOrScroll(game, smoke, modal, allowScroll)
    local hitbox = selectDrawnSkillUnlock(modal, game.progression, smoke.playerId)
    if hitbox then
        smoke.unlockFixture = hitbox
        smoke.expectedSkill = hitbox.id
        smoke.expectedSlot = hitbox.slot
        RuntimeSmokeExtended.requestCapture(smoke, "character-skills")
        smoke.phase = "post_modal_unlock"
        return true
    end
    if not allowScroll then return false end
    smoke.skillScrollAttempts = (smoke.skillScrollAttempts or 0) + 1
    check(smoke.skillScrollAttempts <= 12,
        "compact skill list exposed no enabled fixed-slot unlock after 12 real wheel steps")
    check(type(love.wheelmoved) == "function", "LÖVE wheel callback is unavailable for compact skill scrolling")
    love.wheelmoved(0, -1)
    smoke.phase = "post_modal_skills_scroll_draw"
    return false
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

function RuntimeSmokeExtended.afterUpdate(game, smoke)
    if smoke.captureInFlight then return end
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
        smoke.targetId = spawnDamageTarget(game, target)
        smoke.missingSpritePath = MISSING_SPRITE_PATH
        traceTargetEvents(game, smoke, smoke.targetId)
        smoke.feedbackLogBeforeAttack = logCount(feedbackOf(game))
        key(direction.key)
        smoke.phase = "post_move_wait"
        resetWait(smoke)

    elseif smoke.phase == "post_move_wait" then
        local position = getPosition(game, smoke.playerId)
        if position and position.x == smoke.movedPosition.x and position.y == smoke.movedPosition.y then
            smoke.phase = "post_aim_dispatch"
            resetWait(smoke)
            RuntimeSmokeExtended.requestCapture(smoke, "character")
        else
            waitFrame(smoke, smoke.phase, "real key movement did not move the player through MovementSystem")
        end

    elseif smoke.phase == "post_aim_dispatch" then
        local renderer = game.world:getSystem("RenderSystem")
        check(renderer and RenderSystem.MISSING_SPRITE and
            renderer.spriteCache[smoke.missingSpritePath] == RenderSystem.MISSING_SPRITE,
            "real visible entity draw did not cache the missing sprite for fallback rendering")
        local targetPosition = getPosition(game, smoke.targetId)
        check(game.world:getComponent(smoke.targetId, "Actor") and targetPosition,
            "aim fixture target disappeared before input dispatch")
        local fog = game.world:getSystem("FogOfWar")
        check(fog and fog:isVisible(targetPosition.x, targetPosition.y),
            "missing-sprite actor was not visible during the actual rendered frame")
        local targetRendered = false
        for _, entity in ipairs(renderer:getEntityPositions(game.world)) do
            if entity.entityId == smoke.targetId then targetRendered = true; break end
        end
        check(targetRendered, "missing-sprite actor was not included in the live render list")
        check(isInputAllowed(game), "player turn did not return after real movement")
        key("1")
        local input = game.inputSystem
        check(game.selectedAbility == "basic_attack" and input.aimMode and
            input:getPendingAbility() == "basic_attack",
            "starter hotbar callback did not focus basic attack and enter aim mode")
        local tweenSystem = game.world:getSystem("TweenSystem")
        local startPosition = smoke.positionBeforeMove
        check(tweenSystem and type(tweenSystem.startTween) == "function" and startPosition,
            "smoke cannot re-arm the live movement tween for a high-resolution aim frame")
        tweenSystem:startTween(smoke.playerId, startPosition.x, startPosition.y)
        local tween = game.world:getComponent(smoke.playerId, "PositionTween")
        check(tween and tween.active and tween.targetX == getPosition(game, smoke.playerId).x and
            tween.targetY == getPosition(game, smoke.playerId).y,
            "smoke live tween re-arm did not target the player's logical destination")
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
            rendered.screenHeight == clickFrame.height and clickFrame.cameraX == clickFrame.tweenX and
            clickFrame.cameraY == clickFrame.tweenY,
            "aim source-tile click did not use the camera transform presented during the tween")
        check(math.abs(clickFrame.cameraX - clickFrame.logicalX) +
            math.abs(clickFrame.cameraY - clickFrame.logicalY) > 0.000001,
            "aim source-tile click used a tween frame with no camera delta")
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
            smoke.phase = "post_inventory_setup"
            resetWait(smoke)
        else
            waitFrame(smoke, smoke.phase, "movement key did not bump-attack the adjacent actor")
        end

    elseif smoke.phase == "post_inventory_setup" then
        if isInputAllowed(game) then
            ensureInventoryFixture(game, smoke)
            key("tab")
            check(game.inventoryVisible == true, "Tab callback did not open the inventory/equipment panel")
            smoke.phase = "post_inventory_draw"
            RuntimeSmokeExtended.requestCapture(smoke, "inventory")
        else
            waitFrame(smoke, smoke.phase, "enemy turn did not return control before inventory interaction")
        end

    elseif smoke.phase == "post_inventory_draw" then
        check(game.inventoryVisible == true, "inventory panel closed before its real frame draw")
        local inventory = game.world:getComponent(smoke.playerId, "Inventory")
        local equipment = game.world:getComponent(smoke.playerId, "Equipment")
        local mainHand = equipment.slots.main_hand
        check(mainHand and inventory.items[mainHand] and inventory.items[mainHand].itemId == "weapon_greatsword",
            "starter equipment panel does not show the equipped greatsword")
        check(not equipment.slots.off_hand and not equipment.slots.armor and not equipment.slots.helmet,
            "inventory capture does not show the empty off-hand, armor, and helmet slots")
        local commonPotion = inventory.items[smoke.potionKey]
        local commonArmor = inventory.items[smoke.armorKey]
        local uncommonWeapon = inventory.items[smoke.nonCommonItemKey]
        check(commonPotion and commonArmor and uncommonWeapon and uncommonWeapon.itemId == "weapon_battle_axe" and
            uncommonWeapon.row > 0 and uncommonWeapon.col > 0 and
            ItemDefinitions.builtin[commonPotion.itemId].rarity == "common" and
            ItemDefinitions.builtin[commonArmor.itemId].rarity == "common" and
            ItemDefinitions.builtin[uncommonWeapon.itemId].rarity == "uncommon",
            "inventory capture must show real common and uncommon item cells")
        print("Runtime smoke inventory verified: equipped Greatsword, empty remaining gear slots, common items and an uncommon Battle Axe cell")
        local posBefore = copy(getPosition(game, smoke.playerId))
        navigateInventoryCursor(game, smoke.potionCell.row, smoke.potionCell.col)
        local potion = inventory.items[smoke.potionKey]
        check(potion and InventoryUI.cursorRow == potion.row and InventoryUI.cursorCol == potion.col,
            "real inventory cursor did not select the health potion")
        key("e")
        local stats = game.world:getComponent(smoke.playerId, "Stats")
        check(inventory.items[smoke.potionKey] == nil, "selected real health potion was not consumed")
        check(stats.current.hp > smoke.hpBeforePotion, "real health potion did not heal the player")
        check(containsLog(feedbackOf(game), "恢复"), "CombatFeedback did not record the real consumable healing")

        navigateInventoryCursor(game, smoke.armorCell.row, smoke.armorCell.col)
        key("e")
        local equipment = game.world:getComponent(smoke.playerId, "Equipment")
        check(equipment.slots.armor == smoke.armorKey and inventory.items[smoke.armorKey],
            "real inventory selection did not equip the fixture leather armor")
        check(getPosition(game, smoke.playerId).x == posBefore.x and
            getPosition(game, smoke.playerId).y == posBefore.y,
            "gameplay movement was not blocked while inventory was open")
        key("i")
        check(game.inventoryVisible == false, "I callback did not close the inventory panel")
        smoke.phase = "post_inventory_i_closed"
        resetWait(smoke)

    elseif smoke.phase == "post_inventory_i_closed" then
        check(game.inventoryVisible == false, "inventory did not stay closed between real I presses")
        key("i")
        check(game.inventoryVisible == true, "I callback did not reopen the inventory panel")
        smoke.phase = "post_inventory_i_opened"

    elseif smoke.phase == "post_inventory_i_opened" then
        check(game.inventoryVisible == true, "inventory did not stay open before the Tab close")
        key("tab")
        check(game.inventoryVisible == false, "Tab callback did not close the inventory panel")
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
            RuntimeSmokeExtended.requestCapture(smoke, "character-modal")
        else
            waitFrame(smoke, smoke.phase, "enemy turn did not return control before character modal test")
        end

    elseif smoke.phase == "post_modal_draw" then
        local modal = game.characterModal
        check(modal and modal:isOpen() and type(modal._buttons) == "table" and #modal._buttons > 0,
            "character modal did not draw real interactive hitboxes")
        local inputBuffer = getInputBufferSize(game)
        key("right")
        check(modal:isOpen() and getInputBufferSize(game) == inputBuffer,
            "character modal play input was not blocked while open")
        local screenWidth, screenHeight = love.graphics.getDimensions()
        if screenWidth == 320 and screenHeight == 240 then
            local skillsTab
            for _, button in ipairs(modal._buttons) do
                if button.kind == "tab" and button.value == "skills" then skillsTab = button end
            end
            check(skillsTab ~= nil, "compact character modal did not draw its skills tab")
            check(skillsTab.width > 0 and skillsTab.height > 0
                and skillsTab.x >= 0 and skillsTab.y >= 0
                and skillsTab.x + skillsTab.width <= screenWidth
                and skillsTab.y + skillsTab.height <= screenHeight,
                "compact skills tab hitbox is empty or leaves the viewport")
            mouse(skillsTab.x + skillsTab.width / 2, skillsTab.y + skillsTab.height / 2, 1)
            check(modal.activeTab == "skills", "compact character modal did not select its skills tab")
            smoke.skillScrollAttempts = 0
            smoke.phase = "post_modal_skills_draw"
        else
            local isLargeMode = (screenWidth == 640 and screenHeight == 480) or
                (screenWidth == 2560 and screenHeight == 1440) or
                (smoke.startupWindow and screenWidth == smoke.startupWindowWidth and
                    screenHeight == smoke.startupWindowHeight)
            check(isLargeMode,
                "smoke UI assertions require 320x240, 640x480, 2560x1440, or startup viewport")
            check(armDrawnUnlockOrScroll(game, smoke, modal, false),
                "large viewport skill list did not draw a visible enabled fixed-slot unlock")
        end

    elseif smoke.phase == "post_modal_skills_draw" then
        local modal = game.characterModal
        check(modal:isOpen() and modal.activeTab == "skills" and #modal._buttons > 0,
            "compact skill page was not drawn before its real unlock click")
        armDrawnUnlockOrScroll(game, smoke, modal, true)

    elseif smoke.phase == "post_modal_skills_scroll_draw" then
        local modal = game.characterModal
        check(modal:isOpen() and modal.activeTab == "skills" and #modal._buttons > 0,
            "compact skill page was not drawn after real wheel input")
        armDrawnUnlockOrScroll(game, smoke, modal, true)

    elseif smoke.phase == "post_modal_unlock" then
        local hitbox = smoke.unlockFixture
        check(hitbox and hitbox.id == smoke.expectedSkill and hitbox.slot == smoke.expectedSlot,
            "smoke did not retain the selected real drawn skill hitbox")
        mouse(hitbox.x, hitbox.y, 1)
        local player = game.world:getComponent(smoke.playerId, "Player")
        local ability = game.world:getComponent(smoke.playerId, "Ability")
        check(player.skillPoints == smoke.skillPointsBefore - 1,
            "real character-modal skill click did not spend one player skill point")
        check(ability.abilities[smoke.expectedSkill] == true and
            ability.hotbar[smoke.expectedSlot] == smoke.expectedSkill,
            "real character-modal click did not unlock the fixed hotbar slot in ECS")
        key("k")
        check(not game.characterModal:isOpen(), "K callback did not close the character modal")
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
            if smoke.bossFixtureCount == 1 then RuntimeSmokeExtended.requestCapture(smoke, "boss") end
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
        restartThroughCallback(game, smoke, "gameover R restart")
        smoke.phase = "post_fresh_gameover_run"

    elseif smoke.phase == "post_fresh_gameover_run" then
        assertFreshHintOnly(game, smoke.freshRun, "gameover R restart")
        if not RuntimeSmokeArt.start(game, smoke) then
            smoke.phase = "done"
            resetWait(smoke)
        end
    end
end

return RuntimeSmokeExtended
