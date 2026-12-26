# 给 AI 助手的规矩

在这个仓库里干活，先读这份，再读 [SCOPE.md](SCOPE.md)、[DECISIONS.md](DECISIONS.md)、[ISSUES.md](ISSUES.md)。

## 每件事走八步，一步都不跳

1. 用一句话描述要做的事
2. 先不改代码，说清楚原因、改哪些文件、怎么验证
3. 等维护者用自己的话复述。说不清就继续讲，不往下走
4. 维护者批准后再改。一次只做一件事，不顺手改别的
5. 跑全部测试。改逻辑没有测试就先补，修一个 bug 补一个测试，失败不提交
6. 给出手动体验的步骤，由维护者亲手点
7. 维护者提交和推送，助手给命令。一件事一个提交，写做了什么，不写形容词
8. 在 ISSUES.md 或 DECISIONS.md 记一行

## 其他规矩

- 改之前先存档。重构这种大改动先开分支，确认没问题再合回 main
- 同一个问题改两次没修好就停下，回到第 1 步问清复现条件
- 不擅自删文件
- 令牌、密钥、真实账号数据不进 git，也不进日志；测试数据全用编的
- 同一时间只有一个 agent 改这个项目
- 仓库是公开的，文档里不写私人内容
- 任务助手（`Sources/Orchestrator.swift`、`scripts/orchestrator.py`）先不动

## 分工

| 谁 | 做什么 |
| --- | --- |
| 维护者 | 定范围、批准、跑费时间的测试、手动体验、登录账号、提交和推送、回复 issue |
| AI 助手 | 读代码、讲原因、改代码、写测试、核对结果、给出命令和手动步骤 |

## 测试命令

在仓库根目录运行。

| 测什么 | 命令 | 说明 |
| --- | --- | --- |
| Mac 能不能编译 | `bash build.sh` | 只编译到 `build/`，不安装 |
| iPhone 脚本语法 | `node --check ios/AgentUsage.js` | 要装 Node。没有输出就是通过 |
| 各家额度的解析 | `python3 -m unittest discover -s tests -v` | 用编的假数据，不联网，不碰真实的 `~/.agent-widget`。最后一行是 `OK` 就是通过 |
| Windows 能不能编译 | 还没有 | 见 ISSUES.md 的 L8 |

不要把安装脚本当测试跑：

- `install.sh` 会替换正在用的小组件，还会改 Claude Code 和 Antigravity 命令行版的状态栏设置
- `windows/install.ps1` 会改注册表并启动程序

## 容易踩的坑

- `windows/` 里的文件不要改换行和编码：换行是 CRLF，两个 `.ps1` 带 UTF-8 BOM，去掉后 PowerShell 读中文会乱码
- `ios/AgentUsage.js` 必须是一个文件，用户要整段复制
- 新增或拆分 Python 文件时，`install.sh` 里的复制清单也要改
- 拆分 Swift 文件时，`build.sh` 里的编译清单也要改
