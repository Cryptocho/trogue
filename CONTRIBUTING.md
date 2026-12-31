# 参与 Trogue 开发

新增一段内容，先找最相近的现有实例。通常只需改这段内容自己的文件、素材和测试；如果还得在几个公共文件里登记同一个 ID，先找已有的内容插件或回调入口。`src/content/<类别>/<名字>/plugin.lua` 会被自动发现，不用另维护一张注册表。

Git 能自动合并，不代表注册不会冲突：插件 ID 和各类已注册的内容 ID 必须在各自的注册表中唯一。依赖其他插件时显式写 `requires`（见[匕首插件](src/content/weapons/dagger/plugin.lua)），不要覆盖或修改其他插件的定义；游戏运行时从当前规则引擎查定义，不沿用注册时缓存的引用。

## 给一个地点加互动

参考[橡木洞插件](src/content/areas/oak_hollow/plugin.lua)。在自己的 `buildScene` 里放物件；用 `scene.objectLabels = true` 开启名称牌，给可互动的物件设 `interactive = true` 和 `label`，再按物件 ID 写同一区域的 `interactions`。物件 ID 只需在当前场景唯一，另一处区域可以用同名 ID。

- **素材和热区**：`object.art` 填 `src/assets/story/` 下不带 `.png` 的路径，可用区域子目录。`object.visual` 可设 `scale`、`fogOpacity = true`（迷雾中以透明度淡出）和 `shadow = false` 或 `{width, height, offsetY, alpha}`。`visual.pick = {x, y, w, h}` 是相对物件屏幕锚点的 2K 画布像素矩形，不是地图碰撞范围。
- **可进出的门洞**：给入口物件设 `entrance = true`，用 `object.visual.pick` 圈住贴图上的门洞，而不是整幢建筑。由 [`story_object_view.lua`](src/ui/story_object_view.lua) 复用同一矩形做门洞点击热区和悬停边框；边框沿门洞画深色外描边与 `P.focus` 彩色内线，不另加文字。橡木洞树洞、店铺室内出口、红林前哨的铁匠铺、裁缝铺与武器店门面都沿用各自的美术与锚点。隐藏或不在视野内的入口不响应点击或悬停；石门打开后若不再可互动，也不应命中。新增入口时覆盖边框内外的点击与悬停，以及入口不可交互时的行为。
- **搜查和面板**：需要先探查的物件用 `hidden = true` 和 `object.searchReveal = {label, unit, cue}`，让通用探查揭示物件并反馈。`interactions[物件ID]` 写 `text`；`inspect`（默认）和 `dialogue` 面板可用 `inspectArt = {image, scale}` 配图，`note` 不接受该字段。面板有角色肖像时优先显示肖像；`image` 与 `art` 用同样的素材路径。
- **选项和结算**：在 `onChoose(story, option, ctx)` 里通过 `ctx.scene` 读写本次场景，需反馈时打开结果面板（原面板已关闭），用 `ctx.playCue(id)` 播放已有音效。`ctx.giveItems(ids)` 一次发齐，返回 `true, 物品定义列表`；失败时背包不变，返回 `false` 和 `no_space`（空间不足）、`unknown_item`（未知物品）或 `unavailable`（背包不可用）。失败时只提示，成功后再结算金币、标记领取。

例如，两人都用物件 ID `marker` 和 `interactions.marker`，各自在自己的区域完成画面、文案和操作：

- **橡木洞**：在 `src/content/areas/oak_hollow/` 加一块探查后显露的路牌，配 `src/assets/story/oak_hollow/trail_marker.png` 和覆盖牌面的热区。检视文案写「刻痕指向北边的岔路」，「拓印刻痕」在回调中标记这块路牌已拓印。在 `tests/test_oak_trail_marker.lua` 验证揭示、互动和往返后保留记录。
- **强盗营地**：在 `src/content/areas/bandit_camp/` 加一只补给箱，配 `src/assets/story/bandit_camp/supply_crate.png` 和覆盖箱身的热区。检视文案写「箱里还有几份干粮」，「收起补给」成功入包后才标记领过。在 `tests/test_bandit_supply_crate.lua` 验证包满、腾空重试和往返后不能重复领取。

两个 `test_*.lua` 文件会自动发现，用例名保持唯一即可；不必改共同测试清单、`main.lua` 或公共 UI。

## 加一把武器或一种敌人

- **武器**：参考[匕首插件](src/content/weapons/dagger/)。装备数值在 `gear.lua`，技能树在 `tree.lua`，专属技能、效果和状态在 `definitions.lua`，专属规则在 `rules.lua`，由插件的 `install` 注册。验证实际装备、施放和卸下。
- **敌人**：参考[狼类插件](src/content/enemies/wolves/plugin.lua)。原型放战斗组件和精灵，区域决定生成位置。`Actor.displayName` 是显示名，`bossHint` 是远处方位提示用的线索（如「狼嚎」），`bossEmblem` 指定徽记。`isBoss` 供通用系统识别首领；剧情任务由自己的规则结算，不能把打倒任意首领当成任务完成或整局胜利。
- **表现**：例如在[匕首的 `presentation.lua`](src/content/weapons/dagger/presentation.lua) 给 `presentation.buffs` 按状态 ID 提供中文名、说明和图标。[UI](src/ui/content_presentation.lua) 从现有插件清单汇集这些定义，不必在 HUD 增加 ID 特判。要显示的新状态配齐 32×32 图标和同名的 16×16 头顶图标。

## 哪一层该知道什么

每项事实只留一个可写来源。路牌是否拓印、箱子是否领过记在场景物件上，由已有区域快照恢复，不写回插件模板。跨区域任务的进度放在自己的剧情模块指定的状态下（如[木料任务](src/story/timber.lua) 的 `story.timber`），不在 `story` 顶层或 `game` 镜像。敌人的生命和地上掉落由本局实体保存，光标和音效不决定进度。

`main.lua` 接线，剧情入口分派，[`src/core/rules/`](src/core/rules/) 放通用战斗规则。共用机制确实要变（如命中结算、背包容量校验、面板热区）才改相应公共实现，并覆盖受影响的调用。只对一个地宫、武器或敌人生效的规则放在自己的模块；共享代码读配置或调用回调，不按具体内容 ID 分支。

## 一次小改怎么合

各自把 `CHANGELOG.md` 的新条目加在 `## [Unreleased]` 最前，用 `### 功能描述` 小标题和 `- 影响的文件:` 列出相关路径（用反引号包裹），写清玩家可见的变化。两条插在同一处而冲突时，保留两条及原有历史，商定新条目在顶部的顺序，不用任一分支的整份文件覆盖。确实同改了一个公共接口，再一起核对调用方和测试。

在仓库根目录运行：

```sh
luajit tests/run_tests.lua
git diff --check
git diff --stat origin/main...HEAD  # PR 以 main 为目标时，检查分支带入了什么
tests/run_isolated_smoke.sh --smoke --artifacts-dir="$PWD/.smoke"
```

`--smoke` 在私有显示上检查启动，不替代画面验收；`--play` 也使用私有显示，不会在日常桌面出现。在正常游戏内可按 **F1** 跳到相关预设，检查画面和交互。产物不进提交。
