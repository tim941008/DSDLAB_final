# System Architecture — THE LAST LIGHT（最後一盞燈）

## 1. 系統總覽

本專案採用完全同步（Fully Synchronous）、單一時脈域（Single Clock Domain）之模組化 Verilog-2001 架構。所有慢速事件（按鈕防彈跳、動畫閃爍、LED Matrix 掃描、LCD 時序）皆透過 **Clock Enable** 訊號控制，不在一般遊戲邏輯中分頻產生衍生時脈（Derived Clock）。

---

## 2. 系統方塊圖

```mermaid
flowchart LR
    subgraph Common["Common Infrastructure"]
        RST[reset_sync]
        CLKDIV[clock_divider\nClock Enables]
    end

    subgraph Input["Input Subsystem"]
        DB[button_debounce]
        BC[button_controller]
        MD[move_decoder]
    end

    subgraph Game["Game Core Subsystem"]
        FSM[game_fsm]
        PC[player_controller]
        MM[map_manager]
        CD[collision_detector]
        EM[exploration_memory]
        EN[energy_manager]
        IM[item_manager]
    end

    subgraph Display["Display Subsystem"]
        MR[map_renderer]
        AC[animation_controller]
        LED[led_matrix_driver]
        LCD[lcd_controller]
    end

    BTN_IN([Physical Buttons]) --> DB --> BC --> MD
    BC --> FSM
    MD --> CD
    PC --> CD
    MM --> CD
    CD --> PC
    CD --> EN
    PC --> EM
    PC --> IM
    IM --> EN
    IM --> FSM
    EN --> FSM
    FSM --> PC
    FSM --> EM
    FSM --> EN
    FSM --> IM

    MM --> MR
    EM --> MR
    PC --> MR
    IM --> MR
    AC --> MR
    MR --> LED --> LED_OUT([16x16 LED Matrix])

    FSM --> LCD
    EN --> LCD
    IM --> LCD
    LCD --> LCD_OUT([Character LCD])

    CLKDIV -.-> DB
    CLKDIV -.-> AC
    CLKDIV -.-> LED
    CLKDIV -.-> LCD
```

---

## 3. 資料夾架構

```text
DSDLAB/
├── rtl/
│   ├── top/
│   │   └── top_last_light.v          # 頂層整合模組
│   ├── common/
│   │   ├── reset_sync.v              # 非同步重設同步釋放（極性待硬體確認）
│   │   └── clock_divider.v           # 產生各子系統 Clock Enable（計數值待時脈確認）
│   ├── input/
│   │   ├── button_debounce.v         # 2-FF 同步 + 防彈跳 + 單脈衝事件
│   │   ├── button_controller.v       # 整合方向與系統控制按鍵
│   │   └── move_decoder.v            # 方向編碼與移動請求產生
│   ├── game/
│   │   ├── game_fsm.v                # 單一權威遊戲狀態機
│   │   ├── map_manager.v             # 固定 16x16 迷宮唯讀資料
│   │   ├── collision_detector.v      # 下一步座標計算、邊界與牆壁檢查
│   │   ├── player_controller.v       # 玩家 (x, y) 座標暫存與更新
│   │   ├── exploration_memory.v      # 256-bit 永久探索記憶（3x3 更新）
│   │   ├── item_manager.v            # 電池位置/狀態與出口位置管理
│   │   └── energy_manager.v          # 能源計數、加減與飽和控制
│   └── display/
│       ├── animation_controller.v    # 玩家/電池/出口閃爍節奏產生器
│       ├── map_renderer.v            # 遊戲狀態轉 16x16 frame buffer
│       ├── led_matrix_driver.v       # 16x16 LED 驅動（介面待硬體確認）
│       └── lcd_controller.v          # 文字 LCD 驅動（介面待硬體確認）
├── sim/
│   ├── tb_player_controller.v
│   ├── tb_map_manager.v
│   ├── tb_energy_manager.v
│   ├── tb_exploration_memory.v
│   └── tb_game_system.v
├── constraints/                      # 腳位約束檔（待硬體確認後建立）
└── docs/
    ├── GDD.md
    ├── ARCHITECTURE.md
    ├── MODULE_SPEC.md
    ├── TEST_PLAN.md
    ├── HARDWARE_SPEC.md
    ├── PIN_ASSIGNMENT.md
    └── PROJECT_SETUP.md
```

---

## 4. 時序與單一寫入權原則

1. **時脈域**：全系統使用單一系統時脈 `clk`（頻率待確認）。
2. **Reset 規範**：透過 `reset_sync` 統一產生系統內部同步/非同步重設訊號（極性待硬體確認後全模組統一）。
3. **單一狀態寫入權（Single Owner）**：
   - `game_state` 僅由 `game_fsm` 寫入。
   - `player_x`, `player_y` 僅由 `player_controller` 寫入。
   - `explored_map` 僅由 `exploration_memory` 寫入。
   - `energy` 僅由 `energy_manager` 寫入。
   - `battery_collected` 僅由 `item_manager` 寫入。
4. **單步移動交易時序（Single-Cycle Move Transaction）**：
   - 在 `PLAYING` 狀態且 `energy > 0` 時，若收到單週期 `move_valid`：
     1. `collision_detector`（組合邏輯）根據 `(player_x, player_y)`、`move_dir` 與 `map_manager` 立即判定 `move_ok` 與 `(next_x, next_y)`。
     2. `item_manager`（組合邏輯）檢查 `(next_x, next_y)` 是否命中未領取電池（`battery_hit`）或出口（`exit_reached`）。
     3. 在下一個 `clk` 上升緣，若 `move_ok == 1`：
        - `player_controller` 更新座標為 `(next_x, next_y)`。
        - `exploration_memory` 將 `(next_x, next_y)` 周圍 3×3 寫入 `explored_map`。
        - `item_manager` 標記對應 `battery_collected` bit 為 1。
        - `energy_manager` 同時依據 `move_ok` 與 `battery_hit` 執行 `-1`（若命中電池則 `+20`）並限制於 `[0, 100]`。
        - `game_fsm` 依據 `exit_reached` 與更新後能源歸零條件進行狀態轉換（若同時抵達出口且能源歸零，需確認優先順序——預設抵達出口優先判定 `VICTORY`，或於 Phase 6/7 明確驗證）。

---

## 5. 硬體抽象邊界

以下模組依賴尚未確認之硬體規格，目前保留抽象介面，待 Phase 0 硬體確認完成後再實作實體驅動：

- `led_matrix_driver.v`：輸入為標準 256-bit `frame_buffer`（`index = y * 16 + x`，`1=ON`, `0=OFF`）；輸出腳位與掃描協定待硬體確認。
- `lcd_controller.v`：輸入為遊戲狀態、能源數值與提示旗標；實體介面（HD44780 4-bit / 8-bit / I2C / SPI）待硬體確認。
- `button_debounce.v` / `reset_sync.v`：按鈕與重設有效極性（Active-High / Active-Low）待硬體確認。
- `clock_divider.v`：除頻計數上限依實際系統時脈頻率參數化（`parameter CLK_FREQ_HZ`）。
