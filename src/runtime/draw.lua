-- World and overlay rendering for the composed game runtime.
local RuntimeDraw = {}
local Viewport = require("src.ui.viewport")
local Config = require("src.config")
local RothenforstInteriors = require("src.story.rothenforst_interiors")
local Skin = require("src.ui.skin")
local Coordinates = require("src.core.coordinates")
local Content = require("src.core.content")
local RenderSystem = require("src.systems.render")
local InventoryUI = require("src.systems.inventory_ui")
local RuntimeInput = require("src.runtime.input")

function RuntimeDraw.draw(game, love)
    local StoryObjectView = require("src.ui.story_object_view")
    local StoryArt = require("src.ui.story_art")
    local StoryCutscene = require("src.ui.story_cutscene")
    local IntroCutscene = require("src.story.intro_cutscene")
    if game.world then
        local graphics = love.graphics
        local drawableWidth, drawableHeight = graphics.getDimensions()
        local presentation = Viewport.presentation(drawableWidth, drawableHeight)
        -- Clear the complete drawable (including letterbox bars), then scope
        -- every authored pixel to the fitted native canvas.
        graphics.push("all")
        graphics.origin()
        graphics.setScissor()
        graphics.clear(0.025, 0.035, 0.06, 1)
        graphics.setScissor(presentation.scissorX, presentation.scissorY,
            presentation.scissorWidth, presentation.scissorHeight)
        graphics.translate(presentation.x, presentation.y)
        graphics.scale(presentation.scale)

        -- Get camera position from player
        local cameraX, cameraY = nil, nil
        local mapRenderer = game:getSystem("MapRenderer")
        local players = game.world:query({"Player", "Position"})
        if #players > 0 then
            local pos = players[1].components.Position
            local tween = players[1].components.PositionTween
            cameraX, cameraY = Viewport.cameraPosition(pos, tween)
            if game.currentMapType == "thorsby" and mapRenderer then
                -- Thorsby is fully revealed, so clamp the 32x18 frame inside
                -- the authored map instead of showing the void past its edge.
                local halfWidth = (Viewport.WIDTH / Viewport.worldScale()) / (2 * Config.TILE_SIZE)
                local halfHeight = (Viewport.HEIGHT / Viewport.worldScale()) / (2 * Config.TILE_SIZE)
                cameraX = math.max(halfWidth + 0.5,
                    math.min(mapRenderer.width - halfWidth + 0.5, cameraX))
                cameraY = math.max(halfHeight + 0.5,
                    math.min(mapRenderer.height - halfHeight + 0.5, cameraY))
            elseif RothenforstInteriors.isInterior(game.currentMapType) and mapRenderer then
                -- Shop rooms are small dioramas; keep the whole painted room
                -- framed above the console instead of scrolling past its void.
                cameraX = (mapRenderer.width + 1) / 2
                cameraY = (mapRenderer.height + 1) / 2 + 0.75
            elseif game.currentMapType == "church" then
                -- Lift the camera toward the north wall in the sanctuary so
                -- the Three Saints murals stay framed from the altar rail.
                local t = math.max(0, math.min(1, (18 - cameraY) / 10))
                t = t * t * (3 - 2 * t)
                cameraY = math.max(3.25, cameraY - 5.5 * t)
            end
        else
            -- Player dead or not found, keep last rendered position.
            cameraX = game.lastCameraX or (mapRenderer and math.max(1, mapRenderer.width / 2) or 0)
            cameraY = game.lastCameraY or (game.storyScene and game.storyScene.spawn
                and game.storyScene.spawn.y) or (mapRenderer and mapRenderer.height / 2 or 0)
        end
        if game.story and game.storyIntro and game.storyIntro.phase == "dispatch"
            and IntroCutscene then
            local cutsceneX, cutsceneY = IntroCutscene.camera(game)
            if cutsceneX then cameraX, cameraY = cutsceneX, cutsceneY end
        end

        -- Unexplored tiles leave the native backdrop untouched.
        local screenWidth, screenHeight = Viewport.WIDTH, Viewport.HEIGHT
        Skin.drawTexture("texVoid", 0, 0, screenWidth, screenHeight, 1)
        local worldScale = Viewport.worldScale()
        if game.story and game.storyIntro and IntroCutscene then
            worldScale = worldScale * IntroCutscene.zoomScale(game)
        end
        local offsetX, offsetY = Coordinates.cameraOffsets(
            cameraX, cameraY, screenWidth, screenHeight, worldScale
        )
        local rawMouseX, rawMouseY = love.mouse.getPosition()
        local mouseX, mouseY =
            Viewport.mouseToLogical(rawMouseX, rawMouseY, love.graphics)
        local pointerBlocked = not RuntimeInput.isGameplayAllowed(game)
            or RuntimeInput.storyOverlayBlocksWorld(game) or game.inventoryVisible
            or (game.characterModal and game.characterModal:isOpen())
            or not mouseX or RuntimeInput.isWorldPointerBlocked(mouseX, mouseY)

        love.graphics.push()
        love.graphics.scale(worldScale)
        -- Draw map tiles
        local fogOfWar = game:getSystem("FogOfWar")
        local function visible(tileX, tileY)
            return not fogOfWar or fogOfWar:isVisible(tileX, tileY)
        end
        local areaDefinition = Content.get().areas[game.currentMapType]
        -- A plugin scene without authored ground keeps the standard tile and
        -- scenery renderer; only the village, convoy, and custom-ground areas
        -- replace that pass with StoryArt.
        local customGround = areaDefinition and StoryArt and StoryArt.hasCustomGround
            and StoryArt.hasCustomGround(areaDefinition)
        local sceneArea = game.story and (game.currentMapType == "village"
            or game.currentMapType == "convoy"
            or RothenforstInteriors.isInterior(game.currentMapType)
            or customGround)
        local safeVillage = game.story and game.currentMapType == "village"
        local function storyVisible(tileX, tileY)
            if safeVillage then return true end
            return visible(tileX, tileY)
        end
        if sceneArea and StoryArt and StoryArt.drawGround then
            StoryArt.drawGround(game, offsetX, offsetY, safeVillage and nil or fogOfWar)
        elseif mapRenderer then
            mapRenderer:draw(cameraX, cameraY, offsetX, offsetY, fogOfWar, game)
        end

        -- Draw trees and entities sorted by y coordinate
        local renderSystem = game:getSystem("RenderSystem")
        if mapRenderer and renderSystem then
            -- Floor hazards and loot are below all feet, including moving ones.
            local _, protected = renderSystem:drawGroundItems(
                game.world, offsetX, offsetY, safeVillage and nil or fogOfWar)
            local trees = sceneArea and {} or
                mapRenderer:getTreePositions(cameraX, cameraY, offsetX, offsetY, fogOfWar)
            local entities = renderSystem:getEntityPositions(game.world)
            local storyObjects = game.story and game.storyScene
                and game.storyScene.objects or {}

            local mx = mouseX and mouseX / worldScale or -1
            local my = mouseY and mouseY / worldScale or -1

            -- Only visible sprites can fade foreground foliage. Loot draws
            -- under every tree; actors draw over trees on their own row.
            local function protect(tx, ty, width, height, actorRow)
                local x, y = RenderSystem.getSpriteDrawPosition(tx, ty, width, height)
                protected[#protected + 1] = {
                    x = x + offsetX, y = y + offsetY, row = actorRow,
                    w = width or Config.TILE_SIZE, h = height or Config.TILE_SIZE,
                }
            end
            local function protectPassage(passage)
                if passage and storyVisible(passage.x, passage.y) then protect(passage.x, passage.y) end
            end
            protectPassage(mapRenderer.entrancePos)
            protectPassage(mapRenderer.villageEntrancePos)
            protectPassage(mapRenderer.exitPos)
            for _, item in ipairs(game.world:query({"Position", "InventoryItem"})) do
                local pos = item.components.Position
                if storyVisible(pos.x, pos.y) then protect(pos.x, pos.y) end
            end
            for _, object in ipairs(storyObjects) do
                if not object.hidden and object.interactive and object.x and object.y
                    and storyVisible(object.x, object.y) then
                    protect(object.x, object.y, object.drawWidth, object.drawHeight, object.y)
                end
            end

            -- Group by y: trees, authored objects, and ECS actors share one
            -- depth sort so the world art remains readable around its props.
            local treesByY = {}
            local entsByY = {}
            local objectsByY = {}
            local allY = {}

            for _, tree in ipairs(trees) do
                local y = tree.y
                if not treesByY[y] then treesByY[y] = {}; allY[y] = true end
                table.insert(treesByY[y], tree)
            end
            for _, object in ipairs(storyObjects) do
                if not object.hidden then
                    local y = object.sortY or object.y
                    if y then
                        if not objectsByY[y] then objectsByY[y] = {}; allY[y] = true end
                        table.insert(objectsByY[y], object)
                    end
                end
            end
            for _, entity in ipairs(entities) do
                -- Fog follows the logical cell. Depth and canopy clearance
                -- follow the displayed feet, including the wolf's flight.
                local animation = game.storyAction
                if animation and animation.entity == entity.entityId then
                    entity.action = animation.action
                    entity.progress = math.max(0, math.min(1, animation.elapsed / animation.duration))
                    if entity.action == "pounce" and animation.startX and animation.startY
                        and animation.landingX and animation.landingY then
                        local flight = math.min(1, entity.progress / (animation.impactAt or 0.70))
                        entity.renderX = animation.startX + (animation.landingX - animation.startX) * flight
                        entity.renderY = animation.startY + (animation.landingY - animation.startY) * flight
                    end
                end
                local y = entity.renderY
                if entity.isPlayer or storyVisible(entity.logicX, entity.logicY) then
                    protect(entity.renderX, entity.renderY, entity.inkWidth or entity.drawWidth,
                        entity.inkHeight or entity.drawHeight, y)
                end
                if not entsByY[y] then entsByY[y] = {}; allY[y] = true end
                table.insert(entsByY[y], entity)
            end

            -- Sort y values ascending
            local yList = {}
            for y in pairs(allY) do table.insert(yList, y) end
            table.sort(yList)

            local function drawStoryActor(entity)
                -- Neutral story units are drawn by StoryArt from scene objects.
                -- Their ECS entry only carries combat/stats for AI and labels.
                if game.world:hasComponent(entity.entityId, "StoryObject") then return end
                local actorId, soulVariant
                if entity.isPlayer and game.story and game.story.survivor == "guard" then
                    actorId = "guard"
                else
                    local actor = game.world:getComponent(entity.entityId, "Actor")
                    if actor and actor.prototypeId == "soul" then
                        actorId, soulVariant = "soul", actor.soulVariant
                    elseif actor and actor.storyArt then actorId = actor.storyArt end
                end
                if not actorId or not StoryArt or not StoryArt.drawActor then
                    renderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
                    return
                end
                local drawn = StoryArt.drawActor(
                    game, actorId, entity.renderX, entity.renderY, offsetX, offsetY,
                    entity.action, entity.progress, soulVariant,
                    entity.faceRight)
                if drawn ~= true then
                    renderSystem:drawSingleEntity(entity, offsetX, offsetY, fogOfWar)
                end
            end

            -- Draw by y level: vegetation/props precede actors on their row.
            for _, y in ipairs(yList) do
                -- Draw trees at this y
                local treeGroup = treesByY[y]
                if treeGroup then
                    for _, tree in ipairs(treeGroup) do
                        -- Skip trees in unexplored areas
                        local treeFogAlpha = fogOfWar and fogOfWar:getFogAlpha(tree.x, tree.y) or 0
                        if treeFogAlpha < 1.0 then
                            local visibilityAlpha = 1 - treeFogAlpha
                            local alpha = visibilityAlpha
                            local right, bottom = tree.drawX + tree.w, tree.drawY + tree.h
                            local anchorTop = bottom - (tree.anchorH or 6)
                            local keepAnchor = true
                            if not tree.churchFixture then
                                for _, box in ipairs(protected) do
                                    if (not box.row or box.row < y)
                                        and box.x < right and box.x + box.w > tree.drawX
                                        and box.y < bottom and box.y + box.h > tree.drawY then
                                        if box.y + box.h > anchorTop then
                                            keepAnchor = false
                                        end
                                        -- Retain the canopy silhouette above a
                                        -- small trap; clear it further for faces.
                                        if box.row and tree.drawY < box.y + box.h / 2
                                            and tree.drawX < box.x + box.w * 0.75
                                            and right > box.x + box.w * 0.25 then
                                            alpha = math.min(alpha, 0.16)
                                            if not keepAnchor then break end
                                        else
                                            alpha = math.min(alpha, box.trap and 0.42 or 0.3)
                                        end
                                    end
                                end
                                if not pointerBlocked
                                    and mx >= tree.drawX and mx < right
                                    and my >= tree.drawY and my < bottom then
                                    alpha = math.min(alpha, 0.3)
                                end
                            end

                            mapRenderer:drawSingleTree(tree, alpha, keepAnchor, visibilityAlpha)
                        end
                    end
                end

                local objectGroup = objectsByY[y]
                if objectGroup and StoryArt and StoryArt.drawObject then
                    for _, object in ipairs(objectGroup) do
                        StoryArt.drawObject(
                            game, object, offsetX, offsetY,
                            safeVillage and nil or fogOfWar, protected)
                    end
                end

                -- Draw entities at this y
                local entGroup = entsByY[y]
                if entGroup then
                    for _, entity in ipairs(entGroup) do
                        if entity.isPlayer or storyVisible(entity.logicX, entity.logicY) then
                            drawStoryActor(entity)
                        end
                    end
                end
            end
            if game.story and game.storyIntro and game.storyIntro.phase == "dispatch"
                and StoryCutscene and StoryCutscene.drawWorld then
                StoryCutscene.drawWorld(game, offsetX, offsetY)
            end
            if game.story and StoryArt and StoryArt.drawImpact then
                StoryArt.drawImpact(game, offsetX, offsetY)
            end
        end

        if renderSystem and not pointerBlocked then
            renderSystem:drawAimPreview(
                offsetX, offsetY, cameraX, cameraY, worldScale, screenWidth, screenHeight,
                mouseX, mouseY
            )
        end

        -- Pop transform and record the exact presented world transform for input.
        love.graphics.pop()
        game.lastCameraX = cameraX
        game.lastCameraY = cameraY
        game.lastWorldScale = worldScale
        game.lastWorldWidth = screenWidth
        game.lastWorldHeight = screenHeight
        if game.inputSystem and game.inputSystem.setRenderedCamera then
            game.inputSystem:setRenderedCamera(
                cameraX, cameraY, worldScale, screenWidth, screenHeight, offsetX, offsetY
            )
        end

        game.hoveredTile = nil
        game.hoveredEntity = nil
        if game.inputSystem and not pointerBlocked then
            local hoveredTile, hoveredEntityId =
                game.inputSystem:getHoveredTarget(mouseX, mouseY, fogOfWar)
            game.hoveredTile = hoveredTile
            if hoveredEntityId ~= nil then game.hoveredEntity = {id = hoveredEntityId} end
        end

        local function project(worldX, worldY)
            return Coordinates.projectWorldPoint(
                worldX, worldY, offsetX, offsetY, worldScale
            )
        end
        if RuntimeInput.isGameplayAllowed(game) then game.combatFeedback:drawScreen(project, visible) end

        -- Ground-movement feedback sits above the world but below every panel.
        if game.story and StoryObjectView and StoryObjectView.drawDoorwayHighlight then
            StoryObjectView.drawDoorwayHighlight(game, mouseX, mouseY, pointerBlocked)
        end
        if game.story and StoryObjectView and StoryObjectView.drawMoveHints then
            StoryObjectView.drawMoveHints(game, mouseX, mouseY, pointerBlocked)
        end

        -- Draw UI
        game:drawUI()

        -- Inventory UI
        if game.inventoryVisible and not (game.devOverlay and game.devOverlay:isOpen()) then
            InventoryUI:draw(game.world)
            InventoryUI:handleMouseMoved(mouseX, mouseY)
        end

        if game.devOverlay and game.devOverlay:isOpen() then
            game.devOverlay:draw()
        end

        graphics.pop()
    end

    if game.smokeMode and game.runtimeSmoke then
        require("src.runtime_smoke").afterDraw(game)
    end
end

return RuntimeDraw
