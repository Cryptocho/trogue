# Trogue — Next-Milestone Specification: Playable Vertical Slice (Greatsword Loop, Mad Blue Wolf Boss & Art Upgrade)

**Status:** Draft for implementation handoff  
**Target Milestone:** Minimum Playable Vertical Slice (Stoneshard-inspired tactical roguelike loop)  
**Primary Runtime:** LÖVE2D 11.x (LuaJIT 2.1 / Lua 5.1 semantics)

---

## 1. Goal

Turn Trogue from a technical sandbox into a tight, replayable **10–15 minute Stoneshard-inspired playable loop**:

> Explore the fog-shrouded forest → fight tactical turn-based encounters using a cohesive **Greatsword** kit and status effects → see crisp combat feedback (floating text, combat log, status icons) → loot/equip gear and bandages/potions → gain XP, level up attributes and unlock Greatsword skills → track down and defeat the forest mini-boss (**The Mad Blue Wolf**) → win or die cleanly and restart a fresh run.

In parallel, replace placeholder sprites and icons with cohesive dark-fantasy pixel art using **PixelLab MCP** and/or **`generate_image` + Python downscaling** (e.g. `generate_image` for character/enemy sprites and HUD icons, cleanly downscaled to target pixel-art dimensions in Python, and PixelLab MCP for grid-aligned sprites/world props).

---

## 2. Scope & Delivery Milestones

Implement in five cohesive milestones (can be delivered sequentially or in logical commits):

- **M0 — Pre-Flight Defect Fixes:** Resolve 5 verified bugs currently blocking exploration, loot visibility, and safe map transitions.
- **M1 — Combat Pipeline, Greatsword Kit, Status Effects & Gear Wiring:** Real tactical combat math (hit/dodge/block/crit/defense/armor-pen), bump/click basic attack, 5 Greatsword active skills + 1 passive, 4 core statuses (`bleeding`, `stunned`, `knockback` collision, `confused`), and working armor/consumable effects.
- **M2 — Combat Feedback, Recovery, Progression & Run Lifecycle:** World-anchored, screen-rendered floating combat text, bottom-left combat log, active buff/debuff HUD, energy regen & out-of-combat rest, XP/leveling with Character/Skill modal (`K`), and Game Over / Boss Victory + Restart (`R`).
- **M3 — Mini-Boss Encounter (The Mad Blue Wolf):** Guaranteed far-clearing forest boss spawn, Boss HUD bar, 3 signature boss abilities (`wolf_claw`, `wolf_pounce`, `wolf_howl`), and multi-range `AISystem` ability selection.
- **M4 — Pixel Art & UI Asset Upgrade:** Cohesive replacement sprites for player, enemies, boss, ground drops, skill icons, and status icons with strict `pixellab` vs `generate_image` tool separation and safe fallbacks.

### Explicit Non-Goals (Out of Scope for This Spec)
- Dagger skill tree (`doc/SkillTree/Dagger.md`) or multi-weapon hotbar switching.
- World map travel, factions, gold/reputation economy, or quest/dialogue systems (`doc/Story/story.md` Thorsby village rebuilding).
- SAN / Virtue mechanics and per-limb injury/cripple tables.
- Church interior layout redesign — only fix the existing forest↔church transition bugs and `metadata.json` loader.

---

## 3. Architectural & Engineering Constraints

All changes **must** follow `AGENTS.md`:

1. **No OOP / Metatables in Gameplay or Components:** Components are pure data tables (`src/components/*.lua`). Definitions use factory functions (`src/data/definitions/*.lua`). Core modules use factory functions. Systems use `function SystemName:method(...)`. Only `World:query()` read-only proxies may use metatables.
2. **Event-Driven Rule Pipeline:** Combat mutations flow through `RuleEngine` and `EventBus` (`AbilityUse` → `DamageRequest` / `HealRequest` / `BuffApplyRequest` / `KnockbackRequest` → `DamageDealt` / `AttackMissed` / `HealingApplied` / `BuffAdded` / `EntityDied`). Do not scatter damage math into `InputSystem`, `MovementSystem`, or `AISystem`.
3. **1-Based Tile Coordinates:** Keep `Config.TILE_SIZE = 16`, a fixed integer world scale of 5, and `Coordinates` pure functions consistent. The sole authored layout and visual-acceptance canvas is 2560×1440, not a launch-size restriction. Request desktop fullscreen and aspect-fit this same composition centered in other drawable sizes, with bars and the same inverse pointer transform; do not add alternate layouts. HUD and Chinese text use authored screen-space coordinates and are not magnified relative to the world.
4. **LÖVE2D File I/O:** Use `love.filesystem.read(...)` / `love.graphics.newImage(...)` relative to `src/` (never `io.open("src/...")`).
5. **No Keybinding Collisions:** Existing keys are `w/a/s/d` + arrows + `q/e/z/c` (movement/diagonals), `space` (wait), `1`–`5` (skills), `tab`/`i` (inventory), `p` (pickup), `escape` (close the character/backpack, then cancel aiming, otherwise cleanly exit; terminal screens also exit). Ignore repeated Escape presses. Use **`k`** for Character/Skill modal and **`r`** for Run Restart (only when dead or after victory).
6. **Testing Rule (Headless Unit + Guarded Fullscreen Smoke):** Run `luajit tests/run_tests.lua` for the rules. Run real graphical smoke only through the reviewed private Xvfb launcher below; confirm the actual fullscreen flag and native 2560×1440 drawable, then run scripted input, draw and application assertions. Exit via `love.event.quit(0/1)`; no windowed or smaller smoke variants.
   ```bash
   tests/run_isolated_smoke.sh --artifacts-dir="$PWD/artifacts/.smoke-2k" --smoke
   ```
7. **Preserve Existing Working Systems:** Keep AutoTile terrain, Y-sorted tree/bush occlusion transparency, FogOfWar, auto-move with enemy-in-sight stop, and 10×8 grid inventory intact.

---

## 4. Detailed Specifications

### 4.0 M0 — Pre-Flight Defect Fixes

Fix these existing issues before layering new features:

1. **`WeaponSystem:getResolvedStats(entityId)` nil crash** ([src/systems/weapon_system.lua](file:///home/cryptocho/workspace/trogue/src/systems/weapon_system.lua)):
   - Currently, if an entity has no `Weapon` component (`comp == nil`), line 54 evaluates `comp.weaponType` and throws a runtime error.
   - **Fix:** Guard every field lookup with `comp and comp.<field> or def.<field>`.
2. **Church tileset loader uses `io.open("src/assets/...")`** ([src/systems/map_renderer.lua](file:///home/cryptocho/workspace/trogue/src/systems/map_renderer.lua)):
   - Replace `io.open("src/assets/church/tileset/metadata.json", "r")` with `love.filesystem.read("assets/church/tileset/metadata.json")` (with safe fallback if unavailable in headless tests).
3. **Forest ground items never spawned** ([src/main.lua](file:///home/cryptocho/workspace/trogue/src/main.lua)):
   - `initGameWorld()` discards the 3rd return value (`itemSpawns`) of `MapGenerator.generateMap("forest", ...)`.
   - **Fix:** Capture `itemSpawns` and spawn each as a ground `InventoryItem` entity (using prototype `_item_placeholder` or direct `world:spawn` with `Position`, `InventoryItem`, `Renderable`). Include bandages and potions in the default forest spawn pool alongside weapons/armor.
4. **Ground items invisible under Y-sort rendering** ([src/systems/render.lua](file:///home/cryptocho/workspace/trogue/src/systems/render.lua) & [src/main.lua](file:///home/cryptocho/workspace/trogue/src/main.lua)):
   - `love.draw()` uses `RenderSystem:getEntityPositions()` + `drawSingleEntity()` instead of legacy `drawEntities()`, and `getEntityPositions()` filters only `Player` / `Actor`, omitting `InventoryItem`.
   - **Fix:** Render visible ground `InventoryItem` entities cleanly (either in a dedicated `RenderSystem:drawGroundItems(world, offsetX, offsetY, fogOfWar)` pass right after floor tiles and before Y-sorted actors/trees, respecting `fogOfWar:isVisible(pos.x, pos.y)`).
5. **Returning from church regenerates a new forest & can trap player in trees** ([src/main.lua](file:///home/cryptocho/workspace/trogue/src/main.lua)):
   - `loadChurchMap()` saves `self.lastMapData`, but `returnFromChurch()` ignores it and calls `MapGenerator.generateMap("forest", ...)`, risking spawning the player inside a tree and discarding all forest state.
   - **Fix:** Snapshot forest state on church entry (`lastMapData`, surviving enemies with positions/HP, ground items, FogOfWar `explored` grid) and restore that exact forest state when exiting the church, placing the player on an adjacent passable tile next to `churchEntrancePos` (not directly re-triggering the entrance tile `E` on the same frame!). Also despawn/stash forest ground items while inside the church so they do not float inside church rooms.

---

### 4.1 M1 — Combat Resolution Pipeline & Controls

#### 4.1.1 Derived Stats Computation (`Stats.base` → `Stats.computed`)
Introduce a pure helper in `RuleEngine` (e.g. `ruleEngine:recalculateStats(entityId)` / `_ruleEngineRecalcComputed`) that computes base derived stats from `Stats.base` plus `Stats.modifiers` (buffs + equipment):

| Base Stat | Derived Contribution per Point (above 0) | Reference |
|-----------|------------------------------------------|-----------|
| `strength` | `+1%` physical weapon damage scaling (`weaponDamagePercent`), `+1.5%` `blockChance`, `+1` `blockPower` | `Attributes_and_Grouth.md` |
| `agility` | `+1` `dodge`, `+1` `hitRate`, `+0.6%` `handsPower` | `Attributes_and_Grouth.md` |
| `sensing` | `+1%` `critChance`, `+2%` `critMultiplier` (`+0.02`), `+0.1` `fieldOfView` (floored bonus, capped) | `Attributes_and_Grouth.md` |
| `spirit` | `+2` `max.hp` (from bonus points spent on level-up), `+1%` `naturalResistance` | *Assumption (scaled from +1 HP for noticeable feedback)* |
| `magic` | `+1%` `magicPower` | `Attributes_and_Grouth.md` |
| `tenacity` | `+1%` status resistance (`controlResistance`, reduces chance of Stun/Confused/Knockback) | *Assumption* |

> **Important:** Store an entity's immutable prototype baseline (`baseMaxHp`, `baseMaxEnergy`, `baseComputed`) or compute `computed` cleanly from `base + modifiers` so repeatedly equipping/unequipping gear or gaining/losing buffs never drifts or double-counts.

#### 4.1.2 Damage & Attack Resolution Order (in `RuleEngine:_ruleEngineProcessDamage`)
For physical weapon / skill attacks (`damageType == "physical"` and `not data.isDot` and `not data.cannotMiss`):

1. **Hit vs Dodge Check:**
   - `hitChance = clamp(80 + attacker.computed.hitRate + weapon.hitRate + (effect.hitBonus or 0) - defender.computed.dodge, 15, 98)` (percentage, `0..100`).
   - Roll `math.random() * 100`. If roll `>= hitChance`, emit `AttackMissed { source, target, reason = "dodge" }` and skip damage and on-hit secondary effects (unless an effect explicitly specifies `applyOnMiss`).
2. **Base & Formula Damage:**
   - Compute raw attack value from `effect.valueFormula` (if present) or `weapon.baseDamage + weapon.physicalDamageBonus` (or `data.baseValue` for non-weapon effects).
   - Apply `strength` weapon damage bonus (`1 + (attacker.base.strength - 10) * 0.01`, floor at `0.5`) and `attacker.computed.physicalDamageBonus`.
   - Apply `weakened` modifier if present (`* 0.91` outgoing, `* 1.06` incoming per `Exception-mechanism.md`).
3. **Armor & Armor Penetration:**
   - Effective defense: `effDefense = math.max(0, defenderDefense - (weapon.armorPenetration + attacker.computed.armorPenetration + (effect.armorPenBonus or 0)))`.
   - `damage = math.max(1, rawDamage - effDefense)`.
4. **Block Check:**
   - `blockChance = clamp(defender.computed.blockChance + defenderWeapon.blockChance, 0, 75)`.
   - If blocked, reduce `damage = math.max(1, damage - math.max(1, defender.computed.blockPower + defenderWeapon.blockPower))` and flag `wasBlocked = true`.
5. **Critical Hit Check** (only if not blocked):
   - `critChance = clamp((attacker.computed.critChance or 0.05) + (weapon.critChance or 0) + (effect.critBonus or 0), 0, 0.85)`.
   - If crit, `damage = math.floor(damage * ((attacker.computed.critMultiplier or 1.5) + (weapon.critDamageBonus or 0)))` and flag `wasCrit = true`.
6. **Damage Reduction & Shield Absorption:**
   - Apply `defender.computed.damageReduction` percentage (capped `0.75`), then existing shield absorption (`stats.modifiers["shield"].damageAbsorb`).
   - Minimum `1` damage on any un-shielded hit that passes dodge.
7. **Emit `DamageDealt`:** Include `{ source, target, amount, actualDamage, damageType, blocked, wasBlocked, wasCrit, isDot, newHealth }`.
8. **DOT / Environmental / Collision Damage** (`data.isDot == true` or `data.cannotMiss == true`):
   - Bypass Hit/Dodge, Block, and Crit; apply directly (respecting shield absorption if applicable) and emit `DamageDealt`.

#### 4.1.3 Bump-to-Attack & Click-to-Attack
- **Keyboard bump:** When the player attempts to move (`MoveAttempt`) onto a tile occupied by a hostile `Actor`, instead of emitting a no-op `CollisionDetected`, trigger `AbilityUse { entity = playerId, abilityId = "basic_attack", targetX = newX, targetY = newY }`.
- **Mouse click on adjacent enemy:** In `InputSystem:handleClick()`, if the clicked tile has a hostile `Actor` at Chebyshev distance `== 1`, trigger `basic_attack` on that tile (consuming the player turn). If distance `> 1`, move 1 step toward the enemy via A* (stopping adjacent, respecting enemy-in-sight single-step behavior).

---

### 4.2 M1 — Greatsword Skill Kit & Data-Driven Hotbar

Replace the hardcoded `{"punch", "heal", "shield", "fireball"}` lists in `src/systems/input.lua` and `src/main.lua` with an ordered array `hotbar` on the player's `Ability` component (e.g. `Ability.hotbar = {"basic_attack", "gs_step_slash", ...}`). Keys `1`–`5` map dynamically to `Ability.hotbar[1..5]`, and the HUD renders slots dynamically from `Ability.hotbar`. (Keep legacy `punch` in `ability.lua` for enemies like `rat`/`goblin`/`orc` unless upgraded to `basic_attack`.)

#### Greatsword Kit Specification

| Slot / Mode | ID | Name | CD | Energy | Target / Range | Behavior & Formula |
|-------------|----|------|----|--------|----------------|--------------------|
| Slot 1 (Starter) | `basic_attack` | Strike | 0 | 0 | Single adjacent (Chebyshev 1) | `weaponBase * 1.0 + weaponPhysBonus`. Applies weapon's inherent `bleedChance` / `staggerRate` if > 0. |
| Slot 2 (Starter) | `gs_step_slash` | Step Slash (前踏斩) | 4 | 10 | Adjacent tile (Chebyshev 1, 8-dir) | Sweeps a **3-tile front arc** centered on the targeted adjacent tile (target tile + the 2 adjacent flanking tiles perpendicular to facing direction). If the target center tile is empty and passable, player steps onto it first and strikes the 3 tiles ahead of the new position; if occupied by an enemy, strikes the 3-tile arc in place. Deals `weaponBase * 1.2 + Str * 2`. Each hit enemy has `min(1.0, 0.40 + Agi * 0.02)` chance to be knocked back 1 tile. |
| Slot 3 (Unlockable, 1 SP) | `gs_heavy_cleave` | Heavy Cleave (狠劈) | 5 | 12 | Single adjacent (Chebyshev 1) | Deals `weaponBase * 1.5 + Str * 3`, bonus flat armor pen `math.floor(4 + Sen * 0.5)` (see Section 6.8), and `min(1.0, 0.40 + Sen * 0.02)` chance to inflict `bleeding` (3 turns). |
| Slot 4 (Unlockable, 1 SP) | `gs_stance` | Greatsword Stance (大剑架势) | 10 | 10 | Self (instant cast on key press or click self) | Applies `gs_stance_buff` for **10 turns**: `+5 tenacity`, plus armor-weight bonus (`heavy`: `+10% blockChance, +12 blockPower`; `light`/unarmored: `+7% dodge, +7% critChance`). **Cleave proc:** While active, every 3rd Greatsword attack hits up to 2 additional adjacent enemies in a front/adjacent cleave for 75% damage. |
| Slot 5 (Unlockable, 1 SP) | `gs_wolf_leap` | Wolf Leap (狼跃) | 6 | 8 | Open passable tile in LOS, Chebyshev distance `1..2` (`1..3` if `Agi >= 20`) | Repositions player to target tile with `TweenSystem` slide **without triggering opportunity attacks** (`skipOpportunityAttack = true`). |
| Passive (Unlockable, 1 SP) | `gs_brutal_training` | Brutal Training (残酷训练) | — | — | Passive | When wielding a weapon tagged `"two-handed"` and `"sword"`, grants permanent buff: `+4% critChance`, `+5 max.energy`, `+5 tenacity`. |

> **UX Polish for Self-Cast Skills:** Pressing the hotkey for a `TargetType.SELF` skill (like `gs_stance`) should cast immediately without forcing an awkward ground click, or clearly highlight the player tile with single-click/repeat-key confirm. Immediate cast on hotkey press is recommended.

---

### 4.3 M1 — Core Status Effects

Implement these four statuses in `src/data/definitions/buff.lua`, `effect.lua`, `rule_engine.lua`, `ai.lua`, and `input.lua`:

1. **Bleed (`bleeding`):**
   - `type = BuffType.DOT`, `stackType = BuffStackType.REFRESH`, default duration `3` turns.
   - Each `TurnEnd` tick deals `damage = math.max(1, math.floor(target.stats.max.hp * 0.03 + 2))` (`damageType = "physical"`, `isDot = true`, `cannotMiss = true`).
2. **Stun (`stunned`):**
   - `type = BuffType.DEBUFF`, `stackType = BuffStackType.REPLACE`, duration `1` turn (or `2` if explicitly applied).
   - `statModifiers = { hitRate = -7, dodge = -7 }`.
   - **Action lock:**
     - Stunned enemies skip movement and attacks in `AISystem` (emit a floating `"STUNNED"` / log message).
     - If the player is stunned at the start of their turn, they cannot move or use abilities; pressing any action key or `Space` skips the turn with a clear `"You are stunned!"` combat log message (consuming the stun turn).
3. **Knockback + Wall Collision Damage (`KnockbackRequest`):**
   - Extend `_ruleEngineProcessKnockback`: if the next tile along `(dx, dy)` is out of bounds, solid terrain (`mapRenderer:isSolid`), or occupied by another entity/solid object, stop movement and trigger **collision damage**:
     - `collisionDamage = math.max(1, math.floor(attackDamage * 0.25 * (1 + (attackerStr - 10) * 0.02 + (attackerAgi - 10) * 0.01)))`
     - Emit `DamageRequest { source = data.source, target = targetId, baseValue = collisionDamage, damageType = "physical", cannotMiss = true, isCollision = true }`.
     - If colliding with a wall/tree (`mapRenderer:isSolid`), also roll a `50%` chance to apply `stunned` (1 turn) (*Assumption — makes positioning near forest trees tactically rewarding*).
4. **Confused (`confused`):**
   - `type = BuffType.DEBUFF`, `stackType = BuffStackType.REFRESH`, duration `3` turns.
   - When an afflicted actor attempts a movement or melee attack, `50%` chance they instead stumble 1 tile in a random passable adjacent direction (or whiff with `"Confused!"` log/floating text if boxed in).
   - Needed specifically for The Mad Blue Wolf's `wolf_howl` combo (`already confused` → `50%` chance to inflict `stunned`).

---

### 4.4 M1 — Equipment & Consumables Wiring

1. **Armor & Helmet Stats (`src/data/definitions/item.lua` + `src/systems/inventory_system.lua`):**
   - Add optional `statModifiers` and `armorWeight` (`"light"` | `"heavy"`) to `ItemDefinition`:
     - `equipment_leather_armor`: `armorWeight = "light"`, `statModifiers = { defense = 4, dodge = 3 }`
     - `equipment_iron_helmet`: `armorWeight = "heavy"`, `statModifiers = { defense = 3, blockPower = 2 }`
     - Add `equipment_chainmail`: `armorWeight = "heavy"`, `equipSlot = "armor"`, `gridWidth = 2, gridHeight = 2`, `statModifiers = { defense = 7, dodge = -2, damageReduction = 0.05 }`
   - Add `defense = 0` to `Stats.computed` (in `src/components/stats.lua` and entity prototypes).
   - In `InventorySystem:_handleEquip` / `_handleUnequip`, write/remove `stats.modifiers["equip_" .. slot]` and call `ruleEngine:recalculateStats(entityId)`.
   - Unequipping `main_hand` must revert `Weapon` component to `{ weaponId = "fists" }` (currently `_handleUnequip` does not clear the `Weapon` component!).
   - Player starts with `weapon_greatsword` visibly equipped in `Equipment.slots.main_hand` (and tracked in `Inventory.items` with `row = 0, col = 0`) so the Equipment UI accurately reflects the equipped Greatsword from turn 1.
2. **Consumables (`item.lua`, `effect.lua`, `inventory_system.lua`):**
   - Remove the hardcoded `if itemDef.effectId == "heal_minor"` check in `InventorySystem:_handleUse`; route consumables cleanly through `RuleEngine` / `EventBus`:
     - `consumable_health_potion`: restores `35` HP (`heal_potion`).
     - `consumable_energy_potion`: restores `25` Energy (`restore_energy_minor` → new `EnergyRestoreRequest` / `EffectType.RESTORE_ENERGY`).
     - `consumable_bandage` (new, 1×1, common): cures `bleeding` immediately and restores `10` HP.
   - Give the player a modest starter loadout in inventory: `1x Health Potion`, `2x Bandage`.
   - Using a consumable consumes the player's turn (`PlayerTurnEnd`) when enemies are alerted/chasing, or always consumes 1 turn for simplicity (*Assumption: always consumes 1 turn*).

---

### 4.5 M2 — Combat Feedback, Recovery, Progression & Run Lifecycle

1. **Floating Combat Text (`src/systems/floating_text.lua` or integrated renderer module):**
   - Event-driven subscriber (`DamageDealt`, `AttackMissed`, `HealingApplied`, `BuffAdded`, `XPGained`, `LevelUp`).
   - Anchor brief rising/fading labels to the affected entity, but render at native screen resolution after the world transform. Stagger overlapping feedback and keep it legible against both canopy and grass. Example events and colors:
     - Normal hit: red `-18` (or white for player dealing damage, red for player taking damage)
     - Crit: gold/orange `CRIT -34!`
     - Blocked: steel-blue `BLOCK -9`
     - Miss: gray `MISS`
     - Heal: green `+35`
     - Status applied: purple/red/yellow `BLEED`, `STUN`, `CONFUSED`, `WALL SLAM -8`
     - XP / Level Up: cyan `+25 XP`, bright gold `LEVEL UP!`
2. **Combat Log HUD (`src/systems/combat_log.lua` or HUD module):**
   - Compact semi-transparent panel anchored bottom-left (above Turn/Mouse debug lines or replacing/incorporating them neatly), showing the most recent **6–7 lines** with color-coded entries.
   - Logs attacks (with crit/block/miss), status ticks/expirations, kills, XP gained, loot picked up, and boss sightings (`"The Mad Blue Wolf spots you!"`).
3. **Active Status Bar & Energy Recovery:**
   - Use distinct player status icons and remaining-turn numbers in the action console. Keep additional details accessible without obscuring the combat tiles.
   - On `TurnEnd`: regenerate `+2` Energy for all living actors (capped at `max.energy`).
   - **Out-of-Combat Rest (`Space`):** Pressing `Space` advances 1 turn. If no hostile enemy is within sight (`not inputSystem:hasEnemyInSight()`), restore `+5 HP` and `+5 Energy` (if player is not `bleeding`). If an enemy is in sight, restore `+3 Energy` only.
4. **XP, Leveling & Character Modal (`K` key):**
   - Add `xpReward` field to enemy prototypes (or `Actor` component):
     - `rat`: `10 XP`
     - `goblin`: `25 XP`
     - `orc`: `45 XP`
     - `mad_blue_wolf`: `150 XP`
   - When an enemy dies (`EntityDied` with `killer == playerId`), award XP to `Player.currentXP`, emit `XPGained`.
   - Level-up threshold: `nextLevelXP = math.ceil(level * level * 50)` (Lv1→2: `50`, Lv2→3: `200`, Lv3→4: `450`).
   - On level up (loop while `currentXP >= nextLevelXP`):
     - `currentXP = currentXP - nextLevelXP`, `level = level + 1`, `nextLevelXP = math.ceil(level * level * 50)`
     - `attributePoints = attributePoints + 1`, `skillPoints = skillPoints + 1`
     - Increase `max.hp` by `+10`, `max.energy` by `+5`, and heal `+25%` of `max.hp` / `max.energy`.
     - Emit `LevelUp { entity = playerId, level = level }`.
   - **HUD Badge:** Show a subtle gold `[K] Lv.X (+N pts)` indicator near the player bars whenever `attributePoints > 0` or `skillPoints > 0`.
   - **Character / Skill Modal (`K` key, closes on `K` or `Escape`):**
     - Pause world input while open (same pattern as `InventoryUI`).
     - Left column: Base stats (`Strength`, `Agility`, `Sensing`, `Spirit`, `Magic`) with `[+]` buttons (or keyboard shortcuts) to spend `attributePoints`, plus live derived stats summary (`HP`, `Energy`, `Damage`, `Defense`, `Hit`, `Dodge`, `Crit`, `Block`).
     - Right column: show the entire six-entry Greatsword kit including the basic strike, costs, descriptions and unlocks. Unlocking an active skill enables its fixed `Ability.hotbar` slot without moving other keys; unlocking `Brutal Training` immediately applies its conditional passive via `RuleEngine:applyPassiveAbilities(playerId)`.
5. **Death, Victory & Restart (`R` key):**
   - Track run stats on `game`: `enemiesKilled`, `bossDefeated`, `gameState` (`"playing"` | `"gameover"` | `"victory"`).
   - When player dies (`EntityDied` for player): do **not** crash camera/UI; set `game.gameState = "gameover"`, disable `InputSystem` movement/skills, display centered dark overlay with summary (`Turns Survived`, `Level Reached`, `Enemies Slain`, `Press [R] to Restart`).
   - When `mad_blue_wolf` dies: mark `game.bossDefeated = true`, display a celebratory Victory banner/overlay (`"The Mad Blue Wolf Has Fallen!"`, run summary, `[Enter] Continue Exploring` / `[R] Start New Run`).
   - Pressing `R` in `gameover` or `victory` cleanly resets `World`, `EventBus`, `RuleEngine`, `FogOfWar`, `CombatLog`, `FloatingText`, and calls `initGameWorld()` for a brand-new run.

---

### 4.6 M3 — Mini-Boss Encounter: The Mad Blue Wolf

Adapted from `doc/Story/story.md`:

1. **Enemy Baseline Tuning** (so Greatsword combat is tactical instead of 1-shotting everything):
   | Prototype | HP | Energy | Weapon | Defense | XP | Vision | Notes |
   |-----------|----|--------|--------|---------|----|--------|-------|
   | `rat` | 14 | 20 | `fangs` (dmg 3, 20% bleed) | 0 | 10 | 5 | Fast swarm pest |
   | `goblin` | 36 | 30 | `shortsword` (dmg 9) | 1 | 25 | 5 | Standard skirmisher |
   | `orc` | 65 | 40 | `battle_axe` (dmg 14) | 3 | 45 | 5 | Heavy hitter |
   | `mad_blue_wolf` (Boss) | 150 | 80 | `wolf_fangs` (dmg 13, 25% bleed, 10% crit) | 3 | 150 | 7 | Mini-boss (`isBoss = true`) |
   *(Marked Assumption: values calibrated against player starting `greatsword` baseDamage 18 + Str 10.)*

2. **Spawning & Landmark (`src/utils/map_generator.lua` & `src/main.lua`):**
   - On every forest map generation, pick a guaranteed walkable floor tile at Manhattan distance `>= 22` from player spawn (fallback: furthest walkable floor tile from spawn) with at least a 3×3 open clearing if possible.
   - Spawn `mad_blue_wolf` there and optionally spawn a visual landmark prop (e.g., broken timber cart / bloodstain tile) adjacent to it.
   - Ensure the boss is guaranteed to be reachable from player spawn (verify with `Coordinates.findPath` or pick from the connected component of player spawn!).

3. **Three Boss Abilities (`src/data/definitions/ability.lua` & `effect.lua`):**
   - **`wolf_claw` (爪击):** CD `0`, range `1`, adjacent melee strike (`100%` weapon damage, `25%` bleed chance).
   - **`wolf_pounce` (狼突):** CD `3`, range `2..3` (Chebyshev distance `2` or `3`, requires LOS and an open passable tile adjacent to target along the approach): leaps the wolf to an adjacent open tile next to the player (using `TweenSystem` slide), then immediately strikes for `110%` weapon damage with `38%` chance to inflict `bleeding` (3 turns).
   - **`wolf_howl` (撕心尖嚎):** CD `4`, range `7` (Chebyshev `<= 7`, requires LOS): `70%` chance to inflict `confused` (3 turns); if the target is **already** `confused`, additionally rolls `50%` chance to inflict `stunned` (1 turn).

4. **Multi-Range `AISystem` Extension (`src/systems/ai.lua`):**
   - Respect entity-specific vision range (`stats.computed.fieldOfView` fallback to `5`) so the boss has wider aggro range (`7`).
   - Check `stunned` before acting (skip turn if stunned) and `confused` (50% random stumble).
   - In `chasing` state, instead of only trying abilities at `dist <= 1`:
     - Evaluate usable non-passive abilities whose `minRange <= dist <= maxRange` (add optional `aiMinRange`, `aiMaxRange`, `aiPriority` fields to `AbilityDefinition` so AI stays purely data-driven!).
     - Boss priority:
       1. `wolf_howl` (`aiPriority = 3`, `aiMinRange = 1`, `aiMaxRange = 7`) when off CD and player is in LOS.
       2. `wolf_pounce` (`aiPriority = 2`, `aiMinRange = 2`, `aiMaxRange = 3`) when off CD and valid landing tile exists.
       3. `wolf_claw` (`aiPriority = 1`, `aiMinRange = 1`, `aiMaxRange = 1`) when adjacent.
       4. Otherwise A* move toward player.
   - **Boss HUD Bar:** When a visible entity has `isBoss = true` (in `FogOfWar`), render a prominent top-center boss health bar (`The Mad Blue Wolf`, current/max HP, active debuffs on boss).

---

### 4.7 M4 — Native 2K Visual Redesign (`pixellab` + `generate_image`)

#### Fixed Composition

- The sole authored layout and visual acceptance use **2560×1440**; this is not a requirement to launch at that resolution. Request desktop fullscreen and center the same layout under one aspect-preserving presentation transform at other drawable sizes, with letterbox bars and a shared inverse pointer transform. Do not add responsive profiles or alternate layouts. Use 16 px tiles at 5× nearest-neighbor and preserve fog, line-of-sight and tactical controls. Keep floating Chinese labels and all UI typography in authored screen space, even when following moving world entities.
- Use official *Stoneshard* screenshots as references for combat information hierarchy and contextual panels, not as source art. Keep the world and actors as the visual focus. Use a single stable bottom action console with safe margins, a subordinate log, contextual details, and a high-contrast boss-only HP strip with no duplicate world bar.
- Use a right-docked character/skill panel and inventory pane that preserve the central combat area. The initial 2K skill view shows the five numbered Greatsword skills and Brutal Training without scrolling. Preserve the 10×8 inventory, four equip slots, translucent rarity and separate focus treatment. Frame edges must be fully closed wherever a control uses a border; avoid stretching decoration or letting borders compete with icons and type.

#### Art Scope and Workflow

- The visual designer personally uses both PixelLab and `generate_image` to produce actual shipped art. Cropping, alpha cleanup, palette normalization and nearest-neighbor resizing are permitted. Review stochastic candidates at their real displayed sizes, on forest grass and around foliage where applicable. Reject and regenerate any candidate that fails silhouette, camera, color, transparency, frame continuity, or legibility checks.
- Redo the five world actors (`player_greatsword`, `rat`, `goblin`, `orc`, `mad_blue_wolf`) and the four ground category fallback sprites (`drop_weapon`, `drop_armor`, `drop_potion`, `drop_bandage`). Keep existing world terrain, collision, and fog rules. Use distinct readable pixel silhouettes with transparent edges, bottom-centered on the tile; use the nearest filter and integer enlargement. Optional landmark or portrait art is only needed if used in the chosen composition.
- Provide distinct transparent icons for all six Greatsword abilities, eleven canonical statuses and sixteen built-in items/equipment. Use them in the actual HUD and inventory; item-specific icons also identify world drops. Keep category art and a safe primitive fallback for missing/corrupt resources. Rebuild active UI surfaces (action slots, borders, inspection, character sheet, inventory/equipment, boss strip and end screens) as one visual system rather than enlarging the old ornamental frames.
- The implementing designer vets the result in the real guarded 2K game. A separate visual designer who did not make the assets reviews native screenshots and 1:1 crops of exploration, combat, states, character/skills, inventory and terminal screens. Unclear text, half frames, poor actor focus, obscured tactical tiles, mismatched candidate art or non-distinct icons block visual acceptance. A green technical test run is not a visual sign-off.

---

## 5. Testable Examples & Verification Plan

### Worked Deterministic Examples

1. **Damage & Armor Penetration Example:**
   - Attacker: Player (`Str = 10`, `greatsword` `baseDamage = 18`, `physicalDamageBonus = 5`, `armorPenetration = 10`).
   - Defender: Orc (`defense = 3`, not blocking, not dodging, non-crit).
   - `basic_attack` (`basePercent = 1.0`):
     - `rawDamage = 18 * 1.0 + 5 = 23` (Str 10 multiplier = `1.0`).
     - `effDefense = max(0, 3 - 10) = 0`.
     - Final damage = `23` (Orc HP `65 → 42`). On crit (`1.5 + 0.30 = 1.8x`): `floor(23 * 1.8) = 41`.
2. **Knockback Wall Collision Example:**
   - Player (`Str = 12`, `Agi = 6`) uses `gs_step_slash` dealing `attackDamage = 28` against a Goblin standing 1 tile in front of a solid tree.
   - Knockback rolls true; target tile `(tx + dx, ty + dy)` is solid.
   - Goblin stays on its tile and takes collision damage:
     `floor(28 * 0.25 * (1 + (12 - 10) * 0.02 + (6 - 10) * 0.01)) = floor(7 * 1.00) = 7`.
3. **Bleed & Stun Turn Lifecycle:**
   - Player applies `bleeding` (3 turns) to Orc (`max.hp = 65`).
   - On each of the next 3 `TurnEnd` events, Orc takes `floor(65 * 0.03 + 2) = 3` DOT damage (bypasses dodge/block/crit) and `bleeding` expires after the 3rd tick.
   - Player applies `stunned` (1 turn) to Goblin. On the enemy turn, Goblin skips movement/attack; on `TurnEnd`, `stunned` expires and Goblin acts normally on the following turn.
4. **Mad Blue Wolf AI Selection:**
   - Wolf (`chasing`) at Chebyshev distance `5` with LOS and all skills off CD → chooses `wolf_howl` (priority 3, range 1..7).
   - Next turn at distance `3` with `wolf_howl` on CD and an open tile adjacent to player → chooses `wolf_pounce` (priority 2, range 2..3), slides adjacent, deals `110%` damage.
   - Next turn at distance `1` → uses `wolf_claw`.
5. **XP & Level-Up:**
   - Player starts Lv1 (`currentXP = 0`, `nextLevelXP = 50`).
   - Kills 2 Goblins (`+25 XP` each) → `currentXP = 50` → triggers Level Up to Lv2 (`currentXP = 0`, `nextLevelXP = 200`, `attributePoints = 1`, `skillPoints = 1`, `max.hp += 10`, `max.energy += 5`).
6. **Church Round-Trip Restoration:**
   - Forest has 12 surviving enemies, 4 ground items, and 180 explored FogOfWar tiles.
   - Player steps on church entrance `E` → enters church with 0 enemies and 0 forest ground items.
   - Player steps on church exit `E` → returns to the **exact same** forest map layout, remaining enemies, ground items, and explored tiles, positioned on a passable tile adjacent to `E` without immediately re-entering the church.

### Required Automated Verification (`luajit` + LÖVE `--smoke` Under `Xvfb`)
Create a lightweight headless test runner `tests/run_tests.lua` runnable via:
```bash
luajit tests/run_tests.lua
```
Run the `--smoke` path only in the guarded native 2K desktop-fullscreen environment. This is the strict GUI-smoke acceptance boundary, not a normal launch restriction. It exercises real LÖVE2D resources, actual fullscreen/display assertions, presented viewport/input, screen-space UI and capture, church round-trip, actual keyboard/mouse callbacks, aiming, inventory and run reset. Smaller-resolution GUI tests are not part of this suite. Failure exits nonzero:
```bash
tests/run_isolated_smoke.sh --artifacts-dir="$PWD/artifacts/.smoke-2k" --smoke
```
Tests must cover at minimum:
- `WeaponSystem:getResolvedStats` with and without a `Weapon` component.
- `RuleEngine` deterministic combat math (mocking `math.random` for hit, miss, block, crit, armor pen, shield absorb, bleed tick, stun skip, knockback wall collision damage).
- Greatsword skills (`basic_attack`, `gs_step_slash` 3-tile arc + step, `gs_heavy_cleave`, `gs_stance` armor-weight branching & 3rd-hit cleave, `gs_wolf_leap` no opportunity attack, `gs_brutal_training` passive).
- Equipment equip/unequip stat modifier symmetry (`defense`, `dodge`, reverting to `fists` on unequip) and consumable effects (HP potion, Energy potion, Bandage bleed-cure).
- XP accumulation, multi-level rollover, attribute allocation stat recalculation, and skill unlock enabling the correct fixed `Ability.hotbar` slot.
- `MapGenerator` forest boss placement (distance & reachability) and `AISystem` multi-range boss ability selection.
- Church map snapshot/restore round-trip.

### Manual Visual Verification Checklist (For the User)
- Launch `love src` and verify crisp nearest-neighbor pixel sprites for player, rat, goblin, orc, Mad Blue Wolf, and ground items.
- Verify bump-to-attack and hotbar `1`–`5` skills + aim previews + floating numbers + combat log.
- Verify `K` Character/Skill modal, leveling up, unlocking skills, and `Tab`/`I` inventory equip/bandage flow.
- Verify walking into church `E` and returning restores the same forest cleanly.
- Verify both Game Over (`R` restart) and Mad Blue Wolf Victory banner.

---

## 6. Marked Assumptions

The following decisions fill gaps or reconcile minor conflicts from the original design docs and should be treated as defaults unless changed by the user:

1. **Starter unlocked skills:** Player starts Lv1 with `basic_attack` (Slot 1) and `gs_step_slash` (Slot 2) unlocked; `gs_heavy_cleave`, `gs_stance`, `gs_wolf_leap`, and `gs_brutal_training` unlock via Skill Points (`1 SP` each) in the `K` modal.
2. **Confusion duration:** Reduced from `5` turns (in `doc/Story/story.md`) to `3` turns so `wolf_howl` feels dangerous without frustratingly locking out player agency.
3. **Stance duration:** `gs_stance` set to `10` turns (vs `15` in `Two-handed_sword.md`) to fit typical 4–8 turn encounters cleanly; easily tunable in `ability.lua`.
4. **Knockback wall-stun bonus:** Added a `50%` 1-turn stun on wall/tree collision in addition to collision damage to reward tactical positioning.
5. **Consumable turn cost:** Using a potion or bandage from inventory consumes 1 player turn.
6. **Spirit HP scaling:** `+2 Max HP` per Spirit point spent (slightly higher than `+1` in `Attributes_and_Grouth.md` so single-point upgrades feel tangible).
7. **Enemy HP re-baseline:** Rat (`14`), Goblin (`36`), Orc (`65`), Mad Blue Wolf (`150`) tuned to match `greatsword` (`baseDamage = 18`) instead of legacy `punch` (`5`).
8. **Armor Penetration units:** Use **flat subtraction** (`effDefense = max(0, defense - armorPenetration)`) consistently to match existing `weapon.lua` values (`greatsword.armorPenetration = 10`), with `gs_heavy_cleave` adding `math.floor(4 + Sen * 0.5)` flat armor penetration.
9. **Boss discovery cue:** At forest run start, log a subtle 8-direction hint in the combat log (e.g., `"You hear distant howling to the northeast..."`) pointing toward the Mad Blue Wolf's spawn quadrant.

---

## 7. Thorsby Village Scene (Delivered)

The first story village, Thorsby (`doc/Story/story.md` §1.3), is a fixed top-down scene reached from the forest and returned from the same way as the church.

### 7.1 Experience & Constraints

- **Entry / exit:** the forest generator adds a walkable trailhead `V` (`ForestPassage.placeVillageEntrance(mapData, enemySpawns, churchEntrance, playerSpawn)`) about **6 walking tiles (BFS) from the player spawn**, preferring open tiles, at Manhattan distance ≥ 4 from the church `E` and avoiding enemy spawns and the Boss clearing (it sits on the opening screen). Stepping on `V` loads Thorsby; its south path ends at `E`, which freezes the same forest snapshot contract as the church (map, actors, loot, boss references, explored fog, view range).
- **Scene:** 54×42 authored clearing (`src/data/thorsby.lua`: `rows`, `ground`, `objects`, `decals`, `fires`, `npcs`). 5 tents (1 large + 4 small), 1 animated campfire with additive glow, 10 villagers (Aumius, village chief, carpenter, blacksmith, 6 refugees), 4 burnt cottage ruins, charred trees, timber pile, camp supplies, well, broken fences, signpost, forest-edge trees, and the blacksmith's small dilapidated wooden hut (PixelLab Pro Flash, 64×74: sagging patched shingle roof, crooked plank door on a stone step, firewood lean-to, brick chimney with a thin smoke wisp) replacing the old anvil; the blacksmith stands in front of its door.
- **Look:** PixelLab-generated 16 px Wang ground (grass lower / mud upper; corner terrain from the cell above-left of each corner), dusk tint `0.76, 0.78, 0.88` on ground and props, 9-frame campfire strip at 9 fps, flickering warm ground glow, deterministic grass/stone decals.
- **No fog in the village:** a safe clearing shows the whole map (`FogOfWar.viewRange` temporarily the map size, restored on exit); the camera clamps the 32×18 frame inside the authored map so no void shows past its edge. Forest and church keep the 15×15 fog.
- **Villagers:** static entities with `Position + Solid + Renderable + Npc` (`src/components/npc.lua`), never `Actor`: they block movement, sort with actors via `getEntityPositions`, show name + title in the inspect panel when hovered, and take no turns. Leaving despawns them before restoring the forest snapshot.

### 7.2 Verification

- Headless: `tests/test_thorsby.lua` (map/ground/renderer agreement, exit + spawn connectivity, prop footprints, trailhead distance, village round-trip with stashed actors/loot/boss/villagers/fog).
- Isolated 2K smoke (`tests/run_isolated_smoke.sh`): after the church round trip, smoke walks the real `V` → Thorsby → `E` round trip, asserts villagers, full-map visibility, camera clamp and forest restoration, and saves `thorsby_entrance` + `thorsby_camp` captures.
- Smoke launcher compatibility: `private_xvfb_pids` recognises both `-auth FILE` and the newer xvfb-run `XAUTHORITY` environment, and a private `openbox` (when installed) is started inside the Xvfb display so SDL reports desktop fullscreen.
