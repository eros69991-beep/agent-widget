// 把圆环画成图片。

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Linq;

namespace AgentWidget
{
    // ===================== 画图（与 Mac 版双模式一致：展开分组自动折行 / 紧凑嵌套双环） =====================
    static class Renderer
    {
        const float PadX = 16, PadY = 14, Radius = 24;
        // 展开分组尺寸
        const float ColW = 60, InnerGap = 5, GroupGap = 18, HeaderH = 17, RingD = 50, LineW = 5.5f;
        // 紧凑嵌套双环尺寸
        const float CompactColW = 64, CompactGap = 8, OuterD = 52, OuterW = 5.2f, InnerD = 37, InnerW = 4.0f;
        const float RowSepGap = 16;

        public static readonly List<KeyValuePair<RectangleF, ProviderGroup>> HitBoxes = new List<KeyValuePair<RectangleF, ProviderGroup>>();
        static string fontName;

        static string FontName()
        {
            if (fontName != null) return fontName;
            var names = new HashSet<string>(FontFamily.Families.Select(f => f.Name));
            foreach (string n in new[] { "Microsoft YaHei UI", "Microsoft YaHei", "Segoe UI", "PingFang SC", "Noto Sans CJK SC", "DejaVu Sans" })
                if (names.Contains(n)) { fontName = n; return n; }
            fontName = FontFamily.GenericSansSerif.Name;
            return fontName;
        }

        static GraphicsPath RoundRect(RectangleF r, float rad)
        {
            var p = new GraphicsPath();
            float d = rad * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        static List<List<ProviderGroup>> SplitRows(List<ProviderGroup> groups, bool compact)
        {
            int maxUnits = 7;
            int total = 0;
            foreach (var g in groups) total += compact ? 1 : Math.Max(1, g.Rings.Count);
            if (total <= maxUnits || groups.Count <= 1)
                return new List<List<ProviderGroup>> { groups };

            int half = (total + 1) / 2;
            int bestIdx = 1, bestDiff = int.MaxValue, acc = 0;
            for (int i = 0; i < groups.Count - 1; i++)
            {
                acc += compact ? 1 : Math.Max(1, groups[i].Rings.Count);
                int diff = Math.Abs(acc - half);
                if (diff < bestDiff) { bestDiff = diff; bestIdx = i + 1; }
            }
            return new List<List<ProviderGroup>> {
                groups.GetRange(0, bestIdx),
                groups.GetRange(bestIdx, groups.Count - bestIdx)
            };
        }

        static float GroupWidth(ProviderGroup g)
        {
            int n = Math.Max(1, g.Rings.Count);
            return n * ColW + (n - 1) * InnerGap;
        }

        static float RowWidth(List<ProviderGroup> row, bool compact)
        {
            if (row.Count == 0) return ColW;
            if (compact)
            {
                float w = row.Count * CompactColW + (row.Count - 1) * CompactGap;
                if (row.Count > 1 && row[0].IsDevice) w += CompactGap + 1;
                return w;
            }
            float gw = 0;
            for (int i = 0; i < row.Count; i++)
            {
                if (i > 0) gw += GroupGap;
                gw += GroupWidth(row[i]);
            }
            return gw;
        }

        static float SingleRowHeight(bool compact)
        {
            if (compact) return OuterD + 4 + 20 + 14 + 13;
            return HeaderH + RingD + 4 + 20 + 14 + 13;
        }

        public static SizeF LogicalSize(List<ProviderGroup> groups, bool compact)
        {
            var rows = SplitRows(groups, compact);
            float maxW = 0;
            foreach (var row in rows) maxW = Math.Max(maxW, RowWidth(row, compact));
            float rowH = SingleRowHeight(compact);
            float h = PadY * 2 + rows.Count * rowH + (rows.Count - 1) * RowSepGap;
            return new SizeF(PadX * 2 + maxW, h);
        }

        static void DrawArcRing(Graphics g, float cx, float cy, float diam, float lw, double? pct, Color color, int trackAlpha)
        {
            float rad = (diam - lw) / 2f;
            var rect = new RectangleF(cx - rad, cy - rad, rad * 2, rad * 2);
            using (var track = new Pen(Color.FromArgb(trackAlpha, 255, 255, 255), lw))
                g.DrawEllipse(track, rect);
            if (pct != null && pct.Value > 0.2)
            {
                using (var pen = new Pen(color, lw))
                {
                    pen.StartCap = LineCap.Round;
                    pen.EndCap = LineCap.Round;
                    float sweep = (float)Math.Min(359.99, 360 * pct.Value / 100.0);
                    g.DrawArc(pen, rect, -90, sweep);
                }
            }
        }

        public static Bitmap Render(List<ProviderGroup> groups, bool compact, float scale)
        {
            HitBoxes.Clear();
            SizeF size = LogicalSize(groups, compact);
            var rows = SplitRows(groups, compact);
            float rowH = SingleRowHeight(compact);

            var bmp = new Bitmap((int)Math.Ceiling(size.Width * scale), (int)Math.Ceiling(size.Height * scale), PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                g.ScaleTransform(scale, scale);

                var bg = new RectangleF(0.5f, 0.5f, size.Width - 1, size.Height - 1);
                using (var path = RoundRect(bg, Radius))
                {
                    using (var b = new SolidBrush(Color.FromArgb(240, 28, 28, 28))) g.FillPath(b, path);
                    using (var p = new Pen(Color.FromArgb(22, 255, 255, 255), 1)) g.DrawPath(p, path);
                }

                string fn = FontName();
                using (var fHead = new Font(fn, 10, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var fPct = new Font(fn, 15, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var fLabel = new Font(fn, 10, FontStyle.Regular, GraphicsUnit.Pixel))
                using (var fSub = new Font(fn, 9, FontStyle.Regular, GraphicsUnit.Pixel))
                using (var sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Near;
                    sf.Trimming = StringTrimming.EllipsisCharacter;
                    sf.FormatFlags = StringFormatFlags.NoWrap;

                    float y = PadY;
                    for (int rIdx = 0; rIdx < rows.Count; rIdx++)
                    {
                        if (rIdx > 0)
                        {
                            float sepY = y - RowSepGap / 2f;
                            using (var b = new SolidBrush(Color.FromArgb(22, 255, 255, 255)))
                                g.FillRectangle(b, PadX, sepY, size.Width - PadX * 2, 0.7f);
                        }

                        var row = rows[rIdx];
                        float rw = RowWidth(row, compact);
                        float x = (size.Width - rw) / 2f;

                        if (compact)
                        {
                            for (int gi = 0; gi < row.Count; gi++)
                            {
                                var grp = row[gi];
                                HitBoxes.Add(new KeyValuePair<RectangleF, ProviderGroup>(
                                    new RectangleF(x * scale, y * scale, CompactColW * scale, rowH * scale), grp));
                                float cx = x + CompactColW / 2f;
                                float cy = y + OuterD / 2f;
                                Ring primary = grp.Rings.Count > 0 ? grp.Rings[0] : null;
                                Ring secondary = grp.Rings.Count >= 2 ? grp.Rings[1] : null;

                                if (secondary != null)
                                {
                                    Color outerCol = (primary != null && primary.Pct != null && primary.Pct.Value <= 20) ? Model.LowRed : grp.Color;
                                    Color innerBase = Color.FromArgb(175, grp.Color.R, grp.Color.G, grp.Color.B);
                                    Color innerCol = (secondary.Pct != null && secondary.Pct.Value <= 20) ? Model.LowRed : innerBase;
                                    DrawArcRing(g, cx, cy, OuterD, OuterW, primary != null ? primary.Pct : null, outerCol, 30);
                                    DrawArcRing(g, cx, cy, InnerD, InnerW, secondary.Pct, innerCol, 24);
                                    DrawIcon(g, grp.Icon, cx, cy, 0.76f);
                                }
                                else
                                {
                                    Color col = (primary != null && primary.Pct != null && primary.Pct.Value <= 20) ? Model.LowRed : grp.Color;
                                    DrawArcRing(g, cx, cy, OuterD, LineW, primary != null ? primary.Pct : null, col, 33);
                                    DrawIcon(g, grp.Icon, cx, cy, 0.96f);
                                }

                                float ty = y + OuterD + 4;
                                string pctText = (primary == null) ? "—" : (!string.IsNullOrEmpty(primary.ValueText) ? primary.ValueText : (primary.Pct == null ? "—" : ((int)Math.Round(primary.Pct.Value)) + "%"));
                                using (var b = new SolidBrush(Color.White))
                                    g.DrawString(pctText, fPct, b, new RectangleF(x - 2, ty, CompactColW + 4, 20), sf);
                                ty += 20;
                                string nameText = grp.AccountCount > 1 ? (grp.Name + " ×" + grp.AccountCount) : grp.Name;
                                using (var b = new SolidBrush(grp.Color))
                                    g.DrawString(nameText, fHead, b, new RectangleF(x - 2, ty, CompactColW + 4, 14), sf);
                                ty += 14;

                                string subText = grp.IsDevice ? (primary != null ? primary.Label : I18n.L("电量", "Battery")) : (primary != null ? primary.Sub : "");
                                bool subLow = false;
                                if (!grp.IsDevice && secondary != null)
                                {
                                    subText = secondary.Label + (I18n.IsZh ? "" : " ") + (secondary.Pct == null ? "—" : ((int)Math.Round(secondary.Pct.Value)) + "%");
                                    subLow = secondary.Pct != null && secondary.Pct.Value <= 20;
                                }
                                Color subCol = subLow ? Model.LowRed : Color.FromArgb(120, 255, 255, 255);
                                using (var b = new SolidBrush(subCol))
                                    g.DrawString(subText ?? "", fSub, b, new RectangleF(x - 2, ty, CompactColW + 4, 13), sf);

                                x += CompactColW + CompactGap;
                                if (grp.IsDevice && gi < row.Count - 1)
                                {
                                    using (var b = new SolidBrush(Color.FromArgb(26, 255, 255, 255)))
                                        g.FillRectangle(b, x - CompactGap / 2f, y + 6, 0.7f, rowH - 14);
                                    x += CompactGap + 1;
                                }
                            }
                        }
                        else
                        {
                            for (int gi = 0; gi < row.Count; gi++)
                            {
                                var grp = row[gi];
                                if (gi > 0)
                                {
                                    float sepX = x - GroupGap / 2f;
                                    using (var b = new SolidBrush(Color.FromArgb(24, 255, 255, 255)))
                                        g.FillRectangle(b, sepX, y + 14, 0.7f, rowH - 22);
                                }

                                float gw = GroupWidth(grp);
                                HitBoxes.Add(new KeyValuePair<RectangleF, ProviderGroup>(
                                    new RectangleF(x * scale, y * scale, gw * scale, rowH * scale), grp));
                                string grpTitle = grp.AccountCount > 1 ? (grp.Name + " ×" + grp.AccountCount) : grp.Name;
                                using (var b = new SolidBrush(grp.Color))
                                    g.DrawString(grpTitle, fHead, b, new RectangleF(x - 2, y, gw + 4, 15), sf);

                                float rx = x;
                                for (int ri = 0; ri < grp.Rings.Count; ri++)
                                {
                                    var r = grp.Rings[ri];
                                    float cx = rx + ColW / 2f;
                                    float cy = y + HeaderH + RingD / 2f;
                                    Color tint = (r.Pct != null && r.Pct.Value <= 20) ? Model.LowRed : r.Color;
                                    DrawArcRing(g, cx, cy, RingD, LineW, r.Pct, tint, 33);
                                    DrawIcon(g, r.Icon, cx, cy, 0.92f);

                                    float ty = y + HeaderH + RingD + 4;
                                    string pctText = !string.IsNullOrEmpty(r.ValueText) ? r.ValueText : (r.Pct == null ? "—" : ((int)Math.Round(r.Pct.Value)) + "%");
                                    using (var b = new SolidBrush(Color.White))
                                        g.DrawString(pctText, fPct, b, new RectangleF(rx - 2, ty, ColW + 4, 20), sf);
                                    ty += 20;
                                    using (var b = new SolidBrush(Color.FromArgb(158, 255, 255, 255)))
                                        g.DrawString(r.Label, fLabel, b, new RectangleF(rx - 2, ty, ColW + 4, 14), sf);
                                    ty += 14;
                                    using (var b = new SolidBrush(Color.FromArgb(107, 255, 255, 255)))
                                        g.DrawString(r.Sub ?? "", fSub, b, new RectangleF(rx - 2, ty, ColW + 4, 13), sf);

                                    rx += ColW + InnerGap;
                                }

                                x += gw + GroupGap;
                            }
                        }

                        y += rowH + RowSepGap;
                    }
                }
            }
            return bmp;
        }

        // 图标全部用线条画，不依赖系统字体里有没有这个符号
        static void DrawIcon(Graphics g, string icon, float cx, float cy, float iconScale)
        {
            var st = g.Save();
            g.TranslateTransform(cx, cy);
            g.ScaleTransform(iconScale, iconScale);
            using (var pen = new Pen(Color.White, 1.9f))
            using (var brush = new SolidBrush(Color.White))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                switch (icon)
                {
                    case "claude":   // 六角星号
                        for (int a = 0; a < 3; a++)
                        {
                            double ang = Math.PI / 2 + a * Math.PI / 3;
                            float dx = (float)(8 * Math.Cos(ang)), dy = (float)(8 * Math.Sin(ang));
                            g.DrawLine(pen, -dx, -dy, dx, dy);
                        }
                        break;
                    case "gemini":   // 四角闪光
                        using (var p = new GraphicsPath())
                        {
                            float R = 9, k = 1.1f;
                            p.AddBezier(0, -R, k, -k, k, -k, R, 0);
                            p.AddBezier(R, 0, k, k, k, k, 0, R);
                            p.AddBezier(0, R, -k, k, -k, k, -R, 0);
                            p.AddBezier(-R, 0, -k, -k, -k, -k, 0, -R);
                            p.CloseFigure();
                            g.FillPath(brush, p);
                        }
                        break;
                    case "ag3p":     // 双四角星（Antigravity 第三方模型独立额度）
                        using (var p = new GraphicsPath())
                        {
                            float R = 7.2f, k = 1.0f, ox = -2.0f, oy = 1.2f;
                            p.AddBezier(ox, oy - R, ox + k, oy - k, ox + k, oy - k, ox + R, oy);
                            p.AddBezier(ox + R, oy, ox + k, oy + k, ox + k, oy + k, ox, oy + R);
                            p.AddBezier(ox, oy + R, ox - k, oy + k, ox - k, oy + k, ox - R, oy);
                            p.AddBezier(ox - R, oy, ox - k, oy - k, ox - k, oy - k, ox, oy - R);
                            p.CloseFigure();
                            g.FillPath(brush, p);
                        }
                        using (var p2 = new GraphicsPath())
                        {
                            float R = 3.8f, k = 0.6f, ox = 5.4f, oy = -5.2f;
                            p2.AddBezier(ox, oy - R, ox + k, oy - k, ox + k, oy - k, ox + R, oy);
                            p2.AddBezier(ox + R, oy, ox + k, oy + k, ox + k, oy + k, ox, oy + R);
                            p2.AddBezier(ox, oy + R, ox - k, oy + k, ox - k, oy + k, ox - R, oy);
                            p2.AddBezier(ox - R, oy, ox - k, oy - k, ox - k, oy - k, ox, oy - R);
                            p2.CloseFigure();
                            g.FillPath(brush, p2);
                        }
                        break;
                    case "codex":    // </>
                        pen.Width = 1.7f;
                        g.DrawLines(pen, new[] { new PointF(-4.5f, -4.5f), new PointF(-9, 0), new PointF(-4.5f, 4.5f) });
                        g.DrawLines(pen, new[] { new PointF(4.5f, -4.5f), new PointF(9, 0), new PointF(4.5f, 4.5f) });
                        g.DrawLine(pen, 1.8f, -6, -1.8f, 6);
                        break;
                    case "bolt":     // 闪电（充电中）
                        g.FillPolygon(brush, new[] {
                            new PointF(1.8f, -9), new PointF(-5.5f, 1.2f), new PointF(-0.6f, 1.2f),
                            new PointF(-1.8f, 9), new PointF(5.5f, -1.2f), new PointF(0.6f, -1.2f) });
                        break;
                    case "cursor":   // 指针箭头
                        g.FillPolygon(brush, new[] {
                            new PointF(-5f, -7.5f), new PointF(6.5f, 1.5f), new PointF(0.5f, 2.2f),
                            new PointF(-2.5f, 7.5f) });
                        break;
                    case "windsurf": // 三道风线
                        pen.Width = 1.6f;
                        g.DrawLine(pen, -7.5f, -4f, 5.5f, -4f);
                        g.DrawLine(pen, -5.5f, 0f, 8.0f, 0f);
                        g.DrawLine(pen, -7.5f, 4f, 4.0f, 4f);
                        break;
                    case "grokbot":  // 原子轨道
                        pen.Width = 1.4f;
                        g.DrawEllipse(pen, -7.5f, -3.5f, 15, 7);
                        g.DrawEllipse(pen, -3.5f, -7.5f, 7, 15);
                        g.FillEllipse(brush, -2f, -2f, 4, 4);
                        break;
                    case "muse":
                    case "trae":
                    case "kimi":
                    case "minimax":
                    case "glm":
                    case "deepseek":
                    case "siliconflow":
                    case "workbuddy":
                    case "copilot":
                    case "openrouter":
                        // 统一圆润首字母 / 菱形芯片图标
                        pen.Width = 1.6f;
                        g.DrawPolygon(pen, new[] {
                            new PointF(0, -7.5f), new PointF(7.5f, 0), new PointF(0, 7.5f), new PointF(-7.5f, 0) });
                        g.FillEllipse(brush, -2.2f, -2.2f, 4.4f, 4.4f);
                        break;
                    default:         // 笔记本电脑
                        pen.Width = 1.6f;
                        using (var p = RoundRect(new RectangleF(-7.5f, -6.5f, 15, 10), 1.6f)) g.DrawPath(pen, p);
                        pen.Width = 1.9f;
                        g.DrawLine(pen, -10, 6, 10, 6);
                        break;
                }
            }
            g.Restore(st);
        }
    }
}
