# Pin Assignment — THE LAST LIGHT（最後一盞燈）

> [!NOTE]
> 腳位編號依據 **SMIMS VLA-USB Hardware Installation Manual v3.10（Section 5. FPGA Pin Table）** 整理。
> 確切的邏輯訊號對 `input0..53` / `output0..53` 對應，將於確認 `16x16 Matrix LED` 腳位順序、按鈕配置與 FPGA 晶片型號後鎖定並產生 `.qsf`。

---

## 1. 系統時脈（已確認）

| 邏輯訊號 | FPGA 腳位 | 說明 |
|---|---|---|
| `clk` | `PIN_28` | User circuit clock pin（由 VeriInstrument 提供） |

---

## 2. VLA-USB 虛擬輸入腳位表（`input0`–`input53`，連接 PC / VeriInstrument）

| 通道 | FPGA 腳位 | 通道 | FPGA 腳位 | 通道 | FPGA 腳位 |
|---|---|---|---|---|---|
| `input0` | `PIN_226` | `input18` | `PIN_88` | `input36` | `PIN_104` |
| `input1` | `PIN_225` | `input19` | `PIN_93` | `input37` | `PIN_105` |
| `input2` | `PIN_224` | `input20` | `PIN_39` | `input38` | `PIN_106` |
| `input3` | `PIN_223` | `input21` | `PIN_38` | `input39` | `PIN_107` |
| `input4` | `PIN_222` | `input22` | `PIN_215` | `input40` | `PIN_201` |
| `input5` | `PIN_219` | `input23` | `PIN_214` | `input41` | `PIN_200` |
| `input6` | `PIN_218` | `input24` | `PIN_213` | `input42` | `PIN_197` |
| `input7` | `PIN_217` | `input25` | `PIN_208` | `input43` | `PIN_196` |
| `input8` | `PIN_216` | `input26` | `PIN_207` | `input44` | `PIN_195` |
| `input9` | `PIN_77` | `input27` | `PIN_206` | `input45` | `PIN_194` |
| `input10` | `PIN_78` | `input28` | `PIN_203` | `input46` | `PIN_193` |
| `input11` | `PIN_79` | `input29` | `PIN_202` | `input47` | `PIN_188` |
| `input12` | `PIN_82` | `input30` | `PIN_94` | `input48` | `PIN_187` |
| `input13` | `PIN_83` | `input31` | `PIN_95` | `input49` | `PIN_186` |
| `input14` | `PIN_84` | `input32` | `PIN_98` | `input50` | `PIN_108` |
| `input15` | `PIN_85` | `input33` | `PIN_99` | `input51` | `PIN_113` |
| `input16` | `PIN_86` | `input34` | `PIN_100` | `input52` | `PIN_114` |
| `input17` | `PIN_87` | `input35` | `PIN_101` | `input53` | `PIN_115` |

---

## 3. VLA-USB 虛擬輸出腳位表（`output0`–`output53`，連接 PC / VeriInstrument）

預計資源評估：`16x16 Matrix LED`（預計 32 bits）+ `Text LCD display`（已確認 12 bits）= **44 outputs** ≤ 54 outputs（充裕）。

| 通道 | FPGA 腳位 | 通道 | FPGA 腳位 | 通道 | FPGA 腳位 |
|---|---|---|---|---|---|
| `output0` | `PIN_60` | `output18` | `PIN_23` | `output36` | `PIN_62` |
| `output1` | `PIN_59` | `output19` | `PIN_21` | `output37` | `PIN_63` |
| `output2` | `PIN_58` | `output20` | `PIN_20` | `output38` | `PIN_64` |
| `output3` | `PIN_57` | `output21` | `PIN_19` | `output39` | `PIN_65` |
| `output4` | `PIN_56` | `output22` | `PIN_18` | `output40` | `PIN_66` |
| `output5` | `PIN_55` | `output23` | `PIN_17` | `output41` | `PIN_67` |
| `output6` | `PIN_54` | `output24` | `PIN_16` | `output42` | `PIN_68` |
| `output7` | `PIN_53` | `output25` | `PIN_15` | `output43` | `PIN_73` |
| `output8` | `PIN_50` | `output26` | `PIN_14` | `output44` | `PIN_2` |
| `output9` | `PIN_49` | `output27` | `PIN_13` | `output45` | `PIN_238` |
| `output10` | `PIN_48` | `output28` | `PIN_12` | `output46` | `PIN_237` |
| `output11` | `PIN_47` | `output29` | `PIN_11` | `output47` | `PIN_236` |
| `output12` | `PIN_46` | `output30` | `PIN_8` | `output48` | `PIN_235` |
| `output13` | `PIN_45` | `output31` | `PIN_7` | `output49` | `PIN_234` |
| `output14` | `PIN_44` | `output32` | `PIN_6` | `output50` | `PIN_233` |
| `output15` | `PIN_43` | `output33` | `PIN_5` | `output51` | `PIN_74` |
| `output16` | `PIN_42` | `output34` | `PIN_4` | `output52` | `PIN_75` |
| `output17` | `PIN_41` | `output35` | `PIN_61` | `output53` | `PIN_76` |

---

## 4. 板載周邊腳位參考（PCB 實體）

- **LED（Low Active）**：`D0`=`PIN_122`, `D1`=`PIN_123`, `D2`=`PIN_124`, `D3`=`PIN_125`, `D4`=`PIN_126`, `D5`=`PIN_127`, `D6`=`PIN_128`, `D7`=`PIN_131`
- **Switch（Low Active）**：`SW0`=`PIN_134`, `SW1`=`PIN_135`
- **Button（Low Active）**：`BT0`=`PIN_132`, `BT1`=`PIN_133`

---

## 5. 本專題邏輯訊號配置（已鎖定，100% 對齊 `rtl/main.qsf` 與頂層 `main`）

### 5.1 VLA-USB 腳位預算總覽（Pin Budget）

| 資源類型 | 上限 | 目前已分配（`main.qsf`） | 剩餘可用 | 狀態 |
|---|---:|---:|---:|---|
| 系統時脈 (`clk`) | 1 | 1 (`PIN_28`) | 0 | ✅ 剛好 |
| VeriInstrument 虛擬輸入 (`input0`–`input53`) | 54 | 7 (`input0, 1, 3`–`7`) | **47** | ✅ 極充裕 |
| VeriInstrument 虛擬輸出 (`output0`–`output53`) | 54 | **44** (`output0`–`output43`) | **10** (`output44`–`output53`) | ✅ 充裕 |
| 頂層 `main.v` 總 Port 數（零未綁定腳位） | 185 | **52**（1 clk + 7 inputs + 44 outputs） | 133 | ✅ 100% 綁定 |

> [!NOTE]
> 原本保留於 `main.v` 的未綁定除錯埠（`LEDR[9:0]`、`HEX1[6:0]`、`HEX0[6:0]`，共 24 bits）已全面移除，確保 Quartus II Fitter 不會自動配置未預期的實體腳位。能源與遊戲狀態統一由 12-bit Text LCD 顯示。

### 5.2 已鎖定腳位表（對齊 `rtl/main.qsf`，所有匯流排皆為 LSB → MSB）

- **Clock**：`CLOCK_50` → `PIN_28`（`CLK_FREQ_HZ = 1000`）
- **Inputs (`input0, 1, 3`–`7`，Active-High；`input2` 保留未使用)**：
  - `input0`=`PIN_226` (`left`)、`input1`=`PIN_225` (`pause`)、`input3`=`PIN_223` (`right`)
  - `input4`=`PIN_222` (`rst`)、`input5`=`PIN_219` (`start`)、`input6`=`PIN_218` (`up`)、`input7`=`PIN_217` (`down`)
- **16×16 Matrix LED (`output0`–`output31`，High Active)**：
  - `M_C[0..15]` (`output0`–`output15`) → `PIN_60, 59, 58, 57, 56, 55, 54, 53, 50, 49, 48, 47, 46, 45, 44, 43`
    - 對應 `led_matrix_driver`（`COL_MSB_LEFT=1`）：`M_C[15]` 為最左欄（`x=0`），`M_C[0]` 為最右欄（`x=15`）；對齊 VeriInstrument `Matrix LED 16x16` `COMPBITPOS 0..15`。
  - `M_R[0..15]` (`output16`–`output31`) → `PIN_42, 41, 23, 21, 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 8, 7`
    - 對應 `led_matrix_driver`：`M_R[0]` 為最上列（`y=0`），`M_R[15]` 為最下列（`y=15`）；對齊 VeriInstrument `Matrix LED 16x16` `COMPBITPOS 16..31`。
- **12-bit Text LCD (`output32`–`output43`，嚴格對齊 VeriInstrument Pin 1~12)**：
  - Pin 1–8：`lcd_db[0..7]` (`output32`–`output39`，**LSB → MSB**) → `PIN_6, 5, 4, 61, 62, 63, 64, 65`
  - Pin 9：`lcd_rs` (`output40`) → `PIN_66`
  - Pin 10：`lcd_rw` (`output41`) → `PIN_67`
  - Pin 11：`lcd_en` (`output42`) → `PIN_68`
  - Pin 12：`lcd_rst` (`output43`) → `PIN_73`

---

## 6. VeriInstrument 元件設定對照表

在 SMIMS VeriInstrument 匯入 `rtl/main.qsf` 後，請依照下表配置元件與時脈：

| VeriInstrument 元件名稱 | 方向 | Bit Width | 對應頂層訊號 | VLA-USB 通道範圍 | 說明 / 備註 |
|---|---|---:|---|---|---|
| **Clock (`Go [___] Hz`)** | Clock | 1 | `CLOCK_50` | `clk` (`PIN_28`) | 請設定為 **`Go 1000 Hz`**（對齊 `CLK_FREQ_HZ = 1000`） |
| **Push Button** (×7) | INPUT | 1 × 7 | `left` | `input0` (`PIN_226`) | 向左移動（Active-High） |
| | INPUT | | `pause` | `input1` (`PIN_225`) | 暫停 / 繼續（Active-High） |
| | INPUT | | `right` | `input3` (`PIN_223`) | 向右移動（Active-High） |
| | INPUT | | `rst` | `input4` (`PIN_222`) | 硬體重置 / 重新開始（任何狀態皆回 `TITLE`） |
| | INPUT | | `start` | `input5` (`PIN_219`) | 開始 / 繼續（Active-High） |
| | INPUT | | `up` | `input6` (`PIN_218`) | 向上移動（Active-High） |
| | INPUT | | `down` | `input7` (`PIN_217`) | 向下移動（Active-High） |
| **Matrix LED 16x16** | OUTPUT | 32 | `M_C[0..15]`, `M_R[0..15]` | `output0`–`output31` | `output0..15` 接 `M_C[0..15]`（Col），`output16..31` 接 `M_R[0..15]`（Row） |
| **Text LCD display** | OUTPUT | 12 | `lcd_db[0..7]`, `lcd_rs`, `lcd_rw`, `lcd_en`, `lcd_rst` | `output32`–`output43` | Pin 1–8=`lcd_db[0..7]`、Pin 9=`lcd_rs`、Pin 10=`lcd_rw`、Pin 11=`lcd_en`、Pin 12=`lcd_rst` |
