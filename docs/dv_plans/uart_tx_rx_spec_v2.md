# ĐẶC TẢ THIẾT KẾ UART TX/RX — PHIÊN BẢN 2.0

> **Trạng thái:** Bản chuẩn hóa kiến trúc để làm cơ sở viết RTL và testbench.  
> **Tài liệu chuẩn:** `HD-APB-UART-tuong-tac.html`, đặc biệt các mục 3, 4, 5, 6, 7 và 11.  
> **Phạm vi:** Hai khối `uart_tx`, `uart_rx` và giao diện của chúng với khối thanh ghi APB-UART.  
> **Lưu ý:** Những nội dung được ghi là *quyết định triển khai* là cách hiện thực đề xuất; không được hiểu nhầm thành yêu cầu nguyên văn của HTML nếu HTML không quy định chi tiết đó.

---

## 0. Lịch sử phiên bản

| Phiên bản | Nội dung |
|---|---|
| 1.0 | Tài liệu kiến trúc ban đầu, phân tách Control Path và Datapath |
| 2.0 | Chuẩn hóa `tx_done`, parity, `rts_n`, RXDATA/overrun, SIPO cho 5–8 bit; làm rõ CTS, stop bit, baud tick và ranh giới module |

### 0.1. Các quyết định sửa quan trọng ở phiên bản 2.0

1. `tx_done` là **cờ trạng thái mức**, không phải pulse một chu kỳ.
2. `rx_valid` là pulse nội bộ từ `uart_rx`; `rx_done` là cờ ở tầng thanh ghi RXDATA.
3. `rts_n = rx_dis | rx_done`.
4. Mã hóa `parity_type`: `0 = Odd`, `1 = Even`.
5. RX phải lưu đúng dữ liệu cho mọi cấu hình 5, 6, 7 và 8 bit; các bit cao của `rx_data` bằng 0.
6. Khi `rx_done = 1`, khung mới bị bỏ, RXDATA cũ được giữ và `overrun` được set.
7. `tx_dis` là một trường cấu hình hợp lệ và phải được đưa tới bộ phát.
8. CTS chỉ có ý nghĩa trước khi phát start bit; thay đổi CTS giữa khung không làm dừng khung đang phát.
9. Tất cả logic tuần tự dùng `pclk`; `baud_tick` chỉ là clock-enable, không phải clock.
10. Majority voting ba mẫu không được xem là yêu cầu bắt buộc về vị trí tick 7/8/9: HTML có gợi ý đa số ba mẫu ở sơ đồ khối, nhưng phần mô tả RX xác định điểm lấy mẫu giữa bit tại tick 8. Bản RTL phải ghi rõ lựa chọn hiện thực và kiểm chứng tương ứng.

---

## 1. Tổng quan kiến trúc

Thiết kế chia thành các khối chức năng:

- `baud_gen`: tạo xung cho phép `tick` từ `BAUD.div_int` và `BAUD.div_frac`.
- `uart_tx`: phát khung UART, chờ CTS trước khi bắt đầu.
- `uart_rx`: đồng bộ đầu vào RX, phát hiện start, lấy mẫu dữ liệu và kiểm tra parity/stop.
- `apb_regs`: giữ TXDATA, RXDATA, CFG, CTRL, STAT, BAUD, IER; quản lý `rx_done`, `overrun`, cờ lỗi và `irq`.
- `apb_if`/address decoder: giải mã truy cập APB và áp dụng các điều kiện lỗi bus theo HTML.
- Synchronizer 2FF: đồng bộ các đầu vào không đồng bộ `rx` và `cts_n` vào miền `pclk`.

### 1.1. Sơ đồ khối logic

```mermaid
flowchart LR
    APB[APB interface] <--> REG[Register bank]
    REG -->|tx_data, start, tx_dis, frame config| TX[uart_tx]
    TX -->|tx_done, tx| REG
    CTS[cts_n pin] --> SYNC1[2FF synchronizer]
    SYNC1 --> TX
    RXPIN[rx pin] --> SYNC2[2FF synchronizer]
    SYNC2 --> RX[uart_rx]
    REG -->|rx_dis, frame config| RX
    RX -->|rx_data, rx_valid, errors, rx_busy| REG
    BAUD[BAUD register] --> BG[baud_gen]
    BG -->|tick enable| TX
    BG -->|tick enable| RX
    REG --> IRQ[irq logic]
```

### 1.2. Quy tắc clock/reset

- Clock hệ thống: `pclk`.
- Reset hệ thống: `presetn`, tích cực mức thấp.
- Các thanh ghi trong `baud_gen`, `uart_tx`, `uart_rx` và `apb_regs` dùng `pclk`.
- `tick`/`baud_tick` là xung enable rộng một chu kỳ `pclk`.
- Không dùng `baud_tick` làm clock của flip-flop.
- `rx` và `cts_n` là tín hiệu bất đồng bộ; phải đi qua 2FF trước khi dùng trong logic đồng bộ.
- `tx` ở mức nghỉ logic 1.

---

## 2. Định thời và bộ đếm

### 2.1. Bộ sinh baud

Thanh ghi `BAUD` có:

- `div_int[11:0]`: phần nguyên của hệ số chia, yêu cầu `div_int >= 1`.
- `div_frac[15:12]`: phần phân số, đơn vị 1/16.

Đặt:

\[
D = div\_int + \frac{div\_frac}{16}
\]

Tần số baud trung bình:

\[
baud = \frac{f_{pclk}}{16D}
\]

Một bit UART kéo dài 16 xung `tick`.

Bộ tích lũy phân số tạo các khoảng tick dài `div_int` hoặc `div_int + 1` chu kỳ `pclk`. `tick` chỉ là xung enable một chu kỳ `pclk`.

**Yêu cầu RTL:**

- Không tạo clock mới từ logic.
- Không dùng `tick` làm clock.
- `div_int = 0` là cấu hình không hợp lệ; APB phải báo E5 khi ghi BAUD khiến `div_int` sau cập nhật bằng 0.
- Reset BAUD: `0x0000_900D`.

### 2.2. Bộ đếm trong TX/RX

| Tên | Độ rộng | Phạm vi | Chức năng |
|---|---:|---:|---|
| `tick_cnt` | 4 bit | 0–15 | Đếm 16 tick cho một bit UART |
| `bit_idx` | 4 bit | 0–11 | Chỉ số vị trí bit trong khung |
| `cnt` | 12 bit | Theo `div_int` | Bộ đếm chu kỳ `pclk` trong `baud_gen` |
| `acc` | 4 bit | 0–15 | Tích lũy phần phân số trong `baud_gen` |

Trong TX/RX:

- `tick_cnt == 8`: điểm giữa bit, dùng để lấy mẫu RX.
- `tick_cnt == 15`: kết thúc khoảng 16 tick của bit hiện tại.
- Chỉ tăng `tick_cnt` khi `tick == 1`.
- `bit_idx` chỉ tăng tại ranh giới bit theo điều khiển FSM.

### 2.3. Độ dài khung

Đặt:

- `N = 5 + CFG.data_bits`, do `CFG.data_bits` mã hóa 5–8 bit.
- `stop_count = CFG.stop_bits ? 2 : 1`.
- `parity_count = CFG.parity_en ? 1 : 0`.

Tổng số bit:

\[
total\_bits = 1 + N + parity\_count + stop\_count
\]

| Cấu hình | Số bit dữ liệu | Parity | Stop | Tổng bit |
|---|---:|---:|---:|---:|
| 5N1 | 5 | 0 | 1 | 7 |
| 8N1 | 8 | 0 | 1 | 10 |
| 7E1 | 7 | 1 | 1 | 10 |
| 8E2 / 8O2 | 8 | 1 | 2 | 12 |

`bit_idx` 4 bit là đủ cho phạm vi 0–11.

---

## 3. Định dạng khung UART

Thứ tự truyền:

1. Start bit: `0`.
2. Dữ liệu: LSB trước, từ D0 đến D(N−1).
3. Parity: có hoặc không tùy `CFG.parity_en`.
4. Stop: một hoặc hai bit, đều bằng `1`.

Khi `N < 8`, chỉ `tx_data[N-1:0]` được phát. Khi nhận, `rx_data[7:N]` phải bằng 0.

### 3.1. Cấu hình parity

`CFG.parity_type`:

| Giá trị | Kiểu |
|---:|---|
| 0 | Odd parity |
| 1 | Even parity |

Với dữ liệu N bit:

\[
P_{even} = D_0 \oplus D_1 \oplus \dots \oplus D_{N-1}
\]

\[
P_{odd} = \neg P_{even}
\]

TX phát `P_even` khi `parity_type = 1`, và `P_odd` khi `parity_type = 0`.

RX kiểm tra parity theo cùng quy tắc. Nếu không khớp, báo `parity_err`.

---

## 4. Khối phát `uart_tx`

### 4.1. Chức năng

`uart_tx` nhận dữ liệu và lệnh bắt đầu từ khối thanh ghi, chờ `cts_n` được cho phép, sau đó phát đầy đủ một khung UART.

### 4.2. Giao diện đề xuất

| Tín hiệu | Hướng | Mô tả |
|---|---|---|
| `pclk` | input | Clock hệ thống |
| `presetn` | input | Reset tích cực thấp |
| `tick` | input | Clock-enable từ `baud_gen` |
| `tx_data[7:0]` | input | Dữ liệu từ TXDATA |
| `start` | input | Xung yêu cầu phát |
| `cts_s` | input | CTS đã đồng bộ 2FF |
| `tx_dis` | input | Bit cấu hình vô hiệu hóa TX |
| `data_bits[1:0]` | input | Mã hóa 5–8 bit |
| `parity_en` | input | Bật/tắt parity |
| `parity_type` | input | 0 Odd, 1 Even |
| `stop_bits` | input | 0: một stop; 1: hai stop |
| `tx` | output | Đường truyền nối tiếp |
| `tx_done` | output | Cờ trạng thái: 1 khi TX rảnh/hoàn tất |

`tx_busy` không phải cổng bắt buộc theo giao diện được mô tả trong HTML. Nếu cần, có thể tạo tín hiệu nội bộ `tx_busy = !tx_done` hoặc tín hiệu debug, nhưng không thay thế ý nghĩa của `tx_done`.

### 4.3. Ý nghĩa `tx_done`

`tx_done` là **level status**, không phải pulse:

- Reset: `tx_done = 1` (TX rảnh).
- Khi chấp nhận lệnh bắt đầu phát: `tx_done` xuống 0.
- Khi phát xong stop bit cuối: `tx_done` lên 1.
- Giữ mức 1 cho đến khi có lệnh phát mới được chấp nhận.

Phần mềm đọc `STAT.tx_done` để biết TX có sẵn sàng hay không.

### 4.4. CTS và `tx_dis`

- Khi chờ bắt đầu, TX giữ `tx = 1`.
- Chỉ bắt đầu start bit khi `cts_s = 0`.
- Nếu `cts_s` lên 1 giữa khung, TX vẫn phải phát hết khung hiện tại.
- Không kiểm tra CTS để tạm dừng giữa các bit hoặc giữa khung.
- Khi `tx_dis = 1`, không nhận lệnh phát mới và đường TX giữ mức nghỉ 1 nếu đang rảnh.
- HTML không yêu cầu ngắt khung đang phát khi `tx_dis` thay đổi; do đó không tự ý cắt khung đang chạy.

### 4.5. FSM TX

Các trạng thái:

- `TX_IDLE`
- `TX_WAIT_CTS`
- `TX_START`
- `TX_DATA`
- `TX_PARITY`
- `TX_STOP`

| Trạng thái | Điều kiện | Trạng thái kế | Hành động |
|---|---|---|---|
| `TX_IDLE` | Không có `start` hoặc `tx_dis=1` | `TX_IDLE` | `tx=1`, `tx_done=1` |
| `TX_IDLE` | `start=1`, TX được phép, `cts_s=1` | `TX_WAIT_CTS` | Giữ `tx=1`; lệnh phát đang chờ CTS |
| `TX_IDLE` | `start=1`, TX được phép, `cts_s=0` | `TX_START` | Chốt dữ liệu/cấu hình; `tx_done=0`; reset bộ đếm |
| `TX_WAIT_CTS` | `cts_s=1` | `TX_WAIT_CTS` | Giữ `tx=1` |
| `TX_WAIT_CTS` | `cts_s=0` | `TX_START` | Chốt dữ liệu/cấu hình; `tx_done=0`; reset bộ đếm |
| `TX_START` | Chưa đủ 16 tick | `TX_START` | `tx=0`; đếm tick |
| `TX_START` | `tick && tick_cnt==15` | `TX_DATA` | Kết thúc start; bắt đầu D0 |
| `TX_DATA` | Chưa hết bit hiện tại | `TX_DATA` | Giữ bit dữ liệu hiện tại |
| `TX_DATA` | Hết bit và còn dữ liệu | `TX_DATA` | Chuyển sang dữ liệu kế tiếp |
| `TX_DATA` | Hết dữ liệu, parity bật | `TX_PARITY` | Chuyển sang parity |
| `TX_DATA` | Hết dữ liệu, parity tắt | `TX_STOP` | Chuyển sang stop đầu |
| `TX_PARITY` | Chưa đủ 16 tick | `TX_PARITY` | Giữ parity bit |
| `TX_PARITY` | `tick && tick_cnt==15` | `TX_STOP` | Kết thúc parity, bắt đầu stop |
| `TX_STOP` | Còn stop bit tiếp theo | `TX_STOP` | Giữ `tx=1`, đếm đủ stop hiện tại |
| `TX_STOP` | Kết thúc stop bit cuối | `TX_IDLE` | `tx_done=1`, `tx=1`, reset chỉ số |

**Lưu ý về thời điểm đầu ra:** Đầu ra `tx` phải giữ ổn định trong toàn bộ thời gian của từng bit. FSM và bộ đếm phải được thiết kế sao cho thay đổi bit chỉ xảy ra tại ranh giới bit, không phải giữa bit.

### 4.6. Datapath TX

Datapath tối thiểu:

- `tx_shift_reg[7:0]`
- `parity_bit`
- `tick_cnt[3:0]`
- `bit_idx[3:0]`
- Các thanh ghi chốt cấu hình cho khung đang phát (nếu kiến trúc top-level không bảo đảm cấu hình giữ ổn định).

Quy tắc:

1. Chốt `tx_data` khi lệnh phát được nhận để thực sự bắt đầu (sau khi CTS được phép).
2. Che dữ liệu theo N bit thấp.
3. Tính parity từ đúng N bit dữ liệu.
4. Phát D0 trước.
5. Không thay đổi dữ liệu của khung đang phát nếu phần mềm ghi TXDATA cho giao dịch sau (theo quy tắc bus, ghi TXDATA khi TX bận bị E3).

PISO là phương án hiện thực phù hợp. Có thể dùng index-based frame buffer nếu giữ đúng thứ tự bit và timing.

---

## 5. Khối thu `uart_rx`

### 5.1. Chức năng

`uart_rx` nhận luồng nối tiếp không đồng bộ, đồng bộ đầu vào, xác nhận start bit, lấy mẫu dữ liệu ở giữa bit, kiểm tra parity và tất cả stop bit, rồi phát pulse `rx_valid` cùng dữ liệu và cờ lỗi.

### 5.2. Giao diện đề xuất

| Tín hiệu | Hướng | Mô tả |
|---|---|---|
| `pclk` | input | Clock hệ thống |
| `presetn` | input | Reset tích cực thấp |
| `tick` | input | Clock-enable từ `baud_gen` |
| `rx` | input | Dữ liệu nối tiếp bất đồng bộ |
| `rx_dis` | input | Bit cấu hình vô hiệu hóa RX |
| `data_bits[1:0]` | input | Mã hóa 5–8 bit |
| `parity_en` | input | Bật/tắt parity |
| `parity_type` | input | 0 Odd, 1 Even |
| `stop_bits` | input | 0: một stop; 1: hai stop |
| `rx_data[7:0]` | output | Dữ liệu nhận được |
| `rx_valid` | output | Pulse báo có khung vừa được xử lý |
| `rx_busy` | output | Đang nhận khung |
| `parity_err` | output | Lỗi parity của khung vừa nhận |
| `frame_err` | output | Có stop bit bằng 0 |
| `rts_n` | output | Báo trạng thái sẵn sàng nhận |

`rx_done` và `overrun` thuộc tầng thanh ghi RXDATA/STAT, không phải trạng thái tương đương với `rx_valid`.

### 5.3. Đồng bộ đầu vào và phát hiện start

- Đưa chân `rx` qua 2 flip-flop đồng bộ vào miền `pclk`.
- Phát hiện sườn xuống trên tín hiệu đã đồng bộ.
- Khi `rx_dis=1`, không bắt đầu nhận khung.
- Sau khi phát hiện sườn xuống, bắt đầu đếm tick cho start bit.
- Tại `tick_cnt=8`, kiểm tra lại `sync_rx`:
  - Nếu bằng 1: xem là glitch/start không hợp lệ, hủy khung và quay về IDLE.
  - Nếu bằng 0: tiếp tục nhận khung.
- Start bit được theo dõi đủ khoảng 16 tick trước khi chuyển sang bit dữ liệu đầu tiên.

HTML yêu cầu xung thấp ngắn hơn 0,4 bit không tạo khung. Thiết kế phải chứng minh yêu cầu này bằng testbench với các pha glitch khác nhau.

### 5.4. Lấy mẫu dữ liệu

- Lấy mẫu mỗi bit tại giữa bit theo đồng hồ nhận, tức `tick_cnt=8`.
- Dữ liệu truyền LSB trước.
- Nhận đúng N bit theo cấu hình.
- Với N < 8, các bit `rx_data[7:N]` phải bằng 0.
- Sau mỗi bit, kết thúc khoảng bit tại `tick_cnt=15` và chuyển sang bit kế tiếp.

**SIPO an toàn cho N=5..8:** Không dùng cách dịch phải rồi lấy `[N-1:0]` nếu cách dịch làm dữ liệu dồn lên các bit cao. Có thể dùng ghi theo chỉ số:

```verilog
if (sample_en)
    rx_shift_reg[bit_idx_data] <= sample_value;
```

Trong đó `bit_idx_data` chạy từ 0 đến N−1. Khi xuất dữ liệu:

```verilog
rx_data = rx_shift_reg & data_mask;
```

`data_mask` có N bit thấp bằng 1 và các bit còn lại bằng 0.

Đây là quyết định triển khai để bảo đảm vị trí bit, không phải yêu cầu phải dùng đúng cấu trúc thanh ghi này.

### 5.5. Majority voting

HTML có gợi ý sơ đồ RX dùng đa số ba mẫu, nhưng mô tả RX cũng xác định lấy mẫu giữa bit tại tick 8. HTML không chỉ rõ đầy đủ vị trí ba mẫu trong mỗi bit.

Do đó:

- Yêu cầu chắc chắn: điểm lấy mẫu danh định ở giữa bit (tick 8).
- Nếu nhóm chọn majority voting, phải xác định chính xác các tick lấy mẫu, thanh ghi lưu mẫu và chu kỳ cập nhật SIPO.
- Không được tính majority tại tick 8 nếu mẫu thứ ba chưa được thu.
- Majority voting không được làm thay đổi thời điểm bit boundary hoặc làm trễ việc xử lý stop cuối trái với yêu cầu về thoát IDLE sớm.
- Testbench phải chứng minh glitch rejection và dung sai baud sau khi chọn phương án.

Vị trí tick 7/8/9 chỉ là một phương án triển khai có thể đánh giá, không phải giá trị được HTML xác nhận bắt buộc.

### 5.6. Kiểm tra parity

- Chỉ kiểm tra parity khi `parity_en=1`.
- Dùng đúng N bit dữ liệu đã nhận.
- `parity_type=1`: Even.
- `parity_type=0`: Odd.
- Nếu sai, phát `parity_err` cho khung hiện tại.
- Cờ lưu trữ ở STAT được quản lý tại tầng thanh ghi theo quy tắc RXDATA.

### 5.7. Kiểm tra stop bit và thoát IDLE sớm

- `stop_bits=0`: kiểm tra một stop bit.
- `stop_bits=1`: kiểm tra cả hai stop bit.
- Mỗi stop bit được lấy mẫu ở tick 8 (giữa bit).
- Bất kỳ stop bit nào bằng 0 đều phải báo `frame_err`.
- Với khung hai stop bit, stop bit thứ nhất vẫn phải được đếm đủ 16 tick.
- Sau khi lấy mẫu stop bit cuối tại tick 8, RX phát `rx_valid` và chuyển về IDLE ngay; không đếm thêm nửa sau của stop bit cuối.
- `rx_busy` hạ khi RX kết thúc xử lý khung và trở về IDLE.

Việc về IDLE sớm là cơ chế để tăng khả năng bắt start bit của khung kế tiếp khi bên phát nhanh hơn đồng hồ nhận.

### 5.8. FSM RX

Các trạng thái:

- `RX_IDLE`
- `RX_START`
- `RX_DATA`
- `RX_PARITY`
- `RX_STOP`

| Trạng thái | Điều kiện | Trạng thái kế | Hành động |
|---|---|---|---|
| `RX_IDLE` | `rx_dis=1` hoặc không có sườn xuống | `RX_IDLE` | `rx_busy=0` |
| `RX_IDLE` | Sườn xuống hợp lệ và `rx_dis=0` | `RX_START` | Reset `tick_cnt`, `bit_idx`; bắt đầu start |
| `RX_START` | Tick 8, `sync_rx=1` | `RX_IDLE` | Hủy glitch/start giả |
| `RX_START` | Tick 8, `sync_rx=0`, chưa hết bit | `RX_START` | Tiếp tục đếm |
| `RX_START` | Hết 16 tick | `RX_DATA` | Bắt đầu D0 |
| `RX_DATA` | Tick 8 | `RX_DATA` | Lấy mẫu và ghi đúng vị trí bit |
| `RX_DATA` | Kết thúc bit, còn dữ liệu | `RX_DATA` | Tăng chỉ số dữ liệu, reset tick |
| `RX_DATA` | Kết thúc bit cuối, parity bật | `RX_PARITY` | Chuyển sang parity |
| `RX_DATA` | Kết thúc bit cuối, parity tắt | `RX_STOP` | Chuyển sang stop đầu |
| `RX_PARITY` | Tick 8 | `RX_PARITY` | Kiểm tra parity, cập nhật kết quả lỗi |
| `RX_PARITY` | Kết thúc parity bit | `RX_STOP` | Bắt đầu stop đầu |
| `RX_STOP` | Tick 8 của stop không phải cuối | `RX_STOP` | Kiểm tra stop; nếu thấp, ghi nhận frame error |
| `RX_STOP` | Hết stop không phải cuối | `RX_STOP` | Sang stop kế tiếp |
| `RX_STOP` | Tick 8 của stop cuối | `RX_IDLE` | Kiểm tra stop cuối; phát `rx_valid`; xuất dữ liệu và lỗi |

**Quy ước:** Bảng trên mô tả hành vi chức năng. Khi viết RTL cần định nghĩa rõ chỉ số bit dữ liệu, chỉ số stop và thời điểm cập nhật nonblocking assignment để không dùng giá trị thanh ghi cũ ngoài ý muốn.

### 5.9. `rts_n`

Theo HTML:

\[
rts\_n = 0 \iff rx\_dis=0 \land rx\_done=0
\]

Tương đương:

```verilog
assign rts_n = rx_dis | rx_done;
```

Ý nghĩa:

- `rts_n=0`: RX được phép nhận; RXDATA chưa có ký tự chưa đọc.
- `rts_n=1`: RX bị disable hoặc RXDATA đang chứa ký tự chưa được CPU đọc.
- Khi CPU đọc RXDATA, `rx_done` được xóa và `rts_n` trở về 0 nếu `rx_dis=0`.

`rts_n` không được điều khiển đơn thuần theo FSM state.

---

## 6. Giao tiếp `uart_rx` với khối thanh ghi

### 6.1. Phân biệt `rx_valid` và `rx_done`

| Tín hiệu | Thuộc khối | Ý nghĩa |
|---|---|---|
| `rx_valid` | `uart_rx` | Pulse báo một khung vừa được nhận/xử lý |
| `rx_data` | `uart_rx` | Dữ liệu của khung |
| `parity_err` | `uart_rx` | Kết quả parity của khung |
| `frame_err` | `uart_rx` | Kết quả stop bit của khung |
| `rx_done` | `apb_regs` | RXDATA có ký tự chưa được đọc |
| `overrun` | `apb_regs` | Khung mới bị bỏ vì RXDATA cũ chưa được đọc |

### 6.2. Quy tắc cập nhật RXDATA

Khi `rx_valid=1`:

- Nếu `rx_done=0`:
  - Ghi `RXDATA = rx_data`.
  - Set `rx_done=1`.
  - Cập nhật `parity_err` và `frame_err` theo khung vừa nhận.
- Nếu `rx_done=1`:
  - Giữ nguyên RXDATA cũ.
  - Set `overrun=1`.
  - Không ghi đè ký tự chưa được CPU đọc.

### 6.3. Đọc RXDATA

Đọc thanh ghi RXDATA sẽ xóa:

- `rx_done`
- `parity_err`
- `frame_err`
- `overrun`

Sau khi `rx_done` được xóa, `rts_n` có thể trở về 0 nếu `rx_dis=0`.

---

## 7. Thanh ghi liên quan đến TX/RX

Địa chỉ là địa chỉ byte, căn 4 byte.

| Thanh ghi | Địa chỉ | Quyền | Reset | Chức năng |
|---|---:|---|---:|---|
| `TXDATA` | `0x00` | RW | `0x00000000` | Dữ liệu phát |
| `RXDATA` | `0x04` | RO | `0x00000000` | Dữ liệu nhận; đọc xóa các cờ RX |
| `CFG` | `0x08` | RW | `0x00000000` | Cấu hình khung và disable |
| `CTRL` | `0x0C` | RW/xung lệnh | `0x00000000` | `start_tx`, `soft_rst` |
| `STAT` | `0x10` | RO | `0x00000001` | Trạng thái TX/RX và cờ lỗi |
| `BAUD` | `0x14` | RW | `0x0000900D` | Bộ chia baud |
| `IER` | `0x18` | RW | `0x00000000` | Cho phép ngắt |

### 7.1. CFG

| Bit | Trường | Ý nghĩa |
|---:|---|---|
| `[1:0]` | `data_bits` | 00: 5 bit; 01: 6 bit; 10: 7 bit; 11: 8 bit |
| `[2]` | `stop_bits` | 0: một stop; 1: hai stop |
| `[3]` | `parity_en` | 1: bật parity |
| `[4]` | `parity_type` | 0: Odd; 1: Even |
| `[5]` | `tx_dis` | 1: disable TX |
| `[6]` | `rx_dis` | 1: disable RX, `rts_n=1` |
| Các bit khác | RFU | Đọc 0, ghi không tác dụng |

### 7.2. CTRL

| Bit | Trường | Ý nghĩa |
|---:|---|---|
| `[0]` | `start_tx` | Ghi 1: phát TXDATA; đọc trả 0 |
| `[8]` | `soft_rst` | Ghi 1: reset mềm; đọc trả 0 |
| Các bit khác | RFU | Đọc 0, ghi không tác dụng |

`start_tx` và `soft_rst` là hành động dạng xung, không phải bit trạng thái lưu giữ.

### 7.3. STAT

| Bit | Trường | Ý nghĩa |
|---:|---|---|
| `[0]` | `tx_done` | 1: TX rảnh/hoàn tất; reset = 1 |
| `[1]` | `rx_done` | 1: RXDATA có ký tự chưa đọc |
| `[2]` | `parity_err` | Ký tự trong RXDATA sai parity |
| `[3]` | `rx_busy` | RX đang nhận khung |
| `[4]` | `tx_dis` | Bản sao `CFG.tx_dis` |
| `[5]` | `rx_dis` | Bản sao `CFG.rx_dis` |
| `[6]` | `frame_err` | Có stop bit bằng 0 |
| `[7]` | `overrun` | Khung mới bị bỏ vì `rx_done=1` |

### 7.4. BAUD

| Bit | Trường | Ý nghĩa |
|---:|---|---|
| `[11:0]` | `div_int` | Phần nguyên D, phải ≥ 1 |
| `[15:12]` | `div_frac` | Phần phân số, đơn vị 1/16 |
| Các bit khác | RFU | Đọc 0, ghi không tác dụng |

Reset `BAUD = 0x0000900D`.

### 7.5. IER và IRQ

| Bit | Trường | Nguồn ngắt |
|---:|---|---|
| `[0]` | `tx_done_ie` | `tx_done` |
| `[1]` | `rx_done_ie` | `rx_done` |
| `[2]` | `err_ie` | `parity_err`, `frame_err` hoặc `overrun` |

\[
irq = (tx\_done\_ie \land tx\_done)
\lor (rx\_done\_ie \land rx\_done)
\lor (err\_ie \land (parity\_err \lor frame\_err \lor overrun))
\]

`irq` là ngắt mức cao.

---

## 8. Điều kiện cấu hình và lỗi APB liên quan TX/RX

Các điều kiện sau thuộc khối APB/register, không thuộc FSM TX/RX:

| Mã | Điều kiện | Hành vi |
|---|---|---|
| E1 | `paddr` ngoài tập `{0x00,0x04,0x08,0x0C,0x10,0x14,0x18}` hoặc không căn 4 byte | `pslverr=1`; đọc ngoài bảng trả 0 |
| E2 | Ghi `RXDATA` hoặc `STAT` | `pslverr=1` |
| E3 | Ghi `TXDATA` (`pstrb[0]=1`), hoặc ghi `CTRL` với `pstrb[0]=1` và `pwdata[0]=1`, khi `tx_done=0` | `pslverr=1` |
| E4 | Ghi `CFG` có `pstrb[0]=1`, hoặc ghi `BAUD` có `pstrb[0]`/`pstrb[1]=1`, khi `tx_done=0` hoặc `rx_busy=1` (bản RTL của nhóm còn chặn ghi khi `rx_start_pending=1`) | `pslverr=1` |
| E5 | Ghi `BAUD` làm `div_int` sau cập nhật bằng 0 | `pslverr=1` |

- Ghi lỗi không được tạo xung ghi thanh ghi hoặc kích hoạt hành động.
- Cấu hình `CFG`/`BAUD` chỉ được thay đổi khi TX rảnh và RX không bận.
- Khi ghi BAUD theo byte strobe, phải kiểm tra giá trị `div_int` sau khi ghép byte lane được ghi với giá trị cũ của các byte lane còn lại.

---

## 9. Testbench và tiêu chí kiểm chứng

### 9.1. TX

| ID | Trường hợp | Kết quả mong đợi |
|---|---|---|
| TX01 | 5N1 | Phát đúng 5 bit thấp, LSB trước |
| TX02 | 6N1 | Phát đúng 6 bit thấp |
| TX03 | 7E1 | Phát đúng dữ liệu và even parity |
| TX04 | 8O1 | Phát đúng dữ liệu và odd parity |
| TX05 | 8E2 | Phát parity và đủ hai stop bit |
| TX06 | CTS=1 khi có start | TX chờ, `tx=1`, `tx_done` chưa báo hoàn tất mới |
| TX07 | CTS chuyển 1 giữa khung | Khung đang phát vẫn hoàn tất |
| TX08 | `tx_dis=1` khi TX rảnh | Không nhận lệnh phát mới |
| TX09 | Hoàn thành khung | `tx_done` giữ mức 1 cho đến lần phát kế tiếp |

### 9.2. RX

| ID | Trường hợp | Kết quả mong đợi |
|---|---|---|
| RX01 | Nhận 5N1 | Dữ liệu đúng; bit cao bằng 0 |
| RX02 | Nhận 6N1 | Dữ liệu đúng; bit cao bằng 0 |
| RX03 | Nhận 7E1 | Dữ liệu và parity đúng |
| RX04 | Nhận 8O1 | Dữ liệu và parity đúng |
| RX05 | Nhận 8E2 | Kiểm tra cả hai stop bit |
| RX06 | Start glitch ngắn hơn 0,4 bit | Không tạo khung |
| RX07 | Start giả, mức RX trở về 1 ở tick 8 | Hủy khung |
| RX08 | Parity sai | `parity_err` được set |
| RX09 | Stop bit thứ nhất bằng 0 | `frame_err` được set |
| RX10 | Stop bit thứ hai bằng 0 trong 2-stop mode | `frame_err` được set |
| RX11 | Đọc RXDATA | Xóa `rx_done`, `parity_err`, `frame_err`, `overrun` |
| RX12 | Khung mới đến khi `rx_done=1` | Giữ RXDATA cũ, set `overrun` |
| RX13 | `rx_dis=1` | Không bắt đầu khung; `rts_n=1` |
| RX14 | Đọc RXDATA khi `rx_dis=0` | `rx_done` clear và `rts_n` về 0 |

### 9.3. Timing/baud

- Kiểm tra 16 tick cho mỗi bit.
- Kiểm tra `tick` rộng một chu kỳ `pclk`.
- Kiểm tra `tick` không được dùng làm clock.
- Kiểm tra nhận đúng ở sai lệch baud ±2% cho các cấu hình khung yêu cầu.
- Với khung dài 12 bit, HTML nêu giới hạn lý thuyết theo mô hình tại `d=1` là khoảng 3,80%; đây là phân tích giới hạn, không thay thế tiêu chí yêu cầu ±2%.
- Kiểm tra các pha start khác nhau so với `tick`.
- Kiểm tra glitch thấp với độ rộng 0,2; 0,3; 0,39 và 0,4 bit, tại nhiều pha khác nhau.

### 9.4. CDC/reset

- `rx` và `cts_n` phải qua 2FF.
- Reset về trạng thái TX idle (`tx=1`, `tx_done=1`).
- Reset RX về IDLE (`rx_busy=0`).
- Không có latch suy diễn.
- Một clock duy nhất là `pclk`.

---

## 10. Các điểm cần xác nhận khi triển khai RTL

Các nội dung dưới đây cần được nhóm thiết kế chốt bằng RTL/testbench vì HTML không chỉ định hoàn toàn cấu trúc vi kiến trúc:

1. **Majority voting:** Có triển khai hay không; nếu có, xác định rõ tick lấy mẫu, pipeline và thời điểm ghi SIPO.
2. **Cấu trúc Datapath:** PISO/SIPO shift register hay index-based buffer. Cả hai đều có thể dùng nếu giữ đúng thứ tự bit và timing.
3. **Chốt cấu hình:** Chốt cấu hình tại thời điểm nhận lệnh hay khi CTS được phép bắt đầu. Cần bảo đảm không thay đổi giữa khung và phù hợp điều kiện E3/E4.
4. **`tx_dis` thay đổi khi đang phát:** HTML không yêu cầu cắt khung đang chạy; khuyến nghị chỉ chặn lệnh phát mới.
5. **Xử lý đồng thời đọc RXDATA và `rx_valid`:** Cần định nghĩa ưu tiên cập nhật trong cùng chu kỳ để không mất dữ liệu hoặc xóa nhầm cờ.
6. **Soft reset:** Cần thống nhất reset mềm tác động tới các khối và thời gian reset theo phần đặc tả top-level.

Không được tự suy diễn các điểm này thành yêu cầu của HTML nếu chưa được xác nhận.

---

## 11. Checklist review RTL

- [ ] `tx_done` là level status, reset = 1.
- [ ] `tx_done` xuống 0 khi bắt đầu phát và lên 1 sau stop cuối.
- [ ] CTS chỉ được kiểm tra trước start bit.
- [ ] TX không dừng khung giữa chừng khi CTS thay đổi.
- [ ] `tx_dis` chặn lệnh phát mới.
- [ ] Parity mapping đúng: 0 Odd, 1 Even.
- [ ] RX có 2FF synchronizer.
- [ ] Start được xác nhận tại tick 8.
- [ ] RX lấy mẫu giữa bit và nhận đúng N bit.
- [ ] SIPO đúng với N=5, 6, 7, 8.
- [ ] Mọi stop bit đều được kiểm tra.
- [ ] RX về IDLE tại tick 8 của stop cuối.
- [ ] `rx_valid` khác `rx_done`.
- [ ] RXDATA không bị ghi đè khi `rx_done=1`.
- [ ] Overrun được set đúng và RXDATA cũ được giữ.
- [ ] Đọc RXDATA xóa đủ bốn cờ quy định.
- [ ] `rts_n = rx_dis | rx_done`.
- [ ] `baud_tick` là enable, không phải clock.
- [ ] CFG/BAUD chỉ thay đổi khi `tx_done=1` và `rx_busy=0`.
- [ ] Testbench chứng minh ±2% baud và glitch rejection dưới 0,4 bit.

---

## 12. Tài liệu tham chiếu

- `HD-APB-UART-tuong-tac.html`
  - Mục 3: Sơ đồ khối gợi ý và giao diện các khối.
  - Mục 4: Thanh ghi TXDATA, RXDATA, CFG, CTRL, STAT, BAUD, IER.
  - Mục 5: Bộ chia phân số BAUD và `tick`.
  - Mục 6: Định dạng khung UART và parity.
  - Mục 7: Lấy mẫu RX, stop bit, dung sai tốc độ.
  - Mục 8: Giao dịch APB và các mã lỗi E1–E5.

**Nguyên tắc sử dụng:** HTML là nguồn chuẩn cho yêu cầu chức năng. Những cấu trúc RTL, tên tín hiệu nội bộ, phương án PISO/SIPO và cách tổ chức FSM trong tài liệu này là đề xuất kiến trúc để hiện thực yêu cầu; nếu có khác biệt, yêu cầu trong HTML được ưu tiên.
