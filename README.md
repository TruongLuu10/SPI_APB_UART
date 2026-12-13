# `tt_um_hust_apb_uart` — APB4 UART with SPI Bridge (Tiny Tapeout SKY130 1×1)

Thiết kế ngoại vi **APB4 UART** tích hợp cầu giao tiếp **SPI Mode-0 (`spi2apb`)** đóng gói theo chuẩn **Tiny Tapeout `1×1` (`tt_um_hust_apb_uart`)** trên công nghệ **SkyWater SKY130A** (`sky130_fd_sc_hd`), tần số hoạt động **25 MHz** (`40 ns`).

---

## 1. Công nghệ & Môi trường phát triển (Tech Stack & EDA Flow)

| Thành phần | Công cụ / Phiên bản / Cấu hình |
|---|---|
| **PDK & Thư viện cell** | SkyWater `sky130A` — Standard cells `sky130_fd_sc_hd` |
| **Khung tích hợp** | Tiny Tapeout `1×1` macro (`tt_um_hust_apb_uart`), clock `25 MHz` |
| **Hệ điều hành & Shell** | Windows 11 + **WSL2 (Ubuntu)** + **Nix Flake** (`/home/skun/librelane`) |
| **RTL Synthesis & PnR Flow** | **LibreLane** (Yosys, OpenROAD, TritonRoute, OpenSTA) |
| **Physical Verification & Sign-off** | **Magic** (DRC), **KLayout** (FEOL/BEOL/offgrid/pin/area DRC), **Netgen** (LVS), Antenna check, Tiny Tapeout `precheck.py` |
| **Lint & Formal Equivalence** | **Verilator** (`--lint-only -Wall`), **Yosys** (`0.62`), **SymbiYosys (`sby` / `abc pdr`)**, **EQY** |
| **Simulation & Coverage** | **Questa Sim / Questa Altera Starter Edition 2025.2** (`vlog`, `vsim`, `vcover`), Icarus Verilog |

---

## 2. Cấu trúc thư mục dự án

```text
tt_um_hust_apb_uart_github/
├── README.md                          # Tổng quan, công nghệ, kết quả & hướng dẫn tái lập
├── .gitignore
├── docs/
│   ├── HD-APB-UART-tuong-tac.html     # Đặc tả hệ thống & tiêu chí đánh giá (G1–G9)
│   ├── HD-STA.html                    # Hướng dẫn phân tích thời gian tĩnh (STA)
│   ├── HD-testplan-testbench.html     # Hướng dẫn testplan & testbench
│   └── dv_plans/                      # Kế hoạch kiểm chứng (DV plans) & đặc tả tự xây dựng
│       ├── SPI2APB_SPEC.md
│       ├── uart_tx_rx_spec_v2.md
│       ├── baud_gen_dv_plan_v1.2.md
│       ├── apb_regs_dv_plan_v2.md
│       ├── uart_tx_rx_dv_plan.md
│       ├── apb_uart_dv_plan_v2.md
│       └── apb_uart_system_dv_plan_v2.md
├── rtl/                               # 14 file Verilog-2001 RTL + rtl.f
│   ├── rtl.f
│   ├── tt_um_hust_apb_uart.v          # Top wrapper Tiny Tapeout
│   ├── spi2apb.v / spi_fsm.v / spi_datapath.v
│   ├── apb_uart.v / apb_uart_core.v / apb_regs.v / baud_gen.v
│   └── uart_tx*.v / uart_rx*.v
├── dv/                                # Kiểm chứng tự xây dựng (Unit TB, GLS SDF, Coverage)
│   ├── unit_tb/                       # Testbench tự xây dựng ở mức khối & hệ thống
│   ├── gls_sdf/                       # Gate-Level Simulation có SDF thực (tt, ss, ff)
│   └── coverage/                      # Báo cáo code coverage (cov_summary_b4_rtl.txt)
├── formal/                            # Kiểm tra tương đương hình thức (Yosys BMC, SBY, EQY)
├── sta/
│   ├── constraints/tt_um_hust_apb_uart.sdc
│   ├── pre_pnr/                       # STA & Power trước PnR (3 corners)
│   └── post_pnr/                      # STA & Power sau route (9 corners)
└── layout/                            # Cấu hình LibreLane, metrics, sign-off & layout final
    ├── config.json
    ├── metrics.json / metrics.csv
    ├── signoff/precheck_results.md    # Magic DRC, KLayout DRC, Tiny Tapeout 17/17 PASS
    └── final/                         # GDS, DEF, LEF, Netlist (.nl.v/.pnl.v), SDF, SPEF, ODB, PNG
```

*(Ghi chú: Thư mục này chỉ chứa RTL, DV plans và testbench/kết quả tự xây dựng; không chứa bộ test public/hidden của hệ thống chấm).*

---

## 3. Tổng hợp kết quả đạt được

### 3.1. Kiểm chứng chức năng (DV), Coverage & GLS có SDF
- **Code Coverage (DUT — `vcover`):**
  - **Statement coverage:** **`93.31%` (`321 / 344`)** (`>= 90%`)
  - **Branch coverage:** **`93.97%` (`187 / 199`)** (`>= 90%`)
  - Nguồn: [cov_summary_b4_rtl.txt](dv/coverage/cov_summary_b4_rtl.txt)
- **Gate-Level Simulation có SDF thực (`Questa 2025.2`, netlist `tt_um_hust_apb_uart.nl.v`):**
  - Annotate đầy đủ **`5,332`** module path delays (`2,722` IOPATH + `2,854` INTERCONNECT) và **`2,151`** timing checks (`478` setup, `478` hold, `239` recovery, `717` width, `239` removal).
  - Corner `tt` (`-sdftyp`), `ss` (`-sdfmax`), `ff` (`-sdfmin`): **`16/16 checks PASS`, `0` timing violations** ([sim_gls_tt.log](dv/gls_sdf/sim_gls_tt.log), [sim_gls_ss.log](dv/gls_sdf/sim_gls_ss.log), [sim_gls_ff.log](dv/gls_sdf/sim_gls_ff.log)).
- **Formal Equivalence (`RTL` vs `tt_um_hust_apb_uart.nl.v`):**
  - **Bounded 15 chu kỳ (`yosys_bmc.ys`):** **PASS** (`SAT proof finished - no model found: SUCCESS!`) ([yosys_bmc.log](formal/yosys_bmc.log)).
  - **Unbounded `sby` (`abc pdr`):** đạt frame `101` với `0` phản ví dụ trước timeout `120s` ([sby_unbounded_rst.log](formal/sby_unbounded_rst.log)).

### 3.2. Phân tích thời gian tĩnh (STA — `25 MHz` / `40 ns`) & Công suất (Power)

| Giai đoạn | Corners | Setup WS (ns) | Setup Vio | Hold WS (ns) | Hold Vio | Max Cap / Slew Vio | Nguồn |
|---|---|---:|---:|---:|---:|---:|---|
| **Pre-PnR** | 3 corners (`tt`, `ss`, `ff`) | `+30.1146` | `0` | `-0.0962` | `15` | `1` / `97` | [pre_pnr/summary.rpt](sta/pre_pnr/summary.rpt) |
| **Post-PnR** | **9 corners** (`nom`/`min`/`max` × `tt`/`ss`/`ff`) | **`+29.0267`** (`max_ss`) | **`0`** | **`+0.2064`** (`min_ff`) | **`0`** | **`0` / `0`** | [post_pnr/summary.rpt](sta/post_pnr/summary.rpt) |

- **Công suất Post-PnR tại `nom_tt_025C_1v80` (`1.80 V`, `25 °C`):**
  - **Total:** **`432.16 µW` (`0.4322 mW`)** (Internal `340.55 µW` [78.8%], Switching `91.60 µW` [21.2%], Leakage `8.01 nW`) — Sequential `57.3%`, Clock `39.5%`, Combinational `3.2%` ([power_nom_tt_025C_1v80.rpt](sta/post_pnr/power_nom_tt_025C_1v80.rpt)).
  - **Worst-case corner (`metrics.json`):** **`507.80 µW` (`0.5078 mW`)**, Leakage `16.47 nW`.

### 3.3. Layout & Sign-off (Tiny Tapeout `1×1`)
- **Diện tích Die / Core:** `17,954.7 µm²` / `16,493.3 µm²`
- **Standard cell area / Utilization:** `13,700.6 µm²` / **`83.07%`**
- **Wirelength / Vias:** `28,964 µm` / `8,310` vias
- **Sign-off:** Route DRC `0`, Magic DRC `0`, KLayout DRC `0`, LVS `0` lỗi, Antenna `0`, Tiny Tapeout Precheck **`17/17 PASS`** ([metrics.json](layout/metrics.json), [precheck_results.md](layout/signoff/precheck_results.md)).
- **Ảnh render layout (Flat B4):** [tt_um_hust_apb_uart.png](layout/final/render/tt_um_hust_apb_uart.png).
- **Ảnh & trạng thái phiên bản Hierarchical 5 macro (`tt1x1_top_v24`, `161 × 111.52 µm`):**
  - Top routed 5 macro: [top_routed_boxes.png](layout/hierarchical_5macro/review/top_routed_boxes.png), [top_routed_detail.png](layout/hierarchical_5macro/review/top_routed_detail.png), [tt1x1_top_v24_render.png](layout/hierarchical_5macro/tt1x1_top_v24_render.png)
  - Chi tiết 5 macro con (`apb_regs`, `baud_gen`, `spi2apb`, `uart_rx`, `uart_tx`): thư mục [layout/hierarchical_5macro/macros/](layout/hierarchical_5macro/macros/) và [layout_macro_status.json](layout/hierarchical_5macro/layout_macro_status.json).

---

## 4. Hướng dẫn chạy kiểm chứng & xem layout

### 4.1. Chạy Unit Testbench tự xây dựng (Icarus Verilog hoặc Questa)
Ví dụ chạy bằng `iverilog` trong WSL hoặc Windows tại thư mục gốc repo:
```bash
iverilog -g2012 -Irtl -o sim_apb_uart.vvp rtl/*.v dv/unit_tb/apb_uart_tb.v
vvp sim_apb_uart.vvp
```
*(Tương tự cho `baud_gen_tb.v`, `apb_regs_tb.v`, `uart_tx_rx_tb.v`, `spi2apb_tb.v`, `tt_um_hust_apb_uart_tb.v`).*

### 4.2. Chạy GLS có SDF thực (`Questa 2025.2`)
```powershell
python .\dv\gls_sdf\run_b4_gls.py
```

### 4.3. Chạy Lint & Formal trong WSL (`nix develop /home/skun/librelane`)
```bash
wsl -d Ubuntu
nix develop /home/skun/librelane
cd /mnt/e/Lab_EDABK/TKS_slide/APB_UART_FINAL/tt_um_hust_apb_uart_github

# Verilator lint
verilator --lint-only -Wall -Irtl --top-module tt_um_hust_apb_uart rtl/*.v

# Formal bounded equivalence (15 chu kỳ)
cd formal && yosys -s yosys_bmc.ys
```

### 4.4. Xem Layout trên WSL (OpenROAD GUI / KLayout / Magic)
```bash
wsl -d Ubuntu
nix develop /home/skun/librelane

# 1. OpenROAD GUI (mở .odb, trong console chạy read_db)
openroad -gui -no_init
# read_db /mnt/e/Lab_EDABK/TKS_slide/APB_UART_FINAL/tt_um_hust_apb_uart_github/layout/final/odb/tt_um_hust_apb_uart.odb

# 2. KLayout (mở .gds)
klayout /mnt/e/Lab_EDABK/TKS_slide/APB_UART_FINAL/tt_um_hust_apb_uart_github/layout/final/gds/tt_um_hust_apb_uart.gds

# 3. Magic (mở .mag)
magic -T /home/skun/eda/pdks/ciel/sky130/versions/8afc8346a57fe1ab7934ba5a6056ea8b43078e71/sky130A/libs.tech/magic/sky130A.tech \
  /mnt/e/Lab_EDABK/TKS_slide/APB_UART_FINAL/tt_um_hust_apb_uart_github/layout/final/mag/tt_um_hust_apb_uart.mag
```
