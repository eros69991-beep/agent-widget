// 桌面上的窗口：显示、拖动、右键菜单。

using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace AgentWidget
{
    // ===================== 桌面窗口（分层窗口：圆角 + 半透明） =====================
    class WidgetForm : Form
    {
        const int WS_EX_LAYERED = 0x80000, WS_EX_TOOLWINDOW = 0x80, WS_EX_NOACTIVATE = 0x8000000;
        const int WM_WINDOWPOSCHANGING = 0x46, WM_MOUSEACTIVATE = 0x21, WM_EXITSIZEMOVE = 0x232, WM_NCLBUTTONDOWN = 0xA1, WM_DISPLAYCHANGE = 0x7E;
        const int SWP_NOZORDER = 0x4, SWP_NOSIZE = 0x1, SWP_NOMOVE = 0x2, SWP_NOACTIVATE = 0x10;
        static readonly IntPtr HWND_BOTTOM = new IntPtr(1);

        [StructLayout(LayoutKind.Sequential)]
        struct WINDOWPOS { public IntPtr hwnd, hwndInsertAfter; public int x, y, cx, cy, flags; }
        [StructLayout(LayoutKind.Sequential)]
        struct POINT { public int x, y; public POINT(int x, int y) { this.x = x; this.y = y; } }
        [StructLayout(LayoutKind.Sequential)]
        struct SIZE { public int cx, cy; public SIZE(int cx, int cy) { this.cx = cx; this.cy = cy; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        struct BLENDFUNCTION { public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat; }

        [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr hObject);
        [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, int flags);
        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

        readonly Fetcher fetcher = new Fetcher();
        readonly System.Windows.Forms.Timer uiTimer = new System.Windows.Forms.Timer();
        System.Threading.Timer fetchTimer;
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly ToolStripMenuItem menuGrouped = new ToolStripMenuItem(I18n.L("展开分组排版", "Grouped Layout"));
        readonly ToolStripMenuItem menuCompact = new ToolStripMenuItem(I18n.L("紧凑嵌套双环（每家 1 环）", "Compact Layout (one ring per service)"));
        readonly string posFile = Path.Combine(Store.Dir, "windows_position.txt");
        readonly string layoutFile = Path.Combine(Store.Dir, "windows_layout.txt");
        bool compactMode = false;
        float scale = 1;
        int lastWidth = -1;

        public WidgetForm()
        {
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            Text = "AgentWidget";
            try { compactMode = File.ReadAllText(layoutFile).Trim() == "compact"; } catch { }
            menuGrouped.Checked = !compactMode;
            menuCompact.Checked = compactMode;
            menuGrouped.Click += delegate { SetCompact(false); };
            menuCompact.Click += delegate { SetCompact(true); };

            menu.Items.Add(I18n.L("立即刷新", "Refresh Now"), null, delegate { ThreadPool.QueueUserWorkItem(delegate { fetcher.Run(true, true); Redraw(); }); });
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(menuGrouped);
            menu.Items.Add(menuCompact);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(I18n.L("退出小组件", "Quit Agent Widget"), null, delegate { Close(); });
        }

        void SetCompact(bool compact)
        {
            compactMode = compact;
            menuGrouped.Checked = !compact;
            menuCompact.Checked = compact;
            try
            {
                Directory.CreateDirectory(Store.Dir);
                File.WriteAllText(layoutFile, compact ? "compact" : "grouped");
            }
            catch (Exception e) { ErrorLog.Error("save layout", e); }
            Redraw();
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ExStyle |= WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
                return cp;
            }
        }

        protected override void OnLoad(EventArgs e)
        {
            base.OnLoad(e);
            using (var g = CreateGraphics()) scale = g.DpiX / 96f;
            var groups = Model.BuildGroups();
            SizeF ls = Renderer.LogicalSize(groups, compactMode);
            int w = (int)Math.Ceiling(ls.Width * scale), h = (int)Math.Ceiling(ls.Height * scale);
            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            Point pos = new Point(wa.Right - w - (int)(24 * scale), wa.Top + (int)(24 * scale));   // 默认放在右上角
            try
            {
                var t = File.ReadAllText(posFile).Split(',');
                var saved = new Point(int.Parse(t[0]), int.Parse(t[1]));
                foreach (var s in Screen.AllScreens)
                    if (s.WorkingArea.Contains(saved)) { pos = saved; break; }   // 显示器拔掉了就回到默认位置
            }
            catch { }
            Bounds = new Rectangle(pos, new Size(w, h));
            lastWidth = w;
            Redraw();
            SendToBack2();

            uiTimer.Interval = 5000;   // 每 5 秒重读一次数据（倒计时、电量）
            uiTimer.Tick += delegate { Redraw(); };
            uiTimer.Start();
            // 每分钟查一次额度（各接口自己还会控制频率），在后台线程里跑，不卡界面
            fetchTimer = new System.Threading.Timer(delegate { fetcher.Run(false, false); Redraw(); }, null, 0, 60000);
        }

        void Redraw()
        {
            if (InvokeRequired)
            {
                try { BeginInvoke(new MethodInvoker(Redraw)); } catch { }
                return;
            }
            if (IsDisposed) return;
            try
            {
                using (var bmp = Renderer.Render(Model.BuildGroups(), compactMode, scale)) SetBitmap(bmp);
            }
            catch (Exception ex)
            {
                Fetcher.Log("redraw: " + ex.Message);
                ErrorLog.Error("redraw", ex);
            }
        }

        void SetBitmap(Bitmap bmp)
        {
            int left = Left;
            if (lastWidth > 0 && lastWidth != bmp.Width) left += lastWidth - bmp.Width;   // 圆环数量变了：右边缘不动
            lastWidth = bmp.Width;
            IntPtr screenDc = GetDC(IntPtr.Zero);
            IntPtr memDc = CreateCompatibleDC(screenDc);
            IntPtr hBitmap = IntPtr.Zero, old = IntPtr.Zero;
            try
            {
                hBitmap = bmp.GetHbitmap(Color.FromArgb(0));
                old = SelectObject(memDc, hBitmap);
                var size = new SIZE(bmp.Width, bmp.Height);
                var src = new POINT(0, 0);
                var dst = new POINT(left, Top);
                var blend = new BLENDFUNCTION { BlendOp = 0, BlendFlags = 0, SourceConstantAlpha = 255, AlphaFormat = 1 };
                UpdateLayeredWindow(Handle, screenDc, ref dst, ref size, memDc, ref src, 0, ref blend, 2);
            }
            finally
            {
                ReleaseDC(IntPtr.Zero, screenDc);
                if (hBitmap != IntPtr.Zero) { SelectObject(memDc, old); DeleteObject(hBitmap); }
                DeleteDC(memDc);
            }
        }

        void SendToBack2()
        {
            SetWindowPos(Handle, HWND_BOTTOM, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }

        void SavePosition()
        {
            try
            {
                Directory.CreateDirectory(Store.Dir);
                File.WriteAllText(posFile, Left + "," + Top);
            }
            catch (Exception e) { ErrorLog.Error("save position", e); }
        }

        Point dragStartPos;
        Point clickLocal;
        Form detailPopup;

        void ShowDetailPopup(ProviderGroup grp, List<ProviderGroup> allGroups)
        {
            if (detailPopup != null && !detailPopup.IsDisposed) { detailPopup.Close(); detailPopup = null; }
            var sb = new StringBuilder();
            sb.AppendLine(grp.Name + (grp.Id == "ag3p" ? I18n.L("（Antigravity 第三方模型独立额度）", " (Antigravity's separate limit for third-party models)") : (grp.Id == "gemini" ? I18n.L("（Antigravity Gemini 独立额度）", " (Antigravity's Gemini limit)") : "")));
            sb.AppendLine("─────────────────");
            foreach (var r in grp.Rings)
            {
                string p = !string.IsNullOrEmpty(r.ValueText) ? r.ValueText : (r.Pct == null ? I18n.L("暂无数据", "No data yet") : (I18n.L("剩 ", "") + ((int)Math.Round(r.Pct.Value)) + "%"));
                if (grp.IsDevice)
                {
                    sb.AppendLine("• " + r.Label + I18n.L("：", ": ") + p);
                }
                else
                {
                    string rst = Util.FormatExactReset(r.ResetAt);
                    string cd = string.IsNullOrEmpty(r.Sub) ? "" : (I18n.L("（", (r.ResetAt ?? 0) > Util.Now() ? " (in " : " (") + r.Sub + I18n.L("）", ")"));
                    sb.AppendLine("• " + r.Label + I18n.L("：", ": ") + p);
                    sb.AppendLine(I18n.L("  重置时间：", "  Resets: ") + rst + cd);
                }
            }
            if (!grp.IsDevice)
            {
                var insProvs = Json.Get(Store.Load("insights.json"), "providers") as Dictionary<string, object>;
                var ins = (insProvs != null && insProvs.ContainsKey(grp.Id)) ? insProvs[grp.Id] : null;
                var accs = Json.Get(ins, "accounts") as List<object>;
                if (accs != null && accs.Count >= 2)
                {
                    sb.AppendLine();
                    sb.AppendLine(I18n.L("多账号明细（共 ", "Accounts (") + accs.Count + I18n.L(" 个号）：", "):"));
                    foreach (object ao in accs)
                    {
                        string al = Json.Str(Json.Get(ao, "label")) ?? "";
                        object ib = Json.Get(ao, "is_best");
                        string tag = (ib is bool && (bool)ib) ? I18n.L(" [最优]", " [best]") : "";
                        string vt = Json.Str(Json.Get(ao, "value_text"));
                        double? pp = Json.Num(Json.Get(ao, "primary_pct"));
                        string pl = Json.Str(Json.Get(ao, "primary_label")) ?? I18n.L("额度", "Quota");
                        string val = !string.IsNullOrEmpty(vt) ? vt : (pp != null ? (pl + I18n.L(" 剩 ", " ") + ((int)Math.Round(pp.Value)) + "%") : I18n.L("待同步", "Syncing"));
                        sb.AppendLine("• " + al + tag + I18n.L("：", ": ") + val);
                    }
                }
            }
            if (!grp.IsDevice)
            {
                sb.AppendLine();
                sb.AppendLine(I18n.L("省额度建议：", "Tips to save quota:"));
                var r0 = grp.Rings.Count > 0 ? grp.Rings[0] : null;
                var r1 = grp.Rings.Count > 1 ? grp.Rings[1] : null;
                if (r0 != null && r0.Pct != null && r0.Pct.Value <= 20)
                {
                    ProviderGroup best = null;
                    double bestP = -1;
                    foreach (var og in allGroups)
                    {
                        if (og.IsDevice || og.Id == grp.Id || og.Rings.Count == 0 || og.Rings[0].Pct == null) continue;
                        if (og.Rings[0].Pct.Value > bestP) { bestP = og.Rings[0].Pct.Value; best = og; }
                    }
                    if (best != null && bestP >= 50)
                        sb.AppendLine(I18n.L("• 5h 窗口告急，建议先切到余量充足的 ", "• Your 5-hour limit is almost used up. Switch to ") + best.Name + I18n.L("（剩 ", " (") + ((int)Math.Round(bestP)) + I18n.L("%）过渡。", "% left) for now."));
                    else
                        sb.AppendLine(I18n.L("• 5h 窗口告急，建议暂停大范围重构，等待重置。", "• Your 5-hour limit is almost used up. Pause big refactors until it resets."));
                }
                if (r1 != null && r1.Pct != null && r1.Pct.Value <= 30 && r1.ResetAt != null && r1.ResetAt.Value > Util.Now() + 86400)
                {
                    double days = Math.Max(1.0, (r1.ResetAt.Value - Util.Now()) / 86400.0);
                    sb.AppendLine(I18n.L("• 周额度偏紧，建议接下来每天控制在 ", "• Your weekly limit is getting tight. Try to stay under ") + Math.Max(1, (int)Math.Round(r1.Pct.Value / days)) + I18n.L("% 以内。", "% a day."));
                }
                if (grp.Id == "ag3p")
                    sb.AppendLine(I18n.L("• Antigravity 的 Claude/GPT 和 Gemini 额度分开算：简单改代码切回 Gemini，复杂任务再用 Claude/GPT。", "• Antigravity counts Claude/GPT and Gemini separately: use Gemini for simple code changes and Claude/GPT for complex tasks."));
                else if (grp.Id == "claude")
                    sb.AppendLine(I18n.L("• 换子任务时用 /compact 或新开会话，常规改动切 Sonnet，能明显省额度。", "• Use /compact or a new session when you switch tasks, and Sonnet for routine changes. It saves a lot."));
                else if (grp.Id == "gemini")
                    sb.AppendLine(I18n.L("• 对话变长时及时新开窗口，简单任务切 Medium/Flash 档位更省额。", "• Start a new conversation when one gets long, and use Medium/Flash for simple tasks."));
                else
                    sb.AppendLine(I18n.L("• 提问时直接给出文件路径和验收命令，减少反复搜索消耗。", "• Give exact file paths and a command to check the result, so it doesn't search over and over."));
            }

            var f = new Form();
            f.FormBorderStyle = FormBorderStyle.None;
            f.ShowInTaskbar = false;
            f.StartPosition = FormStartPosition.Manual;
            f.TopMost = true;
            f.BackColor = Color.FromArgb(30, 30, 34);
            f.Padding = new Padding(14);
            var lbl = new Label();
            lbl.AutoSize = true;
            lbl.MaximumSize = new Size((int)(310 * scale), 0);
            lbl.ForeColor = Color.White;
            lbl.Font = new Font("Microsoft YaHei UI", 9.5f);
            lbl.Text = sb.ToString().TrimEnd();
            f.Controls.Add(lbl);
            f.ClientSize = new Size(lbl.PreferredWidth + 28, lbl.PreferredHeight + 28);

            Rectangle wa = Screen.FromControl(this).WorkingArea;
            int px = Math.Max(wa.Left + 8, Math.Min(wa.Right - f.Width - 8, Left + clickLocal.X - f.Width / 2));
            int py = Bottom + 8;
            if (py + f.Height > wa.Bottom - 8) py = Math.Max(wa.Top + 8, Top - f.Height - 8);
            f.Location = new Point(px, py);
            f.Deactivate += delegate { f.Close(); };
            lbl.Click += delegate { f.Close(); };
            f.Click += delegate { f.Close(); };
            detailPopup = f;
            f.Show();
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
            {
                dragStartPos = Location;
                clickLocal = e.Location;
                ReleaseCapture();
                SendMessage(Handle, WM_NCLBUTTONDOWN, new IntPtr(2), IntPtr.Zero);
                if (Math.Abs(Location.X - dragStartPos.X) <= 3 && Math.Abs(Location.Y - dragStartPos.Y) <= 3)
                {
                    foreach (var kv in Renderer.HitBoxes)
                    {
                        if (kv.Key.Contains(clickLocal.X, clickLocal.Y))
                        {
                            ShowDetailPopup(kv.Value, Model.BuildGroups());
                            ThreadPool.QueueUserWorkItem(delegate { fetcher.Run(false, true); Redraw(); });
                            break;
                        }
                    }
                }
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (e.Button == MouseButtons.Right) menu.Show(Cursor.Position);
        }

        protected override void WndProc(ref Message m)
        {
            switch (m.Msg)
            {
                case WM_WINDOWPOSCHANGING:
                    // 永远待在最底层：在桌面图标之上、其他窗口之下
                    var wp = (WINDOWPOS)Marshal.PtrToStructure(m.LParam, typeof(WINDOWPOS));
                    wp.hwndInsertAfter = HWND_BOTTOM;
                    wp.flags &= ~SWP_NOZORDER;
                    Marshal.StructureToPtr(wp, m.LParam, true);
                    break;
                case WM_MOUSEACTIVATE:
                    m.Result = new IntPtr(3);   // MA_NOACTIVATE：点它不会跑到最前面
                    return;
                case WM_EXITSIZEMOVE:
                    SavePosition();
                    break;
                case WM_DISPLAYCHANGE:
                    BeginInvoke(new MethodInvoker(Redraw));
                    break;
            }
            base.WndProc(ref m);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            uiTimer.Stop();
            if (fetchTimer != null) fetchTimer.Dispose();
            base.OnFormClosed(e);
        }
    }
}
