---
title: Reverse Cheat Sheet
tags: [CTF, Reverse, Tools, 工具教學, Reverse Engineering, Software]

category: "Tools｜CTF"
date: 2024-01-31
---

# Reverse Cheat Sheet
<!-- more -->
<img src="/assets/posts/Tools/Reverse Useful Tools for Analyzing.png">

## 解題思路
1. 先觀察
    * File Cmd
    * Detect It Easy(有無加殼)
2. 靜態
    * IDA
    * 有可能要追一下`.init/.fini`也就是主程式啟動前/結束後的 process
    * DLL reverse
    * Unpack
3. 動態
    * x96dbg
    * gdb

## Tools

|**Type**| Description| Link|
| ----------- | --- | --- |
| **App**     | MobSF: Must run in python `3.8`<br>ApkTool: Just follow the step in install guide | [MobSF](https://ithelp.ithome.com.tw/articles/10215522)<br>[ApkTools](https://apktool.org/)|
| **.NET**    | To decompile C#(.NET)| [dnSpy](https://github.com/dnSpy/dnSpy/releases)|
| **x86/x64 Simulator** || [x86 模擬器](https://carlosrafaelgn.com.br/Asm86/)<br>[x86/x64 assembler/disassembler](https://defuse.ca/online-x86-assembler.htm#disassembly) |
| **Python**  || [Pyc disassemble](https://tool.lu/pyc/)|
| **asm→C**       | 一個可以把組語轉換成 c pseudo code 的線上工具| [Compiler Explorer](https://godbolt.org/)|
| **General** | 一個線上的 decompiler，結合多種工具，只要上傳檔案 (小於 2MB) 就可以呈現多種 decompiler tools 的結果| [Decompiler Explorer](https://dogbolt.org/)|


### 靜態分析
根據執⾏檔內容直接進⾏分析

| 工具          | 類型              | 特色                   | 典型用途           |
| ----------- | --------------- | -------------------- | -------------- |
| **IDA**     | 靜態 + 動態         | 商業級、Hex-Rays 反編譯強    | APT、漏洞研究、大型專案  |
| **Ghidra**  | 靜態              | NSA 開源、內建 decompiler | ARM 韌體、CTF     |
| **Radare2** | 靜態 + 動態         | CLI 為主、可腳本化          | 自動化分析、進階研究     |
| **Cutter**  | 靜態 (GUI for r2) | Radare2 圖形化介面        | 喜歡 r2 但不想用 CLI |

* IDA 不一定每一個 assembly 都有辦法被反編譯，所以要特別注意 tlscallback/exception handler 之類的問題

#### PE 結構分析

| 工具           | 類型      | 特色                      | 典型用途             |
| ------------ | ------- | ----------------------- | ---------------- |
| **PE Tools** | PE 結構檢視 | 修改 Import / Entry Point | 修補 PE、檢查 packer  |
| **PEview**   | PE 檢視   | 查看 PE header / section  | 分析檔案結構           |
| **PEViewer** | PE 檢視   | 視覺化顯示 PE 結構             | 初學者友好            |
| **PE-bear**  | PE 分析   | 現代化 GUI、顯示資源/section    | CTF、malware 初步檢查 |

* PE-Bear: 用來快速檢查 PE 結構是否正常、是否被加殼、Import 是否正確的工具。另外，如果有要修[exception handler RVA]({{base.url}}/Simple-Reverse-0x11(Lab-Exception)/)，或是[查看 TLSCallback]({{base.url}}/Simple-Reverse-0x12(Lab-TLSCallback)/)的需求，也可以用到

### 動態分析
通過觀察執⾏流程與結果加以猜測程式本⾝的⾏為: <span style="background-color: yellow">網路流量、記憶體的變化、某些 API Call</span>

| 工具          | 平台            | 類型          | 特色                      | 典型用途                        |
| ----------- | ------------- | ----------- | ----------------------- | --------------------------- |
| **OllyDbg** | Windows       | User-mode   | 老牌 32-bit x86 除錯器，插件多   | 舊 crackme、32-bit malware    |
| **x64dbg**  | Windows       | User-mode   | 支援 x86/x64、開源、介面友好      | CTF、patch、反驗證               |
| **WinDbg**  | Windows       | User+Kernel | 微軟官方除錯器、支援 kernel debug | Driver 分析、藍屏、Kernel exploit |
| **GDB**     | Linux / macOS | User-mode   | CLI 為主、支援多架構、可遠端除錯      | Linux 逆向、CTF、pwn、程式除錯       |

### 好用的解題工具
* [angr - cheatsheet](https://docs.angr.io/en/latest/appendix/cheatsheet.html): `$ pip install angr claripy`
    
    直接對 binary 做 symbolic execution 幫你「走所有路徑」找出能到 win() 的 input

    適合在：
    * 很多巢狀 if statement
    * 很多跳轉或是複雜的 Control Flow Graph 或是 switch
    * 很多驗證流程

    angr 基本流程 - 範例來自 [Simple-Reverse-0x28(2023-Lab-Super-Angry)/]({{base.url}}/Simple-Reverse-0x28(2023-Lab-Super-Angry)/)
    * 建立一個 project: `import angr; import claripy; proj = angr.Project('./super_angry')`
    * 建立 claripy symbol - 以這個 lab 的例子來說就是建立我們輸入進去的程式的 input string
        ```python
        sym_arg = claripy.BVS('sym_arg', 8 * 32) # 就像z3一樣要建立symbol
        ```
    * 建立初始的 state - 以這個 lab 來說就是我們一開始輸入的 input string
        ```python
        state = proj.factory.entry_state(args=[proj.filename, sym_arg])
        simgr = proj.factory.simulation_manager(state)
        ```
    * 有了 proj / symbol / initial state 之後就要開始讓他跑起來
        ```python
        simgr.explore(find = lambda s: b'Correct!' in  s.posix.dumps(1))
        ```

* z3: `$ pip install z3-solver`

    適合解：
    * 複雜條件判斷
    * bitwise 運算
    * 多個 if 組合
    * 需要算出滿足條件的輸入

    z3 的大致步驟 - 範例來自 [Simple-Reverse-0x27(2023-Lab-Scramble)/]({{base.url}}/Simple-Reverse-0x27(2023-Lab-Scramble)/)
    * 建立一個 solver: `from z3 import *; s = Solver()`
    * 建立符號 - 以此 lab 來說就是建立 43 個符號對應每一個 flag 字元: `bvs = [BitVec(f'bt_{i}', 32) for i in range(flag_len)]`
    * 加上 constraint - 以此 lab 來說每一個 flag 字元都應該限制在空白到 0x7f 之間，另外還要加上每一個符號(就是 flag 字元)，經過我們已知的 scramble pattern 之後應該要是最後的 target: 
        ```python
        for bv in bvs:
            s.add(And(bv >= 0x20, bv <= 0x7f))
        for i, patter in enumerate(patters):
            formula = f'bvs[{i}]'

            for step in patter:
                op = step[0]
                value = step[1]

                if op == 'add':
                    formula = f'({formula} + {value})'
                elif op == 'sub':
                    formula = f'({formula} - {value})'
                elif op == 'lsh':
                    formula = f'({formula} << {value})'

            print(f'{formula} == {targets[i]}')
            s.add(eval(formula) == targets[i])    
        ```
    * 判斷有無解，如果有的話就把每一個符號的值取出來
        ```python
        if s.check() == sat:
            print('Find ~~~')
            print(s.model())

            flag = ""
            for bv in bvs:
                flag += chr(s.model()[bv].as_long())

            print(flag)
        ```

## IDA 常用快捷鍵
* \[IDA Interface](https://blog.30cm.tw/2018/01/ida.html)

### 基本使用
* \[Space\]: 在 Text View / Graph View 切換
* 關閉 Opcode: 有時候會不想要看哪麼多 Opcoder 就可以使用，`Options/General → Number of opcode bytes (non-graph)`設定成 0
* \[F5/Tab\]: Decompile
* \[n\]: 改名
* \[;/Insert\]: 註解
* \[x\]: 秀出 Xrefs
* \[\ \]: 不顯示/顯示資料型別
* \[Ctrl+e\]: 顯示 entry points，如果要 reverse dll 會方便很多，`_DLLMainCRTStartup→DllMain / DllEntryPoint / CRT_INIT`
    <img src="/assets/posts/Tools/Reverse - IDA Short cut - Ctrl E.png" width=300>
* \[Numpad-\]: 如果 function 中的宣告很多，可以右鍵選擇`Collapse declarations`
    ![](/assets/posts/Reverse Cheat Sheet/SkOXU4AMa.png)

### 改型別
* 型別
    * char(1 byte)
    * WORD(2 bytes)
    * DWORD(4 bytes)
    * PDWORD(pointer of DWORD = DWORD \*)
    * 若是 DWORD \*name，代表 name 這個變數是一個 pointer 而且指向的地方是一個 DWORD
* \[y\]: 改型別，可以參考[ Simple Reverse - 0x19(2023 Lab - WinMalware - Extract Next Stage Payload) ]({{base.url}}/Simple-Reverse-0x19(2023-Lab-WinMalware-Extract-Next-Stage-Payload)/)
* \[h\]: 改表示方式 (dec / hex)
* \[u\]: 取消定義，可以框選起來做操作
* \[a\]: 當成字串，可以框選起來做操作
* \[c\]: 當成 code，可以框選起來做操作，將 IDA 認不出來的部分當成 Code
* \[p\]: 當成 function，可以框選起來做操作，通常是將紅色區域標成 Function
* \[*\]: 將 data 轉成 array
* \[r\]: 將常數顯示為 char
* \[Alt+A\]: 將 data 轉成字串 
    1. 可以先把 bytes 的型別定義好(單獨的 bytes 變成 array)，變成 array 有兩種方法，第一種是直接用`Y`定義他的型別成`int dword_2008[32]`，前面的 int 就看每一個字元是來決定，後面`[32]`就代表有多少字元變成 array；第二種方法就是直接按`d`改變一個字元的型態變成 int，然後在`edit/Array`的地方可以叫出`Convert to array`的視窗(如果前面沒有先用`d`改變型態的話，他會以為所有字元都是一個 byte，然後總共有 128 個字元這樣換算，但其實我們是總共 32 個字元，每一個字元是 4 個 bytes，也就是 int，這一點要特別注意)
        ![](/assets/posts/Reverse Cheat Sheet/HJ3yvI-Ga.png)
        ![](/assets/posts/Reverse Cheat Sheet/r1A_8LWMa.png)
    2. 接著就是在`Option/String literals`視窗中設定用哪一個型態表示字串，這邊因為每一個字元都是 4 bytes，也就是 32 bits，所以選擇 C-style
        ![](/assets/posts/Reverse Cheat Sheet/SyQBP8Zfp.png)
    * 完整流程
        ```
        .rodata:0000000000002008 unk_2008 db  46h ; F                    ; DATA XREF: main+8↑o
        .rodata:0000000000002009 db    0
        .rodata:000000000000200A db    0
        .rodata:000000000000200B db    0
        .rodata:000000000000200C db  4Ch ; L
        .rodata:000000000000200D db    0
        .rodata:000000000000200E db    0
        .rodata:000000000000200F db    0
        .rodata:0000000000002010 db  41h ; A
        .rodata:0000000000002011 db    0
        .rodata:0000000000002012 db    0
        .rodata:0000000000002013 db    0
        .rodata:0000000000002014 db  47h ; G
        .rodata:0000000000002015 db    0
        .rodata:0000000000002016 db    0
        .rodata:0000000000002017 db    0
        ...
        ```
        ↓
        ```
        .rodata:0000000000002008 dword_2008 dd 46h, 4Ch, 41h, 47h, 7Bh, 68h, 33h, 2 dup(31h), 4Fh, 5Fh, 72h, 65h, 76h, 65h, 72h, 73h, 31h, 6Eh, 67h
        .rodata:0000000000002008                                         ; DATA XREF: main+8↑o
        .rodata:0000000000002008 dd 5Fh, 33h, 6Eh, 67h, 69h, 6Eh, 2 dup(65h), 72h, 35h, 7Dh, 0
        ```
        ↓
        ```
        .rodata:0000000000002008 text "UTF-32LE", 'FLAG{h311O_revers1ng_3ngineer5}',0
        ```

### Anti-Deassembler 會用到
* \[Ctrl+N\]: 直接 patch 該 instructions 為 NOP
* \[Ctrl+Alt+K\]: 直接 patch 為任意 instructions
* \[Ctrl+Alt+P\]: 查看目前為止 Patch 的地方
* `Edit → Patch program → Apply patches to input file`: 把 patch 好的 program 另存新檔，在此之前需要先處理好 IDA 的 python 環境問題，可以參考[Unexpected fatal error while initializing python runtime]({{base.url}}/Unexpected-fatal-error-while-initializing-python-runtime/)

### 比較不常用
* \[t\]: set sizeof(XXX)；如果已經確定目前的 constant 就是某個變數的 length，那可以直接按 t 讓他變成 sizeof(那個變數)
    舉例：如果已經確定目前的`0x238`就是`PROCESSENTRY32W`的 size，就可以直接這樣用，會變得比較清楚
    ![](/assets/posts/Reverse Cheat Sheet/S1nruHTza.png)
    ![](/assets/posts/Reverse Cheat Sheet/rkjwuBTza.png)
* \[Shift+F1\]: show 出 Local Type 視窗
    ![](/assets/posts/Reverse Cheat Sheet/S1ikDa5_n.png)
* \[Shift+F12\]: 開啟 Strings 視窗
    ![](/assets/posts/Reverse Cheat Sheet/HybvLzo_2.png)
* 對某一個數值按 m: ENUM 這個功能就是在替換一些常見的 windows API 參數，讓原本的純數字可以用文字表示，這樣比較好懂 API 的操作，逆向會更順暢(補充說明：IDA 有收錄很多 MSDN 上的一些 API，他每一個參數表示的文字，例如[這一篇](https://learn.microsoft.com/en-us/windows/win32/Memory/memory-protection-constants)底下有顯示很多 Constant/value 的對應，而正常情況下 IDA 會顯示的是 value，如果要把它換成 Constant 文字的表達式就可以用到 ENUM 這個功能)，又例如:

    目前已經知道`CreateToolhelp32Snapshot(2, 0);`中的 2 的意義是`TH32CS_SNAPPROCESS`(可以參考[MSDN](https://learn.microsoft.com/zh-tw/windows/win32/api/tlhelp32/nf-tlhelp32-createtoolhelp32snapshot#parameters))，此時就可以直接按 m 之後再選擇`TH32CS_SNAPPROCESS`
    ![](/assets/posts/Reverse Cheat Sheet/B1Rn5Q6G6.png)
* \[Alt+M/Ctrl+M\]: 前者是註冊書籤，後者是察看並選擇標籤，可以快速跑到標示的地址
* \[Ctrl+E\]: 如果是分析 DLL file，可能會有很多不同的 entry point，利用這個 shortcut 可以顯示目前有幾個 entry point，很方便
    ![](/assets/posts/Reverse Cheat Sheet/ryJw-C6Ga.png)

* \[Shift+E\]: 如何快速把 bytes dump 出來
    1. 選擇要輸出的 bytes
        ![](/assets/posts/Reverse Cheat Sheet/Syc9UkTM6.png)
    2. 按\[Shift+E\]，跳出的視窗選擇想要的格式，再直接複製即可
        ![](/assets/posts/Reverse Cheat Sheet/SJ7a8ypfT.png)
* 如果函式沒有 return 東西的話，可以右鍵該函示，選擇`Remove return value`或是 Shift+Del
    ![](/assets/posts/Reverse Cheat Sheet/HkRk3JpG6.png)

### Plugin
* \[Alt+Shift+S\](ret-sync): 可以 sync 各種 dubbuger 和 IDA
* \[Ctrl+Alt+F\](findcrypt): 可以顯示潛在的加密演算法

## x64dbg 常用快捷鍵
* \[F2\]: 設定中斷點
* \[F4\]: Run / Continue 到當前選取的 assembly
* \[F7\]: 步入
* \[F8\]: 步過
* \[F9\]: 繼續執行
* \[Ctrl+F9\]: 執行到 ret
* \[Ctrl+G\]: goto
* \[Space\]: **修改組譯**
* \[Alt+a\]: Attach process
* 符號視窗: 看到這支程式有用到那些 API Module(.dll)
* 如果遇到 TLS Callback 類型的 program，可以在`選項/偏好設定/事件`中勾選要在`User TLS Callbacks`中斷

### 如何 dump memory
可以參考[Simple-Reverse-0x13(Lab-Meow)]({{base.url}}/Simple-Reverse-0x13(Lab-Meow)/)，就是直接用 Scylla 中`File/Dump Memory`處理

## Process 相關的操作與資訊 (SysinternalSuite)
有關 SysinternalSuite 可以直接參考[Misc Cheat Sheet]({{base.url}}/Misc-Cheat-Sheet#Sysinternal)
* [ProcDot](https://www.procdot.com/): 結合 Process Monitor 和 Wireshark 的分析工具，並且**可視化**分析的結果
    
## Anti-Revese
* Scylla Hide

### Exception Handler
也是一種 Anti-Debug 的技巧，因為 debugger 通常都會 catch 來自 main program 的 Exception，所以 programmer 可以寫一個條件，註冊 exception handler，如果這個 exception 被 catch，那就代表有人嘗試使用 debugger，參考[CSDN-反調試- SetUnhandledExceptionFilter ](https://blog.csdn.net/Simon798/article/details/107298726?fromshare=blogdetail&sharetype=blogdetail&sharerId=107298726&sharerefer=PC&sharesource=bernie6401&sharefrom=from_link)
```c++
// Test_Console_1.cpp : 此文件包含 "main" 函数。程序执行将在此处开始并结束。

#include <iostream>
#include <Windows.h>

using namespace std;

// 如果有调试器，则不会执行这个函数
BOOL bIsBeinDbg = TRUE;
LONG WINAPI UnhandledExcepFilter(PEXCEPTION_POINTERS pExcepPointers){
    bIsBeinDbg = FALSE;
    return EXCEPTION_CONTINUE_EXECUTION;
}

int main()
{
    // 注册异常处理函数
    LPTOP_LEVEL_EXCEPTION_FILTER Top = SetUnhandledExceptionFilter(UnhandledExcepFilter);

    // 主动抛出一个异常
    RaiseException(EXCEPTION_FLT_DIVIDE_BY_ZERO, 0, 0, NULL);

    if (bIsBeinDbg == TRUE) {
        cout << "发现调试器！" << endl;
    }
    else {
        cout << "没有调试器！" << endl;
    }

main_end:
    getchar();
    return 0;
}
```
以上的部分是 programmer 自己註冊一個 handler 串上去 SEH(Structured Exception Handling)，本質上是一個鏈狀結構體，會不斷 Match Exception ，如果沒有 Match 就往下一個 Block 移動繼續做 Matching

#### 解法
看懂程式流程在哪裡被 catch
* 做 Patch
* 手動繞過
* 直接改 Register

### Anti-Debug
* 比較時間差，在程式的各種地方插入檢查時間與製造 Delay
* Win32 API
    * IsDebuggerPresent(): <span style="background-color: yellow">x96dbg 的 Attach([Alt+A])功能可以 bypass IsDebuggerPresent</span>
    * CheckRemoteDebuggerPresent()
    * RtlQueryProcessHeapInformation()
    * RtlQueryProcessDebugInformation()
    * NtQuerySystemInformation()
    * NtQueryInformationProcess(): 這個 API 可以 Query 很多種類的 Process Information，更詳細的就看講義

#### 比較時間差解法
* 做 Patch 直接把 Timer, Sleep 相關的東西全都 NOP 掉
* Hook 時間函數做 Speed Hack 讓時間變快
    * 可以用 CheatEngine 做 SpeedHack
    * 但要注意 Debugger 不能共存這件事情

#### Win32 API 解法
Hook 掉這些 Function 就好，讓回傳值跟沒被 Debug 的數值一樣，但隨便 Hook 也會有機會被發現

### Anti-Disassembler: 讓 Disassembler 壞掉的小技巧
* 針對線性掃描: 因為指令集密度很高，如果在程式中製造 Offset…，可能會解出看起來對的程式碼，但行為可能根本不一樣
* 針對 Control-flow Based Disassembler: 因為這種 Disassembler 會根據 Control-Flow 做追蹤，如果利用假的 jmp 指令來跳躍，可以使分析頭跳到奇怪的地方，然後就解壞了

#### 解法
* 把解析壞掉的部分 Undefine 掉，找到對的 Code 開始點再標記回去，就是 IDA 的`u`,`c`的功能應用

### Anti-Attach: 
在 Windows 下，ntdll 有一個函數可以用來做到 Anti-Attach → **DbgUiRemoteBreakin**

### Packing
* 加密殼: Themida, VMProtect, ASProtect
* 壓縮殼: UPX, ASPack
    * [UPX Packer](https://github.com/upx/upx/releases/tag/v4.0.2)
        ```bash
        $ upx -d {filename}`
        ```
* VM 殼: 將程式變成另外一種客製化的 Bytecode 並跑在 VM 裡面，e.g. VMProtect, Themida

#### 脫殼方式
1. 找工具
2. 如果看懂殼的邏輯就手動脫殼
3. 動態脫殼：等動態跑起來後，程式邏輯被解密就直接 dump memory

### Obfuscation
* 通過 Obfuscator 將程式碼扭成麻花，e.g. 編譯器優化
* 參雜垃圾 Code
* 在 Control-Flow Graph 上面畫畫的 REPsych, Artfuscator
* 把 Control-Flow 變成一直線的 Movfuscator
* 將 if 這種 branch 攤平 → 用一個 loop 加 switch 來做分支攤平
* 將程式碼小片段變成某種 State Machine
* 一些將程式碼片段搞消失的方法
* 通過各種加載手段來映射片段的程式碼 → VirtualAlloc, VirtualProtect, mmap, mprotect
* 把程式切成小份到處亂丟，要用的時候再解包出來 map 到記憶體上