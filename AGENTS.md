# Trogue 项目概览

## 开工与分工

本节对 cryptocho、Hoslow 及其 AI 助手同样适用；作者角色按任务变化，不永久分配目录。

- 先看 `git status --short --branch`、`git branch --show-current` 和 `git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}'`；保留现有改动，不切换另一作者分支或工作区。检查本地分支重叠可用 `base=$(git merge-base HEAD origin/Hoslow)`，再对比 `git diff --name-only "$base" HEAD` 与 `git diff --name-only "$base" origin/Hoslow`（反向协作换成 `origin/cryptocho`）。remote refs 可能过期；需更新时仅在获授权后用仓库凭据助手 fetch。只协调本次确实重叠的工作，不把无关历史路径算作冲突。
- 独立功能目录可并行；共享入口、公共 API、事件、布局或同一文件由本任务约定一位作者负责。依赖先说清消费者需要的字段、事件、时序和失败语义。共享资源、地图标记、UI 版式与快捷栏/背包槽位改动前搜索使用方；角色、树和物件按落脚锚点 Y 排序，视觉修改检查脚底、前后遮挡和尺度。

## 插件接入

新增区域在 `src/content/areas/<area>/plugin.lua`；`Content.discover()` 自动加载 `src/content/<group>/<name>/plugin.lua`（LÖVE source root 内为 `content/<group>/<name>/plugin.lua`），按路径排序。最小可用形状如下，场景 builder 返回 `mapData`、`spawn`、`objects`、`enemies`：

```lua
-- src/content/areas/oak_hollow/plugin.lua
return {
    id = "area.oak_hollow",
    areas = {
        oak_hollow = {
            name = "橡木洞地宫",
            travelCosts = {village = 120},
            isKnown = function(story) return story.phase == "camp" end,
            buildScene = buildScene,
            mapNode = {
                x = 812, y = 930, w = 336, h = 154,
                style = "landmark", icon = "map_oak_hollow",
            },
        },
    },
}
```

`travelCosts` 决定真实可走路线，`mapRoute` 仅是路线文案，`isKnown(story)` 控制地点可见/可选；`mapNode` 只提供布局，`StoryLayout` 从插件收集节点，无需另改节点列表。插件与内容 ID 必须唯一，依赖写入 `requires`。`areas`、`prototypes`、`weapons`、`items` 是静态表；`install(engine)` 注册 abilities/effects/buffs/abilityHooks，`systems` 是由 `RunSystems` 按 World 复制的模板。注册依赖放在 `install` 中，避免插件顶层引入回到 Content/消费者的 require 环。`src/story/` 中剧情阶段和文案仍是固定内容，不是动态 mod API。

- 技能树 `tree` 必填 `title`（非空字符串）、`skills`（非空连续数组，每项有全局唯一的技能 `id`）、`hotbar`（连续的能力 ID 数组，可为空）和 `layout`（`tab` 矩形含 `x/y/w/h`，`nodes` 按技能顺序各给一个 `x/y` 坐标）。`requires` 只能引用同树技能；`exclusiveWith` 可以跨树，但目标技能必须存在。装配错误会指出插件来源和字段。
- `install` 不得替换注册表，也不得删除、覆盖或原地修改已注册的能力、效果、Buff 或能力钩子，包括嵌套字段。扩展同一能力的钩子时，在 `requires` 中声明提供方依赖，用 `registerAbilityHooks` 提交保留原钩子、只增加新键的新表。注册提交的是静态定义模板，成功后引擎持有本局副本。回调如需读写运行时定义，须从当前引擎查找，不要捕获并使用注册时的输入表或模板。
- 区域 `interactions` 按场景可交互物件的 ID 查找。互动需有非空 `text`；不写 `choices` 时默认只有「离开」。受 2K 布局限制，`note` 至多两个选项，`inspect` 和 `dialogue` 至多三个（含 `close`）。自定义选项须为非空连续数组，每项有唯一 `id` 和非空 `label`，除 `close` 外都必须提供选项级 `onChoose(story, option)`。确认后先关闭原面板，再运行回调；`extra` 可为选项传值。主入口不会识别新增的指令类型；例如，给 ID 为 `cache` 的物件添加搜查选项，直接在剧情中打开结果并记录札记：

```lua
interactions = {
    cache = {
        text = "墙角有个上了锁的木箱。",
        choices = {{
            id = "search", label = "查看锁孔", extra = {result = "cache_clue"},
            onChoose = function(story, option) story:interact(option.result) end,
        }, {id = "close", label = "离开"}},
    },
    cache_clue = {
        text = "锁孔里卡着一片蓝蜡。",
        journal = {id = "cache-blue-wax", text = "木箱锁孔里留有蓝蜡。"},
    },
}
```

## 合并与交接

- 按可验证里程碑提交自己的完整改动，只推当前分支已核实的 upstream；不直推/合并到 main 或另一作者分支，不强推。遗留或归属不明改动保留并说明。交接写明改动边界、依赖、检查结果和未完成项。
- 整合 cryptocho 与 Hoslow 的工作后，运行双方新增的 `tests/test_*.lua`（`luajit tests/run_tests.lua` 自动按文件名发现），并沿正常路线离开/重进改动区域，检查地图、实体与迷雾快照；控制/UI 修改还要分别实测键盘和鼠标。启动游戏只用下方隔离 2K 烟测，视觉改动须原生全屏检查。
- `CHANGELOG.md` 是共享热点：沿用 `## [Unreleased]` 现有模块条目格式，不重排或覆盖旧内容；同一条目先协调编辑者，整合时保留双方内容。

## 项目目标

**Trogue** 是一个基于 LÖVE2D 引擎的传统 Roguelike 游戏。

---

## 架构分层

```
┌─────────────────────────────────────────┐
│         Gameplay Layer (玩法层)          │
│  能力定义、效果定义、Buff 定义、实体原型     │
│  关卡生成、AI 行为、技能系统              │
└─────────────────┬───────────────────────┘
┌─────────────────▼───────────────────────┐
│        Rule Pipeline Layer (规则层)      │
│  RuleEngine: 事件驱动能力/效果/Buff 处理   │
│  战斗流水线: Check → Pre → Exec → Post   │
└─────────────────┬───────────────────────┘
┌─────────────────▼───────────────────────┐
│               ECS Layer                 │
│  World/Entity/SpatialHash/EventBus      │
│  纯数据组件 (Stats/Position/Actor/...)   │
│  系统 (Input/Movement/Combat/AI/Turn/   │
│        Render/MapRenderer)              │
└─────────────────┬───────────────────────┘
┌─────────────────▼───────────────────────┐
│              Engine Layer               │
│  LÖVE2D、输入、渲染、资源                 │
└─────────────────────────────────────────┘
```

### Gameplay Layer (玩法层)

所有 Roguelike 玩法内容集中于此层：能力定义、效果定义、Buff 定义、实体原型、关卡生成。

当前插件内容位于 `src/content/`；遗留的 `src/data/definitions/` 与 `src/data/prototypes/` 仍含基础定义。按实际使用方选择扩展点，不要假设所有游戏内容都已迁入插件。

### Rule Pipeline Layer (规则层)

RuleEngine 是核心，通过事件驱动处理战斗逻辑：

```
[Action Request] → RuleEngine:tryUseAbility()
    ├── canUse() 检查 (冷却/资源/范围)
    ├── getValidTargets() 获取有效目标
    ├── 发射 DamageRequest/HealRequest → 效果处理
    └── 发射 AbilityUsed/AbilityUseFailed 事件 → UI 更新
```

事件模式：
- **Request → Process**: UI 发射 AbilityUse，RuleEngine 发射 DamageRequest 并处理
- **集中处理**: 每种效果类型只有一个处理器
- **Buff 生命周期**: BuffTickRequest 处理 DOT/HOT，BuffApplyRequest 处理应用

---

## 当前状态

| 层级 | 状态 | 说明 |
|------|------|------|
| Engine Layer | ✅ 完整 | LÖVE2D 11.x |
| ECS Layer | ✅ 完整 | 纯表实现，含 World/EventBus/SpatialHash/Prototype |
| Rule Pipeline Layer | ✅ MVP | RuleEngine 核心，能力/效果/Buff 系统 |
| Gameplay Layer | 🚧 开发中 | 程序化地图生成、更多能力/敌人/物品 |

---

## 技术栈与依赖

- **LÖVE2D** 11.x - 游戏引擎
- **Lua** 5.x - 脚本语言

---

## 源码结构

```
src/
├── main.lua              # LÖVE 入口，委托模式
├── config.lua             # 全局常量 (TILE_SIZE=16；固定绘制倍率见 ui/viewport.lua)
├── conf.lua               # LÖVE 窗口配置
├── core/
│   ├── ecs.lua           # World 类 (spawn/despawn/query)，SpatialHash 空间查询
│   ├── events.lua        # EventBus (priority/dirty flag 优化)
│   ├── rule_engine.lua   # 规则引擎 (能力/效果/Buff 处理)
│   ├── coordinates.lua   # 坐标系统 (tile↔world↔screen 转换，距离计算，A* 寻路)
│   ├── content.lua       # 插件内容发现、校验与目录构建
│   ├── terrain.lua       # 活动地图的地形/通行资源
│   └── run_systems.lua   # 系统模板实例化与依赖接线
├── components/
│   ├── position.lua      # 位置 {x, y}
│   ├── stats.lua         # 属性 {base, current, max, computed, modifiers} (hp/energy/strength/...)
│   ├── actor.lua        # 标记可行动实体
│   ├── player.lua       # 玩家标记
│   ├── ability.lua      # 能力集 (Set 结构)、冷却、资源
│   ├── buffs.lua        # Buff 列表管理
│   ├── renderable.lua   # 渲染信息 (tileIndex)
│   ├── solid.lua        # 固体标记 (不可通行)
│   ├── effect_tile.lua  # 地面效果 (毒/火/冰)
│   ├── weapon.lua       # 武器属性 (22字段，weaponId/weaponType/baseDamage/armorPenetration/physicalDamageBonus/critChance/hitRate/staggerRate/stunRate/knockbackRate/immobilizeRate/critDamageBonus/blockChance/blockPower/bleedChance/enchantDamage/limbDamage/magicDamage/burnChance/poisonChance/slowRate/chainChance/magicPenetration)
│   ├── position_tween.lua # 移动动画插值状态
│   ├── inventory.lua    # 背包网格 (10×8, slots/items)
│   ├── inventory_item.lua # 地面物品标记
│   ├── equipment.lua    # 装备槽 (main_hand/off_hand/armor/helmet)
│   └── npc.lua          # 村庄 NPC 标记 {id, name, title} (静态、和平、阻挡)
├── systems/
│   ├── input.lua        # 统一输入处理 (WASD+斜向/点击移动+A*/数字键选技能)
│   ├── movement.lua     # 移动系统 (碰撞检测)
│   ├── combat.lua       # 战斗系统 (碰撞伤害→发射 DamageRequest)
│   ├── ai.lua           # AI 系统 (使用 RuleEngine 释放技能)
│   ├── turn.lua         # 回合系统 (PlayerTurnEnd → 敌人行动 → TurnEnd)
│   ├── render.lua       # 渲染系统 (实体绘制/血条)
│   ├── map_renderer.lua # 地图渲染 (从 2D tile 数组渲染)
│   ├── weapon_system.lua # 武器属性查询
│   ├── tween_system.lua  # 移动动画插值 (outQuad easing)
│   ├── inventory_system.lua # 背包系统 (拾取/装备/使用/丢弃/掉落)
│   └── inventory_ui.lua     # 背包 UI (10×8 网格渲染+交互)
├── data/
│   ├── definitions/
│   │   ├── ability.lua  # 能力定义 (punch/heal/shield/fireball/passive_strength)
│   │   ├── effect.lua  # 效果定义 (damage/heal/buff)
│   │   ├── buff.lua    # Buff 定义 (shield/burning/strength)
│   │   ├── item.lua    # 物品定义 (grid尺寸/类型/掉落表)
│   │   └── weapon.lua  # 武器定义库 (22 种武器)
│   ├── prototypes/
│   │   └── entities.lua # 实体原型 (player/goblin/rat/orc/_item_placeholder)
│   └── thorsby.lua      # 索尔比村庄固定地图: rows/ground、物件脚印、散点、篝火与村民站位
├── content/
│   ├── areas/           # 区域插件（如 oak_hollow、bandit_camp）
│   ├── enemies/         # 敌人原型与能力安装
│   └── weapons/         # 武器、物品与技能树内容
├── utils/
│   ├── prototype.lua    # 原型管理器 (深拷贝/覆盖)
│   ├── map_generator.lua # 地图生成器 (forest 程序化; church / thorsby 固定场景)
│   ├── perlin.lua       # Perlin 噪声
│   ├── fbm.lua          # Fractional Brownian Motion
│   ├── poisson_disk.lua # Poisson 圆盘采样
│   ├── minheap.lua      # 最小堆 (A* 寻路用)
│   ├── autotile.lua     # AutoTile 4-bit bitmask + Quad 构建
│   └── tween.lua        # kikito/tween.lua (保留但未直接使用)
└── assets/              # 游戏资源 (瓦片图、图标、音效等)
```

---

## 回合与地形的权威来源

- `src/systems/turn.lua` 是玩家回合阶段、输入锁定和消耗的权威；Input 负责解释输入并请求动作，不另发第二份 `PlayerTurnEnd`。移动、能力与等待动作须沿用 TurnSystem 的现有动作/事件路径，避免多次消耗或重复推进回合。
- 活动地图的边界与通行规则属于 `src/core/terrain.lua` 管理的 World 地形资源；`MapRenderer` 绘制并消费该资源，不是玩法规则的唯一来源。新增移动、寻路、技能或 AI 判断时复用同一资源，勿复制一套阻挡规则。

---

## 场景与地图

- `game.currentMapType` 区分故事区域与 Thorsby 自由探索像素村。故事区域由 `src/story/` 与 `src/content/areas/*/plugin.lua` 中的区域内容共同驱动；Thorsby 固定地图数据在 `src/data/thorsby.lua`。
- `game.storyAreaStates[area]` 是区域快照；`StoryAreas.attach` 安装 `_captureArea` / `_restoreAreaEntities`。快照保存地图、植被变体、已探索格、实体及 `fogViewRange`；回到区域时按 `state.fogViewRange` 恢复迷雾。Thorsby 进入时将视野设为地图尺寸、相机夹在 32×18 画面内；森林默认视野半径为 7 格（15×15）；三圣一教堂作为单一室内场景进入时整间可见，由镜头移动查看。
- 森林 `V` 路牌用四方向步行距离选点，目标约离出生点 6 格，且离教堂入口至少 4 曼哈顿格；无合适点时会放宽距离窗口。Thorsby 地图 `E` 是出口。
- Thorsby 有物件锚点层与地面层 (`Thorsby.rows` / `Thorsby.ground`)；改动时两层及 `objects[ch].solid` 脚印应相互一致。Wang 地面按每个角左上格取地形，泥地为 upper，角位 NW/NE/SW/SE 使用 1/2/4/8；物件按底部中心锚定，与人物按落脚纵坐标排序。
- 故事模式下 Thorsby 内按 M 不打开故事地图（`openStoryMap` 直接返回 false，StoryView HUD 隐藏地图快捷键并显示「索尔比」标题）；`refreshStoryScene` 在 `thorsby` 时直接跳过，避免尝试把村庄当地图故事场景重建。
- 篝火：`Thorsby.fires` 位置在 `MapRenderer:drawVillage` 地面层叠加 `fire_glow.png`（additive、闪烁），篝火物件用 `campfire_sheet.png` 9 帧 `villageFireQuads` 按 9fps 播放；`villageFireFrame` 在每帧 `drawVillage` 内更新。
- 村民：`game:spawnVillageNpcs()` 按 `Thorsby.npcs` 生成 `Position + Solid + Renderable + Npc` 实体（**不是** `Actor`，不参与回合/AI/攻击/瞄准，`MovementSystem` 通过 Solid 阻挡）；`returnFromVillage` 离开前 despawn 村庄全部非玩家实体。`RenderSystem:getEntityPositions` 已纳入 `Npc`。
- 强盗营地插件在 `src/content/areas/bandit_camp/plugin.lua`，依赖 `bandits`，首访生成 3–4 名近战、1–2 名弓手及巴尔哈/巴伯之一；往返由区域快照保留。两名首领不设 `isBoss`，避免误触发狂怒蓝狼胜利/绘制专用逻辑。现有共用攻击是 `bandit_strike`；弓手另有 `bandit_bow_shot`（2–5 格、需视线、冷却 1）。巴尔哈的狠锤/强硕/节奏挥砍、巴伯的攻其不备/招架/灵敏等首领专属技能，以及首领掉落和村长随机任务尚未接入。
- 索尔比故事村（`story.area == "village"`，非旧 `thorsby` 自由探索图）的交互集中在 `src/story/scenes.lua`、`src/story/prologue.lua`、`src/ui/story_view.lua`、`src/ui/story_art.lua` 与 `src/main.lua`：水井物件 `well` 位于 (26,13)，`block(25,12,27,13)` 是其阻挡脚位，贴图 `src/assets/story/well.png`，`StoryArt` `scale.well = 3`。`Story:interact("well")` 记录 `wellLastDrinkMinutes` 并返回 `{type="drink_well", hp=4, energy=8}`；`main.lua:drinkStoryWell()` 用 `HealRequest`/`EnergyRestoreRequest` 结算并回写检视面板文字，`WELL_COOLDOWN_MINUTES = 240` 在 prologue 定义。`StoryView.pointInObject` 给水井整幅贴图与名牌都可点击热区，`inspectArt` 的 `well` context 绘制井图。
- 铁匠 `smith` 对话固定三项：`smith_buy` 打开 `kind="shop"` 面板（`SMITH_STOCK` 与 `openSmithShop` 在 prologue，`Story.openSmithShop` 必须保留在 `Story.create` 的方法拷贝表）；选择武器返回 `buy_weapon`，`game:purchaseStoryWeapon()` 校验后经 `InventorySystem:findFreeSlot/placeItem` 入包并扣 `story.gold`，失败（满包/金币不足）只刷新面板文案。`smith_forge` 进入 `smith_forge_refusal`（铁匠铺烧毁、物资匮乏而拒绝打造），`smith_forge_back` 与 `Story:back`（context 为 `smith_shop`/`smith_forge_refusal` 时）回铁匠主对话。商店五行选项与返回键由 `story_layout.lua` 的 `shop` 专用矩形排在对话暗带内（y ≥ 952）。
- 鼠标移动提示：`InputSystem:canMoveTo()`（带当前玩家位置/目标格的 A* 结果缓存）与 `InputSystem.moveMarker` 记录悬停/点击状态，`InputSystem:updateMoveMarker(dt)` 放在 `update` 最前（不受回合锁影响）；`StoryView.drawMoveHints(game, mouseX, mouseY, pointerBlocked)` 在 `main.lua` 的 `love.draw` 中、`game:drawUI()` 之前调用（世界之上、UI 之下）。`handleClick` 的可移动目标设 `kind="move"`、墙/不可达设 `blocked`，新点击或 `approachStoryObject` 清旧标记；提示在面板、瞄准、背包/角色面板、HUD 区域与过场阶段隐藏。移动反馈只画四角高亮/脉冲环/阻塞红框等图形，不绘制「点击移动」「移动中」「无法到达」等任何文字或浮标（由 `tests/test_village_services.lua` 的图形桩测试守住）。旧 `thorsby` 自由探索地图（`src/data/thorsby.lua`）本轮未改。
- 入口悬停边框：所有可进出的入口——橡木洞树洞入口 `oak_entrance`、商店室内出口 `interior_exit`、红林前哨可进入店铺门面（由 `RothenforstInteriors.areaForBuilding` 识别）——都必须使用 `StoryView.doorwayRect` 与 `StoryView.drawDoorwayHighlight`：鼠标移到门洞/大门贴图范围时，沿大门贴图边缘画深色外描边加 `P.focus` 彩色边框作为反馈，不写文字；`View.pointInObject` 的点击热区与 `doorwayRect` 保持一致，非交互的已打开石门不再命中。新增可进出入口时必须补充对应 `doorwayRect` 与点击/悬停测试。

---

## 开发命令

### 运行游戏
```bash
love src
```

### 2K 全屏与运行测试

- 唯一产品画布是原生 **2560×1440 全屏**。HUD 和模态面板按固定 2K 坐标设计；不保留 640 快速窗口、其余分辨率模式或小窗美术验收。地图用整数倍缩放，中文文字按 2K 屏幕坐标绘制，不随世界变换放大。
- 自动启动游戏只能走 `tests/run_isolated_smoke.sh`：使用干净环境和私有 Xvfb，确认虚拟屏为 2560×1440、认证隔离且 SDL 强制 X11 后才启动 LÖVE。不要在桌面会话直接执行 `love`（也不要直接调用 `love --help` 或 `--version`）。
```bash
tests/run_isolated_smoke.sh --artifacts-dir="$PWD/artifacts/.smoke-2k" --smoke
```

### 美术制作与独立评审

- 先由视觉设计师定原生 2K 的信息层级与固定版式，再由其亲自使用 PixelLab、`generate_image` 制作要采用的素材。生成结果随机，逐张检查实际大小、轮廓、透明边缘和画面中的对比度；不符合方向即退回或重新生成。
- 制作人实机定稿后，由未参与制作的视觉设计师检查原生全屏图和 1:1 局部。粗框抢焦点、槽位边沿不完整、头顶中文模糊、角色或战斗格被 UI 遮住都不能通过。截图与视觉审查不能由功能测试替代。

### Git 与交付

- 按可验证的功能或里程碑积极提交；不能把已完成的工作留在工作区或暂存区后宣告交付。
- 交付前提交本轮全部必要改动，并运行 `git status --porcelain=v1 --untracked-files=all`，确认输出为空；同时汇报相关提交号及验证结果。
- 不得靠新增忽略规则、暂存后不提交、隐藏变更或清除来源不明的文件来达成干净状态。发现非本轮且归属不明的变更时，保留并说明，不覆盖或擅自提交。

### CHANGELOG 格式规范
在 `## [Unreleased]` 下按功能模块组织变更，每个模块使用 `### 功能描述` 标题。

必填字段：`- 影响的文件:` 列出所有变更文件路径（用反引号包裹）。新的修改写在最前面。

常用子标题：
- `### Added` — 新增功能/文件
- `### Refactored` — 重构
- `### Bug Fixes` — 修复
- `### Architecture` — 架构决策
- `### Breaking Changes` — 破坏性变更

示例：
```markdown
### 坐标系统提取

- 影响的文件: `src/core/coordinates.lua` (新建), `src/systems/input.lua`
- 新建 `Coordinates` 模块，统一坐标计算逻辑
- 消除距离计算重复代码（曼哈顿距离分散在 4 处）
```

---

## 编码规范

### 组件：纯数据表，无 metatable/OOP
```lua
-- 正确
local Stats = { base = {}, current = {hp=10}, max = {hp=10} }

-- 错误
local Health = setmetatable({}, {__index = ...})
```

### 定义：工厂函数返回纯数据表
```lua
local function createAbilityDef(id, config)
    return { id = id, name = config.name, cost = config.cost or {}, cooldown = config.cooldown or 0 }
end
```

### 核心类：使用工厂函数，非 `:new()` + `__index`
```lua
-- 正确
local function createWorld() return { nextEntityId = 1, entities = {}, components = {} } end

-- 错误
local World = {}; World.__index = World; function World:new() ... end
```

### 系统：使用冒号方法语法（`self` 由 Lua 隐式传入）
```lua
local MySystem = { priority = 1, name = "MySystem" }
function MySystem:init(world) self.world = world end
function MySystem:update(world, dt) -- ...
```

### Coordinates 模块：纯函数，无 `self`
```lua
local function tileToWorld(tx, ty) return (tx - 1) * TILE_SIZE, (ty - 1) * TILE_SIZE end
```

### 严格禁止
- `setmetatable(obj, mt)` + `__index` OOP 模式
- 组件中写业务逻辑 (逻辑必须在 System 中)

### 坐标系统注意
- `config.lua` 定义 `Config.TILE_SIZE = 16`，这是权威值
- `coordinates.lua` 内部硬编码 `TILE_SIZE = 16`，两者需保持一致
- 瓦片坐标是 1-based (与 Lua 表索引一致)
- 源码与文本资源使用 UTF-8；保留中文内容，不要通过转码、BOM 或行尾批量改写制造无关差异。

### 回复风格
回复用户时总是使用中文，禁止使用 mermaid。

---

## 配置常量

| 常量 | 值 | 位置 | 说明 |
|------|-----|------|------|
| `TILE_SIZE` | 16 | `src/config.lua` | 像素每 tile |
| 世界整数缩放 | 5 | `src/ui/viewport.lua` | 每个 16 px 瓦片绘制为 80 px |
| `TILES_PER_ROW` | 8 | `src/config.lua` | 瓦片图布局 (每行 8 个 tile) |
| `MOVE_DURATION` | 0.12 | `src/config.lua` | 移动动画时长 (秒) |
| `window.width` | 2560 | `src/conf.lua` | 唯一产品宽度 |
| `window.height` | 1440 | `src/conf.lua` | 唯一产品高度 |
| `window.fullscreen` | true | `src/conf.lua` | 原生 2K 全屏 |

---

## 核心 API 参考

### World (`src/core/ecs.lua`)

```lua
local world = createWorld()
-- 实体管理
local entityId = world:spawn(components)              -- 创建实体，返回 ID
world:despawn(entityId, reason)                       -- 标记销毁 (延迟)
local list = world:processDespawns()                  -- 批量销毁，返回 {{id, reason},...}

-- 查询
local results = world:query({"Position", "Stats"})    -- 返回只读代理数组
local results = world:query({"Position"}, {includeDead=true})  -- 包含待销毁实体
local comp = world:getComponent(entityId, "Position") -- 获取组件
world:setComponent(entityId, "Position", data)        -- 设置组件 (自动更新 SpatialHash)
world:addComponent(entityId, "Solid", data)           -- 添加组件 (Position 自动注册)
world:removeComponent(entityId, "Solid")              -- 移除组件 (Position 自动注销)
local ok = world:hasComponent(entityId, "Position")   -- 检查组件存在

-- 系统管理
world:addSystem(system)                               -- 按 priority 插入排序，调用 init(world)
world:update(dt)                                      -- 按 priority 顺序调用各系统 update
local sys = world:getSystem("InputSystem")            -- 懒缓存查找 (首次 O(n), 后续 O(1))

-- 工具
local sh = world:getSpatialHash()                     -- 获取 SpatialHash 实例
local storage = world:getComponentStorage("Position") -- 获取组件存储表 (内部用)
```

查询结果使用只读代理 (metatable `__newindex=error`)，防止意外修改。在 ECS 层这是**唯一使用 metatable 的地方**。

### EventBus (`src/core/events.lua`)

```lua
local bus = createEventBus()
-- 注册/注销
local unsubscribe = bus:on("DamageRequest", handler, priority, targetId)  -- priority 越小越先执行
bus:off("DamageRequest", index)                      -- 按索引移除

-- 发射
bus:emit("TurnEnd", data)                            -- 广播给所有监听者
bus:emitTo(targetId, "DamageDealt", data)            -- 定向事件 (只发给匹配 targetId 的 handler)
bus:emitToMany({id1, id2}, "HealRequest", data)      -- 多目标事件

-- 工具
bus:clear() / bus:clearEvent("DamageRequest")
local n = bus:count("DamageRequest")
local childBus = bus:child()                         -- 创建子 EventBus (emit 同时调用自身和 parent)
```

Dirty flag 优化：`on()`/`off()` 设置 dirty 标记为 O(1)，`emit()` 时延迟重建排序列表。

### SpatialHash (`src/core/ecs.lua`)

```lua
sh:insert(entityId, x, y)
sh:remove(entityId, x, y)
sh:move(entityId, oldX, oldY, newX, newY)
local entities = sh:getAt(x, y, componentFilter, getComponentStorage)  -- 获取该位置的实体
local neighbors = sh:getNeighbors(x, y, radius)                         -- 获取附近实体
sh:clear()
```

World 的 `setComponent`/`addComponent`/`removeComponent` 对 Position 组件会自动同步 SpatialHash。

### Coordinates (`src/core/coordinates.lua`)

```lua
-- 坐标转换
local wx, wy = Coordinates.tileToWorld(tx, ty)           -- tile → 世界像素
local tx, ty = Coordinates.worldToTile(wx, wy)           -- 世界像素 → tile
local tx, ty = Coordinates.screenToTile(sx, sy, camX, camY, sw, sh, scale)
local px, py = Coordinates.tileToScreen(tx, ty, camX, camY, sw, sh, scale)

-- 距离计算
local d = Coordinates.manhattanDistance(x1, y1, x2, y2)  -- |dx| + |dy|
local d = Coordinates.chebyshevDistance(x1, y1, x2, y2)  -- max(|dx|, |dy|)
local d = Coordinates.euclideanDistance(x1, y1, x2, y2)  -- sqrt(dx² + dy²)
local inRange = Coordinates.isInRange(x1, y1, x2, y2, range)  -- 曼哈顿距离

-- 寻路 & 视野
local path = Coordinates.findPath(sx, sy, gx, gy, isPassable, getBlockingEntity)  -- A*, 返回 {x,y} 数组或 nil
local visible = Coordinates.hasLineOfSight(x1, y1, x2, y2, isSolid)  -- Bresenham 直线

-- 工具
local ok = Coordinates.isInBounds(tx, ty, mapW, mapH)   -- 1-based 边界检查
local neighbors = Coordinates.getNeighbors(tx, ty, mapW, mapH, diagonal)
```

---

## 组件完整定义

### 1. Position (`src/components/position.lua`)
```lua
{ x = tileX, y = tileY }  -- 1-based tile 坐标
```
World 的 setComponent/addComponent/removeComponent 会自动同步 SpatialHash。

### 2. Stats (`src/components/stats.lua`)
```lua
{
    base = { strength, agility, sensing, spirit, magic, tenacity },
    current = { hp, energy },
    max = { hp, energy },
    computed = {
        physicalDamageBonus=0, blockChance=0, blockPower=0,
        dodge=0, hitRate=0, handsPower=0,
        critChance=0.05, critMultiplier=1.5, fieldOfView=8,
        sanPower=0, naturalResistance=0, cooling=0,
        magicPower=0, magicDownFloat=0, magicCooling=0,
        magicUpFloat=0, counterChance=0, magicResistance=0,
        darkResistance=0, heroicChance=0, damageAbsorb=0,
        armorPenetration=0, damageReduction=0
    },
    modifiers = {},           -- {[buffId] = {computedField = value}}
    _baseComputed = {},       -- 内部快照 (computed 重算基准)
}
```

### 3. Actor (`src/components/actor.lua`)
```lua
{}  -- 纯标记组件。存在即表示该实体可行动 (用于 AI 目标选择、MovementSystem 碰撞检测)
```

### 4. Player (`src/components/player.lua`)
```lua
{ level, currentXP, nextLevelXP, attributePoints, skillPoints }
```

### 5. Ability (`src/components/ability.lua`)
```lua
{
    abilities = { [abilityId] = true, ... },  -- Set 结构，O(1) 查找
    cooldowns = { [abilityId] = remainingTurns, ... },
    energyRegen = 0,        -- 每回合能量恢复 (未使用)
    regenCounter = 0,
}
```

### 6. Buffs (`src/components/buffs.lua`)
```lua
{
    activeBuffs = {
        [buffId] = {
            id = buffId,
            duration = remainingTurns,
            stacks = currentStacks,
            source = sourceEntityId,    -- 谁施加的
            definition = buffDef,       -- BuffDefinition 引用
            permanent = false,
        },
        ...
    }
}
```

### 7. Renderable (`src/components/renderable.lua`)
```lua
{ tileIndex = 0 }  -- 通过原型覆盖传入，用于 enemy 渲染时从 tileset 选取 quad
```

### 8. Solid (`src/components/solid.lua`)
```lua
{}  -- 标记组件。存在即不可通行。
```

### 9. EffectTile (`src/components/effect_tile.lua`)
```lua
{ effectType, damage, duration, spreadChance, tickRate, owner }
```
预留组件，尚未在系统中使用。

### 10. Weapon (`src/components/weapon.lua`)
```lua
{
    weaponId   = "greatsword",  -- 指向武器定义 (weapon.lua)
    weaponType = "melee",        -- "melee" | "ranged" | "magic"
    baseDamage, armorPenetration, physicalDamageBonus,
    critChance, hitRate, staggerRate, stunRate, knockbackRate,
    immobilizeRate, critDamageBonus, blockChance, blockPower,
    bleedChance, enchantDamage, limbDamage, magicDamage,
    burnChance, poisonChance, slowRate, chainChance, magicPenetration,
}
```
 WeaponSystem 负责合并定义默认值 + 组件实例覆盖值（`getResolvedStats(entityId)`）。

### 11. PositionTween (`src/components/position_tween.lua`)
```lua
{ active, startX, startY, targetX, targetY, visualX, visualY, clock }
```
由 TweenSystem 管理插值。RenderSystem 优先使用 visualX/visualY 实现平滑移动。

### 12. Inventory (`src/components/inventory.lua`)
```lua
{
    gridCols = 10,  -- 背包列数
    gridRows = 8,   -- 背包行数
    slots    = {},  -- slots[row][col] = itemKey
    items    = {},  -- {[itemKey] = {itemId, row, col}}
    nextKey  = 1,   -- 自增 itemKey
}
```
网格背包纯数据组件。`slots` 记录每个格子的占用（指向 itemKey），`items` 存储物品数据及位置。装备中的物品 `row=0, col=0`。

### 13. InventoryItem (`src/components/inventory_item.lua`)
```lua
{ itemId = "weapon_shortsword" }
```
地面物品实体标记组件。存在即表示该实体为可拾取的地面物品。

### 14. Equipment (`src/components/equipment.lua`)
```lua
{
    slots = {
        main_hand = nil,  -- itemKey or nil
        off_hand  = nil,
        armor     = nil,
        helmet    = nil,
    },
}
```
装备槽纯数据组件。值指向 `Inventory.items` 中的 itemKey。

### 内部组件

- **ShouldDespawn** (`{reason}`)：`world:despawn()` 添加此标记，`processDespawns()` 批量移除。

---

## 系统优先级与职责

| Priority | 系统 | 文件 | 职责 |
|----------|------|------|------|
| 0 | **TweenSystem** | `tween_system.lua` | 每帧更新 PositionTween，outQuad 缓动 |
| 0 | **MapRenderer** | `map_renderer.lua` | 渲染地图 tile，消费 Terrain 提供的活动地形 |
| 0 | **TurnSystem** | `turn.lua` | 回合状态机 (inputAllowed + currentPhase) |
| 0 | **InputSystem** | `input.lua` | 键盘/鼠标输入，A* 寻路，技能瞄准 |
| 0 | **FogOfWar** | `fog_of_war.lua` | 探索记录与可见性 |
| 1 | **MovementSystem** | `movement.lua` | 碰撞检测 + 位置更新 + tween 启动 |
| 2 | **CombatSystem** | `combat.lua` | 目前占位；能力效果由 RuleEngine 处理 |
| 2 | **InventorySystem** | `inventory_system.lua` | 背包操作 (拾取/装备/使用/丢弃/掉落) |
| 3 | **AISystem** | `ai.lua` | 敌方 AI；按当前行动/回合事件执行 |
| 4 | **RenderSystem** | `render.lua` | 实体绘制 + 血条 + 瞄准预览 + 地面物品 |
| 5 | **WeaponSystem** | `weapon_system.lua` | Weapon 组件查询 (getBaseDamage 等) |

`main.lua` 调用 `RunSystems.installContent(ruleEngine, catalog)` 安装内容，再调用 `RunSystems.installSystems(world, ruleEngine, catalog, renderers, copyTable)`；后者按系统名返回实例表，每个 World 复制一份模板。它连接 InputSystem→TurnSystem/RuleEngine，以及 MovementSystem、InventorySystem、AISystem→RuleEngine。插件的 `systems` 模板也由此加入。

---

## 能力/效果/Buff 定义结构

### AbilityDefinition (`src/data/definitions/ability.lua`)
```lua
{
    id, name, description,
    mode = "activated" | "sustained" | "passive",
    cooldown = 0,              -- 回合数
    minCooldown = 0,
    cost = {},                 -- {energy = N, hp = N}
    targetType = "single" | "self" | "area" | "line" | "cone",
    range = 1,                 -- 遗留字段 (rangeFunc 优先)
    radius = 0,                -- 遗留字段
    effects = {},              -- [effectId, ...]
    icon = nil,                -- 技能栏图标路径
    castTime = 0,
    tags = {},
    passiveBuff = nil,         -- passive 模式的 buff ID
    rangeFunc = nil,           -- (sx, sy, tx, ty, mapW, mapH) → {{x,y},...}  瞄准范围（UI 预览）
    effectAreaFunc = nil,      -- (sx, sy, tx, ty, mapW, mapH) → {{x,y},...}  实际影响区域
}
```

### EffectDefinition (`src/data/definitions/effect.lua`)
```lua
{
    id, name, description,
    type = "damage" | "heal" | "buff" | "debuff" | "knockback",
    value = 0,                 -- 基础数值 (valueFormula 优先)
    valueScale = {},
    valueFormula = nil,        -- {basePercent, statScaling{{stat, multiplier}}, flatBonus}
    damageType = "physical" | "fire" | "ice" | "lightning" | "poison" | "arcane",
    buffId = nil,              -- type=buff/debuff 时指定 buff ID
    duration = 0,              -- type=buff/debuff 时指定持续回合
    tags = {},
    chance = nil,              -- 固定概率 0~1 (chanceFormula 优先)
    chanceFormula = nil,       -- {basePercent, statScaling{{stat, multiplier}}}
}
```

### BuffDefinition (`src/data/definitions/buff.lua`)
```lua
{
    id, name, description,
    type = "buff" | "debuff" | "dot" | "hot" | "shield",
    stackType = "replace" | "stack" | "refresh",
    maxStack = 1,
    statModifiers = {},         -- {computedField = value}
    tickEffect = nil,           -- 每回合触发的 effect ID (DOT/HOT)
    immunityTag = nil,
    icon = nil,
    color = {1, 1, 1, 1},
}
```

### 内置内容清单

**能力 (5 个)**: punch, heal, shield, fireball, passive_strength
**效果 (8 个)**: damage_physical, damage_fire, heal_minor, buff_shield, burn, burn_damage, opportunity_attack, knockback_1
**Buff (4 个)**: shield (SHIELD, damageAbsorb=10), burning (DOT, tickEffect=burn_damage), strength (BUFF, physicalDamageBonus=3), passive_strength_buff (BUFF, physicalDamageBonus=3)

---

## 关键设计模式

### 1. 延迟销毁 (Deferred Despawn)
`world:despawn(id, reason)` 只添加 ShouldDespawn 组件，不立即移除实体。`world:processDespawns()` 在回合结束时批量销毁，并返回被销毁实体列表供外部处理。

### 2. Dirty Flag 优化 (EventBus)
`bus:on()`/`bus:off()` O(1) 标记 dirty，`bus:emit()` 延迟重建排序列表。适合高频注册/低频发射的场景。

### 3. 懒缓存 (Lazy Cache)
`world:getSystem(name)` 首次遍历 O(n) 并缓存结果，后续调用 O(1)。RuleEngine 内部也懒初始化 `_weaponSystem`/`_mapRenderer`/`_inputSystem` 等引用。

### 4. Set-based 能力查找
`Ability.abilities` 是 `{[id]=true}` Set 结构，O(1) 检查能力是否存在。

### 5. 最小组件集查询
`world:query()` 选择最小数量的组件集进行迭代，减少遍历开销。

### 6. 只读代理
query 结果返回带 `__newindex=error` metatable 的代理表，防止系统代码意外修改组件数据。ECS 层唯一使用 metatable 的地方。

### 7. RangeFunc / EffectAreaFunc 分离
每个能力定义内联 `rangeFunc(sx, sy, tx, ty, mapW, mapH)` 和 `effectAreaFunc(sx, sy, tx, ty, mapW, mapH)`：
- `rangeFunc`：瞄准 UI 中显示的可选范围，用于鼠标悬停预览和点击合法性校验
- `effectAreaFunc`：技能实际释放时影响的 tile 集合，用于 `_ruleEngineApplyAbility` 确定目标
两者分离使瞄准范围（如 fireball 5 格施法距离）和效果范围（如 fireball 2 格爆炸半径）可以独立定义。

### 8. 公式求值系统
```
damage = weaponBaseDamage * basePercent
       + sum(stats.base[stat] * multiplier)  -- 每个 statScaling 条目
       + flatBonus
       + WeaponSystem:getPhysicalDamageBonus()
-- 结果 math.floor()
```

### 9. Computed 属性重算
修改 modifiers 后调用 `_ruleEngineRecalcComputed()`：重置 computed 到 `_baseComputed` 快照，遍历所有 modifiers 累加对应字段。不存在于 computed 中的字段会被跳过 (防御性)。

### 10. 事件驱动 Request → Process
Input/AI 发射请求事件 (AbilityUse/AbilityUseFailed)，RuleEngine 消费并发射处理事件 (DamageRequest/DamageDealt)。核心循环不包含直接函数调用。

### 11. 击退流水线 (Knockback Pipeline)
Knockback 效果通过 `KnockbackRequest` → `KnockbackApplied` 事件链处理：
- `_ruleEngineApplyEffect` 检测 KNOCKBACK 类型，发射 `KnockbackRequest`
- `_ruleEngineProcessKnockback` 处理击退：沿远离 source 方向逐格推进，遇墙壁/实体/边界停止
- 位移后同步更新 Position + SpatialHash + Tween 动画
- 发射 `KnockbackApplied` 事件通知 UI / 其他系统

### 12. 趁手打击流水线 (Opportunity Attack Pipeline)
玩家移出敌人邻格时，敌人概率性发动免费攻击：
- `MoveSucceeded` / `KnockbackApplied` → `MovementSystem` 检查旧位置邻格敌人是否不再相邻
- 满足条件则发射 `OpportunityAttack`（包含 attacker/target/fromX/Y/toX/Y）
- `RuleEngine` 监听 `OpportunityAttack`（priority=0），调用 `_ruleEngineApplyEffect("opportunity_attack", attacker, target)`
- 效果自带 `chance=0.5` 概率判定和 `valueFormula` 伤害公式，复用 `DamageRequest` → `DamageDealt` 完整管道
- 事件发生在 `PlayerTurnEnd` 之前，确保敌方回合开始前完成所有趁手打击判定

---

## 程序化地图生成管道

```
Perlin Noise → FBM (多倍频叠加) → 归一化到 [0,1] 密度图
    → PoissonDisk.sampleWithDensity (基于密度的采样)
    → 字符数组 ('.' = floor, '^' = tree/wall)
    → 敌人放置: 从距离中心 enemySpawnMinDist 外的地板 tile 中按 enemyDensity 随机选取,
      按权重分配类型 (goblin:5/14, rat:6/14, orc:3/14)
      返回 mapData + enemySpawns ({x,y,type} 数组)
```

Forest 地图参数 (main.lua):
```lua
MapGenerator.generateMap("forest", 60, 60, {
    treeMinDist = 2.0, densityThreshold = 0.5,
    fbmOctaves = 6, fbmPersistence = 0.5, fbmScale = 4.0,
    poissonMaxAttempts = 5, poissonSeed = nil,
    enemySpawnMinDist = 8, enemyDensity = 0.008
})
```

玩家生成在距离地图中心 (30,30) 最近的 floor tile。

---

## 已知注意点

1. **SpatialHash 自动同步**: `world:setComponent("Position", ...)` 会自动更新 SpatialHash，不需要手动管理
2. **Despawn 非即时**: `despawn()` 只是标记，需调用 `processDespawns()` 才真正销毁
3. **Query 只读**: `world:query()` 返回的是只读代理，不能直接修改结果中的组件数据
4. **Buff duration 语义**: duration=3 表示 4 次 tick (duration 3,2,1,0)，递减至 -1 时移除
5. **Permanent buff**: duration=-1 的 buff 不会被 tick 系统处理，不会自动移除
6. **被动能力**: mode=PASSIVE 的能力不通过 tryUseAbility，而是在实体生成后通过 `applyPassiveAbilities()` 施加 permanent buff
7. **能力消耗先于效果**: tryUseAbility 先扣除资源和设冷却，再执行效果。即使没有有效目标，资源也已消耗。
8. **TILE_SIZE 同步**: `config.lua` (Config.TILE_SIZE) 和 `coordinates.lua` (局部 TILE_SIZE) 都硬编码为 16，修改时需同步
9. **Component 添加**: `addComponent("Position")` 自动注册 SpatialHash；`removeComponent("Position")` 自动注销
10. **System enable/disable**: 设置 `system.enabled = false` 可跳过该系统的 update 调用
11. **村庄细节**：村庄村民是 `Solid + Npc + Renderable`，绝不要加 `Actor`（会被当敌人攻击/参与 AI）；`Thorsby.rows` 里的物件锚点不决定地面，加载时按 `Thorsby.ground` 取地形，改地图时两层一起改（`/tmp` 之外的生成脚本不入库，直接编辑 `src/data/thorsby.lua` 即可）；村庄物件坐标 `(x - 0.5) * TILE_SIZE - w / 2, y * TILE_SIZE - h`，脚印偏移相对锚点格。
12. **中文 IME 兼容**: 中文输入法可能拦截字母键（如 `i`/`p`），导致 `love.keypressed` 和 `love.keyboard.isDown` 无法检测。背包开关（Tab）/拾取（P）在 `love.update` 中使用 `love.keyboard.isDown` 轮询，英文键盘模式下可正常工作
13. **pixellab 使用说明**： 当询问使用pixellab时，应当访问 "https://api.pixellab.ai/mcp/docs" 知晓pixellab工具如何使用
14. **序章开场过场**：`src/story/intro_cutscene.lua` 是纯时间线/相机/击杀节点数据，`src/ui/story_cutscene.lua` 负责世界层编排与屏幕层遮幅/题字；`storyIntro.phase` 仍为 `dispatch → ready`（ready 后 `dialogueT` 驱动逐字与遮幅收起），过场中 `worldScale` 乘以 `IntroCutscene.zoomScale(game)`，序章对话面板（intro）全屏可点击继续。改动过场时长/关键帧后记得重跑 `tests/test_intro_cutscene.lua` 与隔离烟测（烟测等待 ready 后 1.2 秒截图）