// 7 个网页登录窗口注入 WKWebView 的 8 段 JavaScript 脚本（从 MuseLogin.swift 原样搬出，一字未改）。
enum WebQuotaScripts {
    // WorkBuddy（腾讯 · CodeBuddy）页面积分扫描
    static let workBuddyScanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetWB.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) || '';
      if (!txt || txt.length < 20) return;

      // 匹配「剩余积分 1234 / 5000」「1,234 / 5,000 Credits」「已用 120 / 1000 积分」等页面展示
      var rem = null, tot = null, pct = null;
      var m1 = txt.match(/(?:剩余|可用|Remaining)[^\d\n]{0,12}([\d,]+(?:\.\d+)?)\s*[/／]\s*([\d,]+(?:\.\d+)?)/i);
      if (m1) {
        rem = parseFloat(m1[1].replace(/,/g, ''));
        tot = parseFloat(m1[2].replace(/,/g, ''));
      }
      if (rem === null) {
        var m2 = txt.match(/(?:已使用|已用|Used)[^\d\n]{0,12}([\d,]+(?:\.\d+)?)\s*[/／]\s*([\d,]+(?:\.\d+)?)/i);
        if (m2) {
          var u = parseFloat(m2[1].replace(/,/g, ''));
          tot = parseFloat(m2[2].replace(/,/g, ''));
          if (!isNaN(u) && !isNaN(tot) && tot > 0) rem = Math.max(0, tot - u);
        }
      }
      if (rem === null) {
        var m3 = txt.match(/(?:剩余积分|可用积分|Credits?\s*remaining|剩余\s*Credits?)[^\d\n]{0,10}([\d,]+(?:\.\d+)?)/i);
        if (m3) rem = parseFloat(m3[1].replace(/,/g, ''));
      }
      if (rem === null) {
        var m4 = txt.match(/([\d,]+(?:\.\d+)?)\s*(?:积分|Credits?)\s*[/／]\s*([\d,]+(?:\.\d+)?)/i);
        if (m4) {
          rem = parseFloat(m4[1].replace(/,/g, ''));
          tot = parseFloat(m4[2].replace(/,/g, ''));
        }
      }
      var mp = txt.match(/(?:已用|已使用)\s*(\d{1,3})\s*%/i) || txt.match(/(\d{1,3})\s*%\s*(?:used|已用)/i);
      if (mp) {
        var up = parseInt(mp[1], 10);
        if (!isNaN(up) && up >= 0 && up <= 100) pct = 100 - up;
      }
      if (rem !== null || pct !== null) {
        post('credits', { remaining: rem, total: tot, remaining_pct: pct, url: location.href });
      }
    })();
    """#

    // GrokBot（xAI · grok.com/dashboard）页面额度扫描
    static let grokBotScanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetGB.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) || '';
      if (!txt || txt.length < 20) return;

      var usedPct = null, remPct = null, bal = null, plan = '';
      var mUsed = txt.match(/(\d{1,3}(?:\.\d+)?)\s*%\s*(?:used|of\s+weekly|已用|已使用)/i)
        || txt.match(/(?:已用|已使用|Weekly\s+usage[^\d\n]{0,16})\s*(\d{1,3}(?:\.\d+)?)\s*%/i);
      if (mUsed) {
        var u = parseFloat(mUsed[1]);
        if (!isNaN(u) && u >= 0 && u <= 100) { usedPct = u; remPct = Math.max(0, 100 - u); }
      }
      var mRem = txt.match(/(\d{1,3}(?:\.\d+)?)\s*%\s*(?:remaining|left|剩余)/i)
        || txt.match(/(?:剩余|Remaining)[^\d\n]{0,10}(\d{1,3}(?:\.\d+)?)\s*%/i);
      if (mRem && remPct === null) {
        var r = parseFloat(mRem[1]);
        if (!isNaN(r) && r >= 0 && r <= 100) { remPct = r; usedPct = Math.max(0, 100 - r); }
      }
      var mBal = txt.match(/(?:Additional\s+Usage|Credits?|Balance|余额)[^\$\d\n]{0,20}\$\s*([\d,]+(?:\.\d+)?)/i);
      if (mBal) {
        var b = parseFloat(mBal[1].replace(/,/g, ''));
        if (!isNaN(b)) bal = b;
      }
      var mTier = txt.match(/\b(Ultra|Super|Premium|Plus)\b/i);
      if (mTier) plan = 'Grok ' + mTier[1];

      if (usedPct !== null || remPct !== null || bal !== null) {
        post('grok_usage', { used_pct: usedPct, remaining_pct: remPct, balance: bal, plan: plan, url: location.href });
      }
    })();
    """#

    // Gemini App（gemini.google.com/usage）页面 5h/周额度扫描
    static let geminiAppScanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetGA.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      if (location.host.indexOf('accounts.google.') >= 0) { post('ga_signed_out', {}); return; }
      var txt = (document.body && document.body.innerText) || '';
      var cur = txt.search(/Current usage|当前用量|目前用量/i);
      var wk = txt.search(/Weekly limit|每周限额|每周上限/i);
      if (cur < 0 && wk < 0) return;
      var s5 = cur >= 0 ? txt.slice(cur, (wk > cur) ? wk : cur + 240) : '';
      var sw = wk >= 0 ? txt.slice(wk, (cur > wk) ? cur : wk + 240) : '';
      function pct(s) {
        var m = s.match(/(\d{1,3}(?:\.\d+)?)\s*%\s*(?:used|已使用|已用)/i) || s.match(/(?:已使用|已用)\s*(\d{1,3}(?:\.\d+)?)\s*%/);
        if (!m) return null;
        var v = parseFloat(m[1]);
        return (isNaN(v) || v < 0 || v > 100) ? null : v;
      }
      var MONTHS = ['jan','feb','mar','apr','may','jun','jul','aug','sep','oct','nov','dec'];
      var DAYS = ['sun','mon','tue','wed','thu','fri','sat'];
      function when(t) {
        var now = new Date();
        var mIn = t.match(/^in\s+(\d+)\s*(minute|min|hour|hr|day)s?/i);
        if (mIn) {
          var u = mIn[2].toLowerCase();
          var ms = u.charAt(0) === 'm' ? 60000 : (u.charAt(0) === 'h' ? 3600000 : 86400000);
          return Math.round((now.getTime() + parseInt(mIn[1], 10) * ms) / 1000);
        }
        var mt = t.match(/(\d{1,2})(?::(\d{2}))?\s*([AP]\.?M\.?)/i) || t.match(/(\d{1,2}):(\d{2})/);
        if (!mt) return null;
        var h = parseInt(mt[1], 10), mi = mt[2] ? parseInt(mt[2], 10) : 0;
        var ap = (mt[3] || '').replace(/\./g, '').toUpperCase();
        if (ap === 'PM' && h < 12) h += 12;
        if (ap === 'AM' && h === 12) h = 0;
        var d = new Date(now.getFullYear(), now.getMonth(), now.getDate(), h, mi, 0);
        var md = t.match(/\b([A-Za-z]{3,9})\.?\s+(\d{1,2})\b/);
        var mo = md ? MONTHS.indexOf(md[1].slice(0, 3).toLowerCase()) : -1;
        var wd = t.match(/\b(Sun|Mon|Tue|Wed|Thu|Fri|Sat)[a-z]*\b/i);
        if (mo >= 0) {
          d = new Date(now.getFullYear(), mo, parseInt(md[2], 10), h, mi, 0);
          if (d.getTime() < now.getTime() - 86400000) d.setFullYear(d.getFullYear() + 1);
        } else if (/tomorrow/i.test(t)) {
          d.setDate(d.getDate() + 1);
        } else if (wd) {
          var target = DAYS.indexOf(wd[1].slice(0, 3).toLowerCase());
          var add = (target - now.getDay() + 7) % 7;
          d.setDate(d.getDate() + add);
          if (d.getTime() < now.getTime()) d.setDate(d.getDate() + 7);
        } else if (d.getTime() < now.getTime()) {
          d.setDate(d.getDate() + 1);
        }
        return Math.round(d.getTime() / 1000);
      }
      function reset(s) {
        var m = s.match(/Resets\s+([^\n]+)/i);
        return m ? when(m[1].trim()) : null;
      }
      var p5 = pct(s5), pw = pct(sw);
      if (p5 === null && pw === null) return;
      var plan = '';
      var mPlan = txt.match(/Google AI (Ultra|Pro|Plus)\b/);
      if (/Get \d+x more usage with AI Plus/i.test(txt)) plan = 'Gemini · Free';
      else if (mPlan && !/Upgrade|Get \d+x/i.test(txt.slice(Math.max(0, mPlan.index - 40), mPlan.index + 40))) plan = 'Gemini · AI ' + mPlan[1];
      post('ga_usage', { five_used: p5, five_reset: reset(s5), week_used: pw, week_reset: reset(sw), plan: plan });
    })();
    """#

    // Cursor（/api/usage-summary + Dashboard DOM 兜底）
    static let cursorFetchSummaryJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetCursor.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      fetch('/api/usage-summary', { method: 'GET', credentials: 'include', cache: 'no-store', headers: { 'Accept': 'application/json' } })
        .then(function(r) {
          if (!r.ok) { post('unauth', { status: r.status }); return null; }
          return r.json();
        })
        .then(function(d) {
          if (d && typeof d === 'object' && (d.individualUsage || d.membershipType || d.billingCycleEnd)) {
            post('cursor_summary', d);
          } else {
            // 兜底：从 Dashboard 文本扫描百分比
            var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
            var mUsed = txt.match(/(\d+(?:\.\d+)?)\s*%\s*(?:used|of\s+included|已用)/i) ||
                        txt.match(/(?:Included\s+Usage|Plan\s+Usage|已用)[^\d\n]{0,20}(\d+(?:\.\d+)?)\s*%/i);
            if (mUsed) {
              var u = parseFloat(mUsed[1]);
              if (!isNaN(u) && u >= 0 && u <= 100) {
                post('cursor_dom', { used_pct: u });
              }
            }
          }
        })
        .catch(function() {});
    })();
    """#

    // Windsurf（windsurf.com/subscription/usage）页面日/周额度扫描
    static let windsurfScanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetWS.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
      if (!txt || txt.length < 20) return;

      var dayUsed = null, weekUsed = null, genUsed = null, bal = null, plan = '';
      var mDay = txt.match(/Daily(?:\s+Quota|\s+Usage|\s+Limit)?[^\d%\n]{0,30}(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining)?/i);
      if (mDay) {
        var v = parseFloat(mDay[1]);
        if (!isNaN(v) && v >= 0 && v <= 100) {
          var isRem = mDay[2] && /left|remaining/i.test(mDay[2]);
          dayUsed = isRem ? (100 - v) : v;
        }
      }
      var mWk = txt.match(/Weekly(?:\s+Quota|\s+Usage|\s+Limit)?[^\d%\n]{0,30}(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining)?/i);
      if (mWk) {
        var w = parseFloat(mWk[1]);
        if (!isNaN(w) && w >= 0 && w <= 100) {
          var isRemW = mWk[2] && /left|remaining/i.test(mWk[2]);
          weekUsed = isRemW ? (100 - w) : w;
        }
      }
      if (dayUsed === null && weekUsed === null) {
        var mPct = txt.match(/(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining)/i);
        if (mPct) {
          var g = parseFloat(mPct[1]);
          if (!isNaN(g) && g >= 0 && g <= 100) {
            genUsed = /left|remaining/i.test(mPct[2]) ? (100 - g) : g;
          }
        }
        var mCr = txt.match(/(\d[\d,]*)\s*\/\s*(\d[\d,]*)\s*(?:prompt|flow|user)?\s*credits?/i);
        if (mCr && genUsed === null) {
          var a = parseFloat(mCr[1].replace(/,/g, '')), b = parseFloat(mCr[2].replace(/,/g, ''));
          if (b > 0 && a <= b) genUsed = Math.max(0, Math.min(100, a / b * 100));
        }
      }
      var mBal = txt.match(/(?:Extra\s+Usage|Add-on|Balance|Flex\s+Credits)[^\$\d\n]{0,20}\$\s*([\d,]+(?:\.\d+)?)/i);
      if (mBal) {
        var bv = parseFloat(mBal[1].replace(/,/g, ''));
        if (!isNaN(bv)) bal = bv;
      }
      var mPlan = txt.match(/\b(Max|Teams|Enterprise|Pro|Free)\b(?:\s+Plan)?/i);
      if (mPlan) plan = 'Windsurf ' + mPlan[1];

      if (dayUsed !== null || weekUsed !== null || genUsed !== null || bal !== null) {
        post('ws_usage', { day_used: dayUsed, week_used: weekUsed, gen_used: genUsed, balance: bal, plan: plan, url: location.href });
      }
    })();
    """#

    // Trae（trae.ai / trae.cn）页面月额与快速请求扫描
    static let traeScanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetTrae.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
      if (!txt || txt.length < 20) return;

      var usedPct = null, remReq = null, totReq = null, bal = null, plan = '';
      // 1. 美元额度（如 $12.50 / $20 或 $7.50 remaining）
      var mUsdPair = txt.match(/\$\s*([\d,]+(?:\.\d+)?)\s*\/\s*\$\s*([\d,]+(?:\.\d+)?)/);
      if (mUsdPair) {
        var u = parseFloat(mUsdPair[1].replace(/,/g, '')), l = parseFloat(mUsdPair[2].replace(/,/g, ''));
        if (l > 0 && u <= l * 1.5) {
          usedPct = Math.max(0, Math.min(100, u / l * 100));
          bal = Math.max(0, l - u);
        }
      }
      // 2. Fast Requests（如 120 / 600 Fast Requests 或 剩余 480 次）
      var mReqPair = txt.match(/(?:Fast\s+Requests?|快速请求|月度请求)[^\d\n]{0,24}(\d[\d,]*)\s*\/\s*(\d[\d,]*)/i) ||
                     txt.match(/(\d[\d,]*)\s*\/\s*(\d[\d,]*)\s*(?:Fast\s+Requests?|快速请求)/i);
      if (mReqPair) {
        var a = parseFloat(mReqPair[1].replace(/,/g, '')), b = parseFloat(mReqPair[2].replace(/,/g, ''));
        if (b > 0 && a <= b) {
          totReq = b;
          remReq = /剩余|remaining|left/i.test(mReqPair[0]) ? a : (b - a);
          if (usedPct === null) usedPct = Math.max(0, Math.min(100, (b - remReq) / b * 100));
        }
      }
      // 3. 通用百分比
      if (usedPct === null) {
        var mPct = txt.match(/(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining|已用|剩余)/i) ||
                   txt.match(/(?:已用|已消耗|剩余)[^\d\n]{0,12}(\d+(?:\.\d+)?)\s*%/i);
        if (mPct) {
          var pv = parseFloat(mPct[1]);
          if (!isNaN(pv) && pv >= 0 && pv <= 100) {
            var isRem = /left|remaining|剩余/i.test(mPct[0]);
            usedPct = isRem ? (100 - pv) : pv;
          }
        }
      }
      var mPlan = txt.match(/\b(Ultra|Pro\+|Pro|Free)\b/i);
      if (mPlan) plan = 'Trae ' + mPlan[1];

      if (usedPct !== null || remReq !== null || bal !== null) {
        post('trae_usage', { used_pct: usedPct, rem_req: remReq, tot_req: totReq, balance: bal, plan: plan, url: location.href });
      }
    })();
    """#

    // Muse（muse.ai）登录态与令牌检测
    static let museCheckAuthJS = #"""
    (function() {
      if (location.hostname !== 'muse.ai') return;
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetMuse.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      fetch('/api/auth/check', { method: 'POST', credentials: 'include', cache: 'no-store' })
        .then(function(r) {
          if (!r.ok) { post('auth_state', { authenticated: false, status: r.status }); return null; }
          return r.text().then(function(txt) { return { status: r.status, txt: txt }; });
        })
        .then(function(res) {
          if (!res) return;
          var d = null;
          try { d = JSON.parse(res.txt); } catch (e) {}
          if (d && typeof d.access_token === 'string' && d.access_token.length > 16) {
            post('token', { access_token: d.access_token, src: '/api/auth/check' });
          } else {
            post('auth_state', { authenticated: true, status: res.status });
          }
        })
        .catch(function(e) { post('js_err', { msg: String(e) }); });
    })();
    """#

    // Muse（muse.ai/subscriptions）订阅数据与 DOM 兜底扫描
    static let museScanSubPageJS = #"""
    (function() {
      if (location.hostname !== 'muse.ai') return;
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetMuse.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      function hasUsageFields(u) {
        return !!u && typeof u === 'object' && !Array.isArray(u) &&
          ('percent_used' in u || 'percentUsed' in u || 'quota_status' in u || 'quotaStatus' in u ||
           u.state === 'METERED' || u.state === 'UNLIMITED');
      }
      function findSub(obj, depth) {
        if (!obj || typeof obj !== 'object' || depth > 9) return null;
        if (obj.usage && hasUsageFields(obj.usage)) return obj;
        if (hasUsageFields(obj) && ('resets_at' in obj || 'resetsAt' in obj || 'quota_status' in obj || 'quotaStatus' in obj)) return { usage: obj };
        if (Array.isArray(obj)) {
          for (var i = 0; i < obj.length; i++) { var r = findSub(obj[i], depth + 1); if (r) return r; }
        } else {
          var ks = Object.keys(obj);
          for (var j = 0; j < ks.length; j++) { var r2 = findSub(obj[ks[j]], depth + 1); if (r2) return r2; }
        }
        return null;
      }
      function extractText(text, src) {
        if (!text || typeof text !== 'string' || text.length > 400000) return false;
        if (text.indexOf('percent_used') === -1 && text.indexOf('percentUsed') === -1 &&
            text.indexOf('quota_status') === -1 && text.indexOf('quotaStatus') === -1) return false;
        var arr = [text];
        if (text.indexOf('\\"') !== -1) arr.push(text.replace(/\\"/g, '"'));
        for (var c = 0; c < arr.length; c++) {
          var lines = arr[c].split('\n');
          for (var i = 0; i < lines.length; i++) {
            var ln = lines[i];
            if (ln.indexOf('percent_used') === -1 && ln.indexOf('percentUsed') === -1 &&
                ln.indexOf('quota_status') === -1 && ln.indexOf('quotaStatus') === -1) continue;
            var col = ln.indexOf(':');
            var body = (col > 0 && col < 12) ? ln.slice(col + 1) : ln;
            try {
              var hit = findSub(JSON.parse(body), 0);
              if (hit) { post('subscription', { sub: hit, src: src }); return true; }
            } catch (e) {}
            var m = ln.match(/\{[^{}]*"(?:percent_used|percentUsed|quota_status|quotaStatus)"[^{}]*\}/);
            if (m) {
              try {
                var u = JSON.parse(m[0]);
                if (hasUsageFields(u)) { post('subscription', { sub: { usage: u }, src: src }); return true; }
              } catch (e) {}
            }
          }
        }
        return false;
      }
      if (Array.isArray(window.__next_f)) {
        for (var i = 0; i < window.__next_f.length; i++) {
          var item = window.__next_f[i];
          if (Array.isArray(item) && typeof item[1] === 'string' && extractText(item[1], 'next_f')) return;
        }
      }
      var scripts = document.querySelectorAll('script');
      for (var j = 0; j < scripts.length; j++) {
        if (extractText(scripts[j].textContent || '', 'script')) return;
      }
      if (location.pathname.indexOf('/subscriptions') === 0) {
        var txt = (document.body && document.body.innerText) || '';
        var m = txt.match(/(\d{1,3})\s*%\s*(?:used|已用|已使用)/i) || txt.match(/(?:已用|已使用)\s*(\d{1,3})\s*%/i);
        if (m) {
          var n = parseInt(m[1], 10);
          if (!isNaN(n) && n >= 0 && n <= 100) {
            post('subscription', { sub: { usage: { state: 'METERED', percent_used: n } }, src: 'dom' });
          }
        }
      }
    })();
    """#
}
