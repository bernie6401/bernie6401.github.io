---
layout: post
title: "How to intercept a Flutter App traffic"
date: 2026-12-30
category: "Tutorial｜Mobile"
tags: [Flutter, Frida, Burp Suite, SSL Pinning, BoringSSL, reFlutter, FlutterTap, Zygisk, Android, 教學, Mobile Security, Traffic Interception, Network Analysis, Linux]
draft: false
toc: true
comments: true
published: true
---

# How to intercept a Flutter App traffic
<!-- more -->

## 前言

在對 Android app 做流量攔截時，一般的做法是設定系統 proxy + 安裝 Burp CA 憑證。但如果目標 app 是用 Flutter 開發的，這套做法完全無效。本篇記錄了從發現問題到成功攔截某個 Flutter app 流量的完整過程，並介紹兩種解法：**FlutterTap**（Zygisk 模組，推薦）和 **Frida + iptables**（手動方式）。

## 為什麼 Flutter App 攔截不到流量

### 一般 App 的流量攔截方式

```
手機 App → 系統 Proxy (127.0.0.1:8080) → Burp Suite → 目標 Server
```

大多數 Android app 使用系統的 HTTP client（`HttpURLConnection` 或 OkHttp），這些 client 會：
1. **遵守系統 proxy 設定** — `adb shell settings put global http_proxy 127.0.0.1:8080`
2. **信任系統 CA store** — 透過 Magisk 模組 `TrustUserCerts` 把 Burp CA 裝進系統信任的憑證

### Flutter App 為什麼不同

Flutter 使用 Dart 語言，Dart 有自己的 HTTP client，底層使用 **BoringSSL**（Google 維護的 OpenSSL fork），並且是**靜態連結**進 `libflutter.so`。這代表：

| 特性 | 一般 App | Flutter App |
|------|----------|-------------|
| HTTP Client | 系統的 (OkHttp 等) | Dart 自帶的 |
| SSL Library | Android 系統的 | BoringSSL (靜態連結進 libflutter.so) |
| 遵守系統 Proxy | ✅ | ❌ |
| 信任系統 CA Store | ✅ | ❌ |
| 一般 SSL bypass 有效 | ✅ | ❌ |

所以即使你：
- 設了系統 proxy → Flutter 無視
- 裝了 Burp CA 到系統 → Flutter 不信任
- 用 Frida hook `SSLContext` / `TrustManager` → Flutter 用的不是這些 Java API

**Flutter 的流量直接走自己的 BoringSSL，完全繞過 Android 系統的網路堆疊。**

## 如何判斷一個 App 是 Flutter 開發的

### 方法一：檢查 APK 內的 native library

```bash
# 解壓 APK
unzip base.apk -d extracted/

# 檢查是否有 libflutter.so
ls extracted/lib/arm64-v8a/
# 如果看到 libflutter.so 和 libapp.so，就是 Flutter app
```

Flutter app 的特徵檔案：
- `lib/arm64-v8a/libflutter.so` — Flutter 引擎（包含 Dart VM + BoringSSL）
- `lib/arm64-v8a/libapp.so` — 編譯後的 Dart 程式碼

### 方法二：用 adb 直接從裝置上檢查

```bash
# 找到 APK 路徑
adb shell pm path <package_name>

# 拉出來檢查
adb pull /data/app/.../base.apk
adb pull /data/app/.../split_config.arm64_v8a.apk  # native lib 可能在 split APK 裡
```

> **注意**：在使用 split APK 的情況下，`libflutter.so` 可能不在 `base.apk` 裡，而是在 `split_config.arm64_v8a.apk` 中。

## 攔截 Flutter App 流量的方法

由於 Flutter 無視系統 proxy 和系統 CA，我們需要一個完全不同的方法。以下介紹兩種方式：

| | 方法一：FlutterTap (Zygisk) | 方法二：Frida + iptables |
|---|---|---|
| 難度 | ⭐ 簡單 | ⭐⭐⭐ 複雜 |
| 需要工具 | Magisk + Zygisk | Frida + reFlutter + iptables |
| 自動找 offset | ✅ 自動掃描 ELF | ❌ 需手動計算 |
| 重啟後是否持續 | ✅ Zygisk 模組自動生效 | ❌ 每次都要重新注入 |
| 適用場景 | 日常攔截，推薦首選 | FlutterTap 失敗時的備案 |

---

## 方法一：FlutterTap（推薦）

[FlutterTap](https://github.com/script-or-script/FlutterTap) 是一個 Zygisk 模組，能自動 hook Flutter app 的 SSL 驗證和 socket 連線，不需要 Frida，不需要手動算 offset，重啟後自動生效。

### 原理

FlutterTap 使用 [Dobby](https://github.com/nicenemo/Dobby) inline hook 框架，在 app 載入 `libflutter.so` 時：

1. **自動找 `verify_cert_chain`**：掃描 `libflutter.so` 的 ELF segment，搜尋字串 `"ssl_client"`，然後用 [Capstone](https://www.capstone-engine.org/) 反組譯來定位函式位置
2. **自動找 `Socket_CreateConnect`**：搜尋字串 `"Socket_CreateConnect"`，同樣用反組譯定位
3. **Hook `verify_cert_chain`**：讓它永遠回傳 1（憑證驗證通過）
4. **Hook `GetSockAddr`**：把 socket 連線導向指定的 proxy

因為它是 Zygisk 模組，在 Zygote fork 時就注入，所以：
- 不需要 Frida
- 不需要 iptables
- 不需要手動計算 offset
- 重啟後自動生效

### 安裝步驟

#### 前置條件
- Magisk 已安裝
- **Zygisk 已啟用**（這很重要，預設是關閉的）

```bash
# 確認 Zygisk 是否已啟用
adb shell "su -c 'magisk --sqlite \"SELECT * FROM settings WHERE key=\\\"zygisk\\\"\"'"

# 如果沒有結果或 value=0，需要啟用：
adb shell "su -c 'magisk --sqlite \"REPLACE INTO settings (key,value) VALUES(\\\"zygisk\\\",1)\"'"
# 然後重新開機
adb reboot
```

#### 安裝 FlutterTap 模組

1. 從 [GitHub Releases](https://github.com/script-or-script/FlutterTap/releases) 下載 `FlutterTap-v1.0.0.zip`
2. 透過 Magisk 安裝模組：

```bash
# 推送到手機
adb push FlutterTap-v1.0.0.zip /sdcard/Download/

# 透過 Magisk 安裝
adb shell "su -c 'magisk --install-module /sdcard/Download/FlutterTap-v1.0.0.zip'"

# 重新開機讓模組生效
adb reboot
```

#### 設定 FlutterTap

安裝 FlutterTap Manager APK（選用，也可以直接編輯 config）：

```bash
adb install FlutterTap-manager-v1.0.0.apk
```

或直接寫 config 檔：

```bash
adb shell "su -c 'mkdir -p /data/adb/fluttertap'"
adb shell "su -c 'echo \"{\\\"enabled\\\": true, \\\"proxy_ip\\\": \\\"127.0.0.1\\\", \\\"proxy_port\\\": 8083, \\\"target_packages\\\": [\\\"<package_name>\\\"]}\" > /data/adb/fluttertap/config.json'"
```

config 格式：
```json
{
  "enabled": true,
  "proxy_ip": "127.0.0.1",
  "proxy_port": 8083,
  "target_packages": ["<package_name>"]
}
```

- `proxy_ip` / `proxy_port`：流量要導向的 proxy 位址
- `target_packages`：要攔截的 app package name（只攔截指定的 app）

#### 設定 Burp Suite

1. 新增一個 listener 在 port `8083`
2. `Request handling` → 勾選 **「Support invisible proxying」**

#### 設定 adb reverse

```bash
adb reverse tcp:8083 tcp:8083
```

#### 啟動 App 並測試

```bash
# 強制停止再重開（確保 Zygisk hook 生效）
adb shell "su -c 'am force-stop <package_name>'"
adb shell monkey -p <package_name> 1
```

在 app 中操作，觀察 Burp Suite 是否出現流量。

### 確認 FlutterTap 運作正常

```bash
# 查看 Zygisk 模組 log
adb shell "su -c 'logcat -d | grep -i fluttertap'"
```

如果看到類似以下的 log，代表 hook 成功：
```
FlutterTap: Hooking verify_cert_chain at 0x...
FlutterTap: Hooking GetSockAddr at 0x...
```

### FlutterTap 的優勢

相比 Frida + iptables 方案：
- **零手動計算**：不需要用 reFlutter 找 offset
- **持久化**：Zygisk 模組在每次 app 啟動時自動注入
- **精準攔截**：只攔截 `target_packages` 指定的 app，不影響其他 app
- **不需要 iptables**：FlutterTap 直接 hook socket 連線，不用在 kernel 層攔截
- **不需要 Frida**：少一個依賴，少一個可能出錯的環節

---

## 方法二：Frida + iptables（手動方式）

如果 FlutterTap 不適用（例如無法使用 Zygisk），可以用 Frida 手動 patch SSL 驗證函式 + iptables 導流量。

```
Flutter App
    ↓ (直接連 443)
iptables NAT 攔截
    ↓ (DNAT 到 127.0.0.1:8082)
adb reverse
    ↓ (轉到 PC 的 8082)
Burp Suite (Invisible Proxy)
    ↓
目標 Server
```

需要解決兩個問題：
1. **流量導向** — 用 iptables 在 kernel 層攔截所有 TCP 443 流量
2. **SSL 驗證** — 用 Frida 在記憶體中 patch BoringSSL 的憑證驗證函式

### Step 1：找到 SSL 驗證函式的 Offset

#### 問題：Flutter 的 BoringSSL 符號被 strip 了

Flutter release build 的 `libflutter.so` 是 stripped 的，沒有 `.symtab`，所有函式名稱都被移除。我們無法直接用 `frida` 去 hook `SSL_CTX_set_verify` 或其他 SSL 函式。

```bash
# 確認符號表被 strip
readelf -S libflutter.so | grep symtab
# (沒有輸出 = 沒有符號表)

# 嘗試找 SSL 相關 export
frida -U -p <PID> -e "Process.findModuleByName('libflutter.so').enumerateExports().filter(e => e.name.includes('ssl'))"
# 結果：空的
```

#### 解法：使用 reFlutter 找 offset

[reFlutter](https://github.com/nicenemo/reFlutter) 是一個專門處理 Flutter app 逆向的工具。它的原理：

1. 從 `libapp.so` 提取 **SnapshotHash** — 這是 Dart snapshot 格式的 hash，對應特定版本的 Flutter engine
2. 用 SnapshotHash 查表找到對應的 **engine commit hash**
3. 從 Google 的 storage 下載該版本的 **unstripped Flutter engine**（有完整符號表）
4. 在 unstripped engine 中找到 `ssl_crypto_x509_session_verify_cert_chain` 的 offset

```bash
pip install reflutter
```

#### 提取 SnapshotHash

```python
import hashlib

# 讀取 libapp.so 的前 32 bytes
with open("libapp.so", "rb") as f:
    data = f.read(32)

# SnapshotHash 在 offset 16-32
snapshot_hash = data[16:32].hex()
print(f"SnapshotHash: {snapshot_hash}")
```

#### 下載 Unstripped Engine 並找 Offset

```python
from reflutter import utils
import struct

# 1. 用 SnapshotHash 查找 engine commit
snapshot_hash = "<your_snapshot_hash>"  # 從 libapp.so 取得
engine_commit = utils.find_engine_commit(snapshot_hash)
print(f"Engine commit: {engine_commit}")

# 2. 下載 unstripped engine
url = f"https://storage.googleapis.com/flutter_infra_release/flutter/{engine_commit}/android-arm64-release/linux-x64.zip"
# 下載並解壓，取得有符號表的 libflutter.so

# 3. 用 readelf 找函式 offset
# readelf -s unstripped_flutter.so | grep ssl_crypto_x509_session_verify_cert_chain
```

以某個 Flutter app 為例，取得的結果：
- SnapshotHash: `1ce86630892e2dca9a8543fdb8ed8e22`
- Engine commit: `cafcda5721a78a7884db92f13c5e89f7643d52dd`
- 函式: `ssl_crypto_x509_session_verify_cert_chain`
- **Offset: `0x71abfc`**
- Size: 480 bytes

> **注意**：每個 Flutter app 使用的 engine 版本不同，offset 也會不同。你必須用 reFlutter 針對目標 app 自行計算。

#### 驗證 Offset 正確性

因為 stripped 和 unstripped 的 `libflutter.so` 在 `.text` section 的 binary layout 是一樣的（strip 只是移除符號表），所以同一個 offset 在兩個檔案裡指向相同的機器碼：

```python
# 比較 stripped 和 unstripped 在同一 offset 的 bytes
offset = 0xXXXXXX  # 你從 reFlutter 取得的 offset

with open("libflutter.so", "rb") as f:  # stripped (from APK)
    f.seek(offset)
    stripped_bytes = f.read(8)

with open("unstripped_flutter.so", "rb") as f:
    f.seek(offset)
    unstripped_bytes = f.read(8)

print(f"Stripped:    {stripped_bytes.hex()}")
print(f"Unstripped:  {unstripped_bytes.hex()}")
# 兩者應該完全一致：ff c3 01 d1 fd 7b 01 a9
```

`ff c3 01 d1 fd 7b 01 a9` 對應的 ARM64 指令：
```
SUB SP, SP, #0x70    ; 函式 prologue - 分配 stack frame
STP X29, X30, [SP, #0x10]  ; 保存 frame pointer 和 return address
```

這是一個標準的 ARM64 函式開頭，確認我們找對了。

### Step 2：用 Frida Patch SSL 驗證函式

#### Patch 原理

`ssl_crypto_x509_session_verify_cert_chain` 是 BoringSSL 中負責驗證 X.509 憑證鏈的函式。它的回傳值決定憑證是否有效：
- 回傳 `1` = 憑證有效（通過驗證）
- 回傳 `0` = 憑證無效

我們的目標是讓這個函式**永遠回傳 1**，不管收到什麼憑證。

#### Patch 的 ARM64 機器碼

```
原始函式：
  SUB SP, SP, #0x70       ; ff c3 01 d1
  STP X29, X30, [SP,#0x10] ; fd 7b 01 a9
  ...（480 bytes 的驗證邏輯）

Patch 後：
  BTI C                   ; 5f 24 03 d5  (Branch Target Identification - NOP)
  MOV W0, #1              ; 20 00 80 52  (回傳值 = 1)
  RET                     ; c0 03 5f d6  (直接返回)
```

> **為什麼用 BTI C 而不是 NOP？**  
> ARM64 的 BTI (Branch Target Identification) 是一種安全機制。如果 CPU 啟用了 BTI，間接跳轉的目標必須是 BTI 指令，否則會觸發異常。`BTI C` 允許作為 call target，功能上等同 NOP 但不會觸發 BTI violation。

#### Frida Script

```javascript
// ssl_bypass.js
"use strict";

var VERIFY_OFFSET = 0xXXXXXX;  // 從 reFlutter 取得的 offset（每個 app 不同）

function applySSLBypass() {
    var mod = Process.findModuleByName("libflutter.so");
    if (!mod) {
        console.log("[-] libflutter.so not found, waiting...");
        setTimeout(applySSLBypass, 500);
        return;
    }

    console.log("[+] libflutter.so base: " + mod.base);

    var targetAddr = mod.base.add(VERIFY_OFFSET);

    // 驗證函式簽名（確認 offset 正確）
    var origBytes = new Uint8Array(targetAddr.readByteArray(8));
    var expected = [0xff, 0xc3, 0x01, 0xd1, 0xfd, 0x7b, 0x01, 0xa9];

    var match = true;
    for (var i = 0; i < expected.length; i++) {
        if (origBytes[i] !== expected[i]) {
            match = false;
            break;
        }
    }

    if (match) {
        console.log("[+] Function signature VERIFIED!");
        Memory.protect(targetAddr, 12, "rwx");
        targetAddr.writeByteArray([
            0x5f, 0x24, 0x03, 0xd5,  // BTI C
            0x20, 0x00, 0x80, 0x52,  // MOV W0, #1
            0xc0, 0x03, 0x5f, 0xd6   // RET
        ]);
        console.log("[+] PATCHED! Cert verification bypassed.");
    } else {
        console.log("[-] Signature mismatch!");
        console.log("    Got: " + Array.from(origBytes).map(
            function(b){ return ("0"+b.toString(16)).slice(-2); }
        ).join(" "));
    }
}

applySSLBypass();
```

#### 執行方式

```bash
# 1. 先啟動 app
adb shell monkey -p <package_name> -c android.intent.category.LAUNCHER 1

# 2. 等幾秒讓 libflutter.so 載入

# 3. 找到 PID
adb shell pidof <package_name>

# 4. 用 attach mode 注入（不能用 spawn mode，因為 spawn 時 libflutter.so 還沒載入）
frida -U -p <PID> -l ssl_bypass.js
```

> **為什麼不能用 spawn mode (`frida -U -f <package>`)?**  
> 在 spawn mode 下，Frida 在 app 啟動時就注入 script。但此時 Dart VM 還沒初始化，`libflutter.so` 還沒被載入到記憶體，`Process.findModuleByName("libflutter.so")` 會回傳 `null`。雖然 script 有 `setTimeout` retry 機制，但 spawn mode 的時序問題可能導致 patch 時機不對。**使用 attach mode** 是最可靠的做法。

#### Patch 的持久性

Frida 的 memory patch 是修改 process 的記憶體，所以：
- ✅ **同一個 process 內持續有效** — 即使 Frida 斷開，patch 仍然在記憶體中
- ❌ **app 重啟後失效** — 新的 process 需要重新 patch

### Step 3：設定流量導向

Flutter app 不走系統 proxy，所以我們需要在更底層攔截流量。

#### 3.1 iptables NAT 規則

在手機上（需要 root）設定 iptables，把所有 TCP 443 流量 DNAT 到本地 port：

```bash
adb shell "su -c 'iptables -t nat -A OUTPUT -p tcp --dport 443 -j DNAT --to-destination 127.0.0.1:8082'"
```

這條規則的效果：
- 任何 app 發出的 TCP 連線，如果目標 port 是 443
- 在 kernel 的 OUTPUT chain 被攔截
- 目的地被改寫為 `127.0.0.1:8082`

> **注意**：這會影響**所有 app** 的 HTTPS 流量，不只是目標 app。測試完畢後記得清除規則。

#### 3.2 adb reverse port forwarding

手機的 `127.0.0.1:8082` 需要連到 PC 上的 Burp Suite：

```bash
adb reverse tcp:8082 tcp:8082
```

#### 3.3 Burp Suite Invisible Proxy

**為什麼需要 Invisible Proxy？**

一般 HTTP proxy 的工作方式：
1. Client 送 `CONNECT example.com:443` 請求
2. Proxy 建立到 example.com 的 TCP 連線
3. Client 和 Server 透過 proxy 進行 TLS handshake

但 iptables 轉來的流量**不是 proxy 請求**。Client（Flutter app）以為自己直接連到 `example.com:443`，所以它會直接開始 TLS handshake，不會送 `CONNECT` 請求。

**Invisible Proxy** 的做法是：
1. 收到直接的 TLS 連線
2. 從 TLS ClientHello 的 **SNI (Server Name Indication)** 欄位讀取目標主機名稱
3. 用這個主機名稱建立到真正 server 的連線

**設定方式**（Burp Suite UI）：
1. `Proxy` → `Proxy settings`
2. 新增一個 listener 在 port `8082`（或編輯現有的）
3. `Request handling` → 勾選 **「Support invisible proxying」**

> **為什麼不在原本的 8080 listener 上設 invisible？**  
> 8080 是一般 proxy listener，處理正常的 `CONNECT` 請求。如果把它設成 invisible，所有透過系統 proxy 來的正常流量（瀏覽器等）都會壞掉，因為 invisible mode 和 normal proxy mode 互斥。所以需要分開：
> - **8080** → 一般 proxy（系統 proxy 設定指向這裡）
> - **8082** → invisible proxy（iptables 把 443 轉到這裡）

#### 3.4 清除 iptables 規則

測試完畢後，務必清除規則恢復正常連網：

```bash
# 清除 OUTPUT chain 的所有 NAT 規則
adb shell "su -c 'iptables -t nat -F OUTPUT'"

# 或只刪除特定規則
adb shell "su -c 'iptables -t nat -D OUTPUT -p tcp --dport 443 -j DNAT --to-destination 127.0.0.1:8082'"
```

### 完整操作流程（Quick Reference）

#### 環境需求

- Rooted Android 裝置（Magisk）
- Burp Suite（PC）
- Frida（PC + 裝置上的 frida-server）
- reFlutter（`pip install reflutter`）
- Burp CA 已安裝到系統信任（透過 `TrustUserCerts` Magisk 模組）

#### 操作步驟

```bash
# 1. 設定 adb reverse
adb reverse tcp:8080 tcp:8080  # 一般 proxy
adb reverse tcp:8082 tcp:8082  # invisible proxy

# 2. 設定 iptables（手機上）
adb shell "su -c 'iptables -t nat -A OUTPUT -p tcp --dport 443 -j DNAT --to-destination 127.0.0.1:8082'"

# 3. 啟動 app
adb shell monkey -p <package_name> -c android.intent.category.LAUNCHER 1

# 4. 等 3 秒讓 libflutter.so 載入
sleep 3

# 5. 取得 PID
PID=$(adb shell pidof <package_name>)

# 6. 注入 SSL bypass
frida -U -p $PID -l ssl_bypass.js

# 7. 在 app 中操作，觀察 Burp 的流量

# 8. 測試完畢，清除 iptables
adb shell "su -c 'iptables -t nat -F OUTPUT'"
```

## 踩坑記錄

### 1. Frida 的 Module API 在新版有變動

在 Frida 17.x 中，`Module.findBaseAddress()` 和 `Module.getExportByName()` 的靜態方法可能會報 TypeError。改用：

```javascript
// ❌ 舊寫法
var base = Module.findBaseAddress("libflutter.so");
var connect = Module.getExportByName("libc.so", "connect");

// ✅ 新寫法
var mod = Process.findModuleByName("libflutter.so");
var base = mod.base;

var libc = Process.findModuleByName("libc.so");
var connect = libc.enumerateExports().find(e => e.name === "connect").address;
```

### 2. 不能直接替換 split APK

嘗試用 reFlutter patch 過的 `libflutter.so` 替換 split APK 中的原始檔案會導致 app crash，因為 Android 會驗證 APK 的完整性（signature verification）。

✅ **正確做法**：用 Frida 在 runtime 直接 patch 記憶體，不修改 APK 檔案。

### 3. iptables 規則影響所有 app

設定 `iptables -t nat -A OUTPUT -p tcp --dport 443 -j DNAT` 會攔截**所有** app 的 443 流量。如果 Burp 的 invisible proxy 沒設好，會導致整台手機無法連網。

**排錯方式**：
```bash
# 檢查手機是否能連網
adb shell ping -c 2 8.8.8.8

# 如果不行，先清除 iptables
adb shell "su -c 'iptables -t nat -F OUTPUT'"
```

### 4. Frida connect() hook 和 iptables 衝突

如果 Frida script 中有 hook `connect()` 把 443 導到 `127.0.0.1:8080`，然後 iptables 也設了規則導到 `127.0.0.1:8082`，兩者會衝突：

- Frida hook 先執行，把目標改成 `127.0.0.1:8080`
- iptables 規則檢查 dport，但此時已經是 8080 而非 443，所以不會 match
- 結果：流量跑到 8080（非 invisible），Burp 收到裸 TLS 連線但不知道怎麼處理

✅ **正確做法**：iptables 和 Frida 擇一處理流量導向，不要混用。本教學使用 iptables。

### 5. App 被 cgroup freezer 凍結

Android 會把背景 app 凍結（cgroup freezer），導致 Frida attach 失敗：
```
Failed to attach: unable to attach to process frozen by the cgroup freezer
```

✅ **解決**：先把 app 帶到前景再 attach。

## 技術原理深入

### BoringSSL 在 Flutter 中的位置

```
Flutter Engine (libflutter.so)
├── Dart VM
├── Skia (渲染引擎)
├── BoringSSL (SSL/TLS)  ← 靜態連結，符號被 strip
│   └── ssl_crypto_x509_session_verify_cert_chain()  ← 我們 patch 的目標
└── 其他元件
```

### reFlutter 的運作原理

```
libapp.so (Dart compiled code)
    ↓ 讀取前 32 bytes
SnapshotHash (offset 16-32)
    ↓ 查 CSV 資料庫
Engine Commit Hash
    ↓ 下載
Google Storage: flutter_infra_release/flutter/{commit}/android-arm64-release/
    ↓ 解壓
unstripped libflutter.so (有完整 .symtab)
    ↓ readelf -s | grep ssl_crypto_x509_session_verify_cert_chain
函式 Virtual Address / File Offset
    ↓ 兩個 .so 的 .text section layout 相同
可直接用於 stripped 版本的 offset
```

### 為什麼 offset 在 stripped 和 unstripped 之間一致？

`strip` 命令只會移除 `.symtab`（符號表）和 `.strtab`（字串表）等 debug section，不會改變 `.text`（程式碼段）的內容和位置。所以：

- **相同 offset** → **相同的機器碼**
- unstripped 版本的符號表告訴我們某個 offset 是 `ssl_crypto_x509_session_verify_cert_chain`
- stripped 版本的同一個 offset 也是同一個函式，只是沒有名字

## 參考資料

- [FlutterTap - GitHub](https://github.com/script-or-script/FlutterTap)
- [reFlutter - GitHub](https://github.com/nicenemo/reFlutter)
- [Frida Documentation](https://frida.re/docs/)
- [Flutter Engine Source](https://github.com/nicenemo/engine)
- [BoringSSL Source](https://boringssl.googlesource.com/boringssl/)
- [Dobby - Inline Hook Framework](https://github.com/nicenemo/Dobby)
- [Capstone - Disassembly Engine](https://www.capstone-engine.org/)
