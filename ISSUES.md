# 问题清单

现象、原因、状态。`#` 开头的是 GitHub 上的编号，`L` 开头的是只记在这里的。
原因没查明就写"未查明"，不写猜测。数字统计自 `c59923a`。

## GitHub 上的

### #2 Windows 读不到 Antigravity 额度
- 现象：一直停在旧数据，右键刷新没用。日志里找到 2 个 hub 文件，http 和 https 都"不行"，进程 0 个
- 原因：Windows 自带的 curl 不支持 HTTP/2，而 Antigravity 的明文端口只收 HTTP/2，所以一定连不上。CI 上用假服务实测过（curl 8.21.0），真的 Antigravity 见 #3
- 状态：已改，#3 的报告者在真机上试过能用，这位还没回复。不再用 curl，换成自己写的 `windows/LocalHttp2.cs`；`tests/windows/local_http2.ps1` 有测

### #3 Windows 读不到 Antigravity 额度（2.42）
- 现象：Codex 正常，Antigravity 显示"—"。日志里找到 3 个 hub 文件，http 和 https 都"不行"，进程 0 个
- 原因：同 #2。日志里"进程 0 个"的原因未查明
- 状态：已修。报告者在真的 Windows 和 Antigravity 2.42 上装过新版，能正常显示

### PR #1 同心圆，以及 Claude 没有 5 小时数据时的修复
- 现象：有的账号 Claude 不返回 5 小时额度，圆环、菜单栏和灵动岛一直显示"—"
- 原因：程序固定显示第一个圆环，没数据也照画
- 状态：两个修复（`1fc2b2d`、`ceb0ff6`）已收进 Mac 版，保留 LinShanify 的署名。没有的额度不画，菜单栏和灵动岛显示第一个有额度的；太久没更新的照样显示"—"（L16），不会被藏掉或换成别的数字。规则在 `Sources/RingPick.swift`，`tests/test_ring_pick.py` 有测。另外三个端还没改，和 L1 一起做。同心圆不收，已有"紧凑嵌套双环"样式

## 额度不准或读不到

### L1 Claude 的 5 小时额度没有了，圆环还显示旧数字
- 现象：以前有过 5 小时数据的账号，圆环不会消失；过了重置时间显示 100%
- 原因：Claude 返回 null 时，`scripts/fetch_local.py` 留着上一次的值。`windows/ClaudeQuota.cs` 写法相同。只收 `ceb0ff6` 修不好
- 状态：待修，和 PR #1 的修复分开提交

### L2 一家返回异常，后面几家都不查了
- 现象：用假数据让 Codex 返回看不懂的格式，后面 14 家和附加账号都不查，多账号汇总和手机同步也停了。查询时间没保存，下一分钟又从头来，再断在同一处，也看不到报错。试过 24 种坏格式，Claude 和 Codex 会这样
- 原因：`scripts/fetcher.py` 的 `main()` 没有把每一家分开保护
- 状态：已修。每家、每个附加账号单独保护，查完一家存一次时间；没料到的错误记进 `~/.agent-widget/errors.log`，只记时间、哪一家、错误类型和第几行，不记内容。`tests/test_fetcher_main.py` 有测。Windows 本来就是分开保护的

### L15 卸载会弄坏状态栏，还会丢掉用户后来改的设置
- 现象：装过两次以上，或者本来没有设置文件，卸载后 `~/.claude/settings.json` 里还留着本工具的状态栏命令，但脚本已经删了。装完之后用户改过的模型、权限等设置，卸载后全部退回安装前。Antigravity 命令行版同样（2026-12-26 用假文件夹复现）
- 原因：`scripts/configure.py` 每次安装都重新备份，第二次就把用户原来的设置盖成了我们改过的；`uninstall.sh` 用整份旧文件盖回去
- 状态：已修。已经接过就不再备份；卸载只改回状态栏这一项，用户自己换过就不动；以前装过几次、备份已经坏了的也能还原。`tests/test_configure.py` 有测，包括在假文件夹里真的跑一遍 `uninstall.sh`。真的 Claude Code 和 Antigravity 命令行版上还没试过卸载

### L16 查不到额度时显示假的 100%
- 现象：Claude 一直查不到，过了重置时间，圆环和菜单栏显示 100%，看着像额度是满的
- 原因：`Sources/main.swift` 的 `claudeRing` 认为过了重置时间就是满的，不管数据有多旧。Mac 上有 5 处，Windows、iPhone、Android 和 `scripts/analyzer.py` 写法相同
- 状态：已修，四个端和 `scripts/analyzer_metrics.py`（算多账号的圆环，也决定推荐切到哪一家）都改了。规则统一：过了重置时间 30 分钟还没有新数字，就显示"—"和多久前更新的。测试都读 `tests/quota_window_cases.tsv`。数字没变时，也至少每 15 分钟同步一次更新时间，不然手机会误以为数据很旧。iPhone 和 Android 还没在真机上看过。任务助手的 `scripts/orchestrator.py` 也是旧写法，等它的去留定了再说（L14）

### L17 Claude 额度经常查不到
- 现象：接口一直返回 429，数字停在几天前
- 原因：接口每小时大约只让查 28 到 30 次，我们每 2 分钟查一次，刚好顶满；点"立即刷新"还会跳过等待。别家报错时（L2），查询时间没存下来，会变成每分钟查一次
- 状态：进行中。Mac 已加 Claude Code 插件（`claude-mod/`），用 Claude Code 时不靠接口也能更新，`tests/test_claude_mod.py` 有测。接口改成点开时才查，平时 15 分钟一次，一小时最多 20 次，规则在 `scripts/claude_schedule.py`，`tests/test_claude_schedule.py` 有测。Windows 用同样的规则和插件，`tests/windows/claude.ps1`、`claude_mod.ps1` 有测，但真机上开着 Claude Code 还没试过。还差：在 Mac 上再看一天还会不会 429

### L20 有几处过了重置时间，还显示重置前的数字
- 现象：Antigravity 没开着、查不到新数字时，过了重置时间，圆环还是重置前的百分比，看不出是旧的。只返回一个总剩余的几家（WorkBuddy、GrokBot，Cursor、Windsurf、Trae 的部分情况）和多账号里"剩得最多的那个"也一样
- 原因：这些数字没走 L16 的规则，四个端写法相同（看代码得出，还没复现）
- 状态：已修，四个端和 `scripts/analyzer*.py` 都改了。重置后超过 30 分钟一直没查到，就显示"—"和多久前更新的；重置后查到过，就照原样显示。积分和次数一起变，钱不变。测试都读 `tests/quota_left_cases.tsv`。没在真机上看过
- 还剩：多账号里，第二个圆环没有自己的重置时间，带文字的（钱、不限、积分、次数）分不出会不会重置，这两种照旧显示。电脑开着时每分钟会重新算，只有电脑关着、手机看旧数据时才会碰到

### L21 有些网页写法会读错或读不到额度
- 现象：用编的网页文字试出来的：GrokBot 写 "Weekly usage limit: 42% remaining"，会当成已用 42%；Trae 写"剩余 120 / 600 快速请求"，会当成已用 120 次；Trae 用人民币、Windsurf 用中文时，读不到数字
- 原因：`Sources/WebQuotaScripts.swift` 靠网页文字认数字，规则没有覆盖这些写法。真网页会不会这样写，未查明
- 状态：待修。要先拿到真网页的文字再改，只有 GrokBot 有真账号可试

### L22 设置窗口里的几处小问题
- 现象：各家状态直接显示旧的百分比，过了重置时间也不变（和 L20 一样）；附加账号的下拉框里没有 Gemini App；删掉附加账号后，它的网页登录数据和命令行账号的文件夹还留在电脑上
- 原因：`Sources/ProvidersSettingsModel.swift` 里没有用 L16 的规则，删除时也没清这两样（看代码得出，还没复现）
- 状态：前后两样已修。过期的显示"已登录，等待更新"，算法在 `Sources/SettingsStatus.swift`，`tests/test_settings_status.py` 有测。删账号时，网页登录数据一起删；命令行账号的文件夹放进废纸篓，只认 `~/.agent-widget/accounts/` 里这个账号自己的文件夹，别的一律不动。真的删一次账号还没试过
- 还剩：下拉框加 Gemini App 要先让查询那边支持它的附加账号，算新功能。Claude 附加账号在钥匙串里的令牌，后来在 L29 里一起删了

### L23 菜单栏图标的提示有时读不通
- 现象：鼠标停在菜单栏图标上，数字过期时提示会变成"2小时前更新重置"，刚到重置时间时变成"已重置重置"，英文一样
- 原因：`Sources/main.swift` 的 `updateStatus()` 不管后面是什么，都接上"重置"两个字（看代码得出，还没复现）
- 状态：已修。提示的文字在 `Sources/MenuBarTip.swift` 里拼，`tests/test_menu_bar_tip.py` 有测

## 灵动岛

### L3 鼠标路过就展开
- 现象：鼠标只是经过，灵动岛也会展开。每次展开还会查一次 Claude，白白用掉每小时的次数（L17）
- 原因：碰到就展开，没有停留时间
- 状态：已修。停够 0.3 秒才展开，中途离开就重新算；点一下可以立刻展开。判断在 `Sources/IslandHover.swift`，`tests/test_island_hover.py` 有测

### L4 收起后又弹开
- 现象：刚收起，马上又展开
- 原因：收起时窗口还保持展开的大小约 0.45 秒，鼠标碰到那片看不见的区域就又展开了（2026-12-26 复现）
- 状态：已修。收起后只认小岛那一块，判断在 `Sources/IslandHover.swift`，`tests/test_island_hover.py` 有测

### L24 没有屏幕时启动可能会闪退
- 现象：上次用的是灵动岛，合着盖子又刚拔掉外接屏时启动，可能会闪退
- 原因：`Sources/main.swift` 启动时认定一定有主屏幕，没有判断（看代码得出，还没复现）
- 状态：已修。没有屏幕就先等着，屏幕回来再显示灵动岛，不改用户选的显示方式。判断在 `Sources/IslandScreenPlan.swift`，`tests/test_island_screen_plan.py` 有测。真的不接屏幕启动还没试过

## Windows 和 Android

### L5 Windows 读 Antigravity 失败时，日志没有原因
- 现象：日志只写"不行"，#2、#3 因此很难查
- 原因：`RunProcess` 扔掉了 curl 的报错，`PostLocal` 失败时只返回空
- 状态：已修。日志写出原因，令牌换成 `***`；`tests/windows/debug_log.ps1` 有测

### L6 Windows 只查 3 家
- 现象：只会查 Claude、Antigravity、Codex；中文 README 写的是"支持全部平台与多账号显示"
- 原因：其他家只做了显示，没做查询
- 状态：README 已经写明只能查 3 家；功能对齐放在第一个正式版本之后

### L7 Android 可能有问题
- 现象：待补（哪一步、手机型号、系统版本）
- 原因：未查明
- 状态：待复现

### L18 iPhone 没登录时，提示是一句看不懂的英文
- 现象：在 Scriptable 里开启手机直连，但网页没登录时，本该提示"没有登录 Claude"或"没有登录 ChatGPT"，实际弹出 `ReferenceError: i18n is not defined`。没有额度、接口出错的提示也一样
- 原因：`ios/AgentUsage.js` 的 `CLAUDE_JS`、`CODEX_JS` 在网页里运行，用不了脚本里的 `i18n`。取出这两段用假数据跑出来的，还没在真机上看。登录正常时不受影响
- 状态：已修。这两段代码自带一个 `i18n`，`tests/test_ios_web_query.py` 有测。没在真机上看过

### L19 保存 Muse 和 Cursor 的令牌时，会短暂露在命令里
- 现象：登录成功存进钥匙串的那一瞬间，同一台电脑上的其他程序能从进程列表里看到令牌。不会联网发出去
- 原因：`Sources/MuseLogin.swift` 的 `saveKeychainToken`、`saveCursorCookie` 把令牌当作 `security` 命令的参数（看代码得出）
- 状态：已修。改成从输入通道递给 `security -i`，见 `Sources/KeychainStore.swift`，`tests/test_keychain_store.py` 有测。没用系统的钥匙串接口直接存，因为 `scripts/fetcher.py` 是用 `security` 读的，换个程序存可能会弹窗要密码（没实测）
- 还剩：令牌超过大约 4000 字节或者带换行时，`security -i` 收不下，还用老办法，保证登录能用。遇到时 `~/.agent-widget/muse_login_debug.log` 会记一行长度

## 代码质量

### L8 没有自动测试，也没有 CI
- 现象：改坏了只能靠手动发现
- 原因：一直没做
- 状态：已有。`scripts/fetcher.py` 的 16 个 `parse_*` 已有测试（Claude 的解析已从 `fetch_claude` 搬成 `parse_claude`）；`scripts/analyzer*.py` 用一份完整的假数据比对前后结果；7 家网页登录的读网页脚本和算额度也有测（`tests/test_web_quota_scripts.py`、`test_web_quota_parsers.py`）；CI 会编译和测试 Mac、Windows、Android，iPhone 检查语法和取数据的部分。界面长什么样没有自动测试，要手动看

### L9 出错时不吭声
- 现象：出了错，日志里看不到
- 原因：Swift 有 102 处 `try?`，Python 有 32 处空 except，Windows 有 21 处空 catch，iPhone 脚本有 9 处，Android 有 6 处。其中有些可以忽略，要逐个看
- 状态：已修。Mac 和 Windows 出错都往 `.agent-widget/errors.log` 记一行：时间、哪一家、错误类型，不带令牌、账号和网址。同一个问题只留最近一次，最多 200 行。没登录、没开 Antigravity 这类正常情况不记。写日志的代码有三份：`scripts/common.py` 的 `log_problem`、`Sources/ErrorLog.swift`、`windows/ErrorLog.cs`，格式一样；`tests/test_error_log.py`、`tests/test_error_log_swift.py`、`tests/windows/error_log.ps1` 有测
- 逐个看过、不用记的：文件本来就可能不存在；写日志本身失败；系统小功能不支持（锁屏背景、读电量）；统计近 7 天用量时，个别读不懂的行会跳过。iPhone 和 Android 没改：手机上没有地方看日志，查询失败会直接显示在界面上
- 还剩：任务助手的两个文件没看（L14）；Claude、Codex 的登录文件坏了，会当成没登录，不记

### L10 文件太大
- 现象：3 个代码文件超过 800 行，任务助手的两个先不动，iPhone 的一个例外
- 原因：功能一直往同一个文件里加
- 状态：能拆的都拆了，剩下的见表。`scripts/analyzer.py` 原来 1066 行，已拆成 5 个文件。`scripts/fetcher.py` 原来 1878 行，查询部分按类别搬到了 `scripts/fetch_*.py`，自己只剩先查谁、多久查一次。`Sources/main.swift` 原来 2480 行，已拆成 7 个文件，`reload()` 里的 18 家收成了一张表，`tests/test_widget_reload.py` 有一份完整的基准。`windows/AgentWidget.cs` 原来 2276 行，已拆成 7 个文件。`Sources/MuseLogin.swift` 原来 3224 行，读网页和算额度的部分已搬到 `Sources/WebQuotaScripts.swift`、`WebQuotaParsers.swift` 并补了测试；7 个登录窗口也合成了一套，各家不同的地方在 `Sources/WebLoginConfig.swift` 的表里，Gemini App、Cursor、Muse 的特殊流程在各自的 `*LoginHook.swift`，`tests/test_web_login_config.py` 有测；设置窗口搬到了 `Sources/ProvidersSettingsModel.swift` 和 `ProvidersSettingsView.swift`，这个文件只剩不到 200 行

| 文件 | 行数 | |
| --- | --- | --- |
| `Sources/Orchestrator.swift` | 1436 | 任务助手，先不动 |
| `scripts/orchestrator.py` | 1017 | 任务助手，先不动 |
| `ios/AgentUsage.js` | 1046 | 例外，不拆 |

## 说明和版本

### L11 有 12 家没用真账号测过
- 现象：Gemini App、Cursor、Windsurf、Trae、WorkBuddy、Kimi、MiniMax、智谱 GLM、DeepSeek、硅基流动、Copilot、OpenRouter 不确定准不准
- 原因：没有这些账号的实测记录。网页的实际文字也没有记录
- 状态：都已用编的数据测过，还不能证明和真网页一致。README 已标"实验性"

### L12 中文 README 前后不一致
- 现象：正文写 17 家，目录写 16 家
- 原因：加新的一家时漏改了目录
- 状态：已改

### L13 没有正式版本
- 现象：程序里写着 1.0，但仓库没有 tag 和 Release，报问题时只能说提交号
- 原因：没有发布流程
- 状态：重构之后打第一个版本号

### L14 旧版命令行工具可能装不上 Mac 版
- 现象：README 写 macOS 14 就能装，但用旧版苹果命令行工具可能编译不过（看代码得出，还没验证）
- 原因：`Sources/Orchestrator.swift` 用了 macOS 26 才有的 `glassEffect`，旧工具不认识，代码里没有给它留退路
- 状态：待验证。任务助手先不动，怎么改等维护者定

### L25 装新版时，新的打不开就没有旧的可用
- 现象：还没遇到过，看代码发现的
- 原因：`install.sh` 编译成功后直接删掉旧 App 再放新的，不确认新的能不能打开；最后不管小组件有没有起来，都显示"安装完成"。`windows/install.ps1` 是先关掉旧的，再直接编译到正式位置，编译失败会怎样还没试过
- 状态：待修，第一个正式版之前做。旧的先挪到一边，新的能打开再删，打不开就放回去；装完核对一遍，没成就说清楚是哪一步

### L26 Mac 没有一键排查
- 现象：Windows 双击"排查问题"就行，Mac 要在终端敲一长串命令
- 原因：一直没做
- 状态：待做，第一个正式版之前做。加一个 `排查问题.command`，一行说一件事：正常，或者哪里不对。不能带令牌和账号

## 隐私和登录信息

2026-12-27 把读令牌、发请求、网页登录、删账号这几部分的代码看了一遍，发现下面 4 处。

### L27 同步到 iCloud 的文件里有项目名和账号备注名
- 现象：README 说只同步额度数字，但 `agent-usage.json` 里还有 Claude Code 用得最多的 3 个项目文件夹名，以及附加账号的备注名。文件在用户自己的 iCloud 里，但有人会为了给 Android 同步，把它放成公开链接
- 原因：`scripts/common.py` 的 `sync_icloud()` 把 Mac 自己看的 `insights.json` 原样同步出去
- 状态：已修。同步前去掉项目名，附加账号写成"账号 2""账号 3"，手机上也这样显示；Mac 上照旧。`tests/test_sync_names.py` 有测，手机上没看过

### L28 接口让请求跳到别的网址时，令牌会一起发过去
- 现象：用假令牌和本机的假服务器试出来的，跳转后的网址收到了令牌和 Cookie。要官方接口自己出问题才会碰到，没有真的发生过
- 原因：Mac 的查询脚本用 Python 的 `urllib` 发请求，它跟着跳转走时会带上全部请求头
- 状态：已修。只跟同一家的跳转，跳到别家就停下，`errors.log` 里记 `http 302`。规则装在 `scripts/fetch_common.py` 里，所有脚本的请求都会用上，`tests/test_redirect.py` 有测。Mac 登录窗口、Windows 和 Android 的请求遇到跳转会怎样，还没试过

### L29 卸载或删掉附加账号后，登录信息还留在电脑上
- 现象：卸载后，钥匙串里的 Muse、Cursor 令牌和网页登录窗口的浏览器数据还在；删掉附加的 Claude 账号后，它在钥匙串里的令牌还在。README 没提
- 原因：`uninstall.sh` 没有清这些；`Sources/ProvidersSettingsModel.swift` 的 `deleteExtraAccount` 只删 Muse 和 Cursor 的（看代码得出）
- 状态：已修。卸载用 `scripts/forget_logins.py`，删账号用 `Sources/KeychainStore.swift` 的 `keychainItem`，只删小组件自己建的，主账号的登录不碰。`tests/test_forget_logins.py`、`tests/test_keychain_store.py` 有测，都用假的 `security` 命令。真的卸载、真的删账号还没试过
- 还剩：附加的 Codex、Antigravity 账号有没有另外在钥匙串里存东西，未查明，没有删。修好之前删掉的 Claude 附加账号，令牌可能还在，可以在“钥匙串访问”里搜 `Claude Code-credentials-` 自己删，后面不带 8 位字母数字的那条是主账号，不要删

### L30 登录窗口会把长得像的网址当成官方的
- 现象：`grok.com.` 后面接别的域名也会被当成 grok.com，WorkBuddy 什么网址都认。假网页最多能让圆环显示假数字，或者让小组件记住一个坏网址、以后在后台打开，拿不到登录令牌。没有真的发生过
- 原因：`Sources/WebLoginConfig.swift` 只看网址里有没有这几个字；网页发来的消息和记住的网址都没有检查来源（看代码得出）
- 状态：已修。只认各家自己的域名和子域名，只收它们自己的 https 页面发来的消息，记住的网址不对就换回默认的。`tests/test_web_login_config.py` 有测
- 还剩：WorkBuddy 只写了 `codebuddy.cn` 和 `codebuddy.ai`，没用真账号对过。用量页面要是搬到别的域名，会读不到积分，把新域名加进表里就行
