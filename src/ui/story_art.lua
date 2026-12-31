local Images = require('src.ui.story_images')
local IntroCutscene = require('src.story.intro_cutscene')
local Viewport = require('src.ui.viewport')
local TILE = require('src.config').TILE_SIZE
local Content = require('src.core.content')
local RothenforstInteriors = require('src.story.rothenforst_interiors')
local ForestEcology = require('src.utils.forest_ecology')
local SCALE = Viewport.WORLD_SCALE
local Art = {}
local floor, sin, pi = math.floor, math.sin, math.pi
-- The nine 32px guard cels have boots centered at this source-pixel x.
local GUARD_FOOT_PIVOT_X = 13.5
-- Every soul palette variant shares a pose looking to the source image's right.
local SOUL_NATIVE_RIGHT = true

local function feet(tx, ty, ox, oy)
    return (tx - 0.5) * TILE + ox, ty * TILE + oy
end

local function fraction(action)
    return math.min(1, action.elapsed / action.duration)
end

local function intro(game)
    local cue = game.storyIntro
    if cue and cue.phase == 'dispatch' then return fraction(cue) end
end

-- A source pixel occupies an integer number of *screen* pixels even though
-- these functions run under the world transform. Anchor all poses at the feet.
local function stamp(name, x, y, size, frame, alpha, flip, light, pivotX)
    local image = Images.get(name)
    local w = frame and image:getHeight() or image:getWidth()
    local s = size / SCALE
    light = light or 1
    love.graphics.setColor(light, light, light, alpha or 1)
    Images.draw(name, x, y, flip and -s or s, s, frame, nil,
        pivotX or w / 2, image:getHeight())
end

local function effect(name, x, y, width, height, alpha, angle)
    local w, h = Images.get(name):getDimensions()
    love.graphics.setColor(1, 1, 1, alpha)
    Images.draw(name, x, y, width / w, height / h, nil, angle, w / 2, h / 2)
end

-- Both the contact mask and the light bloom come from the fire's blurred
-- luminance. The larger lights belong under the feet, not over the actors.
local function shade(x, y, w, h, alpha)
    love.graphics.setColor(0.01, 0.02, 0.04, alpha)
    Images.draw('bloom', x - w / 2, y - h / 2, w / 116, h / 116)
end

local function light(x, y, w, h, alpha)
    local g = love.graphics
    g.setBlendMode('add')
    g.setColor(1, 0.45, 0.15, alpha)
    Images.draw('bloom', x - w / 2, y - h / 2, w / 116, h / 116)
    g.setBlendMode('alpha')
end

local function flicker(t)
    return 0.94 + 0.05 * sin(7 * t) + 0.04 * sin(14 * t + 1.5) + 0.03 * sin(22 * t)
end

local function groundDetail(name, tx, ty, ox, oy, size, angle, alpha)
    local x, y = feet(tx, ty, ox, oy)
    local w, h = Images.get(name):getDimensions()
    effect(name, x, y, w * size / SCALE, h * size / SCALE, alpha, angle)
end

-- Mask the drawn plate and its ground details together. Batch contiguous runs
-- of equal fog rather than stretching a tile sprite or drawing one per cell.
local function maskFog(plate, ox, oy, fog)
    if not fog then return end
    local g = love.graphics
    local w, h = plate:getDimensions()
    for row = 1, h / TILE do
        local start, alpha = 1, fog:getFogAlpha(1, row)
        for col = 2, w / TILE + 1 do
            local nextAlpha = col <= w / TILE and fog:getFogAlpha(col, row) or -1
            if alpha ~= nextAlpha then
                if alpha > 0 then
                    g.setColor(0.04, 0.05, 0.07, alpha)
                    g.rectangle('fill', ox + (start - 1) * TILE, oy + (row - 1) * TILE,
                        (col - start) * TILE, TILE)
                end
                start, alpha = col, nextAlpha
            end
        end
    end
end

function Art.hasCustomGround(area)
    return type(area) == 'table'
        and (type(area.drawGround) == 'function' or type(area.ground) == 'table')
end

local function roadDetails(ox, oy)
    -- The narrowing end, not a quest marker, points east into the woods.
    local x, y = feet(20, 12, ox, oy)
    effect('ruts', x - 76, y - 7, 118, 38, 0.54, -0.16)
    effect('blood', x + 8, y - 7, 62, 10, 0.95, 0.09)
    effect('blood', x + 67, y - 2, 52, 8, 0.8, -0.09)
    effect('blood', x + 105, y - 5, 29, 5, 0.7, 0.12)
    effect('blood', x - 22, y - 39, 49, 10, 0.96, 0.52)
end

local function villageDetails(game, ox, oy)
    local story = game.story
    -- Keep the fallen figures on the road during the opening dialogue,
    -- even though the combat actors have already left the world.
    if story.phase == 'intro' and game.storyIntro and game.storyIntro.phase == 'ready' then
        for _, kill in ipairs(IntroCutscene.kills) do
            local x, y = feet(kill.down.x, kill.down.y, ox, oy)
            Art.drawSoul(x, y, kill.id, 15, kill.to.x > IntroCutscene.OMIUS.x)
        end
    end
    if story.phase ~= 'intro' then
        local x, y = feet(19, 12, ox, oy)
        local glow = flicker(game.storyClock)
        groundDetail('hearthstones', 19, 11.7, ox, oy, 3, 0.06, 0.7)
        groundDetail('cloth', 14.4, 11.75, ox, oy, 4, 0.15, 0.8)
        groundDetail('campcloth', 29.6, 16.5, ox, oy, 3, -0.17, 1)
        groundDetail('cloth', 15, 17.9, ox, oy, 3, -0.15, 0.7)
        groundDetail('campcloth', 22.8, 18.4, ox, oy, 3, 0.13, 0.92)
        light(x, y - 6, 248, 190, 0.43 * glow)
        light(x, y - 10, 108, 88, 0.38 * glow)
    end
end

local function drawHiddenGround(game, ox, oy)
    for _, obj in ipairs(game.storyScene and game.storyScene.objects or {}) do
        local image = obj.visual and obj.visual.hiddenGround
        if obj.hidden == true and obj.opening ~= true and obj.opened ~= true
            and type(image) == 'string' and obj.x and obj.y then
            local x, y = feet(obj.x, obj.y, ox, oy)
            stamp(image, x, y, SCALE)
        end
    end
end

function Art.drawGround(game, ox, oy, fog)
    local g, story = love.graphics, game.story
    local area = Content.get().areas[story.area]
    g.setColor(1, 1, 1, 1)
    local interior = RothenforstInteriors.areas[story.area]
    if interior then
        g.draw(Images.get(interior.image), ox, oy)
        g.setColor(1, 1, 1, 1)
        return
    end
    if area and type(area.drawGround) == 'function' then
        area.drawGround(game, ox, oy, fog)
    elseif area and type(area.ground) == 'table' then
        local ground = area.ground
        local plate = Images.get(ground.image)
        g.draw(plate, ox, oy)
        for _, detail in ipairs(ground.details or {}) do
            groundDetail(detail.image, detail.x, detail.y, ox, oy,
                detail.size or 3, detail.angle or 0, detail.alpha or 1)
        end
        drawHiddenGround(game, ox, oy)
        maskFog(plate, ox, oy, fog)
    elseif story.area == 'convoy' then
        local plate = Images.get('road')
        g.draw(plate, ox, oy)
        roadDetails(ox, oy)
        maskFog(plate, ox, oy, fog)
    elseif story.area == 'village' then
        g.draw(Images.get('ash'), ox, oy)
        villageDetails(game, ox, oy)
    end
    g.setColor(1, 1, 1, 1)
end

-- The old plates and the river cross many cells. Clip horizontal runs in
-- world space so the tween, the camera zoom and the fog agree to the pixel.
-- Ground is darkened later by MapRenderer; the foreground rail is not.
local function clipExplored(fog, ox, oy, x1, x2, y1, y2, level)
    local g = love.graphics
    g.stencil(function()
        for y = y1, y2 do
            local first
            for x = x1, x2 + 1 do
                local mist = x <= x2 and fog:getFogAlpha(x, y) or 1
                if mist < 1 and (not level or mist == level) then
                    first = first or x
                elseif first then
                    g.rectangle('fill', ox + (first - 1) * TILE, oy + (y - 1) * TILE,
                        (x - first) * TILE, TILE)
                    first = nil
                end
            end
        end
    end, 'replace', 1)
    g.setStencilTest('equal', 1)
end

-- Shift the shared Wang corners to cell centres. The waterline then crosses
-- between blocked and dry cells, and the stencil still clips at true fog edges.
local lakeQuads = {}
local function drawLake(lake, ox, oy, x1, x2, y1, y2)
    local image = Images.get('wild_lake')
    for y = y1, y2 + 1 do
        local row = lake[y]
        if row then
            for x = x1, x2 + 1 do
                local key = row[x]
                if key then
                    lakeQuads[key] = lakeQuads[key] or love.graphics.newQuad(
                        key % 16 * TILE, floor(key / 16) * TILE, TILE, TILE, image:getDimensions())
                    love.graphics.draw(image, lakeQuads[key],
                        ox + (x - 1.5) * TILE, oy + (y - 1.5) * TILE)
                end
            end
        end
    end
end

local BANK, BRIDGE_TOP = 264, 28
function Art.drawOverworldGround(game, ox, oy, fog, x1, x2, y1, y2, lake)
    local village = x1 <= 40 and y1 <= 24
    local convoy = x1 <= 230 and x2 >= 191 and y1 <= 42 and y2 >= 19
    local river = x1 <= BANK + 13 and x2 >= BANK
    local water = lake and x1 <= lake.right and x2 + 1 >= lake.left
        and y1 <= lake.bottom and y2 + 1 >= lake.top
    if not (village or convoy or river or water) then return end
    local g = love.graphics
    if fog then clipExplored(fog, ox, oy, x1, x2, y1, y2) end
    g.setColor(1, 1, 1, 1)
    if water then drawLake(lake, ox, oy, x1, x2, y1, y2) end
    if village then
        g.draw(Images.get('overworld/ash'), ox, oy)
        if game then villageDetails(game, ox, oy) end
    elseif convoy then
        local x, y = ox + 190 * TILE, oy + 18 * TILE
        g.draw(Images.get('overworld/road'), x, y)
        roadDetails(x, y)
    elseif river then
        local x = ox + (BANK - 1) * TILE
        g.draw(Images.get('old_bridge/river'), x, oy)
        g.draw(Images.get('old_bridge/bridge'), x, oy + (BRIDGE_TOP - 1) * TILE)
    end
    if fog then g.setStencilTest() end
    g.setColor(1, 1, 1, 1)
end

local function bridgeRail(ox, oy, fog)
    local x, y = ox + (BANK - 1) * TILE, oy + (BRIDGE_TOP - 1) * TILE
    if x > Viewport.WIDTH / SCALE or x + 14 * TILE < 0
        or y > Viewport.HEIGHT / SCALE or y + 7 * TILE < 0 then return end
    local g = love.graphics
    for level = 0, (fog and 0.5 or 0), 0.5 do
        if fog then clipExplored(fog, ox, oy, BANK, BANK + 13, BRIDGE_TOP, BRIDGE_TOP + 6, level) end
        g.setColor(1 - level, 1 - level, 1 - level, 1)
        g.draw(Images.get('old_bridge/rail'), x, y)
        if fog then g.setStencilTest() end
    end
    g.setColor(1, 1, 1, 1)
end

local scale = {
    hall = 5, home = 5, ruin = 5, ruin3 = 4, frame = 4, rubble = 4,
    courtyard = 4, hearth = 4,
    tent1 = 5, tent2 = 5, tent3 = 5, tent4 = 5, torch = 3,
    stump = 3, stump2 = 4, oak = 4, table = 4, pine = 5, spruce = 5, birch = 5,
    supplies = 3, bedding = 3, forge = 3, cart = 3, wheel = 3, logs = 3,
    pot = 2, cinders = 3, trough = 3, cellar = 3, well = 3,
    btent_big = 5, btent_a = 5, btent_b = 5, bshelter = 4, bspikes = 4,
    bpalisade = 4, bracket = 4, bloot = 4, bbanner = 4, bpot = 4,
    wild_reeds = 3, wild_rock = 4,
}
local faded = {oak = true, stump = true, stump2 = true, ruin3 = true, ruin = true,
    courtyard = true, hearth = true,
    home = true, rubble = true, trough = true, cinders = true}
local body = {soldier1 = true, soldier2 = true, soldier3 = true, driver = true}
local residents = {omi = true, elder = true, smith = true, seated = true, hammer = true,
    lord = true, town_guard = true, francis = true,
    refugee1 = true, refugee2 = true, refugee3 = true, refugee4 = true, refugee5 = true}
local staticResidents = {shop_blacksmith = true, shop_tailor = true,
    shop_weapons = true, shop_market = true,
    ['church/amanda'] = true, ['church/isobel'] = true}
for art in pairs(staticResidents) do residents[art] = true end
local facesRight = {refugee1 = true, refugee2 = true, refugee3 = true, refugee4 = true}
local buildings = {blacksmith = true, tailor = true, weapons = true, tavern = true,
    guild = true, market = true, chapel = true, lord_hall = true, gate_tower = true, wall = true}
-- Ambient wildlife sprites are horizontal strips of square animation cels.
-- Source pixels stay on an integer 2x grid so they read crisply beside the
-- authored 2K world props.
local wildlife = {
    wild_hare = {scale = 2, fps = 5, shadow = {28, 8}},
    wild_squirrel = {scale = 2, fps = 5, shadow = {26, 8}},
    wild_fox = {scale = 2, fps = 5, shadow = {30, 8}},
    wild_wolf = {scale = 2, fps = 4, shadow = {42, 11}},
    wild_stag = {scale = 2, fps = 4, shadow = {44, 11}},
    wild_stag_ancient = {scale = 2, fps = 3, shadow = {46, 11}},
}

-- Only the cloth or wall covering a substantial part of another sprite
-- warrants fading. The ends of the guy ropes and the overhanging floor are
-- not a roof. In particular one dropped item mustn't erase two tents.
-- A gate or roof can span seven cells. Clear only the ink around a protected
-- sprite, not the entire facade when a shoulder touches its transparent corner.
-- Work in the image's local world pixels so camera tween and zoom cancel out.
local cutoutShader
local function cutouts(holes, w, h)
    cutoutShader = cutoutShader or love.graphics.newShader([[
        extern vec2 size;
        extern int count;
        extern vec4 holes[8];
        vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
            vec4 pixel = Texel(tex, uv) * color;
            float opacity = 1.0;
            for (int i = 0; i < 8; ++i) {
                if (i >= count) break;
                vec4 hole = holes[i];
                float d = distance(uv * size, hole.xy) - hole.z;
                opacity = min(opacity, mix(hole.w, 1.0, smoothstep(0.0, 10.0, d)));
            }
            pixel.a *= opacity;
            return pixel;
        }
    ]])
    cutoutShader:send('size', {w, h})
    cutoutShader:send('count', #holes)
    cutoutShader:send('holes', unpack(holes))
    love.graphics.setShader(cutoutShader)
end

local function clearForeground(protected, obj, x, y, w, h, flip, localFade)
    local left, right, top, bottom = x - w / 2, x + w / 2, y - h, y
    local holes
    if obj.art == 'hall' then
        bottom = y - 12
    elseif obj.art:match('^tent') then
        left, right = left + w * 0.14, right - w * 0.14
    end
    for _, box in ipairs(protected or {}) do
        if not box.row or box.row < obj.y then
            local overlapX = math.min(box.x + box.w, right) - math.max(box.x, left)
            local overlapY = math.min(box.y + box.h, bottom) - math.max(box.y, top)
            if localFade and overlapX > -8 and overlapY > -8 then
                holes = holes or {}
                -- If a crowd fills the entire roof, clear it as a whole.
                if #holes == 8 then return 0.23 end
                local dx = box.x + box.w / 2 - x
                holes[#holes + 1] = {w / 2 + (flip and -dx or dx), box.y + box.h / 2 - top,
                    math.max(box.w, box.h) * 0.55, box.row and 0.14 or 0.4}
            elseif overlapX > 0 and overlapY > 0
                    and overlapX * overlapY > box.w * box.h * 0.30 then
                return box.row and 0.23 or 0.45
            end
        end
    end
    return 1, holes
end

local function campfire(x, y, t)
    shade(x, y - 3, 62, 38, 0.85)
    local f = flicker(t)
    local rise = (t * 0.65) % 1
    effect('smoke', x + 4 * sin(t * 2), y - 38 - 13 * rise, 13, 37, 0.18 * sin(pi * rise))
    stamp('fire', x, y + 3, 4, floor(t * 12) % 9)
    light(x, y - 12, 70, 84, 0.4 * f)
    rise = (t * 0.91) % 1
    effect('dust', x + 3 * sin(t * 3), y - 22 - 18 * rise, 15, 17, 0.65 * sin(pi * rise))
end

local function residentFacing(game, obj)
    local player = game.playerId and game.world:getComponent(game.playerId, 'Position')
    if player then
        local dx, dy = player.x - obj.x, player.y - obj.y
        if dx ~= 0 and math.max(math.abs(dx), math.abs(dy)) <= 1 then
            obj.facingRight = dx > 0
        end
    end
    if obj.facingRight == nil then obj.facingRight = facesRight[obj.art] or false end
    return obj.facingRight
end

local function resident(game, art, x, y, t, faceRight)
    if art:match('^refugee') then
        y = y - (sin(t * 2 + art:byte(-1)) > 0.8 and 0.6 or 0)
        shade(x, y - 2, 35, 14, 0.92)
        stamp(art, x, y, 3, nil, 1, faceRight ~= (facesRight[art] or false))
        return
    elseif staticResidents[art] then
        local size = 3
        if art == 'church/amanda' then size = 2.55
        elseif art == 'church/isobel' then size = 2.7 end
        shade(x, y - 1, art:match('^church/') and 39 or 35,
            art:match('^church/') and 11 or 10, 0.92)
        stamp(art, x, y, size, nil, 1, faceRight)
        return
    elseif art == 'lord' or art == 'francis' then
        local name = art == 'lord' and 'rothenforst/lord' or 'old_bridge/francis'
        if art == 'francis' then y = y - 7 end -- leaning against the northern pier
        shade(x, y - 1, 35, 10, 0.92)
        stamp(name, x, y, 3, nil, 1, faceRight)
        return
    end
    local frame, size = 0, 3
    if game.story.area == 'village' and game.story.phase == 'camp' then
        if art == 'elder' then x, y = x + 1, y + 2 end
        if art == 'omi' then y = y - 1 end
        if art == 'smith' then x, y = x - 1, y + 1 end
    end
    if art == 'hammer' then
        -- Frame 7: the head of the hammer meets the workpiece. The sound
        -- and this cycle share an absolute clock, including across a pause.
        frame = floor((t % 1.25) * 13 / 1.25 + 7) % 13
    else
        local cycle = floor(t * 6 + #art * 5) % 32
        local reach = art == 'elder' and 3 or 7
        if cycle < reach * 2 then frame = math.min(cycle, reach * 2 - cycle) end
    end
    shade(x, y - 1, 35, 10, 0.92)
    stamp(art, x, y, size, frame, nil, faceRight)
    if art == 'hammer' then
        stamp('craft', x, y + 6, 3)
        if frame == 7 or frame == 8 then effect('dust', x, y - 6, 13, 7, 0.95) end
    end
end

local function wildlifeProp(art, obj, x, y, t, mist)
    local spec = wildlife[art]
    local image = Images.get(art)
    local cell = image:getHeight()
    local frames = math.max(1, floor(image:getWidth() / cell + 0.5))
    local phase = ((obj.x * 17 + obj.y * 29) % 97) / 97
    local frame = frames > 1 and floor(t * spec.fps + phase) % frames or 0
    local brightness = 1 - mist
    shade(x, y - 1, spec.shadow[1], spec.shadow[2], 0.8 * brightness)
    stamp(art, x, y, spec.scale, frame, 1, obj.facingRight == false, brightness)
end

local function prop(art, obj, x, y, t, protected, mist, overworld, drawName, drawFrame)
    local building = buildings[art]
    local visual = obj.visual
    local name = drawName or (building and 'rothenforst/' .. art or art)
    local size = visual and visual.scale or building and SCALE or scale[art] or 3
    local brightness = faded[art] and 0.9 or 1
    local flip = obj.id == 'gable' or obj.id == 'shell' or obj.id == 'scraps'
    if art == 'hall' then y = y + 26
    elseif art == 'home' then x, y = x + 4, y + 48
    elseif art == 'cart' then y = y + 2
    elseif art == 'oak' or art == 'pine' or art == 'stump' then
        flip = (obj.x + obj.y) % 2 == 0
        if obj.x % 3 == 0 then size = size - 1 end
    end
    local frame = drawFrame
    local w, h = Images.get(name):getDimensions()
    if drawFrame ~= nil then
        w = h
    elseif art == 'wild_reeds' or art == 'wild_rock' then
        -- These strips hold variations, not animation. Each cel ends at its roots.
        frame = ForestEcology.stableIndex(obj.x, obj.y, w / h, 3187 + obj.x * obj.y) - 1
        w, brightness = h, 0.84
    end
    w, h = w * size / SCALE, h * size / SCALE
    local alpha, holes = clearForeground(protected, obj, x, y, w, h, flip,
        overworld and (w >= 48 or h >= 48))
    if visual and visual.shadow == false then
        -- The authored object intentionally has no contact shadow.
    elseif visual and visual.shadow then
        local shadow = visual.shadow
        shade(x, y + (shadow.offsetY or 0), shadow.width or 2 * w,
            shadow.height or 0.95 * h, alpha * (shadow.alpha or 0.9) * (1 - mist))
    elseif building then
        if art ~= 'wall' then shade(x, y - 7, w * 1.85, 60, alpha * 0.96) end
    elseif art ~= 'home' and art ~= 'hall' then
        shade(x, y - 0.16 * h, 2 * w, 0.95 * h, alpha * 0.9)
    end
    if holes then cutouts(holes, w, h) end
    local opacity = alpha * (visual and visual.fogOpacity and 1 - mist or 1)
    local lightLevel = visual and visual.fogOpacity and brightness or brightness * (1 - mist)
    stamp(name, x, y, size, frame, opacity, flip, lightLevel)
    if holes then love.graphics.setShader() end
    if art == 'hall' then
        local f = flicker(t)
        light(x - 50, y - 40, 96, 86, 0.34 * f * alpha)
        light(x + 50, y - 40, 96, 86, 0.32 * f * alpha)
    elseif art == 'bpot' then
        -- The camp's cooking fire: warm flicker, rising smoke and embers.
        local f = flicker(t) * alpha * (1 - mist)
        light(x, y - 15, 94, 82, 0.34 * f)
        light(x, y - 21, 48, 44, 0.26 * f)
        local ember = (t * 0.72 + obj.x * 0.13) % 1
        effect('dust', x + 3 * sin(t * 2.7), y - 22 - 15 * ember, 13, 16,
            0.55 * sin(pi * ember) * f)
        local smoke = (t * 0.5 + obj.x * 0.17) % 1
        effect('smoke', x + 4 * sin(t * 1.9), y - 41 - 22 * smoke, 13, 36,
            0.15 * sin(pi * smoke) * f)
    elseif art == 'torch' then
        light(x + 4, y - 14, 77, 78, 0.44 * flicker(t) * alpha)
    elseif art == 'ruin' then
        local rise = (t * 0.21 + obj.x * 0.1) % 1
        local dx = (flip and 1 or -1) * w * 0.37
        effect('smoke', x + dx + 7 * rise, y - h - 16 - 20 * rise,
            23, 48, 0.18 * alpha * math.sin(pi * rise))
    end
end

function Art.drawObject(game, obj, ox, oy, fog, protected)
    local art, story = obj.art, game.story
    local timber = story.timber
    if art == 'bridge_rail' then return bridgeRail(ox, oy, fog) end
    if obj.visual and obj.visual.baked then return end
    if art == 'omi' and intro(game) then return end
    if art == 'logs' and (timber.timberTaken or timber.timberHandedIn) then return end
    local drawX, drawY = obj.visualX or obj.x, obj.visualY or obj.y
    local x, y = feet(drawX, drawY, ox, oy)
    local overworld = game.currentMapType == 'overworld'
    if overworld and (x < -128 or x > Viewport.WIDTH / SCALE + 128
        or y < -64 or y > Viewport.HEIGHT / SCALE + 192) then return end
    local mist = (overworld or story.area ~= 'village') and fog and fog:getFogAlpha(obj.x, obj.y) or 0
    if mist >= 1 or (mist > 0 and residents[art]) then return end
    local t = game.storyClock
    if art == 'town_guard' then
        Art.drawActor(game, 'guard', drawX, drawY, ox, oy, nil, nil, nil, residentFacing(game, obj))
    elseif residents[art] then
        if art == 'omi' and story.area == 'church' then
            light(x, y - 10, 74, 58, 0.28 * flicker(t))
        end
        resident(game, art, x, y, t, residentFacing(game, obj))
    elseif art == 'fire' then
        campfire(x, y, t)
    elseif art == 'table' or art == 'note' then
        stamp('table', x, y, 4)
        light(x - 5, y - 19, 46, 53, 0.28 * flicker(t))
        if art == 'note' then
            stamp('letter', x + 3, y - 5, 2)
            effect('sparkle', x + 3, y - 9, 13, 16, 0.5 + 0.4 * sin(t * 4))
        end
    elseif body[art] then
        shade(x, y - 6, 52, 21, 0.8)
        stamp(art, x, y + 2, 3, nil, 1, false, 1 - mist)
    elseif obj.visual and obj.visual.openAnimation then
        local animation = obj.visual.openAnimation
        local frame
        if obj.opened then
            frame = math.max(0, (animation.frames or 1) - 1)
        else
            local action = game.storyAction
            if action and action.doorId == obj.id then
                local duration = math.max(0.001, action.duration or 1)
                local progress = math.max(0, math.min(1, (action.elapsed or 0) / duration))
                frame = floor(progress * math.max(0, (animation.frames or 1) - 1) + 0.5)
            end
        end
        if frame ~= nil then
            prop(art, obj, x, y, t, protected, mist, overworld, animation.image, frame)
        else
            prop(art, obj, x, y, t, protected, mist, overworld)
        end
    elseif wildlife[art] then
        wildlifeProp(art, obj, x, y, t, mist)
    else
        prop(art, obj, x, y, t, protected, mist, overworld)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

-- Each villager has two planted poses, six dragging steps and eight
-- knockdown cels. The contact shadow spreads as the torso hits the ground.
function Art.drawSoul(x, y, variant, frame, flip)
    local fallen = math.max(0, frame - 10) / 5
    shade(x, y - 1 - 3 * fallen, 30 + 16 * fallen, 10 + 8 * fallen, 0.92)
    stamp('soul', x, y, 3, (variant - 1) * 16 + frame, 1, flip, 1 - 0.16 * fallen)
end

local function wolf(game, x, y, ox, oy, action, p, faceRight)
    local cue = game.storyAction
    local sx, sy = 0, 0
    if cue and cue.targetX and cue.targetY then
        local tx, ty = feet(cue.targetX, cue.targetY, ox, oy)
        sx, sy = tx - x, ty - y
    end
    local name = action or 'howl'
    local side = math.abs(sx) > 2
    if side then faceRight = sx > 0 end
    local frame = 0
    shade(x, y - 2, 50, 12, 1)
    if action == 'howl' then
        -- Keep the ripples behind the pose so the open jaw stays readable.
        for i = 0, 1 do
            local reach = (p - 0.22 - 0.21 * i) / 0.57
            if reach > 0 and reach < 1 then
                local w = 22 + reach * 154
                effect('howl_wave', x, y - 6, w, w * 0.82, sin(pi * reach) * 0.68)
            end
        end
        frame = math.min(8, floor(p * 9))
    elseif action == 'pounce' then
        if side then name = 'lunge' end
        local arc = math.min(1, p / 0.70)
        frame = floor(arc * 6 + 0.5)
        if p > 0.7 then frame = 6 + floor((p - 0.7) * 8) end
        y = y - 10 * sin(pi * arc)
    elseif action == 'claw' then
        if side then name = 'reach' end
        frame = math.min(8, floor(p * 9))
        local lunge = math.max(0, 1 - math.abs(p - 0.55) * 3)
        x, y = x + sx * 0.25 * lunge, y + sy * 0.25 * lunge
    end
    -- The original 64px sprite has an 8px transparent safety border in
    -- every 80px motion cel. The resting position must not jump on attack.
    stamp(name, x, y + 16 / SCALE, 2, frame, 1, faceRight == true)
end

function Art.drawActor(game, id, tx, ty, ox, oy, action, progress, soulVariant, faceRight)
    local x, y = feet(tx, ty, ox, oy)
    if id == 'guard' then
        shade(x, y - 1, 35, 10, 0.92)
        stamp('guard', x, y, 3, floor(game.storyClock * 5) % 9,
            nil, faceRight == true, nil, GUARD_FOOT_PIVOT_X)
    elseif id == 'soul' then
        if intro(game) then return true end
        local player = game.playerId and game.world:getComponent(game.playerId, 'Position')
        local variant = soulVariant or 1
        local moving = tx % 1 ~= 0 or ty % 1 ~= 0
        local frame = moving and 2 + floor(game.storyClock * 30) % 6
            or floor(game.storyClock * 1.6 + variant * 0.7) % 2
        if faceRight == nil then
            if player then
                faceRight = player.x > tx
            else
                faceRight = SOUL_NATIVE_RIGHT
            end
        end
        Art.drawSoul(x, y, variant, frame, faceRight ~= SOUL_NATIVE_RIGHT)
    elseif id == 'wolf' then
        wolf(game, x, y, ox, oy, action, progress or 0, faceRight)
    else
        return false
    end
    love.graphics.setColor(1, 1, 1, 1)
    return true
end

-- Last world pass: put the landing cell and contact flashes above
-- foliage, but beneath combat labels. This never controls attack resolution.
function Art.drawImpact(game, ox, oy)
    local g, cue = love.graphics, game.storyAction
    if cue and cue.landingX and cue.landingY then
        local x, y = feet(cue.landingX, cue.landingY, ox, oy)
        local p = fraction(cue)
        if cue.action ~= 'howl' then
            if cue.action == 'pounce' then
                g.push('all')
                g.setColor(1, 0.52, 0.24, 0.8)
                g.setLineWidth(0.6)
                g.rectangle('line', x - TILE / 2, y - TILE, TILE, TILE)
                g.pop()
                if p > 0.7 then
                    local w = 20 + (p - 0.7) * 88
                    effect('howl_wave', x, y, w, w * 0.6, (1 - p) * 3)
                end
            end
            local contact = p - (cue.impactAt or 0.55)
            if cue.targetX and cue.targetY and contact >= -0.13 and contact < 0.28 then
                local tx, ty = feet(cue.targetX, cue.targetY, ox, oy)
                local arc = math.atan2(ty - y, tx - x) - pi / 2
                local alpha = math.min(0.9, (contact + 0.13) * 10, (0.28 - contact) * 5)
                local approach = math.min(1, 1 + contact * 5)
                effect('slash', x + (tx - x) * approach, y - 9 + (ty - y) * approach,
                    15, 18, alpha, arc)
            end
        end
    end
    g.setColor(1, 1, 1, 1)
end

return Art
