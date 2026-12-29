-- Every built-in item and status owns a real, distinct icon on the native
-- pixel grid: 32x32 art for the UI (drawn at 2x), 16x16 for the ground drop
-- and for the overhead status glyphs.
local ItemDef = require("src.data.definitions.item")
local BuffDef = require("src.data.definitions.buff")
local GameHUD = require("src.ui.game_hud")
local Names = require("src.ui.names")
local Trees = require("src.data.skill_trees")

local function assertTrue(value, message)
    if not value then error(message or "expected true", 2) end
end

local function readPngHeader(path)
    local handle = io.open(path, "rb")
    if not handle then return nil end
    local data = handle:read(33)
    handle:close()
    if not data or #data < 33 or data:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil end
    local function be32(offset)
        local a, b, c, d = data:byte(offset, offset + 3)
        return ((a * 256 + b) * 256 + c) * 256 + d
    end
    return {width = be32(17), height = be32(21), bitDepth = data:byte(25), colourType = data:byte(26)}
end

local function readFile(path)
    local handle = io.open(path, "rb")
    if not handle then return nil end
    local data = handle:read("*a")
    handle:close()
    return data
end

return function(register)
    register("weapon presentation is exposed by its owning content plugins", function()
        local plugins = {}
        for _, plugin in ipairs(require("src.core.content").get().plugins or {}) do
            plugins[plugin.id] = plugin
        end
        assertTrue(plugins.greatsword.presentation ~= nil, "greatsword owns presentation data")
        assertTrue(plugins.dagger.presentation ~= nil, "dagger owns presentation data")
        assertTrue(plugins.greatsword.presentation.buffs.gs_stance_buff.name == "大剑架势")
        assertTrue(plugins.dagger.presentation.buffs.dg_parry_buff.name == "挡反")
        assertTrue(Names.item("weapon_greatsword") == "双手大剑")
        assertTrue(Names.item("weapon_dagger") == "匕首")
        local scroll = assert(ItemDef.builtin.oak_seal_scroll)
        assertTrue(Names.item(scroll.id) == scroll.name,
            "plugin item names come from the active item catalog")
        assertTrue(Names.ITEM_DESC[scroll.id] == scroll.description,
            "plugin item descriptions come from the active item catalog")
        assertTrue(Names.actorLabel({prototypeId = "bandit_archer_a"}) == "弓箭土匪")
        assertTrue(Names.actor("mad_blue_wolf") == "狂怒蓝狼",
            "wolf localization should come from its actor prototype")
        assertTrue(Names.actorLabel({prototypeId = "mad_blue_wolf", displayName = "当前遭遇名"}) == "当前遭遇名",
            "an encounter Actor displayName overrides prototype fallback labels")
    end)

    register("content presentation maps reject duplicate identifiers with owner context", function()
        local presentation = require("src.ui.content_presentation")
        local plugins = {
            {id = "first", presentation = {buffs = {shared_status = {name = "甲"}}}},
            {id = "second", presentation = {buffs = {shared_status = {name = "乙"}}}},
        }
        local ok, err = pcall(presentation.collect, plugins, "buffs")
        assertTrue(not ok, "duplicate presentation identifiers must not overwrite silently")
        assertTrue(tostring(err):find("shared_status", 1, true)
            and tostring(err):find("first", 1, true)
            and tostring(err):find("second", 1, true),
            "duplicate error should identify the key and both plugin owners")
    end)

    register("every built-in item owns a distinct authored-size alpha icon", function()
        local seen = {}
        local count = 0
        for id, def in pairs(ItemDef.builtin) do
            count = count + 1
            local path = "src/" .. def.icon
            local header = readPngHeader(path)
            assertTrue(header ~= nil, id .. " icon is missing: " .. path)
            local expectedSize = id == "quest_solby_letter" and 16 or 32
            assertTrue(header.width == expectedSize and header.height == expectedSize,
                id .. " icon must be " .. expectedSize .. "x" .. expectedSize .. ", got "
                    .. header.width .. "x" .. header.height)
            assertTrue(header.colourType == 6, id .. " icon must be RGBA")
            local data = readFile(path)
            assertTrue(seen[data] == nil, id .. " icon duplicates another item icon")
            seen[data] = id
            assertTrue(Names.item(id) ~= "物品", id .. " needs a Chinese display name")
        end
        assertTrue(count >= 16, "expected at least 16 built-in items, got " .. count)
    end)

    register("every built-in item owns a 16x16 ground icon", function()
        for id, def in pairs(ItemDef.builtin) do
            local path = "src/" .. (def.dropSprite or "")
            local header = readPngHeader(path)
            assertTrue(header ~= nil, id .. " ground icon is missing: " .. path)
            assertTrue(header.width == 16 and header.height == 16,
                id .. " ground icon must be 16x16")
            assertTrue(header.colourType == 6, id .. " ground icon must be RGBA")
        end
    end)

    register("every canonical status owns a 32x32 icon and a 16x16 overhead glyph", function()
        local seen = {}
        local mapped = 0
        local statusIds = {}
        for buffId in pairs(BuffDef.builtin or {}) do statusIds[buffId] = true end
        for buffId in pairs(Names.BUFF_ICONS) do statusIds[buffId] = true end
        for buffId in pairs(statusIds) do
            local filename = GameHUD.BUFF_ICONS[buffId]
            assertTrue(filename ~= nil, buffId .. " has no icon mapping")
            mapped = mapped + 1
            local header = readPngHeader("src/assets/icons/" .. filename)
            assertTrue(header ~= nil, buffId .. " icon file is missing")
            assertTrue(header.width == 32 and header.height == 32, buffId .. " icon must be 32x32")
            local data = readFile("src/assets/icons/" .. filename)
            assertTrue(seen[data] == nil, buffId .. " icon duplicates another status icon")
            seen[data] = buffId
            local overhead = readPngHeader("src/assets/icons/overhead/" .. filename)
            assertTrue(overhead ~= nil, buffId .. " overhead glyph is missing")
            assertTrue(overhead.width == 16 and overhead.height == 16,
                buffId .. " overhead glyph must be 16x16")
            assertTrue(Names.buff(buffId) ~= "状态" and Names.BUFF_DESC[buffId],
                buffId .. " needs a Chinese display name and explanation")
        end
        assertTrue(mapped >= 11, "expected at least 11 canonical statuses, got " .. mapped)
    end)

    register("each tree skill and the basic attack own distinct 32x32 RGBA icons", function()
        local seen = {}
        local ids = {"basic_attack", "search"}
        for id in pairs(Trees.names) do ids[#ids + 1] = id end
        assertTrue(#ids == 24)
        for _, abilityId in ipairs(ids) do
            local filename = Names.SKILL_ICONS[abilityId]
            assertTrue(filename and Names.SKILL[abilityId], abilityId .. " needs a name and icon")
            local header = readPngHeader("src/assets/icons/" .. filename)
            assertTrue(header ~= nil, abilityId .. " skill icon is missing: " .. filename)
            assertTrue(header.width == 32 and header.height == 32,
                abilityId .. " skill icon must be 32x32")
            assertTrue(header.colourType == 6, abilityId .. " skill icon must be RGBA")
            local data = readFile("src/assets/icons/" .. filename)
            assertTrue(seen[data] == nil, abilityId .. " skill icon duplicates another")
            seen[data] = abilityId
        end
    end)

    register("the UI chrome assets exist at their native art sizes", function()
        local expected = {
            ["src/assets/ui/belt.png"] = {772, 56},
            ["src/assets/ui/binding.png"] = {442, 656},
            ["src/assets/ui/corners.png"] = {12, 12},
            ["src/assets/ui/pack.png"] = {80, 80},
            ["src/assets/ui/life.png"] = {144, 16},
            ["src/assets/ui/energy.png"] = {144, 16},
            ["src/assets/ui/fang.png"] = {692, 24},
            ["src/assets/ui/ruins.png"] = {1280, 592},
            ["src/assets/ui/embers.png"] = {1280, 720},
            ["src/assets/ui/journal.png"] = {960, 640},
            ["src/assets/ui/atlas.png"] = {720, 480},
            ["src/assets/ui/departure.png"] = {576, 384},
            ["src/assets/ui/wash.png"] = {320, 113},
            ["src/assets/ui/swipe.png"] = {320, 47},
            ["src/assets/ui/vermilion.png"] = {320, 32},
            ["src/assets/ui/cell.png"] = {36, 36},
            ["src/assets/ui/socket.png"] = {36, 36},
            ["src/assets/ui/tex_void.png"] = {128, 128},
            ["src/assets/ui/victory.png"] = {416, 116},
            ["src/assets/ui/gameover.png"] = {416, 116},
            ["src/assets/ui/insignia_satchel.png"] = {32, 32},
            ["src/assets/ui/insignia_helmet.png"] = {32, 32},
            ["src/assets/ui/insignia_wolf.png"] = {32, 32},
            ["src/assets/ui/lock.png"] = {16, 16},
            ["src/assets/ui/empty_armor.png"] = {24, 24},
            ["src/assets/ui/empty_helmet.png"] = {24, 24},
            ["src/assets/ui/empty_main_hand.png"] = {24, 24},
            ["src/assets/ui/empty_off_hand.png"] = {24, 24},
        }
        for path, size in pairs(expected) do
            local header = readPngHeader(path)
            assertTrue(header ~= nil, path .. " is missing")
            assertTrue(header.width == size[1] and header.height == size[2],
                path .. " must be " .. size[1] .. "x" .. size[2])
        end
    end)

    register("world sprites exist at the art size the renderer draws", function()
        local expected = {
            ["src/assets/sprites/player_greatsword.png"] = {32, 32},
            ["src/assets/sprites/goblin.png"] = {32, 32},
            ["src/assets/sprites/rat.png"] = {24, 24},
            ["src/assets/sprites/orc.png"] = {40, 40},
            ["src/assets/sprites/mad_blue_wolf.png"] = {64, 64},
            ["src/assets/sprites/drop_weapon.png"] = {24, 24},
            ["src/assets/sprites/drop_armor.png"] = {24, 24},
            ["src/assets/sprites/drop_potion.png"] = {24, 24},
            ["src/assets/sprites/drop_bandage.png"] = {24, 24},
            ["src/assets/sprites/passage.png"] = {32, 32},
        }
        for path, size in pairs(expected) do
            local header = readPngHeader(path)
            assertTrue(header ~= nil, path .. " is missing")
            assertTrue(header.width == size[1] and header.height == size[2],
                path .. " must be " .. size[1] .. "x" .. size[2])
        end
    end)

    register("every actor uses an integer screen enlargement and a tile-sized silhouette", function()
        local templates = require("src.data.prototypes.entities")
        local layout = require("src.ui.layout_2k")
        for _, id in ipairs({"player", "rat", "goblin", "orc", "mad_blue_wolf"}) do
            local r = templates[id].Renderable
            local source = readPngHeader("src/" .. r.sprite)
            local scale = r.drawWidth * layout.WORLD_SCALE / source.width
            assertTrue(scale == math.floor(scale) and scale >= 2, id .. ": non-integer screen scale")
            assertTrue(r.inkWidth * layout.WORLD_SCALE <= layout.TILE + 2, id .. ": encroaches on adjacent cell")
        end
    end)
end
