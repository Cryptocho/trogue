-- Search hotbar quick checks leave the world unobstructed by the skill modal.
local QuickChecks = {}

function QuickChecks.create(helpers)
    local function start(game, weaponId, x, y)
        helpers.prepareWorld(game)
        if weaponId == "unarmed" then
            game.events:emit("InventoryUnequipItem", {
                entity = game:getPlayerId(), slot = "main_hand",
            })
            helpers.check(
                game.world:getComponent(game:getPlayerId(), "Weapon").weaponId == "fists",
                "无法卸下起始武器")
        elseif weaponId == "dagger" then
            helpers.addAndEquip(game, "weapon_dagger")
        elseif weaponId == "greatsword" then
            helpers.check(
                game.world:getComponent(game:getPlayerId(), "Weapon").weaponId == "greatsword",
                "起始大剑没有装备")
        end
        helpers.travel(game, "oak_hollow", 2 * 60)
        helpers.setPlayerPosition(game, x, y)
        return true
    end

    return {
        {
            group = "快速验证",
            title = "探查：无武器第2格",
            description = "按 2 使用探查；6 格外的石门仍在视野内。",
            activate = function(game) return start(game, "unarmed", 33, 20) end,
        },
        {
            group = "快速验证",
            title = "探查：大剑第8格",
            description = "按 8 使用探查；6 格外的石门仍在视野内。",
            activate = function(game)
                return start(game, "greatsword", 33, 20)
            end,
        },
        {
            group = "快速验证",
            title = "探查：匕首第9格",
            description = "点击热栏第9格探查；7 格外陷阱仍在视野内。",
            activate = function(game)
                return start(game, "dagger", 18, 29)
            end,
        },
    }
end

return QuickChecks
