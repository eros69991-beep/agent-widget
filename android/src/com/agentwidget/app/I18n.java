package com.agentwidget.app;

import java.util.Locale;

/** 界面语言：手机语言是中文就显示中文，否则显示英文。 */
public final class I18n {
    public static final boolean ZH = "zh".equals(Locale.getDefault().getLanguage());

    private I18n() {}

    public static String t(String zh, String en) {
        return ZH ? zh : en;
    }
}
