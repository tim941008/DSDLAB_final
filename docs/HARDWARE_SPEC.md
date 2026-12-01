# Hardware Specification — THE LAST LIGHT（最後一盞燈）

> [!NOTE]
> 本文件依據 **SMIMS VLA-USB Hardware Installation Manual v3.10** 與 **數位系統設計實習 Lecture 9 簡報** 彙整，所有關鍵硬體與 VeriInstrument 元件規格皆已確認並鎖定於 [rtl/main.qsf](../rtl/main.qsf)。

---

## 1. FPGA 開發板與工具鏈

| 項目 | 狀態 / 規格 |
|---|---|
| FPGA 開發板型號 | **SMIMS VLA-USB（VeriLite Altera USBFPGA board）**（已確認） |
| FPGA 晶片型號 | **Altera Cyclone EP1C6Q240C8**（5,980 LEs, 20 M4K RAM blocks, 2 PLLs）（已確認） |
| 系統輸入時脈腳位 | `clk` = **`PIN_28`**（由 VeriInstrument 軟體透過 USB 提供）（已確認） |
| 系統輸入時脈頻率 | **可調整**（於 VeriInstrument `Go [___] Hz` 設定；預設以 `1000 Hz` 參數化設計，可視需求調整 `CLK_FREQ_HZ`）（已確認） |
| PC 虛擬 I/O 介面 | USB 2.0 連接 **SMIMS VeriInstrument**：提供 **54 inputs (`input0`..`input53`)** 與 **54 outputs (`output0`..`output53`)**（已確認） |
| 板載周邊（備用） | 8 LEDs `D0..D7` (Low Active)、2 Push Buttons `BT0..BT1` (Low Active)、2 DIP Switches `SW0..SW1` (Low Active)、RS232、40-pin General I/O `J5` |
| FPGA 開發工具 | **Altera Quartus II 9.0 (Build 132 SJ Web Edition)** + **SMIMS VeriInstrument**（已確認；頂層模組名稱固定為 `main`） |
| 本機模擬工具 | Icarus Verilog (`iverilog`), `vvp`, `GTKWave`（位於 `C:\iverilog\`） |

---

## 2. 16×16 單色紅色 LED Matrix（VeriInstrument 元件）

| 項目 | 狀態 / 規格 |
|---|---|
| 元件來源 | SMIMS VeriInstrument 內建 `16x16 Matrix LED` OUTPUT 元件（已確認於 Help 目錄存在） |
| 解析度與顏色 | 16 × 16 單色紅色，僅 ON / OFF，無 RGB、無 PWM（已確認） |
| 參考規格（簡報中 8×8 範例） | 直驅 Row / Column 掃描、High Active（`C7..C0` 左至右、`R0..R7` 上至下） |
| `16x16 Matrix LED` 確切位寬、腳位順序與極性 | **已確認（32-bit：`M_C[15:0]` + `M_R[15:0]`，High Active）**：`main.v` 採用 `ROW_ACTIVE_HIGH=1`, `COL_ACTIVE_HIGH=1`, `COL_MSB_LEFT=1` 對接 VeriInstrument `Matrix LED 16x16` |

---

## 3. 文字型 LCD（VeriInstrument 元件）

已由 Lecture 9 簡報（VeriInstrument Help `Text LCD display`）完整確認：

| 項目 | 規格（已確認） |
|---|---|
| 元件名稱 | VeriInstrument `Text LCD display`（2 × 16 LCD panel，**High Active**） |
| 總位元寬度 | **12 bits**（輸出至 `output` 腳位） |
| 腳位定義 | Pin 1–8：`DB0`–`DB7`（資料/指令）<br>Pin 9：`RS`（`0`=Command, `1`=Data）<br>Pin 10：`R/W`（`0`=Write, `1`=Not function）<br>Pin 11：`EN`（**`1 → 0` 負緣觸發寫入**）<br>Pin 12：`RST`（`1`=清除整個畫面並將游標歸回左上角 Home） |
| 自動移位 | 每次寫入字元後，位址自動移至下一格（由左至右、由上至下） |
| 控制指令（`RS=0, R/W=0`） | `0xFC` 隱藏游標、`0xFD` 顯示游標、`0xFF` 顯示並閃爍游標、`0xFB` 字元閃爍、`0xF7` 字元反白、`0xEF` 預設字元 |
| **字元編碼規則** | **非標準 ASCII！** 查表驗證為 `LCD_CODE = ASCII - 8'h20`（例：`space=0x00`, `'!'=0x01`, `'+'=0x0B`, `'0'=0x10`, `':'=0x1A`, `'A'=0x21`, `'Z'=0x3A`, `'a'=0x41`, `'z'=0x5A`；`0x5F`–`0xFF` 皆為空白） |
| 顯示寬度限制 | **每行嚴格 16 字元**（共 2 行 = 32 字元） |

---

## 4. 按鈕輸入

| 項目 | 狀態 / 規格 |
|---|---|
| 可用輸入通道 | VeriInstrument 提供最多 54 組虛擬輸入（`input0`..`input53`）；板載另提供 2 顆實體按鈕 `BT0` (`PIN_132`)、`BT1` (`PIN_133`)（皆為 Low Active） |
| 本專題按鈕配置 | **已確認共 7 顆獨立按鈕**：4 方向鍵（`up`/`down`/`left`/`right`）+ 3 系統鍵（`start`/`pause`/`rst`），對應 `input0, 1, 3`–`7`（`input2` 保留） |
| 按鈕來源與有效極性 | **Active-High（按下為 `1`）**（VeriInstrument 虛擬按鈕透過 `input0..53`）（已確認） |
