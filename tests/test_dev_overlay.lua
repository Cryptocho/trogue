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
        equal(#entries, 19)
        local expected = {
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
        assert(game:launchDevScenario(Scenarios.create()[3]))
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
        love.keypressed("down")
        love.keypressed("enter")
        equal(game.devOverlay:isOpen(), false)
        equal(game.runId, runId + 1, "keyboard activation starts a new scenario")
        equal(game.story.panel.kind, "selection", "keyboard activation reaches survivor selection")

        love.keypressed("f1")
        love.mousepressed(2016, 1342, 1)
        equal(game.devOverlay:isOpen(), false, "mouse close cancels")
        local mouseRunId, mouseStory = game.runId, game.story
        love.keypressed("f1")
        love.mousepressed(500, 254 + 2 * 98 + 20, 1)
        equal(game.devOverlay:isOpen(), false)
        equal(game.runId, mouseRunId + 1, "mouse activation starts a new scenario")
        equal(game.story.panel.context, "elder_request", "mouse activation reaches the selected scenario")
        assert(game.story ~= mouseStory, "successful activation replaces only the in-memory run")

        love.keypressed("f1")
        love.keypressed("home")
        love.keypressed("pagedown")
        love.keypressed("enter")
        equal(game.world:getComponent(game:getPlayerId(), "Weapon").weaponId, "greatsword",
            "page two exposes its first weapon preset")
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
