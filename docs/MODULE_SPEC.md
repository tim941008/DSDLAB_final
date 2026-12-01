# Module Specifications — THE LAST LIGHT（最後一盞燈）

> [!NOTE]
> 本文件定義全部 Verilog-2001 模組的責任、已鎖定介面、參數與設計規則（100% 對齊 [main.v](../rtl/top/main.v) 與各子模組實作）。

---

## 1. Common 模組

### 1.1 `reset_sync.v`
- **責任**：將外部非同步 Reset 按鍵同步化（非同步觸發、同步釋放），產生穩定且無毛刺的內部 Active-High 系統重設訊號 `rst_out`。
- **參數**：`RST_ACTIVE_HIGH = 1`（Active-High，對齊 VeriInstrument 虛擬按鈕；設 `0` 可支援 Active-Low）。
- **介面**：輸入 `clk`, `rst_in` → 輸出 `rst_out`。

### 1.2 `clock_divider.v`
- **責任**：以單一系統時脈 `clk` 產生各子系統使用的單週期 Clock Enable 脈衝（禁止產生衍生時脈）。
- **參數（模組預設 / `main.v` 實例化值）**：
  - `CLK_FREQ_HZ = 1000`
  - `LED_SCAN_FREQ_HZ = 1000`（`main.v` 設為 `CLK_FREQ_HZ`）
  - `DEBOUNCE_FREQ_HZ = 1000`（`main.v` 設為 `CLK_FREQ_HZ`）
  - `ANIM_FREQ_HZ = 8`（每拍 125 ms，作為閃爍與計時基準）
  - `LCD_FREQ_HZ = 100`（`main.v` 設為 `CLK_FREQ_HZ` 以加速 32 字元刷新）
- **輸出**：`en_led_scan`, `en_debounce`, `en_anim`, `en_lcd`（皆為單週期脈衝）。

---

## 2. Input 模組

### 2.1 `button_debounce.v`
- **責任**：對單一非同步按鈕進行 2-FF 同步、防彈跳濾波與上升緣偵測，每次有效按壓僅輸出 1 個 `clk` 週期的 `btn_pulse`（並同步輸出穩態 `btn_level`）。
- **參數**：`BTN_ACTIVE_HIGH = 1`、`DEBOUNCE_TICKS = 20`（`main.v` 實例化為 `2`，於 1000 Hz 下約 2 ms）。
- **要求**：
  - 不可將未同步按鈕直接送入遊戲邏輯。
  - 按住按鈕不可連續觸發多個移動事件。

### 2.2 `button_controller.v` & `move_decoder.v`
- **責任**：整合 4 顆方向鍵（`btn_up/down/left/right`）與 3 組系統鍵（`btn_start/pause/restart`）之防彈跳，並由 `move_decoder` 仲裁方向事件——**拒絕同一週期同時按下多方向**，杜絕斜向或模糊移動。
- **頂層連接（`main.v`）**：`up`, `down`, `left`, `right`, `start`, `pause` 接入本模組；`rst` 直接送入 `reset_sync`（硬體重置），故 `btn_restart` 固定接 `1'b0`（模擬測試可透過 `cmd_restart` 驗證軟重開路徑）。
- **輸出介面**：
  - `move_valid`（1-bit，單週期脈衝）
  - `move_dir`（2-bit）：
    - `2'b00` = `UP` (`y - 1`)
    - `2'b01` = `DOWN` (`y + 1`)
    - `2'b10` = `LEFT` (`x - 1`)
    - `2'b11` = `RIGHT` (`x + 1`)
  - `cmd_start`, `cmd_pause`, `cmd_restart`（1-bit 單週期脈衝）、`btn_levels [6:0]`

---

## 3. Game Core 模組

> [!IMPORTANT]
> **全系統座標系鎖定（與 `led_matrix_driver.v` 強制對齊）**：
> - 原點 `(x=0, y=0)` 位於 **16×16 面板左上角**，`(x=15, y=15)` 位於 **右下角**。
> - `UP (2'b00)` → `y - 1`；`DOWN (2'b01)` → `y + 1`；`LEFT (2'b10)` → `x - 1`；`RIGHT (2'b11)` → `x + 1`。
> - 顯示對應：`scan_row = y`（`Row[0]`=最上列、`Row[15]`=最下列），`row_pixels[x]`（`COL_MSB_LEFT=1` 時 `x=0` 對應 `Col[15]` 最左欄、`x=15` 對應 `Col[0]` 最右欄）。

### 3.1 `game_fsm.v`（7 狀態規格已鎖定：含隨機迷宮生成與電池預先提示）
- **責任**：統一管理遊戲 7 狀態，為 `game_state` 唯一寫入者。
- **參數**：`PREVIEW_TICKS = 16`（於 8 Hz `ce_anim` 下為 2.0 秒，可參數化加速模擬）。
- **狀態編碼（3-bit）**：`TITLE=3'd0`, `PLAYING=3'd1`, `PAUSE=3'd2`, `GAME_OVER=3'd3`, `VICTORY=3'd4`, `GENERATING=3'd5`, `PREVIEW=3'd6`。
- **狀態轉換與優先權**：
  - `TITLE → GENERATING`：`cmd_start`（同步產生 1-cycle `gen_start`）
  - `GENERATING → PREVIEW`：`gen_done`（同步產生 1-cycle `game_init`，初始化玩家、能源、探索與電池）
  - `PREVIEW → PLAYING`：`cmd_start` 提前略過，或 `ce_anim` 計數滿 `PREVIEW_TICKS`
  - `PLAYING → PAUSE`：`cmd_pause`；`PAUSE → PLAYING`：`cmd_pause || cmd_start`
  - `PLAYING → VICTORY`：`at_exit`（**優先權高於 `out_of_energy`**）
  - `PLAYING → GAME_OVER`：`!at_exit && out_of_energy`
  - `VICTORY → GENERATING`：`cmd_start`（關卡加一並同步產生 1-cycle `gen_start`）
  - `GAME_OVER → TITLE` / `VICTORY → TITLE`：`cmd_restart`（同步產生 1-cycle `game_init`，關卡重置為 1）
- **關卡計數與初始能源**：`level_bcd[7:0]` 以 2 位 packed BCD（`8'h01`–`8'h99`）從 `01` 開始；勝利後 `START` 遞增，新關卡在 `gen_done` 時重置遊戲狀態。同時輸出 `init_energy[6:0]`：第 1 關為 `100`，每過一關 `-10`，第 8 關起下限維持 `30`（`RST` 或 `cmd_restart` 重置回 `100`）。關卡生成無上限，LCD 顯示範圍為 `LEVEL: 01` ～ `LEVEL: 99`。
- **控制輸出**：`gen_start`, `game_init`, `preview_mode = (game_state == PREVIEW)`, `reveal_map = (game_state == GAME_OVER || game_state == VICTORY)`, `is_playing`, `move_allow = is_playing && !out_of_energy && !at_exit`, `explore_en = is_playing`, `item_en = is_playing`, `energy_en = is_playing`, `display_en = (game_state != TITLE) && (game_state != GENERATING)`。

### 3.2 `maze_generator.v`（硬體即時隨機迷宮、電池與右下三角出口生成器）
- **責任**：於開局按下 `START` 後，在硬體內即時生成保證 100% 連通、無長條形走廊之 16×16 隨機迷宮、3 顆無碰撞隨機電池座標與右下三角隨機出口座標。
- **核心架構**：
  - **4-bit 平行推進 16-bit LFSR**：`x^16 + x^14 + x^13 + x^11 + 1`（初值 `LFSR_SEED = 16'hACE1`，因 `gcd(4, 65535) = 1` 維持滿週期 65,535 狀態，且相鄰時脈輸出完全去相關）。
  - **中心出發 7×7 奇數格 Growing-Tree 混合演算法**：從中心房間 `(3, 3)` 開始，結合 50% 隨機分支切換與非共線轉彎優先（`can_turn_vec`），保證全部 49 個奇數格 100% 連通。
  - **智慧防長條破牆（`GEN_BRAID`）**：內部維護 84-bit 牆壁表（`wall_e[0:6]` 與 `wall_s[0:5]`），最多執行 `MAX_BRAID_TRIES = 64` 次嘗試以破除最多 `BRAID_COUNT = 10` 道尚未打通的內牆；前段優先擊破連續長牆段（`# [#] #`），全程拒絕任何會形成 ≥ 3 段共線直線通道的破牆。
  - **邊緣展開（`GEN_RIM`，27 拍）**：將 `x = 14` 與 `y = 14` 依相鄰內牆狀態展開為繞道與凹室（僅在相鄰 `x=13` / `y=13` 為牆時開通偶數格，且不連續開通），使四周外牆（`x ∈ {0, 15}`, `y ∈ {0, 15}`）保持均勻 1 格厚，同時數學保證零 2×2 空洞與全圖 100% 連通。
  - **三象限電池與右下三角出口映射**：於 `GEN_CLEAR` 單拍鎖存 `bat0_x/y`（右上 `x∈{7,9,11,13}, y∈{1,3}`）、`bat1_x/y`（中央 `x∈{5,7,9,11}, y∈{5,7}`）、`bat2_x/y`（左下 `x∈{1,3,5,7}, y∈{9,11}`），以及由 `lfsr[15:12]` 映射之 **右下三角 9 候選點出口 `exit_x/y`**（`x + y ≥ 20`，嚴格排除 `(13, 13)`），保證與起點 `(1, 1)` 及 3 顆電池兩兩互異。
- **執行週期**：`1 (CLEAR) + 97 (Growing-Tree) + ≤64 (BRAID) + 27 (RIM) + 1 (DONE) ≤ 190` 個 clock（1000 Hz 下約 0.19 秒），結束發出 1-cycle `gen_done`。

### 3.3 `map_manager.v`（可寫入 16×16 迷宮陣列）
- **責任**：維護 `reg [15:0] maze_ram [0:15]`（`0 = PATH`, `1 = WALL`，`bit[15]` = `x=0` 至 `bit[0]` = `x=15`，符合 Verilator WASM ≤ 64-bit 限制）。
- **寫入介面（接 `maze_generator`）**：支援同步 `clear_all`（全圖清為 `16'hFFFF`，可同拍透過 `wr_en1` 挖開 `(1,1)`）及雙寫入埠 `wr_en1 (wr_x1, wr_y1, wr_val1)`、`wr_en2 (wr_x2, wr_y2, wr_val2)`（單拍同時挖開隔牆與目標格，同列寫入無覆蓋風險）。
- **雙埠組合查詢介面**：
  - 單點查詢埠（接 `collision_detector`）：輸入 `(query_x[3:0], query_y[3:0])` → 輸出 `is_wall = maze_ram[query_y][4'd15 - query_x]`。
  - 列查詢埠（接 `map_renderer`）：輸入 `scan_row[3:0]` → 輸出 `row_wall[15:0]`。

### 3.4 `collision_detector.v`
- **責任**：純組合邏輯。依據目前 `(player_x, player_y)` 與 `move_dir` 計算候選座標 `(cand_x, cand_y)`（供 `map_manager` 查牆），檢查邊界、牆壁與移動許可。
- **邊界規則**：
  - `UP`：`player_y == 4'd0` → 越界禁止
  - `DOWN`：`player_y == 4'd15` → 越界禁止
  - `LEFT`：`player_x == 4'd0` → 越界禁止
  - `RIGHT`：`player_x == 4'd15` → 越界禁止
- **輸出**：`cand_x [3:0]`, `cand_y [3:0]`, `out_of_bounds`, `step_valid`（`move_valid && move_allow && !out_of_bounds && !target_is_wall`）, `next_x [3:0]`, `next_y [3:0]`（合法時為 `cand_x/y`，否則維持 `player_x/y`）。

### 3.5 `player_controller.v`
- **責任**：儲存並更新玩家座標 `reg [3:0] player_x`, `reg [3:0] player_y`。
- **規則**：
  - 參數化初始起點 `INIT_X = 4'd1`, `INIT_Y = 4'd1`。
  - `rst` 或同步 `game_init` 時回到 `(INIT_X, INIT_Y)`。
  - 僅於 `step_valid == 1` 時更新為 `(next_x, next_y)`。

### 3.6 `exploration_memory.v`（Phase 5 規格已鎖定）
- **責任**：維護 `reg [15:0] explored_row [0:15]`（16 列 × 16-bit，符合 Verilator WASM ≤64-bit 限制），記錄每格是否曾被探索（`0 = 未探索`, `1 = 已探索`）。
- **位元順序**：`explored_row[y][15 - x]` 對應格子 `(x, y)`（`bit[15]` = `x=0` 最左欄、`bit[0]` = `x=15` 最右欄）。
- **規則**：
  - 參數化初始座標 `INIT_X`, `INIT_Y`；於 `rst` 或同步 `game_init` 時清空全部 16 列並立即將 `(INIT_X, INIT_Y)` 周圍 3×3（經邊界裁切）設為 `1`。
  - 當 `explore_en && update_valid` 有效時，以 bitwise OR 將 `(update_x, update_y)` 周圍 3×3 寫入 `explored_row`，嚴禁覆蓋或清除既已探索之 bit。
  - 嚴格邊界裁切（`x > 0` 才含 `x-1`、`x < 15` 才含 `x+1`、`y > 0` 才更新 `y-1`、`y < 15` 才更新 `y+1`），四角落僅點亮 2×2 = 4 格，嚴禁溢位或跨列洩漏。
  - 純組合邏輯讀取埠：`scan_row[3:0]` → `explored_row_out[15:0]`。

### 3.7 `item_manager.v`（動態電池座標 + 右下三角動態出口）
- **責任**：接收來自 `maze_generator` 之 3 顆動態隨機電池輸入埠（`bat0_x/y`, `bat1_x/y`, `bat2_x/y`）與動態出口輸入埠（`exit_x`, `exit_y`），管理領取狀態 `reg [2:0] battery_collected`。
- **同週期領取與輸出**：
  - 當 `item_en && step_valid` 且 `(next_x, next_y)` 命中尚未領取之電池時，當拍組合輸出 `battery_pickup_now = 1'b1`，並於該 `clk` 上升緣將對應 `battery_collected[i] <= 1'b1` 且產生 1-cycle 同步脈衝 `battery_picked_pulse`（供 LCD 提示用）。
  - 出口偵測：`at_exit = (player_x == exit_x && player_y == exit_y)`；另提供 `next_at_exit` 供 FSM 判斷最後一步抵達出口之優先權。
  - 列顯示遮罩（`bit[15]`=`x=0`）：`bat_row_mask[15:0]`（僅顯示未領取電池）、`exit_row_mask[15:0]`。

### 3.8 `energy_manager.v`（Phase 6 規格 + 動態關卡初始能源）
- **責任**：管理 `reg [6:0] energy`（`INIT_ENERGY=100`, `MAX_ENERGY=100`, `STEP_COST=1`, `BATTERY_GAIN=20`, `LOW_ENERGY_THRESH=15`）。
- **規則（8-bit 中間運算防溢位/下溢）**：
  - `rst` 時初始化為 `INIT_ENERGY (100)`；同步 `game_init` 時載入來自 `game_fsm` 之 `init_energy[6:0]`（`100 → 90 → … → 30`）。
  - 僅於 `energy_en && step_valid && (energy >= STEP_COST)` 時更新：先算 `after_move = {1'b0, energy} - {1'b0, STEP_COST}`，若同拍 `battery_pickup_now` 再加 `BATTERY_GAIN`，上限飽和於 `MAX_ENERGY (100)`。
  - `energy == 1` 踏上電池同拍結算為 `20`，不觸發 `out_of_energy`；`energy == 0` 時禁止扣減（不下溢）。
  - 輸出：`energy[6:0]`、`out_of_energy`（`energy == 0`）、`low_energy`（`energy > 0 && energy <= 15`）。

---

## 4. Display 模組

### 4.1 `animation_controller.v`（方案 B 規格已鎖定）
- **責任**：禁止使用 PWM 或多重亮度；以 8 Hz 基準節拍 `ce_anim`（每拍 125 ms；1000 Hz 時脈除以 125，7-bit 計數器）驅動 3-bit 相位計數器 `anim_phase[2:0]`，產生三組 ON/OFF 閃爍訊號（配合暗背景走道）：
  - `blink_player`：約 4 Hz、50% 佔空比；預設 `parameter PLAYER_STEP_RESET_VAL = 1'b1`，當 `step_valid` 觸發成功移動時新位置立刻亮起。
  - `blink_battery`：慢速亮閃，約 1 Hz、50% 佔空比（`anim_phase < 3'd4` 為 `1`，其餘為 `0`）。
  - `blink_exit`：亮雙閃信標，週期約 1 秒（`anim_phase == 3'd0 || anim_phase == 3'd2` 為 `1`，其餘為 `0`）。

### 4.2 `map_renderer.v`（方案 B 迷宮輪廓模式 + `PREVIEW` 覆寫模式）
- **責任**：依 `led_matrix_driver` 送入的 `scan_row [3:0]`，即時合成該列 16-bit 像素 `row_pixels [15:0]`（`bit[15]` 對應 `x=0` 最左欄），避免 256-bit 大匯流排以節省 FPGA LE 並符合 Web FPGA Simulator（Verilator WASM ≤ 64-bit）規範。
- **預設參數**：`parameter PATH_EXPLORED_ON = 1'b0`（已探索牆壁 ON、已探索空地 OFF）。
- **`preview_mode == 1`（開局電池提示覆寫）**：
  - 玩家起點 `(player_x, player_y)` → `1'b1`（恆亮空間錨點）
  - 3 顆電池（`bat_row_mask`）→ `blink_player`（4 Hz 快閃，2 秒內清晰可辨）
  - 所有牆壁、走道與出口 → `1'b0`（OFF，不劇透迷宮路徑）
- **`preview_mode == 0` 正常模式每格顯示優先順序**：
  1. 該格未探索且 `reveal_map == 0` → `1'b0`（OFF）
  2. `(x, y) == (player_x, player_y)` → `blink_player`
  3. `(x, y)` 為未取得之電池 → `blink_battery`
  4. `(x, y) == (EXIT_X, EXIT_Y)` → `blink_exit`
  5. 地形 → `is_wall ? 1'b1 : PATH_EXPLORED_ON`（預設牆壁 ON、空地 OFF；`reveal_map` 於勝利／失敗顯示完整迷宮）

### 4.3 `led_matrix_driver.v`（Phase 1 已通過 `iverilog` 與 Web FPGA Simulator 驗證）
- **責任**：以 16-bit 列查詢介面（輸出 `scan_row [3:0]`、輸入 `row_pixels [15:0]`）掃描驅動 16×16 單色紅色 LED Matrix。
- **參數化預設**：`ROW_ACTIVE_HIGH = 1`, `COL_ACTIVE_HIGH = 1`, `COL_MSB_LEFT = 1`。

### 4.4 `lcd_controller.v`（VeriInstrument 12-bit 2×16 Text LCD，共 9 組畫面）
- **責任**：驅動 SMIMS VeriInstrument 12-bit 並列 `Text LCD display`（非 HD44780，禁止送出 `0x38`/`0x0C` 或標準 ASCII）。
- **介面（12-bit）**：`lcd_db[7:0]`（`ASCII - 8'h20`）、`lcd_rs`（`0`=Cmd, `1`=Data）、`lcd_rw`（固定 `1'b0`）、`lcd_en`（`1→0` 負緣鎖存）、`lcd_rst`（`1`=清畫面並歸位）。
- **抗閃爍刷新機制**：僅於 Reset 或顯示狀態/內容變動（Dirty Flag 涵蓋 `game_state`、`level_bcd`、能源及事件橫幅 + `refresh_pending`）時，由 `ce_lcd` 執行一次完整刷新：`lcd_rst` 1 拍 → 指令 `0xFC`（隱藏游標）→ 依序寫入 `char_idx = 0..31`（每筆 `lcd_en = 1 → 0` 兩拍），其餘時間閒置。
- **全部 9 組畫面定稿**：`TITLE`、`GENERATING`（`GENERATING MAZE / PLEASE WAIT...`）、`PREVIEW`（`BATTERY PREVIEW / MEMORIZE SPOTS!`）、`PLAYING`（動態關卡號與三位數能源）、`BATTERY FOUND! / ENERGY +20`（1.5 秒）、`WARNING! / LOW ENERGY`（低能源每 2 秒交替）、`PAUSED / PRESS RESUME`、`LEVEL CLEAR! / PRESS START NEXT`、`OUT OF ENERGY! / GAME OVER`。
