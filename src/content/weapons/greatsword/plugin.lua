local gear = require("src.content.weapons.greatsword.gear")
local tree = require("src.content.weapons.greatsword.tree")

return {
    id = "greatsword",
    tree = tree,
    weapons = {greatsword = gear.weapon},
    items = {weapon_greatsword = gear.item},
    install = function(engine)
        return require("src.core.greatsword").register(engine)
    end,
}
