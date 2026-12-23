local Map = require('src.ui.world_map')
local Layout = require('src.ui.story_layout')
local Controls = require('src.core.story_controls')
local Prologue = require('src.story.prologue')

local function inCamp()
    local story = Prologue.create()
    story:choose('continue')
    story:choose('sword')
    story:choose('confirm_survivor')
    story:choose('camp_leave')
    local game = {story = story}
    function game:cancelWorldInput() end
    function game:chooseStory(i) self.command = story:choose(i) end
    function game:backStoryPanel() return story:back() end
    Controls.attach(game)
    assert(game:openStoryMap())
    return game, story
end

local function click(game, x, y)
    local kind, index = Layout.hitTest(game, x, y)
    assert(kind, 'missing control')
    game:storyPanelMouse(kind, index)
end

return function(register)
    register('world map keeps atlas landmarks and adds distinct road markers with connected navigation', function()
        local game, story = inCamp()
        local expected = {}
        for name in ('索尔比 红林前哨 三圣一教堂 东侧林地 村外林地 林间旧路 木料旧路 老石桥 王廷 教廷 魔法学院 刺客公会 铁王座 北-矮人山脉 '
            .. '东-矮人山脉 风暴山 高塔-黑龙 伯爵的城堡 血森林 精灵森林 黑暗森林'):gmatch('%S+') do
            expected[name] = 1
        end
        expected['矮人营地'], expected['精灵营地'], expected['人类城镇'] = 7, 3, 2
        local captions = {}
        for i, site in ipairs(Map.sites) do
            expected[site.name] = assert(expected[site.name], site.name) - 1
            assert(not captions[site.caption], 'same-name camps need distinct captions')
            captions[site.caption] = true
            assert(site.x >= 0 and site.y >= 0 and site.x + site.w <= 2560 and site.y + site.h <= 1440)
            for j = 1, i - 1 do
                local b = Map.sites[j]
                assert(site.x + site.w <= b.x or b.x + b.w <= site.x
                    or site.y + site.h <= b.y or b.y + b.h <= site.y, site.name .. ' overlaps ' .. b.name)
            end
            click(game, site.cx, site.cy)
            assert(story.panel.worldSite == i)
            local kind, index = Layout.hitTest(game, site.x + 1, site.y + site.h - 1)
            assert(kind == 'site' and index == i, 'hit area extends beyond the miniature')
            if site.area ~= 'village' then
                game:handleStoryPanelKey('return')
                assert(story.panel.worldSite == i, 'unavailable site must not select a local route')
            end
            local visited = {}
            local function visit(k)
                if visited[k] then return end
                visited[k] = true
                for _, key in ipairs({'w', 'a', 's', 'd'}) do visit(Map.move(k, key)) end
            end
            visit(i)
            for k, other in ipairs(Map.sites) do assert(visited[k], site.name .. ' cannot reach ' .. other.name) end
        end
        for name, count in pairs(expected) do assert(count == 0, name) end
        assert(story.timeMinutes == 0 and story.area == 'village' and not game.command)
    end)

    register('painted 2K landmarks match the selection targets, including the four court districts', function()
        local game, story = inCamp()
        -- Sample the actual art, independently of the hit rectangles.
        local function at(x, y, name)
            click(game, x, y)
            assert(Map.sites[story.panel.worldSite].name == name, name)
        end
        at(1076, 617, '教廷')
        at(1171, 720, '王廷')
        at(1314, 572, '魔法学院')
        at(1237, 775, '刺客公会')
        at(1890, 880, '高塔-黑龙')
        at(1800, 982, '风暴山')
        at(790, 1230, '血森林')
        at(1150, 1190, '精灵森林')
        at(1490, 1300, '黑暗森林')
        at(312, 676, '索尔比') -- player banner
        click(game, Layout.target(game, 'back'))
        assert(not story.panel and story.timeMinutes == 0)
    end)

    register('atlas hides local hit targets and returns to confirmed plugin travel without bypassing cancellation', function()
        local game, story = inCamp()
        local oak = Layout.nodes.oak_hollow
        local x, y = oak.x + oak.w / 2, oak.y + oak.h / 2
        assert(not Layout.controls(game)[1] and Layout.hitTest(game, x, y) ~= 'choice')
        game:handleStoryPanelKey('right')
        assert(Map.sites[story.panel.worldSite].name == '村外林地')
        click(game, Layout.target(game, 'switchMap'))
        click(game, x, y)
        assert(story.panel.destination == 'oak_hollow' and not Layout.controls(game).switchMap)
        game:handleStoryPanelKey('tab')
        assert(story.panel.context == 'travel_confirm')
        game:handleStoryPanelKey('escape')
        assert(story.panel.context == 'map' and not story.panel.worldSite and not story._selectedTravelArea)
        assert(not story.pendingTravelArea and story.timeMinutes == 0)
        game:handleStoryPanelKey('tab')
        assert(story.panel.worldSite)
        game:handleStoryPanelKey('return')
        click(game, x, y)
        game:handleStoryPanelKey('return')
        assert(game.command.area == 'oak_hollow' and story.timeMinutes == 0)
        assert(story:arrive(game.command.area) and story.timeMinutes == 120)
        assert(game:openStoryMap())
        game:handleStoryPanelKey('tab')
        assert(story.panel.choices[story.panel.selected].destination == 'village')
    end)

    register('church is inspectable but only the discovered forest passage may lead there', function()
        local game, story = inCamp()
        local church = Map.home('church')
        assert(Map.sites[church].area == 'church')
        local site = Map.sites[church]
        click(game, site.cx, site.cy)
        assert(not Map.route(story.panel))
        game:handleStoryPanelKey('escape')
        story.area, story.noteRead, story.omiAtChurch = 'forest', true, true
        assert(game:openStoryMap())
        click(game, site.cx, site.cy)
        game:handleStoryPanelKey('return')
        assert(not story.panel.worldSite and story.panel.choices[story.panel.selected].destination == 'church')
        game:handleStoryPanelKey('return')
        assert(story.panel.context == 'travel_confirm' and story.timeMinutes == 0)
        game:handleStoryPanelKey('return')
        assert(story:arrive(game.command.area) and story.timeMinutes == 0)
        assert(game:openStoryMap() and story.panel.worldSite == church)
    end)
end
