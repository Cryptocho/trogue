-- Centres from doc/worldmap.drawio on the 1280×720 terrain, displayed at 2×.
-- The roads are scenery; only story choices determine reachability.
local Map = {}

local function site(name, x, y, caption, note, area, width, height)
    local cx = math.floor(90 + x * 1.1 + 0.5) * 2
    local cy = math.floor(36 + y * 0.75 + 0.5) * 2
    -- Include the current-location banner beside the village or church.
    local w, h = width or (area and 128 or 88), height or 84
    return {name = name, cx = cx, cy = cy, caption = caption, note = note, area = area,
        x = cx - w / 2, y = cy - h / 2, w = w, h = h}
end

Map.sites = {
    site('索尔比', 35, 415, 'Thorsby  ·  初始村',
        '西境的村落已成废墟。幸存者在断墙之间支起帐篷，围着篝火过夜。', 'village'),
    site('三圣一教堂', 195, 290, '西境  ·  林间教堂',
        '教堂在索尔比东北，红林前哨以北。林地深处只有教堂的尖塔露出树梢。', 'church'),
    site('东侧林地', 145, 340, '西境  ·  教堂南侧林地',
        '东侧林地里的小路通往三圣一教堂；从索尔比出发，需要先沿旧路向东。', 'forest', 52, 48),
    site('村外林地', 90, 420, '索尔比  ·  东侧林缘',
        '离开索尔比后，旧路先穿过村外的林地。', 'village_woods', 52, 48),
    site('林间旧路', 120, 415, '西境  ·  林间道路',
        '旧路从索尔比向东延伸，通往翻倒的木料车。', 'wooded_road', 52, 48),
    site('木料旧路', 150, 410, '西境  ·  车队遇袭处',
        '翻倒的木料车和护送士兵的遗体留在这段旧路旁。', 'convoy', 52, 48),
    site('老石桥', 180, 405, '西境  ·  林河之间',
        '老石桥横跨索尔比与红林前哨之间的河流。', 'old_bridge', 52, 48),
    site('红林前哨', 210, 400, 'Rothenforst  ·  西境',
        '从索尔比向东，旧路经过老石桥，通往红林前哨。再往东便是王廷。',
        'rothenforst', 52, 48),
    site('人类城镇', 300, 265, '西北  ·  教堂以东',
        '这座城镇坐落在三圣一教堂和北方山麓之间。'),

    site('王廷', 450, 410, '中部  ·  王城',
        '曾经完整的王廷已分裂成几股势力。教廷、魔法学院与刺客公会都在城中。'),
    site('教廷', 407.5, 372.5, '王廷  ·  西北角',
        '教廷的双塔立在王城西北角，与东面的魔法学院遥遥相望。'),
    site('魔法学院', 515, 340, '王廷  ·  东北角',
        '学院的尖顶高出王城东北角，北面是矮人的营地。'),
    site('刺客公会', 479, 470, '王廷  ·  东南角',
        '刺客公会藏在王城东南角，离通往南境的道路不远。'),
    site('人类城镇', 615, 545, '东南  ·  风暴山以西',
        '这座城镇位于王廷东南，隔着山麓便是风暴山。'),

    site('北-矮人山脉', 540, 30, '北境  ·  群峰',
        '山脊横贯北境。三座矮人营地散落在它的南坡。', nil, 264, 90),
    site('矮人营地', 414, 105, '北麓  ·  西营',
        '北方三营中最靠西的一座，西南是人类的城镇。'),
    site('矮人营地', 490.5, 139.5, '北麓  ·  中营',
        '北方三营中规模最大的一座，比两侧的营地更靠近王廷。'),
    site('矮人营地', 595, 95, '北麓  ·  东营',
        '北方三营中最靠近铁王座的一座，背后便是山脊。'),
    site('铁王座', 695, 140, '东北  ·  两山之间',
        '铁王座坐落在两道山脉之间。向西可见北方三营，向南是东麓的营地。'),
    site('东-矮人山脉', 880, 200, '东境  ·  群峰',
        '群山从东北向南延伸，山脚下分布着四座矮人营地。', nil, 264, 90),
    site('矮人营地', 785, 255, '东麓  ·  西北营',
        '东麓四营中最靠近铁王座的一座，正对着山脉的西端。'),
    site('矮人营地', 865, 335, '东麓  ·  中营',
        '这座营地夹在另三营之间，向西遥望王廷。'),
    site('矮人营地', 955, 285, '东麓  ·  东北营',
        '这座营地在东境群峰正南方，沿山脊向南还有一营。'),
    site('矮人营地', 955, 429, '东麓  ·  南营',
        '东麓四营中最靠南的一座。再向南便是伯爵的城堡。'),

    site('风暴山', 740, 615, '东南  ·  孤峰',
        '风暴山孤立在东南平原上，东北坡有一座被黑龙缠绕的高塔。', nil, 264, 90),
    site('高塔-黑龙', 777, 550, '东南  ·  风暴山北',
        '高塔立在风暴山的东北坡。黑龙的双翼遮住了塔尖。'),
    site('伯爵的城堡', 880, 660, '东南  ·  风暴山以东',
        '城堡远在风暴山东南。越过山峰向西，才是人类的城镇。'),

    site('精灵营地', 345, 550, '南境  ·  北营',
        '三座精灵营地中最靠近王廷的一座，远离南方的林海。'),
    site('精灵营地', 195, 685, '南境  ·  西营',
        '营地坐落在血森林西北，远在另两座精灵营地以西。'),
    site('精灵营地', 455, 655, '南境  ·  东营',
        '营地背靠精灵森林的北缘，向北正对王廷。'),
    site('血森林', 280, 770, '南境  ·  西林',
        '血色的树冠从西边伸入精灵森林，交界处两种树木混在一起。', nil, 264, 90),
    site('精灵森林', 440.5, 750, '南境  ·  林海',
        '南境最大的森林，西接血森林，东南与黑暗森林相连。', nil, 384, 150),
    site('黑暗森林', 590, 810, '南境  ·  暗精灵',
        '精灵森林的东南尽头，树冠渐渐染上暗紫色。这里是暗精灵的领地。', nil, 264, 90),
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
    local site = Map.sites[panel.worldSite]
    if not site then return end
    local area = site.area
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
