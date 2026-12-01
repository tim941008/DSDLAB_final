# System Architecture — THE LAST LIGHT（最後一盞燈）

## 1. 系統總覽

本專案採用完全同步（Fully Synchronous）、單一時脈域（Single Clock Domain）之模組化 Verilog-2001 架構。所有慢速事件（按鈕防彈跳、動畫閃爍、LED Matrix 掃描、LCD 時序）皆透過 **Clock Enable** 訊號控制，不在一般遊戲邏輯中分頻產生衍生時脈（Derived Clock）。

---

## 2. 系統方塊圖

```mermaid
flowchart LR
    subgraph Common["Common Infrastructure"]
        RST[reset_sync]
        CLKDIV["clock_divider<br/>(Clock Enables)"]
    end

    subgraph Input["Input Subsystem"]
        DB[button_debounce]
        BC[button_controller]
        MD[move_decoder]
    end

    subgraph Game["Game Core Subsystem"]
        FSM[game_fsm]
        MG[maze_generator]
        MM[map_manager]
        CD[collision_detector]
        PC[player_controller]
        EM[exploration_memory]
        IM[item_manager]
        EN[energy_manager]
    end

    subgraph Display["Display Subsystem"]
        AC[animation_controller]
        MR[map_renderer]
        LED[led_matrix_driver]
        LCD[lcd_controller]
    end

    BTN_IN(["7 Buttons<br/>(UP/DOWN/LEFT/RIGHT/START/PAUSE/RST)"]) --> DB --> BC --> MD
    BTN_IN --> RST
    BC --> FSM
    MD --> CD

    FSM -- "gen_start" --> MG
    MG -- "gen_done" --> FSM
    MG -- "clear_all / wr1 / wr2" --> MM
    MG -- "bat0..2 / exit (x, y)" --> IM

    PC --> CD
    MM --> CD
    FSM -- "move_allow" --> CD
    CD -- "step_valid / next_x,y" --> PC
    CD -- "step_valid / next_x,y" --> EM
    CD -- "step_valid / next_x,y" --> IM
    CD -- "step_valid" --> EN
    CD -- "step_valid" --> AC

    PC --> IM
    IM -- "battery_pickup_now" --> EN
    IM -- "at_exit" --> FSM
    EN -- "out_of_energy" --> FSM

    FSM -- "game_init / enables" --> PC
    FSM -- "game_init / explore_en" --> EM
    FSM -- "game_init / item_en" --> IM
    FSM -- "game_init / init_energy / energy_en" --> EN

    MM --> MR
    EM --> MR
    PC --> MR
    IM --> MR
    AC --> MR
    FSM -- "preview_mode / reveal_map / display_en" --> MR
    MR --> LED --> LED_OUT(["16x16 LED Matrix<br/>(M_C, M_R)"])

    FSM -- "game_state / level_bcd" --> LCD
    EN -- "energy / low_energy" --> LCD
    IM -- "battery_picked_pulse" --> LCD
    LCD --> LCD_OUT(["12-bit Text LCD<br/>(2x16)"])

    CLKDIV -.-> DB
    CLKDIV -.-> AC
    CLKDIV -.-> LED
    CLKDIV -.-> LCD
```

---

## 3. 資料夾架構

```text
DSDLAB/
├── README.md
├── rtl/
│   ├── main.qpf                          # Quartus II 9.0 專案檔
│   ├── main.qsf                          # Quartus II 9.0 腳位與來源檔設定（EP1C6Q240C8）
│   ├── Default4.dkp                      # VeriInstrument 元件面板配置檔
│   ├── top/
│   │   ├── main.v                        # 正式頂層整合模組（1 clk + 7 inputs + 44 outputs）
│   │   ├── top_phase1_led_test.v         # Phase 1 LED Matrix 獨立測試頂層
│   │   ├── top_phase3_player_test.v      # Phase 3 玩家移動獨立測試頂層
│   │   ├── top_phase4_maze_test.v        # Phase 4 迷宮與碰撞獨立測試頂層
│   │   ├── top_phase5_explore_test.v     # Phase 5 探索記憶獨立測試頂層
│   │   └── top_phase6_energy_test.v      # Phase 6 能源與電池獨立測試頂層
│   ├── common/
│   │   ├── reset_sync.v                  # 非同步重設、同步釋放（Active-High）
│   │   └── clock_divider.v               # 單週期 Clock Enable 產生器（預設 1000 Hz）
│   ├── input/
│   │   ├── button_debounce.v             # 2-FF 同步 + 防彈跳 + 單週期事件脈衝
│   │   ├── button_controller.v           # 整合四方向與系統控制按鍵
│   │   └── move_decoder.v                # 四方向編碼並拒絕同時多向輸入
│   ├── game/
│   │   ├── game_fsm.v                    # 7 狀態遊戲狀態機與 2 位數 BCD 關卡計數（01–99）
│   │   ├── maze_generator.v              # 16-bit LFSR + 7×7 Growing-Tree 隨機迷宮、防長條破牆、電池與右下三角出口生成
│   │   ├── map_manager.v                 # 16×16 可寫入迷宮陣列與雙埠組合查詢
│   │   ├── collision_detector.v          # 組合邏輯目標座標、邊界與牆壁檢查
│   │   ├── player_controller.v           # 玩家 (x, y) 座標暫存與更新
│   │   ├── exploration_memory.v          # 16×16 永久探索記憶（3×3 邊界裁切更新）
│   │   ├── item_manager.v                # 3 顆動態隨機電池與右下三角隨機出口狀態管理
│   │   └── energy_manager.v              # 能源計數、單步加減與 [0, 100] 飽和控制
│   └── display/
│       ├── animation_controller.v        # 8 Hz 基準之玩家/電池/出口閃爍節奏產生器
│       ├── map_renderer.v                # 依 scan_row 即時合成 16-bit 像素（含 PREVIEW/結束揭露）
│       ├── led_matrix_driver.v           # 16×16 LED 矩陣掃描驅動（High Active）
│       ├── led_pattern_gen.v             # Phase 1 測試圖樣產生器
│       └── lcd_controller.v              # VeriInstrument 12-bit 2×16 文字型 LCD 控制器
├── sim/
│   ├── tb_led_matrix_driver.v            # Phase 1 顯示驅動與除頻測試
│   ├── tb_button_input.v                 # Phase 2 按鍵防彈跳與解碼測試
│   ├── tb_player_controller.v            # Phase 3 移動、邊界與動畫測試
│   ├── tb_map_manager.v                  # Phase 4 迷宮、碰撞與 Renderer（含結束揭露）測試
│   ├── tb_exploration_memory.v           # Phase 5 永久探索記憶測試
│   ├── tb_energy_manager.v               # Phase 6 能源、電池與出口測試
│   ├── tb_maze_generator.v               # 隨機迷宮生成與 BFS 100% 連通性測試
│   └── tb_game_system.v                  # 全系統整合、9 組 LCD 畫面與多關卡測試
├── constraints/                          # 預留額外時序/約束目錄（正式腳位位於 rtl/main.qsf）
└── docs/
    ├── GAME_INTRO.md
    ├── GDD.md
    ├── ARCHITECTURE.md
    ├── MODULE_SPEC.md
    ├── HARDWARE_SPEC.md
    ├── PIN_ASSIGNMENT.md
    └── TEST_PLAN.md
```

---

## 4. 時序與單一寫入權原則

1. **時脈域**：全系統使用單一系統時脈 `CLOCK_50`（接 `PIN_28`，由 VeriInstrument 提供，參數化預設 `CLK_FREQ_HZ = 1000` Hz）。
2. **Reset 規範**：外部 `rst`（Active-High）經 `reset_sync` 轉換為非同步觸發、同步釋放的內部 Active-High `rst_sync_w`，全模組統一使用；另由 `game_fsm` 產生同步單週期 `game_init` 供新局/下一關重置遊戲狀態。
3. **單一狀態寫入權（Single Owner）**：
   - `game_state`、`level_bcd` 僅由 `game_fsm` 寫入。
   - `maze_ram` 僅由 `map_manager` 維護（於 `GENERATING` 期間由 `maze_generator` 驅動寫入埠）。
   - `player_x`、`player_y` 僅由 `player_controller` 寫入。
   - `explored_row` 僅由 `exploration_memory` 寫入。
   - `energy` 僅由 `energy_manager` 寫入。
   - `battery_collected` 僅由 `item_manager` 寫入。
4. **單步移動交易時序（Single-Cycle Move Transaction）**：
   - 在 `PLAYING` 狀態且 `move_allow == 1`（`is_playing && !out_of_energy && !at_exit`）時，若收到單週期 `move_valid`：
     1. `collision_detector`（組合邏輯）根據 `(player_x, player_y)`、`move_dir` 與 `map_manager` 查詢結果（`target_is_wall`）立即判定 `step_valid` 與 `(next_x, next_y)`。
     2. `item_manager`（組合邏輯）檢查 `item_en && step_valid` 下 `(next_x, next_y)` 是否命中未領取電池，當拍輸出 `battery_pickup_now`。
     3. 在下一個 `clk` 上升緣，若 `step_valid == 1`：
        - `player_controller` 更新座標為 `(next_x, next_y)`。
        - `exploration_memory` 將 `(next_x, next_y)` 周圍 3×3 以 bitwise OR 寫入 `explored_row`。
        - `item_manager` 標記對應 `battery_collected[i] <= 1'b1`，並發出 1-cycle `battery_picked_pulse` 供 LCD 彈出提示。
        - `energy_manager` 同拍依「先扣 1、若 `battery_pickup_now` 再加 20、飽和於 `[0, 100]`」更新 `energy`。
        - `animation_controller` 依 `PLAYER_STEP_RESET_VAL = 1'b1` 使玩家於新格立即亮起。
     4. `game_fsm` 依據 `at_exit` 與 `out_of_energy` 判定勝負；**`at_exit` 優先權嚴格高於 `out_of_energy`**（最後 1 點能源踏上出口判定為 `VICTORY`）。

---

## 5. 硬體介面與參數化設計（已鎖定）

所有實體介面已依 SMIMS VLA-USB 與 VeriInstrument 元件規格鎖定，並保留參數化設計方便不同模擬或實機環境調整：

- **`led_matrix_driver.v`**：採用 16-bit 列查詢介面（`scan_row[3:0]` → `row_pixels[15:0]`），節省 LE 並符合 Verilator WASM ≤ 64-bit 限制；預設 `ROW_ACTIVE_HIGH = 1`、`COL_ACTIVE_HIGH = 1`、`COL_MSB_LEFT = 1`，直接驅動 `M_R[15:0]` 與 `M_C[15:0]`。於 `TITLE` 與 `GENERATING` 狀態由 `display_en` 閘控全滅。
- **`lcd_controller.v`**：直接驅動 SMIMS VeriInstrument 12-bit `Text LCD display`（`lcd_db[7:0]`, `lcd_rs`, `lcd_rw`, `lcd_en`, `lcd_rst`），使用專屬字元編碼 `ASCII - 8'h20` 與 `1 → 0` 負緣寫入，並以 Dirty Flag + `refresh_pending` 抗閃爍刷新。
- **`button_debounce.v` / `reset_sync.v`**：預設 `BTN_ACTIVE_HIGH = 1`、`RST_ACTIVE_HIGH = 1` 對齊 VeriInstrument 虛擬按鈕；`main.v` 預設 `DEBOUNCE_TICKS = 2`（於 1000 Hz 下約 2 ms）。
- **`clock_divider.v`**：依 `CLK_FREQ_HZ`（預設 `1000` Hz）產生 `en_led_scan`、`en_debounce`、`en_anim`（`8 Hz`）、`en_lcd` 單週期致能脈衝。
