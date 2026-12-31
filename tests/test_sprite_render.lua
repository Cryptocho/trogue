local RenderSystem = require("src.systems.render")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

return function(register)
    register("RenderSystem caches successful sprites with nearest filtering", function()
        local originalLove = rawget(_G, "love")
        local calls = 0
        local filter = nil
        local image = {
            getDimensions = function() return 32, 48 end,
            setFilter = function(_, minFilter, magFilter)
                filter = {minFilter, magFilter}
            end,
        }
        rawset(_G, "love", {
            graphics = {
                newImage = function(path)
                    calls = calls + 1
                    assertEqual(path, "assets/sprites/mad_blue_wolf.png")
                    return image
                end,
            },
        })

        local system = {spriteCache = {}}
        local ok, err = pcall(function()
            assertEqual(RenderSystem.getSprite(system, "assets/sprites/mad_blue_wolf.png"), image)
            assertEqual(RenderSystem.getSprite(system, "assets/sprites/mad_blue_wolf.png"), image)
            assertEqual(calls, 1, "image should be loaded once")
            assertEqual(filter[1], "nearest")
            assertEqual(filter[2], "nearest")
        end)
        rawset(_G, "love", originalLove)
        if not ok then error(err, 2) end
    end)

    register("RenderSystem caches missing sprites and retries no failed path", function()
        local originalLove = rawget(_G, "love")
        local calls = 0
        rawset(_G, "love", {
            graphics = {
                newImage = function()
                    calls = calls + 1
                    error("missing image")
                end,
            },
        })

        local system = {spriteCache = {}}
        local ok, err = pcall(function()
            assertEqual(RenderSystem.getSprite(system, "assets/sprites/not_found.png"), nil)
            assertEqual(RenderSystem.getSprite(system, "assets/sprites/not_found.png"), nil)
            assertEqual(calls, 1, "failed image should not be loaded again")
            assertEqual(system.spriteCache["assets/sprites/not_found.png"],
                RenderSystem.MISSING_SPRITE, "failure should retain its cache sentinel")
        end)
        rawset(_G, "love", originalLove)
        if not ok then error(err, 2) end
    end)

    register("world sprites anchor to tile bottom center", function()
        local x, y = RenderSystem.getSpriteDrawPosition(2, 3, 32, 48)
        assertEqual(x, 8)
        assertEqual(y, 0)
        assertEqual(x + 32 / 2, 24, "sprite center should match tile center")
        assertEqual(y + 48, 48, "sprite bottom should match tile bottom")
    end)

    register("forest snares stay under feet, protect their footprint and never reveal fog", function()
        local world = require("src.core.ecs").createWorld()
        world:spawn({Position = {x = 2, y = 3}, Trap = {}})
        world:spawn({Position = {x = 3, y = 3}, Trap = {}})
        world:spawn({Position = {x = 4, y = 3}, Trap = {hidden = true}})
        world:spawn({Position = {x = 5, y = 3}, Trap = {
            hidden = true, detected = true, art = "oak_trap",
        }})
        local draws = {}
        local env = {}
        for key, value in pairs(_G) do env[key] = value end
        env.love = {graphics = {
            setColor = function() end,
            draw = function(_, x, y, _, sx, sy)
                draws[#draws + 1] = {x = x, y = y, sx = sx, sy = sy}
            end,
        }}
        local renderer = assert(loadfile("src/systems/render.lua", "t", env))()
        renderer.getSprite = function(_, path)
            assert(path == "assets/sprites/forest_snare.png"
                or path == "assets/story/oak_trap.png", "trap should use its authored art")
            return {}
        end
        local fog = {isVisible = function(_, x) return x == 2 or x == 4 or x == 5 end}
        local count, protected = renderer:drawGroundItems(world, 4, -1, fog)
        assertEqual(count, 0, "traps are not loot")
        assertEqual(#draws, 2, "the concealed trap stays hidden while a detected one renders")
        assertEqual(#protected, 2, "concealed traps do not clear the canopy")
        local draw, box = draws[1], protected[1]
        assertEqual(draw.sx * 5, 2)
        assertEqual(draw.sy * 5, 2)
        assertEqual(box.x, draw.x)
        assertEqual(box.y, draw.y)
        assertEqual(box.w * 5, 32)
        assertEqual(box.h * 5, 32)
        assertEqual(box.x + box.w / 2, 28)
        assert(box.y > 31 and box.y + box.h < 47, "trap sits inside the tile, not on the next row")
        assertEqual(draws[2].sx * 5, 3, "oak spikes render at their authored three-pixel scale")
    end)

    register("depth follows interpolated feet before the tree row is reached", function()
        local env, order = {}, {}
        for key, value in pairs(_G) do env[key] = value end
        local function noop() end
        env.love = {
            mouse = {getPosition = function() return 0, 0 end},
            graphics = {
                clear = noop, push = noop, pop = noop, origin = noop, setScissor = noop,
                translate = noop, scale = noop, getDimensions = function() return 2560, 1440 end,
            },
        }
        local game = assert(loadfile("src/main.lua", "t", env))()
        local world = require("src.core.ecs").createWorld()
        game.world, game.combatFeedback = world, {drawScreen = noop}
        local tween = {active = true, visualX = 6, visualY = 4.5}
        world:spawn({Player = {}, Position = {x = 6, y = 5}, Renderable = {}, PositionTween = tween})
        local opacity
        world:addSystem({
            name = "MapRenderer", draw = noop,
            getTreePositions = function()
                return {{x = 5, y = 5, drawX = 232, drawY = 120, w = 32, h = 48}}
            end,
            drawSingleTree = function(_, _, alpha)
                order[#order + 1], opacity = "tree", alpha
            end,
        })
        world:addSystem({
            name = "RenderSystem", getEntityPositions = RenderSystem.getEntityPositions,
            drawGroundItems = function() return 0, {} end,
            drawSingleEntity = function() order[#order + 1] = "actor" end,
            drawAimPreview = noop,
        })
        env.love.draw()
        assertEqual(table.concat(order, ","), "actor,tree")
        assert(opacity < 1, "a foreground canopy fades over a moving actor")
        order, tween.active = {}, false
        env.love.draw()
        assertEqual(table.concat(order, ","), "tree,actor")
        assertEqual(opacity, 1, "on the same row the actor draws over the tree")
    end)

    register("moving enemies use their logical fog tile while drawing at the interpolated position", function()
        local world = {query = function()
            return {{id = 23, components = {
                Actor = {}, Position = {x = 10, y = 6}, Renderable = {inkWidth = 13, inkHeight = 18},
                PositionTween = {active = true, visualX = 9.25, visualY = 6.75},
            }}}
        end}
        local list = RenderSystem.getEntityPositions({}, world)
        local drawn, visible = 0, false
        local fog = {isVisible = function(_, x, y)
            assertEqual(x, 10)
            assertEqual(y, 6)
            return visible
        end}
        local renderer = {_drawEntityGraphic = function(_, x, y, dx, dy, data)
            assertEqual(x, 9.25)
            assertEqual(y, 6.75)
            assertEqual(data.inkWidth, 13)
            drawn = drawn + 1
        end}
        RenderSystem.drawSingleEntity(renderer, list[1], 0, 0, fog)
        assertEqual(drawn, 0)
        visible = true
        RenderSystem.drawSingleEntity(renderer, list[1], 0, 0, fog)
        assertEqual(drawn, 1)
    end)

    register("Renderable offsets move only drawn coordinates for actors and tweens", function()
        local world = require("src.core.ecs").createWorld()
        local actor = world:spawn({
            Actor = {},
            Position = {x = 33, y = 6},
            Renderable = {renderOffsetX = -0.5, renderOffsetY = 0.25},
        })

        local list = RenderSystem.getEntityPositions({}, world)
        assertEqual(list[1].logicX, 33)
        assertEqual(list[1].logicY, 6)
        assertEqual(list[1].renderX, 32.5)
        assertEqual(list[1].renderY, 6.25)
        assertEqual(world:getComponent(actor, "Position").x, 33)
        assertEqual(world:getComponent(actor, "Position").y, 6)

        world:addComponent(actor, "PositionTween", {
            active = true, visualX = 32.75, visualY = 5.5,
        })
        list = RenderSystem.getEntityPositions({}, world)
        assertEqual(list[1].logicX, 33, "logical position remains the occupied anchor")
        assertEqual(list[1].logicY, 6)
        assertEqual(list[1].renderX, 32.25, "sprite offset follows the tweened visual position")
        assertEqual(list[1].renderY, 5.75)
    end)
end
