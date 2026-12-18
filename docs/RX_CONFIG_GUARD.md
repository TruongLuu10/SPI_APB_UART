# Bảo vệ cấu hình UART khi xác nhận Start

Kết quả áp dụng cho [RTL 5e398cc](https://github.com/TruongLuu10/SPI_APB_UART/commit/5e398cc50f53fdeb94f979fde8b3fb5844d65397) của bản flat SKY130. [GitHub Actions RTL](https://github.com/TruongLuu10/SPI_APB_UART/actions/runs/50340732241) đã đạt 11/11 job.

## Cấu hình RX và phản hồi APB

Khi RX chấp nhận cạnh xuống đã đồng bộ, `frame_capture` chặn ghi cấu hình ngay tại cạnh chốt khung. Trong lúc chờ lấy mẫu giữa Start, `rx_start_pending` giữ khóa. Nếu RX vẫn thấp ở tick 8, `STAT.rx_busy` lên 1 và tiếp tục bảo vệ cấu hình. Nếu Start giả, RX trở về Idle và mở khóa. Khoảng bảo vệ bắt đầu tại cạnh đã đồng bộ, sau độ trễ của hai FF đầu vào.

Đây là phần mở rộng E4 của nhóm. Phần mềm có thể đọc thấy `rx_busy=0` nhưng vẫn nhận `PSLVERR=1` khi ghi byte cấu hình có hiệu lực trong khoảng xác nhận Start. Phần mềm cần thử lại sau khi RX rảnh. Ghi CTRL để reset mềm vẫn được ưu tiên.

Với 8N1, bộ chia ban đầu 8, dữ liệu gửi 0x55, các lệnh đổi BAUD trong nửa đầu Start cho kết quả sau.

| Bộ chia yêu cầu | RXDATA trước sửa | RXDATA sau sửa | PSLVERR sau sửa |
|---|---|---|---|
| 16 | 0xF0 | 0x55 | 1 |
| 12 | 0xE6 | 0x55 | 1 |
| 4 | 0x66 | 0x55 | 1 |

## TXDATA và E3

TXDATA chỉ có dữ liệu ở byte 0. Khi TX bận, chỉ ghi có `PSTRB[0]=1` mới gây E3. Lệnh chỉ chọn byte cao giữ nguyên TXDATA và trả `PSLVERR=0`. Mô hình HTML cũ trả E3 cho mọi strobe khác 0. Thử áp dụng cách đó vào RTL làm H2.03 thất bại với 0010 và 1110. Bản cuối giữ quy tắc theo byte của RTL và cập nhật mô hình HTML trong kho của nhóm. Bộ test bên ngoài giữ nguyên.

## Kiểm tra hồi quy

Chạy `bash ci/check.sh rx_config_guard_tb` từ thư mục gốc. [Testbench](../dv/unit_tb/rx_config_guard_tb.sv) kiểm tra tại cạnh chốt Start và bảy thời điểm tiếp theo, theo dõi trạng thái trước và sau xác nhận, đọc lại CFG, BAUD, RXDATA, thử Start giả, quét 16 strobe TXDATA và kiểm tra CTRL.start_tx. Tổng cộng 286 phép kiểm tra đạt yêu cầu.

Verilator chạy `--lint-only -Wall` với cả PINCONNECTEMPTY và UNUSEDSIGNAL. RTL bỏ các cổng debug SPI bỏ trống, giữ 7 bit lịch sử lệnh và ghép bit MOSI cuối để giải mã. Các bit APB cao không có trường ghi và đầu ra soft_rst dự phòng được đánh dấu bằng tên `unused_*`. Báo cáo [cấu trúc sau xử lý Yosys](results/rx_config_guard/structure.json) xác nhận tầng RX đầu chỉ cấp tầng thứ hai và nguồn reset ngoại vi là FF. Reset ngoài vẫn phải thỏa timing khi nhả reset.


## PPA sau định tuyến

[GitHub Actions SKY130](https://github.com/TruongLuu10/SPI_APB_UART/actions/runs/50340732292) dùng cấu hình flat. Diện tích hard macro bằng 0. [Báo cáo tổng hợp](results/rx_config_guard/synthesis.rpt) và [PPA](results/rx_config_guard/ppa.json) dùng cùng phiên bản RTL.

| Chỉ tiêu | Kết quả |
|---|---:|
| Tốc độ UART đã mô phỏng ở 25 MHz, 8N1, bộ chia 1 | 1.562.500 bit/s |
| Fmax theo STA, SS 100 °C, 1,60 V, max RC | 91,45 MHz |
| Setup / hold slack nhỏ nhất tại 25 MHz | +29,065483 / +0,209867 ns |
| Công suất SS / TT / FF tại 25 MHz | 0,405462 / 0,507690 / 0,590917 mW |
| Diện tích sau tổng hợp, 932 cell | 12.534,52 µm² |
| Diện tích sau định tuyến, 1.232 standard cell | 13.716,9 µm² |
| Diện tích die / core | 17.954,7 / 16.493,3 µm² |
| Số lỗi DRC / LVS / antenna | 0 / 0 / 0 |

OpenSTA quét chu kỳ clock trên [9 tổ hợp PVT và RC](results/rx_config_guard/corners.json) theo SDC layout. Công suất dùng nominal RC, hoạt động chuyển mạch 0,1 và duty 0,5, chưa dùng VCD/SAIF. Các giá trị này là dự báo cho ASIC. [Test tốc độ UART](results/rx_config_guard/uart_max_baud_tb.log) đo chu kỳ bit 640 ns trong mô phỏng, với 1.025 khung TX và 1.024 khung RX. Phạm vi thử chưa gồm đo trên FPGA hay tốc độ truyền liên tục từ SPI đến UART.

## Questa và GLS

[Bộ test được cung cấp](results/rx_config_guard/public_hidden.json) đạt 20/20 public và 108/108 hidden với seed 1, tổng cộng 13.135.192 phép kiểm tra. Questa Starter dùng `-nocvg` và giữ các checker cùng assertion. Không có số liệu functional coverage. Mã băm của 14 file RTL tại lúc biên dịch khớp với mã nguồn CI sau khi chuẩn hóa xuống dòng.

[GLS + SDF](results/rx_config_guard/gls.json) dùng netlist của lần chạy GDS trên. Cả TT/nom, SS/max và FF/min đều đạt 16/16 kiểm tra chức năng, mỗi góc có 2.178 kiểm tra timing được gán và 0 vi phạm được báo. Questa ghi nhận lần lượt 94, 95 và 94 cảnh báo thuộc các nhóm vopt-2685/2718 (cổng để trống trong netlist) và vsim-SDF-16107/3438 (cách gán trễ liên kết). Các cảnh báo này tách biệt với lint RTL. Cấu hình mô hình SKY130 và lệnh chạy được mô tả trong [hướng dẫn Questa](CDC_RESET_VERIFICATION_REPORT.md#reproduction).
