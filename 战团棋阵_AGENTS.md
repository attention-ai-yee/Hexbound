# AGENTS.md - 《战团棋阵》AI 开发约束

## 必读

完整规则见 `docs/DEVELOPMENT_SPEC.md`。本项目使用 Godot 4.6.3 Stable、GDScript 2.x、Compatibility 渲染器。

## 不可变目标

- 6 人比赛：1 真人 + 5 规则型 AI。
- 常规 18-24 分钟，极端不超过约 28 分钟。
- 首期 Windows + Android；微信小游戏只做后续 POC。
- 包含战团开局、阵核、王牌、重组、终局预判。
- 核心逻辑可无头模拟、可复现、可回放。

## 架构硬约束

1. `src/domain` 与 `src/battle` 不得依赖 Node、场景、动画、音频或真实帧率。
2. 战斗固定 20 Tick/秒，随机数只能来自可序列化 DeterministicRng。
3. 表现层只消费 BattleEvent，不得直接决定伤害、死亡、移动或胜负。
4. UI 和 Bot 都只能通过 Command 修改 MatchState。
5. 配置启动全量校验；失败命令必须原子回滚。
6. 所有排序提供稳定次级键；禁止依赖 Dictionary 遍历顺序。
7. 平台功能只能通过 PlatformBridge。

## 每个任务的工作流

- 只执行指定 T 编号，不提前铺设大量空壳。
- 阅读规范、现有代码和测试，先写失败测试。
- 实现最小闭环，运行相关测试；领域改动运行 1000 局冒烟。
- 输出修改文件、测试命令和结果、已知问题。
- 不得自行调整数值或规则来掩盖缺陷。

## 常用命令

```bash
godot --headless --path . --script res://tools/test_runner.gd -- --suite all
godot --headless --path . --script res://tools/validate_data.gd
godot --headless --path . --script res://tools/simulate_matches.gd -- --matches 1000 --bots-only --output reports/sim_1000.json
```

## 源信息优先级

开发规范/批准的变更记录 > 自动化测试 > data 配置 > 现有源码 > AI 推断。发现前四项冲突时必须报告，不得静默决定。
