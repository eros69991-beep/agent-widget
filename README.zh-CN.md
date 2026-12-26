# Agent 额度小组件

[English](README.md) | **简体中文**

> 国内打不开 GitHub？请访问 **AtomGit 国内镜像**：https://atomgit.com/Kai1116ek/agent-widget（内容和 GitHub 完全一样）

把 **Claude（含 Claude Code / Duet）**、**Gemini App**、**Antigravity（Gemini / Claude/GPT 两个额度池）**、**ChatGPT（Codex）**、**Muse**、**Cursor**、**Windsurf**、**Trae**、**GrokBot**、**WorkBuddy**、**Kimi**、**MiniMax**、**智谱 GLM**、**DeepSeek**、**硅基流动**、**GitHub Copilot** 和 **OpenRouter** 共 **17 家 AI 平台**的剩余额度与余额，做成苹果电量风格的圆环，放在 **Mac / Windows 桌面**、**iPhone 主屏幕**和 **Android 桌面**上。其中 12 家还没用真实账号测过，标为[实验性](#使用前提先看这里)；**Windows 版目前只能查 Claude、Antigravity 和 Codex 这 3 家**。

Mac 版还能**同一家登录多个账号**（桌面上只占一个圆环，角标显示 `×2`），并且带一个**省额度的任务助手**：用大白话写下要做的事，它按难度自动挑一个够用又最省额度的模型。

iPhone 和 Android 版的 Claude / Codex 也可以**不用电脑，手机直接查**。

用 AI 写东西写到一半，突然提示“额度用完了”？装上这个，一眼就能看到每家还剩多少、多久后恢复。

**Mac 桌面**

![Mac 效果图](docs/screenshot.png)

**Windows 桌面**

![Windows 效果图](docs/windows.png)

- 圆环越满，剩得越多；**剩余不到 20% 时圆环变红**
- 每个圆环下面的小字是**多久后恢复**
- 在 AI 里正常聊天，圆环会自己更新，不用管它
- 开机自动启动；按住可以拖到任意位置；右键可以“立即刷新”或“退出”
- Mac 版还有**菜单栏图标**和**灵动岛模式**（拖到屏幕顶部正中，就变成一条贴着刘海的黑色小胶囊），见 [Mac 的菜单栏图标和灵动岛](#mac-的菜单栏图标和灵动岛)
- **用哪家就显示哪家**：未配置或未登录的平台自动隐藏，不会把桌面撑乱
- **展开 / 嵌套双排版**：右键或点菜单栏随时切换「展开分组（自动折行）」或「紧凑嵌套双环（每家 1 环）」
- **多账号支持（角标 `×N`）**：同一家有多个号时桌面只占 1 环（自动显示余量最足的号并标 `×2`），点开图标详情即可看每个号的剩余额度
- **点击看详情**：点任意图标弹出精确重置时刻、近 7 天消耗剖析（含 Claude Duet 端别占比）与动态省额建议
- **Mac 省额度任务助手**：用大白话派活，自动挑够用又最省的模型；支持 Claude Code、Antigravity、Codex 三种命令行工具；低档没做好会自动换高一档重做
- 免费、开源，**不收集任何数据**，登录信息和日志都只留在你自己的设备上

---

## 目录

- [圆环是什么意思](#圆环是什么意思)
- [使用前提与支持平台（17 家）](#使用前提先看这里)
- [多账号和省额度任务助手（Mac）](#多账号和省额度任务助手mac)
- [安装：Mac](#安装mac)
- [Mac 的菜单栏图标和灵动岛](#mac-的菜单栏图标和灵动岛)
- [安装：Windows](#安装windows)
- [iPhone 小组件](#iphone-小组件)
- [Android 小组件](#android-小组件)
- [只显示其中几家 / 调整顺序](#只显示其中几家--调整顺序)
- [常见问题](#常见问题)
- [隐私和原理](#隐私和原理)
- [卸载](#卸载)

---

## 圆环是什么意思

| 圆环 | 意思 |
| --- | --- |
| 电量（绿色） | 电脑或手机的电量，充电时显示闪电。台式机没有电池就不显示 |
| Claude 5h（橙色） | Claude 每 5 小时的额度还剩多少 |
| Claude 7天（橙色） | Claude 每周的额度还剩多少 |
| Gemini App 5h / 周（兰紫） | Gemini 网页版 / 桌面版 / 手机 App 的 5 小时和每周额度还剩多少 |
| AG Gemini 5h / 周（蓝色） | Antigravity 里 Gemini 模型的 5 小时和每周额度还剩多少 |
| Codex 5h / 周（银灰） | Codex 每 5 小时 / 每周额度还剩多少 |
| AG Claude/GPT 5h / 周（星云紫） | Antigravity 里 Claude 和 GPT 模型共用的那个独立额度池 |
| Muse / Cursor / Windsurf / Trae / GrokBot / WorkBuddy | 网页一键登录同步的周期额度、周池、按量或积分（未登录自动隐藏） |
| Kimi / MiniMax / 智谱 GLM / DeepSeek / 硅基流动 / Copilot / OpenRouter | 贴 API Key 自动显示的 5h/周额度或 `¥ / $` 余额（未配置自动隐藏） |
| `×2` / `×3` 角标 | 该平台已添加多个账号，桌面环显示当前余量最足的号，点开详情看各号明细 |

数字是**剩余**的百分比，不是已经用掉的。“—” 表示还没拿到数据。

---

## 使用前提（先看这里）

不用每家都有，**有哪家就显示哪家**。

> **Windows 版目前只能查 3 家**：Claude、Antigravity（AG Gemini / AG Claude/GPT）和 Codex。下面的 Gemini App、网页登录和贴 Key 的几家，要用 Mac 版。

- **Claude**：需要 Claude **Pro 或 Max 订阅**，并且在 **Claude Code** 里登录过一次（在终端里输入 `claude`，按提示登录）。
  Claude 网页版、桌面版和 Claude Code 用的是同一份额度，所以在哪里聊天都会算进去。
- **Gemini App**（网页版 / 桌面版）：Mac 上右键小组件或菜单栏 → **网页登录接入（免找 Key）** → **登录 Gemini App…**，用你平时用 Gemini 的 Google 账号登录一次，之后大约每 10 分钟自动刷新。它的额度和 Antigravity 是分开算的。
- **AG Gemini / AG Claude/GPT**：需要安装并登录 **Antigravity 应用**，而且**用的时候 Antigravity 要开着**（数据是从它那里读的）。
- **Codex（ChatGPT）**：需要用 **ChatGPT 账号**登录过 Codex，免费账号也可以。推荐用命令行版：装好后在终端里运行 `codex login`，按提示登录。
- **网页一键登录接入（免找 Key）**：右键小组件或菜单栏 → **网页登录接入（免找 Key）**，支持 **Muse**、**Cursor**、**Windsurf**、**Trae（支持国际版 `.ai` / 国内版 `.cn` 切换）**、**GrokBot**、**WorkBuddy（腾讯 CodeBuddy）**，登录一次后自动后台同步。
- **国产与海外 API / Coding Plan**：右键小组件或菜单栏 → **管理更多模型（国产 / 海外）…**，图形化界面直接贴 Key 即可，支持 **Kimi**（Code 会员 / 开放平台余额）、**MiniMax**（Coding Plan）、**智谱 GLM**、**DeepSeek**、**硅基流动（SiliconFlow）**、**GitHub Copilot**（也可自动读取本机 `gh` / VS Code 登录态）、**OpenRouter**。

> **实测过的**：Claude、AG Gemini、AG Claude/GPT、Codex、Muse、GrokBot，作者用真实账号测过。
>
> **实验性**：Gemini App、Cursor、Windsurf、Trae、WorkBuddy、Kimi、MiniMax、智谱 GLM、DeepSeek、硅基流动、GitHub Copilot、OpenRouter。这 12 家是按公开资料和网页接口接入的，只用编的数据测过，数字可能不准，也可能显示不出来。哪家不对，欢迎到 GitHub Issues 反馈。

---

## 多账号和省额度任务助手（Mac）

**同一家登录多个账号**

- 右键小组件或点菜单栏图标 → **管理更多模型（国产 / 海外）…**，最上面是「多账号管理」。选好平台，点 **「+ 添加账号」**，起个名字（比如「工作号」「小号」），再按提示登录或贴 Key。
- 每个号分开登录，登第二个号不会把第一个号挤下线。
- 桌面上同一家只占一个圆环，显示余量最多的那个号，右上角标 `×2`、`×3`。点开圆环能看到每个号各剩多少。
- 这些登录信息存在哪里，见 [隐私和原理](#隐私和原理)。

> 各平台对“一个人开多个号”的规定不一样，有的可能触发风控。开小号之前，请先看清楚该平台的用户条款。

**省额度任务助手**

用之前，电脑上要装好并登录至少一个命令行工具：**Claude Code**（`claude`）、**Antigravity 命令行版**（`agy`）或 **Codex**（`codex`）。助手是在后台替你调用它们，用的是你自己订阅里的额度，不另外收费。

- 点菜单栏小图标 → **「✨ 智能任务编排 · 省额派单」**（右键菜单里也有）。
- 用大白话写下要做的事。它先用最便宜的档位判断难度，再挑一个够用又最省的模型。比如改文案用 Claude Haiku，查复杂 Bug 用 Claude Opus。
- 默认整件事一次做完，不拆成很多步：拆得越细，每一步都要重新读一遍上下文，反而更费额度。确实很大的任务，可以勾选「允许拆多步」。
- 会用大白话告诉你为什么选这个档位；开始前你也可以自己改模型或账号。
- 默认**只读**，不会改你的文件；勾选之后，才允许它改你选定文件夹里的代码。
- 低档没做好，会自动换高一档重做；做完会显示这次大概省了多少额度。
- 如果添加了备用号，当前这个号额度用完时，会自动换到备用号继续（同样请先看清各平台对多账号的规定）。
- Gemini 能用哪些模型，取决于你的 Google 订阅：免费用户目前只能用 Gemini 4 Hydrogen，选到更高的档位会报错。

---

## 安装：Mac

需要 **macOS 14 或更高版本**。

**第 1 步：装苹果命令行工具**（只需要装一次）

打开“终端”应用（在“启动台 → 其他”里，或者按 ⌘ + 空格 搜索“终端”），粘贴下面这行，按回车，然后按弹窗提示安装：

```bash
xcode-select --install
```

如果提示 already installed，说明已经装过了，直接下一步。

**第 2 步：下载本项目**

点本页上方绿色的 **Code** 按钮 → **Download ZIP**。下载后双击解压，会得到一个 `agent-widget-main` 文件夹。

> GitHub 打不开或下载很慢：打开国内镜像 https://atomgit.com/Kai1116ek/agent-widget ，用同样的方法下载 ZIP。

**第 3 步：安装**

打开 `agent-widget-main` 文件夹，双击 **`安装.command`**。

如果提示“无法验证开发者”：点“完成”，打开 **系统设置 → 隐私与安全性**，往下滑找到它，点 **仍要打开**。

也可以在终端里粘贴这行，按回车（默认压缩包解压在“下载”文件夹里）：

```bash
cd ~/Downloads/agent-widget-main && bash install.sh
```

安装过程中如果弹出“security 想要访问钥匙串中的 Claude Code-credentials”，请点 **始终允许**（原因见「隐私和原理」）。用了 Codex 的话，可能还会弹一次 “Codex Auth”，同样点始终允许。

装好后，桌面右上角会出现小组件，屏幕右上角的菜单栏里也会多一个小图标。

---

## Mac 的菜单栏图标和灵动岛

Mac 版有三种显示方式，随时可以换，换了之后会记住，重启电脑也一样：

| 方式 | 样子 |
|---|---|
| **桌面小组件**（默认） | 桌面上一排圆环，和以前一样 |
| **灵动岛** | 屏幕顶部正中一条黑色小胶囊，鼠标停上去展开成一排圆环 |
| **只用菜单栏** | 桌面上什么都没有，只留菜单栏里的小图标 |

**菜单栏图标**

- 右上角菜单栏里会多一个小图标，后面跟着一个数字，比如 `✳ 72%`：这是**第一家 AI 的 5 小时额度还剩多少**（第一家是哪家，按小组件上从左往右的顺序）。
- **左键点一下**：弹出完整的圆环。下面有一排按钮，可以切换“桌面 / 灵动岛 / 只用菜单栏”，或者刷新、退出。
- **右键点一下**：弹出菜单，也能切换显示方式。

**灵动岛模式**

- **进入**：按住桌面小组件，拖到**屏幕顶部正中**（菜单栏下面一点）再松手，它会自己吸上去，变成一条黑色小胶囊。也可以在菜单栏图标里选“灵动岛模式”。
- **看详细**：鼠标在小胶囊上停一下（0.3 秒），会弹性地展开成一排圆环；不想等就点一下。只是路过不会展开。鼠标移开半秒左右自动收回。
- **退出**：展开后，按住它**往下拖**一段再松手，就变回桌面小组件，放在你松手的地方。也可以在菜单栏图标里选“显示桌面小组件”。
- 有刘海的 MacBook：小胶囊会包住刘海，左边是小圆环，右边是数字。没刘海的 Mac：小胶囊盖在菜单栏正中间。
- 看视频、用全屏应用时，小胶囊会自动藏起来，不会挡画面。
- 接了外接显示器：拖到哪块屏幕顶上，就吸在哪块屏幕上。

**菜单栏图标不见了？**

有刘海的 MacBook，菜单栏右边图标太多时，多出来的会被刘海挡住——这是 macOS 自己的限制，所有应用都一样。可以按住 ⌘ 把不常用的图标拖出菜单栏，或者少开几个常驻菜单栏的应用。

如果正好在“只用菜单栏”模式下图标又被挡住了：在“应用程序”文件夹（你的用户文件夹里那个）里**再双击一次 AgentWidget**，桌面小组件就会回来。

---

## 安装：Windows

需要 **Windows 10 或 11**。不用另外装任何软件，系统自带的东西就够了。

**第 1 步：下载本项目**

点本页上方绿色的 **Code** 按钮 → **Download ZIP**。下载后右键压缩包 → **全部解压缩**。

**第 2 步：安装**

打开解压出来的文件夹，进入 **`windows`** 文件夹，双击 **`安装.bat`**。

- 如果弹出蓝色的“Windows 已保护你的电脑”：点 **更多信息** → **仍要运行**。这是因为文件是从网上下载的，不是程序有问题。
- 会弹出一个黑色窗口，看到“安装完成”就好了，按任意键关掉。

装好后，桌面右上角会出现小组件。

> 安装时会在你的电脑上现场编译出小组件程序。个别杀毒软件可能会误报（因为程序没有付费签名，又会读取 AI 的登录文件）。代码全部公开在 `windows` 文件夹的 `.cs` 文件里，可以自己检查。

**`windows` 文件夹里的几个文件**

| 文件 | 干什么用 |
| --- | --- |
| `安装.bat` | 安装，也用来更新到新版本 |
| `卸载.bat` | 卸载 |
| `排查问题.bat` | 圆环一直显示“—”时用，会弹出一份日志 |
| `演示数据.bat` | 还没装任何 AI、只想先看看效果：填入一组假数据 |
| `清除演示数据.bat` | 删掉上面的假数据（真数据不受影响） |

---

## iPhone 小组件

iPhone 上的小组件有两种拿数据的方式，可以一起用：

| | 方式 A：电脑同步 | 方式 B：手机直连（不用电脑） |
| --- | --- | --- |
| Claude | ✅ | ✅ 打开 Scriptable 运行时刷新 |
| Gemini App、AG Gemini、AG Claude/GPT | ✅（要 Mac） | ❌ 只能靠电脑 |
| Codex | ✅ | ✅ 小组件在后台自己刷新 |

两种方式都开了的话，哪边的数据更新就显示哪边的。

### 第 1 步：装 Scriptable 和脚本

1. iPhone 上安装免费的 **Scriptable** 应用（App Store 里搜 Scriptable）。
2. 在 iPhone 浏览器里打开本项目的 [`ios/AgentUsage.js`](ios/AgentUsage.js)，点右上角的 **Raw**，全选、复制。
3. 打开 Scriptable，点 **+** 新建脚本，粘贴进去。
4. 点最上面的标题，把名字改成 **AgentUsage**。

### 第 2 步：选数据来源（A、B 选一个或都用）

**方式 A：电脑同步**

需要一台装好本小组件的 Mac 或 Windows 电脑，电脑和 iPhone 登录**同一个 Apple ID**，并且都打开了 **iCloud 云盘**。Windows 电脑要先装 **iCloud for Windows**（微软商店里免费下载），登录后勾选“iCloud 云盘”。

1. 电脑上的小组件运行几分钟后，iPhone 的“文件”应用 → iCloud 云盘里会出现一个 **AgentWidget** 文件夹，里面有 `agent-usage.json`。
2. 打开 Scriptable → 左上角的 **设置** → **File Bookmarks** → 添加一个书签 → 选择 iCloud 云盘里的 **AgentWidget** 文件夹 → 书签名字填 **`AgentWidget`**（大小写要一样）。

**方式 B：手机直连（不用电脑）**

1. 在 Scriptable 里点 **AgentUsage** 运行，会弹出一个菜单，选 **开启 Codex 手机直连（登录 ChatGPT）**。
2. 会打开 ChatGPT 的网页，**用邮箱登录**（Google、Apple 登录在这个网页里多半用不了）。登录好以后点左上角关掉网页。
3. 弹出“Codex 手机直连已开启”就成功了。
4. Claude 也一样：菜单里选 **开启 Claude 手机直连（登录 Claude）**，用邮箱登录 claude.ai。需要 Pro 或 Max 订阅。

几点说明：

- **Codex** 开启后，小组件会在后台自己刷新。ChatGPT 的登录大约 **10 天**过期（作者用免费账号实测），过期后小组件底部会出现一行红字提示，打开 Scriptable 运行一次 AgentUsage、选“刷新并预览”就续上了。
- **Claude** 只在你打开 Scriptable 运行 AgentUsage 时刷新，小组件显示最近一次的结果（Claude 网页的登录凭证读不到，没法在后台刷新）。
- 不想用了：运行 AgentUsage，菜单里选 **关闭手机直连**。

### 第 3 步：放到主屏幕或锁屏

- **主屏幕**：长按主屏幕空白处 → 左上角“编辑” → 添加小组件 → 找到 **Scriptable** → 选**中号** → 添加。然后长按这个小组件 → **编辑小组件** → Script 选 **AgentUsage**。
- **锁屏**：长按锁屏 → 自定 → 锁定屏幕 → 添加小组件 → Scriptable，同样选 AgentUsage。
  长方形显示 4 个额度，圆形显示 1 个，日期那一行显示一句欢迎语。

### 改欢迎语

中号小组件底部那一行、锁屏日期那一行的文字都可以改成你喜欢的话。

1. 在 Scriptable 里，点 AgentUsage 卡片右上角的 **···**，进入编辑（直接点卡片是运行，不是编辑）。
2. 在最上面找到 **欢迎语** 那一段，长这样：
   ```js
   const GREETINGS = {
     claude: { medium: "今天上班辛苦了，要不要泡一下脚？", lock: "✳ 上班辛苦了，泡个脚？" },
     gemini: { medium: "恭迎神临", lock: "✦ 恭迎神临" },
     codex:  { medium: "代码交给我", lock: "◈ 代码交给我" },
   }
   ```
   - `medium` 是中号小组件底部那句，`lock` 是锁屏日期那一行（锁屏地方小，尽量短；几句每小时轮换一次）。
   - **只改引号里面的字**。引号要用英文的 `"`，每行末尾的逗号不要删。
   - 不想要哪句，把引号里清空就行，比如 `medium: ""`。
3. 改完点左上角 **✕** 退出，会自动保存。运行一次看看效果。

> 以后用新版本的脚本覆盖时，改过的欢迎语会被换回默认的，记得先把自己的句子存一份。

### 要知道的几件事

- 小组件多久刷新一次是 iPhone 系统决定的，一般十几分钟到半小时一次。**打开 Scriptable 运行一次 AgentUsage，会马上刷新**。
- 用电脑同步时，**电脑关机或睡眠，手机上的数字就不会变**。
- 一直显示“还没有数据”：用电脑同步的，检查 iCloud 云盘里 AgentWidget 文件夹在不在、书签名字对不对；用手机直连的，运行 AgentUsage 重新开启一次。

---

## Android 小组件

Android 提供了独立原生 APK（仅约 48KB，无广告、无后台常驻服务），支持全部平台的圆环、展开/紧凑双排版、多账号 `×N` 角标与点击看详情，既可直连登录 Codex / Claude，也可拉取电脑同步的 JSON。

- **自行编译**：在 Mac 上执行 `cd android && bash build.sh` 会直接生成 `android/build/AgentWidget.apk`（只需 Android SDK 命令行工具与 JDK 17，无需 Android Studio / Gradle）。
- **安装到手机**：手机开启开发者选项里的「USB 调试」连上电脑后运行 `adb install -r android/build/AgentWidget.apk`，安装后在桌面长按添加「Agent 额度」小组件即可。

---

## 只显示其中几家 / 调整顺序

默认是自动的：哪家有数据就显示哪家，再加上电量。想自己决定显示哪几家、按什么顺序：

**Mac**：打开“终端”，粘贴这行回车（按你想要的顺序写，`mac` 是电量，不想要就去掉）：

```bash
echo '{"show": ["mac", "claude", "codex"]}' > ~/.agent-widget/config.json
```

**Windows**：在开始菜单搜索 **PowerShell** 打开，粘贴这行回车（`pc` 是电量）：

```powershell
'{"show": ["pc", "claude", "codex"]}' | Set-Content "$env:USERPROFILE\.agent-widget\config.json"
```

几秒后生效。想恢复自动，把 `.agent-widget` 文件夹里的 `config.json` 删掉就行。

**iPhone**：长按小组件 → **编辑小组件** → **Parameter** 一栏填名字，用空格隔开，比如 `iphone claude codex`，或者只填 `codex`。清空就恢复自动。

能填的名字：`claude`、`geminiapp`（Gemini App）、`gemini`（AG Gemini）、`ag3p`（AG Claude/GPT，也可写 `3p`）、`codex`、`muse`、`cursor`、`windsurf`、`trae`、`grokbot`、`kimi`、`minimax`、`glm`、`deepseek`、`siliconflow`、`workbuddy`、`copilot`、`openrouter`，以及电量（Mac 填 `mac`，Windows 填 `pc`，iPhone 填 `iphone`，Android 填 `phone`）。

---

## 常见问题

**圆环一直显示“—”**

- **Claude**：确认是官方 Pro / Max 订阅，并且在终端里运行过 `claude` 登录。
- **Gemini App**：右键小组件 → **网页登录接入** → **登录 Gemini App…**，重新登录一次。如果你自己设置过显示哪些平台，记得把 `geminiapp` 加进去。
- **AG Gemini / AG Claude/GPT**：确认 Antigravity 应用开着，并且已经登录。
- **Codex**：确认用 ChatGPT 账号登录过 Codex（不是用 API key 登录）。
- 右键小组件 →“立即刷新”，等几秒再看。

还不行的话，导出一份日志发到 GitHub Issues（日志里只有“成功/失败”和原因，**没有登录令牌**）：

- **Mac**：在终端运行
  ```bash
  AGENT_WIDGET_DEBUG=1 python3 ~/.agent-widget/fetcher.py --force
  ```
- **Windows**：双击 `windows` 文件夹里的 `排查问题.bat`，会自动弹出日志。

平时出错也会自动记下来，在 `.agent-widget` 文件夹里的 `errors.log`。同一个问题只留最近一次，比如 `codex http 401` 就是 Codex 的登录过期了，打开一次 Codex 就行。里面只有时间、哪一家和错误类型，没有登录令牌、账号和网址，也可以一起发过来。

**Claude 圆环很久不动了**

Claude Code 的登录会隔一段时间过期。在终端里打开一次 `claude`，登录会自动续上，发一句话圆环就恢复。Codex 同理，打开一次 Codex 就行。

**多久更新一次？**

用 Claude Code 的时候，Claude 圆环在每轮回复后更新。其他时候，在你点开灵动岛或菜单栏时查一次（Windows 是点圆环时），平时大约每 15 分钟自动查一次，一小时最多 20 次，因为再多会被限制。如果还是被 Claude 拒绝，会等 10 分钟到 1 小时再试。Codex 最多每 2 分钟查一次，Antigravity 大约每分钟一次，Gemini App 大约每 10 分钟一次。电脑睡眠时不查。

**小组件挡住了别的东西**

按住小组件拖到别的位置，位置会被记住。Mac 也可以换成灵动岛或只用菜单栏，见 [Mac 的菜单栏图标和灵动岛](#mac-的菜单栏图标和灵动岛)。

**换了新版本怎么更新？**

重新下载 ZIP，再装一次就行（Mac 双击 `安装.command`，Windows 双击 `安装.bat`），会自动覆盖旧版本。

---

## 隐私和原理

这个工具**不收集任何数据，也没有服务器**。所有登录信息和 Key 都只存在你自己的设备上，只用来向各平台的官方地址查额度，不会发到其他地方，也不会出现在日志里。

**电脑上会读取或保存哪些登录信息（以 Mac 为准）**

| 平台 | 登录信息从哪里来 | 存在哪里 | 查询地址 |
| --- | --- | --- | --- |
| Claude | Claude Code 的登录：钥匙串里的 “Claude Code-credentials”（Windows：`%USERPROFILE%\.claude\.credentials.json`） | 不另存，读完就丢 | Anthropic 官方 `api.anthropic.com` |
| Codex | Codex 的登录：`~/.codex/auth.json` 或钥匙串里的 “Codex Auth”（Windows：同名文件或凭据管理器） | 不另存 | OpenAI 官方 `chatgpt.com` |
| AG Gemini / AG Claude/GPT | Antigravity 开在本机的服务 | 不另存 | 只连 `127.0.0.1`（你自己的电脑） |
| Gemini App | 你在小组件自带的网页窗口里登录 Google | 网页登录状态存在本机，小组件自己的浏览器存储里 | `gemini.google.com`（它的用量页面） |
| Muse、Cursor | 你在小组件自带的网页窗口里登录 | 登录令牌存在钥匙串里（名字以 `AgentWidget-` 开头） | 各家官方网站 |
| Windsurf、Trae、WorkBuddy、GrokBot（网页登录） | 你在小组件自带的网页窗口里登录 | 网页登录状态存在本机，每个账号一个独立的浏览器存储 | 各家官方网站 |
| GitHub Copilot | 你贴的 Token；没贴的话，自动读取本机 GitHub 命令行 `gh` 或 Copilot 插件的登录 | 你贴的存在 `providers_auth.json`；自动读到的不另存 | GitHub 官方 `api.github.com` |
| Kimi | 你贴的 Key；没贴的话，读取 kimi 命令行的配置文件（`~/.kimi/`） | 同上 | Kimi / Moonshot 官方 |
| MiniMax、智谱 GLM、DeepSeek、硅基流动、OpenRouter、GrokBot（Key） | 你贴的 Key | `providers_auth.json` | 各家官方 API |

- 你贴的 Key 存在 `~/.agent-widget/providers_auth.json`，多账号清单存在 `~/.agent-widget/accounts.json`。这两个文件只有你自己的系统用户能读（权限 `0600`），**不会同步到 iCloud**。
- 查到的额度存在 `.agent-widget` 文件夹里（Mac 在 `~/.agent-widget`，Windows 在 `%USERPROFILE%\.agent-widget`），并同步一份到 iCloud 云盘的 `AgentWidget` 文件夹给手机用。同步过去的**只有额度和用量统计**，没有登录信息和项目名，附加账号的备注名也会换成“账号 2”“账号 3”。
- **iPhone 手机直连**：
  - 登录是在 Scriptable 自带的网页里，直接打开 ChatGPT、Claude 的官方网站，账号密码由你自己输入，脚本拿不到。
  - **Codex**：为了让小组件在后台刷新，会把 ChatGPT 网页的访问令牌存进**这台 iPhone 的钥匙串**（只在本机，不同步、不发给其他地方），只用来向 `chatgpt.com` 查额度。菜单里选“关闭手机直连”会删除它。
  - **Claude**：不保存任何登录凭证，只在已经登录的网页里查一次额度。
  - 手机查到的额度存在 Scriptable 的 iCloud 文件夹里（`agent-usage-phone.json`）。
- Mac 版安装时还会把 Claude Code 和 Antigravity 命令行版（`agy`）的状态栏接到本工具上，作为备用数据来源。如果你原来设置过状态栏，原来的显示会保留；卸载时只把状态栏改回原来的，其他设置不动。
- 装了 Claude Code 的话，Mac 和 Windows 版安装时还会给它加一个小插件（在 `.claude` 文件夹的 `skills/agent-widget-quota`）。Claude 每回复完一轮，插件就把 Claude Code 已经知道的额度和重置时间交给小组件，终端和 Claude 应用的 Code 页都能用，需要 Claude Code 2.1.287 或更新的版本。它不联网，不读你的对话，也不读登录信息；卸载时一起删掉。

⚠️ Claude、Codex、Antigravity、Gemini App 和网页登录的几家，查额度用的都是**非公开接口**（没有官方文档），官方一改就可能失效；按 API Key 查余额的几家，大多是官方公开的接口。失效时小组件不会崩，只是对应的圆环显示“—”，等本项目更新即可。

---

## 卸载

- **Mac**：双击 `卸载.command`，或在终端运行 `cd ~/Downloads/agent-widget-main && bash uninstall.sh`
- **Windows**：双击 `windows` 文件夹里的 `卸载.bat`
- **iPhone**：开过手机直连的，先运行 AgentUsage 选“关闭手机直连”（会删掉手机上存的登录令牌），再删掉主屏幕上的小组件和 Scriptable 里的 AgentUsage 脚本

电脑上卸载会删掉小组件、开机启动、Claude Code 里的插件和 `.agent-widget` 数据文件夹。Mac 上还会删掉在小组件里登录过的账号（钥匙串里 `AgentWidget-` 开头的令牌、网页登录状态、附加的 Claude 账号），重装后要重新登录；Claude Code、Codex、Antigravity 自己的登录不动。iCloud 云盘里的 `AgentWidget` 文件夹不会动，不需要的话可以自己删掉。

---

## 项目里都有什么

| 位置 | 内容 |
| --- | --- |
| `Sources/main.swift` | Mac 小组件的启动入口，管桌面、灵动岛和菜单栏三种显示方式 |
| `Sources/WidgetModel.swift` | 读各家额度数据，决定画哪些圆环 |
| `Sources/WidgetViews.swift`、`ProviderDetailView.swift`、`IslandView.swift` | 界面：桌面圆环和菜单栏弹窗、点图标看的详情、灵动岛 |
| `Sources/WidgetTypes.swift` | 数据类型、颜色、文字格式、记住的位置 |
| `Sources/OpenWindows.swift` | 打开登录、设置和任务助手窗口 |
| `Sources/IslandHover.swift` | 判断鼠标算不算碰到灵动岛、停得够不够久 |
| `Sources/ErrorLog.swift` | 保存文件、启动程序失败时往 `errors.log` 记一行 |
| `Sources/IslandScreenPlan.swift` | 没有屏幕时灵动岛先等着，屏幕回来再显示 |
| `Sources/MenuBarTip.swift` | 拼菜单栏图标的提示文字 |
| `Sources/QuotaWindow.swift` | 算额度窗口还剩多少，太久没查到就算不知道 |
| `Sources/RingPick.swift` | 挑出要画的圆环，和菜单栏、灵动岛收起时显示的那一个 |
| `Sources/MuseLogin.swift` | Mac 前台助手的启动入口和公共函数，下面几个文件和它一起编译 |
| `Sources/KeychainStore.swift` | 把 Muse、Cursor 的登录令牌存进钥匙串 |
| `Sources/ProvidersSettingsModel.swift`、`ProvidersSettingsView.swift` | "管理更多模型"窗口：数据和保存、界面 |
| `Sources/SettingsStatus.swift` | 设置窗口里每家的状态文字；删账号前检查能不能删 |
| `Sources/WebLoginConfig.swift` | 7 家网页登录窗口不同的地方，都在这张表里 |
| `Sources/WebLoginWindow.swift` | 7 家共用的登录窗口 |
| `Sources/GeminiAppLoginHook.swift`、`CursorLoginHook.swift`、`MuseLoginHook.swift` | 这三家登录时的特殊流程 |
| `Sources/WebQuotaScripts.swift` | 在登录网页里读额度文字的脚本 |
| `Sources/WebQuotaParsers.swift` | 把网页读到的数字算成额度 |
| `Sources/AppLang.swift` | 中英文切换，小组件和前台助手共用 |
| `Sources/Orchestrator.swift` | Mac 省额度任务助手的界面（Claude / AGY / Codex） |
| `scripts/fetcher.py` | Mac 查额度：先查谁、多久查一次、出错怎么办 |
| `scripts/fetch_local.py`、`fetch_keys.py`、`fetch_web.py`、`fetch_accounts.py` | 各家怎么查：读电脑上的登录、填 API Key、登录网页、附加账号 |
| `scripts/fetch_common.py` | 几家共用的小函数 |
| `scripts/configure.py` | 安装时接上 Claude Code 和 Antigravity 的状态栏，卸载时改回原来的 |
| `scripts/forget_logins.py` | 卸载时删掉小组件自己存的登录 |
| `scripts/claude_schedule.py` | 决定什么时候该查 Claude 的接口 |
| `scripts/analyzer.py` | 汇总各家额度和本地消耗，生成 `insights.json` |
| `scripts/analyzer_metrics.py` | 算还剩多少、近期消耗速度 |
| `scripts/analyzer_logs.py` | 统计本机会话记录里的消耗 |
| `scripts/analyzer_tips.py` | 省额度建议 |
| `scripts/analyzer_accounts.py` | 多账号汇总，选出余量最多的账号 |
| `scripts/orchestrator.py` | 任务助手的后台：判断难度、选档位、失败升档、额度用完换备用号 |
| `scripts/collector.py` | 保存状态栏和 Claude Code 插件送来的额度 |
| `claude-mod/` | Claude Code 插件，每轮回复后把额度交给小组件 |
| `windows/ClaudeSchedule.cs` | Windows 版：决定什么时候该查 Claude 的接口 |
| `windows/QuotaWindow.cs` | Windows 版：算额度窗口还剩多少，太久没查到就算不知道 |
| `windows/ClaudeQuota.cs` | Windows 版：保存 Claude 额度，接收插件送来的数字 |
| `windows/LocalHttp2.cs` | Windows 版：连 Antigravity 的本地服务读额度 |
| `windows/ErrorLog.cs` | Windows 版：出错时往 `errors.log` 记一行 |
| `windows/AgentWidget.cs` | Windows 版（C# 5）的启动入口，和下面几个文件一起编译 |
| `windows/WidgetForm.cs`、`Renderer.cs` | Windows 版：桌面窗口、画图 |
| `windows/Fetcher.cs`、`QuotaModel.cs` | Windows 版：查各家额度、决定画哪些圆环 |
| `windows/Store.cs`、`Json.cs` | Windows 版：数据文件和共用工具、读写 JSON |
| `ios/AgentUsage.js` | iPhone 小组件（Scriptable 脚本，支持全部平台与多账号显示） |
| `android/` | Android 原生小组件项目（`bash android/build.sh` 直出 APK） |

## 感谢

- [@LinShanify](https://github.com/LinShanify)：给这个项目提了第一个 PR（[#1](https://github.com/eros69991-beep/agent-widget/pull/1)）。有的 Claude 账号查不到 5 小时额度，圆环、菜单栏和灵动岛会一直显示“—”，是他发现并修好的

## 许可

MIT，随便用，保留署名即可。作者：Kai
