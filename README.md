# whale-pet 🐋

> 一只住在 Windows / macOS 桌面右下角的 DeepSeek 鲸鱼娘挂件

## 下载

| 平台 | 版本 | 下载文件 |
|---|---|---|
| **Windows** 10/11 | [v1.1.1 · Windows 版](https://github.com/abcdefghiklmwvz123456789-ManBo/whale-pet/releases/tag/v1.1.1) | `whale-pet-v1.1.1-win.zip` |
| **macOS** 12+ | [v1.1.1 · macOS 版](https://github.com/abcdefghiklmwvz123456789-ManBo/whale-pet/releases/tag/v1.1.1) | `whale-pet-v1.1.1-mac.zip` |

> 两个版本共用同一份源码仓库，按平台各下各的包即可。也可以直接 clone 仓库手动跑源码。

## 来源说明 / Credits

本项目基于 **DeepSeek 官方 Agent 框架 [DSH](https://github.com/deepseek-ai/DSH)** 内置的网页鲸鱼挂件插件（`dsh-whale-widget`）**改造而成**：

- 鲸鱼娘形象与音效素材均来自原挂件项目，版权归原项目（DeepSeek）所有
- 桌面版逻辑（窗口、托盘交互、余额轮询、峰谷时段时钟等）为独立重写的实现：Windows 版为 PowerShell/WPF，macOS 版为 Swift/AppKit
- 由网页悬浮层改造成可独立运行的桌面常驻挂件

## 功能

- 🐋 桌面右下角悬浮鲸鱼，可拖拽、可摸头（会摇尾巴）
- 💰 自动轮询 DeepSeek API 余额，余额变动时气泡提醒
- 🕐 实时北京时间时钟 + **峰谷时段标签**：
  - 🟠 高峰（橙色）：工作日 9:00–12:00、14:00–18:00（北京时间）
  - 🟢 谷价（绿色）：其余时间，**周末与法定节假日全天谷价**（内置节假日表）
  - 与 DeepSeek API 峰谷定价规则一致，谷价时段随便跑
- 💬 点击台词按峰谷分池：谷价时段说"谷价随便跑"，高峰说"省着点用"，凌晨 0–5 点额外触发熬夜台词
- 🔊 摸头/点击音效
- 🖱️ 拖拽 + 位置记忆（重启回到原地）

### v1.1.2 新增

- ⏳ **峰谷切换倒计时**：时间条后面直接显示「→高峰 2h13m」，到点自动提醒一次（可在菜单关）
- 📊 **今日用量进度条**：以近 7 日峰值的日均当预算，正常蓝 / 接近橙 / 超了红
- 📈 **用量统计面板**：今日 / 昨日 / 近 7 天 / 近 30 天 / 最近充值 + 近 7 天柱状图
- 🧾 **消耗账本**：每次余额变化写 `pet-ledger.jsonl`，可一键导出 JSONL/CSV
- 🔔 **余额提醒**：低于阈值（默认 ¥5）转橙色并在气泡上提示，每天只提醒一次
- 💤 **休息提醒**：连续用满 60 分钟说一句，真的离开了（5 分钟没输入）就自动重新计时
- 🙃 **发呆台词**：5 分钟没碰键鼠时自己嘟囔一句
- 🖥️ **系统托盘图标**：左键显示/隐藏，右键完整菜单，鼠标悬停看余额和峰谷
- ⌨️ **全局快捷键**：`Ctrl+Shift+F9` 立即刷新，`Ctrl+Shift+F10` 显示/隐藏
- 🚀 **开机自启**：默认开启，自动写 `启动\whale-pet-autostart.vbs`，用 wscript 以隐藏窗口拉起（**开机不闪黑框**），菜单里可随时关掉
- 🖱️ **滚轮缩放**：0.6x–1.8x，也可在「大小」菜单里选
- ⌨️ **双击打开 DSH**：双击鲸鱼娘直接切到 DeepSeek Harness 窗口
- 🔑 **右键设置 API Key**：不再只认 DSH 凭证文件，可自己填（存 `~/.whale-pet/key.txt`）
- 🧩 **多实例**：`-Instance=left` 参数可再开一只放在另一块屏幕（状态文件互不影响）

### v1.1.2 修复

- 🐛 **节假日判定没生效**：时钟里的峰谷标签以前没查节假日表，国庆春节照样显示「高峰」
- 🐛 **跨日不清零**：以前跨天时会把前一天的花费继续累加，现在自动归档到历史并重新起算
- 🐛 **记账偏差**：旧版把「前一分钟的花费」也会算进今日，现在只认首次观测和余额下降
- 🐛 **吞异常**：内部异常以前静默丢弃，现在写进 `pet-error.log`
- 🐛 **改过的音效不重拷**：替换 `Ya1.wav` 等文件后现在会自动同步（按大小+修改时间）
- 🐛 **多显示器**：「回到右下角」和拖拽吸附现在认鼠标所在那块屏
- 🐛 **气泡顶出屏幕**：窗口高度改为自适应，气泡出现时向上长，顶到屏幕边就不再长

## 运行要求

**Windows**

- Windows 10/11
- Windows PowerShell 5.1（系统自带，无需安装任何东西）

**macOS**

- macOS 12+（Apple Silicon / Intel 均可）
- Xcode Command Line Tools（首次双击 `install.command` 会自动引导安装）

## 使用方法

### Windows

双击 `restart-whale.bat` 即可启动/重启。

或手动：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File .\whale-pet.ps1
```

### macOS

1. 双击 `whale-mac/install.command`
2. 首次运行会引导安装 Xcode Command Line Tools（约 10 分钟），装完**再双击一次**
3. 之后全自动：编译 → 生成 `WhalePet.app` → 启动

> 若提示「无法验证开发者」：右键 `WhalePet.app` → 打开 → 再点打开
> 开机自启：系统设置 → 通用 → 登录项，把 `WhalePet.app` 拖进去

首次运行请在右键菜单里填入你的 DeepSeek API Key（Mac 上若装过 DSH，会自动读取 `~/.dsh/.credentials.yaml`，可省掉这一步）。

## 文件说明

| 文件 | 作用 |
|---|---|
| `whale-pet.ps1` | Windows 版主程序（单文件，无依赖） |
| `restart-whale.bat` | Windows 一键启动/重启 |
| `whale-mac/whale-mac.swift` | macOS 版主程序（Swift/AppKit 单文件，无第三方依赖） |
| `whale-mac/Info.plist` | macOS 应用配置（LSUIElement，不出现在 Dock） |
| `whale-mac/install.command` | macOS 一键安装（编译 → 生成 WhalePet.app → 启动） |
| `Ya1.wav` `Ya2.wav` `D1.wav` `D2.wav` | 音效 |
| `whale.png` / `rua.gif` | 鲸鱼娘素材（来自原挂件） |
| `tests/run-tests.ps1` | 无界面回归测试（峰谷判定 / 切换点 / 时长格式） |
| `CHANGELOG.md` | 版本变更记录 |
| `whale-pet-state.json` | 运行时状态（位置、余额、历史，自动生成） |
| `pet-ledger.jsonl` | 运行时消耗账本（自动生成，可导出） |
| `pet-error.log` | 运行时错误日志（只记异常） |

## 自检与调试

```powershell
# 无界面自检：打印 PowerShell 版本、资源、GIF 帧数、API 是否连通
powershell -NoProfile -ExecutionPolicy Bypass -File .\whale-pet.ps1 -Diag

# 回归测试
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-tests.ps1

# 演示一次点击效果（3 秒后自动触发，12 秒后退出）
powershell -NoProfile -ExecutionPolicy Bypass -File .\whale-pet.ps1 -SelfTest

# 再开一只放在另一边（状态文件独立）
powershell -NoProfile -ExecutionPolicy Bypass -File .\whale-pet.ps1 -Instance=left
```

## License

代码部分 MIT。鲸鱼娘形象及音效素材版权归 DSH 鲸鱼挂件原项目所有，仅作学习交流使用。
