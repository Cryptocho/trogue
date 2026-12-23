-- The figures on doc/worldmap.drawio are geography, not travel edges. Positions
-- are the 2K centres of the engravings; the court precinct and the northern
-- camps have been opened up slightly to leave room for their names.
local Map = {}

-- Frame numbers in world_marks.png. The village and church use local art.
local court, cathedral, academy, guild = 0, 1, 2, 3
local town, outpost, dwarves, elves = 4, 5, 6, 7
local throne, tower, castle, storm = 8, 9, 10, 11
local woods, blood, dark, peaks = 12, 13, 14, 15

local function site(name, x, y, icon, size, caption, note, area)
    -- A zero size uses the terrain engraving itself, with just a title on top.
    local height = math.max(64, size)
    local width = size == 0 and 172 or 156
    return {name = name, cx = x, cy = y, icon = icon, size = size,
        caption = caption, note = note, area = area,
        x = x - width / 2, y = y - height / 2, w = width, h = height + 40}
end

Map.sites = {
    site('索尔比', 198, 700, 'map_village', 128, 'Thorsby  ·  初始村',
        '西境的村落已成废墟。幸存者在断墙之间支起帐篷，围着篝火过夜。', 'village'),
    site('三圣一教堂', 446, 504, 'map_church', 96, '西境  ·  林间教堂',
        '教堂在索尔比东北，红林前哨以北。图上只画了孤零零的一座尖塔。', 'church'),
    site('红林前哨', 512, 676, outpost, 108, 'Rothenforst  ·  西境',
        '从索尔比向东，旧路通往红林前哨。再往东便是王廷。'),
    site('人类城镇', 618, 450, town, 90, '西北  ·  教堂以东',
        '这座城镇坐落在三圣一教堂和北方山麓之间。'),

    site('王廷', 934, 672, court, 148, '中部  ·  王城',
        '曾经完整的王廷已分裂成几股势力。教廷、魔法学院与刺客公会都在城中。'),
    site('教廷', 774, 564, cathedral, 88, '王廷  ·  西北角',
        '教廷的双塔立在王城西北角，与东面的魔法学院遥遥相望。'),
    site('魔法学院', 1098, 524, academy, 94, '王廷  ·  东北角',
        '学院的尖顶高出王城东北角，北面是矮人的营地。'),
    site('刺客公会', 1092, 762, guild, 80, '王廷  ·  东南角',
        '图上在王城东南角画了一柄短剑，标记着刺客公会的位置。'),
    site('人类城镇', 1224, 896, town, 92, '东南  ·  风暴山以西',
        '这座城镇位于王廷东南，隔着山麓便是风暴山。'),

    site('北-矮人山脉', 1080, 96, peaks, 0, '北境  ·  群峰',
        '山脊横贯北境。三座矮人营地散落在它的南坡。'),
    site('矮人营地', 822, 258, dwarves, 76, '北麓  ·  西营',
        '北方三营中最靠西的一座，西南是人类的城镇。'),
    site('矮人营地', 984, 330, dwarves, 86, '北麓  ·  中营',
        '北方三营中规模最大的一座，比两侧的营地更靠近王廷。'),
    site('矮人营地', 1180, 236, dwarves, 76, '北麓  ·  东营',
        '北方三营中最靠近铁王座的一座，背后便是山脊。'),
    site('铁王座', 1362, 296, throne, 116, '东北  ·  两山之间',
        '铁王座坐落在两道山脉之间。向西可见北方三营，向南是东麓的营地。'),
    site('东-矮人山脉', 1692, 328, peaks, 0, '东境  ·  群峰',
        '群山从东北向南延伸，山脚下分布着四座矮人营地。'),
    site('矮人营地', 1486, 466, dwarves, 76, '东麓  ·  西北营',
        '东麓四营中最靠近铁王座的一座，正对着山脉的西端。'),
    site('矮人营地', 1648, 596, dwarves, 76, '东麓  ·  中营',
        '这座营地夹在另三营之间，向西遥望王廷。'),
    site('矮人营地', 1820, 514, dwarves, 76, '东麓  ·  东北营',
        '这座营地在东境群峰正南方，沿山脊向南还有一营。'),
    site('矮人营地', 1820, 724, dwarves, 76, '东麓  ·  南营',
        '东麓四营中最靠南的一座。再向南便是伯爵的城堡。'),

    site('风暴山', 1390, 988, storm, 0, '东南  ·  孤峰',
        '雷云压在峰顶。山的东北侧画着一座被黑龙缠绕的高塔。'),
    site('高塔-黑龙', 1536, 860, tower, 106, '东南  ·  风暴山北',
        '高塔立在风暴山的东北坡。图上，黑龙的双翼遮住了塔尖。'),
    site('伯爵的城堡', 1724, 1068, castle, 114, '东南  ·  风暴山以东',
        '城堡远在风暴山东南。越过山峰向西，才是人类的城镇。'),

    site('精灵营地', 740, 894, elves, 82, '南境  ·  北营',
        '三座精灵营地中最靠近王廷的一座，远离南方的林海。'),
    site('精灵营地', 470, 1064, elves, 82, '南境  ·  西营',
        '营地坐落在血森林西北，远在另两座精灵营地以西。'),
    site('精灵营地', 936, 1030, elves, 82, '南境  ·  东营',
        '营地背靠精灵森林的北缘，向北正对王廷。'),
    site('血森林', 594, 1204, blood, 96, '南境  ·  西林',
        '血色的树冠从西边伸入精灵森林，交界处两种树木混在一起。'),
    site('精灵森林', 892, 1192, woods, 108, '南境  ·  林海',
        '南境最大的森林，西接血森林，东南与黑暗森林相连。'),
    site('黑暗森林', 1174, 1240, dark, 104, '南境  ·  暗精灵',
        '精灵森林的东南尽头，树冠渐渐染上暗紫色。这里是暗精灵的领地。'),
}

-- Smaller locations (including plugins) are on the Thorsby detail sheet,
-- not new points on the continental map.
function Map.home(area)
    for i, point in ipairs(Map.sites) do
        if point.area and point.area == area then return i end
    end
    return 1
end

function Map.route(panel)
    local area = Map.sites[panel.worldSite].area
    if not area then return end
    for i, route in ipairs(panel.choices) do
        if route.destination == area and route.enabled ~= false then return i end
    end
end

local directions = {left = {-1, 0}, right = {1, 0}, up = {0, -1}, down = {0, 1}}
directions.a, directions.d = directions.left, directions.right
directions.w, directions.s = directions.up, directions.down

function Map.move(index, key)
    local dir = directions[key]
    if not dir then return index end
    local from, best, distance = Map.sites[index], index, math.huge
    for i, other in ipairs(Map.sites) do
        local dx, dy = other.cx - from.cx, other.cy - from.cy
        local forward = dx * dir[1] + dy * dir[2]
        if forward > 0 then
            -- Distance penalized by the angle away from the pressed direction.
            local score = (dx * dx + dy * dy) / forward
            if score < distance then best, distance = i, score end
        end
    end
    return best
end

return Map
