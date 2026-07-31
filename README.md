# 战团棋阵 Hexbound

Godot 4 六边形自走棋（1 名真人 + 5 名 AI 对战）。全部 UI 以代码构建，棋盘自绘渲染，战斗引擎确定性回放（同种子必得同结果）。

- 30 名棋子 / 6 大战团 / 多职业羁绊
- 三套棋子皮肤：经典图标（emoji）/ Q 版卡通 / 东方水墨（默认），立绘运行时自动抠图
- 费用色体系（1 灰白 / 2 绿 / 3 蓝 / 4 紫 / 5 金）、星级合成、装备核心、经济利息

## 环境要求

| 依赖 | 版本 / 说明 |
|---|---|
| 操作系统 | Windows 10/11 x64（开发与测试均在 Windows） |
| Godot 引擎 | **v4.6.3-stable win64**（标准版即可，无需 .NET 版） |
| PowerShell | 系统自带即可（5.1+） |

除 Godot 引擎二进制外无任何其他依赖：不需要安装 Python/Node，全部游戏数据在 `data/*.json`，全部资源已随仓库提供（`assets/`）。

## 快速开始（新电脑）

### 1. 克隆仓库

```powershell
git clone https://github.com/attention-ai-yee/Hexbound.git
cd Hexbound
```

### 2. 下载 Godot 引擎（不入库，需手动放置）

从官方发布页下载 **Godot v4.6.3-stable Windows 64 位**（标准版 zip）：

- 官网：https://godotengine.org/download/archive/
- 或 GitHub 直链：https://github.com/godotengine/godot/releases/tag/4.6.3-stable

解压后把这两个文件放到仓库的 `tools\godot\` 目录（目录不存在就新建）：

```
tools\godot\Godot_v4.6.3-stable_win64.exe          （游戏窗口用）
tools\godot\Godot_v4.6.3-stable_win64_console.exe  （命令行/无头测试用）
```

> 提示：若用 PowerShell 脚本下载 GitHub 资源，需先启用 TLS 1.2：
> `[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12`

### 3. 启动游戏

```powershell
powershell -ExecutionPolicy Bypass -File tools\run.ps1
```

脚本会自动完成首次资源导入（生成 `.godot/` 缓存，约几十秒），然后拉起游戏窗口（自动最大化）。之后再次启动无需等待。

也可以手动执行等价命令：

```powershell
# 首次先导入资源（新克隆必做一次，否则贴图/音频加载失败）
tools\godot\Godot_v4.6.3-stable_win64_console.exe --headless --path . --import
# 启动游戏
tools\godot\Godot_v4.6.3-stable_win64.exe --path .
```

或者直接用 Godot 编辑器打开根目录的 `project.godot` 后按 F5 运行。

## 验证安装（冒烟测试）

无头跑一局完整 AI 对局，末行输出 `ok=true` 即环境正常：

```powershell
powershell -ExecutionPolicy Bypass -File tools\run.ps1 -Smoke
# 期望输出类似：UI_SMOKE rounds=12 game_over=true rankings=6 ok=true
```

## 项目结构

```
├── project.godot          # Godot 项目配置（1280×720 画布，keep 等比拉伸，启动即最大化）
├── data/                  # 全部数值配置（JSON）：棋子/羁绊/装备核心/对局规则
│   ├── units.json         #   30 名棋子定义
│   ├── traits.json        #   战团/职业羁绊
│   ├── game_rules.json    #   经济、扣血、备战时长等对局规则
│   ├── items.json / cores.json
├── src/
│   ├── game.gd            # 全局单例（皮肤、玩家名、对局入口）
│   ├── domain/            # 领域逻辑：MatchController、玩家状态、六边形坐标
│   ├── battle/            # 确定性战斗引擎（tick 制，事件流回放）
│   ├── ai/                # AI 玩家决策
│   ├── infrastructure/    # 数据注册表、对局日志、音效
│   └── presentation/      # 主菜单 / 比赛主界面（全代码构建 UI）
├── assets/
│   ├── portraits/         # 棋子立绘（chibi / ink 两套，运行时抠图直贴）
│   └── audio/             # 音效
├── tests/                 # 无头测试场景（ui_smoke / sim_match / portrait_probe）
├── tools/
│   ├── run.ps1            # 可移植启动脚本（本 README 使用的入口）
│   └── gen_portraits.ps1  # 立绘批量生成脚本（Pollinations.ai 文生图）
├── logs/                  # 运行时对局日志（不入库）
└── 战团棋阵_Godot完整游戏设计与开发文档_v1.0.md   # 完整设计文档
```

## 常见问题

- **首次启动黑屏 / 棋子没有图片或声音**：没有做首次资源导入。执行 `tools\godot\..._console.exe --headless --path . --import` 后重试（`tools\run.ps1` 会自动处理）。
- **新增了图片/音频文件运行时加载不到**：Godot 要求先导入，重跑一次上面的 `--import` 命令。
- **音乐没有声音**：默认关闭背景音乐，游戏内右上角按钮可开启。
- **想重新生成立绘**：运行 `tools\gen_portraits.ps1`（走 Pollinations.ai 免费接口，需联网）。

## 设计文档

- [战团棋阵_Godot完整游戏设计与开发文档_v1.0.md](./战团棋阵_Godot完整游戏设计与开发文档_v1.0.md)
- [战团棋阵_AGENTS.md](./战团棋阵_AGENTS.md)（AI 协作开发说明）
