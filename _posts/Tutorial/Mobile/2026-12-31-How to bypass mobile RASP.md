---
layout: post
title: "How to bypass mobile RASP"
date: 2026-12-31
category: "Tutorial｜Mobile"
tags: []
draft: false
toc: true
comments: true
published: true
---

# How to bypass mobile RASP

以下是工作中遇到的一些 app 本身的保護，以及可能繞過的方法
<!-- more -->

## 什麼是 RASP

RASP（Runtime Application Self-Protection）是一種內嵌在 App 內部的安全機制，在 runtime 持續監控並阻擋異常行為，與傳統的「啟動時檢查一次」不同，RASP 是持續性的防護

常見的 RASP 偵測項目：

| 偵測層級 | 說明 |
|---|---|
| Root / Jailbreak 偵測 | 檢查 su binary、Magisk 檔案、掛載點 |
| 裝置完整性 | 檢查 bootloader 狀態、verified boot、Play Integrity |
| SSL Pinning | 驗證伺服器憑證是否為預期的憑證 |
| MITM 偵測 | 將連線憑證資訊送回伺服器端驗證 |
| Hooking 框架偵測 | 偵測 Frida、Xposed、LSPosed 等注入工具 |
| Debugger 偵測 | 偵測 ptrace attach、JDWP debugger |
| 模擬器偵測 | 檢查是否運行在 emulator 上 |

---

## 案例：App1（Android）

### 環境
* 裝置：Google Pixel 7a（Android 17）
* Root：Magisk v31.0（Zygisk 已啟用）
* Proxy：Burp Suite（透過 `adb reverse` USB 轉發）
* 系統級 CA 憑證已安裝（MagiskTrustUserCerts 模組）

### 遇到的現象

在已 root 的裝置上開啟該 App，出現「網路錯誤」無法使用。將流量導入 Burp Suite 後，發現 API request 被伺服器以 **HTTP 403** 拒絕，回應內容為通用錯誤訊息

### 分析過程

#### Step 1：排除 Proxy 設定問題

首先確認手機的 proxy 設定是否正確：
* 使用 `adb reverse tcp:8080 tcp:8080` 建立 USB 反向通道
* 設定手機全域 proxy 為 `127.0.0.1:8080`
* Burp Suite 監聽 `127.0.0.1:8080`

確認流量確實有進入 Burp，且 HTTPS 內容可解密（MagiskTrustUserCerts 生效），但伺服器回傳 403

#### Step 2：判斷是 Root 偵測還是 Proxy 偵測

關閉 proxy 設定後，App 仍然無法使用 → 判斷有 **root 偵測**

#### Step 3：啟用 DenyList 隱藏 Root

1. 在 Magisk Settings 中啟用 **Zygisk**
2. 啟用 **Enforce DenyList**
3. 在 Configure DenyList 中勾選該 App 的所有 process
4. 重啟手機

結果：App 仍然無法使用

#### Step 4：偽裝裝置完整性

檢查系統屬性發現 bootloader 解鎖狀態對所有 App 可見：

```bash
$ getprop ro.boot.verifiedbootstate
orange    # 正常應為 green

$ getprop ro.boot.vbmeta.device_state
unlocked  # 正常應為 locked
```

DenyList 只能隱藏 Magisk 相關檔案，無法偽裝這些系統屬性。安裝 **PlayIntegrityFork** 模組後：

```bash
$ getprop ro.boot.verifiedbootstate
green     # 已偽裝

$ getprop ro.boot.vbmeta.device_state
locked    # 已偽裝
```

結果：**關閉 proxy 後 App 可正常使用**，root 偵測已繞過

#### Step 5：確認 Proxy 偵測機制

開啟 proxy 後 App 再次出現 403。分析 request 發現該 App 使用了多層驗證：

| Header | 用途 |
|---|---|
| `X-Signature` | Request 簽章，防止竄改 |
| `X-Cp-S` | 加密參數，包含憑證 fingerprint 等裝置驗證資訊 |

解碼 `X-Cp-S` 後發現其中包含 TLS 憑證的公鑰資訊（`c7` 參數），App 在每個 request 中將連線時取得的憑證資訊送給伺服器，伺服器比對後發現不是預期的憑證（而是 Burp 的 CA）就回 403

### 該 App 的 RASP 防護層級總結

| 層級 | 偵測方式 | 繞過方式 | 狀態 |
|---|---|---|---|
| Root 偵測 | 檢查 su / Magisk 檔案 | Zygisk + DenyList | ✅ 已繞過 |
| 裝置完整性 | 讀取 bootloader / verified boot 狀態 | PlayIntegrityFork | ✅ 已繞過 |
| Client-side SSL Pinning | App 內建憑證驗證 | MagiskTrustUserCerts（系統級 CA） | ✅ 已繞過 |
| **Server-side 憑證驗證** | 每個 request 帶憑證資訊給伺服器比對 | 需 hook 憑證資訊產生邏輯 | ❌ 未繞過 |

### 結論

此 App 採用了 **四層防護**，前三層都可以在 client 端繞過，但第四層的 server-side 憑證驗證是最難繞的。因為驗證邏輯在伺服器端，不是 hook App 就能解決的。要繞過需要：

1. 逆向 App 找到 `X-Cp-S` 的產生邏輯
2. 用 Frida hook 該函式，將憑證資訊替換為原始伺服器憑證的 fingerprint
3. 或者 hook `X-Signature` 的產生邏輯，讓簽章與修改後的 request 一致

這類防護通常出現在大型電商、金融、支付類 App 中，屬於 RASP 中較進階的實作

---

## 案例：App2（Android）— Activity 層級 RASP Bypass

### 環境
* 裝置：實體機（**不能用模擬器**，該 App 的 RASP 會在進入時偵測 VM 並直接 crash）
* Root：Magisk + Zygisk
* Frida：**必須使用 17.15.5 版本**（其他版本無法正確辨識 ART 的記憶體 pattern，導致 spawn 失敗）

### 遇到的現象

App 啟動後偵測到多項安全風險，會跳出安全警告 dialog 或直接導向安全提示頁面。偵測項目包含：
* Root 偵測
* Frida / Hooking 框架偵測
* USB Debugging 偵測
* 連線風險偵測（proxy / 非安全網路）
* 截圖防護（`FLAG_SECURE`）

每個偵測項目有各自對應的內部風險代碼

### 分析思路

**關鍵判斷**：該 App 的 RASP 偵測到風險後，不是直接 crash 或殺 process，而是透過 `startActivity` **跳轉到安全警告頁面**。這表示只要攔截 Activity 跳轉就能繞過，不需要處理底層的 native detection

驗證方式：先用 observe-only 腳本觀察 RASP 行為，確認觸發路徑

### Frida 版本問題

該 App 有 **anti-ptrace** 機制，導致 Frida 無法用 attach 模式（App 啟動後才附加）。必須用 **spawn 模式**（在 App 啟動前就注入），但舊版 Frida 有 bug 無法正確解析 ART (Android Runtime) 的記憶體 pattern，導致 spawn 也失敗。**必須升級到 Frida 17.15.5+** 才能正常 spawn

```bash
# spawn 模式（App 啟動前注入）
frida -U -f <package_name> -l bypass_rasp.js

# attach 模式（App 已啟動才附加）— 此 App 因 anti-ptrace 無法使用
frida -U -p $(adb shell pidof <package_name>) -l bypass_rasp.js
```

### Step 1：Observe — 觀察 RASP 觸發行為

先不做任何修改，用 observe-only 腳本記錄 RASP 的行為模式：

```javascript
// observe_rasp.js — 觀察用，不修改任何行為
'use strict';
Java.perform(function () {
    function st() {
        try {
            return Java.use('android.util.Log').getStackTraceString(
                Java.use('java.lang.Throwable').$new());
        } catch (e) { return '<no-stack>'; }
    }

    // 監控 Activity 啟動，抓出 RASP 相關的 intent
    var Instr = Java.use('android.app.Instrumentation');
    var m = Instr.execStartActivity.overload(
        'android.content.Context', 'android.os.IBinder', 'android.os.IBinder',
        'android.app.Activity', 'android.content.Intent', 'int', 'android.os.Bundle');
    m.implementation = function (who, contextThread, token, target, intent, requestCode, options) {
        try {
            var comp = intent.getComponent();
            var cn = comp ? comp.getClassName() : '' + intent.getAction();
            var extras = intent.getExtras();
            var keys = '';
            if (extras) { keys = extras.keySet().toString(); }
            console.log('[startActivity] class=' + cn + ' extras=' + keys);

            // 偵測可疑的 RASP dialog intent
            if (keys.indexOf('RASP') >= 0 || keys.indexOf('rasp') >= 0) {
                console.log('  >>> SUSPECT RASP DIALOG intent. Extras dump:');
                var it = extras.keySet().iterator();
                while (it.hasNext()) {
                    var k = it.next();
                    console.log('      ' + k + ' = ' + extras.get(k));
                }
                console.log('  stack:\n' + st());
            }
        } catch (e) { console.log('startActivity hook err ' + e); }
        return m.call(this, who, contextThread, token, target, intent, requestCode, options);
    };

    // 監控 process 自殺路徑
    var Sys = Java.use('java.lang.System');
    Sys.exit.implementation = function (code) {
        console.log('[System.exit] code=' + code + '\n' + st());
        return Sys.exit.call(this, code);
    };

    var P = Java.use('android.os.Process');
    P.killProcess.implementation = function (pid) {
        console.log('[Process.killProcess] pid=' + pid + '\n' + st());
        return P.killProcess.call(this, pid);
    };

    console.log('[*] observe hooks installed');
});
```

觀察結果發現：
* RASP 偵測到風險後，透過 `startActivity` 跳轉，intent 的 extras 帶有 RASP 相關的自定義 key
* 沒有觸發 `System.exit` 或 `Process.killProcess` → 確認不是 crash 型 RASP

### Step 2：Neutralize — 逐項繞過

確認行為模式後，針對每個偵測項目寫 hook：

```javascript
// neutralize_rasp.js — 完整 RASP bypass
'use strict';
Java.perform(function () {
    var dropped = 0;

    function intentHasRasp(intent) {
        try {
            if (intent === null) return false;
            var extras = intent.getExtras();
            if (extras === null) return false;
            var keys = extras.keySet().toString();
            if (keys.indexOf('RASP') >= 0) return true;
        } catch (e) {}
        return false;
    }

    // ─── Root 偵測 + Frida 偵測 ───
    // 攔截所有 startActivity，只要 intent 帶 RASP 相關 extras 就 drop
    var Instr = Java.use('android.app.Instrumentation');
    Instr.execStartActivity.overloads.forEach(function (ov) {
        ov.implementation = function () {
            for (var i = 0; i < arguments.length; i++) {
                var a = arguments[i];
                if (a !== null && a !== undefined &&
                    a.$className === 'android.content.Intent') {
                    if (intentHasRasp(a)) {
                        dropped++;
                        console.log('[BLOCKED] RASP intent #' + dropped + ' -> suppressed');
                        return null;
                    }
                }
            }
            return ov.apply(this, arguments);
        };
    });

    // 也攔截 ContextWrapper.startActivity 路徑
    try {
        var CW = Java.use('android.content.ContextWrapper');
        CW.startActivity.overloads.forEach(function (ov) {
            ov.implementation = function () {
                for (var i = 0; i < arguments.length; i++) {
                    var a = arguments[i];
                    if (a !== null && a !== undefined &&
                        a.$className === 'android.content.Intent' && intentHasRasp(a)) {
                        console.log('[BLOCKED] RASP intent at ContextWrapper -> suppressed');
                        return;
                    }
                }
                return ov.apply(this, arguments);
            };
        });
    } catch (e) {}

    // ─── USB Debugging 偵測 ───
    // App 透過 Settings.getInt("adb_enabled") 檢查，回傳 0 騙過它
    var SPOOF_ZERO = ['adb_enabled', 'development_settings_enabled'];
    ['android.provider.Settings$Global', 'android.provider.Settings$Secure',
     'android.provider.Settings$System'].forEach(function (clz) {
        try {
            var S = Java.use(clz);
            S.getInt.overloads.forEach(function (ov) {
                ov.implementation = function () {
                    var name = arguments.length >= 2 ? arguments[1] : null;
                    if (name && SPOOF_ZERO.indexOf('' + name) >= 0) {
                        console.log('[SPOOF] ' + clz.split('$')[1] +
                            '.getInt("' + name + '") -> 0');
                        return 0;
                    }
                    return ov.apply(this, arguments);
                };
            });
        } catch (e) {}
    });

    // ─── 連線風險 Dialog ───
    // 監控 TextView.setText 標記風險文字 → Dialog.show() 後立刻 dismiss()
    var RISK_PATTERN = /\([A-Z]{2}\d{2}\)/;  // 匹配 App 內部風險代碼格式
    var riskTextSeen = false;

    try {
        var TextView = Java.use('android.widget.TextView');
        TextView.setText.overload('java.lang.CharSequence').implementation = function (text) {
            try {
                var s = text === null ? '' : text.toString();
                if (RISK_PATTERN.test(s)) {
                    riskTextSeen = true;
                    console.log('[FLAG] risk-code text: "' + s + '"');
                }
            } catch (e) {}
            return this.setText(text);
        };
    } catch (e) {}

    try {
        var Dialog = Java.use('android.app.Dialog');
        Dialog.show.implementation = function () {
            riskTextSeen = false;
            var ret = this.show();
            if (riskTextSeen) {
                console.log('[BLOCKED] Risk dialog -> dismiss()');
                try { this.dismiss(); } catch (e) {}
                riskTextSeen = false;
            }
            return ret;
        };
    } catch (e) {}

    // 監控 System.exit（不阻擋，只記錄，確認 RASP 沒有升級到 crash）
    try {
        var Sys = Java.use('java.lang.System');
        Sys.exit.implementation = function (c) {
            console.log('[!] System.exit(' + c + ') called');
            return Sys.exit.call(this, c);
        };
    } catch (e) {}

    console.log('[*] RASP neutralize hooks installed');
});
```

### Step 3：截圖防護繞過

該 App 設定了 `FLAG_SECURE`，無法截圖或錄影。在不直接 hook Window flags 的情況下，可用 `uiautomator` 取得畫面元件文字：

```bash
# 抓畫面元件的文字階層（不受 FLAG_SECURE 限制）
adb shell uiautomator dump /sdcard/ui.xml
adb shell cat /sdcard/ui.xml
```

> `uiautomator dump` 取得的是 accessibility tree（元件文字與階層），不是截圖。適合用來擷取畫面上的文字內容，但無法取得影像

### 執行方式

```bash
# 1. 確認 Frida 版本（必須 >= 17.15.5）
frida --version

# 2. Spawn 模式啟動（anti-ptrace 導致無法 attach）
frida -U -f <package_name> -l neutralize_rasp.js
```

預期輸出：

```
[*] RASP neutralize hooks installed
[BLOCKED] RASP intent at ContextWrapper -> suppressed
[SPOOF] Global.getInt("adb_enabled") -> 0
```

### 該 App 的 RASP 防護層級總結

| 偵測項目 | RASP 行為 | 繞過方式 | 狀態 |
|---|---|---|---|
| Root 偵測 | 跳轉安全警告頁 | Hook `startActivity`，drop 帶 RASP key 的 intent | ✅ |
| Frida / Hook 偵測 | 跳轉安全警告頁 | 同上（同一個 intent 攔截機制） | ✅ |
| USB Debugging | 跳轉安全警告頁 | Hook `Settings.getInt("adb_enabled")` 回傳 0 | ✅ |
| 連線風險 | 顯示 Dialog | Hook `TextView.setText` 標記 + `Dialog.show` 後 dismiss | ✅ |
| 截圖防護 | FLAG_SECURE | `uiautomator dump` 取文字 | ✅ |
| 模擬器偵測 | 直接 crash | 使用實體機 | ✅ |
| Anti-ptrace | 阻擋 Frida attach | 使用 spawn 模式 + Frida 17.15.5+ | ✅ |

### 經驗總結

1. **先觀察再動手**：用 observe-only 腳本確認 RASP 是跳 Activity 還是直接 crash，決定繞過策略
2. **Activity 型 RASP 比 crash 型容易繞**：只要攔截 `startActivity` 或 `Dialog.show` 就好
3. **Frida 版本很重要**：不同版本對 ART 的相容性不同，遇到 spawn 失敗先換版本
4. **anti-ptrace 不代表無法注入**：ptrace 只擋 attach，spawn 模式不受影響

---

## 通用 RASP Bypass 工具整理

| 工具 | 用途 | 適用層級 |
|---|---|---|
| Magisk DenyList | 隱藏 root 相關檔案和 process | Root 偵測 |
| PlayIntegrityFork | 偽裝 bootloader / verified boot 狀態 | 裝置完整性 |
| Shamiko | 更進階的 root 隱藏（隱藏 Zygisk 自身） | Root 偵測 + Hooking 偵測 |
| MagiskTrustUserCerts | 將 user CA 提升為 system-level | Client-side SSL Pinning |
| Frida + objection | 動態 hook SSL 驗證函式 | SSL Pinning |
| LSPosed + TrustMeAlready | 持久化 SSL Pinning bypass | SSL Pinning |
| Frida anti-detection scripts | 隱藏 Frida 本身不被偵測 | Hooking 框架偵測 |

