-- Focused quick checks for church art and enterable storefronts.
local QuickChecks = {}

function QuickChecks.create(helpers)
    local function enterChurch(game, oak)
        helpers.prepareWorld(game, {
            omiAtChurch = true,
            wolfTrailKnown = true,
            oak = oak,
        })
        helpers.travel(game, "forest", 4 * 60)
        helpers.check(game:arriveStoryArea("church"), "无法从林地进入教堂")
    end

    return {
        {
            group = "快速验证",
            title = "教堂祭坛与三圣壁画",
            description = "从林地进入教堂，落在祭坛近侧查看壁画。",
            activate = function(game)
                enterChurch(game)
                helpers.setPlayerPosition(game, 25, 7)
                return true
            end,
        },
        {
            group = "快速验证",
            title = "红林铁匠铺门阶",
            description = "站在店门外；悬停正门可看入口高亮，点击进入。",
            activate = function(game)
                helpers.prepareWorld(game)
                helpers.travel(game, "rothenforst", 5 * 60)
                helpers.moveBeside(game, "blacksmith")
                return true
            end,
        },
        {
            group = "快速验证",
            title = "阿曼达卷轴领取",
            description = "石门已发现但未开启；按 F 与阿曼达谈话，再按 Enter。",
            activate = function(game)
                enterChurch(game, {discovered = true})
                helpers.moveBeside(game, "amanda")
                return true
            end,
        },
    }
end

return QuickChecks
