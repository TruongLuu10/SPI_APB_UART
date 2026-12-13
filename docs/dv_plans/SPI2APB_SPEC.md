# SPI-to-APB và wrapper Tiny Tapeout

Nguồn yêu cầu: [HD-APB-UART-tuong-tac.html](../HD-APB-UART-tuong-tac.html), phần giao tiếp SPI và pin map Tiny Tapeout. RTL dùng Verilog-2001, clock hệ thống 25 MHz. Testbench xác định kết quả mong đợi từ specs và chỉ quan sát cổng công khai.

## Cấu trúc tích hợp

```text
tt_um_hust_apb_uart
  ├─ u_spi2apb: spi2apb
  └─ u_apb_uart_core: apb_uart_core
       ├─ u_apb_regs: apb_regs
       ├─ u_baud_gen: baud_gen
       ├─ u_uart_tx: uart_tx
       └─ u_uart_rx: uart_rx

apb_uart (giao diện APB gốc)
  └─ u_core: apb_uart_core (ba status riêng không sử dụng)
```

`apb_uart.v` giữ nguyên danh sách cổng theo specs. Phần kết nối các submodule được chuyển sang `apb_uart_core.v`, xuất thêm `tx_done`, `rx_done`, `parity_err` để wrapper nối bằng port thật. `parity_err` là cờ lưu trong `apb_regs` đi kèm RXDATA, có hiệu lực cho đến khi đọc RXDATA hoặc reset. Không lấy trực tiếp lỗi tạm thời của bộ thu.

File [core_refactor_proof.json](../review/spi_wrapper_implementation/core_refactor_proof.json) ghi nhận kiểm tra token: logic cũ giữ nguyên sau khi chuyển vị trí, ngoại trừ đưa ba status ra port. Khi biên dịch `apb_uart`, **phải thêm `apb_uart_core.v`** vào danh sách source.

## Giao tiếp `spi2apb`

| Cổng | Hướng | Độ rộng | Ý nghĩa |
|---|---|---:|---|
| `pclk` | input | 1 | Clock hệ thống, danh định 25 MHz |
| `presetn` | input | 1 | Reset bất đồng bộ mức thấp |
| `spi_cs_n` | input | 1 | Chọn frame mức thấp |
| `spi_sclk` | input | 1 | SPI clock mode 0; tối đa `pclk/10` |
| `spi_mosi` | input | 1 | Dữ liệu từ SPI master, MSB trước |
| `spi_miso` | output | 1 | Phản hồi tới SPI master; CS cao thì bằng 0 ngay |
| `psel`, `penable`, `pwrite` | output | mỗi cổng 1 | APB master select/access/direction |
| `paddr` | output | 12 | Địa chỉ byte: `{6'b0, command[3:0], 2'b00}` |
| `pstrb` | output | 4 | Ghi `4'hF`, đọc `4'h0` |
| `pwdata` | output | 32 | Word ghi, B2 là byte cao nhất |
| `pready`, `pslverr` | input | mỗi cổng 1 | APB ready/error |
| `prdata` | input | 32 | Word phản hồi từ APB slave |

### Frame SPI

Mỗi frame có 56 bit, CS giữ thấp, mode 0 (`CPOL=0`, `CPHA=0`), MSB trước. Bridge lấy mẫu MOSI tại cạnh lên SCLK đã đồng bộ; cập nhật MISO tại cạnh xuống đã đồng bộ. `spi_sclk` không xuất hiện trong sensitivity list của FF.

| Byte | Chỉ số bit nhận, từ 0 | MOSI | MISO |
|---|---|---|---|
| B0 | 0–7 | `[7]=write`, `[6:4]=000`, `[3:0]=index` | 0 |
| B1 | 8–15 | 0, turnaround | 0 |
| B2–B5 | 16–47 | Word ghi 32 bit; đọc gửi 0 | Word đọc 32 bit; ghi trả 0 |
| B6 | 48–55 | 0 | `[7:2]=0`, `[1]=cmd_err`, `[0]=pslverr` |

Ví dụ ghi CFG=8N1: MOSI `82 00 00 00 00 03 00`, MISO `00 00 00 00 00 00 00`. Ví dụ đọc BAUD sau reset: MOSI `05 00 00 00 00 00 00`, MISO `00 00 00 00 90 0D 00`. Ghi RXDATA (RO) trả B6=`01`; command `92` có reserved khác 0 trả B6=`02` và không tạo APB.

- Đọc phát request sau cạnh lên thứ 8. Phản hồi APB được giữ qua B1, sẵn sàng trước B2.
- Ghi phát request sau cạnh lên thứ 48, khi đã nhận đủ word, bao gồm bit cuối. Kết quả lỗi cập nhật trước bit cuối của B6.
- Reserved khác 0: `cmd_err=1`, không đọc/ghi APB. Index 7–15 vẫn được chuyển thành địa chỉ; core trả E1, B6=`01`, không phải `cmd_err`.
- CS cao trước đủ 56 bit hủy phần frame còn lại. Ghi chưa đủ 48 bit không có hiệu lực. APB đã được yêu cầu vẫn hoàn tất; đọc RXDATA sau bit 8 có thể đã xóa cờ dù master chưa nhận byte dữ liệu.
- Chọn triển khai ở phần specs chưa quy định: clock dư sau 56 bit bị bỏ qua đến lần CS mới; các bit MOSI ngoài command/write payload không được kiểm tra giá trị 0. SPI không mang byte strobe nên mỗi write là full-word APB; register mask do core xử lý.

### CDC, thời gian và giới hạn

CS/SCLK/MOSI qua hai FF riêng trong miền `pclk`. Có thêm FF lưu mẫu CS/SCLK trước đó để phát hiện cạnh; FF lịch sử này không phải tầng thứ ba của synchronizer. `spi_miso` dùng gate với CS ngoài để bảo đảm bằng 0 ngay khi bỏ chọn.

Với `pclk=25 MHz`, SCLK tối đa 2.5 MHz; BFM dùng nửa chu kỳ tối thiểu 200 ns và thử nhiều pha không đồng bộ. Do CS cũng qua synchronizer, master phải giữ CS cao đủ để miền pclk nhận được lần bỏ chọn; driver kiểm thử dùng ít nhất 200 ns giữa các frame và 200 ns từ CS xuống đến đầu truyền. Specs chưa ghi con số CS setup/high tối thiểu riêng; không giả định bridge nhận được xung CS ngắn hơn khả năng lấy mẫu của synchronizer.

APB FSM giữ ổn định payload trong SETUP và ACCESS khi `pready=0`. Hệ thống này dùng core zero-wait (`pready=1`); SPI không có cơ chế kéo dài turnaround hoặc báo timeout. Không hỗ trợ slave stall tùy ý vượt hạn trả dữ liệu/status, không có hàng đợi nhiều request và không có timeout tự sinh.

### FSM và reset

| FSM | State | Chuyển state bình thường |
|---|---|---|
| Parser | `SPI_IDLE` | CS đồng bộ thấp → `SPI_CMD`; có thể nhận bit đầu cùng chu kỳ |
| Parser | `SPI_CMD` | Cạnh lên, bit index 7 → `SPI_TURN`, lưu command, phát read request nếu hợp lệ |
| Parser | `SPI_TURN` | Cạnh lên, index 15 → `SPI_DATA` |
| Parser | `SPI_DATA` | Cạnh lên, index 47 → `SPI_STATUS`, phát write request nếu hợp lệ |
| Parser | `SPI_STATUS` | Cạnh lên, index 55 → `SPI_WAIT_CS` |
| Parser | `SPI_WAIT_CS` | CS đồng bộ cao → `SPI_IDLE`; bỏ qua clock dư |
| APB | `APB_IDLE` | Read/write request → `APB_SETUP`, lưu payload |
| APB | `APB_SETUP` | Pclk kế tiếp → `APB_ACCESS` |
| APB | `APB_ACCESS` | Giữ khi `!pready`; `pready` → `APB_IDLE`, lưu response |

Parser có ưu tiên `!presetn` rồi CS đồng bộ cao, sau đó mới xử lý SCLK. CS cao reset parser nhưng không hủy APB đã yêu cầu. `presetn=0` reset cả hai FSM và hủy ACCESS đang chờ. UART soft reset chỉ reset core, không reset bridge, nên frame ghi `CTRL.soft_rst` vẫn trả status bình thường.

## Wrapper `tt_um_hust_apb_uart`

| Chân | Kết nối |
|---|---|
| `clk`, `rst_n` | `pclk`, `presetn` của bridge và core |
| `ui_in[0]`, `[1]` | `rx`, `cts_n` |
| `ui_in[2]`, `[3]`, `[4]` | `spi_cs_n`, `spi_sclk`, `spi_mosi` |
| `ui_in[5:7]` | Dự phòng scan/test, chưa dùng |
| `uo_out[0]`, `[1]`, `[2]` | `tx`, `rts_n`, `spi_miso` |
| `uo_out[3]`, `[4]`, `[5]` | `tx_done`, `rx_done`, `parity_err`, đều là mức status |
| `uo_out[6]`, `[7]` | `irq`, hằng 0 cho scan_out |
| `uio_out[7:0]`, `uio_oe[7:0]` | Hằng 0; không sử dụng bidirectional IO |
| `uio_in[7:0]`, `ena` | Không sử dụng; `ena` không gate clock/reset |

Giao diện wrapper theo [template Tiny Tapeout](https://github.com/TinyTapeout/ttihp-verilog-template/blob/main/src/project.v); phân bổ chức năng từng bit theo specs của dự án. Chưa triển khai DFT/scan hoặc cấu hình submit Tiny Tapeout/PDK.

## Biên dịch và kiểm tra

Chạy từ thư mục gốc, với `vlib`, `vlog`, `vsim` của Questa trên PATH:

```powershell
vlib work
vlog -work work -f rtl.f
python review/run_spi_wrapper.py
# Hoặc:
mingw32-make spi_system
```

Chạy riêng: `--suite bridge`, `--suite wrapper`, `--suite core`, `--suite matrix`. Runner tạo thư viện riêng, chạy tuần tự, có timeout, kiểm tra exit code, lỗi simulator và summary PASS bắt buộc. `--suite bridge --negative-control` hoặc `--suite wrapper --negative-control` cố ý gây `$fatal` cuối bài và **phải trả exit code khác 0**.

| Phạm vi | Điều kiện kích thích và kết quả kiểm tra |
|---|---|
| Bridge, địa chỉ/word | 16 index × read/write; word bất đối xứng, 0, F, AA, 55; kiểm tra endian, bit cuối, strobe, một APB transfer/frame hợp lệ |
| Bridge, lỗi command | 7 encoding reserved khác 0 × hai hướng; không phát APB, B6=`02` |
| Bridge, abort | Hai hướng × 56 độ dài từ 0 đến 55 bit; đúng điểm commit read/write; giao dịch đã yêu cầu không bị CS hủy |
| Bridge, thời gian | SCLK tối đa và chậm hơn, lệch pha pclk; read sau B0, write sau B5; stall APB ngắn và payload ổn định |
| Bridge, reset/framing | MISO thấp ngay khi CS cao; clock dư; reset giữa command và ACCESS stalled; frame mới phục hồi |
| Wrapper, thanh ghi | Reset defaults, register mask, CFG/BAUD/IER readback, E1/E2/E5, cmd_err không thay đổi core |
| Wrapper, TX | CTS chặn rồi nhả; E3/E4 khi busy; kiểm tra start/data/stop của 8N1 qua chân TX và mức tx_done |
| Wrapper, RX/IRQ | RX tốt, parity sai 8E1, overrun giữ byte cũ, RXDATA clear, abort read vẫn clear, RTS và ba status/IRQ đúng chân |
| Wrapper, reset/pin | Soft reset qua SPI, hardware reset giữa frame; uio/scan_out bằng 0; input dự phòng và ena không ảnh hưởng SPI |
| Core regression | Testbench APB-UART cũ 36 testcase; matrix cấu hình UART độc lập qua cổng APB sau khi tách core |

Kết quả mô phỏng Questa ngày 10/11/2026:

| Suite | Kết quả |
|---|---|
| Bridge | PASS: 70.822 checks, 101 giao dịch APB hoàn tất |
| Wrapper | PASS: 87 checks, 61 frame SPI hoàn chỉnh qua các helper đọc/ghi; có thêm kích thích abort/reset |
| APB-UART cũ | PASS: 36/36 testcase |
| UART spec matrix | PASS: 159.136 checks; 168 TX, 1.032 RX, 24 trường hợp full-duplex |
| Negative controls | Hai TB cố ý `$fatal` đều được runner phát hiện, exit code 1 |
| Draw.io | Hai trang, 18 khu; không có lỗi source/XML/geometry trong các phép kiểm hiện tại |

Summary có thể đọc bằng máy ở [results_all.json](../review/spi_wrapper_implementation/results_all.json); log và manifest ở [review/spi_wrapper_implementation](../review/spi_wrapper_implementation/). Đây là compile và mô phỏng RTL; chưa có kết quả synthesis, STA, kiểm tra CDC/RDC chuyên dụng hay coverage closure của toàn bộ system DV plan. File draw.io hiện tại ở [diagrams/apb_uart_system.drawio](../diagrams/apb_uart_system.drawio).
