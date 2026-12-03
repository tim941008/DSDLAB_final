# 程式碼解說（CODE WALKTHROUGH）

> 本文件依「功能」逐一解說 *THE LAST LIGHT* 的 Verilog-2001 RTL 原始碼，說明每個模組**做什麼、怎麼做、為什麼這樣做**。
> 對應版本：commit `39fb383`（2026-12-01）。系統時脈預設 `CLK_FREQ_HZ = 1000`（VeriInstrument `Go 1000 Hz`）。

---

## 目錄

0. [系統總覽與資料流](#0-系統總覽與資料流)
1. [時脈與重置](#1-時脈與重置)
2. [按鈕輸入與方向解碼](#2-按鈕輸入與方向解碼)
3. [遊戲主狀態機（game_fsm）](#3-遊戲主狀態機game_fsm)
4. [硬體隨機迷宮生成（maze_generator）](#4-硬體隨機迷宮生成maze_generator)
5. [迷宮儲存（map_manager）](#5-迷宮儲存map_manager)
6. [玩家移動與碰撞偵測](#6-玩家移動與碰撞偵測)
7. [3×3 永久探索記憶（exploration_memory）](#7-33-永久探索記憶exploration_memory)
8. [電池與出口管理（item_manager）](#8-電池與出口管理item_manager)
9. [能源管理（energy_manager）](#9-能源管理energy_manager)
10. [閃爍動畫（animation_controller）](#10-閃爍動畫animation_controller)
11. [畫面合成（map_renderer）](#11-畫面合成map_renderer)
12. [LED Matrix 掃描驅動（led_matrix_driver）](#12-led-matrix-掃描驅動led_matrix_driver)
13. [文字型 LCD 控制（lcd_controller）](#13-文字型-lcd-控制lcd_controller)
14. [頂層整合（main）與一步移動的完整時序](#14-頂層整合main與一步移動的完整時序)
15. [測試頂層與 Testbench](#15-測試頂層與-testbench)
16. [閱讀程式碼時的觀察與注意事項](#16-閱讀程式碼時的觀察與注意事項)

---

## 0. 系統總覽與資料流

### 檔案結構

| 目錄 | 檔案 | 功能 |
|---|---|---|
| `rtl/common` | [`reset_sync.v`](../rtl/common/reset_sync.v)、[`clock_divider.v`](../rtl/common/clock_divider.v) | 重置同步、Clock Enable 產生 |
| `rtl/input` | [`button_debounce.v`](../rtl/input/button_debounce.v)、[`button_controller.v`](../rtl/input/button_controller.v)、[`move_decoder.v`](../rtl/input/move_decoder.v) | 7 顆按鈕防彈跳與方向編碼 |
| `rtl/game` | [`game_fsm.v`](../rtl/game/game_fsm.v)、[`maze_generator.v`](../rtl/game/maze_generator.v)、[`map_manager.v`](../rtl/game/map_manager.v)、[`collision_detector.v`](../rtl/game/collision_detector.v)、[`player_controller.v`](../rtl/game/player_controller.v)、[`exploration_memory.v`](../rtl/game/exploration_memory.v)、[`item_manager.v`](../rtl/game/item_manager.v)、[`energy_manager.v`](../rtl/game/energy_manager.v) | 遊戲核心邏輯 |
| `rtl/display` | [`animation_controller.v`](../rtl/display/animation_controller.v)、[`map_renderer.v`](../rtl/display/map_renderer.v)、[`led_matrix_driver.v`](../rtl/display/led_matrix_driver.v)、[`lcd_controller.v`](../rtl/display/lcd_controller.v)、[`led_pattern_gen.v`](../rtl/display/led_pattern_gen.v) | 動畫、畫面合成與顯示輸出 |
| `rtl/top` | [`main.v`](../rtl/top/main.v)（正式頂層）、`top_phase*_test.v` | 頂層整合與分階段驗證 |

### 資料流

```mermaid
flowchart LR
    BTN["7 顆按鈕"] --> BC["button_controller"]
    BC -->|"move_valid / move_dir"| CD["collision_detector"]
    BC -->|"cmd_start / cmd_pause"| FSM["game_fsm"]
    FSM -->|"gen_start"| MG["maze_generator"]
    MG -->|"雙寫入埠"| MM["map_manager"]
    MG -->|"電池 / 出口座標"| IM["item_manager"]
    MG -->|"gen_done"| FSM
    MM -->|"is_wall"| CD
    FSM -->|"move_allow"| CD
    CD -->|"step_valid / next_x,y"| PC["player_controller"]
    CD --> EM["exploration_memory"]
    CD --> IM
    CD --> EN["energy_manager"]
    IM -->|"battery_pickup_now"| EN
    IM -->|"at_exit"| FSM
    EN -->|"out_of_energy"| FSM
    MM -->|"row_wall"| MR["map_renderer"]
    EM -->|"explored_row"| MR
    IM -->|"bat / exit row mask"| MR
    AC["animation_controller"] --> MR
    MR -->|"row_pixels"| LED["led_matrix_driver"]
    LED -->|"scan_row"| MR
    FSM -->|"game_state / level"| LCD["lcd_controller"]
    EN -->|"energy"| LCD
```

### 共通設計原則

| 原則 | 說明 |
|---|---|
| **單一時脈 + Clock Enable** | 全系統只有 `CLOCK_50` 一個時脈，各子系統以 1-cycle 的 `en_*` 脈波決定何時動作，避免衍生時脈造成時序與跨時脈域（CDC）問題。 |
| **非同步 Active-High 重置** | 所有暫存器採用 `always @(posedge clk or posedge rst)`，`rst` 已先經 `reset_sync` 同步釋放。 |
| **`game_init` 同步重置** | 新局或進入下一關時，由 `game_fsm` 送出 1-cycle `game_init` 脈波，讓玩家位置、探索記憶、電池狀態與能源同步歸位，而不需觸發硬體重置。 |
| **行掃描介面（≤16-bit）** | 顯示路徑全部採用 `scan_row → 16-bit row` 查詢，而非 256-bit 匯流排，以節省 Cyclone EP1C6 面積並相容 Verilator WASM。 |
| **位元順序** | 迷宮、探索、物品遮罩等 16-bit 列資料一律為 **`bit[15] = x=0（最左）… bit[0] = x=15（最右）`**，對應遮罩公式 `16'h8000 >> x`。 |
| **座標系** | 左上角為原點 `(0, 0)`，`x` 向右遞增（0..15）、`y` 向下遞增（0..15）；UP = `y - 1`、DOWN = `y + 1`、LEFT = `x - 1`、RIGHT = `x + 1`。 |

---

## 1. 時脈與重置

### 1.1 `reset_sync` — 非同步觸發、同步釋放

原始碼：[`rtl/common/reset_sync.v`](../rtl/common/reset_sync.v#L17-L30)

```verilog
assign rst_active = (RST_ACTIVE_HIGH != 0) ? rst_in : ~rst_in;

always @(posedge clk or posedge rst_active) begin
    if (rst_active) sync_ff <= 2'b11;             // 按下立即進入重置
    else            sync_ff <= {sync_ff[0], 1'b0}; // 放開後經 2 拍才釋放
end
assign rst_out = sync_ff[1];
```

- **為什麼這樣做**：外部按鈕 `rst` 是非同步訊號。若直接拿去接全系統的 `rst`，放開瞬間可能剛好落在時脈正緣附近，導致一部分暫存器先解除重置、另一部分晚一拍解除，造成狀態機錯亂。
- **運作方式**：
  1. 按下 `rst` 時，`rst_active` 立刻拉高，`sync_ff` 立即設為 `2'b11`，內部重置 `rst_out` 馬上生效（Asynchronous Assert）。
  2. 放開 `rst` 後，`0` 需要經過 2 個 `clk` 正緣才會從 `sync_ff[0]` 移到 `sync_ff[1]`，確保 `rst_out` 的下降緣與系統時脈同步（Synchronous Deassert）。
- **參數**：`RST_ACTIVE_HIGH`（預設 `1`）可依硬體按鈕極性切換。

### 1.2 `clock_divider` — 產生 4 組單週期 Clock Enable

原始碼：[`rtl/common/clock_divider.v`](../rtl/common/clock_divider.v#L25-L120)

- **原理**：每個子系統各有獨立計數器，計數到 `DIV - 1` 時輸出 1 拍高電位並歸零；若目標頻率 ≥ `CLK_FREQ_HZ`，則 `DIV = 1`（每拍恆為 `1`）。
- **位寬計算**：因為標準 Verilog-2001 不支援 `$clog2`，模組內部定義了 constant function `clog2` 自動推算計數器位寬，避免浪費多餘的暫存器。

在 `main.v` 中的實際參數（系統時脈 `CLK_FREQ_HZ = 1000`）：

| 輸出脈波 | 目標頻率參數 | 除頻比 `DIV` | 實際效果 |
|---|---|---|---|
| `en_led_scan` | `1000 Hz` | 1 | 每拍掃描 1 列 → 整張 16 列畫面更新率為 `1000 / 16 = 62.5 Hz` |
| `en_debounce` | `1000 Hz` | 1 | 每 1 ms 取樣一次按鈕電位 |
| `en_anim` | `8 Hz` | 125 | 每 125 ms 產生一個動畫 tick（同時作為 PREVIEW、電池橫幅與低能源警告的計時基準） |
| `en_lcd` | `1000 Hz` | 1 | LCD 寫入狀態機每拍前進一步（每字元 2 拍 = 2 ms） |

---

## 2. 按鈕輸入與方向解碼

### 2.1 `button_debounce` — 2-FF 同步、防彈跳、上升緣單脈波

原始碼：[`rtl/input/button_debounce.v`](../rtl/input/button_debounce.v#L45-L83)

機械按鈕在按下或放開的瞬間會產生數毫秒的彈跳雜訊。此模組透過三階段濾除雜訊並確保「按一下只走一步」：

1. **2-FF 同步器**：`sync_ff <= {sync_ff[0], btn_in}` 消除外部非同步按鍵的亞穩態；再依 `BTN_ACTIVE_HIGH` 正規化成高電位有效的 `btn_norm`。
2. **穩定計數**：每當 `en_debounce == 1` 時，比較 `btn_norm` 與目前已經確認的狀態 `btn_level`：
   - 若兩者相同：代表沒有改變，計數器 `cnt` 歸零。
   - 若兩者不同：`cnt` 加 1；必須連續 `DEBOUNCE_TICKS` 次取樣都維持不同，才承認狀態切換並更新 `btn_level <= btn_norm`。
3. **單週期上升緣脈波**：`btn_pulse` 在每個時脈預設清 0，只有在 `btn_level` 由 `0 → 1` 確認切換的那一拍拉高 1 個時脈週期。因此**按住按鈕不放不會連續觸發**。

在 `main.v` 中 `DEBOUNCE_TICKS = 2`（於 1000 Hz 時脈下需連續穩定 2 ms）。

### 2.2 `button_controller` — 7 顆按鈕整合

原始碼：[`rtl/input/button_controller.v`](../rtl/input/button_controller.v#L37-L128)

- 內部例化 7 個 `button_debounce`：4 個方向鍵（`btn_up`、`btn_down`、`btn_left`、`btn_right`）與 3 個系統控制鍵（`btn_start`、`btn_pause`、`btn_restart`）。
- 系統控制鍵的脈波直接輸出為 `cmd_start`、`cmd_pause`、`cmd_restart`。
- 4 個方向鍵的脈波送入 `move_decoder`，轉換為 `move_valid` 與 2-bit `move_dir`。
- `btn_levels[6:0]` 輸出所有按鈕的穩定電位供除錯或狀態觀察。

### 2.3 `move_decoder` — 4 方向編碼與同時多鍵拒絕

原始碼：[`rtl/input/move_decoder.v`](../rtl/input/move_decoder.v#L29-L55)

```verilog
case ({pulse_up, pulse_down, pulse_left, pulse_right})
    4'b1000: begin move_valid = 1'b1; move_dir = 2'b00; end // UP
    4'b0100: begin move_valid = 1'b1; move_dir = 2'b01; end // DOWN
    4'b0010: begin move_valid = 1'b1; move_dir = 2'b10; end // LEFT
    4'b0001: begin move_valid = 1'b1; move_dir = 2'b11; end // RIGHT
    default: begin move_valid = 1'b0; move_dir = 2'b00; end // 無輸入或 ≥2 鍵同時按下 → 忽略
endcase
```

透過嚴格的 one-hot `case` 判斷，若同一拍同時出現兩個以上方向脈波（例如同時按下「上」與「右」），`move_valid` 會保持 `0`，杜絕斜向移動或方向歧義。

---

## 3. 遊戲主狀態機（game_fsm）

原始碼：[`rtl/game/game_fsm.v`](../rtl/game/game_fsm.v)

### 3.1 七個狀態定義

| 編碼 | 狀態名稱 | 意義 | LED Matrix |
|---|---|---|---|
| `3'd0` | `TITLE` | 標題畫面，等待玩家按 START | 全滅（`display_en = 0`） |
| `3'd5` | `GENERATING` | 硬體即時生成隨機迷宮中（約 0.19 秒） | 全滅（`display_en = 0`） |
| `3'd6` | `PREVIEW` | 開局電池位置閃爍預覽（約 2 秒） | 僅顯示起點與 3 顆電池 |
| `3'd1` | `PLAYING` | 正常探索與移動階段 | 迷霧探索畫面 |
| `3'd2` | `PAUSE` | 遊戲暫停，鎖定移動與探索 | 維持顯示（凍結） |
| `3'd3` | `GAME_OVER` | 能源耗盡 | 解除迷霧，揭露完整迷宮 |
| `3'd4` | `VICTORY` | 抵達出口 | 解除迷霧，揭露完整迷宮 |

```mermaid
stateDiagram-v2
    [*] --> TITLE
    TITLE --> GENERATING: cmd_start
    GENERATING --> PREVIEW: gen_done
    PREVIEW --> PLAYING: cmd_start 或 16 個 ce_anim tick
    PLAYING --> VICTORY: at_exit（最高優先）
    PLAYING --> GAME_OVER: out_of_energy
    PLAYING --> PAUSE: cmd_pause
    PAUSE --> PLAYING: cmd_pause 或 cmd_start
    VICTORY --> GENERATING: cmd_start（關卡 +1）
    VICTORY --> TITLE: cmd_restart
    GAME_OVER --> TITLE: cmd_restart
```

### 3.2 狀態轉移與特殊規則

原始碼：[`rtl/game/game_fsm.v`](../rtl/game/game_fsm.v#L73-L159)

- **`PREVIEW` 自動倒數與跳過**：在 `PREVIEW` 狀態下，每個 `ce_anim`（8 Hz）讓 `preview_cnt` 加 1，數滿 `PREVIEW_TICKS`（預設 `16`，即 `16 × 125 ms = 2 秒`）後自動進入 `PLAYING`；若玩家按下 `START`（`cmd_start`），則立即提前進入 `PLAYING`。
- **`PLAYING` 終止條件優先序**：`if (at_exit)` 排在 `else if (out_of_energy)` 之前。當玩家只剩最後 `1` 點能源並踏上出口時，能源雖會同時扣成 `0`（`out_of_energy == 1`），FSM 仍優先判定 **`VICTORY`**。
- **BCD 關卡號（`level_bcd`，`8'h01` ～ `8'h99`）**：
  ```verilog
  if (level_bcd != MAX_LEVEL_BCD) begin
      if (level_bcd[3:0] == 4'd9)
          level_bcd <= {level_bcd[7:4] + 4'd1, 4'd0};
      else
          level_bcd <= {level_bcd[7:4], level_bcd[3:0] + 4'd1};
  end
  ```
  直接以 2 位數 BCD 儲存關卡號，好處是 `lcd_controller` 可直接拆出高/低 nibble 顯示十位與個位數字，不需除法器。達 `99` 後不再遞增，但仍可按 `START` 繼續生成新迷宮遊玩。

### 3.3 組合邏輯單拍觸發脈波

原始碼：[`rtl/game/game_fsm.v`](../rtl/game/game_fsm.v#L68-L71)

```verilog
assign gen_start = (((game_state == TITLE) || (game_state == VICTORY)) &&
                    cmd_start && !cmd_restart);
assign game_init = ((game_state == GENERATING) && gen_done) ||
                   (((game_state == GAME_OVER) || (game_state == VICTORY)) && cmd_restart);
```

這兩個訊號以組合邏輯產生，與狀態轉移**發生在同一個時脈邊緣**：
- `gen_start` 讓 `maze_generator` 在進入 `GENERATING` 的同時啟動。
- `game_init` 在迷宮生成完畢（`GENERATING → PREVIEW`）或重新開始（`→ TITLE`）的瞬間，同步重置玩家位置、探索記憶、電池狀態與起始能源。

### 3.4 子系統控制權限輸出

原始碼：[`rtl/game/game_fsm.v`](../rtl/game/game_fsm.v#L161-L168)

| 訊號 | 條件 | 作用 |
|---|---|---|
| `preview_mode` | `game_state == PREVIEW` | 指示 `map_renderer` 切換為開局電池預覽畫面 |
| `is_playing` | `game_state == PLAYING` | 遊戲進行中旗標 |
| `move_allow` | `is_playing && !out_of_energy && !at_exit` | 允許 `collision_detector` 放行移動 |
| `explore_en` / `item_en` / `energy_en` | `is_playing` | 僅在 `PLAYING` 狀態下更新探索記憶、拾取電池與扣除能源 |
| `reveal_map` | `GAME_OVER \|\| VICTORY` | 結束時解除迷霧，揭露完整迷宮 |
| `display_en` | `game_state != TITLE && game_state != GENERATING` | 在 `TITLE` 與 `GENERATING` 時將 LED Matrix 完全熄滅 |

### 3.5 每關起始能源計算

原始碼：[`rtl/game/game_fsm.v`](../rtl/game/game_fsm.v#L172-L189)

以組合邏輯查表決定 `init_energy`：
- 第 1 關 `100`、第 2 關 `90`、…、第 7 關 `40`；第 8 關起（包含十位數 `level_bcd[7:4] != 0` 的所有關卡）固定維持下限 `30`。
- 若當拍是在 `GAME_OVER` 或 `VICTORY` 按下 `cmd_restart`，則組合邏輯提前輸出 `100`（因為 `level_bcd` 要到下一個正緣才會變回 `8'h01`）。

---

## 4. 硬體隨機迷宮生成（maze_generator）

原始碼：[`rtl/game/maze_generator.v`](../rtl/game/maze_generator.v)（736 行）

### 4.1 迷宮的 7×7 網格數學模型

在 16×16 的座標空間中：
- **奇數座標 `(1, 3, 5, 7, 9, 11, 13)`** 定義為「房間（Room）」，共 `7 × 7 = 49` 間，內部索引為 `(cx, cy) ∈ 0..6`，對應實際地圖座標 `mx = {cx, 1'b1}`（即 `2·cx + 1`）、`my = {cy, 1'b1}`。
- 兩相鄰房間之間的**偶數座標**為「隔牆」：水平相鄰房間之間的牆由 `wall_e[cy][cx]` 記錄，垂直相鄰房間之間的牆由 `wall_s[cy][cx]` 記錄。
- 最外圈 `x = 0, 15` 與 `y = 0, 15` 永遠保留為 1 格厚的實心外框。
- 內側與外框之間的 `x = 14` 與 `y = 14` 為「邊緣帶」，由 `GEN_RIM` 階段展開通道，避免右側與下方出現兩格厚的牆壁。

內部主要暫存器（[`L90-L104`](../rtl/game/maze_generator.v#L90-L104)）：

| 暫存器 | 維度 | 意義 |
|---|---|---|
| `visited[0:6]` | 7 × 7-bit | 7×7 房間是否已被走訪 |
| `wall_e[0:6]` | 7 × 6-bit | 東側牆（`(cx,cy)` 與 `(cx+1,cy)` 之間），`1` = 完整牆、`0` = 已打通 |
| `wall_s[0:5]` | 6 × 7-bit | 南側牆（`(cx,cy)` 與 `(cx,cy+1)` 之間），`1` = 完整牆、`0` = 已打通 |
| `stack_x[0:48]` / `stack_y[0:48]` | 49 × 3-bit | 顯式 DFS / Growing-Tree 堆疊 |
| `sp`、`cur_x`、`cur_y` | 6-bit / 3-bit | 堆疊指標與目前所在房間 |

### 4.2 生成器狀態機與執行時間

```mermaid
flowchart LR
    IDLE["GEN_IDLE"] -->|"gen_start"| CLEAR["GEN_CLEAR（1 拍）"]
    CLEAR --> DFS["GEN_DFS：Growing-Tree（97 拍）"]
    DFS --> BRAID["GEN_BRAID：智慧破牆（≤64 拍）"]
    BRAID --> RIM["GEN_RIM：邊緣展開（27 拍）"]
    RIM --> DONE["GEN_DONE（1 拍，gen_done=1）"]
    DONE --> IDLE
```

總耗時最多 `1 + 97 + 64 + 27 + 1 = 190` 個時脈週期；在 `1000 Hz` 下約 **0.19 秒**即可生成完畢。

### 4.3 4-bit 平行推進 LFSR 亂數源

原始碼：[`rtl/game/maze_generator.v`](../rtl/game/maze_generator.v#L67-L84)

- 採用 16-bit 最大長度 LFSR，特徵多項式為 `x^16 + x^14 + x^13 + x^11 + 1`，週期為 `65,535`。
- **每個時脈平行推進 4 個位元**（展開 4 步回授邏輯 `lfsr_f0 ~ lfsr_f3`），使相鄰兩拍取出的低位元完全去相關；又因為 `gcd(4, 65535) = 1`，依然能遍歷全部 `65,535` 個非零狀態。
- LFSR 自重置起即不斷自由運轉，玩家按下 `START` 的精確時脈點即成為該局迷宮的隨機種子。

### 4.4 `GEN_CLEAR`：清圖與鎖存物件座標

原始碼：[`rtl/game/maze_generator.v`](../rtl/game/maze_generator.v#L561-L597)

- 驅動 `maze_clear_all = 1` 將 `map_manager` 的 256 格全設為牆（`1`），同一拍透過寫入埠 1 把中心種子房間 `(cx=3, cy=3) → (7, 7)` 挖成通道（`0`）。
- 初始化 `visited`（僅中心房間為 `1`）、`wall_e` 與 `wall_s` 全設為 `1`、堆疊第 0 筆放入 `(3, 3)`。
- **同時鎖存本局的 3 顆電池與 1 個出口座標**（見 4.8 節）。

### 4.5 `GEN_DFS`：Growing-Tree 生成樹演算法

每一個時脈週期決定要往前挖一格或回溯一格：

1. **檢查未走訪鄰居**（[`L115-L130`](../rtl/game/maze_generator.v#L115-L130)）：依 `cur_x, cur_y` 與 `visited` 算出 4-bit 向量 `can_vec = {can_left, can_down, can_right, can_up}`。
2. **轉彎優先（防長直走廊）**（[`L143-L154`](../rtl/game/maze_generator.v#L143-L154)）：
   ```verilog
   assign ext_up = (cur_y < 3'd6) && !cur_ws_dn_row[cur_x]; // 若下方牆已開，往上走會延續直線
   ...
   assign can_turn_vec = can_vec & ~{ext_left, ext_down, ext_right, ext_up};
   assign sel_vec      = (can_turn_vec != 4'b0000) ? can_turn_vec : can_vec;
   ```
   若某個方向會直接延續進入此房間的直線通道，優先排除之；只有當所有可走鄰居都會形成直線時，才退回 `can_vec`。
3. **隨機挑選方向**（[`L161-L186`](../rtl/game/maze_generator.v#L161-L186)）：以 `lfsr[1:0]` 為起始偏移 `d0`，依序檢查 `d0, d0+1, d0+2, d0+3`，第一個在 `sel_vec` 為 `1` 的方向即為 `chosen_dir`。
4. **雙寫入埠同時挖通**（[`L201-L234`](../rtl/game/maze_generator.v#L201-L234)、[`L384-L395`](../rtl/game/maze_generator.v#L384-L395)）：組合邏輯算出兩房間之間的牆 `(dfs_wall_x, dfs_wall_y)` 與目標房間 `(dfs_targ_x, dfs_targ_y)`，同一拍透過 `wr_en1` 與 `wr_en2` 一併寫入 `0`（通道）。
5. **Growing-Tree 分支切換**（[`L621-L635`](../rtl/game/maze_generator.v#L621-L635)）：
   - 一般 DFS 總是從最新進入的房間繼續往下挖，容易出現極長的單線走廊。
   - 此處當 `lfsr[3] == 1` 且 `sp >= 2`（約 50% 機率）時，將新房間 `nxt` 交換存入堆疊中的隨機舊位置 `gt_rand_idx`，並改從原本在 `gt_rand_idx` 的舊房間繼續向外分支。
   - 若無未走訪鄰居且 `sp > 0`，則退回上一層（`sp <= sp - 1`）；當 `sp == 0` 且無鄰居時，49 間房間恰被 push 48 次與 pop 48 次（共 97 拍），生成樹 100% 連通完成。

### 4.6 `GEN_BRAID`：智慧破牆形成迴路

原始碼：[`rtl/game/maze_generator.v`](../rtl/game/maze_generator.v#L240-L324)、[`L656-L686`](../rtl/game/maze_generator.v#L656-L686)

純生成樹沒有任何迴路，死路較多。`GEN_BRAID` 階段會從 84 面內部隔牆（42 面 `wall_e` + 42 面 `wall_s`）中隨機挑出最多 `BRAID_COUNT = 10` 面牆打通，但必須同時滿足以下條件（`braid_valid == 1`）：

1. **尚未被打通**（`we_intact` / `ws_intact`）：不浪費額度。
2. **不可形成 ≥3 段共線直通道**（`!we_makes_long` / `!ws_makes_long`）：檢查相鄰左右或上下各 1～2 格的牆是否已開，避免把迷宮打成筆直的大馬路。
3. **優先打碎長牆條**：前 36 次嘗試（`braid_try_cnt < 36`）開啟 `braid_strip_only`，只允許打破兩側相鄰牆都還完整的「牆條中段」（`we_in_wall_strip` / `ws_in_wall_strip`）；後半段嘗試才放寬限制。

成功打通 10 面牆或嘗試滿 `MAX_BRAID_TRIES = 64` 次後，進入 `GEN_RIM`。

### 4.7 `GEN_RIM`：邊緣展開（27 拍）

原始碼：[`rtl/game/maze_generator.v`](../rtl/game/maze_generator.v#L330-L358)、[`L688-L723`](../rtl/game/maze_generator.v#L688-L723)

7×7 房間的範圍是 `1..13`，若不額外處理，`x = 14` 與 `y = 14` 會與外框 `x = 15, y = 15` 黏在一起變成兩格厚的牆。`GEN_RIM` 花 27 拍依序展開右邊緣 `x = 14` 與下邊緣 `y = 14`：

| `rim_step` | 目標區域 | 規則與幾何保證 |
|---|---|---|
| `0..5` | 右邊緣偶數列 `(14, 2k+2)` | 僅當內側 `(13, 2k+2)` 是牆（`rim_ws_row[6] == 1`）且上一步沒挖（`!prev_rim_carved`）時才挖，同時一併挖開 `(14, 2k+1)` 並記錄 `rim_r_odd[k]` 與 `rim_r_odd[k+1]` 必須打通，確保繞過偶數格的通道兩端都連回奇數房間。 |
| `6..12` | 右邊緣奇數列 `(14, 2k+1)` | 凡 `rim_r_odd[k]` 為 1 者必挖；其餘依 `lfsr[0]` 隨機挖成小凹室（因緊鄰奇數房間 `(13, 2k+1)`，100% 可達）。 |
| `13..18` | 下邊緣偶數欄 `(2k+2, 14)` | 邏輯對稱於步驟 `0..5`，檢查 `(2k+2, 13)` 是否為牆與 `!prev_rim_carved`。 |
| `19..25` | 下邊緣奇數欄 `(2k+1, 14)` | 邏輯對稱於步驟 `6..12`。 |
| `26` | 右下角 `(14, 14)` | `rim_corner_carve = rim_r_odd[6] ^ rim_b_odd[6]`：僅當上方 `(14, 13)` 與左方 `(13, 14)` **恰好一側**已挖開時才挖開 `(14, 14)`。若兩側都開則再挖會造成 `(13,13)-(14,14)` 的 2×2 空洞；若兩側都沒開則挖了會變成孤島。 |

這套規則以數學保證：外框四邊均為嚴格 1 格厚實心牆、全圖無任何 2×2 空洞、所有空地 100% 連通。

### 4.8 三象限電池與右下三角出口放置

原始碼：[`rtl/game/maze_generator.v`](../rtl/game/maze_generator.v#L462-L500)

所有物件皆放置在**奇數座標房間**（保證 100% 為通道且與起點 `(1, 1)` 分離）：

- **3 顆電池**各自限定在互不重疊的區域，分散探索路線：

| 電池 | `x` 候選 | `y` 候選 | 分布區域 |
|---|---|---|---|
| `bat0` | `7, 9, 11, 13` | `1, 3` | 右上區 |
| `bat1` | `5, 7, 9, 11` | `5, 7` | 中央區 |
| `bat2` | `1, 3, 5, 7` | `9, 11` | 左下區 |

- **出口**：從右下三角形區域（房間座標 `cx + cy >= 9`）的 9 個奇數座標中隨機選取（**刻意排除 `(13, 13)`**，避免出口總在最右下角太好猜）。該區域與起點 `(1, 1)` 及 3 個電池區域完全互斥，不可能發生座標重疊。

---

## 5. 迷宮儲存（map_manager）

原始碼：[`rtl/game/map_manager.v`](../rtl/game/map_manager.v)

- **儲存結構**：`reg [15:0] maze_ram [0:15]`，共 16 列 × 16 位元；`1 = 牆壁（WALL）`、`0 = 通道（PATH）`。
- **硬體重置初始值**（[`L52-L68`](../rtl/game/map_manager.v#L52-L68)）：載入一張預設的 16×16 迷宮，供單元測試與上電安全使用；在正式遊戲中，進入 `GENERATING` 後會由 `maze_generator` 完全覆寫。
- **同步清圖與雙寫入埠**（[`L69-L89`](../rtl/game/map_manager.v#L69-L89)）：
  - `clear_all == 1` 時將全部 16 列設為 `16'hFFFF`（全牆），並可同時透過埠 1 寫入 1 格（例如挖開中心點 `(7,7)`）。
  - 一般寫入時使用 `mask = 16'h8000 >> wr_x` 進行位元遮罩更新；若埠 1 與埠 2 同一拍寫入同一列 `r`，會合併兩組遮罩一次寫入，避免後者覆蓋前者。
- **雙組合邏輯讀取埠**（[`L92-L96`](../rtl/game/map_manager.v#L92-L96)）：
  - `is_wall = maze_ram[query_y][4'd15 - query_x]` → 供 `collision_detector` 即時查詢目標格是否為牆。
  - `row_wall = maze_ram[scan_row]` → 供 `map_renderer` 整列讀取目前掃描線的牆壁分布。

---

## 6. 玩家移動與碰撞偵測

### 6.1 `collision_detector` — 純組合邏輯邊界與牆壁檢查

原始碼：[`rtl/game/collision_detector.v`](../rtl/game/collision_detector.v#L40-L82)

1. 根據目前的 `(player_x, player_y)` 與輸入方向 `move_dir`，計算候選座標 `(cand_x, cand_y)`。
2. **防止 4-bit 溢位環繞**：若玩家已在邊界（例如 `player_y == 4'd0` 仍按 `UP`，或 `4'd15` 仍按 `DOWN`），直接拉高 `out_of_bounds = 1` 且不執行加減法，避免 `0 - 1` 變成 `15` 造成瞬間穿牆傳送。
3. `(cand_x, cand_y)` 直接送入 `map_manager` 查出 `target_is_wall`。
4. 產生最終許可訊號與下一步座標：
   ```verilog
   assign step_valid = move_valid && move_allow && !out_of_bounds && !target_is_wall;
   assign next_x     = step_valid ? cand_x : player_x;
   assign next_y     = step_valid ? cand_y : player_y;
   ```
   `step_valid` 是整個遊戲系統的核心事件脈波：下游的玩家座標、探索記憶、電池拾取、能源扣減與動畫相位全部共用這個訊號，保證在同一個時脈邊緣同步結算。

### 6.2 `player_controller` — 玩家座標暫存器

原始碼：[`rtl/game/player_controller.v`](../rtl/game/player_controller.v#L25-L36)

- 硬體重置 `rst` 或狀態機同步初始化 `game_init` 時，將 `(player_x, player_y)` 歸位到 `(INIT_X, INIT_Y)`（預設 `(1, 1)`）。
- 只有當 `step_valid == 1` 時，才在時脈正緣將座標更新為 `(next_x, next_y)`。

---

## 7. 3×3 永久探索記憶（exploration_memory）

原始碼：[`rtl/game/exploration_memory.v`](../rtl/game/exploration_memory.v)

- **儲存結構**：`reg [15:0] explored_row [0:15]`，共 256-bit，`1` 表示已探索、`0` 表示未探索（迷霧）。
- **X 軸遮罩產生函式 `make_x_mask(cx)`**（[`L41-L54`](../rtl/game/exploration_memory.v#L41-L54)）：
  ```verilog
  m = (16'h8000 >> cx);
  if (cx > 4'd0)  m = m | (16'h8000 >> (cx - 4'd1));
  if (cx < 4'd15) m = m | (16'h8000 >> (cx + 4'd1));
  ```
  在 `cx = 0` 或 `15` 時自動裁掉超出邊界的位元，嚴格防止位元位移溢位到相鄰列。
- **初始化與永久累加更新**（[`L62-L92`](../rtl/game/exploration_memory.v#L62-L92)）：
  - `rst` 或 `game_init` 時清空全圖，並立即點亮起點 `(INIT_X, INIT_Y)` 周圍 3×3 區域。
  - 當 `explore_en && update_valid`（頂層接 `step_valid`）時，將 `(update_x, update_y)` 周圍（`y-1`, `y`, `y+1`，同樣做邊界裁切）與 `upd_x_mask` 做**位元 OR（`|=`)**。因為只做 OR 不做清除，探索過的區域會永久保留直到下次 `game_init`。
- **即時照亮**：頂層將 `update_x/y` 接到 `next_x/y`（而非舊的 `player_x/y`），讓玩家踏出一步的同時，新位置周圍 3×3 區域便立刻被點亮。

---

## 8. 電池與出口管理（item_manager）

原始碼：[`rtl/game/item_manager.v`](../rtl/game/item_manager.v)

| 訊號 | 類型 | 功能說明 |
|---|---|---|
| `battery_pickup_now` | 組合邏輯 | 當 `item_en && step_valid` 且 `(next_x, next_y)` 踩到**尚未拾取**的電池（`!battery_collected[i]`）時立即為 `1`，讓 `energy_manager` 能在**同一拍**完成 `-1 + 20` 結算。 |
| `battery_collected[2:0]` | 暫存器 | 記錄 3 顆電池是否已被拾取；拾取後鎖存為 `1` 防止重複加能量，直到 `game_init` 才清零。 |
| `battery_picked_pulse` | 暫存器 | 拾取電池後的下一個時脈拉高 1 拍，通知 `lcd_controller` 顯示 `BATTERY FOUND!` 橫幅。 |
| `at_exit` | 組合邏輯 | `(player_x == exit_x) && (player_y == exit_y)`，供 `game_fsm` 判定過關。 |
| `next_at_exit` | 組合邏輯 | 預判下一步是否踏上出口（備用介面）。 |
| `bat_row_mask[15:0]` / `exit_row_mask[15:0]` | 組合邏輯 | 依目前掃描線 `scan_row` 輸出該列中未拾取電池與出口的 16-bit 位元遮罩，供 `map_renderer` 繪製。 |

---

## 9. 能源管理（energy_manager）

原始碼：[`rtl/game/energy_manager.v`](../rtl/game/energy_manager.v#L40-L60)

```verilog
assign after_move  = {1'b0, energy} - {1'b0, STEP_COST};
assign after_bat   = battery_pickup_now ? (after_move + {1'b0, BATTERY_GAIN}) : after_move;
assign next_energy = (after_bat > {1'b0, MAX_ENERGY}) ? MAX_ENERGY : after_bat[6:0];
```

- **8-bit 無號數中間運算**：先將 7-bit `energy`（0..100）擴展為 8-bit 計算 `energy - 1 + 20`，避免加到超過 `127` 時發生 7-bit 溢位歸零，最後再飽和限制在 `MAX_ENERGY = 100`。
- **更新與保護條件**：僅在 `energy_en && step_valid && (energy >= STEP_COST)` 時更新：
  - 撞牆或出界時 `step_valid == 0`，不扣能源。
  - `energy == 0` 時停止扣減，防止下溢。
  - **最後一點能源救命規則**：若 `energy == 1` 且這一步剛好踩到未拾取的電池，單週期算式 `1 - 1 + 20 = 20` 會直接讓 `energy` 變成 `20`，`out_of_energy` 不會成立。
- **重置與換關**：`rst` 載入 `100`；`game_init` 載入 `game_fsm` 送來的當關起始能源 `init_energy`（`100 → 90 → … → 30`）。
- **狀態旗標**：`out_of_energy = (energy == 0)`；`low_energy = (energy > 0) && (energy <= 15)`（觸發 LCD 警告）。

---

## 10. 閃爍動畫（animation_controller）

原始碼：[`rtl/display/animation_controller.v`](../rtl/display/animation_controller.v#L31-L50)

因為實機為單色紅色 LED Matrix（無灰階、無 PWM），必須靠不同頻率與節奏的閃爍來區分遊戲物件。模組以 `8 Hz` 的 `ce_anim`（每 tick = 125 ms）驅動 3-bit 相位計數器 `anim_phase`（`0..7` 循環，週期 1 秒）：

| 輸出訊號 | 產生邏輯 | 視覺節奏 | 設計目的 |
|---|---|---|---|
| `blink_player` | 每 `ce_anim` 翻轉一次；`step_valid` 時強制設為 `PLAYER_STEP_RESET_VAL`（`1`） | **4 Hz** 快閃（亮 125 ms / 滅 125 ms） | 節奏最快最明顯；每次移動瞬間強制點亮，避免玩家剛好在熄滅半週期移動時「視覺消失」。 |
| `blink_battery` | `(anim_phase < 3'd4)` | **1 Hz** 慢閃（亮 0.5 秒 / 滅 0.5 秒） | 與玩家和牆壁（恆亮）明確區隔。 |
| `blink_exit` | `(anim_phase == 3'd0 \|\| anim_phase == 3'd2)` | 每秒「**閃兩下、停頓**」雙閃信標 | 一看就知道是特殊終點目標，不會與電池混淆。 |

---

## 11. 畫面合成（map_renderer）

原始碼：[`rtl/display/map_renderer.v`](../rtl/display/map_renderer.v#L45-L77)

純組合邏輯，根據目前的掃描列 `scan_row` 計算出該列 16 個像素 `row_pixels[15:0]`：

### 模式 A：`preview_mode == 1`（開局預覽，優先於一般模式）
1. 玩家起點 `(player_x, player_y)`：恆亮（`1'b1`），當作玩家記憶相對位置的空間錨點。
2. 3 顆隨機電池（`bat_row_mask`）：以 `blink_player`（4 Hz）快閃提醒位置。
3. 其餘所有牆壁、通道與出口：強制熄滅（`1'b0`），**不劇透迷宮路徑**。

### 模式 B：一般遊戲 / 結束揭露（`preview_mode == 0`），依優先權由高到低判定

| 優先權 | 判斷條件 | 輸出像素 |
|---|---|---|
| 1 | `!reveal_map && !explored_row[bit_idx]` | `1'b0`（未探索區域保持黑暗迷霧） |
| 2 | `scan_row == player_y && x == player_x` | `blink_player`（4 Hz） |
| 3 | `bat_row_mask[bit_idx]` | `blink_battery`（1 Hz） |
| 4 | `exit_row_mask[bit_idx]` | `blink_exit`（雙閃信標） |
| 5 | 其他（已探索地形，或 `reveal_map == 1` 的全圖） | 牆壁為 `1'b1`（恆亮）、通道為 `PATH_EXPLORED_ON`（預設 `1'b0` = 滅） |

預設 `PATH_EXPLORED_ON = 1'b0` 稱為 **Plan B Maze Outline**：已探索區域只點亮牆壁輪廓、通道保持熄滅，讓單色點陣畫面乾淨易讀，不會整片亮成一團。進入 `VICTORY` 或 `GAME_OVER` 時 `reveal_map = 1`，跳過第 1 條迷霧遮蔽，揭露整張迷宮。

---

## 12. LED Matrix 掃描驅動（led_matrix_driver）

原始碼：[`rtl/display/led_matrix_driver.v`](../rtl/display/led_matrix_driver.v#L39-L63)

- **逐列動態掃描**：每當 `en_scan == 1` 時，輸出目前 `scan_row` 對應的 one-hot 列選訊號 `raw_row = 16'h0001 << scan_row` 與該列 16 個行資料 `raw_col`，並將 `scan_row` 遞增 `1`（0..15 循環）。在 1000 Hz 下整張畫面更新率為 `62.5 Hz`。
- **同步暫存防殘影（Anti-Ghosting）**：`row_out` 與 `col_out` 在同一個時脈正緣一起更新，不會出現「已經換到下一列、但行資料還殘留上一列」的鬼影現象。
- **極性與左右順序參數化**：透過 `ROW_ACTIVE_HIGH`、`COL_ACTIVE_HIGH` 與 `COL_MSB_LEFT`（`main` 設定為 `1`）可快速適配不同廠牌或接線的 LED Matrix，不需修改核心邏輯。

---

## 13. 文字型 LCD 控制（lcd_controller）

原始碼：[`rtl/display/lcd_controller.v`](../rtl/display/lcd_controller.v)

> ⚠️ **硬體協定重點**：SMIMS VeriInstrument 內建的 12-bit Text LCD **不是**標準 HD44780 晶片：
> - **字元編碼**：`LCD_CODE = ASCII - 8'h20`（空白 `' '` = `8'h00`，數字 `'0'..'9'` = `8'h10..8'h19`）。
> - **隱藏游標指令**：`RS = 0, RW = 0, DB = 8'hFC`。
> - **寫入時序**：`EN` **下降緣（1 → 0）** 鎖存 `DB[7:0]`。
> - **清除與歸位**：`lcd_rst = 1` 直接清除整個螢幕並將游標歸回左上角。

### 13.1 電池橫幅與低能源警告計時器

原始碼：[`rtl/display/lcd_controller.v`](../rtl/display/lcd_controller.v#L60-L101)

- **拾取電池橫幅**：在 `PLAYING` 狀態收到 `battery_picked_pulse` 時，將 `bat_banner_cnt` 設為 `BANNER_TICKS`（預設 `12`，在 8 Hz `ce_anim` 下持續 `1.5 秒`），期間畫面顯示 `BATTERY FOUND! / ENERGY +20`。
- **低能源警告交替**：在 `PLAYING` 且 `low_energy == 1`（能源 1..15）且未顯示電池橫幅時，每 `WARN_TOGGLE_TICKS`（預設 `16`，即 `2 秒`）切換一次 `warn_page_sel`，輪流顯示 `WARNING! / LOW ENERGY` 與一般關卡資訊。剛進入低能源狀態時 `warn_page_sel` 預設為 `1`，立即發出警告。

### 13.2 髒旗標（Dirty Flag）與快照防閃爍機制

原始碼：[`rtl/display/lcd_controller.v`](../rtl/display/lcd_controller.v#L106-L118)

```verilog
assign cur_sig   = {game_state, level_bcd, energy, bat_banner_active, warn_page_active};
assign sig_dirty = (cur_sig != snap_sig);
```

若每個時脈都重畫 LCD，螢幕會嚴重閃爍。本模組只有當 `cur_sig`（目前要顯示的 5 項狀態）與上一次繪製的快照 `snap_sig` 不同時才啟動整頁重繪：
- 開始重繪時先鎖存 `snap_*`，整頁 32 個字元都依據 `snap_*` 產生，確保一頁之內文字不會前後矛盾。
- 若重繪過程中玩家又移動導致數值再次改變，任何時脈都能將 `refresh_pending` 拉高，等本次 32 字寫完後立刻接續重繪最新畫面。

### 13.3 免除法的 3 位數 BCD 轉換

原始碼：[`rtl/display/lcd_controller.v`](../rtl/display/lcd_controller.v#L128-L166)

因為 `snap_energy` 範圍固定為 `0..100`，模組使用階梯式比較減法（`>= 100`, `>= 90`, …, `>= 10`）直接求得百位 `bcd_h`、十位 `bcd_t` 與個位 `bcd_o`，完全避免綜合出耗費面積的硬體除法器。搭配 `{4'h1, digit}` 即可直接轉成 VeriInstrument 的數字編碼。

### 13.4 各狀態顯示內容（32 字元 ROM）

原始碼：[`rtl/display/lcd_controller.v`](../rtl/display/lcd_controller.v#L182-L474)

`char_idx` `0..15` 為第 1 行、`16..31` 為第 2 行：

| 遊戲狀態 / 子條件 | 第 1 行（16 字元） | 第 2 行（16 字元） |
|---|---|---|
| `TITLE` | `THE LAST LIGHT  ` | `PRESS START     ` |
| `GENERATING` | `GENERATING MAZE ` | `PLEASE WAIT...  ` |
| `PREVIEW` | `BATTERY PREVIEW ` | `MEMORIZE SPOTS! ` |
| `PLAYING`（電池橫幅） | `BATTERY FOUND!  ` | `ENERGY +20      ` |
| `PLAYING`（低能源警告） | `WARNING!        ` | `LOW ENERGY      ` |
| `PLAYING`（一般資訊） | `LEVEL: XX       ` | `ENERGY: XXX     ` |
| `PAUSE` | `PAUSED          ` | `PRESS RESUME    ` |
| `VICTORY` | `LEVEL CLEAR!    ` | `PRESS START NEXT` |
| `GAME_OVER` | `OUT OF ENERGY!  ` | `GAME OVER       ` |

### 13.5 整頁寫入狀態機

原始碼：[`rtl/display/lcd_controller.v`](../rtl/display/lcd_controller.v#L482-L561)

```mermaid
flowchart LR
    IDLE["S_IDLE"] -->|"dirty：鎖存快照, lcd_rst=1"| RST["S_RST_CLEAR：送 0xFC, EN=1"]
    RST --> CMD["S_CMD_LOW：EN=0 鎖存命令"]
    CMD --> CH["S_CHAR_HIGH：RS=1, 送字元, EN=1"]
    CH --> CL["S_CHAR_LOW：EN=0 鎖存字元"]
    CL -->|"char_idx < 31"| CH
    CL -->|"char_idx == 31"| IDLE
```

每次更新固定耗時 `3 + 32 × 2 = 67` 個 `ce_lcd` 週期（於 1000 Hz 下約 `67 ms`）。`lcd_rw` 恆為 `0`（只寫不讀）。

---

## 14. 頂層整合（main）與一步移動的完整時序

原始碼：[`rtl/top/main.v`](../rtl/top/main.v)

### 14.1 頂層 I/O（共 44 bits 輸出，對應 VeriInstrument `output0..output43`）

| 方向 | 訊號名稱 | 位寬 | 說明 |
|---|---|---|---|
| `input` | `CLOCK_50` | 1 | 系統時脈（VeriInstrument 設定 `Go 1000 Hz`） |
| `input` | `up, down, left, right` | 各 1 | 四方向移動按鈕 |
| `input` | `rst` | 1 | 硬體重置按鈕（任何狀態皆可回到 `TITLE` 並重置回第 1 關） |
| `input` | `start, pause` | 各 1 | 開始 / 繼續 / 略過預覽 / 下一關；暫停 / 繼續 |
| `output` | `M_R[15:0], M_C[15:0]` | 32 | 16×16 單色 LED Matrix 列 / 行輸出 |
| `output` | `lcd_db[7:0], lcd_rs, lcd_rw, lcd_en, lcd_rst` | 12 | 12-bit 文字型 LCD 匯流排 |

### 14.2 關鍵接線設計

- **7 顆按鈕配置**：`button_controller` 的 `btn_restart` 接成 `1'b0`（[`L163`](../rtl/top/main.v#L163)），以配合 VLA-USB 硬體只有 7 顆實體按鈕的限制（`up/down/left/right/rst/start/pause`）。
- **LED 熄滅閘控**：`assign row_pixels = display_en ? row_pixels_raw : 16'h0000;`（[`L354`](../rtl/top/main.v#L354)），確保 `TITLE` 與 `GENERATING` 期間不會顯示迷宮殘影。

### 14.3 按下一次「→」鍵的單週期連動時序

```mermaid
sequenceDiagram
    participant B as button_debounce
    participant D as move_decoder
    participant C as collision_detector
    participant M as map_manager
    participant R as 各同步暫存器模組
    B->>D: pulse_right（1 cycle 脈波）
    D->>C: move_valid=1, move_dir=2'b11
    C->>M: cand=(player_x+1, player_y)
    M-->>C: target_is_wall
    Note over C: step_valid = move_valid && move_allow<br/>&& !out_of_bounds && !target_is_wall
    C->>R: step_valid, next_x, next_y（同週期組合邏輯）
    Note over R: 下一個 clock 正緣同時更新：<br/>1. player_controller → 新座標<br/>2. exploration_memory → 點亮新位置 3×3<br/>3. item_manager → 鎖存電池拾取<br/>4. energy_manager → 扣 1（有電池則 +20）<br/>5. animation_controller → 玩家立即點亮
    R-->>R: 若新座標抵達出口或能源歸零 → 下一拍 game_fsm 轉移狀態
```

整個「輸入偵測 → 碰撞查詢 → 位置 / 迷霧 / 道具 / 能源結算」只跨越**一個時脈週期**的組合邏輯並在同一個正緣鎖存，徹底消除不同子系統之間差一拍造成的不一致風險。

---

## 15. 測試頂層與 Testbench

### 15.1 分階段硬體測試頂層（`rtl/top/`）

| 檔案 | 驗證目標 |
|---|---|
| [`top_phase1_led_test.v`](../rtl/top/top_phase1_led_test.v) | 使用 `led_pattern_gen` 驗證 LED 掃描方向與極性（全滅、全亮、單點、單列、棋盤、左上標記與 `'L'` 字形） |
| [`top_phase3_player_test.v`](../rtl/top/top_phase3_player_test.v) | 空白場地上的四方向移動與四邊/四角邊界阻擋 |
| [`top_phase4_maze_test.v`](../rtl/top/top_phase4_maze_test.v) | 固定迷宮儲存、牆壁碰撞與 `map_renderer` 顯示 |
| [`top_phase5_explore_test.v`](../rtl/top/top_phase5_explore_test.v) | 3×3 永久探索記憶與 Plan B Maze Outline 顯示 |
| [`top_phase6_energy_test.v`](../rtl/top/top_phase6_energy_test.v) | 能源扣減、電池拾取、出口判定與 7 段顯示器/LED 除錯輸出 |

### 15.2 自我檢查 Testbench（`sim/`）

| Testbench | 驗證重點 |
|---|---|
| [`tb_led_matrix_driver.v`](../sim/tb_led_matrix_driver.v) | `reset_sync`、`clock_divider`、`led_pattern_gen` 與兩種極性/位元順序之掃描輸出 |
| [`tb_button_input.v`](../sim/tb_button_input.v) | 按鍵毛刺濾除、1-cycle 脈波、長按不連發、同時多鍵拒絕 |
| [`tb_player_controller.v`](../sim/tb_player_controller.v) | 4 方向移動、四邊四角連續碰撞、牆壁/權限阻擋、`animation_controller` 相位重置 |
| [`tb_map_manager.v`](../sim/tb_map_manager.v) | 全圖 256 格 `is_wall` 與 `row_wall` 一致性檢查、撞牆、雙模式畫面合成 |
| [`tb_exploration_memory.v`](../sim/tb_exploration_memory.v) | 初始 3×3、移動永久累加、四角 2×2 邊界裁切、`game_init` 清除、`explore_en` 閘控 |
| [`tb_energy_manager.v`](../sim/tb_energy_manager.v) | 合法扣 1、撞牆不扣、同拍 `-1+20` 拾取、不可重複拾取、上限 100 飽和與歸零保護 |
| [`tb_maze_generator.v`](../sim/tb_maze_generator.v) | 10 組不同時間點生成之迷宮：耗時 `< 220` 拍、1 格厚外框、無 2×2 空洞、100% 連通、電池與右下三角出口合法性 |
| [`tb_game_system.v`](../sim/tb_game_system.v) | 7 狀態完整轉移、PREVIEW 不劇透與略過、最後 1 點能源踏上出口勝利優先、結束揭露全圖、過關接續下一關與能源遞減、LCD 輸出與防閃爍機制 |

完整編譯與執行指令請見 [`TEST_PLAN.md`](TEST_PLAN.md)。

---

## 16. 閱讀程式碼時的觀察與注意事項

1. **`cmd_restart` 在 `main` 中固定為 `0`**：因為 `btn_restart` 綁定 `1'b0`，`game_fsm` 內 `GAME_OVER / VICTORY → TITLE` 的 `cmd_restart` 分支在正式頂層不會觸發，實機上在結束畫面需按硬體 `rst` 回到標題並重置回第 1 關（與 `README.md` 規格一致）。
2. **出口候選機率略為不均**：`exit_idx = (exit_raw >= 4'd9) ? (exit_raw - 4'd9) : exit_raw` 將 4-bit（0..15）映射到 0..8，其中編號 `0..6` 各佔 `2/16` 機率、編號 `7..8` 各佔 `1/16` 機率；對遊戲體感影響極微，若要完全均勻可改用拒絕取樣或較大位寬取模。
3. **LED 位元順序註解細節**：`led_matrix_driver.v` 與 `led_pattern_gen.v` 的頭部註解寫「`row_pixels[x]` = 第 x 欄」，而 `map_renderer.v` 使用 `bit[15] = x=0`；目前 `main.v` 設定 `COL_MSB_LEFT = 1`，使 `M_C[0]` 對應到最左側 `x = 0`。實機驗證時若發現畫面左右鏡像，僅需切換 `COL_MSB_LEFT` 參數即可。
4. **重置後的預設迷宮**：`map_manager` 在 `rst` 時會載入預設固定迷宮，但因 `TITLE` 與 `GENERATING` 狀態下 `display_en = 0`（LED 全滅），玩家不會看到預設迷宮，且按下 `START` 後即會被隨機迷宮覆蓋。
