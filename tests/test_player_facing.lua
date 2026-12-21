local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local MovementSystem = require("src.systems.movement")
local RenderSystem = require("src.systems.render")
local Config = require("src.config")

local function assertEqual(actual, expected, message)
    if actual ~= expected then
        error((message or "values differ") .. ": expected " .. tostring(expected)
            .. ", got " .. tostring(actual), 2)
    end
end

local function copySystem(template)
    return setmetatable({}, {__index = template})
end

local function withLove(fakeLove, run)
    local originalLove = rawget(_G, "love")
    rawset(_G, "love", fakeLove)
    local ok, err = pcall(run)
    rawset(_G, "love", originalLove)
    if not ok then error(err, 2) end
end

return function(register)
    register("player facing follows successful horizontal movement and keeps the foot anchor", function()
        local draws = {}
        local image = {
            getDimensions = function() return 32, 32 end,
            setFilter = function() end,
        }
        local fakeLove = {graphics = {
            newImage = function() return image end,
            newQuad = function() return {} end,
            setColor = function() end,
            ellipse = function() end,
            draw = function(_, x, y, _, scaleX, scaleY)
                draws[#draws + 1] = {
                    x = x, y = y, scaleX = scaleX, scaleY = scaleY,
                }
            end,
        }}

        withLove(fakeLove, function()
            local world = ECS.createWorld()
            world.eventBus = EventBus.createEventBus()
            local renderer = copySystem(RenderSystem)
            local movement = copySystem(MovementSystem)
            world:addSystem(renderer)
            world:addSystem(movement)
            local playerId = world:spawn({
                Player = {},
                Position = {x = 5, y = 5},
                Renderable = {
                    sprite = "assets/sprites/player_greatsword.png",
                    drawWidth = 32,
                    drawHeight = 32,
                },
            })

            local function playerDraw()
                for _, entity in ipairs(renderer:getEntityPositions(world)) do
                    if entity.entityId == playerId then return entity end
                end
                error("player render data missing")
            end
            local function move(dx, dy)
                world.eventBus:emit("MoveAttempt", {
                    entity = playerId, dx = dx, dy = dy, isPlayer = true,
                })
            end
            local function assertFacing(expected, message)
                assertEqual(playerDraw().flipX, expected, message)
            end
            local function assertSwordAnchor(expectedFlip)
                draws = {}
                local entity = playerDraw()
                renderer:drawSingleEntity(entity, 3, -2)
                assertEqual(#draws, 1, "player sprite should draw once")
                local draw = draws[1]
                local width, height = entity.drawWidth, entity.drawHeight
                local worldX = (entity.renderX - 1) * Config.TILE_SIZE + 3
                local worldY = (entity.renderY - 1) * Config.TILE_SIZE - 2
                local centerX = worldX + Config.TILE_SIZE / 2
                local bottomY = worldY + Config.TILE_SIZE
                assertEqual(draw.scaleX < 0, expectedFlip, "sprite scale should match facing")
                assertEqual(draw.x + width * draw.scaleX / 2, centerX,
                    "horizontal mirroring must preserve the sprite center")
                assertEqual(draw.y + height * draw.scaleY, bottomY,
                    "horizontal mirroring must preserve the foot baseline")
            end

            assertFacing(false, "the sword sprite's native direction is left")
            move(-1, 0)
            assertFacing(false, "a successful left move keeps the native direction")
            assertSwordAnchor(false)

            local enemyId = world:spawn({
                Actor = {},
                Position = {x = 10, y = 10},
                Renderable = {
                    sprite = "assets/sprites/test_actor.png",
                    drawWidth = 32,
                    drawHeight = 32,
                },
            })
            local enemyFound = false
            for _, entity in ipairs(renderer:getEntityPositions(world)) do
                if entity.entityId == enemyId then
                    enemyFound = true
                    draws = {}
                    renderer:drawSingleEntity(entity, 0, 0)
                    assertEqual(draws[1].scaleX < 0, false,
                        "player facing must not mirror other entities")
                end
            end
            assertEqual(enemyFound, true, "enemy render data should remain available")

            move(0, 1)
            assertFacing(false, "vertical movement keeps the horizontal facing")
            -- No movement event is the idle case; it must not change facing.
            assertFacing(false, "idle keeps the horizontal facing")

            move(1, 0)
            assertFacing(true, "a successful right move mirrors the native-left sprite")
            assertSwordAnchor(true)
            local blockerId = world:spawn({Solid = {}, Position = {x = 4, y = 6}})
            move(-1, 0)
            assertFacing(true, "a blocked move opposite the current facing keeps it")
            world:removeComponent(blockerId, "Solid")

            move(-1, 0)
            assertFacing(false, "a successful left move restores native direction")
            assertSwordAnchor(false)

            move(-1, -1)
            assertFacing(false, "a successful diagonal-left move keeps native direction")
            move(1, 1)
            assertFacing(true, "a successful diagonal-right move mirrors the sprite")
        end)
    end)

    register("guard story art mirrors around the same bottom-center foot anchor", function()
        local guardImage = {
            getWidth = function() return 288 end,
            getHeight = function() return 32 end,
        }
        local bloomImage = {
            getWidth = function() return 116 end,
            getHeight = function() return 116 end,
        }
        local draws = {}
        local images = {
            get = function(name)
                if name == "guard" then return guardImage end
                if name == "bloom" then return bloomImage end
                error("unexpected story image: " .. tostring(name))
            end,
            draw = function(name, x, y, scaleX, scaleY, frame, angle, originX, originY)
                draws[#draws + 1] = {
                    name = name, x = x, y = y, scaleX = scaleX, scaleY = scaleY,
                    frame = frame, angle = angle, originX = originX, originY = originY,
                }
            end,
        }
        local fakeLove = {graphics = {
            setColor = function() end,
        }}
        local env = setmetatable({
            love = fakeLove,
            require = function(name)
                if name == "src.ui.story_images" then return images end
                return require(name)
            end,
        }, {__index = _G})
        local art = assert(loadfile("src/ui/story_art.lua", "t", env))()
        local game = {storyClock = 0}
        local tileX, tileY, offsetX, offsetY = 7, 4, 12, -9
        local function drawGuard(flip, frame)
            draws = {}
            game.storyClock = frame / 5 + 0.001
            assertEqual(art.drawActor(game, "guard", tileX, tileY, offsetX, offsetY,
                nil, nil, nil, flip), true)
            for _, draw in ipairs(draws) do
                if draw.name == "guard" then
                    assertEqual(draw.frame, frame)
                    return draw
                end
            end
            error("guard sprite was not drawn")
        end

        local footX = (tileX - 0.5) * Config.TILE_SIZE + offsetX
        local footY = tileY * Config.TILE_SIZE + offsetY
        for frame = 0, 8 do
            local left = drawGuard(false, frame)
            local right = drawGuard(true, frame)
            assertEqual(left.x, footX)
            assertEqual(right.x, footX)
            assertEqual(left.y, footY)
            assertEqual(right.y, footY)
            assertEqual(left.scaleX > 0, true, "guard native direction is left")
            assertEqual(right.scaleX < 0, true,
                "right-facing guard uses negative horizontal scale")
            assertEqual(left.scaleY, right.scaleY, "vertical scale is unchanged")
            assertEqual(left.originX, right.originX, "horizontal pivot is unchanged")
            assertEqual(left.originY, right.originY, "foot pivot is unchanged")
            assertEqual(left.originX, 13.5, "guard boot centers set the horizontal pivot")
            assertEqual(left.originY, guardImage:getHeight())
            for _, draw in ipairs({left, right}) do
                assertEqual(draw.x + (13.5 - draw.originX) * draw.scaleX, footX,
                    "guard boots should stay centered on the tile in either direction")
            end
        end
    end)
end
