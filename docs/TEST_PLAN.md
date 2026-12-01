# Test Plan — THE LAST LIGHT（最後一盞燈）

## 1. 驗證策略

本專案採取 **由下而上（Bottom-Up）分階段驗證**：
1. 每個核心模組均須先以獨立 Verilog Testbench 在 `iverilog -g2001 -Wall` + `vvp` 通過自動檢查（Self-Checking Testbench，0 錯誤 / 0 警告），必要時以 `gtkwave` 檢視波形。
2. 各階段通過模擬驗證後，再進行系統整合測試與實體 FPGA 開發板（SMIMS VLA-USB + VeriInstrument）驗收。
3. 嚴禁為了讓模擬通過而修改既定遊戲規則；所有測試結果均以實際執行紀錄為準。

---

## 2. 單元與系統模擬驗證項目（對應 `sim/`，全數 8/8 PASS）

### 2.1 LED Matrix Driver & Clock Divider（`tb_led_matrix_driver.v` — Phase 1）
- [x] `reset_sync` 非同步觸發與同步釋放行為正確。
- [x] `clock_divider` 各組 Clock Enable（`en_led_scan`, `en_debounce`, `en_anim`, `en_lcd`）計數週期正確。
- [x] `led_matrix_driver` 列掃描順序、High-Active 極性與 `COL_MSB_LEFT=1` 映射正確。
- [x] `led_pattern_gen` 各顯示測試圖樣（全亮、全滅、單點、單列、棋盤格等）輸出正確。

### 2.2 Button & Input（`tb_button_input.v` — Phase 2）
- [x] 非同步按鈕輸入經 2-FF 同步化與防彈跳後無毛刺。
- [x] 短暫彈跳雜訊不會誤觸發事件。
- [x] 按住按鈕不放只會產生 **1 次** `move_valid` 脈衝，不會每個 clock 重複觸發。
- [x] 放開後再次按壓可正確產生下一次事件。
- [x] 四方向編碼正確（`00=UP`, `01=DOWN`, `10=LEFT`, `11=RIGHT`），同時按下多方向不產生斜向或模糊移動。
- [x] 系統控制鍵（`START` / `PAUSE` / `RESTART`）各產生單週期脈衝。

### 2.3 Player, Collision & Animation（`tb_player_controller.v`, `tb_map_manager.v` — Phase 3 & 4）
- [x] 四方向移動座標變化正確（UP: `y-1`, DOWN: `y+1`, LEFT: `x-1`, RIGHT: `x+1`）。
- [x] 四個邊界（`x=0`, `x=15`, `y=0`, `y=15`）向外移動被阻擋，無溢位或回繞。
- [x] 撞牆時玩家座標不變，`step_valid = 0`。
- [x] 連續合法按壓逐步移動一格；長按不連跳。
- [x] `map_manager` 單點查詢埠與列查詢埠 256 格 100% 一致。
- [x] `animation_controller` 玩家 / 電池 / 出口閃爍節奏與 `step_valid` 立即點亮行為正確。

### 2.4 Exploration Memory（`tb_exploration_memory.v` — Phase 5）
- [x] Reset / 新局開始時僅起點周圍 3×3 區域為已探索，其餘皆為 0。
- [x] 玩家移動後，新位置周圍 3×3 區域加入已探索集合。
- [x] 玩家離開原處後，先前已探索區域**永久保留為 1**。
- [x] 玩家位於四個角落 `(0,0)`, `(15,0)`, `(0,15)`, `(15,15)` 及邊緣時，3×3 探索不發生溢位或跨列污染。
- [x] 重新開始遊戲（`game_init`）後，探索紀錄完全重置回初始狀態。

### 2.5 Energy & Item Manager（`tb_energy_manager.v` — Phase 6）
- [x] Reset / 新局開始時能源初始化為指定 `INIT_ENERGY`（單元測試 `60`；全系統第 1 關 `100`，逐關 `-10` 至下限 `30`）。
- [x] 每次合法移動能源減 `1`。
- [x] 撞牆或越界移動能源不變。
- [x] 走到電池格時能源依「先扣 1、再加 20」規則更新（淨變化 +19），且不超過上限 `100`。
- [x] 剩餘 `1` 點能源踏上未領取電池時正確結算為 `20`，不誤觸 `out_of_energy`。
- [x] 重複經過已領取電池的位置不會再次補充能源。
- [x] 能源降至 `0` 時拉高 `out_of_energy` 並禁止後續扣減，不會下溢成 `127`。
- [x] 電池與出口皆位於可通行格（非牆壁），出口到達時拉高 `at_exit`。

### 2.6 Random Maze Generator（`tb_maze_generator.v` — 隨機迷宮、右下三角出口與連通性）
- [x] 四周 1 格厚外框牆壁（`x ∈ {0, 15}`, `y ∈ {0, 15}`）永為 `WALL`，`x=14` 與 `y=14` 均已展開為可通行路徑且全圖零 2×2 空洞；起點 `(1,1)` 與右下三角隨機出口 `(exit_x, exit_y)` 永為 `PATH`。
- [x] 出口嚴格位於右下三角奇數格（`x + y ≥ 20`）且永不在 `(13, 13)`，並在多次生成中具隨機變化。
- [x] 3 顆隨機電池與動態出口不重疊、不卡牆，且與起點互異。
- [x] 10 組隨機種子迷宮以 BFS 驗證起點 `(1,1)` 至動態出口、全部 3 顆電池及全圖所有空地（含 `x=14`/`y=14`）**100% 連通**。
- [x] 不同起始時刻觸發之迷宮具隨機差異性（45/45 組相異），防長條破牆正常運作。

### 2.7 Full Game System（`tb_game_system.v` — Phase 7 & 系統整合）
- [x] `TITLE` → `GENERATING` → `PREVIEW` → `PLAYING`（含自動逾時與按下 `START` 提前略過提示）。
- [x] `PREVIEW` 期間鎖定移動與探索，LED 僅亮恆亮起點 `(1,1)` 與 3 顆快閃電池（牆壁與出口全滅）；進入 `PLAYING` 後未探索電池立即隱藏。
- [x] `PLAYING` → `PAUSE` → `PLAYING`（暫停期間移動與能源凍結）。
- [x] `PLAYING` → `GAME_OVER`（能源歸零後停止移動與能源變化）。
- [x] `PLAYING` → `VICTORY`（抵達出口後停止正常操作；最後 1 點能源踏上出口優先判 `VICTORY`）。
- [x] `GAME_OVER` 停留時完整揭露迷宮；按下 `RST` / `cmd_restart` 回到 `TITLE` 並重置關卡為 `01`。
- [x] `VICTORY` 停留時完整揭露迷宮；按下 `START` 生成新迷宮並使關卡遞增至 `02`。
- [x] 下一關自動重置玩家座標、逐關遞減初始能源（`100 → 90 → … → 30` 下限）、探索記憶與電池；LCD 正確顯示新關卡號與初始能源。
- [x] 內建虛擬 2×16 VeriInstrument LCD 監測器逐字比對全部 9 組畫面（每組 32 字元）、`refresh_pending` 與協定完整性（`rw=0`, `0xFC` 指令數正確、`bad_cmds=0`）。
- [x] `map_renderer` 顯示規則驗證（方案 B 迷宮輪廓模式 `PATH_EXPLORED_ON = 0`）：
  - 未探索區域（`reveal_map = 0`）即使有電池、出口或牆壁皆強制輸出 `0`（OFF）。
  - 結束狀態（`reveal_map = 1`）忽略迷霧，顯示完整迷宮與剩餘物件。
  - 玩家、已探索電池、已探索出口依對應動畫訊號閃爍。
  - 已探索牆壁輸出 `1`（ON），已探索空地預設輸出 `0`（OFF）。

---

## 3. 本機模擬執行指令（`iverilog -g2001 -Wall`）

以下指令均於專案根目錄執行（全部已確認 0 錯誤 / 0 警告且 PASS）：

```powershell
# Phase 1: LED Matrix Driver & Clock Divider
iverilog -g2001 -Wall -s tb_led_matrix_driver -o sim/tb_led_matrix_driver.out rtl/common/*.v rtl/display/led_matrix_driver.v rtl/display/led_pattern_gen.v sim/tb_led_matrix_driver.v
vvp sim/tb_led_matrix_driver.out

# Phase 2: Button Input & Debounce
iverilog -g2001 -Wall -s tb_button_input -o sim/tb_button_input.out rtl/input/button_debounce.v rtl/input/move_decoder.v rtl/input/button_controller.v sim/tb_button_input.v
vvp sim/tb_button_input.out

# Phase 3: Player Controller, Collision & Animation
iverilog -g2001 -Wall -s tb_player_controller -o sim/tb_player_controller.out rtl/game/collision_detector.v rtl/game/player_controller.v rtl/display/animation_controller.v sim/tb_player_controller.v
vvp sim/tb_player_controller.out

# Phase 4: Map Manager & Renderer (including Terminal Reveal)
iverilog -g2001 -Wall -s tb_map_manager -o sim/tb_map_manager.out rtl/game/map_manager.v rtl/game/collision_detector.v rtl/game/player_controller.v rtl/display/map_renderer.v sim/tb_map_manager.v
vvp sim/tb_map_manager.out

# Phase 5: Exploration Memory
iverilog -g2001 -Wall -s tb_exploration_memory -o sim/tb_exploration_memory.out rtl/game/map_manager.v rtl/game/collision_detector.v rtl/game/player_controller.v rtl/game/exploration_memory.v rtl/display/map_renderer.v sim/tb_exploration_memory.v
vvp sim/tb_exploration_memory.out

# Phase 6: Energy & Item Manager
iverilog -g2001 -Wall -s tb_energy_manager -o sim/tb_energy_manager.out rtl/game/map_manager.v rtl/game/collision_detector.v rtl/game/player_controller.v rtl/game/exploration_memory.v rtl/game/item_manager.v rtl/game/energy_manager.v rtl/display/map_renderer.v sim/tb_energy_manager.v
vvp sim/tb_energy_manager.out

# Random Maze Generator & BFS Connectivity
iverilog -g2001 -Wall -s tb_maze_generator -o sim/tb_maze_generator.out rtl/game/maze_generator.v rtl/game/map_manager.v sim/tb_maze_generator.v
vvp sim/tb_maze_generator.out

# Full Game System (FSM, Random Maze, Preview, LCD, Terminal Reveal, Next Level)
iverilog -g2001 -Wall -s tb_game_system -o sim/tb_game_system.out rtl/common/*.v rtl/input/*.v rtl/game/*.v rtl/display/*.v sim/tb_game_system.v
vvp sim/tb_game_system.out

# Top-level `main` Compilation Check
iverilog -g2001 -Wall -s main -o sim/main_check.out rtl/common/*.v rtl/input/*.v rtl/game/*.v rtl/display/*.v rtl/top/main.v
```

---

## 4. 實體硬體測試計畫（Phase 8 — Quartus II 9.0 + SMIMS VLA-USB 實機驗收）

### 4.1 顯示與方向核對
- [ ] Quartus II 9.0 編譯 `rtl/main.qpf` 無未綁定腳位與嚴重時序錯誤，資源使用符合 `EP1C6Q240C8` 限制。
- [ ] VeriInstrument 設為 `Go 1000 Hz`，確認 16×16 Matrix LED 左上角 `(0,0)` 至右下角 `(15,15)` 方向正確、無錯列或鬼影。
- [ ] LCD 初始化成功並穩定顯示全部 9 組畫面（無亂碼、無閃爍、無超長截斷）。

### 4.2 完整遊玩流程實機驗收
- [ ] 7 顆按鈕（`up`/`down`/`left`/`right`/`start`/`pause`/`rst`）手感正確、單壓單步不連跳。
- [ ] `TITLE` → `GENERATING` → `PREVIEW`（2 秒自動結束與按 `START` 提前略過）→ `PLAYING` → `PAUSE` 流程正常。
- [ ] 探索迷宮、拾取隨機電池（`+20` 與 1.5 秒橫幅）、低電量（`≤ 15`）交替警告皆正常觸發。
- [ ] 能源耗盡進入 `GAME_OVER` 後完整揭露迷宮，按 `RST` 回到標題並重置回第 1 關。
- [ ] 抵達右下三角隨機出口進入 `VICTORY` 後完整揭露迷宮，按 `START` 生成下一關且 LCD 顯示 `LEVEL: 02`。
