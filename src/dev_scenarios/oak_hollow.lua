-- Focused quick checks for the sealed door, its scroll, and the arena beyond.
local QuickChecks = {}

function QuickChecks.create(helpers)
    local function atDoor(game, oak)
        helpers.prepareWorld(game, {oak = oak})
        helpers.travel(game, "oak_hollow", 2 * 60)
        helpers.moveBeside(game, "oak_hidden_door")
        return true
    end

    return {
        {
            group = "快速验证",
            title = "石门：普通命中",
            description = "靠近已发现的封印门；点击门进行一次普通攻击。",
            activate = function(game)
                return atDoor(game, {discovered = true})
            end,
        },
        {
            group = "快速验证",
            title = "石门：最后一击",
            description = "石门已有14次命中；点击门启动9帧开启动画。",
            activate = function(game)
                return atDoor(game, {discovered = true, hits = 14})
            end,
        },
        {
            group = "快速验证",
            title = "卷轴破封",
            description = "卷轴已在包内；按 I 打开背包，指向卷轴后按 E 使用。",
            activate = function(game)
                atDoor(game, {discovered = true, scrollGranted = true})
                local ok = game:getSystem("InventorySystem"):giveItems(
                    game:getPlayerId(), {"oak_seal_scroll"})
                helpers.check(ok, "无法把破封卷轴放入背包")
                return true
            end,
        },
        {
            group = "快速验证",
            title = "橡木洞入口返程",
            description = "站在地宫入口旁；悬停并点击门洞，沿来路返回。",
            activate = function(game)
                helpers.prepareWorld(game)
                helpers.travel(game, "oak_hollow", 2 * 60)
                helpers.moveBeside(game, "oak_entrance")
                return true
            end,
        },
        {
            group = "快速验证",
            title = "神造物：四格占位",
            description = "封印已破；靠近真实四格神造物测试目标选择。",
            activate = function(game)
                helpers.prepareWorld(game, {
                    oak = {discovered = true, hits = 15, opened = true},
                })
                helpers.travel(game, "oak_hollow", 2 * 60)
                helpers.moveNearBoss(game)
                return true
            end,
        },
    }
end

return QuickChecks
