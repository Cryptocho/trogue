local worldScale = require("src.ui.viewport").WORLD_SCALE

return {
    id = "wolves",
    prototypes = {
        mad_blue_wolf = {
            Renderable = {
                tileIndex = 5,
                sprite = "assets/sprites/mad_blue_wolf.png",
                drawWidth = 64 * 2 / worldScale,
                drawHeight = 64 * 2 / worldScale,
                inkWidth = 34 * 2 / worldScale,
                inkHeight = 60 * 2 / worldScale,
            },
            Actor = {
                prototypeId = "mad_blue_wolf",
                displayName = "狂怒蓝狼",
                xpReward = 150,
                isBoss = true,
                storyArt = "wolf",
                bossHint = "狼嚎",
                bossEmblem = "boss",
            },
            AIState = {state = "idle", alertedTurn = 0, targetX = nil, targetY = nil},
            Weapon = {weaponId = "wolf_fangs"},
            Stats = {
                base = {strength = 10, agility = 5, sensing = 5, spirit = 5, magic = 5, tenacity = 0},
                current = {hp = 150, energy = 80},
                max = {hp = 150, energy = 80},
                computed = {
                    physicalDamageBonus = 0,
                    blockChance = 0,
                    blockPower = 0,
                    dodge = 0,
                    hitRate = 0,
                    handsPower = 0,
                    critChance = 0.05,
                    critMultiplier = 1.5,
                    fieldOfView = 7,
                    defense = 3,
                    damageReduction = 0,
                    armorPenetration = 0,
                },
                modifiers = {},
            },
            Ability = {
                abilities = {wolf_claw = true, wolf_pounce = true, wolf_howl = true},
                cooldowns = {},
            },
            Buffs = {activeBuffs = {}},
        },
    },
    install = function(engine)
        return require("src.content.enemies.wolves.abilities").register(engine)
    end,
}
