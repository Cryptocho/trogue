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
end
