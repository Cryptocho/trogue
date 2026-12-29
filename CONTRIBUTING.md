# 参与 Trogue 开发

新增一段内容，先找最相近的现有实例。通常只需改这段内容自己的文件、素材和测试；如果还得在几个公共文件里登记同一个 ID，先找已有的内容插件或回调入口。`src/content/<类别>/<名字>/plugin.lua` 会被自动发现，不用另维护一张注册表。

Git 能自动合并，不代表注册不会冲突：插件 ID 和各类内容 ID 必须在各自的注册表中唯一。依赖其他插件时显式写 `requires`（见[匕首插件](src/content/weapons/dagger/plugin.lua)），不要覆盖或修改其他插件的定义；游戏运行时从当前规则引擎查定义，不沿用注册时缓存的引用。

## 给一个地点加互动

参考[橡木洞插件](src/content/areas/oak_hollow/plugin.lua)。物件、线索和选择留在区域插件，用 `interactions` 绑定物件；需要结算的选项用 `onChoose(story, option, ctx)`，不往公共命令分派加地点专属分支。回调执行时原面板已经关闭，需要反馈就打开结果面板。

搜查尸体时，从 `ctx.scene` 读预先生成的遗物。`ctx.giveItems(ids)` 成功返回 `true, 物品定义列表`；背包空间不足、物品未知或背包不可用时，返回 `false` 和原因（`no_space`、`unknown_item`、`unavailable`），背包不变。失败只提示，不发金币、不标记已领取；成功才结算金币、标记尸体，并用 `ctx.playCue(id)` 播放已有音效。覆盖包满、腾空重试、离开再回来不能重复领奖。

## 加一把武器或一种敌人

- **武器**：参考[匕首插件](src/content/weapons/dagger/)。装备数值在 `gear.lua`，技能树在 `tree.lua`，专属技能、效果和状态在 `definitions.lua`，专属规则在 `rules.lua`，由插件的 `install` 注册。验证实际装备、施放和卸下。
- **敌人**：参考[狼类插件](src/content/enemies/wolves/plugin.lua)。原型放战斗组件和精灵，区域决定生成位置。`Actor.displayName` 是显示名，`bossHint` 是远处方位提示用的线索（如「狼嚎」），`bossEmblem` 指定徽记。`isBoss` 供通用系统识别首领；剧情任务由自己的规则结算，不能把打倒任意首领当成任务完成或整局胜利。
- **表现**：例如在[匕首的 `presentation.lua`](src/content/weapons/dagger/presentation.lua) 给 `presentation.buffs` 按状态 ID 提供中文名、说明和图标。[UI](src/ui/content_presentation.lua) 从现有插件清单汇集这些定义，不必在 HUD 增加 ID 特判。要显示的新状态配齐 32×32 图标和同名的 16×16 头顶图标。

## 哪一层该知道什么

每项事实只留一个可写来源。[木料任务](src/story/timber.lua) 的进度在 `story.timber`，不要再在 `story` 顶层或 `game` 镜像一份。敌人的剩余生命和地上掉落属于本局实体，尸体是否已搜属于区域状态，往返时用已有快照恢复。光标、对话选中项和音效只是即时反馈，不决定剧情进度；插件定义是模板，不保存本局结果。

`main.lua` 接线，剧情入口分派，[`src/core/rules/`](src/core/rules/) 放通用战斗规则。共用机制确实要变（如命中结算、背包容量校验、面板热区）才改相应公共实现，并覆盖受影响的调用。只对一个地宫、武器或敌人生效的规则放在自己的模块；共享代码读配置或调用回调，不按具体内容 ID 分支。

## 一次小改怎么合

例如，一人在橡木洞加一块可检查的路牌，在区域插件加物件和 `interactions`，并验证不挡路；另一人给匕首「碎步」加一回合命中加成，在匕首插件里完成状态和表现，验证加成与到期。两边不必改 `main.lua` 或 HUD，只各自在 `[Unreleased]` 下新增一节，如「橡木洞路牌」「碎步后的命中加成」，写明影响文件和玩家可见变化。

改到同一路径不等于会冲突，不同行的改动通常能自动合并。若两节插在 `CHANGELOG.md` 的同一处，保留两节和原有历史，不用任一分支的整份文件覆盖；若两边都改了公共接口，合并后一起核对调用方和测试。

在仓库根目录运行：

```sh
luajit tests/run_tests.lua
git diff --check
git diff --stat origin/main...HEAD  # PR 以 main 为目标时，检查分支带入了什么
tests/run_isolated_smoke.sh --smoke --artifacts-dir="$PWD/.smoke"
```

`tests/test_*.lua` 会被自动发现；新用例沿用相邻文件的注册方式。`--smoke` 在私有显示上检查启动，不替代画面验收；`--play` 也使用私有显示，不会在日常桌面出现。在正常游戏内可按 **F1** 跳到相关预设，检查画面和交互。产物不进提交。
