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
│   ├── constraints/                  # SDC layout và tt_wrapper.sdc
│   ├── pre_pnr/                       # STA & Power trước PnR (3 corners)
│   └── post_pnr/                      # STA & Power sau route (9 corners)
└── layout/                            # Cấu hình LibreLane, metrics, sign-off & layout final
    ├── config.json
    ├── metrics.json / metrics.csv
    ├── manifest.sha256                # Mã băm 37 file của bản flat
    └── final/                         # GDS, DEF, LEF, Netlist (.nl.v/.pnl.v), SDF, SPEF, ODB, PNG
```

*(Ghi chú: Thư mục này chỉ chứa RTL, DV plans và testbench/kết quả tự xây dựng; không chứa bộ test public/hidden của hệ thống chấm).*

---

## 3. Kết quả bản flat SKY130

[LibreLane trên main, lần chạy 50505960968](https://github.com/TruongLuu10/SPI_APB_UART/actions/runs/50505960968) tạo [layout/final](layout/final) từ commit `6f84f69`. Tải [GDSII](layout/final/gds/tt_um_hust_apb_uart.gds), [netlist](layout/final/nl/tt_um_hust_apb_uart.nl.v), [SDC sau định tuyến](layout/final/sdc/tt_um_hust_apb_uart.sdc) và [ảnh layout](layout/final/render/tt_um_hust_apb_uart.png). Tại gốc repo, chạy `sha256sum -c layout/manifest.sha256` để kiểm tra 37 file.

| Chỉ tiêu | Kết quả |
|---|---|
| [Kiểm thử RTL](docs/RX_CONFIG_GUARD.md) | 20/20 public, 108/108 hidden, seed 1. UART 8N1 đạt 1.562.500 bit/s ở 25 MHz trong mô phỏng. |
| [STA trước PnR](sta/pre_pnr/summary.rpt) | Setup +30,9294 ns, hold −0,0962 ns |
| [STA sau PnR](sta/post_pnr/summary.rpt) | Setup +29,0655 ns, hold +0,2099 ns. Không còn vi phạm slew/cap theo SDC layout. |
| [Fmax và công suất](sta/post_pnr/ppa_summary.json) | 91,45 MHz theo STA. SS / TT / FF ở 25 MHz, nominal RC lần lượt 0,405462 / 0,507690 / 0,590917 mW. |
| [Diện tích](layout/final/metrics.json) | Die 17.954,7 µm², core 16.493,3 µm², 1.232 standard cell chiếm 13.716,9 µm² |
| DRC / LVS / antenna | 0 lỗi. Chưa chạy lại Tiny Tapeout precheck cho GDS này. |
| GLS + SDF | [TT](dv/gls_sdf/sim_gls_tt.log), [SS](dv/gls_sdf/sim_gls_ss.log), [FF](dv/gls_sdf/sim_gls_ff.log) đều đạt 16/16, mỗi góc có 2.178 kiểm tra timing, 0 vi phạm. Còn cảnh báo cổng trống và gán trễ. |

[9 điểm PVT/RC](sta/post_pnr/ppa_results.json) dùng [SDC layout](sta/constraints/tt_um_hust_apb_uart.sdc). Công suất ước tính với activity 0,1, duty 0,5, chưa dùng VCD/SAIF.

### Kiểm tra bổ sung

- [SDC wrapper](sta/constraints/tt_wrapper.sdc) lấy từ bộ kiểm thử. [Đối chiếu sau route](sta/wrapper_summary.csv) dùng clock lan truyền và SPEF ở 25 MHz. Setup thấp nhất +18,847918 ns, hold thấp nhất +0,023674 ns. Còn vi phạm slew, điện dung và fanout. Đây là phép kiểm tra riêng, chưa có kết quả từ hệ thống chấm của giảng viên.
- **LEC sau reset đạt 24/24 bit đầu ra.** [EQY](formal/eqy.log) chứng minh tương đương tuần tự giữa RTL và netlist sau routing cho `uo_out`, `uio_out` và `uio_oe` sau một chu kỳ `rst_n=0`. [Yosys BMC](formal/yosys_bmc.log) kiểm tra độc lập 15 chu kỳ. Cả hai dùng mô hình reset theo cạnh clock (`async2sync`).
- Phép so sánh cũ tại `pwdata.8` còn buộc các bit trạng thái FSM trùng nhau dù tổng hợp đã đổi mã trạng thái. Cấu hình mới chỉ ghép các cổng ngoài theo tên. ABC dùng `scorr` để xác lập quan hệ nội bộ rồi chạy PDR. Khi thử đảo vị trí `uo_out[0]` và `uo_out[1]` trên bản sao netlist, EQY báo lỗi đúng hai bit này và BMC tìm được phản ví dụ.
- [Lịch sử B4](docs/history/b4) lưu kết quả formal, ảnh placement và precheck trước khi sửa RTL.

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

# Formal bounded equivalence (15 chu kỳ)
# PDK_ROOT trỏ tới thư mục chứa sky130A. Kết quả nằm ở build/ci/.
python3 formal/check.py --mode bmc
python3 sta/check_wrapper.py
# EQY dùng SBY và ABC. Log ở build/ci/formal/eqy.log.
python3 formal/check.py --mode eqy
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
