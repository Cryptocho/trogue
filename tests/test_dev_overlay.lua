local DevOverlay = require("src.ui.dev_overlay")
local Scenarios = require("src.dev_scenarios")
local Layout = require("src.ui.layout_2k")

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function makeGame()
    local env = {}
    for key, value in pairs(_G) do env[key] = value end
    local quits = {}
    env.love = {
        graphics = {getDimensions = function() return 2560, 1440 end},
        event = {quit = function(code) quits[#quits + 1] = code end},
        mouse = {getPosition = function() return 1280, 720 end},
        keyboard = {isDown = function() return false end},
    }
    local baseRequire = require
    env.require = function(name)
        if name == "src.systems.map_renderer" or name == "src.systems.render" then
            local module = assert(loadfile(name:gsub("%.", "/") .. ".lua", "t", env))()
            module.init = nil
            return module
        end
        return baseRequire(name)
    end
    local game = assert(loadfile("src/main.lua", "t", env))()
    game.smokeMode = true
    game.characterModal = require("src.ui.character_modal").create()
    assert(game:initializeFreshRun())
    return game, env.love, quits
end

local function equippedItem(game)
    local playerId = game:getPlayerId()
    local equipment = game.world:getComponent(playerId, "Equipment")
    local inventory = game.world:getComponent(playerId, "Inventory")
    local key = equipment and equipment.slots.main_hand
    return key and inventory.items[key] and inventory.items[key].itemId
end

local function inventoryCount(game, itemId)
    local inventory = game.world:getComponent(game:getPlayerId(), "Inventory")
    local count = 0
    for _, item in pairs(inventory and inventory.items or {}) do
        if item.itemId == itemId then count = count + 1 end
    end
    return count
end

local function scenario(entries, title)
    for _, entry in ipairs(entries) do
        if entry.title == title then return entry end
    end
    error("missing developer scenario: " .. title, 2)
end

local function scenarioIndex(entries, title)
    for index, entry in ipairs(entries) do
        if entry.title == title then return index end
    end
    error("missing developer scenario: " .. title, 2)
end

local function sceneObject(game, id)
    for _, object in ipairs(game.storyScene and game.storyScene.objects or {}) do
        if object.id == id then return object end
    end
end

local function playerPosition(game)
    return assert(game.world:getComponent(game:getPlayerId(), "Position"))
end

local function assertAdjacentToObject(game, id)
    local object = assert(sceneObject(game, id), "missing scene object: " .. tostring(id))
    local position = playerPosition(game)
    equal(math.max(math.abs(position.x - object.x), math.abs(position.y - object.y)), 1,
        "player should be adjacent to " .. tostring(id))
end

local function setTestCameraAtPlayer(game)
    local position = playerPosition(game)
    game.lastCameraX, game.lastCameraY = position.x, position.y
    game.lastWorldScale = 5
    game.inputSystem:setRenderedCamera(position.x, position.y, 5, 2560, 1440)
end

local function allowHeadlessDoorwayDraw(love)
    love.graphics.push = function() end
    love.graphics.pop = function() end
    love.graphics.setLineWidth = function() end
    love.graphics.setColor = function() end
    love.graphics.rectangle = function() end
end

local function assertDoorwayHighlight(love, game, x, y, message)
    local previousLove = _G.love
    _G.love = love
    local ok, highlighted = pcall(
        require("src.ui.story_object_view").drawDoorwayHighlight,
        game, x, y, false)
    _G.love = previousLove
    assert(ok, highlighted)
    assert(highlighted, message)
end

local function assertAdjacentSoul(game)
    local player = game.world:getComponent(game:getPlayerId(), "Position")
    local fog = game:getSystem("FogOfWar")
    for _, result in ipairs(game.world:query({"Actor", "Position"})) do
        if result.components.Actor.prototypeId == "soul" then
            local target = result.components.Position
            if math.max(math.abs(target.x - player.x), math.abs(target.y - player.y)) == 1 then
                assert(not fog or fog:isVisible(target.x, target.y),
                    "the nearby soul should be visible for an immediate attack")
                return true
            end
        end
    end
    error("the preset should leave a visible soul beside the player", 2)
end

return function(register)
    register("developer overlay supports keyboard, mouse, close, and paged entries", function()
        local entries = {}
        for index = 1, 19 do
            entries[index] = {
                group = "测试", title = "场景 " .. index,
                description = "分页和点击测试",
            }
        end
        local menu = DevOverlay.create(entries)
        equal(menu:isOpen(), false)
        menu:open()
        equal(menu:isOpen(), true)
        menu:keypressed("down")
        equal(menu:keypressed("enter"), entries[2], "Enter activates the focused row")
        menu:keypressed("pagedown")
        equal(menu:keypressed("kpenter"), entries[18], "page navigation keeps the focused item")
        menu:keypressed("pageup")
        menu:mousemoved(500, 254 + 6 * 98 + 20)
        equal(menu:mousepressed(500, 254 + 6 * 98 + 20, 1), entries[7],
            "mouse hover and click activate the selected row")
        menu:keypressed("escape")
        equal(menu:isOpen(), false, "Escape cancels without activating an entry")
        menu:open()
        menu:mousepressed(2016, 1342, 1)
        equal(menu:isOpen(), false, "the visible close button cancels")
    end)

    register("developer scenario catalog launches every authored runtime setup", function()
        local game = makeGame()
        local entries = Scenarios.create()
        equal(#entries, 30)
        local expected = {
            ["教堂祭坛与三圣壁画"] = function()
                equal(game.currentMapType, "church")
                local position = playerPosition(game)
                equal(position.x, 25)
                equal(position.y, 7)
            end,
            ["红林铁匠铺门阶"] = function()
                equal(game.story.area, "rothenforst")
                equal(game.currentMapType, "overworld")
                assert(sceneObject(game, "blacksmith"))
                equal(game.story.panel, nil)
                assertAdjacentToObject(game, "blacksmith")
            end,
            ["阿曼达卷轴领取"] = function()
                equal(game.currentMapType, "church")
                equal(game.story.oak.discovered, true)
                equal(game.story.oak.opened, false)
                equal(game.story.panel, nil)
                assert(sceneObject(game, "amanda").interactive)
                assertAdjacentToObject(game, "amanda")
            end,
            ["探查：无武器第2格"] = function()
                equal(game.characterModal:isOpen(), false)
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "fists")
                equal(game.world:getComponent(game:getPlayerId(), "Ability").hotbar[2], "search")
            end,
            ["探查：大剑第8格"] = function()
                equal(game.characterModal:isOpen(), false)
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "greatsword")
                equal(game.world:getComponent(game:getPlayerId(), "Ability").hotbar[8], "search")
                equal(inventoryCount(game, "weapon_greatsword"), 1)
            end,
            ["探查：匕首第9格"] = function()
                equal(game.characterModal:isOpen(), false)
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "dagger")
                equal(game.world:getComponent(game:getPlayerId(), "Ability").hotbar[9], "search")
                equal(inventoryCount(game, "weapon_dagger"), 1)
            end,
            ["石门：普通命中"] = function()
                equal(game.story.oak.discovered, true)
                equal(game.story.oak.hits, 0)
                equal(game.story.oak.opened, false)
                local door = assert(sceneObject(game, "oak_hidden_door"))
                equal(door.hidden, false)
                equal(door.opened, false)
                assertAdjacentToObject(game, "oak_hidden_door")
            end,
            ["石门：最后一击"] = function()
                equal(game.story.oak.hits, 14)
                local door = assert(sceneObject(game, "oak_hidden_door"))
                equal(door.hidden, false)
                equal(door.visual.openAnimation.frames, 9)
                assertAdjacentToObject(game, "oak_hidden_door")
            end,
            ["卷轴破封"] = function()
                equal(game.story.oak.scrollGranted, true)
                equal(game.story.oak.opened, false)
                local inventory = game.world:getComponent(game:getPlayerId(), "Inventory")
                local found
                for _, item in pairs(inventory.items) do
                    if item.itemId == "oak_seal_scroll" then found = true end
                end
                assert(found, "the actual seal scroll should be in the bag")
                assertAdjacentToObject(game, "oak_hidden_door")
            end,
            ["橡木洞入口返程"] = function()
                equal(game.currentMapType, "oak_hollow")
                assert(sceneObject(game, "oak_entrance"))
                equal(game.story.panel, nil)
                assertAdjacentToObject(game, "oak_entrance")
            end,
            ["神造物：四格占位"] = function()
                equal(game.story.oak.opened, true)
                equal(game.storyScene.mapData[14]:sub(33, 33), ".")
                local boss, bossPosition
                for _, result in ipairs(game.world:query({"Actor", "Position"})) do
                    if result.components.Actor.prototypeId == "oak_godwork" then
                        boss, bossPosition = result.components.Actor, result.components.Position
                        break
                    end
                end
                assert(boss and bossPosition, "the arena should contain a real Godwork actor")
                equal(boss.footprint.width, 2)
                equal(boss.footprint.height, 2)
                local position = playerPosition(game)
                local left = bossPosition.x - boss.footprint.anchorX
                local top = bossPosition.y - boss.footprint.anchorY
                local right = left + boss.footprint.width - 1
                local bottom = top + boss.footprint.height - 1
                local dx = math.max(left - position.x, 0, position.x - right)
                local dy = math.max(top - position.y, 0, position.y - bottom)
                equal(math.max(dx, dy), 1, "player should stand beside any cell of the 2x2 Godwork")
            end,
            ["废墟开场"] = function() equal(game.story.panel.kind, "intro") end,
            ["幸存者抉择"] = function() equal(game.story.panel.kind, "selection") end,
            ["村长的木料委托"] = function()
                equal(game.currentMapType, "overworld")
                equal(game.story.panel.context, "elder_request")
            end,
            ["木匠标记旧路"] = function() equal(game.story.panel.context, "carpenter_request") end,
            ["营建与篝火休整"] = function() equal(game.story.panel.context, "fire_rest") end,
            ["奥米乌斯的三日之约"] = function() equal(game.story.panel.context, "omi_village") end,
            ["武器存货与井水"] = function()
                equal(game.story.panel, nil)
                equal(game.shopSession.shopId, "village_smith")
            end,
            ["湖畔与绕行小路"] = function()
                equal(game.story.area, "village_woods")
                equal(game.currentMapType, "overworld")
            end,
            ["车队遗址与游魂"] = function()
                equal(game.story.area, "convoy")
                equal(game.story.panel.context, "cart_offer")
            end,
            ["老石桥的弗诺西斯"] = function()
                equal(game.story.area, "old_bridge")
                assert(game.story.panel, "bridge interaction should open its story panel")
            end,
            ["红林前哨铁匠铺"] = function()
                equal(game.currentMapType, "rothenforst_blacksmith")
                equal(game.shopSession.shopId, "blacksmith")
            end,
            ["行程图与旅途札记"] = function() equal(game.story.panel.kind, "map") end,
            ["东侧林地猎狼"] = function()
                equal(game.currentMapType, "forest")
                assert(game.bossSpawn, "forest should contain its authored wolf")
            end,
            ["三圣一教堂"] = function()
                equal(game.currentMapType, "church")
                assert(game.story.panel, "church reunion should open its story panel")
            end,
            ["橡木洞地宫"] = function()
                equal(game.currentMapType, "oak_hollow")
                assert(game.world:getComponent(game:getPlayerId(), "Position"))
            end,
            ["强盗营地围攻"] = function()
                equal(game.currentMapType, "bandit_camp")
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "longbow")
            end,
            ["大剑架势与战技树"] = function()
                equal(game.characterModal:isOpen(), true)
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "greatsword")
                equal(equippedItem(game), "weapon_greatsword")
                equal(inventoryCount(game, "weapon_greatsword"), 1)
                equal(game.characterModal.activeTab, "greatsword")
                local ability = game.world:getComponent(game:getPlayerId(), "Ability")
                assert(ability.abilities.gs_heavy_cleave)
                assert(ability.hotbar[3] == "gs_heavy_cleave",
                    "the greatsword page should expose its learned cleave")
                game.characterModal:close()
                assertAdjacentSoul(game)
            end,
            ["匕首机动与战技树"] = function()
                equal(game.characterModal:isOpen(), true)
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "dagger")
                equal(equippedItem(game), "weapon_dagger")
                equal(inventoryCount(game, "weapon_dagger"), 1)
                equal(game.characterModal.activeTab, "dagger")
                local ability = game.world:getComponent(game:getPlayerId(), "Ability")
                assert(ability.abilities.dg_weakness)
                assert(ability.hotbar[3] == "dg_weakness",
                    "the dagger page should expose its learned weakness strike")
                game.characterModal:close()
                assertAdjacentSoul(game)
            end,
            ["长剑实战与装备属性"] = function()
                equal(game.characterModal:isOpen(), true)
                equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "longsword")
                equal(equippedItem(game), "weapon_longsword")
                equal(game.characterModal.activeTab, "attributes")
                local ability = game.world:getComponent(game:getPlayerId(), "Ability")
                assert(ability.hotbar[1] == "basic_attack", "longsword should expose its real basic attack")
                game.characterModal:close()
                assertAdjacentSoul(game)
            end,
        }
        for _, entry in ipairs(entries) do
            local ok, reason = game:launchDevScenario(entry)
            assert(ok, entry.title .. ": " .. tostring(reason))
            local verify = expected[entry.title]
            assert(verify, "scenario has no outcome assertion: " .. entry.title)
            local verified, failure = pcall(verify)
            assert(verified, entry.title .. ": " .. tostring(failure))
        end
    end)

    register("quick presets perform search, door, scroll, and return actions through input", function()
        local game, love = makeGame()
        local entries = Scenarios.create()
        local StoryObjectView = require("src.ui.story_object_view")
        local function launch(title)
            local ok, reason = game:launchDevScenario(scenario(entries, title))
            assert(ok, title .. ": " .. tostring(reason))
            equal(game.characterModal:isOpen(), false, title .. " is ready for world input")
            equal(game.inventoryVisible, false, title .. " does not inherit the previous inventory")
            equal(game.shopSession, nil, title .. " does not inherit the previous shop")
            equal(game.story.panel, nil, title .. " does not inherit the previous story panel")
            equal(game.storyAction, nil, title .. " does not inherit the previous action")
            equal(game.inputSystem:isInAimMode(), false, title .. " does not inherit aim mode")
            equal(game.inputSystem:getPendingAbility(), nil,
                title .. " does not inherit a pending ability")
        end
        local function assertNoAdjacentActor(position)
            for _, result in ipairs(game.world:query({"Actor", "Position"})) do
                local actorPosition = result.components.Position
                assert(math.max(math.abs(position.x - actorPosition.x),
                    math.abs(position.y - actorPosition.y)) > 1,
                    "the search setup should not be blocked by an adjacent actor")
            end
        end
        launch("探查：无武器第2格")
        local door = assert(sceneObject(game, "oak_hidden_door"))
        local position = playerPosition(game)
        equal(math.max(math.abs(position.x - door.x), math.abs(position.y - door.y)), 6)
        equal(position.x, 33)
        equal(position.y, 20)
        assertNoAdjacentActor(position)
        assert(game:getSystem("FogOfWar"):isVisible(door.x, door.y))
        assert(door.hidden)
        love.keypressed("2")
        equal(door.hidden, false,
            "the unarmed second hotbar slot reveals a visible door six tiles away")

        launch("探查：大剑第8格")
        door = assert(sceneObject(game, "oak_hidden_door"))
        position = playerPosition(game)
        equal(math.max(math.abs(position.x - door.x), math.abs(position.y - door.y)), 6)
        equal(position.x, 33)
        equal(position.y, 20)
        assertNoAdjacentActor(position)
        assert(game:getSystem("FogOfWar"):isVisible(door.x, door.y))
        assert(door.hidden)
        love.keypressed("8")
        equal(door.hidden, false,
            "the greatsword eighth hotbar slot reveals a visible door six tiles away")

        launch("探查：匕首第9格")
        position = playerPosition(game)
        local trapId, trapInView
        for _, result in ipairs(game.world:query({"Trap", "Position"})) do
            local trapPosition = result.components.Position
            if trapPosition.x == 11 and trapPosition.y == 30 then
                trapId, trapInView = result.id, trapPosition
                break
            end
        end
        assert(trapInView)
        equal(math.max(math.abs(position.x - trapInView.x), math.abs(position.y - trapInView.y)), 7)
        assert(game:getSystem("FogOfWar"):isVisible(trapInView.x, trapInView.y))
        assertNoAdjacentActor(position)
        assert(not game.world:getComponent(trapId, "Trap").detected)
        local slot = Layout.hotbarSlot(9)
        love.mousepressed(slot.x + slot.w / 2, slot.y + slot.h / 2, 1)
        assert(game.world:getComponent(trapId, "Trap").detected,
            "the ninth hotbar slot should find a visible trap seven tiles away")

        launch("阿曼达卷轴领取")
        love.keypressed("f")
        equal(game.story.panel.context, "amanda_oak_scroll")
        love.keypressed("return")
        equal(game.story.oak.scrollGranted, true)
        local inventory = game.world:getComponent(game:getPlayerId(), "Inventory")
        local scrollKey
        for key, item in pairs(inventory.items) do
            if item.itemId == "oak_seal_scroll" then scrollKey = key end
        end
        assert(scrollKey, "Amanda's real choice should grant the scroll")

        launch("石门：普通命中")
        local door = assert(sceneObject(game, "oak_hidden_door"))
        setTestCameraAtPlayer(game)
        local doorX = 1280 + (door.x - game.lastCameraX) * 80
        local doorY = 720 + (door.y - game.lastCameraY) * 80
        love.mousepressed(doorX, doorY, 1)
        equal(game.story.oak.hits, 1)
        equal(game.story.oak.opened, false)

        launch("石门：最后一击")
        door = assert(sceneObject(game, "oak_hidden_door"))
        setTestCameraAtPlayer(game)
        doorX = 1280 + (door.x - game.lastCameraX) * 80
        doorY = 720 + (door.y - game.lastCameraY) * 80
        love.mousepressed(doorX, doorY, 1)
        assert(game.storyAction, "the final hit should begin the door animation")
        equal(game.storyAction.action, "oak_door_open")
        equal(game.storyAction.duration, 0.9)
        love.update(0.9)
        equal(game.story.oak.opened, true)
        equal(game.storyScene.mapData[14]:sub(33, 33), ".",
            "the opened doorway should be passable")

        launch("卷轴破封")
        love.keypressed("i")
        local scrollItem
        inventory = game.world:getComponent(game:getPlayerId(), "Inventory")
        for _, item in pairs(inventory.items) do
            if item.itemId == "oak_seal_scroll" then scrollItem = item end
        end
        assert(scrollItem)
        local bagCell = Layout.bagCell(scrollItem.row, scrollItem.col)
        love.mousemoved(bagCell.x + bagCell.w / 2, bagCell.y + bagCell.h / 2)
        love.keypressed("e")
        assert(game.storyAction, "using the seal scroll should begin the opening animation")
        equal(game.storyAction.action, "oak_door_open")
        equal(game.storyAction.duration, 0.9)
        equal(game.story.oak.opened, false, "the seal remains closed during the animation")
        love.update(0.9)
        equal(game.story.oak.opened, true, "using the real bag item should open the sealed door")
        equal(game.story.oak.scrollUsed, true)
        equal(game.storyScene.mapData[14]:sub(33, 33), ".",
            "the scroll-opened doorway should also be passable")

        launch("橡木洞入口返程")
        local entrance = assert(sceneObject(game, "oak_entrance"))
        setTestCameraAtPlayer(game)
        local entranceRect = assert(StoryObjectView.doorwayRect(game, entrance))
        local anchorX = 1280 + (entrance.x - game.lastCameraX) * 80
        local anchorY = 720 + (entrance.y - game.lastCameraY) * 80
        assert(not (anchorX >= entranceRect.x and anchorX < entranceRect.x + entranceRect.w
            and anchorY >= entranceRect.y and anchorY < entranceRect.y + entranceRect.h),
            "the Oak object anchor is outside its painted doorway hitbox")
        equal(StoryObjectView.pickObject(game, anchorX, anchorY), nil,
            "the unhighlighted object anchor is not a doorway click target")
        love.mousemoved(anchorX, anchorY)
        love.mousepressed(anchorX, anchorY, 1)
        love.mousereleased(anchorX, anchorY, 1)
        equal(game.currentMapType, "oak_hollow",
            "pressing/releasing outside the painted arch must not return from the dungeon")
        equal(game.story.area, "oak_hollow",
            "the anchor fallback cannot bypass the painted doorway bounds")
        if game.turnSystem:getPhase() == "enemy" then game.world:update(0) end
        equal(game.turnSystem:getPhase(), "player",
            "finish the ordinary turn caused by the outside click before the real doorway click")
        if game.inputSystem.autoMoveActive then game.inputSystem:stopAutoMove("test") end
        local entranceX, entranceY = entranceRect.x + entranceRect.w / 2,
            entranceRect.y + entranceRect.h / 2
        allowHeadlessDoorwayDraw(love)
        love.mousemoved(entranceX, entranceY)
        assertDoorwayHighlight(love, game, entranceX, entranceY,
            "the oak entrance should visibly highlight under the pointer")
        equal(StoryObjectView.pickObject(game, entranceX, entranceY), "oak_entrance")
        love.mousepressed(entranceX, entranceY, 1)
        love.mousereleased(entranceX, entranceY, 1)
        assert(game.currentMapType ~= "oak_hollow", "the real entrance interaction should return outside")
        assert(game.story.area ~= "oak_hollow")

        launch("神造物：四格占位")
        local bossId, bossPosition
        for _, result in ipairs(game.world:query({"Actor", "Position", "Stats"})) do
            if result.components.Actor.prototypeId == "oak_godwork" then
                bossId, bossPosition = result.id, result.components.Position
                break
            end
        end
        assert(bossId and bossPosition)
        local targetX, targetY = bossPosition.x - 1, bossPosition.y - 1
        setTestCameraAtPlayer(game)
        local target = game.world:getComponent(bossId, "Stats")
        local initialHp = target.current.hp
        love.keypressed("1")
        assert(game.inputSystem:isInAimMode(), "basic attack should enter target selection")
        local player = playerPosition(game)
        love.mousepressed(
            1280 + (targetX - player.x) * 80,
            720 + (targetY - player.y) * 80,
            1)
        assert(target.current.hp < initialHp,
            "a real aimed attack should hit the non-anchor cell of the 2x2 boss")

        launch("红林铁匠铺门阶")
        setTestCameraAtPlayer(game)
        local shop = assert(sceneObject(game, "blacksmith"))
        local doorway = assert(StoryObjectView.doorwayRect(game, shop))
        local hoverX, hoverY = doorway.x + doorway.w / 2, doorway.y + doorway.h / 2
        love.mousemoved(hoverX, hoverY)
        assertDoorwayHighlight(love, game, hoverX, hoverY,
            "the storefront door should visibly highlight under the pointer")
        equal(StoryObjectView.pickObject(game, hoverX, hoverY), "blacksmith",
            "the storefront's painted door should be in the hover target")
        love.mousepressed(hoverX, hoverY, 1)
        equal(game.currentMapType, "rothenforst_blacksmith",
            "clicking the hovered storefront door should enter the real shop")
    end)

    register("F1 intercepts shop mouse input and cancel preserves the merchant session", function()
        local game, love = makeGame()
        local entries = Scenarios.create()
        for _, entry in ipairs(entries) do
            if entry.title == "武器存货与井水" then
                assert(game:launchDevScenario(entry))
                break
            end
        end
        local session = assert(game.shopSession)
        local source, target = Layout.shopCell(1, 1), Layout.bagCell(4, 4)
        local gold = game.story.gold
        love.mousepressed(source.x + 20, source.y + 20, 1)
        local drag = assert(session.drag, "shop starts the drag before F1 opens")
        local mx, my = session.mx, session.my
        love.keypressed("f1")
        love.keypressed("down")
        equal(game.shopSession, session, "F1 keyboard navigation cannot replace the open warehouse")
        love.mousemoved(target.x + 20, target.y + 20)
        love.mousereleased(target.x + 20, target.y + 20, 1)
        equal(session.mx, mx, "mouse motion does not reach the shop")
        equal(session.my, my, "mouse motion does not reach the shop")
        equal(session.drag, drag, "mouse release does not end the paused drag")
        equal(game.story.gold, gold, "an overlaid shop cannot sell anything")
        love.keypressed("escape")
        equal(game.shopSession, session)
        love.keypressed("escape")
        equal(session.drag, nil, "the restored shop can cancel its paused drag")
        love.mousepressed(source.x + 20, source.y + 20, 1)
        love.mousereleased(target.x + 20, target.y + 20, 1)
        equal(session.drag, nil)
        equal(game.story.gold, gold - 35)

        love.keypressed("f1")
        love.keypressed("home")
        love.keypressed("enter")
        equal(game.shopSession, nil, "replacing the run clears the previous shop")
    end)

    register("F1 overlay pauses input and time; keyboard and mouse jumps work; cancel preserves run", function()
        local game, love, quits = makeGame()
        local entries = Scenarios.create()
        assert(game:launchDevScenario(scenario(entries, "村长的木料委托")))
        local survivorIndex = scenarioIndex(entries, "幸存者抉择")
        local greatswordIndex = scenarioIndex(entries, "大剑架势与战技树")
        local runId, story = game.runId, game.story
        love.keypressed("f1")
        equal(game.devOverlay:isOpen(), true, "F1 opens from a story panel")
        local clock = game.storyClock
        local playerId = game:getPlayerId()
        local position = game.world:getComponent(playerId, "Position")
        local x, y = position.x, position.y
        love.keypressed("w")
        love.update(30)
        equal(game.storyClock, clock, "opening the overlay freezes story time")
        position = game.world:getComponent(playerId, "Position")
        equal(position.x, x, "overlay navigation cannot move the player")
        equal(position.y, y, "overlay navigation cannot move the player")
        love.keypressed("escape")
        equal(game.devOverlay:isOpen(), false, "Escape cancels the overlay")
        equal(game.runId, runId, "cancel does not replace the run")
        equal(game.story, story, "cancel retains the existing story")
        equal(#quits, 0)

        love.keypressed("f1")
        love.keypressed("f1", nil, true)
        equal(game.devOverlay:isOpen(), true, "repeat events do not close the overlay")
        love.keypressed("home")
        for _ = 2, survivorIndex do love.keypressed("down") end
        love.keypressed("enter")
        equal(game.devOverlay:isOpen(), false)
        equal(game.runId, runId + 1, "keyboard activation starts a new scenario")
        equal(game.story.panel.kind, "selection", "keyboard activation reaches survivor selection")

        love.keypressed("f1")
        love.mousepressed(2016, 1342, 1)
        equal(game.devOverlay:isOpen(), false, "mouse close cancels")
        local mouseRunId, mouseStory = game.runId, game.story
        local quickChurch = scenario(entries, "教堂祭坛与三圣壁画")
        equal(entries[1], quickChurch, "fast checks should stay at the start of the catalog")
        love.keypressed("f1")
        love.mousepressed(500, 254 + 20, 1)
        equal(game.devOverlay:isOpen(), false)
        equal(game.runId, mouseRunId + 1, "mouse activation starts a new scenario")
        equal(game.currentMapType, "church", "mouse activation reaches the selected scenario")
        assert(game.story ~= mouseStory, "successful activation replaces only the in-memory run")

        love.keypressed("f1")
        love.keypressed("end")
        for _ = 1, #entries - greatswordIndex do love.keypressed("up") end
        love.keypressed("enter")
        equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "greatsword",
            "page two exposes the greatsword preset")
        equal(game.devOverlay:isOpen(), false)
        love.keypressed("f1")
        love.keypressed("down")
        love.keypressed("enter")
        equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "dagger",
            "the second item on page two activates")
        love.keypressed("f1")
        love.keypressed("down")
        love.keypressed("enter")
        equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "longsword",
            "the last item on page two activates")
    end)
end
