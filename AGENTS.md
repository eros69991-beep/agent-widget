# 给 AI 助手的规矩

在这个仓库里干活，先读这份，再读 [SCOPE.md](SCOPE.md)、[DECISIONS.md](DECISIONS.md)、[ISSUES.md](ISSUES.md)。

## 规矩清单

每件事都从第 1 条走到最后，一步都不跳。做完后对着清单逐条打勾给维护者看，没做到的直接说。

**动手之前**

1. 用一句话描述要做的事
2. 先不改代码，说清楚原因、改哪些文件、怎么验证，并列出读过哪些代码、哪些没读。没读的部分不写结论，先去读
3. 等维护者用自己的话复述，再说两三个例子：什么情况下应该看到什么。例子直接写成测试。说不清就继续讲，不往下走
4. 维护者明确说可以才动手。抱怨、追问都不算批准
5. 改之前先存档。重构这种大改动先开分支，确认没问题再合回 main

**改的时候**

6. 一次只做一件事，不顺手改别的
7. 改逻辑没有测试就先补；修一个 bug 补一个测试。碰到额度怎么算、删文件、令牌时，再让另一个 agent 只看需求、不看代码，补几个找茬的测试。网页和接口返回的内容要拿真数据对，没有就写明没对过
8. 过程中只跑快的测试
9. 同一个问题改两次没修好就停下，回到第 1 条问清复现条件
10. 不擅自删文件
11. 令牌、密钥、真实账号数据不进 git，也不进日志；测试数据全用编的
12. 照下面的"代码风格"写

**提交之前**

13. 给出全部测试的命令，由维护者来跑。失败不提交，先弄清楚是代码错了还是测试过时了
14. 给出手动体验的步骤，由维护者亲手点，再顺便点一遍 SCOPE.md 里的核心功能
15. 给出提交和推送的命令，由维护者来做。一件事一个提交，写做了什么，不写形容词。合回 main 时，来回改了几次的小改动压成一个提交；大重构和别人的 PR 保留原来的提交，方便查是哪一步弄坏的，也留住别人的记录。已经推上去的历史不改
16. 在 ISSUES.md 或 DECISIONS.md 记一行：问题、原因、怎么修的。README 和这几份文档跟着代码放在同一个提交里，不单独提交"更新文档"
17. 修了 bug，写一两句"学到了什么"给维护者，由他自己记

**一直有效**

18. 没读过的文件、没验证过的事，直接说没读、没验证，不凭印象写
19. 几个 agent 可以同时干活，但各用各的文件夹、分支和文件，互不越界。四份文档只由主 agent 改，别的 agent 把要记的写进交接。合回 main 之前由主 agent 检查，维护者来合
20. 仓库是公开的，文档里不写私人内容
21. 任务助手（`Sources/Orchestrator.swift`、`scripts/orchestrator.py`）先不动
22. 每天结束时，提醒维护者推一次 GitHub
23. 替维护者回复别人（issue、PR），先给他看草稿，同意了再发
24. 换 agent 之前先提交。接手的 agent 先读四份文档

## 报 bug 用五行

```text
在哪：哪个端、哪个版本、哪个界面
操作：做了什么
期望：应该怎样
实际：结果怎样
频率：每次都有，还是偶尔；什么情况下是正常的
```

最后一行最有用，能缩小排查范围。有截图或录屏就带上。

## 代码风格

- 一个文件只管一件事，文件开头用一两句说清它管什么。超过 800 行，新代码另开文件
- 同类的东西收进一张表，要改只改一处。Mac 上的 18 家在 `Sources/WidgetModel.swift` 的 `reload()` 里，加一家只加一行
- 注释写为什么这样做，不重复代码在做什么
- 会用到的固定数字起个名字，放在文件开头
- 出错不能悄悄忽略，至少写日志，日志里不带令牌
- 判断和动手分开：只做判断的部分不碰网络和系统，这样能直接测

## 分工

| 谁 | 做什么 |
| --- | --- |
| 维护者 | 定范围、批准、跑费时间的测试、手动体验、登录账号、提交和推送、回复 issue |
| AI 助手 | 读代码、讲原因、改代码、写测试、核对结果、给出命令和手动步骤 |

有两个 AI 助手时，按下面分。要改别人那一格的文件，先问维护者。

| 谁 | 文件夹 | 可以改 |
| --- | --- | --- |
| Claude（主 agent） | `agent-widget` | 下面一行以外的文件 |
| agy | `agent-widget-agy` | `Sources/main.swift`、`tests/swift_case.py`、`.github/workflows/ci.yml`、自己新建的文件，以及 `install.sh`、`build.sh` 里的文件清单 |

## 什么时候合进 main

| 改什么 | 怎么合 |
| --- | --- |
| 只改文档 | 直接推，不等。CI 也不会跑 |
| 小 bug、小改动 | 全部测试在本机通过就合，CI 在后面自己跑。红了马上修，修不好就退回 |
| 大重构、额度怎么算、删文件、令牌、`.github` | 开分支，CI 全绿再合。等的时候 agent 去做下一件，不用维护者守着 |

CI 红了先点进去看原因：GitHub 没分到机器也会红，那种重新跑一次就行。

## 测试命令

在仓库根目录运行。

| 测什么 | 命令 | 说明 |
| --- | --- | --- |
| Mac 能不能编译 | `bash build.sh` | 只编译到 `build/`，不安装 |
| iPhone 脚本语法 | `node --check ios/AgentUsage.js` | 要装 Node。没有输出就是通过 |
| 自动测试 | `python3 -m unittest discover -s tests -v` | 用编的假数据，不联网，不碰真实的 `~/.agent-widget`。最后一行是 `OK` 就是通过。Claude Code 插件和 iPhone 的测试要装 Node，Android 的要装 Java，没装会跳过，CI 上不会；Swift 的测试只在 Mac 上跑 |
| Windows 能不能编译 | 推送后看仓库的 Actions 页 | CI 用 `windows/install.ps1` 同样的参数编译。改了那边的参数，`.github/workflows/ci.yml` 也要改 |
| Android 能不能编译、额度对不对 | 推送后看仓库的 Actions 页 | 编译用 `android/build.sh`，测试用 `tests/android/run.sh` |

不要把安装脚本当测试跑：

- `install.sh` 会替换正在用的小组件，还会改 Claude Code 和 Antigravity 命令行版的状态栏设置
- `windows/install.ps1` 会改注册表并启动程序

## 容易踩的坑

- `windows/` 里的文件不要改换行和编码：换行是 CRLF，两个 `.ps1` 带 UTF-8 BOM，去掉后 PowerShell 读中文会乱码
- `ios/AgentUsage.js` 必须是一个文件，用户要整段复制
- 新增或拆分 Python 文件时，`install.sh` 里的复制清单也要改，`tests/test_install_scripts.py` 会检查
- Claude 什么时候查接口，Mac 在 `scripts/claude_schedule.py`，Windows 在 `windows/ClaudeSchedule.cs`，改一边要改另一边
- 往 `errors.log` 写一行的代码有三份：`scripts/common.py` 的 `log_problem`、`Sources/ErrorLog.swift`、`windows/ErrorLog.cs`，格式要一样。只能写错误类型和编号，不能写错误内容，里面可能有令牌、账号和文件夹名
- 额度窗口还剩多少，一共写了五份：`Sources/QuotaWindow.swift`、`windows/QuotaWindow.cs`、`QuotaWindow.java`、`ios/AgentUsage.js` 的 `remainingPercent`、`scripts/analyzer_metrics.py` 的 `remaining_percent`。改规则时先改 `tests/quota_window_cases.tsv`，五份一起改。直接给"还剩多少"的几家（Antigravity、WorkBuddy 等）用同一批文件里的另一个函数，情况表是 `tests/quota_left_cases.tsv`
- 拆分 Swift 文件时，`build.sh` 里的编译清单也要改
