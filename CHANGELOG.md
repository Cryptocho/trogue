# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

### 响应式键鼠移动

- 影响的文件: `CHANGELOG.md`, `src/components/position_tween.lua`, `src/config.lua`, `src/core/coordinates.lua`, `src/main.lua`, `src/runtime/input.lua`, `src/runtime/input/keyboard.lua`, `src/runtime/input/pointer.lua`, `src/systems/input.lua`, `src/systems/input/key_buffer.lua`, `src/systems/input/navigation.lua`, `src/systems/movement.lua`, `src/systems/tween_system.lua`, `tests/test_auto_navigation.lua`, `tests/test_controls.lua`, `tests/test_movement_input.lua`, `tests/test_overworld_runtime.lua`
- 将方向键的重叠斜向组合窗口缩至 60 ms；短按立即保留，忽略 OS 重复。按住时在回合与动画允许后以约 150 ms 间隔续步；探索中的回合锁最多暂存一个新短按。
- 可见敌人或角色占格、释放、碰撞、陷阱、击退、界面切换、失焦及鼠标接管都会阻止过期续步或额外攻击。
- 玩家最短路径优先减少转向，再减少多余斜步；普通步行使用独立的 `WALK_DURATION`（150 ms）线性动画与续步节奏，其他位移保留原 `MOVE_DURATION`（120 ms）和缓动。

### 修复入口名牌的悬停与点击反馈

- 影响的文件: `src/ui/story_object_view.lua`、`tests/test_story_object_view.lua`、`AGENTS.md`
- 入口名牌继续显示，但其区域不再触发悬停箭头；入口悬停和点击统一以门洞贴图热区为准。同步更新 `AGENTS.md` 中的 `StoryObjectView` API 引用，移除直接启动 LÖVE 的命令，保留隔离运行指引。

### 修复橡木洞隐藏石门初始显示为墙壁缺口

- 影响的文件: `CHANGELOG.md`, `src/assets/story/oak_ground.png`, `src/assets/story/oak_seal_wall.png`, `src/content/areas/oak_hollow/plugin.lua`, `src/runtime/area_map.lua`, `src/systems/fog_of_war.lua`, `src/ui/story_art.lua`, `tests/test_oak_hollow.lua`, `tests/test_overworld_art.lua`
- 保留上游石墙补缺意图，同时避免把墙面烘焙在常驻地面图层：`hiddenGround` 只在暗门隐藏时覆盖石墙缺口，探查、开门动画及最终淡化门框阶段均撤下补片，不会遮住门后通道；门后石室在门开启前仍由迷雾遮蔽。

### 合并 cryptocho 开发目录与 main 支线改动

- 影响的文件: `CHANGELOG.md`, `AGENTS.md`, `.gitignore`, `CONTRIBUTING.md`, `src/main.lua`, `src/components/ability.lua`, `src/content/areas/oak_hollow/plugin.lua`, `src/core/rules/ability.lua`, `src/core/story_areas.lua`, `src/data/definitions/ability.lua`, `src/data/definitions/effect.lua`, `src/data/prototypes/entities.lua`, `src/data/skill_trees.lua`, `src/story/starter_loadout.lua`, `src/story/prologue.lua`, `src/runtime/area_map.lua`, `src/runtime/area_state.lua`, `src/runtime/church_scene.lua`, `src/runtime/draw.lua`, `src/runtime/events.lua`, `src/runtime/input/keyboard.lua`, `src/runtime/scene_population.lua`, `src/runtime/story_commands.lua`, `src/runtime/story_interaction.lua`, `src/runtime/story_runtime.lua`, `src/systems/input.lua`, `src/systems/input/key_buffer.lua`, `src/systems/input/navigation.lua`, `src/systems/input/targeting.lua`, `src/systems/render.lua`, `src/ui/names.lua`, `src/ui/story_art.lua`, `src/ui/story_object_view.lua`, `src/ui/story_view.lua`, `tests/test_equipment.lua`, `tests/test_story_view.lua`
- 合并 `origin/cryptocho` 的运行时/剧情/战斗拆分、自包含区域互动、F1 场景目录与离线音效配音，同时保留 `main` 的教堂壁画、橡木洞石门/神造物/探查技能/入口悬停改动。
- 将探查技能接入新的规则与运行时：底部 8/9 号技能栏施放，无冷却无消耗，按当前迷雾视野揭示陷阱与带 `searchReveal` 的隐藏物件；橡木洞石门攻击、卷轴使用、区域遮蔽与神造物 `FootprintBlocker` 生命周期适配到拆分后的运行时与快照恢复。
- 入口悬停边框与点击热区统一由 `src/ui/story_object_view.lua` 提供，`StoryView` 保留 `doorwayRect`/`pickObject`/`drawDoorwayHighlight` 接口；保留 `AGENTS.md` 协作说明并引入 `CONTRIBUTING.md`。

### 修复橡木洞石门后石室提前可见与场地假通道缺口

- 影响的文件: `CHANGELOG.md`, `src/systems/fog_of_war.lua`, `src/main.lua`, `src/assets/story/oak_ground.png`, `tests/test_oak_hollow.lua`
- `FogOfWar` 新增可配置的隐藏矩形区域：橡木洞石门未打开前，门后走廊与神造物石室（石门以北）既不参与当前视野也不写入已探索记录，避免方形迷雾半径隔墙照出隐藏区域；石门开启并刷新场景后解除遮蔽。
- 修复 `oak_ground.png` 中神造物石室左侧墙面残留的旧通道手绘缺口（地图数据本为墙体的假通道），用对称的右侧石墙砖块补齐，使石室除通往石门的南侧走廊外完全封闭。
- 补充测试验证石门关闭时门后走廊/石室不可见且不记为已探索，开门后恢复可见，进入石室可正常探索神造物大厅。

### 补充暗门伪装配置的回归测试

- 影响的文件: `CHANGELOG.md`, `tests/test_story_object_view.lua`
- 检查橡木洞暗门的显示配置引用石墙伪装素材 `oak_seal_wall`。

### 修复橡木洞暗门的伪装与遮挡

- 影响的文件: `CHANGELOG.md`, `src/assets/story/oak_seal_wall.png` (新建), `src/content/areas/oak_hollow/plugin.lua`, `src/ui/story_art.lua`, `tests/test_overworld_art.lua`
- 暗门在探查前与周围石墙连成一体；探查揭示石门时撤下伪装。石墙伪装与地面一同受迷雾遮蔽。
- 保留九帧开门动画与最终敞开的门框；角色在门后时，门框和动画沿用前景遮挡淡化，避免挡住角色。

### 按模块合入橡木洞、探查与教堂更新

- 影响的文件:
  - 文档：`CHANGELOG.md`, `CONTRIBUTING.md`, `SPEC.md`, `doc/Story/story.md`
  - 地点、剧情与场景：`src/content/areas/oak_hollow/plugin.lua`, `src/core/story_areas.lua`, `src/runtime/area_state.lua`, `src/runtime/area_transitions.lua`, `src/runtime/church_scene.lua`, `src/runtime/events.lua`, `src/runtime/scene_population.lua`, `src/runtime/story_commands.lua`, `src/runtime/story_interaction.lua`, `src/runtime/story_object_actions.lua` (新建), `src/runtime/story_runtime.lua`, `src/story/oak_hollow.lua` (新建), `src/story/overworld.lua`, `src/story/prologue.lua`, `src/story/rothenforst_interiors.lua`
  - 行动、战斗与装备：`src/content/weapons/dagger/rules.lua`, `src/content/weapons/greatsword/rules.lua`, `src/core/occupancy.lua`, `src/core/rules/ability.lua`, `src/core/rules/movement.lua`, `src/core/story_controls.lua`, `src/data/definitions/ability.lua`, `src/data/definitions/effect.lua`, `src/data/skill_trees.lua`, `src/runtime/input/keyboard.lua`, `src/runtime/input/pointer.lua`, `src/story/starter_loadout.lua`, `src/systems/ai.lua`, `src/systems/input.lua`, `src/systems/input/key_buffer.lua`, `src/systems/input/navigation.lua`, `src/systems/input/targeting.lua`, `src/systems/inventory_system.lua`, `src/systems/inventory_ui.lua`, `src/systems/movement.lua`
  - 地图与界面：`src/runtime/draw.lua`, `src/systems/render.lua`, `src/ui/layout_2k.lua`, `src/ui/names.lua`, `src/ui/skin.lua`, `src/ui/story_art.lua`, `src/ui/story_church.lua`, `src/ui/story_layout.lua`, `src/ui/story_object_view.lua`, `src/ui/story_view.lua`
  - 素材：`src/assets/church/mural_father.png`, `src/assets/church/mural_son.png`, `src/assets/church/mural_spirit.png`, `src/assets/church/nave.png`, `src/assets/church/stained_glass.png`, `src/assets/icons/ground/item_oak_seal_scroll.png` (新建), `src/assets/icons/item_oak_seal_scroll.png` (新建), `src/assets/icons/skill_search.png` (新建), `src/assets/sprites/oak_godwork.png` (新建), `src/assets/story/oak_door_open.png` (新建), `src/assets/story/oak_ground.png`, `src/assets/story/oak_search.png` (删除)
  - 测试：`tests/test_church_scene.lua`, `tests/test_combat.lua`, `tests/test_controls.lua`, `tests/test_equipment.lua`, `tests/test_greatsword.lua`, `tests/test_hud_art.lua`, `tests/test_icon_registry.lua`, `tests/test_layout_2k.lua`, `tests/test_oak_hollow.lua`, `tests/test_overworld_art.lua`, `tests/test_overworld_runtime.lua`, `tests/test_progression.lua`, `tests/test_runtime_search.lua`, `tests/test_skill_trees.lua`, `tests/test_sprite_render.lua`, `tests/test_story_areas.lua`, `tests/test_story_object_view.lua`, `tests/test_story_view.lua`, `tests/test_weapon_skills.lua`
- 橡木洞插件和专属剧情模块负责返程、阿曼达卷轴与石门状态；通用运行时处理物件动作和背包使用。可攻击石门或用卷轴破封，动画结束后门格放行；往返保留开启进度。神造物四格均能阻挡、被瞄准和受击，恢复场景时重建占格，死亡后清除占格。
- 探查走通用技能与回合流程，只揭示当前视野中的隐藏线索和陷阱；底部热栏支持键鼠操作，移除旧的游戏内 R 探查。门洞点击与悬停使用同一热区，不响应隐藏、不可见或不再可互动的门；教堂的新壁画与祭坛镜头由教堂展示模块接入。

### F1 快速验证新增 11 个场景

- 影响的文件: `CHANGELOG.md`, `src/dev_scenarios.lua`, `src/dev_scenarios/interiors.lua` (新建), `src/dev_scenarios/oak_hollow.lua` (新建), `src/dev_scenarios/search.lua` (新建), `tests/test_dev_overlay.lua`
- 将「快速验证」放在 F1 目录顶部：直接查看祭坛壁画、红林铁匠铺门阶、阿曼达卷轴领取，练习空手／大剑／匕首探查，或体验石门的普通命中与最后一击、卷轴破封、树洞返程和神造物四格占位。
- 保留原有 19 个预设，让旧橡木洞预设跟随扩展后的地图与新探查技能更新落点和说明。覆盖全部 30 个预设的启动，并通过实际键鼠回调验证新增功能。

### 让区域互动独立于公共入口

- 影响的文件:
  - 文档：`CHANGELOG.md`, `CONTRIBUTING.md`
  - 入口与区域运行时：`src/main.lua`, `src/runtime/area_map.lua` (新建), `src/runtime/area_state.lua` (新建), `src/runtime/area_transitions.lua`, `src/runtime/church_scene.lua` (新建), `src/runtime/interior_transitions.lua` (新建), `src/runtime/overworld_area.lua` (新建), `src/runtime/overworld_walking.lua` (新建), `src/runtime/run_setup.lua`, `src/runtime/scene_discovery.lua` (新建), `src/runtime/scene_population.lua` (新建), `src/runtime/story_commands.lua`, `src/runtime/story_interaction.lua`, `src/runtime/transition_cleanup.lua` (新建), `src/runtime/update.lua`
  - 剧情与区域内容：`src/content/areas/oak_hollow/plugin.lua`, `src/core/story_areas.lua`, `src/story/areas.lua`, `src/story/forest.lua`, `src/story/prologue.lua`, `src/story/prologue_invitation.lua` (新建), `src/story/prologue_travel.lua` (新建), `src/story/prologue_village.lua` (新建), `src/story/road_services.lua`, `src/story/scenes.lua`, `src/story/timber.lua`
  - 输入：`src/runtime/input.lua`, `src/runtime/input/keyboard.lua` (新建), `src/runtime/input/pointer.lua` (新建), `src/systems/input.lua`, `src/systems/input/actions.lua` (新建), `src/systems/input/key_buffer.lua` (新建), `src/systems/input/navigation.lua` (新建), `src/systems/input/targeting.lua` (新建)
  - 地图与界面：`src/runtime/draw.lua`, `src/systems/map_renderer.lua`, `src/systems/map_renderer/church.lua` (新建), `src/systems/map_renderer/common.lua` (新建), `src/systems/map_renderer/drawing.lua` (新建), `src/systems/map_renderer/forest.lua` (新建), `src/systems/map_renderer/village.lua` (新建), `src/ui/story_art.lua`, `src/ui/story_atlas_view.lua` (新建), `src/ui/story_church.lua`, `src/ui/story_draw.lua` (新建), `src/ui/story_object_view.lua` (新建), `src/ui/story_view.lua`
  - 测试：`tests/test_area_plugins.lua`, `tests/test_auto_navigation.lua`, `tests/test_boss_spawn.lua`, `tests/test_church_scene.lua`, `tests/test_controls.lua`, `tests/test_forest_generation.lua`, `tests/test_forest_visuals.lua`, `tests/test_overworld_art.lua`, `tests/test_overworld_land.lua`, `tests/test_overworld_runtime.lua`, `tests/test_player_facing.lua`, `tests/test_preflight.lua`, `tests/test_run_lifecycle.lua`, `tests/test_runtime_search.lua` (新建), `tests/test_story_object_view.lua` (新建), `tests/test_story_view.lua`, `tests/test_thorsby.lua`, `tests/test_village_services.lua`
- 橡木洞的物件贴图、点击范围、探查线索、检视配图和互动结算由区域插件提供。探查按物件定义揭示隐藏线索，名称牌和点击会考虑可见性；不同区域可各自使用同名物件和选项。
- 分开区域切换、场景填充与快照、徒步、剧情流程、键鼠输入和地图绘制，减少入口中的共享状态和地点特判，沿用现有往返恢复与面板交互。
- 贡献指南用两个区域并行开发的例子说明如何各自放素材、剧情、规则和测试，及如何合并变更记录。

### 拆分运行时、剧情与战斗内容

- 影响的文件:
  - 文档：`.gitignore`, `CHANGELOG.md`, `CONTRIBUTING.md` (新建)
  - 入口与运行时：`src/main.lua`, `src/dev_scenarios.lua`, `src/runtime/area_transitions.lua` (新建), `src/runtime/draw.lua` (新建), `src/runtime/events.lua` (新建), `src/runtime/game_state.lua` (新建), `src/runtime/input.lua` (新建), `src/runtime/run_setup.lua` (新建), `src/runtime/story_commands.lua` (新建), `src/runtime/story_interaction.lua` (新建), `src/runtime/story_runtime.lua` (新建), `src/runtime/update.lua` (新建)
  - 剧情与区域：`src/core/story_areas.lua`, `src/story/areas.lua` (新建), `src/story/audio.lua`, `src/story/common.lua` (新建), `src/story/forest.lua` (新建), `src/story/prologue.lua`, `src/story/starter_loadout.lua` (新建), `src/story/timber.lua` (新建), `src/content/areas/oak_hollow/plugin.lua`
  - 规则与数据：`src/components/ability.lua`, `src/core/ability_geometry.lua` (新建), `src/core/progression.lua`, `src/core/rule_engine.lua`, `src/core/rules/ability.lua` (新建), `src/core/rules/buffs.lua` (新建), `src/core/rules/combat.lua` (新建), `src/core/rules/movement.lua` (新建), `src/core/run_lifecycle.lua`, `src/data/definitions/ability.lua`, `src/data/definitions/buff.lua`, `src/data/definitions/effect.lua`, `src/data/prototypes/entities.lua`, `src/systems/inventory_system.lua`
  - 武器与敌人：`src/content/enemies/bandits/abilities.lua` (新建), `src/content/enemies/bandits/plugin.lua`, `src/content/enemies/wolves/abilities.lua` (新建), `src/content/enemies/wolves/plugin.lua`, `src/content/weapons/dagger/definitions.lua` (新建), `src/content/weapons/dagger/plugin.lua`, `src/content/weapons/dagger/presentation.lua` (新建), `src/content/weapons/dagger/rules.lua` (新建), `src/content/weapons/greatsword/definitions.lua` (新建), `src/content/weapons/greatsword/plugin.lua`, `src/content/weapons/greatsword/presentation.lua` (新建), `src/content/weapons/greatsword/rules.lua` (新建), `src/core/bandit_abilities.lua` (删除), `src/core/dagger.lua` (删除), `src/core/greatsword.lua` (删除), `src/core/wolf_abilities.lua` (删除)
  - 表现：`src/systems/combat_feedback.lua`, `src/systems/render.lua`, `src/ui/content_presentation.lua` (新建), `src/ui/game_hud.lua`, `src/ui/names.lua`, `src/ui/story_art.lua`, `src/ui/story_view.lua`
  - 测试：`tests/test_area_plugins.lua`, `tests/test_bandit_camp.lua`, `tests/test_combat.lua`, `tests/test_combat_feedback.lua`, `tests/test_combat_plugins.lua`, `tests/test_content.lua`, `tests/test_controls.lua`, `tests/test_dev_overlay.lua`, `tests/test_equipment.lua`, `tests/test_escape_exit.lua`, `tests/test_greatsword.lua`, `tests/test_hud_art.lua`, `tests/test_icon_registry.lua`, `tests/test_inventory_view.lua`, `tests/test_layout_2k.lua`, `tests/test_oak_hollow.lua`, `tests/test_overworld_runtime.lua`, `tests/test_overworld_story.lua`, `tests/test_progression.lua`, `tests/test_prologue.lua`, `tests/test_run_lifecycle.lua`, `tests/test_runtime_events.lua` (新建), `tests/test_runtime_input.lua` (新建), `tests/test_story_audio.lua`, `tests/test_story_runtime_callbacks.lua`, `tests/test_story_view.lua`, `tests/test_thorsby.lua`, `tests/test_village_services.lua`, `tests/test_weapon_registration.lua`, `tests/test_weapon_skills.lua`, `tests/test_wolf_abilities.lua`
- `main.lua` 负责接线，输入、绘制、开局、区域切换和剧情互动由各自的运行时模块处理。F1 目录保持输入优先级；新局初始化失败时保留上一局状态。
- 木料任务的进度集中在 `story.timber`。橡木洞搜查由区域回调处理，装备与任务物品一起入包；失败不更改背包、金币或领取状态，往返后不能重复领。
- 将通用战斗规则与大剑、匕首、强盗和狼的专属定义分开；状态表现随内容插件加载。首领的提示、徽记与战斗奖励读取原型数据；通用首领反馈不替代蓝狼剧情结算。
- 新增贡献指南，用区域互动和武器状态说明内容放在哪里、怎样验证，以及两人各自新增功能时怎样合并。

### F1 开发场景目录

- 影响的文件: `CHANGELOG.md`, `src/dev_scenarios.lua`, `src/main.lua`, `src/ui/dev_overlay.lua`, `tests/run_isolated_smoke.sh`, `tests/test_dev_overlay.lua`
- F1 打开 2K 场景目录；键盘、鼠标和滚轮可选场景，Esc 或关闭按钮取消。打开期间暂停世界更新并拦截输入；取消不重置当前运行。
- 提供序章、索尔比营地、徒步世界、支线探索与首领、长剑、大剑和匕首等 19 个预设，直接装配现有剧情、地图、物品、敌人与成长系统。跳转会替换当前内存运行，不写入持久化数据。
- 长剑、大剑和匕首预设均让玩家贴近游魂；长剑预览装备属性，大剑和匕首打开各自的战技树，便于关闭角色面板后实战。
- 隔离启动器创建并检查私有 XDG 配置与运行目录，避免 LÖVE/SDL 在烟测中继承桌面状态；现有隔离 X11、私有 Home 和空音频约束保持不变。

### 序章肖像与幸存者选择

- 影响的文件: `CHANGELOG.md`, `src/story/prologue.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `tests/test_story_view.lua`
- 奥米乌斯开场肖像从 2.25 倍缩至 2 倍，保留暗带高度、题字淡出和继续提示。
- 两位幸存者的肖像从 3 倍缩至 2 倍，向营火收拢。各自补充一句战斗风格描述，初始武器和技能合并展示一次，精力与被动仍可直接对照。
- 收紧出发、退出及确认弹框的排布，同步鼠标热区。人物名称、属性和描述均可点击选角；保留键盘操作和退出前的二次确认，取消后仍选中原角色。

### 索尔比开场对话

- 影响的文件: `CHANGELOG.md`, `src/ui/story_view.lua`, `tests/test_story_view.lua`
- 仅调整奥米乌斯开场呼唤：对话暗带降至屏高约 24%，缩小肖像、姓名与正文，保留废墟剪影和笔触边缘。章节标题缩小后在第 3 秒开始淡出，第 4 秒消失。
- 移除副标题，将继续提示合并为「点击任意处或按 Enter 继续」。保留全屏点击、Enter 和空格操作，过场和声音时序不变。

### 幸存者选择退出确认

- 影响的文件: `CHANGELOG.md`, `src/core/story_controls.lua`, `src/main.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `tests/test_story_runtime_callbacks.lua`
- 开场幸存者选择时，Esc 和原有返回按钮都改为打开退出确认；取消或再次按 Esc 会保留当前选择，确认后退出游戏。其他剧情面板的返回行为不变。

### 剧情配音静音

- 影响的文件: `CHANGELOG.md`, `src/story/audio.lua`, `tests/test_story_audio.lua`
- 配音音量设为零，保留音效、环境声和开场原有的声音时序。

### 离线配音与游戏音效

- 影响的文件: `CHANGELOG.md`, `src/main.lua`, `src/story/audio.lua`, `src/story/intro_cutscene.lua`, `src/story/prologue.lua`, `tests/test_story_audio.lua`,
  `src/assets/audio/fx/blade_draw.ogg`, `src/assets/audio/fx/blade_slash.ogg`, `src/assets/audio/fx/bow.ogg`, `src/assets/audio/fx/church_bed.ogg`, `src/assets/audio/fx/claw.ogg`, `src/assets/audio/fx/dash.ogg`, `src/assets/audio/fx/death.ogg`, `src/assets/audio/fx/depart.ogg`, `src/assets/audio/fx/distant.ogg`, `src/assets/audio/fx/door.ogg`, `src/assets/audio/fx/drink.ogg`, `src/assets/audio/fx/equip.ogg`, `src/assets/audio/fx/fire.ogg`, `src/assets/audio/fx/fire_bed.ogg`, `src/assets/audio/fx/fireball.ogg`, `src/assets/audio/fx/forest_bed.ogg`, `src/assets/audio/fx/hammer.ogg`, `src/assets/audio/fx/heal.ogg`, `src/assets/audio/fx/heavy.ogg`, `src/assets/audio/fx/hit.ogg`, `src/assets/audio/fx/hostile.ogg`, `src/assets/audio/fx/howl.ogg`, `src/assets/audio/fx/intro.ogg`, `src/assets/audio/fx/loot.ogg`, `src/assets/audio/fx/miss.ogg`, `src/assets/audio/fx/page.ogg`, `src/assets/audio/fx/pounce.ogg`, `src/assets/audio/fx/reward.ogg`, `src/assets/audio/fx/shield.ogg`, `src/assets/audio/fx/soul_shatter.ogg`, `src/assets/audio/fx/step.ogg`, `src/assets/audio/fx/timber.ogg`, `src/assets/audio/fx/village_bed.ogg`,
  `src/assets/audio/voice/axe_referred.ogg`, `src/assets/audio/voice/carpenter_building.ogg`, `src/assets/audio/voice/carpenter_news_offer.ogg`, `src/assets/audio/voice/carpenter_news_paid.ogg`, `src/assets/audio/voice/carpenter_paid.ogg`, `src/assets/audio/voice/carpenter_reported.ogg`, `src/assets/audio/voice/carpenter_request.ogg`, `src/assets/audio/voice/carpenter_request_marked.ogg`, `src/assets/audio/voice/carpenter_timber.ogg`, `src/assets/audio/voice/carpenter_timber_offer.ogg`, `src/assets/audio/voice/church_met.ogg`, `src/assets/audio/voice/church_met_building.ogg`, `src/assets/audio/voice/church_met_news.ogg`, `src/assets/audio/voice/church_met_timber.ogg`, `src/assets/audio/voice/church_omi.ogg`, `src/assets/audio/voice/church_omi_building.ogg`, `src/assets/audio/voice/church_omi_news.ogg`, `src/assets/audio/voice/church_omi_timber.ogg`, `src/assets/audio/voice/depart_confirm.ogg`, `src/assets/audio/voice/elder_followup.ogg`, `src/assets/audio/voice/elder_followup_building.ogg`, `src/assets/audio/voice/elder_followup_marked.ogg`, `src/assets/audio/voice/elder_followup_news.ogg`, `src/assets/audio/voice/elder_followup_requested.ogg`, `src/assets/audio/voice/elder_followup_timber.ogg`, `src/assets/audio/voice/elder_request.ogg`, `src/assets/audio/voice/elder_scripture.ogg`, `src/assets/audio/voice/guard_report.ogg`, `src/assets/audio/voice/guard_report_claw.ogg`, `src/assets/audio/voice/intro_call.ogg`, `src/assets/audio/voice/omi_answer.ogg`, `src/assets/audio/voice/omi_answer_short.ogg`, `src/assets/audio/voice/omi_offer.ogg`, `src/assets/audio/voice/omi_village.ogg`, `src/assets/audio/voice/omi_village_short.ogg`, `src/assets/audio/voice/smith_forge_refusal.ogg`, `src/assets/audio/voice/smith_idle.ogg`, `src/assets/audio/voice/smith_referral.ogg`, `src/assets/audio/voice/smith_shop.ogg`, `src/assets/audio/voice/survivor_selection.ogg`, `src/assets/audio/voice/sword_report.ogg`, `src/assets/audio/voice/sword_report_claw.ogg`
- 将程序化合成改为本地 OGG 播放；按剧情面板 context 和分支播放一次对应配音，跳过、换面板和重开时停止过期声音，缺失资源可静默降级。
- 保留原开场 cue 时序；第三次灵魂命中以绝对增益 0.60、音高 0.86 播放。开场至 intro_call 配音结束期间不叠加环境床，随后恢复当前区域环境；语音增益 0.88、环境增益 0.18。
- 战斗、能力、拾取、装备、死亡及有效剧情互动接入对应音效。

### 探查技能实装到底部技能栏

- 影响的文件: `CHANGELOG.md`, `doc/Story/story.md`, `src/data/definitions/ability.lua`, `src/data/definitions/effect.lua`, `src/core/rule_engine.lua`, `src/core/story_controls.lua`, `src/data/skill_trees.lua`, `src/components/ability.lua`, `src/data/prototypes/entities.lua`, `src/systems/inventory_system.lua`, `src/systems/input.lua`, `src/main.lua`, `src/ui/names.lua`, `src/ui/layout_2k.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `src/ui/skin.lua`, `src/assets/icons/skill_search.png` (新建), `src/assets/story/oak_search.png` (删除), `tests/test_oak_hollow.lua`, `tests/test_layout_2k.lua`, `tests/test_hud_art.lua`, `tests/test_equipment.lua`, `tests/test_greatsword.lua`, `tests/test_icon_registry.lua`, `tests/test_skill_trees.lua`
- 将「探查」从故事 HUD 的 R 快捷键改为内置主动技能 `search`：无冷却、不消耗精力、自我施放，经 RuleEngine 的 `search_area` 效果同步触发 `SearchRequest`，揭示当前迷雾视野内全部隐藏陷阱与隐藏门（不再限制 5 格半径），并沿用普通玩家回合流程。
- 底部技能栏扩为 9 格并居中调整控制台布局（生命/精力、技能栏、状态与背包提示互不重叠）；所有角色初始解锁探查并排在武器技能之后：大剑为 8 号键、匕首为 9 号键、空手为 2 号键，同时支持数字键 9 与点击第 9 格。
- 移除旧左上角「R 探查」按钮、R 键处理与 `oak_search.png`，新增 32×32 RGBA 技能图标 `skill_search.png`；同步更新故事文档与布局、HUD、装备、技能树、图标注册表及橡木洞能力测试。

### 橡木洞地宫入口反馈、石门开启与神造物BOSS

- 影响的文件: `AGENTS.md`, `CHANGELOG.md`, `doc/Story/story.md`, `src/main.lua`, `src/story/prologue.lua`, `src/story/rothenforst_interiors.lua`, `src/core/story_areas.lua`, `src/core/occupancy.lua`, `src/core/rule_engine.lua`, `src/core/greatsword.lua`, `src/core/dagger.lua`, `src/systems/input.lua`, `src/systems/movement.lua`, `src/systems/render.lua`, `src/systems/ai.lua`, `src/systems/inventory_system.lua`, `src/systems/inventory_ui.lua`, `src/ui/story_view.lua`, `src/ui/story_art.lua`, `src/ui/names.lua`, `src/content/areas/oak_hollow/plugin.lua`, `src/assets/story/oak_ground.png`, `src/assets/story/oak_door_open.png` (新建), `src/assets/sprites/oak_godwork.png` (新建), `src/assets/icons/item_oak_seal_scroll.png` (新建), `src/assets/icons/ground/item_oak_seal_scroll.png` (新建), `tests/test_oak_hollow.lua`, `tests/test_story_view.lua`, `tests/test_overworld_runtime.lua`
- 橡木洞入口新增可点击的树洞入口 `oak_entrance`，点击可直接返回进入时的路线且不额外消耗时间；所有可进出的入口（树洞入口、商店室内出口、红林前哨可进入店铺门面）在鼠标悬停时由 `StoryView.drawDoorwayHighlight` 沿大门贴图边缘绘制深色外描边与 `P.focus` 彩色边框，`View.pointInObject` 的点击热区与悬停边框一致；该规则已写入 `AGENTS.md`。
- 地宫向北扩展为 40×35，石门移至 (33,14) 并通向新增的神造物石室；探查后显现的石门支持两种开启方式：直接点击攻击 15 次破坏（不显示血量），或找三圣一教堂的阿曼达领取「破坏封印的卷轴」并在石门前使用；开启播放 PixelLab 生成的 9 帧开启动画，完成后门格变为可通行并保留已开启状态。
- 石门后新增空旷石室与 BOSS「神造物」：400 血、`immobile`、使用 PixelLab 生成的 64×64 大尺寸 sprite，通过 `Actor.footprint={2,2}` 与 3 个 `FootprintBlocker` 实体真实占据 2×2 共四格；输入、移动、规则引擎、巨剑/匕首目标选取、区域快照恢复与 Boss 死亡清理均支持脚印阻挡体归属解析。BOSS 技能暂未实装。
- 更新橡木洞布局/运行时/探查/美术测试，新增树洞入口离开、15 次攻击破门、阿曼达卷轴发放与石门前使用、神造物 2×2 占格与区域重入恢复、入口悬停边框与热区测试；同步更新 `doc/Story/story.md`。

### 三圣一教堂北墙壁画重绘与对齐

- 影响的文件: `CHANGELOG.md`, `src/main.lua`, `src/assets/church/nave.png`, `src/assets/church/mural_father.png`, `src/assets/church/mural_son.png`, `src/assets/church/mural_spirit.png`, `src/assets/church/stained_glass.png`, `tests/test_church_scene.lua`
- 重绘北墙六联拱并统一为 96×104 的圆拱石框模块：三联彩窗与圣父、圣子、圣灵三幅壁画顶底对齐、等距排列，圣父像精确居中于教堂中轴，圣子与圣灵依次置于右侧；取消旧版圣子画框偏低、三像宽窄不一与圣灵越界截断的错位布局。
- 使用 PixelLab 多轮生成筛选后重绘圣像：圣父为双臂向下摊开的基督像；圣子为面向左侧虔诚膜拜的信徒群像；圣灵为衔麦穗、朝左飞向中间的白鸽。三联彩窗改为由蓝到蓝紫、紫罗兰递进的三扇彩色玻璃，砖墙背景按原底图砖缝与配色重新拼合。
- `src/main.lua` 调整教堂圣所镜头抬升幅度与最低高度，走近祭坛时即可完整框住北墙三圣壁画，并保留墙顶少量暗部余量。
- 更新 `tests/test_church_scene.lua` 的壁画与彩窗尺寸断言为统一的 96×104。

### 林地新增 PixelLab 野生动物与待机动画

- 影响的文件: `CHANGELOG.md`, `src/assets/story/wild_hare.png` (新建), `src/assets/story/wild_squirrel.png` (新建), `src/assets/story/wild_fox.png` (新建), `src/assets/story/wild_wolf.png` (新建), `src/assets/story/wild_stag.png` (新建), `src/assets/story/wild_stag_ancient.png` (新建), `src/story/overworld.lua`, `src/ui/story_art.lua`
- 使用 PixelLab 生成并多轮筛选六套侧视像素动物：棕色野兔、红松鼠、赤狐、灰狼、赤鹿与古林巨角鹿；每套均带 5–9 帧循环待机动画（呼吸、抖耳、甩尾、啃橡果、踱步等），在 2K 场景以整数 2× 像素比例绘制以贴合现有世界美术。
- 在 `Overworld.build` 中按本局种子生成 19 只非阻挡、非交互的野生动物：野兔 5、红松鼠 5、赤狐 3、赤鹿 3（湖岸 2 + 老林 1）、古林巨角鹿 1、灰狼 2。它们分布在道路旁、近树林、湖岸与深林，避开出生点、敌人、既有物件与水域；同一局重建位置和朝向稳定，不影响碰撞与寻路。
- `StoryArt` 增加野生动物动画条带渲染与接地阴影，随 `storyClock` 播放待机帧、按种子朝向翻转并遵循战争迷雾。使用脚本验证 24 个种子下六种动物数量均完整生成。

### 树洞地宫设定同步与文档补充

- 影响的文件: `CHANGELOG.md`, `doc/Story/story.md`
- 同步 GitHub `origin/cryptocho` 的橡木洞石造地宫、探查动作与村外林地种子湖泊改动，并保留本地教堂、铁匠商店等改动。
- 在 `doc/Story/story.md` 的「林间低语」任务下补充树洞地宫设定：树洞入口通往五间石室与走廊、12 只游魂、伐木斧与木柴捆线索、三具可搜查村民尸体及随机 1–2 级装备/0–20 G/任务物品「索尔比的书信」、4 处隐蔽铁刺陷阱与东北石室隐藏石门、探查能力规则与进度持久化，以及石门后续区域、贵重遗物和任务最终结算尚未实装。

### 索尔比铁匠仓库式商店与快捷买卖

- 影响的文件: `CHANGELOG.md`, `src/main.lua`, `src/story/merchant_stock.lua`, `src/story/prologue.lua`, `src/ui/shop_ui.lua`, `src/ui/story_layout.lua`, `tests/test_shop_ui.lua`, `tests/test_village_services.lua`
- 索尔比铁匠的「购买武器」不再打开旧式对话选项列表，而是关闭对话并打开与红林前哨一致的仓库式商店：左侧 10×8 货架摆放短剑 35 G、长矛 40 G、钉锤 50 G、铁剑 70 G，可拖入右侧背包空格或按 Enter 买入；打造武器的拒绝对话保持不变。
- 商店浮层新增 Shift+左键快捷键：按住 Shift 左键点击商品立即买入到最近的空格；按住 Shift 左键点击背包中的物品立即出售，获得基础价一半的金币并移入商店货架供再次购买。任务物品、已装备物品与货架已满时拒绝出售，满包或金币不足时买入失败且不扣款。
- 商店详情卡会显示背包物品的回收价与快捷出售提示；移除旧的 `shop` 面板布局、`buy_weapon`/`purchaseStoryWeapon`/`openSmithShop` 代码路径。
- 补充仓库式铁匠商店、真实游戏 LÖVE 鼠标事件下的 Shift 快捷买入/卖出、失败回滚与 2K 布局回归测试。

### 三圣一教堂出口重入修复

- 影响的文件: `CHANGELOG.md`, `src/core/story_areas.lua`, `tests/test_overworld_runtime.lua`
- 区域落点筛选把教堂/村庄的出口格视为过渡触发格，不再将其作为安全落点；离开教堂时区域快照也不再记录站在出口格上的位置。
- 修复从教堂南侧出口返回森林后，再次走到林地教堂入口会落在教堂出口格上、下一帧立刻被弹回森林的问题；现在重入会落在南门内侧的中央过道。
- 补充离开教堂后从林地入口重入的回归测试。

### 三圣一教堂调试传送门

- 影响的文件: `CHANGELOG.md`, `src/story/scenes.lua`, `src/story/prologue.lua`, `src/main.lua`
- 调试用途：索尔比出生点 (20,13) 旁新增金色裂隙「三圣一教堂传送门」（21,13），靠近按 F 可直接抵达三圣一教堂；不消耗旅途时间，保留原有教堂流程与出口返回森林。

### 中立NPC名牌与技能指向攻击

- 影响的文件: `CHANGELOG.md`, `src/main.lua`, `src/systems/input.lua`, `src/story/neutral_units.lua`, `src/story/overworld.lua`, `src/story/scenes.lua`, `src/ui/game_hud.lua`, `tests/test_controls.lua`, `tests/test_hud_art.lua`, `tests/test_overworld_land.lua`, `tests/test_overworld_runtime.lua`
- 未敌对的中立故事 NPC 悬停时显示 NPC 名称与「中立」卡片（可交谈或不会主动攻击），不再显示敌人血条卡；被激怒后仍然保留姓名并切回战斗信息。
- 非功能性村民统一显示职业名「村民」（索尔比难民与红林前哨镇民），红林前哨门卫显示「守卫」并保留可交谈性；普通村民显示静态名牌且不可直接互动。
- 鼠标单击不再直接普通攻击：未选择技能时点击中立村民不触发攻击或消耗回合，点击可交谈守卫会接近并打开对话；必须先选择普通攻击或攻击技能，再点击目标才会攻击。

### 三圣一教堂场景重制

- 影响的文件: `AGENTS.md`, `CHANGELOG.md`, `doc/Story/story.md`, `src/assets/church/altar.png` (新建), `src/assets/church/amanda.png` (新建), `src/assets/church/banner.png` (新建), `src/assets/church/candelabra.png`, `src/assets/church/floor_texture.png` (新建), `src/assets/church/isobel.png` (新建), `src/assets/church/mural_father.png` (新建), `src/assets/church/mural_son.png` (新建), `src/assets/church/mural_spirit.png` (新建), `src/assets/church/nave.png`, `src/assets/church/pew.png` (新建), `src/assets/church/pillar.png`, `src/assets/church/pulpit.png`, `src/assets/church/side_window.png` (新建), `src/assets/church/stained_glass.png`, `src/assets/church/wall_texture.png` (新建), `src/assets/church/objects/` (删除), `src/assets/church/scene/church_nave_night.png` (删除), `src/assets/story/church/` (删除), `src/main.lua`, `src/systems/map_renderer.lua`, `src/ui/story_art.lua`, `src/ui/story_church.lua`, `src/ui/story_images.lua`, `src/ui/story_view.lua`, `src/utils/map_generator.lua`, `tests/test_church_scene.lua` (新建), `tests/test_overworld_runtime.lua`
- 重做 49×35 教堂室内：中轴南门与深蓝金边地毯、双排长椅、八行间隔石柱、中央祭坛与圣所石阶；北墙重绘三圣壁画（圣父居中，圣子与圣灵居右，圣灵白鸽衔麦穗朝中间）并配三联彩窗；进入教堂时整间可见，走入圣所时镜头自动上抬以完整展示壁画。
- 使用 PixelLab 生成新的无缝地面/墙体纹理、壁画、彩窗、祭坛、讲道坛、长椅、石柱、烛台、旗帜与 NPC 立绘；移除旧版 `src/assets/church` 半成品与 `src/assets/story/church` 旧图，`church/` 路径统一解析到 `src/assets/church/`。
- 教堂圣所加入核心 NPC 静态形象：治疗师阿曼达（胡子斑白、持权杖、教皇装束）与骑士伊索贝尔（灰白金属全身甲、未戴头盔、长发青年），暂不提供互动对话；名牌仅作场景标识，奥米乌斯重逢与森林往返不变。
- 新增教堂场景与地图回归测试，覆盖对称布局、可行走格、祭坛/长椅/石柱碰撞、前景家具列表、侧窗绘制、资源尺寸、整间可见与静态 NPC；同步更新 `doc/Story/story.md` 的 1.4 三圣一教堂设定。

### 红林前哨室内碰撞与商品说明修正

- 影响的文件: `CHANGELOG.md`, `src/story/rothenforst_interiors.lua`, `src/ui/names.lua`, `tests/test_rothenforst_interiors.lua`
- 武器店柜台碰撞补上绘制出的正面柜体一行，避免角色穿过柜台；铁匠铺左下木料堆的阻挡收回一格，恢复上方空地板可走。
- 长弓商品说明改为描述射程与威力，不再暗示未实现的双手开弓限制。

### 红林前哨可进入商店与拖拽购买

- 影响的文件: `CHANGELOG.md`, `SPEC.md`, `src/story/merchant_stock.lua` (新建), `src/story/rothenforst_interiors.lua` (新建), `src/ui/shop_ui.lua` (新建), `src/story/prologue.lua`, `src/story/road_services.lua`, `src/story/overworld.lua`, `src/core/story_controls.lua`, `src/main.lua`, `src/systems/inventory_ui.lua`, `src/ui/layout_2k.lua`, `src/ui/names.lua`, `src/ui/story_art.lua`, `src/ui/story_view.lua`, `src/assets/rothenforst/interior_blacksmith.png` (新建), `src/assets/rothenforst/interior_tailor.png` (新建), `src/assets/rothenforst/interior_weapons.png` (新建), `src/assets/story/shop_blacksmith.png` (新建), `src/assets/story/shop_tailor.png` (新建), `src/assets/story/shop_weapons.png` (新建), `src/assets/story/shop_market.png` (新建), `tests/test_rothenforst_interiors.lua` (新建), `tests/test_shop_ui.lua` (新建), `tests/test_overworld_art.lua`, `tests/test_overworld_land.lua`, `tests/test_overworld_runtime.lua`, `tests/test_road_services.lua`, `tests/test_story_view.lua`
- 铁匠铺、裁缝铺、武器店改为可进入店铺：在门前互动进入各自的 16×16 室内场景，与屋内商人交谈开启商店；集市保留室外摊位，改由站在摊位旁的商贩售卖。离开店铺可点击门口或直接走进门槛，返回进城前的街道位置。
- 三间室内背景由 PixelLab 生成（256×256 俯视像素房间，共用墙面/地板风格），按绘制家具配置碰撞阻挡；商人使用 PixelLab 生成的 32×32 角色贴图。
- 商人货架改为与玩家背包同构的 10×8 仓库网格：左键按住商品拖到右侧背包空格即购买，校验金币与格子占用后放置到指定格、扣除金币并移出库存；右键或 Esc 取消拖拽，方向键/WASD 选择商品后 Enter 买入到最近空格，Esc 或离开按钮关闭商店。
- 商店价格、品质、占格与中文属性/描述直接展示在中央详情卡；背包面板保留现有图标、品质底色与占格样式。补充室内可达性、仓库布局、拖拽/键盘购买、失败回滚、室内往返与门槛离开回归测试。

### 探查与瞄准、自动移动互斥

- 影响的文件: `CHANGELOG.md`, `src/main.lua`, `tests/test_oak_hollow.lua`
- 瞄准或自动移动期间，按 R 或点击探查不再消耗回合或揭示陷阱，原有瞄准和行走路线保持不变。

### 橡木洞石造地宫与探查

- 影响的文件: `CHANGELOG.md`, `SPEC.md`,
  `src/assets/story/oak_body.png` (新建), `src/assets/story/oak_door.png` (新建), `src/assets/story/oak_ground.png`, `src/assets/story/oak_letter.png` (新建), `src/assets/story/oak_search.png` (新建), `src/assets/story/oak_trap.png` (新建),
  `src/content/areas/oak_hollow/plugin.lua`, `src/core/story_controls.lua`, `src/data/definitions/item.lua`, `src/main.lua`, `src/systems/render.lua`, `src/ui/names.lua`, `src/ui/skin.lua`, `src/ui/story_art.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`,
  `tests/test_icon_registry.lua`, `tests/test_inventory_view.lua`, `tests/test_oak_hollow.lua`, `tests/test_sprite_render.lua`, `tests/test_story_view.lua`
- 橡木洞的树洞入口通往石造地宫，12 只游魂分布在房间和走廊。保留「林间低语」的伐木斧和木柴捆线索。
- 三具村民尸体各可搜出一件随机的 1–2 级装备和 0–20 G；其中随机一具另有任务物品「索尔比的书信」。返回地宫不会重新生成遗物，暂不加入贵重物品。
- 按 R 或点击 HUD 的「探查」消耗 1 回合，只揭示半径 5 格内当前可见的隐蔽物。地宫有 4 处会造成伤害的陷阱和一道隐蔽石门；石门发现后仍无法开启，探查结果往返保留。

### 索尔比村外林地的湖与绕行路线

- 影响的文件: `CHANGELOG.md`, `src/story/overworld.lua`, `src/systems/map_renderer.lua`, `src/ui/story_art.lua`, `src/assets/story/wild_lake.png` (新建), `src/assets/story/wild_reeds.png` (新建), `src/assets/story/wild_rock.png` (新建), `tests/test_overworld_land.lua`
- 村外林地按本局种子生成湖泊，部分野外道路和林木随种子变化，同一局重建保持一致；城镇、车队遗址和老石桥等地标不变，不随机化整个世界。
- 北岸主路和南侧绕行小路均可步行，深水和浅滩都不可通行。新增 PixelLab 湖水过渡瓦片、芦苇和苔石素材，以及种子稳定性、路线连通和水域阻挡的回归测试。

### 中立单位战斗与一回合敌意过渡

- 影响的文件: `CHANGELOG.md`, `SPEC.md`, `src/core/hostility.lua` (新建), `src/story/neutral_units.lua` (新建), `src/story/road_services.lua`, `src/story/prologue.lua`, `src/main.lua`, `src/systems/ai.lua`, `src/systems/input.lua`, `src/systems/movement.lua`, `src/ui/story_art.lua`, `tests/test_overworld_runtime.lua`, `tests/test_road_services.lua`
- 弗诺西斯与城镇、村庄的剧情 NPC（卫兵、领主、村民、村长、奥米乌斯、铁匠、木匠、难民）作为中立单位：玩家可以正常攻击他们，首击仍按常规伤害结算（计算防御与减伤，并非真实伤害）且不会立刻遭到还击。
- 被攻击的中立单位立即出现敌意并停止提供对话或服务，但需要经过一个回合的过渡才会进入战斗；战斗开始后按通用 AI 追击并还击。死亡状态在场景刷新与区域往返后保留，不会复活。
- 弗诺西斯不再通过对话选项秒杀玩家；「拔剑攻击」改为执行一次普通先手攻击并触发上述敌意过渡。未激怒的中立单位不计入自动行走、休息和借机攻击的敌意判定；被激怒后进入战斗。
- 战斗反馈沿用顶部敌意标记，中立单位移动时世界同步绘制位置。补充弗朗西斯首击与延迟还手、城镇守卫及死亡持久化回归测试。

### 从索尔比徒步到红林前哨

- 影响的文件: `CHANGELOG.md`, `SPEC.md`,
  `src/main.lua`, `src/story/overworld.lua`, `src/story/prologue.lua`, `src/story/road_services.lua`, `src/story/scenes.lua`, `src/systems/ai.lua`, `src/systems/map_renderer.lua`, `src/ui/game_hud.lua`, `src/ui/story_art.lua`, `src/ui/story_images.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `src/ui/world_map.lua`,
  `src/assets/old_bridge/bridge.png`, `src/assets/old_bridge/francis.png`, `src/assets/old_bridge/rail.png`, `src/assets/old_bridge/river.png`,
  `src/assets/rothenforst/blacksmith.png`, `src/assets/rothenforst/chapel.png`, `src/assets/rothenforst/gate_tower.png`, `src/assets/rothenforst/guild.png`, `src/assets/rothenforst/lord.png`, `src/assets/rothenforst/lord_hall.png`, `src/assets/rothenforst/market.png`, `src/assets/rothenforst/tailor.png`, `src/assets/rothenforst/tavern.png`, `src/assets/rothenforst/wall.png`, `src/assets/rothenforst/weapons.png`,
  `tests/test_bandit_camp.lua`, `tests/test_forest_generation.lua`, `tests/test_hud_art.lua`, `tests/test_overworld_art.lua`, `tests/test_overworld_land.lua`, `tests/test_overworld_runtime.lua`, `tests/test_overworld_story.lua`, `tests/test_prologue.lua`, `tests/test_road_services.lua`, `tests/test_story_view.lua`, `tests/test_world_map.lua`
- 村外林地、林间旧路、车队遗址和老石桥各占一个 60×60 格区块，连起索尔比与红林前哨。步行和鼠标寻路无需切换场景；镜头、视线、攻击和敌人追击可连续跨过区块边界。玩家每消耗一个回合，时钟推进 3 分钟；跨界不另计时。
- 步行到达即发现地点，木匠标图也会揭示车队位置。M 地图显示当前位置与已发现的路线；在开放路线间可确认快旅，出发前显示耗时。地宫等支线仍独立，区域往返会保留地形、探索记录、敌人与掉落。
- 老石桥横跨两镇之间的河流。靠近桥栏边的「深红」弗诺西斯可问路并记下方向，主动攻击则遭到致命反击。红林前哨有铁匠铺、裁缝铺、武器店、酒馆、刺客公会分支、集市和小教堂，可购买装备与补给、休息或祈祷，也能与卫兵和领主交谈。
- 保留木料任务与三日之约；步行返村同样计入开工条件，调整施工木匠站位，避免水井和工地挡住全部互动邻格。补充跨界战斗与寻路、地图发现、往返持久化、地表与桥面拼接、城镇服务及面板的回归测试。
- 死亡结算显示实际剧情地点（如「你倒在了老石桥」）；无剧情地点时显示「你倒下了」，胜利文案不变。新增相应 HUD 回归测试。

### 角色移动、攻击与邻近互动朝向

- 影响的文件: `CHANGELOG.md`, `src/content/enemies/bandits/plugin.lua`, `src/main.lua`, `src/systems/render.lua`, `src/ui/story_art.lua`, `tests/test_player_facing.lua`
- 玩家和敌人按成功移动、位移或攻击目标的左右方向转身；纯纵向动作、等待和受阻移动保留朝向。相邻的村民和剧情人物会转向玩家。
- 按贴图的原生方向镜像，修正游魂、红衣刀客和两种弓手的朝向；校准两种长矛手的脚底镜像锚点，避免转身时脚底横移。
- 补充左右与纵向动作、区域往返后保留朝向、贴图镜像和脚底锚点的回归测试。

### 世界地图的连续像素地貌

- 影响的文件: `CHANGELOG.md`, `src/ui/world_map.lua`, `src/ui/story_view.lua`, `src/ui/story_layout.lua`, `src/assets/ui/world_atlas.png`, `src/assets/ui/world_banner.png` (新建), `src/assets/ui/world_ink.png` (新建), `src/assets/story/world_marks.png` (删除), `tests/test_world_map.lua`
- 按 `doc/worldmap.drawio` 的中心坐标安置 28 处地标，将山林、河流、道路、桥梁和微缩聚落绘制为一张连续的像素地图。
- 移除常驻侧栏和地名，选中或悬停时显示地名，用旗帜标记所在区域。保留索尔比周边行程、路线开放条件与出发确认。
- 补充地标与点击热区的回归测试，包括相邻的王廷、教廷、魔法学院和刺客公会。

### 世界地图与索尔比周边行程

- 影响的文件: `CHANGELOG.md`, `doc/worldmap.drawio` (恢复), `src/assets/ui/world_atlas.png` (新建), `src/assets/story/world_marks.png` (新建), `src/ui/world_map.lua` (新建), `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `src/core/story_controls.lua`, `src/main.lua`, `src/story/prologue.lua`, `tests/test_world_map.lua` (新建)
- M 或点击地图打开世界全图，按 WASD、方向键或点击地标查阅 28 处地点。七座矮人营地、三座精灵营地和两座人类城镇可分别查阅；「初始村」是索尔比的注记。
- Tab 或点击「索尔比周边」切换到行程图。全图地标不自行开放路线，旅行仍由剧情和区域插件决定。木匠直接标出通往红林前哨的旧路，行程确认时按 Esc 取消并返回周边图。
- 新增全图地标与热区、键盘可达性、插件旅行取消及教堂通行条件测试。

### K 面板战技树布局

- 影响的文件: `CHANGELOG.md`, `src/content/weapons/dagger/tree.lua`, `src/content/weapons/greatsword/tree.lua`, `src/ui/character_modal.lua`, `tests/test_hud_art.lua`
- 移除战技树和技能详情之间的装饰剑，改用留白分隔。
- 按两张 drawio 的相对位置重排大剑和匕首战技，行间为中文名称留出空间。前置连线改为共享的直角分支，同一战技的多个前置汇入一个居中箭头。
- 连线保持 2 像素宽，选中只提亮，不再加粗。新增回归测试，检查线宽、箭头位置和分支交接处的重复绘制。

### 移动提示仅保留图形

- 影响的文件: `src/ui/story_view.lua`, `tests/test_village_services.lua`, `CHANGELOG.md`, `AGENTS.md`
- 按反馈移除移动相关的所有文字：不再绘制「点击移动」「移动中」「移动」「无法到达」等提示或浮标，也不提供“移动到此方格”之类的文字。保留纯图形反馈：可到达地面的悬停四角高亮、点击目标的脉冲四角/中心点/扩散环，以及墙体或不可达格的红色四角和圆环。
- `tests/test_village_services.lua` 新增绘制测试，用无文字的图形桩确认悬停、可移动目标和阻塞目标都只画图形、不调用文字输出。

### 索尔比水井、铁匠铺与移动点击提示

- 影响的文件: `src/story/scenes.lua`, `src/assets/story/well.png` (新建), `src/story/prologue.lua`, `src/ui/story_art.lua`, `src/ui/story_view.lua`, `src/ui/story_layout.lua`, `src/main.lua`, `src/systems/input.lua`, `tests/test_village_services.lua` (新建), `AGENTS.md`, `CHANGELOG.md`
- 索尔比村新增石井（(26,13)，3×2 阻挡脚位，水井本体与名牌均可点击）：`Story:interact("well")` 返回 `drink_well` 命令，`main.lua:drinkStoryWell()` 通过 RuleEngine 的 `HealRequest`/`EnergyRestoreRequest` 恢复 4 点生命与 8 点精力，并把实际恢复量写回「水井」检视面板（满值显示“本已充盈”）；冷却 240 分钟内再点只提示“不久前才喝过”。`StoryArt` 绘制石井（scale 3，贴图 `src/assets/story/well.png`，来源为既有 Thorsby 井图），`StoryView` 为井身提供整图点击热区、名牌悬停高亮和 `well` 检视美术。
- 铁匠对话扩展为「购买武器 / 打造武器 / 告辞」：`smith_buy` 打开 `shop` 型「铁匠的存货」面板，按当前金币启用或置灰四件旧兵器（短剑 35 G、长矛 40 G、钉锤 50 G、铁剑 70 G；附伤害、破甲、物理加成与特性）；选中返回 `buy_weapon` 命令，`game:purchaseStoryWeapon()` 校验金币与背包格后扣款并交给 `InventorySystem` 放入背包，刷新商店文案；满包或金币不足时不扣钱并说明原因。`smith_forge` 只进入 `smith_forge_refusal` 拒绝面板（铁匠铺早被烧毁、铁料和木炭凑不出、物资匮乏，连一把新刀都打不了），Esc/返回键从商店或拒绝面板回到铁匠主对话。
- 鼠标移动提示：`InputSystem` 新增 `canMoveTo` 与 `moveMarker`；`StoryView.drawMoveHints` 在世界之上、UI 之下绘制纯图形反馈：悬停可到达地面显示四角高亮，点击后目标格显示脉冲四角、中心点与扩散环（停下后淡出），点击墙体或不可达格显示红色四角与圆环且不消耗回合；不绘制任何移动文字或浮标，且面板、瞄准、背包/角色面板、HUD 区域与过场阶段自动隐藏。
- 商店面板在 2K 对话暗带内重排五行选项与返回键，互不重叠；`tests/test_village_services.lua` 覆盖水井脚位/连通/素材尺寸、喝水恢复与冷却、铁匠拒绝打造、金币禁用与真实武器数据、商店布局、真实游戏入包/满包/金币不足/水井结算，以及点击标记和 A* 可达性。全量 **365 tests, 0 failures**；2560×1440 隔离烟测及隔离实机检查水井喝水、悬停/点击提示、铁匠对话、商店与拒绝面板通过。

### 技能钩子冲突诊断

- 影响的文件: `CHANGELOG.md`, `src/core/content.lua`, `tests/test_content.lua`
- 插件用表覆盖非表类型的旧 `abilityHooks` 时，报错保留技能 ID 和双方注册来源，不再抛出 `pairs(nil)`。

### 玩家移动朝向

- 影响的文件: `CHANGELOG.md`, `src/main.lua`, `src/systems/render.lua`, `src/ui/story_art.lua`, `tests/test_player_facing.lua` (新建)
- 玩家成功向左或向右（含斜向）移动时更新水平朝向；纯纵向移动、原地等待和受阻移动保留朝向。大剑沿底部中心镜像，守卫按素材靴底中心校准镜像锚点；其他实体不受影响。
- 新增针对移动状态、两个玩家绘制路径和脚底锚点的回归测试。

### 自动行走与追击记忆

- 影响的文件: `CHANGELOG.md`, `src/core/coordinates.lua`, `src/core/rule_engine.lua`, `src/main.lua`, `src/systems/ai.lua`, `src/systems/input.lua`, `tests/test_auto_navigation.lua` (新建), `tests/test_chase_memory.lua` (新建), `tests/test_path_cost.lua` (新建), `tests/test_weapon_skills.lua`
- 自动行走按当前迷雾可见敌情中断，遇到新障碍时重新寻路，并在陷阱、位移等战术中断后停止；故事交互只在正常到达后触发。敌人失去视野后追踪最后目击位置，所有方向移动按一回合计。
- 新增自动导航、追击记忆与路径成本回归测试。

### 插件装配校验与区域选项

- 影响的文件: `AGENTS.md`, `CHANGELOG.md`, `src/core/content.lua`, `src/core/definition_copy.lua` (新建), `src/core/rule_engine.lua`, `src/data/skill_trees.lua`, `src/story/prologue.lua`, `tests/test_area_plugins.lua`, `tests/test_content.lua`, `tests/test_skill_trees.lua`
- 装配技能树时校验必填字段、布局、前置与互斥引用；错误指出插件来源、树和字段，不再等到加点或打开面板才失败。
- 安装插件时检测对已有规则定义的覆盖和嵌套原地修改，同时保留只增加新键的能力钩子扩展。内置与插件定义按引擎复制，运行时修改或一次安装失败不污染新局。
- 区域自定义选项可通过 `onChoose(story, option)` 更新剧情，保留默认离开和返回行为。缺少互动正文或选项格式不合法时在剧情初始化报错。补充三处回归用例与插件接入示例。

### 内容插件发现与每局装配

- 影响的文件: `AGENTS.md`, `CHANGELOG.md`, `src/core/content.lua` (新建), `src/core/run_systems.lua` (新建), `src/main.lua`, `tests/test_content.lua` (新建), `tests/test_run_systems.lua` (新建)
- 自动按路径发现内置内容插件（仓库路径为 `src/content/<group>/<name>/plugin.lua`），校验 ID、依赖和注册冲突，再按依赖顺序安装。每个世界独立实例化系统并接线；不加载存档目录中的插件，也不把固定剧情阶段开放为动态模组接口。
- 更新协作规范，明确共享文件的归属、内容契约、验证和交接要求。

### 敌人原型与战斗规则

- 影响的文件: `src/content/enemies/bandits/plugin.lua` (新建), `src/content/enemies/wolves/plugin.lua` (新建), `src/core/ai_abilities.lua`, `src/core/dagger.lua`, `src/core/greatsword.lua`, `src/core/rule_engine.lua`, `src/core/wolf_abilities.lua`, `src/data/definitions/buff.lua`, `src/data/prototypes/entities.lua`, `tests/test_combat.lua`, `tests/test_combat_plugins.lua` (新建), `tests/test_greatsword.lua`, `tests/test_wolf_abilities.lua`
- 强盗和狂怒蓝狼由各自插件提供原型和能力，保留现有敌人编成、动作和结算。大剑的精力折扣、蓄势锁定和承伤记录改由能力钩子和 Buff 定义声明，不再由通用战斗引擎识别具体技能 ID。

### 装备与技能树随武器定义

- 影响的文件: `src/content/weapons/dagger/gear.lua` (新建), `src/content/weapons/dagger/plugin.lua` (新建), `src/content/weapons/dagger/tree.lua` (新建), `src/content/weapons/greatsword/gear.lua` (新建), `src/content/weapons/greatsword/plugin.lua` (新建), `src/content/weapons/greatsword/tree.lua` (新建), `src/core/progression.lua`, `src/data/definitions/item.lua`, `src/data/definitions/weapon.lua`, `src/data/skill_trees.lua`, `src/ui/character_modal.lua`, `src/ui/game_hud.lua`, `src/ui/layout_2k.lua`, `src/ui/viewport.lua`, `tests/test_equipment.lua`, `tests/test_hud_art.lua`, `tests/test_skill_trees.lua` (新建), `tests/test_weapon_registration.lua` (新建), `tests/test_weapon_skills.lua`
- 大剑和匕首各自定义装备、物品和技能树；升级逻辑与角色面板共用同一份树数据。保留武器数值、节点及布局、前置与互斥关系、固定快捷槽和进阶技能替换时的冷却继承。
- HUD 优先读取规则引擎中的运行时技能定义，单由插件注册的技能也能显示冷却、充能和说明。

### 区域插件与往返状态

- 影响的文件: `src/content/areas/bandit_camp/plugin.lua` (新建), `src/content/areas/oak_hollow/plugin.lua` (新建), `src/core/story_areas.lua`, `src/main.lua`, `src/story/oak_hollow.lua` (删除), `src/story/prologue.lua`, `src/story/scenes.lua`, `src/ui/game_hud.lua`, `src/ui/story_art.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `tests/test_area_plugins.lua` (新建), `tests/test_bandit_camp.lua`, `tests/test_oak_hollow.lua`, `tests/test_run_lifecycle.lua`, `tests/test_thorsby.lua`
- 强盗营地和橡木洞的场景与地图信息移入区域插件，保留原有路线、场景、敌人和互动。配置林地连线的插件区域可按原定路程返林；无地图节点的区域也能作为列表目的地。地图选项超过六项时随选中项滚动。
- 仅明确配置自绘地面的区域启用对应绘制；普通插件地图仍用默认瓦片渲染墙格。
- 故事与非故事模式共用 `storyAreaStates.forest` 保存森林状态。教堂和索尔比往返仍保留安全落点、实体、Boss 与 Buff 来源引用、植被变体和迷雾；入口受阻时离开入口格后才重试。

### 回合结算与活动地形

- 影响的文件: `src/core/ai_abilities.lua`, `src/core/rule_engine.lua`, `src/core/terrain.lua` (新建), `src/main.lua`, `src/systems/ai.lua`, `src/systems/input.lua`, `src/systems/inventory_system.lua`, `src/systems/map_renderer.lua`, `src/systems/movement.lua`, `src/systems/turn.lua`, `tests/test_controls.lua`, `tests/test_greatsword.lua`, `tests/test_inventory_view.lua`, `tests/test_terrain.lua` (新建), `tests/test_turn.lua` (新建)
- `TurnSystem` 统一管理玩家行动的消耗、输入锁定和敌方阶段。有效行动只推进一次回合，非法目标和反应攻击不额外耗回合；等待会清除尚未执行的移动输入。当轮结算结束后新施加给玩家的 Buff，从下一轮正常计时。
- 活动地图的边界、通行与出入口由 World 的 `Terrain` 管理，移动、寻路、技能和 AI 共用；地图切换同步激活地形，不依赖渲染初始化。

### 稳定事件派发顺序与自动发现测试

- 影响的文件: `CHANGELOG.md`, `src/core/events.lua`, `tests/run_tests.lua`, `tests/test_event_order.lua` (新建)
- 同一事件内优先级相同的监听器按注册顺序调用；回归覆盖取消订阅后重新注册、目标过滤和子总线先于父总线派发。
- LuaJIT 测试入口自动查找 `tests/test_*.lua`，按文件名字母顺序加载，无需手动维护测试模块列表。

### 有肉身的游魂与橡木洞地宫

- 影响的文件: `CHANGELOG.md`, `SPEC.md`, `src/assets/story/map_oak_hollow.png` (新建), `src/assets/story/oak_bundle.png` (新建), `src/assets/story/oak_ground.png` (新建), `src/assets/story/oak_hatchet.png` (新建), `src/assets/story/soul.png`, `src/assets/story/soul_ring.png` (删除), `src/assets/story/soul_wisp.png` (删除), `src/main.lua`, `src/story/audio.lua`, `src/story/intro_cutscene.lua`, `src/story/oak_hollow.lua` (新建), `src/story/prologue.lua`, `src/ui/story_art.lua`, `src/ui/story_cutscene.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `tests/run_tests.lua`, `tests/test_intro_cutscene.lua`, `tests/test_oak_hollow.lua` (新建), `tests/test_story_audio.lua`
- 游魂按斯图拉设定改为失去意志的村民：保留人类肉身和衣着，僵硬地拖步；序章三名游魂被击中后倒地，以闷响取代破碎魂火。
- 营地阶段可从地图进入单层橡木洞地宫，沿树根岔路绕行或利用窄口迎战游魂。调查伐木斧与木柴捆会留下札记，不揭晓失踪村民的下落；返村再访时保留探索、线索和战斗进度。

### 双手大剑与匕首技能树

- 影响的文件: `CHANGELOG.md`, `src/components/ability.lua`, `src/components/limb_damage.lua`, `src/components/player.lua`, `src/core/dagger.lua`, `src/core/greatsword.lua`, `src/core/progression.lua`, `src/core/rule_engine.lua`, `src/data/definitions/ability.lua`, `src/data/definitions/buff.lua`, `src/data/definitions/effect.lua`, `src/data/definitions/item.lua`, `src/data/definitions/weapon.lua`, `src/data/prototypes/entities.lua`, `src/data/skill_trees.lua`, `src/main.lua`, `src/systems/input.lua`, `src/systems/inventory_system.lua`, `tests/run_tests.lua`, `tests/test_combat.lua`, `tests/test_controls.lua`, `tests/test_equipment.lua`, `tests/test_greatsword.lua`, `tests/test_progression.lua`, `tests/test_weapon_skills.lua`
- 接入大剑 12 节点与匕首 10 节点，校验前置技能和大剑两个互斥分支；技能按武器切换并保留固定快捷键、冷却和充能。背包初始提供匕首。
- 箭步系仅在冲锋路径有足够空格时可用；重斩经过两个战斗回合，受阻中断，冲锋减伤覆盖流血跳伤。击杀触发沿伤害来源核对武器，换装即时更新架势及武器限定状态。
- 初始匕首有 4 点基础肢体伤害，感知达到 8 时狩猎即可致残追击。覆盖穿甲比例、追击、挡反、流血击杀归因及实回合顺序；反复换装不会补充残酷训练提供的精力。

### 技能树与战斗信息界面

- 影响的文件: `src/systems/combat_feedback.lua`, `src/systems/render.lua`, `src/ui/character_modal.lua`, `src/ui/game_hud.lua`, `src/ui/layout_2k.lua`, `src/ui/names.lua`, `src/ui/skin.lua`, `src/ui/story_view.lua`, `tests/test_combat_feedback.lua`, `tests/test_hud_art.lua`, `tests/test_icon_registry.lua`, `tests/test_layout_2k.lua`
- 角色面板显示两套技能树、分支关系和加点条件；快捷栏提示实际精力消耗、剩余充能和技能说明。瞄准显示冲锋脚步与斩击范围；战斗信息新增充能、致残、冲锋与击杀回能。
- 影响的技能图标: `src/assets/icons/skill_dg_ambush.png`, `src/assets/icons/skill_dg_bloodlust.png`, `src/assets/icons/skill_dg_escape.png`, `src/assets/icons/skill_dg_footwork.png`, `src/assets/icons/skill_dg_hunt.png`, `src/assets/icons/skill_dg_mastery.png`, `src/assets/icons/skill_dg_parry.png`, `src/assets/icons/skill_dg_stance.png`, `src/assets/icons/skill_dg_step.png`, `src/assets/icons/skill_dg_weakness.png`, `src/assets/icons/skill_gs_edge.png`, `src/assets/icons/skill_gs_grip.png`, `src/assets/icons/skill_gs_heavy_lunge.png`, `src/assets/icons/skill_gs_lunge.png`, `src/assets/icons/skill_gs_oath.png`, `src/assets/icons/skill_gs_unstoppable.png`, `src/assets/icons/skill_gs_wolf_slash.png`
- 影响的状态图标: `src/assets/icons/status_assassin.png`, `src/assets/icons/status_bloodlust.png`, `src/assets/icons/status_edge.png`, `src/assets/icons/status_edge_kill.png`, `src/assets/icons/status_edge_passive.png`, `src/assets/icons/status_escape.png`, `src/assets/icons/status_exposed.png`, `src/assets/icons/status_footwork.png`, `src/assets/icons/status_footwork_passive.png`, `src/assets/icons/status_grip.png`, `src/assets/icons/status_heavy_lunge.png`, `src/assets/icons/status_heroic.png`, `src/assets/icons/status_lunge.png`, `src/assets/icons/status_mastery.png`, `src/assets/icons/status_oath.png`, `src/assets/icons/status_parry.png`, `src/assets/icons/status_unstoppable.png`, `src/assets/icons/status_wolf_slash.png`
- 影响的头顶图标: `src/assets/icons/overhead/status_assassin.png`, `src/assets/icons/overhead/status_bloodlust.png`, `src/assets/icons/overhead/status_edge.png`, `src/assets/icons/overhead/status_edge_kill.png`, `src/assets/icons/overhead/status_edge_passive.png`, `src/assets/icons/overhead/status_escape.png`, `src/assets/icons/overhead/status_exposed.png`, `src/assets/icons/overhead/status_footwork.png`, `src/assets/icons/overhead/status_footwork_passive.png`, `src/assets/icons/overhead/status_grip.png`, `src/assets/icons/overhead/status_heavy_lunge.png`, `src/assets/icons/overhead/status_heroic.png`, `src/assets/icons/overhead/status_lunge.png`, `src/assets/icons/overhead/status_mastery.png`, `src/assets/icons/overhead/status_oath.png`, `src/assets/icons/overhead/status_parry.png`, `src/assets/icons/overhead/status_unstoppable.png`, `src/assets/icons/overhead/status_wolf_slash.png`

### 林地猎夹

- 影响的文件: `src/assets/sprites/forest_snare.png`, `src/core/greatsword.lua`, `src/core/story_areas.lua`, `src/main.lua`, `src/systems/combat_feedback.lua`, `src/systems/movement.lua`, `src/systems/render.lua`, `tests/test_forest_generation.lua`, `tests/test_sprite_render.lua`, `tests/test_weapon_skills.lua`
- 林地在不占落脚点、入口或怪物初始格的开阔地布置可绕开的一次性猎夹；踩中会受伤，狼跃被动成功则免伤且不另耗回合。往返教堂会保留未触发的猎夹，不重置已触发的猎夹。
- 猎夹素材为 16×16 像素，在原生 2K 画面按 32×32 像素贴地绘制；仅当前可见的猎夹会使遮住它的树冠淡化。角色与树木按画面中的脚底纵坐标排序，包括移动补间和蓝狼扑跃；迷雾判定仍以逻辑格为准。

### 东侧林地的地表连接与植被

- 影响的文件: `CHANGELOG.md`, `SPEC.md`, `src/main.lua`, `src/systems/map_renderer.lua`, `src/utils/forest_ecology.lua`, `src/assets/forest/ground.lua`, `src/assets/forest/ground.png`, `src/assets/forest/props.lua`, `src/assets/forest/props.png`, `tests/run_tests.lua`, `tests/test_forest_generation.lua`, `tests/test_forest_visuals.lua`
- 使用 PixelLab 制作十种地表的 124 个变体、62 套四角连接图和 230 个植被、障碍与装饰素材。
- 根据林冠、植被密度、湿度和高程分布地貌，沿可通行路线铺出通往教堂入口的泥路。同一张地图重访时保持地貌和植被外观，不改变通行规则。

### 强盗营地场景与 PixelLab 土匪/Boss 阵容

- 影响的文件: `src/story/scenes.lua`, `src/story/prologue.lua`, `src/data/prototypes/entities.lua`, `src/core/bandit_abilities.lua` (新建), `src/main.lua`, `src/ui/story_art.lua`, `src/ui/story_view.lua`, `src/ui/story_layout.lua`, `src/assets/sprites/bandit_spear_a.png` (新建), `src/assets/sprites/bandit_spear_b.png` (新建), `src/assets/sprites/bandit_blade_a.png` (新建), `src/assets/sprites/bandit_blade_b.png` (新建), `src/assets/sprites/bandit_archer_a.png` (新建), `src/assets/sprites/bandit_archer_b.png` (新建), `src/assets/sprites/bandit_barha.png` (新建), `src/assets/sprites/bandit_babo.png` (新建), `src/assets/story/btent_big.png` (新建), `src/assets/story/btent_a.png` (新建), `src/assets/story/btent_b.png` (新建), `src/assets/story/bshelter.png` (新建), `src/assets/story/bspikes.png` (新建), `src/assets/story/bpalisade.png` (新建), `src/assets/story/bracket.png` (新建), `src/assets/story/bloot.png` (新建), `src/assets/story/bbanner.png` (新建), `src/assets/story/bpot.png` (新建), `src/assets/story/camp_ground.png` (新建), `src/assets/story/map_bandit_camp.png` (新建), `tests/test_bandit_camp.lua` (新建), `tests/run_tests.lua`, `SPEC.md`, `AGENTS.md`
- 按 `doc/Story/story.md` 新增「强盗的营地」故事区域 `bandit_camp`（40×24）：酋长大帐与兽骨红幡、鹿角小帐、补丁帆布帐、斜棚、拒马尖桩、木桩栅栏、吊锅营火（火光闪烁/烟/余烬）、兵器架（干草叉/矛/刀/斧/圆盾）、赃物堆（破木箱/银币/麻袋/布匹/小神像）与军旗；四周以树木灌丛围合，留出泥地通路。地面 `camp_ground.png` 复用 Thorsby 16px Wang 瓦片与泥地掩码烘焙，`StoryArt.drawGround` 负责地面/贴花/雾遮罩，`prop` 增补 `bpot` 火光与烟；`map_bandit_camp.png` 为同风格世界地图图标。
- 故事地图在 `story.phase == "camp"` 后显示「强盗的营地」节点，与索尔比相距 2 格（2 小时）且可往返；`storyAreaStates` 保存场景与存活名单，`summary()` 仅给中性目标文案，`interact` 新增营火/兵器架/赃物堆 `inspect` 面板（不改村庄火堆休息逻辑）；地图五个目的地的选项按钮改为 112 间距，节点与返回键不重叠。
- 用 PixelLab 生成并逐张筛选 8 张 RGBA 敌人贴图：持叉土匪、持刀土匪、弓箭土匪各两套 32×32 变体，40×40 的「强盗头目·巴尔哈」（倒三角壮汉+带钉大木棒）与 32×32 的「强盗头目·巴伯」（深灰兜帽+双匕首）。新增 8 个 `bandit_*` 原型：武器依次为 `spear`/`shortsword`/`shortbow`/`mace`/`dagger`；每区首次进入随机生成 3–4 名近战（干草叉/刀交替）、1–2 名弓箭手与巴尔哈（21,10）或巴伯（27,13）之一。`BanditAbilities` 注册 `bandit_strike`（1 格近战）与 `bandit_bow_shot`（2–5 格、需视线、冷却 1），土匪与首领均不设 `isBoss`（不占用蓝狼 Boss 胜利/绘制逻辑）。
- 未接入项（保持 story 边界）：巴尔哈的狠锤/强硕/节奏挥砍、巴伯的攻其不备/招架/灵敏等专属技能，首领掉落物（巨木棒/钱袋/1–5 级物品）与村长随机任务接取。`tests/test_bandit_camp.lua` 覆盖场景连通与交互格、随机阵容区间与双 Boss 出现、旅行/交互/往返、素材尺寸与轮廓规格、弓箭 2–5 格与近战 1 格 AI/RuleEngine 结算、地图五选项布局不重叠、入营与往返实体持久化；全量 **237 tests, 0 failures**，隔离烟测 2560×1440 通过，并完成隔离实机 2K 走查（地图选点→确认→营地渲染/战斗技能→营火面板→地图返村）与 1:1 局部截图审查。

### 序章过场：奥米乌斯走入废墟与游魂敌意标志

- 影响的文件: `src/story/intro_cutscene.lua`, `src/ui/story_cutscene.lua`, `src/story/audio.lua`, `src/assets/story/omi_walk.png` (新建), `src/assets/story/hostile_mark.png` (新建), `tests/test_intro_cutscene.lua`, `tests/test_story_audio.lua`, `SPEC.md`
- 开场先加 1.4 秒入场：奥米乌斯沿 8 帧行走条从西侧 (17.05, 12.18) 走到村中锚点 (20.0, 12.0)，落脚扬起尘土并配 7 声脚步音效；镜头随他平移，到位后交叉淡入持剑待机姿态，三段斩杀与音频时间整体顺延 1.4 秒（总时长 9.45 秒）。
- 三个游魂在他走近时依次飘入；2.80 秒到位后从 3.02 秒起，每个游魂头顶错开 0.13 秒弹出赤红「敌意」标志（弹出回弹、脉冲浮动、红色泛光与冲击环），被标记的游魂僵直颤抖、幽光加深，并伴随一次敌意音效；随后无缝接上原三段斩杀编排。
- 新增 8 格行走像素条 `omi_walk.png`（每格 80×80）与 32×38 敌意标志 `hostile_mark.png`；`src/story/audio.lua` 新增程序化 `step`、`hostile` 音效，`src/ui/story_cutscene.lua` 增加角色行走绘制、敌意标志层与脚步尘土。
- `tests/test_intro_cutscene.lua` 新增「开篇向右走到锚点」「三魂依次标记敌意后俯冲」「音频 cue 只触发一次」用例；全量 **230 tests, 0 failures**，隔离烟测 2560×1440 通过，隔离实机 2K 连续取帧核对行走、敌意标志与三段斩杀的衔接。

### 序章开场 CG 与点击继续对话

- 影响的文件: `src/story/intro_cutscene.lua` (新建), `src/ui/story_cutscene.lua` (新建), `src/assets/story/omi_blade.png` (新建), `src/assets/story/sword_arc.png` (新建), `src/assets/story/soul_ring.png` (新建), `src/assets/story/soul_wisp.png` (新建), `src/assets/story/blade_glint.png` (新建), `src/main.lua`, `src/ui/story_view.lua`, `src/ui/story_art.lua`, `src/ui/story_layout.lua`, `src/core/story_controls.lua`, `src/story/audio.lua`, `src/runtime_smoke.lua`, `tests/test_intro_cutscene.lua` (新建), `tests/test_story_audio.lua`, `tests/run_tests.lua`, `SPEC.md`, `AGENTS.md`
- 将原来 1 秒的 dispatch 占位动画替换为约 8 秒的编排序幕：黑场淡入、电影遮幅滑入、镜头以 4/3 整数像素倍率推近并缓慢平移、地点题字「序章 / 索尔比 · 废墟」淡入淡出；三个游魂依次从三个方向逼近，奥米乌斯拔剑、蓄力、一击一个斩碎，每一击都有独立的剑弧、命中停顿、镜头震动、冷色闪白、碎魂白影、冲击环、光晕与上飘魂火；收势后剑光淡回普通待机姿态。
- 新增手绘像素资产：奥米乌斯持大剑的 14 格姿态条 `omi_blade.png`（80×80：待机呼吸两变体、两段风起手、三组斩击/收招、回势、休息）、月牙剑弧 `sword_arc.png`、冲击环 `soul_ring.png`、四帧魂火 `soul_wisp.png` 与剑尖闪光 `blade_glint.png`。
- `src/story/intro_cutscene.lua` 为纯时间线数据（击杀时刻、姿态表、相机关键帧、镜头震动、闪白、遮幅、题字、倍率与音频 cue、跳过阈值），`src/ui/story_cutscene.lua` 负责世界层角色/特效绘制与屏幕层遮幅/题字/飘灰/提示；`storyIntro.phase` 仍保持 `dispatch → ready`，便于既有测试与烟测兼容。
- 过场结束后进入新的序章对话框：沿用奥米乌斯 3× 肖像与暗色剪影底板，文本逐字显示，右侧出现朱砂笔触 + 箭头的「点击继续」脉冲提示；鼠标点击任意处或 Enter/Space 继续，交接后的 0.35 秒内忽略误触；点击时遮幅收起、场景从 4/3 倍率平滑拉回原比例、底板与肖像上滑。
- 播放中左侧点击（0.35 秒后）或 Enter/Space 可跳过过场直达对话；`src/story/audio.lua` 新增 `blade_draw`、`blade_slash`、`soul_shatter` 三个程序化音效；`runtime_smoke.lua` 的首次截图延迟到过场定场帧并接受过场倍率，就绪截图等到对话文字打完。
- `tests/test_intro_cutscene.lua` 覆盖三段击杀节奏与相机归位、镜头震动/闪白/遮幅曲线、失焦倍率过渡、cue 只触发一次与游魂清理、跳过阈值、键盘跳过、全屏点击热区与对话防误触；全量 **228 tests, 0 failures**，隔离烟测与隔离实机（xdotool 点击）验证完整「过场→对话→选人→营地」流程。

### 合并 cryptocho 分支到 Hoslow（故事 M5 与 Thorsby 村庄共存）

- 影响的文件: `src/main.lua`, `src/systems/map_renderer.lua`, `src/ui/game_hud.lua`, `src/ui/story_view.lua`, `tests/test_thorsby.lua`, `tests/run_tests.lua`, `src/runtime_smoke.lua`, `tests/run_isolated_smoke.sh`, `SPEC.md`, `AGENTS.md`, `CHANGELOG.md`
- 将朋友的 cryptocho 分支（序章故事 M5、手绘场景与风格化 UI、218 测试）合入 Hoslow：重叠文件以 cryptocho 为主干，保留 Hoslow 的 Thorsby 像素村、PixelLab 素材、`test_thorsby` 与启动器兼容修复。
- 把 Thorsby 自由探索村重新接入 M5 的 `main.lua`：`currentMapType` 使用独立的 `"thorsby"` 避免与故事 `"village"` 冲突；故事模式的森林 `V` 路牌通过 `_captureStoryArea` 把森林存进 `storyAreaStates.forest`，`returnFromVillage` 用 `_restoreStoryAreaEntities` 恢复；非故事测试环境回退到 `_captureForestState`/`_restoreForestEntities`。
- Thorsby 内禁用故事地图与场景刷新（`openStoryMap` 返回 false、`refreshStoryScene` 跳过、HUD 隐藏 M 并显示「索尔比」标题）；检视面板改用新皮肤 `marginalia` 并保留村庄出口、林中索尔比小路与村民信息。
- `tests/test_thorsby.lua` 增加故事模式往返用例（`storyAreaStates.forest` 存取、村民清理、森林实体/迷雾/Boss 恢复），全量 **222 tests, 0 failures**；隔离烟测与实机走通「序章→木料旧路→东侧林地→V 路牌→索尔比→出口返林」。

### 索尔比验收反馈：村口贴近出生点、铁匠的破败小木屋

- 影响的文件: `src/core/forest_passage.lua`, `src/main.lua`, `src/data/thorsby.lua`, `src/assets/thorsby/objects/shabby_hut.png` (新建), `src/assets/thorsby/objects/anvil.png` (删除), `tests/test_thorsby.lua`, `SPEC.md`, `AGENTS.md`
- 索尔比村口路牌 `V` 改为按步行 BFS 距玩家出生点约 6 格放置（优先空地、避开敌人与教堂入口，保持与教堂 ≥4 格），首屏即可看到灯标；`generateForestCandidate` 先算出生点再放路牌。新增测试覆盖开阔地精确 6 格、隔墙不可达与真实生成森林。
- 用 PixelLab 16 候选中选出并替换铁匠旁的大铁砧：新的 64×74 `shabby_hut.png`（歪斜补丁木瓦屋顶、砖烟囱与一缕烟、柴火棚、石阶木门），在村中占据 5×3 阻挡脚印；铁匠改站到木屋门前。移除 `anvil.png` 与地图中的 `i` 锚点。

### 索尔比村庄场景（Thorsby）

- 影响的文件: `src/data/thorsby.lua` (新建), `src/components/npc.lua` (新建), `src/assets/thorsby/tileset/tileset.png`, `src/assets/thorsby/tileset/tileset.lua`, `src/assets/thorsby/objects/*.png`, `src/assets/thorsby/objects/campfire_sheet.png`, `src/assets/thorsby/npcs/*.png`, `src/assets/thorsby/fx/fire_glow.png`, `src/systems/map_renderer.lua`, `src/systems/render.lua`, `src/systems/input.lua`, `src/core/forest_passage.lua`, `src/core/boss_placement.lua`, `src/utils/map_generator.lua`, `src/main.lua`, `src/ui/game_hud.lua`, `src/runtime_smoke.lua`, `tests/test_thorsby.lua` (新建), `tests/run_tests.lua`, `tests/run_isolated_smoke.sh`
- 用 PixelLab 生成索尔比村庄素材：16px 草地/泥地 Wang 地面（修补三块接缝瓦片）、大帐篷、三种小帐篷、篝火（9 帧燃烧动画）、焦树两档、两种倒塌房屋、木料堆、营地补给、路牌、断栅栏、水井、铁砧，以及奥米乌斯、村长、木匠、铁匠与三名难民共 7 个 32px NPC 精灵；地面与物件统一黄昏冷色，篝火叠加闪烁的暖色加法光晕。
- `src/data/thorsby.lua` 记录 54×42 固定地图、独立地面层、物件锚点/阻挡脚印、草丛与石块散点、篝火位置与 10 个村民站位；`MapGenerator.generateMap("thorsby")` 返回浅拷贝。
- `MapRenderer:loadMap(mapData, mapType)` 支持 `"thorsby"`：按 ground 层做 Wang 拐角拼接（物件站在泥地上也保持无缝）、物件按底部中心 Y-sort 并参与前景半透明、树木沿用森林树变体、村口出口绘制灯标与归途箭头；地面散点用确定性哈希避免 16px 重复纹理。
- 森林新增可步行入口 `V`（与教堂 `E` 至少相距 10 格、避开敌人与 Boss 判定），踏入进入索尔比；村庄出口 `E` 返回森林并完整恢复地图、敌人、掉落物、Boss 引用与已探索迷雾。村庄为安全据点：整张地图可见、相机以 32×18 画面夹在场景内，离开时恢复森林视野范围。
- 村民为 `Solid + Npc + Renderable` 静态实体：阻挡移动、可被悬停检视姓名与身份，不参与回合/AI/攻击；`getEntityPositions` 纳入 NPC 绘制。
- HUD 目标栏在索尔比显示地名与「在篝火旁稍作休整」，检视面板支持村庄出口、林中通往索尔比的小路与 NPC。
- 隔离烟测加入 Thorsby 往返验证与两张实机截图（`thorsby_entrance`、`thorsby_camp`）；`tests/test_thorsby.lua` 覆盖地图连通性、入口距离、村民阻挡与森林状态恢复。

### 隔离烟测兼容当前 xvfb-run

- 影响的文件: `tests/run_isolated_smoke.sh`
- `private_xvfb_pids` 同时识别 `-auth FILE` 参数与 Xvfb 自身 `XAUTHORITY` 环境变量两种 xvfb-run 传参方式。
- 无窗口管理器的裸 Xvfb 下 SDL 不把桌面全屏报告为 fullscreen：在私有显示内启动 `/usr/bin/openbox` 辅助（存在时），随 Xvfb 退出。
### 风格化界面素材与布局整合

- 影响的文件: `CHANGELOG.md`, `src/assets/ui/NotoSerifCJKsc-SemiBold.otf`, `src/assets/ui/OFL-NotoSerifCJK.txt`, `src/assets/ui/atlas.png`, `src/assets/ui/belt.png`, `src/assets/ui/binding.png`, `src/assets/ui/blade.png`, `src/assets/ui/camp.png`, `src/assets/ui/carpenter_face.png`, `src/assets/ui/cell.png`, `src/assets/ui/compass.png`, `src/assets/ui/corners.png`, `src/assets/ui/dart.png`, `src/assets/ui/departure.png`, `src/assets/ui/elder_face.png`, `src/assets/ui/embers.png`, `src/assets/ui/empty_armor.png`, `src/assets/ui/empty_helmet.png`, `src/assets/ui/empty_main_hand.png`, `src/assets/ui/empty_off_hand.png`, `src/assets/ui/energy.png`, `src/assets/ui/fang.png`, `src/assets/ui/guard_face.png`, `src/assets/ui/journal.png`, `src/assets/ui/life.png`, `src/assets/ui/omi_face.png`, `src/assets/ui/pack.png`, `src/assets/ui/pine.png`, `src/assets/ui/ruins.png`, `src/assets/ui/socket.png`, `src/assets/ui/smith_face.png`, `src/assets/ui/sprig.png`, `src/assets/ui/swipe.png`, `src/assets/ui/sword_face.png`, `src/assets/ui/vermilion.png`, `src/assets/ui/wash.png`, `src/systems/inventory_ui.lua`, `src/ui/character_modal.lua`, `src/ui/game_hud.lua`, `src/ui/layout_2k.lua`, `src/ui/skin.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`, `tests/test_hud_art.lua`, `tests/test_icon_registry.lua`
- 接入风格化像素界面素材与中文字体，更新 HUD、角色面板、故事界面及背包的素材映射和版式。
- 增补界面素材注册与美术布局回归覆盖。

### 摄像机移动跟随修复

- 影响的文件: `src/ui/viewport.lua`, `src/systems/tween_system.lua`, `tests/test_controls.lua`, `tests/test_viewport_ui.lua`
- 摄像机在水平、垂直与多格补间期间直接跟随角色绘制位置；被新移动打断时从当前动画位置续接，避免回跳。
- 回归覆盖斜向、连续键盘移动、鼠标路径移动、动画中断、多格位移及鼠标/迷雾坐标对齐。

### M5 幸存者精力基准与狼突收尾

- 影响的文件: `src/main.lua`, `tests/test_story_runtime_callbacks.lua`
- 幸存者初始精力在装备与被动重算前写入：大剑 50、守卫 40；等级提升仍按原规则增加 5 点上限。
- 狼突通过真实能力事件触发限时动作与音效，演出结束时将位置补间固定在落点；新增能量重算、动作落点和死亡后按 R 返回幸存者选择回归。

### M5 三圣一教堂场景美术

- 影响的文件: `src/assets/story/church/*.png`, `src/ui/story_church.lua`, `src/systems/map_renderer.lua`, `src/ui/story_art.lua`, `src/ui/story_view.lua`
- 为既有教堂地图加入手绘中殿地面、彩窗、长椅、讲坛、圣龛与灯具，并沿用探索迷雾及墙格遮挡深度。
- 教堂场景标出已探索的奥米乌斯和林地出口，不改地图通行规则。

### M5 教堂地图返林与森林方向线索

- 影响的文件: `src/main.lua`, `src/story/prologue.lua`, `tests/test_story_runtime_callbacks.lua`, `tests/test_prologue.lua`
- 教堂内地图开放已知的免费林地往返；教堂目标与札记按当前地点指引，避免残留村庄目标或重复重逢信息。
- 首次进入新生成的林地后才通过 `BossHint` 显示狂怒蓝狼方向；复用已有一次性战斗反馈，不在村庄/车队剧透，也不在击败后重报。

### M5 启动烟测与人工游玩入口

- 影响的文件: `src/runtime_smoke.lua`, `src/runtime_smoke_art.lua`（删除）, `src/runtime_smoke_extended.lua`（删除）, `src/runtime_smoke_story.lua`（删除）, `tests/run_isolated_smoke.sh`, `tests/test_story_runtime_callbacks.lua`
- 自动烟测收敛为原作序章开场、原生 2560×1440 呈现与音频启动检查，可选捕获开场及派遣完成帧；删除脚本化玩法和测试场景替身。
- 私有 Xvfb 启动器增加正常交互 `--play` 模式，为人工 X11 操作提供隔离连接信息；受限启动烟测仍独立运行。
- 增加规则级可选蓝狼死亡回归：验证奖励经验、教堂往返后的森林持久化，并确认击败狼不会结束故事流程。

### M5 地图边界与旅行浮字清理

- 影响的文件: `src/systems/map_renderer.lua`, `src/systems/combat_feedback.lua`, `src/main.lua`, `tests/test_controls.lua`, `tests/test_combat_feedback.lua`, `tests/test_story_runtime_callbacks.lua`
- 地图外坐标视为阻挡格；回归覆盖 60×60 森林边界及已完成控制判定的玩家/角色移动。
- 地图切换时清除短暂战斗浮字，保留战斗日志；营火休息仍只叙述安稳休息与期限风险，不承诺恢复伤势。

### M5 木料回退与瞄准界面可读性

- 影响的文件: `src/story/prologue.lua`, `tests/test_prologue.lua`, `src/ui/story_art.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`
- 交付前可把木料从车旁带走再放回，货物日志原位更新；领奖后车厢关闭回退选项。大剑身份卡明确比守卫多 10 点精力。
- 瞄准时隐藏故事姓名牌和交互热区；建筑只有实际遮住角色时淡化，札记按最新记录完整排版，奖励面板列出金币与声望。

### M5 Dock 鼠标与模态键盘回调修复

- 影响的文件: `src/main.lua`
- 世界控制台优先接收 K/背包 dock 的开关点击；角色与背包模态保留各自键盘重复导航，不把 M/J/F 透传为世界交互。
- 蓝狼动作期间对鼠标、地图和战术输入统一加锁；遮挡重叠尸体时，点击敌人仍优先攻击。
- 教堂往返的森林落点排除入口触发格；序章和启程结局根视图的 Escape 退出，重复 Escape 与结局 Backspace 不误触。

### M5 叙事运行时与安全区域往返

- 影响的文件: `src/main.lua`, `src/core/run_lifecycle.lua`, `src/core/story_areas.lua`, `src/core/story_controls.lua`, `src/data/prototypes/entities.lua`, `src/ui/game_hud.lua`, `src/ui/names.lua`, `tests/run_tests.lua`, `tests/test_boss_spawn.lua`, `tests/test_controls.lua`, `tests/test_forest_generation.lua`, `tests/test_story_areas.lua`, `tests/test_story_controls.lua`, `tests/test_story_runtime_callbacks.lua`
- 将序章接入 ECS：村庄开局与角色确认、现有大剑技能/装备、守卫 +3 物理伤害与 40 点精力开局、游魂遭遇及狼战后继续探索。
- 命名区域按地点保存地图、迷雾、物品、敌人状态与效果来源；校验安全落脚并避免把森林教堂入口当作返回落点。
- 接入 M/J/F、故事面板键鼠和远处 NPC 自动寻路；动作演出期间锁定键鼠战术输入，遮挡敌人时优先攻击。
- 保留背包与角色面板键盘导航；根序章/启程结局按 Escape 退出，取消修复失败时保留当前世界。
- 针对延迟森林旅行、地图生成失败、面板输入与跨区效果来源新增定向回归。

### M5 序章故事状态与地图旅程

- 影响的文件: `src/story/prologue.lua`, `tests/test_prologue.lua`, `tests/run_tests.lua`
- 串联身份选择、奥米乌斯三日期限、木料请求、货车调查、报信/交货和教堂重逢；所有分支可返回，不依赖击杀蓝狼。
- 游戏内时间改为分钟：世界行动每次 +1 分钟、旅程按路线计时、营火休息明确预览 8 小时及期限风险。
- 地图出发需确认，旅途费用在到达后提交；单独记录货物、报告、字条、狼线索与工地状态。
- 注册独立序章状态回归，覆盖路线、奖励互斥、期限及回归次数。

### 序章程序化音效

- 影响的文件: `src/conf.lua`, `src/story/audio.lua`, `tests/run_tests.lua`, `tests/test_story_audio.lua`, `tests/run_isolated_smoke.sh`
- 为序章新增本地合成音效与环境声；缺少 LÖVE 音频后端时安全静默。
- 隔离烟测将 OpenAL null 驱动限制在私有子进程，避免触碰用户桌面音频设备。
- 注册音频单元测试，覆盖后端缺失、循环环境音与技能/场景提示音。

### 索尔比场景与叙事界面美术

- 影响的文件: `src/assets/story/*.png`, `src/story/scenes.lua`, `src/ui/story_art.lua`, `src/ui/story_images.lua`, `src/ui/story_layout.lua`, `src/ui/story_view.lua`
- 为废墟、营地、运木车现场、角色肖像与世界地图补齐场景素材和交互对象布局。
- StoryArt 接入地面、物件、幸存者、游魂及蓝狼动作绘制；2K 故事面板提供幸存者选择、地图、札记和交互目标。

### 修正背包首次焦点与烟测退出

- 影响的文件: `src/main.lua`, `src/runtime_smoke.lua`, `SPEC.md`, `tests/test_inventory_view.lua`
- 首次打开背包时，先按当前鼠标位置播种焦点，再处理轮询移动；指针停在 HUD 或黑边时保留首格键盘光标，进入黑边仍会清除过期悬停。
- 烟测完成后通过真实 Escape 回调退出，并确认无面板、背包或瞄准；若回调后仍继续更新则快速报错。清理已不可达的重复 Escape 分支。

### 固定 2K 布局按比例呈现

- 影响的文件: `SPEC.md`, `src/conf.lua`, `src/main.lua`, `src/systems/inventory_ui.lua`, `src/systems/render.lua`, `src/ui/character_modal.lua`, `src/ui/game_hud.lua`, `src/ui/viewport.lua`, `tests/test_controls.lua`, `tests/test_hud_art.lua`, `tests/test_inventory_view.lua`, `tests/test_layout_2k.lua`, `tests/test_viewport_ui.lua`
- 普通启动不再因桌面窗口或绘图区域不是 2560×1440 而退出；唯一 authored 2K 布局在其他尺寸使用居中的等比呈现与同一逆向鼠标映射。绘制严格裁切到画布，黑边不参与悬停、点击、拾取或瞄准；世界仍使用原有逻辑 5× 缩放。烟测错误处理仅由 `--smoke` 提前安装，正常启动保留 LÖVE 默认错误界面。
- 增加 2K identity、1080p、更大画布、非 16:9 黑边、HUD/角色悬停、背包与世界/瞄准点击回归；不运行小分辨率 GUI 测试。
- 角色面板使用同一悬停逆变换；属性/技能提交只调用一次 progression 验证操作，组件、状态、显示与回调错误不再被静默吞掉。

### 按需烟测与确定性森林重试

- 影响的文件: `src/conf.lua`, `src/main.lua`, `src/runtime_smoke.lua`, `src/runtime_smoke_extended.lua`, `tests/run_isolated_smoke.sh`, `tests/run_tests.lua`, `tests/test_controls.lua`, `tests/test_forest_generation.lua`, `tests/test_icon_registry.lua`
- 普通启动不加载烟测、扩展或美术夹具；`--smoke` 保留真实桌面无边框 2K 启动、首帧呈现/输入和截图尺寸检查。移除逐帧模式验证、重复日志及仅复述固定常量的 shell 检查，保持私有 Xvfb、认证隔离、真实显示尺寸与环境校验。
- 森林入口或可达首领无效时最多按确定性种子重生成五次，失败返回具体原因，验证通过前不触碰 ECS；保留掉落物占格回退，不捕获地图生成器程序错误。移除对已删除图标文件的断言，继续验证当前实际资源与不加载旧纹理。

### Escape 直接退出

- 影响的文件: `src/main.lua`, `tests/run_tests.lua`, `tests/test_controls.lua`, `tests/test_escape_exit.lua`
- 单次 Escape 依次关闭角色面板、关闭背包、取消瞄准；没有活动层时干净退出且不耗回合。胜利/失败界面直接退出，不改动 Enter 继续探索；关闭背包后物品仍保留在原格，重复 Escape 不触发动作。

### 无边框全屏与启动兼容

- 影响的文件: `src/conf.lua`, `src/main.lua`, `src/runtime_smoke_extended.lua`, `tests/test_controls.lua`
- 默认使用桌面无边框全屏，不切换显示器分辨率。窗口与绘图区域均为 2560×1440 时，普通启动不再因系统未授予全屏而退出。
- 隔离测试仍检查实际的无边框全屏状态、固定尺寸及绘图区域。

### 底部操作台、背包键鼠与消耗品

- 影响的文件: `src/main.lua`, `src/ui/layout_2k.lua`, `src/systems/inventory_ui.lua`, `src/systems/inventory_system.lua`, `src/runtime_smoke_extended.lua`, `tests/test_layout_2k.lua`, `tests/test_inventory_view.lua`, `tests/test_equipment.lua`
- 左键点击技能图标或编号即可选择、切换和取消瞄准；点击角色或背包按钮开关面板，操作台点击不再传给地图或丢弃手持物品。
- 左键拿起后点对应装备槽穿戴，右键直接装备或使用，空手点击装备槽卸下。背包放不下换回的装备时保留原状。悬停、提示与快捷键使用同一个焦点，方向键接管后静止鼠标不抢回焦点。
- 眩晕时尝试使用有效消耗品只跳过一次行动，不扣物品、不触发疗效。满资源且没有可解除状态的无效尝试不耗回合。

### 教堂入口与森林实体恢复

- 影响的文件: `src/core/forest_passage.lua`, `src/main.lua`, `src/runtime_smoke.lua`, `tests/test_boss_spawn.lua`, `tests/test_run_lifecycle.lua`
- 入口选址避开已选定的敌人。进教堂前优先预留四邻地板，四邻都被占用时改选最近的空闲地板；整张地图都无处落脚时保留森林，不销毁实体或逐帧重试。
- 回到森林后更新首领的两个实体引用，以及玩家和恢复实体身上残留效果的来源。

### 行动提交、韧性与掉落物占格

- 影响的文件: `src/components/stats.lua`, `src/core/rule_engine.lua`, `src/core/occupancy.lua`, `src/core/greatsword.lua`, `src/core/wolf_abilities.lua`, `src/systems/input.lua`, `tests/test_combat.lua`, `tests/test_controls.lua`, `tests/test_greatsword.lua`, `tests/test_wolf_abilities.lua`
- 大剑架势和残酷训练各自提供 5 点韧性，同时生效时控制抗性提高 10 个百分点。反复重算或卸下装备不改变基础韧性。
- 施放时先检查技能可用性与目标，再检定控制。预览、取消和无效请求不消耗回合；按键和轮询拾取共用眩晕检查。
- 击退、困惑踉跄、蓝狼扑击和大剑位移允许经过或落在普通掉落物上，有阻挡标记的物品及角色仍会阻挡。

### 原生 2K 全屏与战术界面重制

- 影响的文件: `src/conf.lua`, `src/config.lua`, `src/core/coordinates.lua`, `src/main.lua`, `src/systems/input.lua`, `src/systems/map_renderer.lua`, `src/ui/viewport.lua`, `tests/test_controls.lua`, `AGENTS.md`, `SPEC.md`, `CHANGELOG.md`
- 界面与显示: `src/data/definitions/item.lua`, `src/data/prototypes/entities.lua`, `src/runtime_smoke.lua`, `src/runtime_smoke_art.lua`, `src/runtime_smoke_extended.lua`, `src/systems/combat_feedback.lua`, `src/systems/inventory_ui.lua`, `src/systems/render.lua`, `src/ui/character_modal.lua`, `src/ui/game_hud.lua`, `src/ui/skin.lua`, `src/ui/layout_2k.lua`, `src/ui/names.lua`
- 测试与实机采图: `tests/run_isolated_smoke.sh`, `tests/run_tests.lua`, `tests/test_combat_feedback.lua`, `tests/test_hud_art.lua`, `tests/test_inventory_view.lua`, `tests/test_sprite_render.lua`, `tests/test_viewport_ui.lua`, `tests/test_icon_registry.lua`, `tests/test_layout_2k.lua`
- 游戏与自动验证共用 2560×1440 独占全屏，移除旧窗口、自动缩放和多尺寸测试路径。私有显示守卫按独立认证文件确认本次 Xvfb，避免误认其他会话。
- 世界每格 80 px，移动、预览和点击使用同一相机。屏幕层绘制清晰中文和错层伤害，遮挡角色的前景树透明，树下保留草地。
- 底部行动条集中生命、精力、技能与状态；战报收在左侧，右侧按需显示检视、角色和背包。首领只保留一根血条，结算不残留战斗浮字。
- 六项大剑技能一页显示。修复背包拿起物品后取消丢失，保留半透明品级和独立焦点。
- 狼跃落点和前踏斩踏步后的攻击范围使用与预览一致的判定；关闭的检视区不再拦截场景点击。`src/core/rule_engine.lua` 的技能位移允许落在非阻挡掉落物所在格，保持物品原位。

### M4 原画、独立图标与像素材质

- 影响的文件: `src/assets/sprites/drop_armor.png`, `src/assets/sprites/drop_bandage.png`, `src/assets/sprites/drop_potion.png`, `src/assets/sprites/drop_weapon.png`, `src/assets/sprites/goblin.png`, `src/assets/sprites/mad_blue_wolf.png`, `src/assets/sprites/orc.png`, `src/assets/sprites/player_greatsword.png`, `src/assets/sprites/rat.png`, `src/assets/sprites/passage.png`
- 技能与状态: `src/assets/icons/skill_basic_attack.png`, `src/assets/icons/skill_brutal_training.png`, `src/assets/icons/skill_gs_stance.png`, `src/assets/icons/skill_heavy_cleave.png`, `src/assets/icons/skill_step_slash.png`, `src/assets/icons/skill_wolf_leap.png`, `src/assets/icons/status_bleed.png`, `src/assets/icons/status_confused.png`, `src/assets/icons/status_stance.png`, `src/assets/icons/status_stun.png`, `src/assets/icons/status_brutal_training.png`, `src/assets/icons/status_burning.png`, `src/assets/icons/status_passive_strength.png`, `src/assets/icons/status_shield.png`, `src/assets/icons/status_stance_heavy.png`, `src/assets/icons/status_stance_light.png`, `src/assets/icons/status_strength.png`
- 装备与消耗品: `src/assets/icons/item_consumable_bandage.png`, `src/assets/icons/item_consumable_energy_potion.png`, `src/assets/icons/item_consumable_health_potion.png`, `src/assets/icons/item_equipment_chainmail.png`, `src/assets/icons/item_equipment_iron_helmet.png`, `src/assets/icons/item_equipment_leather_armor.png`, `src/assets/icons/item_weapon_battle_axe.png`, `src/assets/icons/item_weapon_dagger.png`, `src/assets/icons/item_weapon_fire_wand.png`, `src/assets/icons/item_weapon_greatsword.png`, `src/assets/icons/item_weapon_iron_sword.png`, `src/assets/icons/item_weapon_longbow.png`, `src/assets/icons/item_weapon_longsword.png`, `src/assets/icons/item_weapon_mace.png`, `src/assets/icons/item_weapon_shortsword.png`, `src/assets/icons/item_weapon_spear.png`
- 地面及头顶小图: `src/assets/icons/ground/item_consumable_bandage.png`, `src/assets/icons/ground/item_consumable_energy_potion.png`, `src/assets/icons/ground/item_consumable_health_potion.png`, `src/assets/icons/ground/item_equipment_chainmail.png`, `src/assets/icons/ground/item_equipment_iron_helmet.png`, `src/assets/icons/ground/item_equipment_leather_armor.png`, `src/assets/icons/ground/item_weapon_battle_axe.png`, `src/assets/icons/ground/item_weapon_dagger.png`, `src/assets/icons/ground/item_weapon_fire_wand.png`, `src/assets/icons/ground/item_weapon_greatsword.png`, `src/assets/icons/ground/item_weapon_iron_sword.png`, `src/assets/icons/ground/item_weapon_longbow.png`, `src/assets/icons/ground/item_weapon_longsword.png`, `src/assets/icons/ground/item_weapon_mace.png`, `src/assets/icons/ground/item_weapon_shortsword.png`, `src/assets/icons/ground/item_weapon_spear.png`, `src/assets/icons/overhead/status_bleed.png`, `src/assets/icons/overhead/status_brutal_training.png`, `src/assets/icons/overhead/status_burning.png`, `src/assets/icons/overhead/status_confused.png`, `src/assets/icons/overhead/status_passive_strength.png`, `src/assets/icons/overhead/status_shield.png`, `src/assets/icons/overhead/status_stance.png`, `src/assets/icons/overhead/status_stance_heavy.png`, `src/assets/icons/overhead/status_stance_light.png`, `src/assets/icons/overhead/status_strength.png`, `src/assets/icons/overhead/status_stun.png`
- 面板、槽位与题图: `src/assets/ui/cell.png`, `src/assets/ui/empty_armor.png`, `src/assets/ui/empty_helmet.png`, `src/assets/ui/empty_main_hand.png`, `src/assets/ui/empty_off_hand.png`, `src/assets/ui/engraving.png`, `src/assets/ui/gameover.png`, `src/assets/ui/insignia_helmet.png`, `src/assets/ui/insignia_satchel.png`, `src/assets/ui/insignia_wolf.png`, `src/assets/ui/lock.png`, `src/assets/ui/panel_9slice.png`, `src/assets/ui/plate_soft.png`, `src/assets/ui/socket.png`, `src/assets/ui/tex_slate.png`, `src/assets/ui/tex_void.png`, `src/assets/ui/victory.png`
- 移除旧框及生成脚本: `src/assets/ui/button_a.png`, `src/assets/ui/button_b.png`, `src/assets/ui/button_c.png`, `src/assets/ui/button_d.png`, `src/assets/ui/character_frame.png`, `src/assets/ui/end_banner.png`, `src/assets/ui/gear_frame.png`, `src/assets/ui/inventory/generate_art.py`, `src/assets/ui/inventory/ghost_armor.png`, `src/assets/ui/inventory/ghost_helmet.png`, `src/assets/ui/inventory/ghost_main_hand.png`, `src/assets/ui/inventory/ghost_off_hand.png`, `src/assets/ui/inventory/inv_l_cell.png`, `src/assets/ui/inventory/inv_l_corner.png`, `src/assets/ui/inventory/inv_l_edge.png`, `src/assets/ui/inventory/inv_l_fill.png`, `src/assets/ui/inventory/inv_l_socket.png`, `src/assets/ui/inventory/inv_s_cell.png`, `src/assets/ui/inventory/inv_s_corner.png`, `src/assets/ui/inventory/inv_s_edge.png`, `src/assets/ui/inventory/inv_s_fill.png`, `src/assets/ui/inventory/inv_s_socket.png`, `src/assets/ui/main_frame.png`, `src/assets/ui/medieval_frame_atlas.png`, `src/assets/ui/status_bar.png`
- 使用 PixelLab 与 `generate_image` 重制角色、掉落、图标、界面纹理和结局题图；面板按固定细边拼接，技能槽四边闭合。

### 交付规则、战斗回归与历史图标清理

- 影响的文件: `AGENTS.md`, `SPEC.md`, `src/core/rule_engine.lua`, `tests/test_combat.lua`, `src/assets/defend.png`, `src/assets/fireball.png`, `src/assets/heal.png`, `src/assets/hit.png`
- 交付前提交已完成的改动，并验证 Git 工作区和暂存区干净。
- 纳入此前漏交的控制效果结算，避免在效果派发和处理器重复掷骰；保留显式允许空目标的能力，新增确定性回归。
- 删除四张无运行时或打包引用的旧能力图标，保留仍在使用的图集、世界贴图和回退素材。

### M4 森林角色与战斗界面可读性精修

- 影响的文件: `src/ui/game_hud.lua`, `src/ui/character_modal.lua`, `src/ui/skin.lua`, `src/systems/combat_feedback.lua`, `src/runtime_smoke_art.lua`, `src/runtime_smoke_extended.lua`, `tests/run_tests.lua`, `tests/test_combat_feedback.lua`, `tests/test_hud_art.lua`, `tests/test_inventory_view.lua`, `tests/test_viewport_ui.lua`
- 角色素材: `src/assets/sprites/player_greatsword.png`, `src/assets/sprites/goblin.png`, `src/assets/sprites/orc.png`, `src/assets/sprites/rat.png`。使用 PixelLab 调整主要明暗和边缘，使角色在草地和树旁都更易辨认。
- 图标素材: `src/assets/icons/skill_basic_attack.png`, `src/assets/icons/skill_step_slash.png`, `src/assets/icons/skill_heavy_cleave.png`, `src/assets/icons/skill_gs_stance.png`, `src/assets/icons/skill_wolf_leap.png`, `src/assets/icons/skill_brutal_training.png`, `src/assets/icons/status_bleed.png`, `src/assets/icons/status_stun.png`, `src/assets/icons/status_confused.png`, `src/assets/icons/status_stance.png`。使用 `generate_image` 重绘并整理透明背景；玩家和首领状态条接入对应图标，状态反馈使用中文显示名。
- 框体素材: `src/assets/ui/gear_frame.png`, `src/assets/ui/main_frame.png`, `src/assets/ui/status_bar.png`, `src/assets/ui/end_banner.png`, `src/assets/ui/button_a.png`, `src/assets/ui/button_b.png`, `src/assets/ui/button_c.png`, `src/assets/ui/button_d.png`。裁掉多余边条、修正真正的内容内缩，首领血条与结算标题不再压住装饰框。

### 装备栏与背包像素界面

- 影响的文件: `src/systems/inventory_ui.lua`, `src/ui/skin.lua`, `tests/test_inventory_view.lua`, `tests/run_tests.lua`
- 像素素材: `src/assets/ui/inventory/generate_art.py`, `src/assets/ui/inventory/ghost_armor.png`, `src/assets/ui/inventory/ghost_helmet.png`, `src/assets/ui/inventory/ghost_main_hand.png`, `src/assets/ui/inventory/ghost_off_hand.png`, `src/assets/ui/inventory/inv_l_cell.png`, `src/assets/ui/inventory/inv_l_corner.png`, `src/assets/ui/inventory/inv_l_edge.png`, `src/assets/ui/inventory/inv_l_fill.png`, `src/assets/ui/inventory/inv_l_socket.png`, `src/assets/ui/inventory/inv_s_cell.png`, `src/assets/ui/inventory/inv_s_corner.png`, `src/assets/ui/inventory/inv_s_edge.png`, `src/assets/ui/inventory/inv_s_fill.png`, `src/assets/ui/inventory/inv_s_socket.png`
- 边框四角锚定，直边和底纹平铺；背包格与装备槽使用两套尺寸的专用画片，四个空装备槽各有剪影。
- 品级以槽内半透明底染和细边显示，保留物品原色；键盘选中和鼠标悬停使用单独轮廓。
- 旧 PixelLab 皮肤保留，修复九切片底边丢失并按整数素材倍率绘制大屏边框。

### 2K 大屏与动态窗口缩放

- 影响的文件: `src/main.lua`, `src/ui/viewport.lua`, `src/ui/game_hud.lua`, `src/ui/character_modal.lua`, `src/systems/input.lua`, `src/systems/map_renderer.lua`, `src/systems/render.lua`, `src/runtime_smoke.lua`, `src/runtime_smoke_extended.lua`, `tests/run_tests.lua`, `tests/run_isolated_smoke.sh`, `tests/test_controls.lua`, `tests/test_viewport_ui.lua`
- 大屏桌面默认启动更大的可调整窗口，不开启全屏。世界采用整数倍像素缩放，HUD 和角色面板按视口适配，迷雾规则不变。
- 地图绘制、树木悬停、瞄准预览和鼠标点击共用相机与窗口变换，覆盖窗口尺寸和位移动画同时变化的情况。
- 新增 2560×1440、桌面自适应启动和动态缩放冒烟；图形验证在校验显示和会话环境后才启动游戏。

### 大剑森林试玩与疯狂蓝狼

- 影响的文件: `src/main.lua`, `src/runtime_smoke.lua`, `src/components/ability.lua`, `src/components/stats.lua`, `src/core/rule_engine.lua`, `src/core/greatsword.lua`, `src/core/progression.lua`, `src/core/run_lifecycle.lua`, `src/core/boss_placement.lua`, `src/core/ai_abilities.lua`, `src/core/wolf_abilities.lua`, `src/data/definitions/ability.lua`, `src/data/definitions/buff.lua`, `src/data/definitions/effect.lua`, `src/data/definitions/item.lua`, `src/data/definitions/weapon.lua`, `src/data/prototypes/entities.lua`, `src/systems/ai.lua`, `src/systems/combat_feedback.lua`, `src/systems/input.lua`, `src/systems/inventory_system.lua`, `src/systems/movement.lua`, `src/systems/recovery.lua`, `src/ui/character_modal.lua`, `src/ui/game_hud.lua`, `tests/run_tests.lua`, `tests/test_boss_spawn.lua`, `tests/test_combat.lua`, `tests/test_combat_feedback.lua`, `tests/test_controls.lua`, `tests/test_equipment.lua`, `tests/test_greatsword.lua`, `tests/test_progression.lua`, `tests/test_run_lifecycle.lua`, `tests/test_wolf_abilities.lua`
- 统一命中、护甲、穿甲、格挡和暴击结算，加入流血、眩晕、混乱和撞墙伤害。大剑技能使用固定热键，邻格敌人支持撞击或点击普攻。
- 点击按最近一次画出的相机换算格位，避免角色移动动画期间瞄准偏一格。
- 玩家开局装备大剑并携带药水、绷带。装备改变属性，消耗品通过规则层生效，战斗飘字和日志显示关键结果。
- 休息、升级、属性点和技能解锁接入回合、状态栏与 `K` 面板。森林生成可达的蓝狼，并通过方向提示、三种不同距离的能力及首领血条构成遭遇。
- 胜利后可继续探索，死亡或胜利可用 `R` 开始独立的新一局。
- 运行测试文件: `src/runtime_smoke_extended.lua`。在实际窗口帧中验证战斗、物品、成长、首领、胜败与重开，并可采集界面截图。

### 暗色像素界面与森林资产

- 影响的文件: `src/components/renderable.lua`, `src/systems/render.lua`, `src/systems/inventory_ui.lua`, `src/ui/skin.lua`, `src/ui/game_hud.lua`, `src/ui/character_modal.lua`, `src/data/prototypes/entities.lua`, `src/data/definitions/item.lua`, `tests/test_sprite_render.lua`
- 字体与皮肤: `src/assets/fonts/NotoSansCJKsc-Regular.otf`, `src/assets/fonts/OFL-NotoSansCJK.txt`, `src/assets/ui/medieval_frame_atlas.png`, `src/assets/ui/main_frame.png`, `src/assets/ui/status_bar.png`, `src/assets/ui/end_banner.png`, `src/assets/ui/gear_frame.png`, `src/assets/ui/character_frame.png`, `src/assets/ui/button_a.png`, `src/assets/ui/button_b.png`, `src/assets/ui/button_c.png`, `src/assets/ui/button_d.png`
- 世界素材: `src/assets/sprites/player_greatsword.png`, `src/assets/sprites/rat.png`, `src/assets/sprites/goblin.png`, `src/assets/sprites/orc.png`, `src/assets/sprites/mad_blue_wolf.png`, `src/assets/sprites/drop_weapon.png`, `src/assets/sprites/drop_armor.png`, `src/assets/sprites/drop_potion.png`, `src/assets/sprites/drop_bandage.png`
- HUD 图标: `src/assets/icons/skill_basic_attack.png`, `src/assets/icons/skill_step_slash.png`, `src/assets/icons/skill_heavy_cleave.png`, `src/assets/icons/skill_gs_stance.png`, `src/assets/icons/skill_wolf_leap.png`, `src/assets/icons/skill_brutal_training.png`, `src/assets/icons/status_bleed.png`, `src/assets/icons/status_stun.png`, `src/assets/icons/status_confused.png`, `src/assets/icons/status_stance.png`
- PixelLab 像素面板使用九切片和中文字体；角色与拾取物底部居中并沿用 Y 排序，贴图缓存使用最近邻过滤和缺图回退。

### 试玩前置修复：森林掉落与教堂往返

- 影响的文件: `src/main.lua`, `src/runtime_smoke.lua`, `src/systems/weapon_system.lua`, `src/systems/map_renderer.lua`, `src/systems/render.lua`, `src/utils/map_generator.lua`, `src/data/definitions/item.lua`, `tests/run_tests.lua`, `tests/test_preflight.lua`
- 无武器时安全使用徒手数据；教堂元数据经 LÖVE 虚拟文件系统读取。
- 森林掉落包含武器、护甲、药剂和绷带；只在可见格绘制，位于树木和角色下方。
- 教堂往返保留森林布局、幸存者、掉落和探索记录；返回入口旁非占用的可通行格。
- 加入 LuaJIT 单元测试入口及 Xvfb 实际运行的教堂往返冒烟测试。

### 多树变体渲染系统

- 影响的文件: `src/assets/tileset.lua`, `src/systems/map_renderer.lua`, `src/main.lua`
- `tileset.lua` 新增第二棵 scene_tile (38x74 松树)，与原 70x98 大树共存
- `MapRenderer` 从单树 sprite 重构为多变体系统：`treeVariants` 数组存储所有变体数据
- `init()` 遍历所有 `scene_tile` 条目加载 quad，共享同一纹理时用 `imageCache` 避免重复加载
- `loadMap()` 为每棵树 tile 随机分配变体索引（`treeVariantMap[y][x]`）
- `getTreePositions()` 返回的树数据新增 `variant` 字段
- `drawSingleTree()` 根据 `tree.variant` 选择对应 image/quad/offset 绘制
- `main.lua` 透视效果和鼠标悬停检测从旧的全局 `treeRegionW/H` 改为按变体查找

### 自动寻路移动与敌人检测中断

- 影响的文件: `src/systems/input.lua`, `src/systems/turn.lua`
- 点击远处格子时自动寻路并逐步移动到目标位置
- 每步移动消耗一个回合，敌人回合后等待移动动画完成再继续下一步
- 移动过程中检测视野内敌人（13x13 区域，切比雪夫距离 ≤ 6）
- 检测到敌人时立即停止自动移动，改为单步移动
- 视野内有敌人时，点击远处位置只移动一格（单步移动）
- 视野内无敌人时，点击远处位置开始自动移动（一回合一格连续移动）
- 按键或点击新位置时取消当前自动移动
- 碰撞时自动停止移动
- `InputSystem` 新增 `TurnEnd` 事件监听，实现事件驱动的自动移动流程
- 新增方法：`startAutoMove`、`autoMoveStep`、`hasEnemyInSight`、`stopAutoMove`
- 寻路不再被敌人实体阻挡，只检查地图障碍物

### 战争迷雾系统

- 影响的文件: `src/systems/fog_of_war.lua` (新建), `src/systems/map_renderer.lua`, `src/systems/render.lua`, `src/main.lua`
- 新建 `FogOfWar` 系统，管理地图可见性和探索状态
- 视野范围：7格（chebyshevDistance ≤ 7，15×15 方格）
- 三种可见性状态：视野内（完全可见）、已探索（半透明迷雾）、未探索（完全黑色）
- `MapRenderer:draw()` 新增 `fogOfWar` 参数，绘制迷雾覆盖层
- `RenderSystem:drawSingleEntity()` 和 `drawHealthBars()` 新增可见性检查，视野外敌人不绘制
- 树精灵渲染支持迷雾效果，已探索区域的树自动变暗
- Bug 修复：`getEntityPositions()` 中 `result.entityId` 修正为 `result.id`

### 敌人 AI 视觉系统

- 影响的文件: `src/components/ai_state.lua` (新建), `src/systems/ai.lua` (重写), `src/systems/render.lua`, `src/data/prototypes/entities.lua`
- 新增 `AIState` 组件，追踪敌人行为状态：`idle` / `alerted` / `chasing`
- `AISystem` 重写为三状态状态机：
  - `idle`：随机移动，每帧检测视野（11×11 格，切比雪夫距离 5）
  - `alerted`：发现玩家后进入，头顶显示红色感叹号，等待 1 回合
  - `chasing`：使用 A* 寻路靠近玩家，相邻时释放技能攻击
  - 视线检测使用 Bresenham 算法，被墙壁遮挡不触发发现
  - 失去玩家视野且到达最后已知位置后回到 `idle`
- `RenderSystem` 新增 `_drawAlert(x, y)` 函数，在敌人头顶绘制红色圆形 + 白色 "!"
- `getEntityPositions()` 返回值新增 `isAlerted` 字段
- 敌人原型（goblin/rat/orc）新增 `AIState` 组件

### 背包 UI 自适应缩放

- 影响的文件: `src/systems/inventory_ui.lua`
- 布局函数（`gridX/Y`、`slotScreenX/Y`、`gridPanelWidth/Height`、`equipPanelX/Width`）新增 `scale` 参数
- 新增 `getScale()` 函数，根据窗口大小与参考分辨率（640×480）计算缩放比例
- 新增 `getScaledSmallFont(scale)` 动态生成缩放后的字体
- `draw()` 中 `SLOT_SIZE`、`SLOT_GAP`、`PANEL_PAD`、`TITLE_H` 等常量均乘以缩放比例
- 所有交互函数（`_gridPosAt`、`_getEquipSlotAt`、`_drawTooltip`、`_showTooltip`）同步适配缩放

### Y 坐标排序渲染（透视效果）

- 影响的文件: `src/main.lua`, `src/systems/map_renderer.lua`, `src/systems/render.lua`
- 渲染顺序从固定顺序（实体→树）改为按 y 坐标分层绘制：每层先画树再画实体，y 大的后画（在前）
- `MapRenderer` 新增 `getTreePositions()` 返回视口内树位置列表，`drawSingleTree(tree, alpha)` 支持透明度参数
- `RenderSystem` 新增 `getEntityPositions(world)` 返回实体位置列表（含 `logicY` 字段），`drawSingleEntity(entity, offsetX, offsetY)` 绘制单个实体
- 透视效果：玩家与树视觉重叠且玩家 y < 树 y 时，树透明度降至 30%
- 鼠标悬停透明：鼠标在树的整个绘制区域内时，树透明度降至 30%，显示树后敌人

### TileSet 导出器支持 Scene Tiles

- 影响的文件: `tools/addons/tileset_exporter/tileset_exporter.gd`
- 新增 `_extract_scene_tiles()` 和 `_find_sprite2d()` 函数，从 `TileSetScenesCollectionSource` 中提取场景瓦片数据
- 支持 `Sprite2D` + `AtlasTexture` 或 `Texture2D` 的场景，提取 texture_path、region、offset、centered、z_index
- 导出格式新增顶层 `scene_tiles` 数组（仅非空时写入），JSON/Lua 序列化自动处理新字段
- 不支持的场景（无 Sprite2D、无纹理、非支持纹理类型）输出 `push_warning` 并跳过

### 树精灵渲染（Scene Tile 集成）

- 影响的文件: `src/systems/map_renderer.lua`, `src/main.lua`, `src/assets/tileset.lua` (新建), `src/assets/Decorations.png` (新建), `src/assets/Tile Set.png` (迁移)
- `MapRenderer:init()` 从 `tileset.lua` 读取 `scene_tiles` 数据，加载 `Decorations.png`，按 region 创建 tree quad 并存储 offset
- `MapRenderer:draw()` 跳过 TILE_TREE（树在独立 pass 绘制）
- 新增 `MapRenderer:drawTrees(cameraX, cameraY, offsetX, offsetY)`：以 tile 中心为基准应用 region 居中 + offset 偏移绘制树精灵
- 绘制顺序：地面 → 实体 → 树（z_index=1）→ 血条 → 瞄准预览
- 地板瓦片路径从 `pixel-set-library/dungen-tile/` 迁移至 `assets/Tile Set.png`
- **注意**: 当前 z_index 为全局整数排序，未来需要引入遮蔽区域（occlusion region）概念，用于精确控制 asset 的哪一部分绘制在其它之上（例如树冠遮挡角色但树干不遮挡）

### AutoTile 地板渲染系统

- 影响的文件: `src/utils/autotile.lua` (新建), `src/assets/pixel-set-library/dungen-tile/tileset.lua` (新建), `src/systems/map_renderer.lua` (修改), `temp/addons/tileset_exporter/tileset_exporter.gd` (新建)
- 新建 `Autotile` 模块，提供 4-bit bitmask 计算和 LÖVE Quad 构建功能
- 从 `tileset_exporter` 导出 tileset 数据文件 `tileset.lua`，使用整数键 bitmask_map 支持 O(1) 查找
- `MapRenderer` 地板渲染从平铺 `image.png` 替换为 autotile quad 系统，wall/tree 渲染保持不变
- 新建 `tileset_exporter`，支持 JSON/Lua 双格式导出，共享构建逻辑

### 背包快捷键合并（E 键统一使用/装备）

- 影响的文件: `src/systems/inventory_ui.lua`
- 移除独立的 `U` 键使用逻辑，合并到 `E` 键：光标处物品为消耗品时自动使用、为装备时自动装备

### 异常机制设计文档

- 影响的文件: `doc/System/Exception-mechanism.md` (新建)
- 定义五种异常机制设计：眩晕（禁止技能/减控制抗性/减准度/减闪避）、中毒（每回合 hp×1%+1）、流血（每回合 hp×3%+2）、击退（反方向移动/碰撞伤害）、虚弱（减伤/增加技能消耗/增加受击伤害）

### 组件文件语法修复

- 影响的文件: `src/components/inventory.lua`, `src/components/inventory_item.lua`, `src/components/equipment.lua`
- 文件开头从 `{` 改为 `return {`，消除 linter 警告

### 大背包（Grid Inventory）系统

- 影响的文件: `src/data/definitions/item.lua` (新建), `src/components/inventory.lua` (重写), `src/components/equipment.lua` (新建), `src/components/inventory_item.lua` (新建), `src/systems/inventory_system.lua` (新建), `src/systems/inventory_ui.lua` (重写), `src/systems/input.lua`, `src/systems/render.lua`, `src/systems/pickup_system.lua` (删除), `src/data/prototypes/entities.lua`, `src/utils/map_generator.lua`, `src/main.lua`, `doc/selfplan.md` (新建)

### 趁手打击（Opportunity Attack）机制

- 影响的文件: `src/data/definitions/effect.lua`, `src/core/rule_engine.lua`, `src/systems/movement.lua`
- 新增 `opportunity_attack` 内置效果（`type=DAMAGE`，`damageType=PHYSICAL`，`chance=0.5`，`valueFormula={basePercent=0.5, statScaling={{strength, 2}}}`）
- `RuleEngine` 新增 `OpportunityAttack` 事件监听（priority=0），处理函数 `_ruleEngineProcessOpportunityAttack` 直接复用 `_ruleEngineApplyEffect` 的概率判定和伤害管道
- `MovementSystem` 新增两个监听器：
  - `MoveSucceeded`（玩家移动后，根据 `dx/dy` 推算旧位置，检查旧邻格敌人是否不再相邻）
  - `KnockbackApplied`（玩家被击退后，检查 from/to 邻格敌人是否不再相邻）
- 新增 `_getAdjacentActors(x, y, excludeEntity)`：查询指定位置四方向 spatial hash，返回带 `Actor` 组件且非自身的实体
- 新增 `_checkOpportunityAttack(entity, oldX, oldY, newX, newY)`：对旧位置邻格每个敌人，若旧曼哈顿距离 ≤1 且新距离 >1，则发射 `OpportunityAttack` 事件
- 事件时序：`MoveSucceeded/KnockbackApplied` → `OpportunityAttack` → `DamageRequest` → 伤害/护盾/死亡处理 → `MoveSucceeded` 继续 → `endPlayerTurn()` → `PlayerTurnEnd`，确保发生在敌方回合开始前

### 武器库定义层与 WeaponSystem 重构

- 影响的文件: `src/data/definitions/weapon.lua` (新建), `src/systems/weapon_system.lua` (重写), `src/components/weapon.lua` (重写), `src/data/prototypes/entities.lua`
- 新建 `src/data/definitions/weapon.lua`：武器定义注册表，22 种预置武器（ fists / greatsword / longsword / iron_sword / flame_blade / ice_blade / storm_edge / battle_axe / hand_axe / dagger / poison_dagger / spear / mace / quarterstaff / fire_staff / ice_staff / lightning_staff / arcane_staff / shortbow / longbow / fire_bow / crossbow / throwing_knife / javelin / fire_wand / ice_wand ）
- 武器定义结构对齐 Ability/Effect/Buff 模式：`createWeaponDef()` 工厂函数 + `builtin` 注册表
- 包含全部 6 种伤害类型（physical/fire/ice/lightning/poison/arcane）+ 3 种武器类别（melee/ranged/magic）(这三种为暂定,以后肯定要细分)
- `WeaponComponent` 升级为全量 22 字段（`weaponId / weaponType / baseDamage / armorPenetration / physicalDamageBonus / critChance / hitRate / staggerRate / stunRate / knockbackRate / immobilizeRate / critDamageBonus / blockChance / blockPower / bleedChance / enchantDamage / limbDamage / magicDamage / burnChance / poisonChance / slowRate / chainChance / magicPenetration`）
- `WeaponSystem` 升级：加载武器定义、提供 `getResolvedStats(entityId)` 合并逻辑（组件内联值 > 定义默认值）、向后兼容 4 个旧查询方法
- 实体原型迁移：`Weapon = {type = "greatsword", baseDamage = 20, ...}` → `Weapon = {weaponId = "greatsword"}`，属性由定义层统一管理
- 新增武器：shortsword（goblin 装备）、fangs（rat 装备）、battle_axe（orc 装备）

### isBlocked 方法优化

- 影响的文件: `src/systems/movement.lua`, `src/systems/input.lua`
- `MovementSystem:isBlocked()` 新增 `Coordinates.isInBounds` 越界检查，越界坐标视为阻挡
- 实体障碍物检测从 `world:query({"Solid", "Position"})` 全表遍历改为 `SpatialHash:getAt()` + `hasComponent()` O(1) 查找
- `InputSystem:handleClick()` 切角检测中移除冗余的 `mapRenderer:isSolid()` 调用（`isBlocked` 内部已包含）

### 击退系统（Knockback）

- 影响的文件: `src/core/rule_engine.lua`, `src/data/definitions/effect.lua`
- 新增 `EffectType.KNOCKBACK` 效果类型，`knockback_1` 效果定义（击退 3 格）
- `_ruleEngineApplyEffect()` 中新增 KNOCKBACK 分支，发射 `KnockbackRequest` 事件
- 新增 `_ruleEngineProcessKnockback()` 处理器：沿远离 source 方向逐格推进，遇墙壁/实体/边界停止
- 击退后同步更新 Position + SpatialHash + Tween 动画，发射 `KnockbackApplied` 事件
- 新增 `_ruleEngineGetTweenSystem()` 懒缓存引用

### 能力范围/效果区域拆分（rangeFunc / effectAreaFunc）

- 影响的文件: `src/data/definitions/ability.lua`, `src/core/rule_engine.lua`, `src/systems/input.lua`, `src/systems/render.lua`
- `AbilityDefinition` 新增 `effectAreaFunc` 字段，与 `rangeFunc` 分离
  - `rangeFunc`：瞄准 UI 中显示的可选范围（鼠标悬停预览）
  - `effectAreaFunc`：技能实际释放时影响的目标 tile 集合
- `fireball`：`rangeFunc` 扩展为 5 格半径（瞄准范围），`effectAreaFunc` 保持 2 格半径（爆炸范围），爆炸中心改为目标点（原为施法者中心）
- `punch`：`rangeFunc` 为 3×3（瞄准），`effectAreaFunc` 为单格（只打击目标）
- `heal` / `shield`：两者均返回自身 tile
- `_ruleEngineApplyAbility()` 使用 `effectAreaFunc` 而非 `rangeFunc` 确定实际目标
- `RenderSystem:drawAimPreview()` 使用 `effectAreaFunc` 渲染伤害预览区域
- `InputSystem:handleAimClick()` 分离范围校验（`rangeFunc`）和目标校验（`effectAreaFunc`）

### 禁止切角移动（Corner Cutting）

- 影响的文件: `src/core/coordinates.lua`, `src/systems/movement.lua`, `src/systems/input.lua`
- 新增 `Coordinates.canDiagonalMove()` 工具函数，判断对角线移动是否合法（不切角穿过障碍物）
- `Coordinates.findPath()` A* 寻路中增加对角线方向切角检查，`isPassable` 视为障碍物函数
- `MovementSystem` 新增 `isBlocked()` 方法（组合地图+实体障碍物），`onMoveAttempt()` 中对角线移动追加切角检测
- `InputSystem.handleClick()` 中单步对角线移动追加切角检测，使用 `MovementSystem:isBlocked()` 统一校验（地图+实体障碍物）

### 程序化地图敌人生成

- 影响的文件: `src/utils/map_generator.lua`, `src/main.lua`
- `generateMap()` 新增第二个返回值 `enemySpawns`（`{x, y, type}` 数组），向后兼容
- 树木放置后从距离地图中心 `enemySpawnMinDist`（默认 8）外的地板 tile 中按 `enemyDensity`（默认 0.008）随机选取位置
- 敌人类型按权重分布：goblin(5/14), rat(6/14), orc(3/14)
- `initGameWorld()` 遍历 `enemySpawns` 通过 `prototypes:spawn()` 生成敌人实体

### ECS 架构清理与 getSystem 优化

- 影响的文件: `src/core/ecs.lua`, `src/core/events.lua`, `src/systems/input.lua`, `src/systems/render.lua`, `src/systems/movement.lua`, `src/systems/ai.lua`, `src/main.lua`
- `World` 移除 `componentInstances` 内部存储（OOP 组件生命周期残留），所有组件统一为纯数据存取
- 新增 `World:getSystem(name)` 方法，内置缓存实现 O(1) 查询，附带 `_systemCache` 懒初始化
- 所有系统（InputSystem、RenderSystem、MovementSystem、AISystem、main.game）统一使用 `world:getSystem()` 替代手动 `for` 循环遍历
- `main.lua` 中 `game:getSystem()` 委托给 `world:getSystem()`
- `EventBus:once()` 改为 handler 引用匹配替代 index 匹配，移除 `offByIndex` 方法

### A* 寻路性能优化 (MinHeap)

- 影响的文件: `src/utils/minheap.lua` (新建), `src/core/coordinates.lua`
- 新增 `MinHeap` 最小堆数据结构（push/pop/isEmpty/clear），用于优先级队列
- `Coordinates.findPath()` 中 `openSet` 从普通数组 + `table.sort()` O(n log n) 替代为 MinHeap O(log n)
- 新增 `openSetKeys` 哈希表，O(1) 判断节点是否已在 openSet（替代原来的遍历查找）
- `findPath` 最大迭代次数 1000 不变，`heuristic` 从曼哈顿改为切比雪夫距离（适应八向移动代价）

### 回合系统重构

- 影响的文件: `src/systems/turn.lua`, `src/systems/movement.lua`, `src/systems/combat.lua`
- 玩家回合结束逻辑从分布式（MovementSystem 碰撞时直接 emit PlayerTurnEnd）统一收束到 TurnSystem
- `TurnSystem` 新增 `MoveSucceeded` / `CollisionDetected` 事件监听，由 TurnSystem 统一驱动回合生命周期
- 移除 `turnInProgress` 状态字段，改为 `inputAllowed` + `currentPhase` 两状态模型
- `MovementSystem` 不再 emit `PlayerTurnEnd`（碰撞/墙体的回合逻辑由 TurnSystem 统一处理）
- 玩家撞墙/撞实体时 `inputAllowed = true`（保持原地等待新输入，不结束回合）

### RuleEngine 代码规范化

- 影响的文件: `src/core/rule_engine.lua`
- 内部函数统一添加 `_ruleEngine` 前缀：`_ruleEngineProcessDamage` / `_ruleEngineProcessHeal` / `_ruleEngineProcessBuffApply` / `_ruleEngineProcessBuffTick` 等
- `print()` 替换为 `debugPrint()` 宏（`DEBUG = false` 时静默，生产环境无日志噪音）
- 新增 `PERMANENT_BUFF_DURATION = -1` 常量，替代硬编码 `-1`
- `_getWeaponSystem()` → `_ruleEngineGetWeaponSystem()`，使用 `world:getSystem("WeaponSystem")` 优化
- `_evaluateFormula` / `_evaluateChanceFormula` / `_recalcComputed` 添加 `_ruleEngine` 前缀
- 移除未使用的 `_getArmorPenetration` 占位函数
- `_ruleEngineApplyAbility` 中 MapRenderer 查询从手动遍历改用 `world:getSystem("MapRenderer")`
- buff tick 中 `duration` 递减逻辑注释从 "+1 so tick starts from NEXT turn" 更正为 "3 ticks total (decremented first, ticked if >= 0)"

### CombatSystem 退化为战斗占位

- 影响的文件: `src/systems/combat.lua`
- CombatSystem（碰撞碰撞伤害）完全移除内部逻辑（曾负责 bump combat 和 PlayerTurnEnd 发射）
- 系统架构保留为占位框架（priority=2，name="CombatSystem"），为未来战斗机制预留
- 战斗现在完全由 RuleEngine 能力系统驱动（punch/fireball 等），碰撞伤害功能已淘汰

### 组件清理与平衡调整

- 影响的文件: `src/components/actor.lua`, `src/components/stats.lua`, `src/components/renderable.lua`, `src/components/solid.lua`, `src/components/player.lua`, `src/components/effect_tile.lua`, `src/data/prototypes/entities.lua`, `src/systems/map_renderer.lua`, `src/systems/movement.lua`, `src/conf.lua`, `src/assets/tileset_info.lua`
- `ActorComponent` 移除 `moveDelay` 字段，退化为纯标记组件（所有原型 `Actor = {}` 统一）
- `StatsComponent.computed` 新增 `damageAbsorb` 字段（为 shield 的 modifier 管道预留计算槽位）
- `StatsComponent` 注释从 "megastruct" 更正为 "entity attribute values"
- Orc 原型 HP 从 10 提升至 35（对齐中后期敌人强度），所有原型 Stats computed 补充 `damageAbsorb = 0`
- `poison_pool` / `fire_pool` 原型移除冗余 `Position` 字段（生成时动态设置）
- `RenderableComponent` / `SolidComponent` / `PlayerComponent` / `EffectTileComponent` 统一采用 `local X = {}; return X` 模板格式
- `MapRenderer:isSolid` 使用 `TILE_WALL` / `TILE_TREE` 常量替代硬编码 `1` / `8`，新增 `TILE_FLOOR` 常量
- `MovementSystem:onMoveAttempt` 位置更新从直接赋值改为 `world:setComponent(entity, "Position", {x = newX, y = newY})`，确保 SpatialHash 同步
- `conf.lua` 注释清理（移除 Windows console / FPS debug 等过时注释）
- `tileset_info.lua` 标注为参考文件（注明实际 tile 映射在 map_renderer.lua）
- `Coordinates` 模块移除未使用的 `isInArea` 函数
- `Coordinates.TILE_SIZE` 从硬编码 16 改为 `require("src.config")` 引用 `Config.TILE_SIZE`

### 技能鼠标瞄准系统

- 影响的文件: `src/data/definitions/ability.lua`, `src/core/rule_engine.lua`, `src/systems/input.lua`, `src/systems/render.lua`, `src/main.lua`, `src/systems/ai.lua`, `src/core/coordinates.lua`
- 每个能力持有 `rangeFunc(sourceX, sourceY, targetX, targetY, mapW, mapH) → {{x,y},...}` 内联函数，定义于 `ability.lua`
- 4 个内置技能添加 rangeFunc：punch 自身周围 8 格、heal/shield 自身单格、fireball 自身周围 Chebyshev 距离 ≤2 方形（24 格，不含自身）
- 按下数字键进入瞄准模式：受影响的图格绘制半透明绿色方形，障碍物或视线被遮挡的图格绘制红色方形，鼠标在可通行且无遮挡的图格时绘制黄色圆形
- 点击左键释放技能：先检测 solid 图格和 Bresenham 视线遮挡（均阻止释放），再检测 rangeFunc 覆盖范围内是否有实体存在，无实体时自动取消瞄准避免空放
- 右键/ESC/同数字键取消瞄准，瞄准模式下 WASD 忽略、其他数字键切换技能
- `hasLineOfSight` Bresenham 视线检测，新增于 `coordinates.lua`，用于判定目标图格是否被障碍物遮挡（起点图格不计入检测）
- `_ruleEngineApplyAbility` 重写：用 `rangeFunc` + `SpatialHash` 查找目标实体，移除旧的 SELF/SINGLE/AREA 分支
- `tryUseAbility`/`applyAbility` 签名从 `targetId` 改为 `targetX, targetY`，`AbilityUse` 事件数据同步更新
- AI 系统 `AbilityUse` 事件改为发射 `targetX, targetY`（目标实体坐标）
- `drawAimPreview` 新增瞄准预览渲染，摄像机位置与主渲染同步（tween-aware），障碍物/视线遮挡判定与 `handleAimClick` 保持一致
- `_screenToWorldTile` 提取公共 screen-to-tile 方法，消除 `handleClick`/`handleAimClick` 重复代码
- `_getMapRenderer` 惰性缓存 MapRenderer 引用，`_ruleEngineApplyAbility` 缓存地图尺寸
- 移除 `rangeFunc` fallback，所有技能必须定义 rangeFunc

### 概率判定系统

- 影响的文件: `src/data/definitions/effect.lua`, `src/core/rule_engine.lua`, `src/systems/ai.lua`
- `EffectDefinition` 新增 `chance` / `chanceFormula` 可选字段，支持效果概率触发
- `_ruleEngineApplyEffect` 在 event emit 前插入概率判定位，`chanceFormula` 优先于 `chance`，两者未设置时保持 100% 向后兼容
- 新增 `_evaluateChanceFormula(entityId, formula)` 辅助函数：`basePercent + sum(stats.base[stat] * multiplier)`，cap 1.0，源实体无 StatsComponent 时退化为 `basePercent`
- `chanceFormula` 读取 `stats.base`（原始属性），不受 buff/modifier 影响
- 6 个内置效果定义（damage_physical/damage_fire/heal_minor/buff_shield/burn/burn_damage）保持 chance=nil 默认 100% 行为
- Code Review 修复：新增 `RuleEngine:getAbilityDef(abilityId)` 公开 getter，`AISystem:tryUseAbility` 通过该方法查询能力定义替代直接访问私有字段

### 精力值与MP统一为能量

- 影响的文件: `src/components/stats.lua`, `src/data/prototypes/entities.lua`, `src/data/definitions/ability.lua`, `src/main.lua`, `doc/Attributes_and_Grouth.md`, `doc/SkillTree/Two-handed_sword.md`, `AGENTS.md`, `temp.md`
- `StatsComponent.current/max` 中 `mp` + `stamina` 合并为 `energy`，移除死代码 `stamina`
- 4 个原型（player/goblin/rat/orc）的 Stats 统一迁移至 `energy` 字段
- 能力消耗 `cost = {mp = N}` 改为 `cost = {energy = N}`
- UI 渲染：MP 条改为 Energy 条，标签使用英文 `"Energy %d/%d"`
- 设计文档 `Attributes_and_Grouth.md` 中"精力值 (MP)"统一为"能量 (Energy)"
- 技能树文档 `Two-handed_sword.md` 中 mp/魔力/精力 统一为能量
- `rule_engine.lua` 使用通用 `pairs(ability.cost)` 迭代，无需修改

### 被动技能系统

- 影响的文件: `src/data/definitions/buff.lua`, `src/data/definitions/ability.lua`, `src/core/rule_engine.lua`, `src/data/prototypes/entities.lua`, `src/main.lua`, `src/systems/ai.lua`
- `_ruleEngineCanUse` 拒绝 `AbilityMode.PASSIVE` 模式的能力（被动技能无法手动释放）
- 新增 `_ruleEngineApplyPassiveAbilities(entityId)`：实体生成后扫描 PASSIVE 能力，通过内部 `BuffApplyRequest` 施加 `permanent=true` 的永久 Buff
- 新增 `_ruleEngineRemovePassiveAbilities(entityId)`：实体死亡前清理永久 Buff 及其 `stats.modifiers` 条目并重算 `computed`
- `_processBuffTicks` 跳过 `buffData.permanent` 为 true 的 Buff（不递减 duration、不移除、不发射 tick）
- `_processBuffApply` 创建和更新 Buff 时传播 `permanent` 标记
- `createAbilityDefinition` 新增 `passiveBuff` 字段，指向被动能力对应的 Buff ID
- 新增 `passive_strength` 被动能力 + `passive_strength_buff` 永久 Buff（`physicalDamageBonus = 3`），作为管道验证占位
- Player 原型 `Ability.abilities` 新增 `passive_strength = true`
- `AISystem:tryUseAbility` 过滤 `mode == "passive"` 的能力，避免 AI 尝试使用被动技能
- `main.lua` 玩家 spawn 后调用 `applyPassiveAbilities`，`EntityDied` 前调用 `removePassiveAbilities`

### statModifiers 管道与 Shield 去硬编码

- 影响的文件: `src/components/stats.lua`, `src/core/rule_engine.lua`
- `StatsComponent` 新增 `_baseComputed` 内部字段，由 `_recalcComputed` 首次调用时懒初始化
- 新增 `_recalcComputed(stats)` 纯函数：重置 computed 到基准值，遍历 `modifiers` 累加，`computed[field] ~= nil` 过滤非 computed 字段
- `_processBuffApply` 在 buff 应用后写入 `stats.modifiers[buffId]`，STACK 类型乘以 stacks 后再调用 `_recalcComputed`
- `_processBuffTicks` 在 buff 过期移除后清理 `modifiers[buffId]` 并重算
- `_processDamage` shield 吸收值从 `stats.modifiers["shield"].damageAbsorb` 读取，替代硬编码 `10`；破盾时同步清理 `modifiers` 并调用 `_recalcComputed`

### 武器系统占位与公式化伤害

- 影响的文件: `src/components/weapon.lua` (新建), `src/systems/weapon_system.lua` (新建), `src/components/stats.lua`, `src/data/definitions/effect.lua`, `src/data/prototypes/entities.lua`, `src/core/rule_engine.lua`, `src/main.lua`
- 新增 `WeaponComponent` 纯数据组件：type/baseDamage/armorPenetration/physicalDamageBonus，为装备系统预留占位
- 新增 `WeaponSystem` 占位系统（priority=5）：提供 getBaseDamage/getWeaponType/getArmorPenetration/getPhysicalDamageBonus 四个查询方法
- `StatsComponent` 扩展：base 新增 tenacity，current/max 新增 energy，computed 新增 counterChance/magicResistance/darkResistance/heroicChance/armorPenetration/damageReduction
- `EffectDefinition` 新增 `valueFormula` 可选字段，支持公式化动态伤害计算
- `RuleEngine._evaluateFormula()` 实现武器伤害公式：`weaponBaseDamage * basePercent + sum(statValue * multiplier) + flatBonus + weaponPhysicalDamageBonus`
- `RuleEngine._processDamage()` 在护盾吸收前执行公式求值，`DamageDealt.amount` 改为原始公式伤害值
- `RuleEngine._evaluateFormula()` / `_getArmorPenetration()` 委托 `WeaponSystem` 查询武器属性，消除重复代码
- 4 个原型（player/goblin/rat/orc）均添加 Weapon 组件（玩家大剑 baseDamage=20，敌人 fists baseDamage=2），Stats 同步扩展新字段
- `main.lua` 清理重复 RuleEngineModule require，注册 WeaponSystem

### 属性与玩家系统扩展

- 影响的文件: `src/components/stats.lua`, `src/components/player.lua`, `src/data/prototypes/entities.lua`, `doc/Attributes_and_Grouth.md`
- `StatsComponent.base` 从 2 属性扩展为 5 属性体系（strength/agility/sensing/spirit/magic），移除 intelligence/vitality
- `StatsComponent.computed` 从 4 字段扩展为 16 字段（新增 blockChance/blockPower/dodge/hitRate/handsPower/fieldOfView/sanPower/naturalResistance/cooling/magicPower/magicDownFloat/magicCooling/magicUpFloat），移除 poisonDurationMultiplier
- `PlayerComponent` 从空表标记扩展为进度数据（level/currentXP/nextLevelXP/attributePoints/skillPoints）
- 4 个原型（player/goblin/rat/orc）的 Stats 全部迁移至新属性体系，player HP 10→100 对齐 Lv1 设计值
- 设计文档 `Attributes_and_Grouth.md` 重命名（空格→下划线）

### 移动 tween 动画

- 影响的文件: `src/utils/tween.lua` (新建), `src/components/position_tween.lua` (新建), `src/systems/tween_system.lua` (新建), `src/config.lua`, `src/systems/movement.lua`, `src/systems/render.lua`, `src/main.lua`
- 引入 kikito/tween.lua v2.1.1（ outQuad + linear easing），实现实体移动平滑过渡
- 新增 `TweenSystem`（priority=0）：每帧对 active 实体做 outQuad 插值更新 `visualX/Y`
- `MovementSystem` 移动逻辑位置立即跳终点，同时调用 `TweenSystem:startTween()` 触发视觉插值
- `RenderSystem` 绘制实体和血条时优先读 `PositionTween.visualX/Y`，否则 fallback 到 `Position.x/y`
- `main.lua` 摄像头跟随改为优先读 `PositionTween.visualX/Y`，移动过程平滑跟随不再跳跃
- `config.lua` 新增 `MOVE_DURATION = 0.12`（单格移动完成时间，单位：秒）

### UI Update

- 影响的文件: `src/main.lua`, `src/systems/input.lua`
- 重构技能栏 UI:
  - 技能框改为小方块图标，横向排列于屏幕下方
  - 血条和能量条移至屏幕最下方居中显示，同一行排列
  - 冷却状态：图标上覆盖半透明黑色层并显示剩余回合数
  - 资源不足状态：图标上覆盖红色半透明层
  - 按键编号 `1`/`2`/`3`/`4` 移至技能框右下角
- 新增技能图标加载:
  - `hit.png` → punch
  - `heal.png` → heal
  - `defend.png` → shield
  - `fireball.png` → fireball
- InputSystem 按键 1-4 现在会设置 `game.selectedAbility` 标记选中技能

### 坐标系统提取

- 影响的文件: `src/core/coordinates.lua` (新建), `src/systems/map_renderer.lua`, `src/systems/render.lua`, `src/systems/ai.lua`, `src/systems/input.lua`, `src/core/rule_engine.lua`
- 新建 `Coordinates` 模块，统一坐标计算逻辑:
  - `tileToWorld()` / `worldToTile()` - 瓦片与像素世界坐标互转
  - `screenToTile()` / `tileToScreen()` - 屏幕像素与瓦片坐标互转（考虑相机偏移）
  - `manhattanDistance()` / `chebyshevDistance()` / `euclideanDistance()` - 三种距离计算
  - `isInRange()` / `isInArea()` - 范围判断
  - `getNeighbors()` - 获取相邻格子（支持8方向）
  - `findPath()` - 通用 A* 寻路算法
- 消除距离计算重复代码（曼哈顿距离分散在 movement/ai/rule_engine/input 4处）
- `MapRenderer:isSolid()` 改用 `Coordinates:isInBounds()` 做边界检查
- `input.lua` 的 A* 寻路委托给 `Coordinates:findPath()`，保留 `isPassable` / `getBlockingEntity` 回调接口

### 八向移动

- 影响的文件: `src/systems/input.lua`, `src/systems/movement.lua`
- 添加斜向移动
- 键盘组合移动: 0.18秒窗口期内连续按两个方向键，合并为斜向移动
  - 直接按斜向键立即执行，不走缓冲区
  - 缓冲区最多取前两个按键组合
- 鼠标点击移动: 支持直接斜向移动到相邻目标格
- A*寻路扩展: 支持八方向寻路

### 点击与寻路

- 影响的文件: `src\systems\input.lua`, `src\systems\movement.lua`, `src\main.lua`
- 添加鼠标点击移动功能: 点击屏幕任意位置移动到对应方格
- 添加 A* 寻路算法: 非相邻方格自动寻路接近目标
- 移动规则:
  - 目标方格是墙体或有事生存在上方时，无法移动
  - 相邻方格(曼哈顿距离=1)直接移动
  - 非相邻方格使用 A* 寻路，每次点击只移动一格
- 相关函数:
  - `InputSystem:handleClick(x, y)` - 处理鼠标点击
  - `InputSystem:findPath()` - A* 寻路实现
  - `InputSystem:getEntityAt()` - 检查位置是否有其他生物

### 加入跳过回合机制

- 影响的文件: `src\systems\input.lua`

### 组件规范化

#### Added

- `src/components/position.lua` - Position 组件定义，用于存储实体位置
- `src/components/health.lua` - Health 组件定义，用于存储生命值和存活状态
- Buffs 组件添加到所有实体原型 (player, goblin, rat, orc)

#### Bug Fixes

- 治疗技能改为 SELF 目标类型（heal → targetType = SELF）
- 玩家死亡后摄像机保持最后位置（保存 lastCameraX/Y）
- Fireball DOT 伤害从 3 改为 8
- 释放技能后正确进入下一个回合（监听 AbilityUsed 事件后触发 PlayerTurnEnd）
- Fireball 范围伤害不包含施法者自身（排除 sourceId）
- Punch 无目标时不消耗回合（applyAbility 返回 false 时不发 AbilityUsed）
- DOT/BuffTick 正确处理（先减 duration 再触发 tick）
- burn buff duration 从 2 改为 3（确保从下一回合开始结算）

#### Refactored

- `src/components/ability.lua` - 移除 `new()` 和实例方法，改为纯数据组件:
  - 方法逻辑移至对应 System（AbilitySystem/RuleEngine）
  - 符合 ECS "组件是数据、系统是逻辑" 原则

- `src/components/buffs.lua` - 移除 `new()` 和实例方法，改为纯数据组件:
  - 方法逻辑由 RuleEngine 实现

- `src/components/effect_tile.lua` - 移除工厂方法，改为纯数据组件:
  - 移除 createPoison/createFire/createIce 工厂方法
  - 特殊效果实体使用预定义原型

#### Architecture

- **统一组件风格**: 所有组件为纯数据（raw data）
- **无懒创建**: 组件必须预定义在原型中，系统不创建缺失的组件
- **数据与逻辑分离**: 组件只存储数据，业务逻辑在 System 中实现

### 输入系统重构

#### Refactored

- `src/systems/input.lua` - 完全重构为统一输入处理系统:
  - 添加能力热键处理（KEY_ABILITIES）
  - 提供 setTurnSystem() / setRuleEngine() 方法注入依赖
  - 移除重复的移动键位定义（移至 InputSystem 唯一定义）
  - handleKey() 统一处理移动和技能使用

- `src/main.lua` - 简化为委托模式:
  - love.keypressed 委托给 InputSystem:handleKey()
  - 删除 handleMove() / handleAbility() 方法（移至 InputSystem）
  - 添加 game:getSystem() 辅助方法
  - InputSystem 和 AISystem 通过 setter 接收 RuleEngine 引用

#### Architecture

- **单一输入入口**: 所有玩家输入（移动、技能）统一由 InputSystem 处理
- **委托模式**: main.lua 只负责初始化和渲染，业务逻辑委托给系统
- **依赖注入**: 系统间依赖通过 setter 方法传递，避免手动设置

### 组件优化

#### Refactored

- `src/components/ability.lua` - abilities 从数组改为 Set 结构:
  - 格式从 `{abilityId1, abilityId2, ...}` 改为 `{abilityId = true, ...}`
  - 新增 hasAbility() 方法实现 O(1) 查询
  - 新增 removeAbility() / getAllAbilities() 辅助方法
  - addAbility() 简化为 `abilities[abilityId] = true`

- `src/components/actor.lua` - 添加详细文档注释:
  - 说明组件用途（标记可执行动作的实体）
  - 说明 Player 不应拥有此组件
  - 添加 moveDelay 属性说明

- `src/data/prototypes/entities.lua` - abilities 改为 Set 格式:
  - `abilities = {punch = true, heal = true, ...}`

- `src/core/rule_engine.lua` - canUse() 优化:
  - 从数组遍历改为 Set 直接查询: `comp.abilities[abilityId]`
  - 查询复杂度从 O(n) 降为 O(1)

- `src/systems/ai.lua` - AISystem 优化:
  - 添加 setRuleEngine() 方法支持依赖注入
  - abilities 检查从 `#abilities == 0` 改为 `not next(abilities)`

### 数据迁移

#### Added

- `src/components/ability.lua` - AbilityComponent:
  - 存储实体的 abilities/cooldowns/resources
  - 提供 addAbility, setCooldown, getCooldown, consumeResource, restoreResource 方法

- `src/components/buffs.lua` - BuffsComponent:
  - 管理实体的 activeBuffs 列表
  - 提供 addBuff, getBuff, hasBuff, removeBuff, tick 方法

- `src/components/effect_tile.lua` - EffectTileComponent:
  - 动态效果实体（毒、火、冰等）
  - 包含 effectType, damage, duration, spreadChance 等字段
  - 提供 createPoison, createFire, createIce 工厂方法

#### Refactored

- `src/core/rule_engine.lua` - 迁移至 ECS 组件:
  - 删除 abilityComponents 内部缓存
  - 改用 `world.components.Ability[entityId]` 查询
  - 新增 `getOrCreateBuffsComponent()` 方法
  - `getAbilityComponent()` 改为纯懒创建模式

- `src/data/prototypes/entities.lua` - 原型预定义:
  - Player 原型添加 Ability 组件
  - 符合"组件在实体创建时预定义"原则

#### Architecture

- **数据位置统一**: 所有数据存储在 ECS 组件中，无外部缓存
- **组件预定义原则**: Ability/Buffs 组件在原型中定义，系统仅处理懒创建
- **RuleEngine 职责**: 规则判定与效果应用，通过事件驱动

### Core Features

- Pure Lua ECS core (World, Entity, Component, System)
- Spatial hash for O(1) spatial queries
- Event bus with priority-based handlers
- Turn-based combat system
- AI system with random movement
- Prototype-based entity spawning

### Architecture

- Encapsulated component access
- Read-only query results
- Event-driven turn management
- Pure data components

---

## 核心游戏系统（RuleEngine）

### Added

- `src/core/rule_engine.lua` - RuleEngine (core gameplay system):
  - `RuleEngine:new(world, events)` - Initialize with world and event bus
  - `canUse(entityId, abilityId)` - Check if ability can be used (cost, cooldown, range)
  - `tryUseAbility(entityId, abilityId, targetId)` - Use ability, emit Request events
  - `getValidTargets(entityId, abilityId)` - Get valid targets for ability
  - `getAbilityInfo(entityId, abilityId)` - Get ability info (cooldown, canUse, cost)
  - `getAbilityComponent(entityId)` - Get Ability component for entity
  - Private processors: `_processDamage()`, `_processHeal()`, `_processBuffApply()`, `_processBuffTick()`, `_checkDeath()`
  - Event handlers for DamageRequest, HealRequest, BuffApplyRequest, BuffTickRequest

- `src/data/definitions/ability.lua` - Ability definitions:
  - AbilityDefinition with Mode (ACTIVE/PASSIVE), TargetType (SELF/ENEMY/ALLY/AREA), EffectType
  - Built-in abilities: punch, heal, shield, fireball

- `src/data/definitions/effect.lua` - Effect definitions:
  - EffectDefinition with DAMAGE/HEAL/BUFF/DEBUFF types
  - Built-in effects: damage_physical, damage_fire, heal_minor, buff_shield, burn

- `src/data/definitions/buff.lua` - Buff definitions:
  - BuffDefinition with BUFF/DEBUFF/DOT/HOT/SHIELD types
  - Stack types: REPLACE/STACK/REFRESH
  - Built-in buffs: shield, burning, strength

### Refactored

- `src/systems/combat.lua` - Now emits DamageRequest events instead of direct damage
- `src/systems/ai.lua` - Uses RuleEngine.tryUseAbility() for enemies
- `src/systems/buff.lua` - DELETED, logic merged into RuleEngine
- `src/main.lua` - Removed BuffSystem reference
- `src/core/events.lua` - performance improvements

### Architecture

- **Event-driven pattern**: RuleEngine emits XxxRequest events, listens for them, processes
- **Buff system integration**: Buffs stored in Health component, tick via BuffTickRequest
- **Shield absorption**: Damage reduced by shield before HP

### Design Decisions

- **Request → Process pattern**: UI emits AbilityUse, RuleEngine emits DamageRequest, RuleEngine processes
- **Buff lifecycle**: BuffTickRequest for DOT/HOT ticking, BuffApplyRequest for application
- **Single processor per effect type**: Centralized processing prevents duplicate logic

### Breaking Changes

- CombatSystem no longer deals direct damage - emits DamageRequest
- BuffSystem removed - use RuleEngine for all buff operations

### Bug Fixes

- Fixed SINGLE target abilities not auto-selecting target when targetId is nil
- Fixed applyAbility using undefined `entityId` variable - now uses `sourceId`
- Fixed ability.id not used in getValidTargets call
- Added missing burn_damage effect definition for burning DOT tick

---

## ECS 架构重构

### Refactored

- `src/core/ecs.lua` - ECS core improvements:
  - Added `World:getComponent(entityId, componentName)` - encapsulated component access
  - Added `World:setComponent(entityId, componentName, data)` - encapsulated component mutation
  - Added `World:hasComponent(entityId, componentName)` - component existence check
  - Added `World:getSpatialHash()` - spatial hash for O(1) queries
  - `World:query()` now returns read-only proxies by default (prevents accidental mutation)
  - Integrated `SpatialHash` for efficient spatial queries

- `src/core/ecs.lua` - SpatialHash implementation:
  - `SpatialHash:insert/remove/move()` - entity position tracking
  - `SpatialHash:getAt(x, y)` - O(1) lookup of entities at position
  - `SpatialHash:getNeighbors(x, y, radius)` - area queries
  - Auto-updates when entities spawn/move/despawn

- `src/utils/prototype.lua` - Deep copy improvements:
  - Added cycle detection to prevent infinite loops
  - Proper metatable preservation
  - Handles nested tables correctly

### Added

- `src/systems/turn.lua` - TurnSystem:
  - Manages turn-based game state
  - `startTurn()` / `endTurn()` for turn lifecycle
  - `isInputAllowed()` - checks if player can act
  - `getTurnCount()` - current turn number
  - Listens for PlayerTurnEnd and TurnEnd events

### Design Decisions

- **Encapsulation**: Components should only be accessed via World methods, never directly
- **Read-only queries**: `query()` returns proxy that throws on modification attempts
- **Spatial Hash**: Replaces O(n) queries with O(1) lookups for collision detection
- **Pure data components**: Components are plain tables, no behavior methods
- **Event-driven AI**: AISystem responds to PlayerTurnEnd rather than polling

### Breaking Changes

- `world.components[Name][id]` direct access deprecated, use `world:getComponent(id, "Name")`
- Components with behavior methods (Health, Position) removed - use Systems for logic

---

## 回合制战斗系统

### Added

- `src/systems/combat.lua` - CombatSystem:
  - Collision-based touch damage
  - Player deals 2 damage, enemies deal 1 damage
  - Both parties take damage on collision
  - PlayerTurnEnd event after combat

- `src/systems/ai.lua` - AISystem:
  - Random movement (70% chance per turn)
  - Listens for PlayerTurnEnd to act
  - Emits TurnEnd when enemies finish

- `src/systems/movement.lua` - MovementSystem updates:
  - Emits CollisionDetected when blocked
  - Emits MoveSucceeded when moved
  - Passes isPlayer flag through events

### Turn Flow

1. Player presses direction → MoveAttempt(isPlayer=true)
2. MovementSystem → CollisionDetected OR MoveSucceeded
3. CombatSystem → dealDamage to both parties → PlayerTurnEnd
4. AISystem (waitingForPlayerTurn=true) → enemies move → TurnEnd
5. TurnEnd → unlock input

### Bug Fixes

- Fixed isPlayer field not passed through events
- Fixed CollisionDetected not triggering player turn end
- Fixed enemies not dying causing turn lock

---

## LÖVE 渲染集成

### Added

- `src/systems/render.lua` - RenderSystem class with:
  - `RenderSystem:init(world)` - Load tileset image, pre-create quads
  - `RenderSystem:draw(world)` - Main draw loop
  - `RenderSystem:drawTiles(world, offsetX, offsetY)` - Draw floor/wall tiles
  - `RenderSystem:drawEntities(world, offsetX, offsetY)` - Draw actors on tiles
  - `RenderSystem:drawHealthBars(world, offsetX, offsetY)` - Draw HP bars
  - `RenderSystem:centerOnPlayer(world)` - Camera centering logic

- `src/components/renderable.lua` - Renderable component:
  - `tileIndex` - Index in tileset.png for this entity

- `src/assets/tileset_info.lua` - Auto-generated tileset mapping:
  - tile_0 (.), tile_1 (#), tile_2 (@), g, r, O, tile_6, tile_7

- `src/data/prototypes/tiles.lua` - Tile prototypes:
  - floor (tileIndex 0, walkable)
  - wall (tileIndex 1, Solid)

- `src/main.lua` - LÖVE entry point with:
  - love.load() - Initialize world, prototypes, systems
  - love.update(dt) - Update ECS world
  - love.draw() - Render game
  - love.keypressed() - Handle WASD/Arrow input
  - Turn-based game loop with turnInProgress flag

### Design Decisions

- TILE_SIZE = 16 pixels for classic roguelike look
- TILES_PER_ROW = 8 for tileset layout
- Pixel-perfect scaling with nearest filter
- Camera centered on player position
- Two-pass rendering: tiles first, then entities
- Health bars shown above actors (green/yellow/red)
- Turn-based input locking to prevent action overlap

---

## 原型系统

### Added

- `src/utils/prototype.lua` - PrototypeManager class with:
  - `PrototypeManager:new(world)` - Create manager
  - `PrototypeManager:load(moduleName)` - Load Lua module as prototypes
  - `PrototypeManager:register(name, components)` - Register single prototype
  - `PrototypeManager:get(name)` - Get prototype by name
  - `PrototypeManager:has(name)` - Check if prototype exists
  - `PrototypeManager:spawn(name, overrides)` - Spawn entity from prototype
  - `PrototypeManager:getNames()` - Get all prototype names
  - `PrototypeManager:clear()` - Clear all prototypes
  - `PrototypeManager.loadModule(moduleName)` - Simple function alternative

- `data/prototypes/entities.lua` - Example prototypes:
  - player, rat, goblin, orc (entities)
  - health_potion, gold_pile (items)
  - wall, floor (tiles)

### Design Decisions

- Uses Lua module (require) instead of YAML parsing
- Zero dependencies, native LÖVE support
- Deep copy on spawn to preserve original prototypes
- Overrides parameter allows per-spawn customization

### Lua 替代 YAML

**为什么用 Lua 而非 YAML 定义原型？**

| 方面 | Lua | YAML |
|------|-----|------|
| 实现成本 | 0（原生 require） | 需要解析器 |
| 动态数据 | 随时可以 computed value | 静态 |
| 轻量逻辑 | 可包含函数/计算 | 仅数据 |
| 性能 | 最好（Lua 原生） | 需要解析 |
| 代码集成 | 无缝 | 需要工具桥接 |

**优势**：

- 实现成本为 0
- 支持"动态数据"和"轻量逻辑"
- 性能最好
- 和代码无缝集成

---

## 系统基类

### Added

- `src/ecs/system.lua` - System base class with:
  - `System:new(opts)` - Create system with priority, enabled, name options
  - `System:extend(className)` - Create subclass
  - `System:init(world)` - Initialize when added to world
  - `System:onAddToWorld(world)` - Called when added to world
  - `System:update(dt, world)` - Frame update (override in subclass)
  - `System:shutdown()` - Cleanup when world destroyed
  - `System:onRemoveFromWorld()` - Called when removed from world
  - `System:enable()` / `disable()` - Enable/disable system
  - `System:isEnabled()` - Check if enabled
  - `System:getName()` / `setName()` - Name management

### Design Decisions

- Systems are added to World with priority ordering
- Disabled systems are skipped during update
- init/shutdown lifecycle for proper resource management
- Subclass pattern using :extend() for custom systems

---

## 组件生命周期

### Added

- `src/ecs/component.lua` - Component base class with:
  - `Component:new(name, data)` - Create component with data
  - `Component:extend(className)` - Create subclass
  - `Component.create(name, data)` - Factory helper
  - Lifecycle stages: PRE_ADD → ADDING → ADDED → INITIALIZING → INITIALIZED → STARTING → RUNNING → STOPPING → STOPPED → REMOVING → DELETED

### Lifecycle Hooks

- `OnPreAdd()` - Called before component added to entity
- `OnAdd()` - Called when component is being added
- `OnAdded()` - Called after component is added
- `OnInitialize()` - Called when all components added (entity init phase)
- `OnStartup()` - Called when entity fully initialized
- `OnShutdown()` - Called when entity is shutting down (before removal)
- `OnRemove()` - Called when component is being removed
- `OnDeleted()` - Called after component is removed

### Design Decisions

- Supports both plain table components and Component instances

### 架构重构：ShouldDespawn 模式

最初实现的生命周期回调存在设计问题：执行时机微妙、访问已销毁组件导致崩溃。

**新设计**：

- `World:despawn(entityId, reason)` - 标记实体添加 ShouldDespawn 组件
- `World:processDespawns()` - 批量处理销毁
- 用户通过 CleanupSystem 在销毁前执行自定义逻辑

```lua
local CleanupSystem = {
    priority = 1000,
    update = function(self, dt, world)
        local toCleanup = world:query({"ShouldDespawn"})
        for _, result in ipairs(toCleanup) do
            -- 自定义清理逻辑
        end
        world:processDespawns()
    end
}
```

---

## 事件系统

### Added

- `src/core/events.lua` - EventBus implementation with:
  - `EventBus:new()` - Create a new event bus
  - `EventBus:on(eventName, handler, priority)` - Subscribe to event
  - `EventBus:emit(eventName, data)` - Emit broadcast event to all subscribers
  - `EventBus:emitTo(targetId, eventName, data)` - Emit directed event to specific entity
  - `EventBus:emitToMany(targetIds, eventName, data)` - Emit to multiple entities
  - `EventBus:off(eventName, index)` - Unsubscribe handler
  - `EventBus:clear()` - Clear all listeners
  - `EventBus:count(eventName)` - Get listener count
  - `EventBus:child()` - Create child bus inheriting parent listeners

### Design Decisions

- Handlers stored in priority order (lower = called first)
- emit() collects listeners from self and all ancestors
- emitTo() for entity-specific events ("Entity 5 received 10 damage")
- emitToMany() for multi-target events (explosions, AoE)
- emit vs emitTo: broadcast vs directed event pattern
- Returns unsubscribe function from :on()
- Copy listeners during emit to avoid modification issues

### EventBus 优化

#### Dirty Flag 优化

Lua 的表天生适合实现 Dirty Flag 数据结构，平衡注册/注销和 emit 的开销。

**数据结构**：

- `listeners` - 原始未排序的处理器列表
- `sortedHandlers` - 缓存的排序后处理器
- `dirty` - 脏标记表，eventName -> true 表示需要重建缓存

**工作流程**：

1. `on()` 注册时：添加处理器，设置 dirty 标记
2. `off()` 注销时：移除处理器，设置 dirty 标记
3. `emit()` 时：
   - 检查 dirty 标记
   - 若 dirty，调用 `_rebuild()` 重建排序缓存
   - 使用缓存分发事件

**好处**：注册/注销 O(1)，多次 emit 只在必要时重建缓存

### Refactored

- `src/core/events.lua` - EventBus 性能与功能优化：
  - **emitTo targetId 过滤**：新增 `_getHandlers(eventName, targetId)` 方法，`emitTo` 现在只调用匹配 targetId 的 handler（targetId=nil 表示通用 handler）
  - **排序优化**：用 `table.sort()` 替换手写插入排序，更简洁高效
  - **emitToMany 优化**：在循环前统一 rebuild cache 一次，避免 N 次重复检查 dirty 和 rebuild

### Breaking Changes

- `EventBus:on()` 新增可选参数 `targetId`，用于注册定向 handler：`bus:on("damage", handler, 0, entityId)`
- 只有匹配 targetId（或 targetId=nil）的 handler 会被 `emitTo(targetId, ...)` 调用

---

## ECS Core 基础

### Added

- `src/core/ecs.lua` - ECS core implementation with:
  - `World:new()` - Create a new world instance
  - `World:spawn(components)` - Create entity with components, returns id
  - `World:despawn(id)` - Destroy entity by id
  - `World:query(componentNames)` - Query entities by required components
  - `World:addSystem(system)` - Register a system to the world
  - `World:update(dt)` - Update all systems with delta time

### Design Decisions

- Entity IDs use incremental integers starting from 1
- Component storage uses array per component type for O(1) lookup
- Query returns array of {id, components} objects
- Systems are stored in priority order for update sequence
- No LÖVE dependencies - pure Lua implementation for testability

### Bug Fixes

#### 架构重构：OOP → 纯表 ECS

**问题**：原设计使用OOP基类（System:extend, Component:extend），没有实际好处，增加复杂度。

**变更**：

- 删除 `src/ecs/system.lua` - OOP基类
- 删除 `src/ecs/component.lua` - OOP基类
- 所有系统改为纯表定义（6个文件）

**新系统格式**：

```lua
local MovementSystem = {
    priority = 1,
    name = "MovementSystem",
    init = function(self, world) ... end,
    update = function(self, world, dt) ... end
}
return MovementSystem
```

**好处**：

- 无元表开销
- 更简洁，符合ECS原则
- 代码更易理解和维护

**Breaking Changes**：

- 系统update函数签名改为 `update(self, world, dt)`
- 移除 `:new()` 调用，直接传表给 `world:addSystem()`
