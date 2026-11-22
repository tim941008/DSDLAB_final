# Project Setup — THE LAST LIGHT（最後一盞燈）

## 1. 現有工作區與環境盤點

- **工作區路徑**：`c:\Users\User\Desktop\DSD\DSDLAB`
- **版本控制**：Git（已初始化，`.gitignore` 已忽略 `.vscode/`, `*.log`, `*.vcd`, `*.out`）
- **現有 FPGA 專案狀態**：盤點時尚未存在任何 Verilog 原始碼或 FPGA 合成專案檔（無 `.qpf` / `.qsf` / `.xpr` / `.xdc`）。
- **已確認安裝之模擬工具**：
  - `iverilog`：`C:\iverilog\bin\iverilog.exe`
  - `vvp`：`C:\iverilog\bin\vvp.exe`
  - `gtkwave`：`C:\iverilog\gtkwave\bin\gtkwave.exe`
- **合成 / 燒錄工具（FPGA Toolchain）**：
  - **已確認**：Altera **Quartus II** + **SMIMS VeriInstrument**（透過 USB 2.0 連接 **SMIMS VLA-USB / VeriLite** 開發板，晶片型號 **`EP1C6Q240C8`**）。
  - 本機 `PATH` 未偵測到 `quartus_sh`；實際合成與燒錄於 Quartus II GUI + VeriInstrument 進行。

---

## 2. Verilog 模擬指令範例

所有模組優先使用 **Verilog-2001 (`-g2001`)** 撰寫，確保跨工具鏈相容性。使用 Icarus Verilog 執行單一 Testbench 的指令範例如下：

```powershell
# 編譯（範例）
iverilog -g2001 -o sim/tb_example.out rtl/game/example.v sim/tb_example.v

# 執行模擬
vvp sim/tb_example.out

# 若有產生 VCD 波形檔，以 GTKWave 開啟
gtkwave sim/tb_example.vcd
```

> [!NOTE]
> `.vscode/tasks.json` 目前設定為將同一資料夾內所有 `.v` 以 `-g2012` 編譯；因本專案採用分層資料夾（`rtl/` 與 `sim/` 分離），建議使用命令列或後續新增專用的模擬腳本來指定來源檔與 `-g2001`。

---

## 3. 開發階段進度總覽

| Phase | 目標 | 狀態 |
|---|---|---|
| **Phase 0** | 硬體與環境確認、專案架構與文件初始化 | 完成（僅 `16x16 Matrix LED` 極性/位元順序保留參數化待實機確認） |
| **Phase 1** | LED Matrix Driver 與硬體顯示測試 | 完成（`iverilog` 14/14 PASS + Web FPGA Simulator Verilator WASM 0 error / 0 warning 畫面驗證通過） |
| **Phase 2** | 按鈕同步、防彈跳與方向解碼 | 完成（`tb_button_input` 9/9 PASS） |
| **Phase 3** | 玩家移動與邊界檢查（空地測試） | 完成（`tb_player_controller` 0 警告全數 PASS + Web FPGA Simulator 四方向與邊界阻擋實測通過） |
| **Phase 4** | 固定 16×16 迷宮、碰撞與 Renderer | 完成（`tb_map_manager` 0 警告全數 PASS + Web FPGA Simulator 0 error / 0 warning 迷宮實測通過） |
| **Phase 5** | 256-bit 永久探索記憶（3×3 範圍） | 完成（方案 B 切換零回歸 + `tb_exploration_memory` 全數 PASS + Web FPGA Simulator 0 error / 0 warning 三項實測通過） |
| **Phase 6** | 能源管理與電池系統 | 完成（`tb_energy_manager` 10/10 PASS + Web FPGA Simulator 0 error / 0 warning 全流程實測通過） |
| **Phase 7** | 遊戲狀態機（FSM）與 LCD 控制器 | 完成（全部 7 個 Testbench 0 警告全數 PASS + Web FPGA Simulator 0 error / 0 warning 全狀態實測通過） |
| Phase 8 | 最終迷宮整合、平衡與實機驗收 | 未開始 |
