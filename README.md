# Agent Widget

**English** | [简体中文](README.zh-CN.md)

> Mirror for users in China: [AtomGit](https://atomgit.com/Kai1116ek/agent-widget)

**See how much of your AI usage limit is left — at a glance.**

Agent Widget shows your remaining quota for Claude, ChatGPT Codex, Gemini, Cursor, GitHub Copilot and more as simple battery-style rings — on your Mac or Windows desktop, iPhone Home Screen, or Android home screen.

No more getting cut off with "You've reached your usage limit" in the middle of a task.

![Agent Widget on a Mac desktop](docs/screenshot-en.png)

- **Free and open source.** No account, no server, no tracking.
- **Shows only what you use.** Services you haven't set up stay hidden.
- **Updates on its own.** Just keep working; the rings refresh in the background.

---

## Contents

- [What the rings mean](#what-the-rings-mean)
- [Supported services](#supported-services)
- [Install on Mac](#install-on-mac)
- [Install on Windows](#install-on-windows)
- [iPhone widget](#iphone-widget)
- [Android widget (advanced)](#android-widget-advanced)
- [Mac extras](#mac-extras)
- [Choose which services to show](#choose-which-services-to-show)
- [FAQ](#faq)
- [Privacy](#privacy)
- [Uninstall](#uninstall)

---

## What the rings mean

- **A fuller ring means more left.** The number is what you have **left**, not what you've used.
- **Below 20%, the ring turns red.**
- **The small text under each ring** tells you when it resets.
- **"—"** means there's no data yet.

| Ring | What it shows |
| --- | --- |
| Battery (green) | Your laptop or phone battery |
| Claude (orange) | Your Claude 5-hour and weekly limits |
| Gemini App (orchid) | Your Gemini app limits (gemini.google.com and the desktop/phone app), 5-hour and weekly |
| AG Gemini (blue) | Gemini limits inside Antigravity |
| AG Claude/GPT (purple) | Antigravity's separate pool for Claude and GPT models |
| Codex (silver) | Your ChatGPT Codex 5-hour and weekly limits |
| Others | Plan usage, credits or account balance, depending on the service |
| `×2` / `×3` badge | You've added more than one account for this service ([Mac](#more-than-one-account)) |

---

## Supported services

You don't need all of them. **The widget shows whatever you have.**

> **On Windows, the widget can only check three services for now:** Claude, ChatGPT Codex and Antigravity (AG Gemini / AG Claude/GPT). The rest need the Mac app.

| Service | What you need |
| --- | --- |
| **Claude** | A Claude **Pro or Max** plan, signed in to **Claude Code** once (run `claude` in Terminal and follow the prompts). Claude on the web, the desktop app and Claude Code share one limit, so all of it counts. |
| **ChatGPT Codex** | A ChatGPT account signed in to the Codex command-line tool (`codex login`). Free accounts work too. |
| **Gemini App** | Mac: sign in once from the widget's menu → **Sign In with Browser** → **Sign In to Gemini App…**, using the Google account you use for Gemini. It updates about every 10 minutes. |
| **AG Gemini / AG Claude/GPT (Antigravity)** | The **Antigravity** app installed, signed in, and **open** while you want the numbers to update. |
| **Cursor, Windsurf, GrokBot, Muse, Trae, WorkBuddy** | Mac: sign in once from the widget's menu → **Sign In with Browser**. No API key needed. |
| **GitHub Copilot, OpenRouter, DeepSeek** | Mac: paste your key in **Accounts & API Keys…**. Copilot can also pick up your existing `gh` or editor sign-in. |
| Also supported | Kimi, MiniMax, Zhipu GLM, SiliconFlow |

> **Tested with real accounts:** Claude, AG Gemini, AG Claude/GPT, Codex, Muse and GrokBot.
>
> **Experimental:** Gemini App, Cursor, Windsurf, Trae, WorkBuddy, Kimi, MiniMax, Zhipu GLM, DeepSeek, SiliconFlow, GitHub Copilot and OpenRouter. These 12 are built from each service's public docs and web pages, and have only been tested with made-up data. Their numbers may be off or may not show up at all. If one looks wrong, please [open an issue](../../issues).

---

## Install on Mac

Requires **macOS 14 (Sonoma) or later**.

**1. Install Apple's command line tools** (one time only)

Open **Terminal** (press ⌘ + Space, type "Terminal"), paste this and press Return:

```bash
xcode-select --install
```

Click **Install** in the pop-up. If it says "already installed," you're set.

**2. Download**

Click the green **Code** button at the top of this page → **Download ZIP**. Double-click the ZIP to unzip it.

**3. Install**

Open the `agent-widget-main` folder and double-click **`Install.command`**.

If macOS says it **can't verify the developer**: click **Done**, open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

During install you may see **"security wants to access Claude Code-credentials in your keychain."** Click **Always Allow** (see [Privacy](#privacy) for why). If you use Codex, you may get a similar prompt for "Codex Auth."

That's it. The widget appears in the top-right corner of your desktop, with a small icon in the menu bar.

> Prefer Terminal? `cd ~/Downloads/agent-widget-main && bash install.sh`

---

## Install on Windows

Requires **Windows 10 or 11**. Nothing else to install.

1. Click the green **Code** button → **Download ZIP**. Right-click the ZIP → **Extract All**.
2. Open the `windows` folder and double-click **`Install.bat`**.
3. If you see **"Windows protected your PC"**: click **More info → Run anyway**. This appears because the file came from the internet.
4. When the black window says it's done, press any key to close it.

The widget appears in the top-right corner of your desktop.

> The installer compiles the widget on your PC. Some antivirus apps may flag it, since it isn't code-signed and reads your AI sign-in files. All the code is in the `.cs` files in the `windows` folder if you want to check it.

| File in `windows` | What it does |
| --- | --- |
| `Install.bat` | Install or update |
| `Uninstall.bat` | Uninstall |
| `Troubleshoot.bat` | Rings stuck on "—"? Opens a log |
| `Demo.bat` | No AI tools yet? Fills in sample data so you can see how it looks |
| `Clear-Demo.bat` | Removes the sample data |

---

## iPhone widget

The iPhone widget runs in the free **Scriptable** app. There are two ways to get data, and you can use both:

| | A: Sync from your computer | B: Phone only (no computer) |
| --- | --- | --- |
| Claude | ✅ | ✅ Updates when you open Scriptable |
| Gemini App, AG Gemini, AG Claude/GPT | ✅ (needs a Mac) | ❌ |
| Codex | ✅ | ✅ Updates in the background |

### Step 1: Add the script

1. Install **Scriptable** from the App Store.
2. On your iPhone, open [`ios/AgentUsage.js`](ios/AgentUsage.js), tap **Raw**, then select all and copy.
3. In Scriptable, tap **+**, paste, and rename the script to **AgentUsage**.

### Step 2: Choose where the data comes from

**A: Sync from your computer.** Your computer and iPhone need the same Apple ID with **iCloud Drive** on. (On Windows, install **iCloud for Windows** from the Microsoft Store and turn on iCloud Drive.)

1. After the widget has run on your computer for a few minutes, an **AgentWidget** folder appears in iCloud Drive.
2. In Scriptable, tap **Settings → File Bookmarks → Add Bookmark**, pick that **AgentWidget** folder, and name the bookmark exactly **`AgentWidget`**.

**B: Phone only.** Run **AgentUsage** in Scriptable and choose:

- **Connect Codex on This Phone** → sign in to ChatGPT **with your email** (Google and Apple sign-in usually don't work here), then close the page.
- **Connect Claude on This Phone** → sign in to claude.ai with your email. Requires Pro or Max.

Good to know: Codex refreshes in the background, but its sign-in lasts about **10 days** (tested with a free account). When it expires, a red line appears on the widget; open AgentUsage and choose **Refresh & Preview** to renew it. Claude only refreshes when you open AgentUsage.

### Step 3: Add it to your Home Screen or Lock Screen

- **Home Screen:** touch and hold an empty spot → **Edit → Add Widget → Scriptable → Medium**. Then touch and hold the widget → **Edit Widget** → Script: **AgentUsage**.
- **Lock Screen:** touch and hold the Lock Screen → **Customize → Lock Screen → Add Widgets → Scriptable**, then pick AgentUsage.

iOS decides how often widgets refresh, usually every 15–30 minutes. Opening AgentUsage refreshes it right away.

---

## Android widget (advanced)

A small native Android widget (about 48 KB, no ads, no background service). It supports all services, both layouts and multiple accounts, and can either connect directly to Codex and Claude or read data synced from your computer.

There's no ready-made download yet, so you'll need to build it yourself:

- **Build:** on a Mac with the Android SDK command-line tools and JDK 17, run `cd android && bash build.sh`. This creates `android/build/AgentWidget.apk`.
- **Install:** turn on **USB debugging** on your phone, connect it, and run `adb install -r android/build/AgentWidget.apk`. Then add the **Agent Widget** widget to your home screen.

---

## Mac extras

### Menu bar and Dynamic Island

You can switch between three looks anytime. Your choice is remembered.

| Mode | What it looks like |
| --- | --- |
| **Desktop Widget** (default) | A row of rings on your desktop |
| **Dynamic Island** | A small black pill at the top center of the screen that expands when you rest the mouse on it |
| **Menu Bar Only** | Nothing on the desktop, just the menu bar icon |

- The menu bar icon shows a number like `✳ 72%`: what's left in the **5-hour limit of your first service**.
- **Click** it to see all your rings. **Right-click** it to switch modes, refresh or quit.
- **Dynamic Island:** drag the widget to the **top center** of the screen and let go; it snaps into a pill. Rest the mouse on it for a moment (0.3 seconds) or click it to expand; just passing over won't open it. To go back, expand it and drag it down. It hides automatically during full-screen video.

### Details and tips

Click any ring to see the exact reset time, where your usage went over the last 7 days, and tips for using less.

### More than one account

Right-click the widget → **Accounts & API Keys…** → **+ Add Account**. Give it a name (like "Work") and sign in.

- Each account signs in separately, so adding a second one won't sign out the first.
- Your desktop still shows one ring per service: the account with the most left, with a `×2` badge. Click it to see each account.

> Each service has its own rules about using more than one account. Check their terms before adding extra accounts.

### Task Assistant (saves your quota)

Describe a task in plain English. The Task Assistant figures out how hard it is and picks the cheapest model that can handle it, like Claude Haiku for a quick text edit or Claude Opus for a tricky bug.

You need at least one of these command-line tools installed and signed in: **Claude Code** (`claude`), **Antigravity CLI** (`agy`) or **Codex** (`codex`). The assistant runs them for you in the background using your own plan, so there's nothing extra to pay.

- Open it from the menu bar icon → **✨ Task Assistant…**
- It does the whole task in one go by default. Splitting work into many steps makes the model re-read everything each time, which uses *more* quota. For really big jobs, check **Allow multiple steps**.
- It tells you why it picked a model, and you can change the model or account before it starts.
- **Read-only by default:** it won't touch your files unless you allow it to edit a folder you choose.
- If a cheaper model doesn't get it right, it automatically retries one level up. When it's done, it shows roughly how much quota you saved.
- If you've added a backup account, it switches to it when the current one runs out.
- Which Gemini models you can use depends on your Google plan. Free accounts currently only get Gemini 4 Hydrogen; picking a higher level will fail.

---

## Choose which services to show

By default the widget shows every service that has data, plus your battery. To pick your own list and order:

**Mac** — in Terminal (`mac` is the battery; leave it out to hide it):

```bash
echo '{"show": ["mac", "claude", "codex"]}' > ~/.agent-widget/config.json
```

**Windows** — in PowerShell (`pc` is the battery):

```powershell
'{"show": ["pc", "claude", "codex"]}' | Set-Content "$env:USERPROFILE\.agent-widget\config.json"
```

**iPhone** — touch and hold the widget → **Edit Widget** → type names in **Parameter**, separated by spaces, like `iphone claude codex`.

Names you can use: `claude`, `geminiapp` (Gemini App), `gemini` (AG Gemini), `ag3p` (AG Claude/GPT), `codex`, `muse`, `cursor`, `windsurf`, `trae`, `grokbot`, `kimi`, `minimax`, `glm`, `deepseek`, `siliconflow`, `workbuddy`, `copilot`, `openrouter`, plus the battery (`mac`, `pc`, `iphone`, or `phone` on Android).

To go back to automatic, delete `config.json` in the `.agent-widget` folder (or clear the Parameter field on iPhone).

---

## FAQ

**A ring is stuck on "—"**

- **Claude:** make sure you're on Pro or Max and have run `claude` in Terminal to sign in.
- **Gemini App:** open the widget's menu → **Sign In with Browser** → **Sign In to Gemini App…** and sign in again. If you set your own list of services, add `geminiapp` to it.
- **AG Gemini / AG Claude/GPT:** make sure the Antigravity app is open and signed in.
- **Codex:** make sure you signed in to Codex with a ChatGPT account (not an API key).
- Right-click the widget → **Refresh Now** and wait a few seconds.

Still stuck? Grab a log and [open an issue](../../issues). The log only says what worked or failed. **It never includes your sign-in tokens.**

- **Mac:** `AGENT_WIDGET_DEBUG=1 python3 ~/.agent-widget/fetcher.py --force`
- **Windows:** double-click `Troubleshoot.bat` in the `windows` folder.

The widget also keeps a short list of recent problems in `errors.log`, in the `.agent-widget` folder. Each problem is listed once, with the last time it happened. For example, `codex http 401` means your Codex sign-in has expired, and opening Codex once fixes it. It only has the time, the service and the type of error, never your tokens, account names or web addresses, so you can include it too.

**The Claude ring hasn't moved in a while**

Claude Code's sign-in expires now and then. Open `claude` once in Terminal and it renews itself; send one message and the ring catches up. For Codex, opening it once is enough.

**How often does it update?**

While you use Claude Code, the Claude ring updates after each reply. Otherwise the widget checks Claude when you open the Dynamic Island or the menu bar popover (on Windows, when you click a ring), and about every 15 minutes on its own. It checks at most 20 times an hour, because more gets rate-limited. If Claude still refuses, it waits 10 minutes to an hour before trying again. Codex is checked at most every 2 minutes, Antigravity about every minute, and the Gemini App about every 10 minutes. Nothing updates while your computer is asleep.

**How do I update to a new version?**

Download the ZIP again and run the installer again. It replaces the old version.

---

## Privacy

**No data collection. No server.** Everything stays on your own devices. Sign-ins and keys are used only to check your usage with each service's official site, and never appear in logs.

**What the Mac app reads or stores:**

| Service | Where the sign-in comes from | Where it's stored | Checks usage at |
| --- | --- | --- | --- |
| Claude | Claude Code's sign-in (Keychain item "Claude Code-credentials"; on Windows `%USERPROFILE%\.claude\.credentials.json`) | Not stored, used once and discarded | `api.anthropic.com` |
| Codex | Codex's sign-in (`~/.codex/auth.json` or Keychain item "Codex Auth") | Not stored | `chatgpt.com` |
| AG Gemini / AG Claude/GPT | The Antigravity app running on your computer | Not stored | `127.0.0.1` only (your own computer) |
| Gemini App | You sign in to Google inside the widget's browser window | Saved on this Mac, in the widget's own browser storage | `gemini.google.com` (its Usage limits page) |
| Muse, Cursor | You sign in inside the widget's browser window | Keychain (items starting with `AgentWidget-`) | Each service's official site |
| Windsurf, Trae, WorkBuddy, GrokBot (browser) | You sign in inside the widget's browser window | Saved on this Mac, in a separate browser storage per account | Each service's official site |
| GitHub Copilot | The token you paste, or your existing `gh` / Copilot editor sign-in | Pasted tokens: `providers_auth.json`. Detected sign-ins: not stored | `api.github.com` |
| Kimi | The key you paste, or the kimi CLI's config (`~/.kimi/`) | Same as above | Kimi / Moonshot |
| OpenRouter, DeepSeek, MiniMax, Zhipu GLM, SiliconFlow, GrokBot (API key) | The key you paste | `providers_auth.json` | Each service's official API |

- Pasted keys live in `~/.agent-widget/providers_auth.json` and your account list in `~/.agent-widget/accounts.json`. Only your user account can read them (permission `0600`), and they're **never synced to iCloud**.
- Usage numbers are saved in `~/.agent-widget` (Windows: `%USERPROFILE%\.agent-widget`) and copied to the `AgentWidget` folder in iCloud Drive for your phone. **Only quota and usage numbers are synced: no sign-ins and no project names, and extra accounts show up as "Account 2", "Account 3".**
- **iPhone, phone-only mode:** you sign in on the official ChatGPT or Claude website inside Scriptable, and the script never sees your password. For Codex, a ChatGPT access token is saved in **this iPhone's Keychain** only, so it can refresh in the background. **Disconnect** in the menu deletes it. Claude saves nothing.
- On install, the Mac app also hooks into the Claude Code and Antigravity CLI status lines as a backup data source. Your existing status line is kept. Uninstalling puts it back and leaves your other settings alone.
- If you have Claude Code, the Mac and Windows installers also add a small plugin to it (`skills/agent-widget-quota` in the `.claude` folder). After each reply, the plugin hands the widget the two quota numbers and reset times Claude Code already has. It works in the terminal and in the Claude app's Code tab, needs Claude Code 2.1.287 or later, doesn't go online, and doesn't read your conversations or sign-in. Uninstalling removes it.

⚠️ Claude, Codex, Antigravity, the Gemini App and the browser-sign-in services are checked through **unofficial, undocumented endpoints**, so a service update can break them. Most key-based balance checks use official public APIs. If something breaks, the widget won't crash; that ring just shows "—" until the project is updated.

---

## Uninstall

- **Mac:** double-click `Uninstall.command`, or run `cd ~/Downloads/agent-widget-main && bash uninstall.sh`
- **Windows:** double-click `Uninstall.bat` in the `windows` folder
- **iPhone:** if you used phone-only mode, run AgentUsage and choose **Disconnect** first (this deletes the saved sign-in). Then remove the widget and the AgentUsage script.

Uninstalling on a computer removes the widget, its login item, the Claude Code plugin and the `.agent-widget` folder. On a Mac it also removes accounts you signed in to inside the widget (Keychain items starting with `AgentWidget-`, browser sign-ins and extra Claude accounts), so you'll need to sign in again if you reinstall. Your own Claude Code, Codex and Antigravity sign-ins stay. The `AgentWidget` folder in iCloud Drive is left alone; delete it yourself if you don't need it.

---

## Thanks

- [@LinShanify](https://github.com/LinShanify) opened this project's first pull request ([#1](https://github.com/eros69991-beep/agent-widget/pull/1)). Some Claude accounts return no 5-hour limit, which left the ring, the menu bar and the Dynamic Island stuck on "—". They found the problem and fixed it.

---

## License

MIT. Free to use; just keep the credit. Made by Kai.
