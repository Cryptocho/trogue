local ECS = require("src.core.ecs")
local EventBus = require("src.core.events")
local MovementSystem = require("src.systems.movement")
local RenderSystem = require("src.systems.render")
local StoryAreas = require("src.core.story_areas")
local Config = require("src.config")
local BanditPlugin = require("src.content.enemies.bandits.plugin")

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
            draw = function(_, first, second, third, fourth, fifth, sixth, seventh)
                if type(first) == "table" then
                    draws[#draws + 1] = {
                        x = second, y = third, scaleX = fifth, scaleY = sixth,
                        usesQuad = true,
                    }
                else
                    draws[#draws + 1] = {
                        x = first, y = second, scaleX = fourth, scaleY = fifth,
                        originX = sixth, originY = seventh,
                        usesQuad = false,
                    }
                end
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
            local function entityDraw(entityId)
                for _, entity in ipairs(renderer:getEntityPositions(world)) do
                    if entity.entityId == entityId then return entity end
                end
                error("entity render data missing: " .. tostring(entityId))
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
                local imageWidth, imageHeight = 32, 32
                local worldX = (entity.renderX - 1) * Config.TILE_SIZE + 3
                local worldY = (entity.renderY - 1) * Config.TILE_SIZE - 2
                local centerX = worldX + Config.TILE_SIZE / 2
                local bottomY = worldY + Config.TILE_SIZE
                assertEqual(draw.scaleX < 0, expectedFlip, "sprite scale should match facing")
                assertEqual(draw.x + (imageWidth / 2 - draw.originX) * draw.scaleX, centerX,
                    "horizontal mirroring must preserve the sprite center")
                assertEqual(draw.y + (imageHeight - draw.originY) * draw.scaleY, bottomY,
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
            local enemy = entityDraw(enemyId)
            assertEqual(enemy.flipX, false, "actors start in their native sprite pose")
            draws = {}
            renderer:drawSingleEntity(enemy, 3, -2)
            assertEqual(draws[1].scaleX < 0, false, "enemy starts in its native direction")
            world.eventBus:emit("MoveAttempt", {
                entity = enemyId, dx = 1, dy = 0, isPlayer = false,
            })
            enemy = entityDraw(enemyId)
            assertEqual(enemy.flipX, true, "enemy turns right after a successful move")
            draws = {}
            renderer:drawSingleEntity(enemy, 3, -2)
            assertEqual(draws[1].scaleX < 0, true, "enemy sprite flips to face right")
            assertEqual(draws[1].y + (32 - draws[1].originY) * draws[1].scaleY,
                (enemy.renderY - 1) * Config.TILE_SIZE - 2 + Config.TILE_SIZE,
                "flipping an enemy preserves its feet and vertical scale")

            world.eventBus:emit("AbilityUsed", {
                entity = enemyId, abilityId = "bandit_bow_shot", targetX = 8, targetY = 10,
            })
            assertEqual(entityDraw(enemyId).flipX, false,
                "a successful attack turns toward its target even without movement")
            world.eventBus:emit("EntityRelocated", {
                entity = enemyId, fromX = 10, fromY = 10, toX = 11, toY = 10,
            })
            assertEqual(entityDraw(enemyId).flipX, true,
                "horizontal knockback/relocation updates actor facing")
            world.eventBus:emit("MoveAttempt", {
                entity = enemyId, dx = 0, dy = 1, isPlayer = false,
            })
            assertEqual(entityDraw(enemyId).flipX, true,
                "vertical actor movement preserves its horizontal facing")

            local bladeRenderable = BanditPlugin.prototypes.bandit_blade_b.Renderable
            assertEqual(bladeRenderable.nativeFacingRight, true,
                "red-hood blade sprite is tagged with its observed native-right direction")
            local bladeId = world:spawn({
                Actor = {},
                Position = {x = 20, y = 15},
                Renderable = {
                    sprite = bladeRenderable.sprite,
                    drawWidth = bladeRenderable.drawWidth,
                    drawHeight = bladeRenderable.drawHeight,
                    nativeFacingRight = bladeRenderable.nativeFacingRight,
                },
            })
            world.eventBus:emit("MoveAttempt", {
                entity = bladeId, dx = -1, dy = 0, isPlayer = false,
            })
            local blade = entityDraw(bladeId)
            assertEqual(blade.faceRight, false, "red-hood actor now faces left")
            assertEqual(blade.flipX, true,
                "native-right red-hood sprite mirrors to face left")
            draws = {}
            renderer:drawSingleEntity(blade, 0, 0)
            assertEqual(draws[1].scaleX < 0, true,
                "native-right red-hood sprite uses the inverse mirror sign")
            world.eventBus:emit("AbilityUsed", {
                entity = bladeId, abilityId = "bandit_strike", targetX = 22, targetY = 15,
            })
            blade = entityDraw(bladeId)
            assertEqual(blade.faceRight, true, "red-hood actor turns toward a right target")
            assertEqual(blade.flipX, false,
                "native-right red-hood sprite stays unmirrored when facing right")

            local nativeRightBandits = 0
            for _, prototype in pairs(BanditPlugin.prototypes) do
                if prototype.Renderable.nativeFacingRight then
                    nativeRightBandits = nativeRightBandits + 1
                end
            end
            assertEqual(nativeRightBandits, 3,
                "only the audited blade-B and two archer sprites have native-right bases")
            for index, name in ipairs({"bandit_archer_a", "bandit_archer_b"}) do
                local archerRenderable = BanditPlugin.prototypes[name].Renderable
                assertEqual(archerRenderable.nativeFacingRight, true,
                    name .. " is tagged with its observed native-right direction")
                local archerId = world:spawn({
                    Actor = {},
                    Position = {x = 25 + index * 3, y = 15},
                    Renderable = {
                        sprite = archerRenderable.sprite,
                        drawWidth = archerRenderable.drawWidth,
                        drawHeight = archerRenderable.drawHeight,
                        nativeFacingRight = archerRenderable.nativeFacingRight,
                    },
                })
                world.eventBus:emit("MoveAttempt", {
                    entity = archerId, dx = -1, dy = 0, isPlayer = false,
                })
                local archer = entityDraw(archerId)
                assertEqual(archer.faceRight, false,
                    name .. " stores a leftward movement direction")
                assertEqual(archer.flipX, true,
                    name .. " mirrors its native-right pose to face left")
                draws = {}
                renderer:drawSingleEntity(archer, 0, 0)
                assertEqual(draws[1].scaleX < 0, true,
                    name .. " renders a negative scale for a left-facing pose")
                local position = world:getComponent(archerId, "Position")
                world.eventBus:emit("AbilityUsed", {
                    entity = archerId, abilityId = "bandit_bow_shot",
                    targetX = position.x + 2, targetY = position.y,
                })
                archer = entityDraw(archerId)
                assertEqual(archer.faceRight, true,
                    name .. " faces a rightward ranged target")
                assertEqual(archer.flipX, false,
                    name .. " uses its native-right pose for a rightward target")
            end

            local spearRenderable = BanditPlugin.prototypes.bandit_spear_a.Renderable
            assertEqual(spearRenderable.footPivotX, 13,
                "spear A sprite carries its measured off-center foot pivot")
            local spearId = world:spawn({
                Actor = {},
                Position = {x = 22, y = 15},
                Renderable = {
                    sprite = spearRenderable.sprite,
                    drawWidth = spearRenderable.drawWidth,
                    drawHeight = spearRenderable.drawHeight,
                    footPivotX = spearRenderable.footPivotX,
                },
            })
            local spearLeftEntity = entityDraw(spearId)
            draws = {}
            renderer:drawSingleEntity(spearLeftEntity, 3, -2)
            local spearLeft = draws[1]
            world.eventBus:emit("MoveAttempt", {
                entity = spearId, dx = 1, dy = 0, isPlayer = false,
            })
            local spearRightEntity = entityDraw(spearId)
            draws = {}
            renderer:drawSingleEntity(spearRightEntity, 3, -2)
            local spearRight = draws[1]
            assertEqual(spearLeft.scaleX < 0, false, "spear A starts in its native pose")
            assertEqual(spearRight.scaleX < 0, true, "spear A mirrors after a rightward move")
            local leftPivot = spearLeft.x + (13 - spearLeft.originX) * spearLeft.scaleX
            local rightPivot = spearRight.x + (13 - spearRight.originX) * spearRight.scaleX
            local leftTileCenter = (spearLeftEntity.renderX - 1) * Config.TILE_SIZE + 3
                + Config.TILE_SIZE / 2
            local rightTileCenter = (spearRightEntity.renderX - 1) * Config.TILE_SIZE + 3
                + Config.TILE_SIZE / 2
            assertEqual(leftPivot - leftTileCenter, rightPivot - rightTileCenter,
                "spear A keeps its measured foot pivot through mirroring")
            assertEqual(spearLeft.y + (32 - spearLeft.originY) * spearLeft.scaleY,
                spearRight.y + (32 - spearRight.originY) * spearRight.scaleY,
                "spear A preserves its vertical foot anchor while turning")

            local npcId = world:spawn({
                Npc = {id = "townsfolk"},
                Solid = {},
                Position = {x = 15, y = 10},
                Renderable = {sprite = "assets/thorsby/npcs/aumius.png",
                    drawWidth = 32, drawHeight = 32},
            })
            local playerPosition = world:getComponent(playerId, "Position")
            playerPosition = {x = playerPosition.x, y = playerPosition.y}
            assertEqual(entityDraw(npcId).flipX, false,
                "a distant static NPC stays in its native pose")
            world:setComponent(playerId, "Position", {x = 14, y = 10})
            local npc = entityDraw(npcId)
            assertEqual(npc.flipX, false,
                "a nearby NPC faces a player to its left")
            draws = {}
            renderer:drawSingleEntity(npc, 3, -2)
            assertEqual(draws[1].scaleX < 0, false,
                "NPC left-facing pose is rendered without mirroring")
            world:setComponent(playerId, "Position", {x = 16, y = 10})
            npc = entityDraw(npcId)
            assertEqual(npc.flipX, true,
                "a nearby NPC faces a player to its right")
            draws = {}
            renderer:drawSingleEntity(npc, 3, -2)
            assertEqual(draws[1].scaleX < 0, true,
                "NPC right-facing pose is horizontally mirrored")
            world:setComponent(playerId, "Position", {x = 15, y = 9})
            assertEqual(entityDraw(npcId).flipX, true,
                "vertical proximity preserves the NPC's last horizontal facing")
            world:setComponent(playerId, "Position", {x = 5, y = 5})
            assertEqual(entityDraw(npcId).flipX, true,
                "a distant NPC retains the direction chosen for the interaction")

            local propId = world:spawn({
                Position = {x = 16, y = 10},
                Renderable = {sprite = "assets/props/static.png"},
            })
            local renderedProp = false
            for _, entity in ipairs(renderer:getEntityPositions(world)) do
                if entity.entityId == propId then renderedProp = true end
            end
            assertEqual(renderedProp, false, "static props are not treated as directional actors")
            world:setComponent(playerId, "Position", playerPosition)

            local fallbackId = world:spawn({
                Actor = {},
                Position = {x = 18, y = 10},
                Renderable = {tileIndex = 2},
            })
            renderer.spriteCache["assets/ui/insignia_helmet.png"] = RenderSystem.MISSING_SPRITE
            world.eventBus:emit("MoveAttempt", {
                entity = fallbackId, dx = 1, dy = 0, isPlayer = false,
            })
            local fallback = entityDraw(fallbackId)
            draws = {}
            renderer:drawSingleEntity(fallback, 3, -2)
            assertEqual(draws[1].usesQuad, true, "actor without sprite uses its atlas tile")
            assertEqual(draws[1].scaleX < 0, true, "atlas fallback mirrors to face right")
            assertEqual(draws[1].x + Config.TILE_SIZE * draws[1].scaleX / 2,
                (fallback.renderX - 1) * Config.TILE_SIZE + 3 + Config.TILE_SIZE / 2,
                "atlas fallback keeps its horizontal tile center")
            assertEqual(draws[1].y + Config.TILE_SIZE * draws[1].scaleY,
                (fallback.renderY - 1) * Config.TILE_SIZE - 2 + Config.TILE_SIZE,
                "atlas fallback keeps its foot baseline")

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

    register("actor facing survives story-area snapshot and restore", function()
        local world = ECS.createWorld()
        local playerId = world:spawn({
            Player = {}, Position = {x = 1, y = 1},
        })
        local actorId = world:spawn({
            Actor = {prototypeId = "bandit"},
            Position = {x = 2, y = 1},
            Facing = {right = true},
            Renderable = {sprite = "assets/sprites/bandit_blade_a.png"},
        })
        local function copyTable(value)
            if type(value) ~= "table" then return value end
            local copy = {}
            for key, item in pairs(value) do copy[copyTable(key)] = copyTable(item) end
            return copy
        end
        local terrain = {mapData = {"..."}}
        local game = {
            world = world,
            story = false,
            currentMapType = "test_area",
            storyAreaStates = {},
            storyScene = {objects = {{
                id = "elder", art = "elder", x = 3, y = 2, facingRight = true,
            }}},
            getPlayerId = function() return playerId end,
            getSystem = function() return nil end,
            _getAreaTerrain = function() return terrain end,
        }
        StoryAreas.attach(game, copyTable, copyTable)
        local state = game:_captureArea({x = 1, y = 1})
        assertEqual(state.entities[1].Facing.right, true,
            "area capture includes actor facing")
        assertEqual(state.scene.objects[1].facingRight, true,
            "area capture includes scripted resident facing")
        game:_restoreAreaEntities(state)
        game.storyScene = copyTable(state.scene)
        local restored
        for _, result in ipairs(world:query({"Actor", "Facing"})) do
            restored = result.components.Facing
        end
        assertEqual(restored and restored.right, true,
            "restored actors retain their previous horizontal facing")
        assertEqual(game.storyScene.objects[1].facingRight, true,
            "restored story residents retain their previous horizontal facing")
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
        local soulImage = {
            getWidth = function() return 512 end,
            getHeight = function() return 32 end,
        }
        local wolfImage = {
            getWidth = function() return 720 end,
            getHeight = function() return 80 end,
        }
        local elderImage = {
            getWidth = function() return 288 end,
            getHeight = function() return 32 end,
        }
        local draws = {}
        local images = {
            get = function(name)
                if name == "guard" then return guardImage end
                if name == "bloom" then return bloomImage end
                if name == "soul" then return soulImage end
                if name == "howl" then return wolfImage end
                if name == "elder" then return elderImage end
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
        local function drawGuard(faceRight, frame)
            draws = {}
            game.storyClock = frame / 5 + 0.001
            assertEqual(art.drawActor(game, "guard", tileX, tileY, offsetX, offsetY,
                nil, nil, nil, faceRight), true)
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

        local scriptedPlayerPosition = {x = 8, y = 4}
        local soulGame = {
            storyClock = 0,
            playerId = 1,
            world = {getComponent = function() return scriptedPlayerPosition end},
        }
        local function drawSoul(faceRight, variant)
            draws = {}
            assertEqual(art.drawActor(soulGame, "soul", tileX, tileY, offsetX, offsetY,
                nil, nil, variant or 2, faceRight), true)
            for _, draw in ipairs(draws) do
                if draw.name == "soul" then return draw end
            end
            error("scripted soul sprite was not drawn")
        end
        for variant = 1, 3 do
            local soulLeft = drawSoul(false, variant)
            local soulRight = drawSoul(true, variant)
            assertEqual(soulLeft.scaleX < 0, true,
                "native-right soul variant mirrors to face left")
            assertEqual(soulRight.scaleX > 0, true,
                "native-right soul variant stays unmirrored to face right")
        end
        local soulFacingPlayerRight = drawSoul(nil)
        assertEqual(soulFacingPlayerRight.scaleX > 0, true,
            "unturned soul faces its player on the right from its native pose")
        scriptedPlayerPosition.x = 6
        local soulFacingPlayerLeft = drawSoul(nil)
        assertEqual(soulFacingPlayerLeft.scaleX < 0, true,
            "unturned soul mirrors to face a player on its left")
        scriptedPlayerPosition.x = 8
        local soulLeft = drawSoul(false)
        local soulRight = drawSoul(true)
        assertEqual(soulLeft.scaleY, soulRight.scaleY,
            "scripted soul flips horizontally without changing vertical scale")
        assertEqual(soulLeft.originY, soulRight.originY,
            "scripted soul keeps the foot pivot while turning")

        local function drawWolf(faceRight, targetX)
            draws = {}
            soulGame.storyAction = targetX and {
                targetX = targetX, targetY = tileY,
            } or nil
            assertEqual(art.drawActor(soulGame, "wolf", tileX, tileY, offsetX, offsetY,
                nil, nil, nil, faceRight), true)
            for _, draw in ipairs(draws) do
                if draw.name == "howl" then return draw end
            end
            error("scripted wolf sprite was not drawn")
        end
        assertEqual(drawWolf(true).scaleX < 0, true,
            "scripted wolf honors its stored right-facing state")
        assertEqual(drawWolf(false, tileX + 1).scaleX < 0, true,
            "scripted wolf faces a rightward combat target")
        assertEqual(drawWolf(true, tileX - 1).scaleX < 0, false,
            "scripted wolf faces a leftward combat target")

        local residentGame = {
            storyClock = 0,
            playerId = 1,
            story = {area = "village", phase = "camp"},
            world = soulGame.world,
        }
        local elder = {id = "elder", art = "elder", x = 10, y = 10}
        local function drawElder(playerX, playerY)
            scriptedPlayerPosition.x, scriptedPlayerPosition.y = playerX, playerY
            draws = {}
            art.drawObject(residentGame, elder, offsetX, offsetY)
            for _, draw in ipairs(draws) do
                if draw.name == "elder" then return draw end
            end
            error("story resident was not drawn")
        end
        assertEqual(drawElder(9, 10).scaleX < 0, false,
            "story residents face an adjacent player on their left")
        assertEqual(drawElder(11, 10).scaleX < 0, true,
            "story residents face an adjacent player on their right")
        assertEqual(drawElder(10, 9).scaleX < 0, true,
            "story resident keeps facing when the player moves vertically")
    end)
end
