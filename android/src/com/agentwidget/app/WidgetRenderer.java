package com.agentwidget.app;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import java.util.ArrayList;
import java.util.List;

/** 高分屏原生 Canvas 渲染器：与 Mac / Windows / iPhone 视觉统一（双模式：展开分组自动折行 & 紧凑嵌套双环） */
public class WidgetRenderer {

    private static List<List<DataStore.ProviderGroup>> splitRows(
            List<DataStore.ProviderGroup> groups, int maxUnits, boolean compact) {
        int total = 0;
        for (DataStore.ProviderGroup g : groups) total += compact ? 1 : Math.max(1, g.rings.size());
        List<List<DataStore.ProviderGroup>> out = new ArrayList<>();
        if (total <= maxUnits || groups.size() <= 1) {
            out.add(groups);
            return out;
        }
        int half = (total + 1) / 2;
        int bestIdx = 1, bestDiff = Integer.MAX_VALUE, acc = 0;
        for (int i = 0; i < groups.size() - 1; i++) {
            acc += compact ? 1 : Math.max(1, groups.get(i).rings.size());
            int diff = Math.abs(acc - half);
            if (diff < bestDiff) {
                bestDiff = diff;
                bestIdx = i + 1;
            }
        }
        out.add(new ArrayList<>(groups.subList(0, bestIdx)));
        out.add(new ArrayList<>(groups.subList(bestIdx, groups.size())));
        return out;
    }

    public static Bitmap render(Context ctx, List<DataStore.ProviderGroup> groups, boolean compact, int widthDp, int heightDp) {
        float density = Math.max(2.0f, ctx.getResources().getDisplayMetrics().density);
        int wDp = Math.max(220, widthDp);
        int hDp = Math.max(116, heightDp);

        int maxPerRow = (hDp >= 195) ? 5 : (compact ? 6 : 7);
        List<List<DataStore.ProviderGroup>> rows = splitRows(groups, maxPerRow, compact);
        boolean twoRows = rows.size() > 1;

        int maxUnits = 1;
        int maxGroups = 1;
        for (List<DataStore.ProviderGroup> row : rows) {
            int u = 0;
            for (DataStore.ProviderGroup g : row) u += compact ? 1 : Math.max(1, g.rings.size());
            maxUnits = Math.max(maxUnits, u);
            maxGroups = Math.max(maxGroups, row.size());
        }

        // 计算逻辑坐标尺寸，保证始终比例优雅不被拉扁
        float padX = 12f;
        float padY = twoRows ? 10f : 14f;
        float innerGap = 3f;
        float minGroupGap = compact ? 8f : 12f;

        float estInner = compact ? 0 : Math.max(0, maxUnits - maxGroups) * innerGap;
        float availW = wDp - padX * 2 - estInner - minGroupGap * Math.max(0, maxGroups - 1);
        float colW = Math.max(34f, Math.min(compact ? 66f : 62f, availW / maxUnits));

        float rowAvailH = (hDp - padY * 2 - (twoRows ? 10f : 0f)) / rows.size();
        float textBlockH = compact ? 42f : 56f;
        float ringD = Math.max(28f, Math.min(50f, Math.min(colW - 6f, rowAvailH - textBlockH)));

        float singleRowH = ringD + textBlockH;
        float logicalH = Math.max(hDp, padY * 2 + rows.size() * singleRowH + (twoRows ? 10f : 0f));
        float logicalW = wDp;

        int pxW = Math.round(logicalW * density);
        int pxH = Math.round(logicalH * density);
        Bitmap bmp = Bitmap.createBitmap(pxW, pxH, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(bmp);
        c.scale(density, density);

        // 圆角深色卡片底（与 Apple 电量小组件一致）
        Paint bgPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        bgPaint.setColor(Color.argb(242, 28, 28, 30));
        RectF bgRect = new RectF(0.5f, 0.5f, logicalW - 0.5f, logicalH - 0.5f);
        c.drawRoundRect(bgRect, 22f, 22f, bgPaint);

        Paint borderPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        borderPaint.setStyle(Paint.Style.STROKE);
        borderPaint.setStrokeWidth(0.8f);
        borderPaint.setColor(Color.argb(26, 255, 255, 255));
        c.drawRoundRect(bgRect, 22f, 22f, borderPaint);

        Paint pHead = textPaint(10f, Typeface.DEFAULT_BOLD);
        Paint pPct = textPaint(colW < 46f ? 12.5f : 14.5f, Typeface.DEFAULT_BOLD);
        Paint pLabel = textPaint(9.5f, Typeface.DEFAULT);
        Paint pSub = textPaint(8.5f, Typeface.DEFAULT);

        Paint sepPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        sepPaint.setColor(Color.argb(24, 255, 255, 255));
        sepPaint.setStrokeWidth(0.7f);

        float totalContentH = rows.size() * singleRowH + (twoRows ? 10f : 0f);
        float y = (logicalH - totalContentH) / 2f;

        for (int rIdx = 0; rIdx < rows.size(); rIdx++) {
            if (rIdx > 0) {
                float sepY = y - 5f;
                c.drawLine(padX, sepY, logicalW - padX, sepY, sepPaint);
            }

            List<DataStore.ProviderGroup> row = rows.get(rIdx);
            int rowUnits = 0;
            int rowInnerGaps = 0;
            for (DataStore.ProviderGroup g : row) {
                int u = compact ? 1 : Math.max(1, g.rings.size());
                rowUnits += u;
                if (!compact && u > 1) rowInnerGaps += (u - 1);
            }

            float contentW = rowUnits * colW + rowInnerGaps * innerGap + Math.max(0, row.size() - 1) * minGroupGap;
            float extra = Math.max(0f, (logicalW - padX * 2) - contentW);
            float groupGap = minGroupGap + (row.size() > 1 ? Math.min(18f, extra / (row.size() + 1)) : 0f);
            float finalRowW = rowUnits * colW + rowInnerGaps * innerGap + Math.max(0, row.size() - 1) * groupGap;
            float x = (logicalW - finalRowW) / 2f;

            if (compact) {
                for (int gi = 0; gi < row.size(); gi++) {
                    DataStore.ProviderGroup grp = row.get(gi);
                    if (gi > 0 && row.get(gi - 1).isDevice) {
                        float sepX = x - groupGap / 2f;
                        c.drawLine(sepX, y + 6f, sepX, y + singleRowH - 6f, sepPaint);
                    }

                    float cx = x + colW / 2f;
                    float cy = y + ringD / 2f;
                    DataStore.RingItem p1 = grp.rings.isEmpty() ? null : grp.rings.get(0);
                    DataStore.RingItem p2 = grp.rings.size() >= 2 ? grp.rings.get(1) : null;

                    if (p2 != null) {
                        float outerW = Math.max(3.8f, ringD * 0.105f);
                        float innerW = Math.max(3.0f, ringD * 0.080f);
                        float innerD = ringD - outerW - innerW - Math.max(3.5f, ringD * 0.085f);
                        int oCol = (p1 != null && p1.pct != null && p1.pct <= 20.0) ? DataStore.COLOR_RED : grp.color;
                        int iBase = Color.argb(178, Color.red(grp.color), Color.green(grp.color), Color.blue(grp.color));
                        int iCol = (p2.pct != null && p2.pct <= 20.0) ? DataStore.COLOR_RED : iBase;

                        drawArcRing(c, cx, cy, ringD, outerW, p1 != null ? p1.pct : null, oCol, 32);
                        drawArcRing(c, cx, cy, innerD, innerW, p2.pct, iCol, 24);
                        drawVectorIcon(c, grp.icon, cx, cy, ringD * 0.145f);
                    } else {
                        float lw = Math.max(4.0f, ringD * 0.11f);
                        int col = (p1 != null && p1.pct != null && p1.pct <= 20.0) ? DataStore.COLOR_RED : grp.color;
                        drawArcRing(c, cx, cy, ringD, lw, p1 != null ? p1.pct : null, col, 34);
                        drawVectorIcon(c, grp.icon, cx, cy, ringD * 0.19f);
                    }

                    float ty = y + ringD + 14f;
                    pPct.setColor(Color.WHITE);
                    String pctTxt = (p1 == null) ? "—" : ((p1.valueText != null && !p1.valueText.isEmpty()) ? p1.valueText : (p1.pct == null ? "—" : (Math.round(p1.pct) + "%")));
                    c.drawText(pctTxt, cx, ty, pPct);

                    ty += 12.5f;
                    pHead.setColor(grp.color);
                    String grpLabel = grp.accountCount > 1 ? (grp.name + " ×" + grp.accountCount) : grp.name;
                    c.drawText(grpLabel, cx, ty, pHead);

                    ty += 11.5f;
                    String subTxt = grp.isDevice ? (p1 != null ? p1.label : I18n.t("电量", "Battery")) : (p1 != null ? p1.sub : "");
                    boolean subLow = false;
                    if (!grp.isDevice && p2 != null) {
                        subTxt = p2.label + (I18n.ZH ? "" : " ") + (p2.pct == null ? "—" : (Math.round(p2.pct) + "%"));
                        subLow = p2.pct != null && p2.pct <= 20.0;
                    }
                    pSub.setColor(subLow ? DataStore.COLOR_RED : Color.argb(128, 255, 255, 255));
                    c.drawText(subTxt, cx, ty, pSub);

                    x += colW + groupGap;
                }
            } else {
                for (int gi = 0; gi < row.size(); gi++) {
                    DataStore.ProviderGroup grp = row.get(gi);
                    if (gi > 0) {
                        float sepX = x - groupGap / 2f;
                        c.drawLine(sepX, y + 12f, sepX, y + singleRowH - 6f, sepPaint);
                    }

                    int n = Math.max(1, grp.rings.size());
                    float gw = n * colW + (n - 1) * innerGap;
                    pHead.setColor(grp.color);
                    String grpHead = grp.accountCount > 1 ? (grp.name + " ×" + grp.accountCount) : grp.name;
                    c.drawText(grpHead, x + gw / 2f, y + 10f, pHead);

                    float rx = x;
                    float ringTop = y + 15f;
                    float lw = Math.max(4.0f, ringD * 0.11f);

                    for (int ri = 0; ri < grp.rings.size(); ri++) {
                        DataStore.RingItem r = grp.rings.get(ri);
                        float cx = rx + colW / 2f;
                        float cy = ringTop + ringD / 2f;
                        int tint = (r.pct != null && r.pct <= 20.0) ? DataStore.COLOR_RED : r.color;
                        drawArcRing(c, cx, cy, ringD, lw, r.pct, tint, 34);
                        drawVectorIcon(c, r.icon, cx, cy, ringD * 0.185f);

                        float ty = ringTop + ringD + 14f;
                        pPct.setColor(Color.WHITE);
                        String vTxt = (r.valueText != null && !r.valueText.isEmpty()) ? r.valueText : (r.pct == null ? "—" : (Math.round(r.pct) + "%"));
                        c.drawText(vTxt, cx, ty, pPct);

                        ty += 12f;
                        pLabel.setColor(Color.argb(160, 255, 255, 255));
                        c.drawText(r.label, cx, ty, pLabel);

                        ty += 10.5f;
                        pSub.setColor(Color.argb(110, 255, 255, 255));
                        String cd = colW < 46f ? r.sub.replace("后", "") : r.sub;
                        c.drawText(cd, cx, ty, pSub);

                        rx += colW + innerGap;
                    }
                    x += gw + groupGap;
                }
            }

            y += singleRowH + 10f;
        }

        return bmp;
    }

    private static Paint textPaint(float size, Typeface tf) {
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setTextSize(size);
        p.setTypeface(tf);
        p.setTextAlign(Paint.Align.CENTER);
        return p;
    }

    private static void drawArcRing(Canvas c, float cx, float cy, float diam, float lw, Double pct, int color, int trackAlpha) {
        float rad = (diam - lw) / 2f;
        RectF oval = new RectF(cx - rad, cy - rad, cx + rad, cy + rad);

        Paint track = new Paint(Paint.ANTI_ALIAS_FLAG);
        track.setStyle(Paint.Style.STROKE);
        track.setStrokeWidth(lw);
        track.setColor(Color.argb(trackAlpha, 255, 255, 255));
        c.drawOval(oval, track);

        if (pct != null && pct > 0.2) {
            Paint arc = new Paint(Paint.ANTI_ALIAS_FLAG);
            arc.setStyle(Paint.Style.STROKE);
            arc.setStrokeWidth(lw);
            arc.setStrokeCap(Paint.Cap.ROUND);
            arc.setColor(color);
            float sweep = (float) Math.min(359.9, 360.0 * pct / 100.0);
            c.drawArc(oval, -90f, sweep, false, arc);
        }
    }

    private static void drawVectorIcon(Canvas c, String icon, float cx, float cy, float r) {
        Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
        stroke.setStyle(Paint.Style.STROKE);
        stroke.setStrokeCap(Paint.Cap.ROUND);
        stroke.setStrokeJoin(Paint.Join.ROUND);
        stroke.setColor(Color.WHITE);
        stroke.setStrokeWidth(Math.max(1.4f, r * 0.22f));

        Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        fill.setStyle(Paint.Style.FILL);
        fill.setColor(Color.WHITE);

        if ("claude".equals(icon)) {
            for (int i = 0; i < 3; i++) {
                double a = Math.PI / 2.0 + i * Math.PI / 3.0;
                float dx = (float) (r * 0.92 * Math.cos(a));
                float dy = (float) (r * 0.92 * Math.sin(a));
                c.drawLine(cx - dx, cy - dy, cx + dx, cy + dy, stroke);
            }
        } else if ("gemini".equals(icon)) {
            Path p = new Path();
            float k = r * 0.14f;
            p.moveTo(cx, cy - r);
            p.quadTo(cx + k, cy - k, cx + r, cy);
            p.quadTo(cx + k, cy + k, cx, cy + r);
            p.quadTo(cx - k, cy + k, cx - r, cy);
            p.quadTo(cx - k, cy - k, cx, cy - r);
            p.close();
            c.drawPath(p, fill);
        } else if ("ag3p".equals(icon)) {
            // 双四角星（Antigravity 第三方模型独立额度）
            Path p = new Path();
            float r1 = r * 0.78f, k1 = r1 * 0.14f, ox = cx - r * 0.22f, oy = cy + r * 0.14f;
            p.moveTo(ox, oy - r1);
            p.quadTo(ox + k1, oy - k1, ox + r1, oy);
            p.quadTo(ox + k1, oy + k1, ox, oy + r1);
            p.quadTo(ox - k1, oy + k1, ox - r1, oy);
            p.quadTo(ox - k1, oy - k1, ox, oy - r1);
            p.close();
            c.drawPath(p, fill);

            Path p2 = new Path();
            float r2 = r * 0.42f, k2 = r2 * 0.16f, ox2 = cx + r * 0.54f, oy2 = cy - r * 0.52f;
            p2.moveTo(ox2, oy2 - r2);
            p2.quadTo(ox2 + k2, oy2 - k2, ox2 + r2, oy2);
            p2.quadTo(ox2 + k2, oy2 + k2, ox2, oy2 + r2);
            p2.quadTo(ox2 - k2, oy2 + k2, ox2 - r2, oy2);
            p2.quadTo(ox2 - k2, oy2 - k2, ox2, oy2 - r2);
            p2.close();
            c.drawPath(p2, fill);
        } else if ("codex".equals(icon)) {
            Path p = new Path();
            p.moveTo(cx - r * 0.48f, cy - r * 0.50f);
            p.lineTo(cx - r * 0.98f, cy);
            p.lineTo(cx - r * 0.48f, cy + r * 0.50f);
            p.moveTo(cx + r * 0.48f, cy - r * 0.50f);
            p.lineTo(cx + r * 0.98f, cy);
            p.lineTo(cx + r * 0.48f, cy + r * 0.50f);
            c.drawPath(p, stroke);
            c.drawLine(cx + r * 0.20f, cy - r * 0.65f, cx - r * 0.20f, cy + r * 0.65f, stroke);
        } else if ("bolt".equals(icon)) {
            Path p = new Path();
            p.moveTo(cx + r * 0.18f, cy - r);
            p.lineTo(cx - r * 0.60f, cy + r * 0.12f);
            p.lineTo(cx - r * 0.06f, cy + r * 0.12f);
            p.lineTo(cx - r * 0.18f, cy + r);
            p.lineTo(cx + r * 0.60f, cy - r * 0.12f);
            p.lineTo(cx + r * 0.06f, cy - r * 0.12f);
            p.close();
            c.drawPath(p, fill);
        } else if ("cursor".equals(icon)) {
            Path p = new Path();
            p.moveTo(cx - r * 0.55f, cy - r * 0.82f);
            p.lineTo(cx + r * 0.72f, cy + r * 0.16f);
            p.lineTo(cx + r * 0.06f, cy + r * 0.24f);
            p.lineTo(cx - r * 0.28f, cy + r * 0.82f);
            p.close();
            c.drawPath(p, fill);
        } else if ("windsurf".equals(icon)) {
            c.drawLine(cx - r * 0.80f, cy - r * 0.45f, cx + r * 0.60f, cy - r * 0.45f, stroke);
            c.drawLine(cx - r * 0.60f, cy, cx + r * 0.85f, cy, stroke);
            c.drawLine(cx - r * 0.80f, cy + r * 0.45f, cx + r * 0.45f, cy + r * 0.45f, stroke);
        } else if ("grokbot".equals(icon)) {
            c.drawOval(new RectF(cx - r * 0.85f, cy - r * 0.40f, cx + r * 0.85f, cy + r * 0.40f), stroke);
            c.drawOval(new RectF(cx - r * 0.40f, cy - r * 0.85f, cx + r * 0.40f, cy + r * 0.85f), stroke);
            c.drawCircle(cx, cy, r * 0.22f, fill);
        } else if ("phone".equals(icon)) {
            // 手机图标
            RectF phone = new RectF(cx - r * 0.58f, cy - r * 0.92f, cx + r * 0.58f, cy + r * 0.92f);
            c.drawRoundRect(phone, r * 0.22f, r * 0.22f, stroke);
            c.drawLine(cx - r * 0.22f, cy + r * 0.62f, cx + r * 0.22f, cy + r * 0.62f, stroke);
        } else {
            // 扩展平台菱形芯片图标
            Path p = new Path();
            p.moveTo(cx, cy - r * 0.85f);
            p.lineTo(cx + r * 0.85f, cy);
            p.lineTo(cx, cy + r * 0.85f);
            p.lineTo(cx - r * 0.85f, cy);
            p.close();
            c.drawPath(p, stroke);
            c.drawCircle(cx, cy, r * 0.22f, fill);
        }
    }
}
