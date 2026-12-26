"""根据各平台当前余量、消耗速率与本地统计特征，生成备选平台推荐与动态省额度建议。"""
import time

from common import loc


def pick_backup_provider(current_key, remaining_map):
    names = {
        "claude": "Claude", "gemini": "AG Gemini", "ag3p": "AG Claude/GPT", "codex": "Codex", "muse": "Muse",
        "kimi": "Kimi", "minimax": "MiniMax", "glm": loc("智谱 GLM", "Zhipu GLM"), "deepseek": "DeepSeek",
        "workbuddy": "WorkBuddy", "grokbot": "GrokBot", "cursor": "Cursor", "geminiapp": "Gemini App",
        "windsurf": "Windsurf", "trae": "Trae", "siliconflow": loc("硅基流动", "SiliconFlow"),
        "copilot": "Copilot", "openrouter": "OpenRouter",
    }
    best_k, best_v = None, -1.0
    for k, v in remaining_map.items():
        if k == current_key or v is None:
            continue
        if v > best_v:
            best_k, best_v = k, v
    if best_k and best_v >= 50:
        return names.get(best_k, best_k), int(round(best_v))
    return None, None


def build_tips(key, pct_5h, pct_w, reset_w, stats, drop_1h, remaining_map, extra=None):
    tips = []
    now = time.time()
    extra = extra or {}

    # 1. 应急分流建议（5h / 主窗口告急时直接推荐余量最充裕的另一家）
    if pct_5h is not None and pct_5h <= 20:
        bk_name, bk_pct = pick_backup_provider(key, remaining_map)
        win_name = loc("额度", "Muse quota") if key == "muse" else loc("5h 窗口", "5-hour limit")
        if bk_name:
            tips.append(loc(f"当前{win_name}仅剩 {int(round(pct_5h))}%，建议先切到余量充足的 {bk_name}（剩 {bk_pct}%）过渡，等重置后再切回。", f"Only {int(round(pct_5h))}% of your {win_name} is left. Switch to {bk_name} ({bk_pct}% left) for now, and come back after it resets."))
        else:
            tips.append(loc(f"当前{win_name}仅剩 {int(round(pct_5h))}%，复杂任务先暂停或缩小修改范围，避免中途撞限流。", f"Only {int(round(pct_5h))}% of your {win_name} is left. Pause big tasks or keep changes small so you don\'t hit the limit halfway."))

    # 2. 基于真实本地日志 / 官方细分的消耗痛点建议
    if key == "claude":
        chat_share = extra.get("chat_share", 0)
        chat_of_limit = extra.get("chat_of_limit", 0)
        if chat_share >= 60 and chat_of_limit >= 15:
            tips.append(loc(f"近 7 天 Claude 消耗有 {chat_share}% 来自对话 / Claude Duet（已用总周额 {chat_of_limit}%）：Duet 与 Claude Code 共用同一份额度池，长对话建议定期新开。", f"{chat_share}% of your Claude usage in the last 7 days came from chat / Claude Duet ({chat_of_limit}% of your weekly limit). Duet shares one limit with Claude Code, so start fresh chats now and then instead of one long one."))
    if key == "muse":
        if not extra.get("auth_configured") and pct_5h is None:
            tips.append(loc("点击上方「登录 Muse」按钮（或右键小组件 → 登录 Muse…），登录一次 muse.ai 后就会自动在后台同步实时剩余额度。", "Click \"Sign In to Muse\" above (or right-click the widget → Sign In to Muse…). After you sign in to muse.ai once, your quota syncs in the background."))
        elif extra.get("auth_configured") and pct_5h is None and extra.get("usage_state") != "UNLIMITED":
            tips.append(loc("Muse 登录态可能已过期，或尚未打开订阅页同步；点「登录 Muse」重新登录即可恢复自动刷新。", "Your Muse sign-in may have expired, or the subscription page hasn\'t synced yet. Click \"Sign In to Muse\" to sign in again."))
        elif extra.get("usage_state") == "UNLIMITED":
            tips.append(loc("当前 Muse 订阅为不限额状态（UNLIMITED），日常对话与后台任务可以放心使用。", "Your Muse plan is unlimited right now, so use it freely."))
    if stats:
        if key == "claude":
            if stats.get("opus_ratio", 0) >= 0.65:
                tips.append(loc(f"近 7 天 Opus 占了约 {int(round(stats['opus_ratio']*100))}% 消耗：读代码、写测试、改样式可切 Sonnet，架构与疑难排错再开 Opus。", f"Opus made up about {int(round(stats['opus_ratio']*100))}% of your usage in the last 7 days. Use Sonnet for reading code, writing tests and styling; save Opus for architecture and tough bugs."))
            if stats.get("cache_write_ratio", 0) >= 0.42:
                tips.append(loc("上下文缓存写入占比偏高：换任务时用 /compact 或新开会话，少把整份超长日志直接粘贴进对话。", "A lot of your usage is context cache writes. Use /compact or start a new session when you switch tasks, and avoid pasting huge logs into the chat."))
            if stats.get("high_effort_ratio", 0) >= 0.50:
                tips.append(loc("高推理档位（High effort）开启较多，简单改动调低 effort 能明显省思考 Token。", "You use High effort a lot. Lowering effort for simple changes saves a lot of thinking tokens."))
        elif key in ("gemini", "ag3p"):
            if stats.get("high_ratio", 0) >= 0.60:
                if key == "ag3p":
                    tips.append(loc("Antigravity 第三方模型（3P）独立计额且消耗更快：日常检索与小改切回 Gemini 4，高难编码再用 Claude Opus。", "Antigravity\'s third-party models (3P) have their own limit and run out faster. Use Gemini 4 for everyday lookups and small edits; save Claude Opus for hard coding."))
                else:
                    tips.append(loc(f"High / Pro 档位占了近 {int(round(stats['high_ratio']*100))}% 轮次：常规改动切 Medium / Flash 档位，额度能多撑一倍。", f"High / Pro levels made up about {int(round(stats['high_ratio']*100))}% of your turns. Switch to Medium / Flash for routine changes and your limit can last twice as long."))
            if stats.get("top_conv_pct", 0) >= 45:
                tips.append(loc(f"单个超长会话吃掉了近 {stats['top_conv_pct']}% 消耗：一个功能做完就新开会话，能避免每轮重复重读历史上下文。", f"One very long session used about {stats['top_conv_pct']}% of your quota. Start a new session after each feature so the model doesn't re-read old context every turn."))
            if stats.get("new_input_ratio", 0) >= 0.45:
                tips.append(loc("新输入上下文占比较高：少在单轮里一次读太多无关大文件，指明具体文件路径更省额。", "A lot of your usage is new input. Avoid loading many unrelated large files at once; pointing to specific file paths uses less."))

    # 3. 周预算 / 周期预算分配建议
    if pct_w is not None and pct_w <= 35 and reset_w and reset_w > now + 3600 * 18:
        days_left = max(1.0, (reset_w - now) / 86400.0)
        daily = max(1, int(round(pct_w / days_left)))
        unit = loc("周期额度", "cycle limit") if key in ("muse", "cursor", "trae") else loc("周额度", "weekly limit")
        tips.append(loc(f"{unit}还剩 {int(round(pct_w))}%（距重置约 {days_left:.1f} 天），建议每天预算控制在 {daily}% 以内。", f"{int(round(pct_w))}% of your {unit} is left (resets in about {days_left:.1f} days). Try to stay under {daily}% a day."))

    # 4. 近期突增速率提醒
    if drop_1h >= 20:
        tips.append(loc(f"过去 1 小时消耗了约 {int(round(drop_1h))}%，节奏偏快，连续自动化跑任务前建议先缩小范围。", f"You used about {int(round(drop_1h))}% in the last hour, which is fast. Narrow the scope before running long automated tasks."))

    # 5. 兜底通用建议（没有本地日志时也给实用建议）
    if not tips:
        if key == "codex":
            tips.append(loc("给 Codex 下指令时直接指定文件路径和验收命令，减少它反复全库搜索，可显著节省每次 5h 窗口消耗。", "Give Codex exact file paths and a command to check the result, so it doesn\'t search the whole repo over and over. This saves a lot of your 5-hour limit."))
        elif key == "ag3p":
            tips.append(loc("Antigravity 里 Claude/GPT 和 Gemini 是两个独立额度池：简单任务用 Gemini，关键代码再切 Claude/GPT，两边交替用基本不会断档。", "In Antigravity, Claude/GPT and Gemini are two separate pools. Use Gemini for simple tasks and Claude/GPT for key code; alternating means you rarely run out."))
        elif key == "gemini":
            tips.append(loc("Antigravity 的 Gemini 与 Claude/GPT 额度分开计算：对话变长时及时新开窗口，可大幅降低重复上下文消耗。", "Antigravity counts Gemini and Claude/GPT separately. Start a new conversation when one gets long to cut repeated context."))
        elif key == "muse":
            tips.append(loc("Muse 当前额度充裕：长任务拆分成清晰步骤，避免重复触发云端浏览器与虚拟机操作。", "You have plenty of Muse quota. Break long tasks into clear steps to avoid repeating cloud browser and VM actions."))
        elif key == "kimi":
            tips.append(loc("Kimi 支持长上下文与代码任务：长文档检索放同一会话命中缓存，日常补全可切轻量模型更省额。", "Kimi handles long context well. Keep long-document lookups in one session to hit the cache, and use a lighter model for everyday completions."))
        elif key == "minimax":
            tips.append(loc("MiniMax Coding Plan 按 5h 窗口重置次数：批量重构拆成清晰单次请求，减少无意义的多轮空转。", "MiniMax Coding Plan counts requests per 5-hour window. Turn big refactors into clear single requests instead of many back-and-forth turns."))
        elif key == "glm":
            tips.append(loc("智谱 GLM Coding Plan 5h Token 池宽裕：日常代码问答、单测与文档生成可放心分流到这里。", "Your Zhipu GLM Coding Plan has plenty of 5-hour tokens. It\'s a good place for everyday code questions, unit tests and docs."))
        elif key == "deepseek":
            tips.append(loc("DeepSeek 命中缓存输入单价大幅降低：保持系统提示和前缀稳定，能明显节省余额消耗。", "DeepSeek charges much less for cached input. Keep your system prompt and prefix the same to save balance."))
        elif key == "workbuddy":
            tips.append(loc("WorkBuddy 按积分（Credits）计费：高推理模型与多步 Agent 任务耗分更快，简单问答选轻量模型更省积分。", "WorkBuddy bills in credits. Reasoning models and multi-step agent tasks use credits faster; pick a light model for simple questions."))
        elif key == "geminiapp":
            tips.append(loc("Gemini App（网页 / 桌面 / 手机）的额度和 Antigravity 分开算：生成视频、图片和 Deep Research 最耗额度，日常问答用默认模型更省。", "Gemini App limits (web, desktop and phone) are separate from Antigravity. Video, images and Deep Research use the most; the default model is cheapest for everyday questions."))
        elif key == "grokbot":
            tips.append(loc("GrokBot 与 Grok 应用/插件共用同一份每周额度池（Weekly Pool）：后台常驻任务与超长编码会话耗额更快，超额后可在 grok.com/dashboard 设月支出上限。", "GrokBot shares one weekly pool with the Grok apps and plugins. Background tasks and very long coding sessions use it faster; you can set a monthly spending cap at grok.com/dashboard."))
        elif key == "cursor":
            tips.append(loc("Cursor 按月度套餐池消耗：常规补全与小改优先用 Auto 模型，复杂重构再切指定旗舰 API 模型，并可在 Dashboard 控制 On-Demand 上限。", "Cursor draws from your monthly plan. Use the Auto model for everyday edits and a specific top model only for complex refactors. You can cap On-Demand spending in the Dashboard."))
        elif key == "windsurf":
            tips.append(loc("Windsurf Tab 自动补全不限额，主要消耗在日/周 Cascade 额度池：多步重构尽量一次讲清需求，减少重复上下文。", "Windsurf Tab completions are unlimited; your daily/weekly limits go to Cascade. Explain multi-step refactors clearly up front to avoid repeated context."))
        elif key == "trae":
            tips.append(loc("Trae Max Mode 与大上下文任务消耗更快：日常问答和局部改动用普通模式更省月度额度。", "Trae Max Mode and large-context tasks use quota faster. Normal mode is enough for everyday questions and small edits."))
        elif key == "siliconflow":
            tips.append(loc("硅基流动优先消耗赠送余额：日常检索和简单脚本选 Qwen / DeepSeek 轻量模型性价比最高。", "SiliconFlow uses your granted balance first. Light Qwen / DeepSeek models are the best value for lookups and simple scripts."))
        elif key == "copilot":
            tips.append(loc("GitHub Copilot 自动补全通常不限额，主要关注 Premium 高级模型请求配额：简单修改用默认模型即可。", "Copilot completions are usually unlimited; watch your premium requests instead. The default model is fine for simple edits."))
        elif key == "openrouter":
            tips.append(loc("OpenRouter 聚合多厂商模型：常规任务优先选高性价比路由（如 DeepSeek / Gemini Flash），疑难问题再切旗舰。", "OpenRouter gives you many models. Use good-value ones (like DeepSeek or Gemini Flash) for routine work and top models for hard problems."))
        else:
            tips.append(loc("目前消耗很健康：日常保持任务聚焦、长对话定期 /compact 压缩即可。", "Your usage looks healthy. Keep tasks focused and /compact long chats now and then."))

    return tips[:3]
