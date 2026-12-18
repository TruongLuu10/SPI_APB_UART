# `tt_um_hust_apb_uart` — APB4 UART with SPI Bridge (Tiny Tapeout SKY130 1×1)

Thiết kế ngoại vi **APB4 UART** tích hợp cầu giao tiếp **SPI Mode-0 (`spi2apb`)** đóng gói theo chuẩn **Tiny Tapeout `1×1` (`tt_um_hust_apb_uart`)** trên công nghệ **SkyWater SKY130A** (`sky130_fd_sc_hd`), tần số hoạt động **25 MHz** (`40 ns`).

## Thông tin nhóm

- **Khóa:** EDABK Digital Design 2026
- **Nhóm:** TMN-EDABK
- **Thành viên:**
  - Lưu Duy Trường (K68)
  - Đặng Tuấn Minh (K69)
  - Nguyễn Tuấn Nam (K69)
- **Mentor:** Nguyễn Đức Tự (K67)
- **Giảng viên hướng dẫn:** Assoc. Prof. Nguyễn Đức Minh

---

## GitHub Actions

Xem [các lần chạy](https://github.com/TruongLuu10/SPI_APB_UART/actions) và tải kết quả ở mục **Artifacts** của từng lần chạy.

| Workflow | Khi chạy | Nội dung |
|---|---|---|
| Tiny Tapeout RTL | Push, pull request hoặc thủ công | Verilator, tổng hợp Yosys, kiểm tra cấu trúc CDC/reset và 10 testbench Icarus, gồm kiểm thử reset và baud tối đa. Lưu log và VCD trong 7 ngày. |
| SKY130 GDS | Push thay đổi RTL, cấu hình layout, SDC, workflow GDS, script kiểm tra chỉ số hoặc chạy thủ công | LibreLane tạo macro mới trong `layout/runs/ci`. Lưu GDS, LEF, metrics, báo cáo STA và log trong 14 ngày. |
| Design documentation | Thay đổi README, docs, workflow tài liệu hoặc chạy thủ công | Dựng HTML bằng Pandoc và lưu gói tài liệu trong 14 ngày. |

Xem [kiểm thử bảo vệ cấu hình RX, byte strobe TXDATA và kết quả flat mới](docs/RX_CONFIG_GUARD.md).

Bản sửa RX/reset dùng thanh ghi Verilog thông thường, không thêm thuộc tính `async_reg`. Xem [báo cáo kiểm thử và PPA flat sau sửa CDC/reset](docs/CDC_RESET_VERIFICATION_REPORT.md) và [bằng chứng kết quả](docs/results/cdc_reset_flat). Phần triển khai 5 hard macro đã dừng; kết quả trong báo cáo này thuộc bản flat.

Chạy lại từ thư mục gốc trên Linux với Bash, Icarus Verilog, Verilator và Yosys.

```bash
bash ci/check.sh lint
for file in dv/unit_tb/*_tb.v; do
  bash ci/check.sh "$(basename "$file" .v)" || exit 1
done
bash ci/check.sh cdc_reset_tb
bash ci/check.sh uart_max_baud_tb
bash ci/check.sh rx_config_guard_tb
```

Kết quả nằm trong `build/ci/`. Mỗi bài mô phỏng phải kết thúc trong 600 giây, trả mã thành công và in đúng tổng kết PASS. Để thử đường báo lỗi, chạy `bash ci/check.sh spi2apb_tb +INJECT_FAILURE` và kiểm tra mã thoát khác 0. Lint chạy Verilator `-Wall` với cả `PINCONNECTEMPTY` và `UNUSEDSIGNAL`.

Workflow GDS kiểm tra file GDS, DRC của router, Magic và KLayout, LVS, setup và hold slack. CI cũng kiểm tra max capacitance và max slew ở cả 9 góc STA sau định tuyến. Nếu thiếu số liệu hoặc có vi phạm, job sẽ thất bại. Mở `checks.rpt` của góc tương ứng trong artifact `sky130-macro` để xem chân vi phạm. Trước khi nộp cần xem thêm `warning.log` và chạy precheck của Tiny Tapeout. Workflow không tự nộp thiết kế.

## 1. Công nghệ & Môi trường phát triển (Tech Stack & EDA Flow)

| Thành phần | Công cụ / Phiên bản / Cấu hình |
|---|---|
| **PDK & Thư viện cell** | SkyWater `sky130A` — Standard cells `sky130_fd_sc_hd` |
| **Khung tích hợp** | Tiny Tapeout `1×1` macro (`tt_um_hust_apb_uart`), clock `25 MHz` |
| **Hệ điều hành & Shell** | Windows 11 + **WSL2 (Ubuntu)** + **Nix Flake** (thư mục cài LibreLane do `LIBRELANE_DIR` chỉ định) |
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
  - **Giá trị tổng hợp từ `metrics.json`:** **`507.80 µW` (`0.5078 mW`)**, Leakage `16.47 nW`. Không mặc định đây là cùng corner/activity với báo cáo `report_power` ở trên.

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

### 3.4. Kết quả phân tích bổ sung — 18/12/2026

Các kết quả dưới đây được chạy trên bộ layout **Flat B4** và **hierarchical top v24** đã lưu, cùng bản RTL core dùng trong phiên kiểm thử bổ sung. Đây là kết quả mô phỏng/phân tích ASIC, **chưa đo trên FPGA hoặc silicon**. Commit `db0e165` đã chỉnh sửa RTL/testbench sau bản dùng để tạo các bằng chứng này; chưa xác nhận tương đương hoặc chạy lại toàn bộ regression/PnR cho RTL mới, vì vậy không diễn giải bảng này thành kết quả sign-off của mọi thay đổi trên `main`.

| Chỉ tiêu | Flat B4 | Nhánh 5 macro — top v24 |
|---|---:|---:|
| Fmax theo STA, gồm đường I/O, làm tròn xuống | **91,12 MHz** | **94,22 MHz** |
| Power TT, RC nominal | 0,50276 mW | 0,48867 mW |
| Power SS, RC nominal | 0,40166 mW | 0,38860 mW |
| Power FF, RC nominal | 0,58520 mW | 0,57274 mW |
| Die area | 17.954,7 µm² | 17.954,7 µm² |
| Core area | 16.493,3 µm² | 16.493,3 µm² |
| Thành phần diện tích | 13.700,6 µm² standard cell | 15.832,7 µm² footprint macro + 380,365 µm² cell top |

- **Fmax:** chạy 9 tổ hợp PVT/RC cho mỗi phương án; Liberty đúng PVT, netlist sau route và SPEF đúng RC. Với macro, đọc cả netlist/SPEF bên trong 5 khối. Giới hạn toàn top do đường **CS → MISO**, với input/output delay max 4 ns, setup/hold uncertainty 0,5/0,1 ns; corner giới hạn SS/max RC. Đây là giới hạn theo SDC layout, không phải tần số Tiny Tapeout hoặc FPGA đã đo.
- **Power:** OpenSTA 2.7.0, cùng clock **25 MHz**, global activity **0,1**, duty **0,5**, không nạp VCD/SAIF. TT: 25 °C/1,80 V; SS: 100 °C/1,60 V; FF: −40 °C/1,95 V. Giữ riêng các số này với power lịch sử ở mục 3.2 vì giả định activity/phương pháp khác nhau.
- **Max Baudrate:** bản RTL core được kiểm thử đạt **1.562.500 baud**, 8N1 tại clock 25 MHz, `BAUD=0x0001`; chu kỳ bit **640 ns**. Questa kiểm tra **1.025 khung TX**, **1.024 khung RX**, 256 giá trị byte ở 4 pha RX; **15.371 checks PASS, 0 lỗi**. Đây là một phép kiểm RTL core chung, chưa phải hai phép kiểm post-layout độc lập, chưa kiểm mọi định dạng tại mức baud này và không đại diện thông lượng SPI → UART liên tục.
- **Macro sign-off bổ sung:** GLS có SDF **16/16 checks × 3 corner PASS**, không timing violation trong phạm vi test; Tiny Tapeout precheck **17/17 PASS**. Negative control xác nhận checker phát hiện lỗi cố ý. Checker commit: `7d2d2ef5261eb1df16d0bc342834d48a8a276881`. Các kết quả này thuộc top v24 đã lưu.

**Trạng thái đóng gói:** commit README này chỉ bổ sung mô tả. Báo cáo gốc mới, testbench Max Baudrate và runner vẫn ở workspace `LAB_APB_UART`, chưa được đưa vào repo. Không thêm liên kết tương đối đến các file chưa tồn tại trong repo.

### 3.5. Các bằng chứng cần bổ sung vào repo

| Nội dung | Vị trí đề xuất trong repo |
|---|---|
| Fmax/power: summary JSON, báo cáo 18 case, log, manifest SHA-256 | `sta/ppa_corners_20261218/` |
| Runner STA/power sau khi sửa đường dẫn cho cấu trúc repo | `sta/run_ppa_corners.py` |
| Testbench Max Baudrate và runner tương ứng | `dv/unit_tb/uart_max_baud_tb.sv`, `dv/run_max_baud.py` |
| Kết quả Max Baudrate: `result.json`, `compile.log`, `simulation.log`, `run.do` | `dv/max_baud_results/` |
| GLS macro, precheck và negative-control logs/manifests | `dv/macro_signoff/` |
| Views top v24 và 5 macro để tái lập STA/GLS | `layout/hierarchical_5macro/top/final/`, `layout/hierarchical_5macro/macros/<block>/final/` |
| Báo cáo phương pháp và kết quả bổ sung | `docs/KET_QUA_BO_SUNG_FMAX_POWER_BAUD.md`, `docs/reports/` |
| Slide Final và PDF tương ứng, nếu công bố bài trình bày | `presentation/` |

Chỉ giữ các run hoàn tất và đúng phiên bản đầu vào. Không đưa thư viện mô phỏng đã biên dịch (`work/`), WLF, UCDB, cache, ảnh preview slide, toàn bộ PDK hoặc bộ test public/hidden vào repo. Footprint macro không tương đương standard-cell area. Formal unbounded vẫn chưa hoàn tất; B1 chưa có kết quả kiểm tra SDC wrapper được xác minh.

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

### 4.3. Chạy Lint & Formal trong WSL

Mở PowerShell tại **thư mục gốc repo đã clone**, rồi vào WSL:

```powershell
wsl -d Ubuntu
```

Trong WSL, xác định lại thư mục gốc repo và vào môi trường công cụ. Ví dụ dưới đây giả sử LibreLane được cài ở `$HOME/librelane`; đổi `LIBRELANE_DIR` theo máy của bạn. Thư mục LibreLane là nơi cài công cụ, không phải thư mục dự án.

```bash
cd "$(git rev-parse --show-toplevel)"
export LIBRELANE_DIR="$HOME/librelane"
nix develop "$LIBRELANE_DIR"
```

Sau khi vào Nix shell, chạy tại gốc repo:

```bash

# Verilator lint
verilator --lint-only -Wall -Irtl --top-module tt_um_hust_apb_uart rtl/*.v

# Formal bounded equivalence (15 chu kỳ); subshell giữ nguyên thư mục hiện tại.
(cd formal && yosys -s yosys_bmc.ys)
```

### 4.4. Xem Layout trên WSL (OpenROAD GUI / KLayout / Magic)

Dùng môi trường WSL/Nix đã thiết lập ở đầu mục 4.3. **Các đường dẫn `layout/...` dưới đây là đường dẫn tương đối từ gốc repo**, nên không phụ thuộc ổ đĩa hoặc tên thư mục chứa bản clone. Chạy riêng từng công cụ; lệnh GUI có thể giữ terminal cho đến khi đóng cửa sổ.

**OpenROAD:** mở GUI từ gốc repo:

```bash
cd "$(git rev-parse --show-toplevel)"
openroad -gui -no_init
```

Trong console **Tcl của OpenROAD**, nạp database:

```tcl
read_db {layout/final/odb/tt_um_hust_apb_uart.odb}
```

**KLayout:** mở GDS từ Bash/WSL tại gốc repo:

```bash
klayout layout/final/gds/tt_um_hust_apb_uart.gds
```

**Magic:** cần thêm đường dẫn tới PDK được cài trên máy. Đặt `PDK_ROOT` tới thư mục **chứa `sky130A/`**; nếu dùng Ciel, đây thường là thư mục phiên bản PDK đã chọn. Biến này có thể trỏ tới bất kỳ vị trí cài đặt phù hợp nào, không cần giống máy phát triển ban đầu.

```bash
# Chỉ cần đặt nếu môi trường chưa khai báo đúng PDK_ROOT.
# Thay giá trị ví dụ này bằng thư mục PDK thực tế của bạn.
export PDK_ROOT="/duong/dan/thu_muc_chua_sky130A"
```

Sau khi `PDK_ROOT` đã đúng, chạy:

```bash
magic -T "${PDK_ROOT:?Hay dat PDK_ROOT toi thu muc chua sky130A}/sky130A/libs.tech/magic/sky130A.tech" \
  layout/final/mag/tt_um_hust_apb_uart.mag
```
