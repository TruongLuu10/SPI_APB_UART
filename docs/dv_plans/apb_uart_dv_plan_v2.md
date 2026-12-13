# APB UART — Phản biện và kế hoạch kiểm chứng v2

> Phiên bản: 2.0 — ngày 06/11/2026. Trạng thái: **dự thảo sau phản biện, chưa sign-off**.  
> Bản được phản biện: [apb_uart_dv_plan.md](apb_uart_dv_plan.md).  
> Nguồn yêu cầu: [HD-APB-UART-tuong-tac.html](HD-APB-UART-tuong-tac.html), các mục 1–13.  
> DUT: [apb_uart.v](apb_uart.v). Tài liệu này thay thế các kỳ vọng sai của v1 và đưa ra kế hoạch sửa; không phải báo cáo đã chạy mô phỏng.

## 1. Kết luận phản biện

V1 có khung tổ chức tốt: kiểm tra tích hợp qua APB, TX/RX, flow control, lỗi UART, reset và loopback. Tuy nhiên, **chưa đủ căn cứ nghiệm thu** vì có lỗi trong giá trị mong đợi, yêu cầu vượt đặc tả và thiếu bằng chứng triển khai. Nhãn “Approved & Frozen”, “chính xác 100%” cần bỏ cho đến khi có kết quả và người duyệt.

Mức độ: **P0** làm sai oracle/kết luận nghiệm thu; **P1** thiếu kiểm chứng bắt buộc; **P2** cải thiện khả năng tái lập hoặc kiểm tra mở rộng. Các mục dưới là lỗi của kế hoạch, không tự động kết luận RTL có cùng lỗi.

| ID | Mức | Vị trí trong v1 và vấn đề | Căn cứ HTML | Sửa trong v2 |
|---|---|---|---|---|
| R01 | P0 | TC_TOP_02 gọi `CFG=0` là 8N1 | §4, dữ liệu `REGS`: `data_bits=00` là 5 bit | Reset là **5N1**; phải ghi `CFG=0x03` trước bài 8N1 |
| R02 | P0 | TC_TOP_06/07/33: `7E1=0x06`, `8O1=0x07`, `8E2=0x0E` đều sai | §4, §6: stop ở bit 2, parity enable ở bit 3, parity chẵn ở bit 4 | Lần lượt **0x1A, 0x0B, 0x1F**; tính cấu hình từ trường bit |
| R03 | P0 | TC_TOP_04 dùng `16×13×40=8320 ns`, bỏ `div_frac=9` | §5: `D=13+9/16` | Một bit **217 pclk = 8680 ns**; baud thực 115207,373 bps |
| R04 | P0 | TC_TOP_01/22 và reset mềm kỳ vọng `rts_n=0` sau reset | §2 và §12 ghi `rts_n=1`, nhưng §11 mô tả sẵn sàng khi buffer rỗng | Đưa vào SPEC-01, không âm thầm coi công thức RTL là đặc tả |
| R05 | P0 | §1 và TC_TOP_24/26 bắt buộc IRQ đúng 1 chu kỳ, gọi là “xung” | §12: ngắt **mức**, phản ánh thay đổi trong **≤2 pclk** | Dùng phương trình mức, thời hạn tối đa 2 chu kỳ và kiểm tra duy trì mức |
| R06 | P0 | TC_TOP_27–29 đồng nhất “hoàn tất trong 2 chu kỳ” với xung nội bộ dài đúng 2 chu kỳ và hủy tức thì | §12 | Kiểm tra hiệu ứng ngoài trong 2 chu kỳ, nhận APB từ chu kỳ 3; không đọc `soft_rst` nội bộ |
| R07 | P1 | TC_TOP_29 thiếu `soft_rst + start_tx`, strobe byte 1 và không báo lỗi khi TX bận | §12 | Bổ sung reset ưu tiên start, `pstrb[1]`, không `pslverr` cho yêu cầu reset hợp lệ |
| R08 | P1 | TC_TOP_31 chỉ loopback cùng baud generator | §5: sai số baud ±1%; §7: RX chịu lệch ±2% | Đo TX độc lập và lái RX bằng thời gian thực; loopback chỉ bổ trợ |
| R09 | P1 | TC_TOP_33 mới liệt kê 4 khung, coverage từng chiều không chứng minh tổ hợp | §6–7: 24 dạng khung | Quét đủ `4 độ dài × 3 parity × 2 stop`, cả TX và RX |
| R10 | P1 | TC_TOP_13 chỉ 8N1, chưa ghép sai lệch baud với khung dài và back-to-back | §7 | ±2% trên đủ 24 khung, nhiều pha bất đồng bộ, không idle thêm |
| R11 | P1 | TC_TOP_34–36 thiếu bảo toàn trạng thái khi lỗi, TXDATA-busy, CFG/BAUD khi TX bận, strobe không tác dụng | §4, §8 | Ma trận E1–E5, merge byte rồi xét E5, kiểm tra không tác dụng phụ |
| R12 | P1 | TC_TOP_03 ghi toàn 1 vào CTRL gây reset/start; không thể dùng như kiểm tra RFU thông thường | §4, §12 | Tách RFU khỏi bit lệnh; bit lệnh đọc 0; test lệnh riêng |
| R13 | P1 | TC_TOP_08 đòi không có khoảng nghỉ khi CPU phải đọc STAT rồi ghi TXDATA/CTRL | §11 không cam kết TX liên tục không gap, không có FIFO được mô tả | Kiểm tra đúng thứ tự, đủ stop, không mất/lặp; ghi nhận gap, không đặt zero-gap làm điều kiện pass |
| R14 | P1 | Thiếu 20 test công khai, netlist và GLS/SDF; statement 95% không phân biệt ngưỡng bắt buộc | §1, §13 | 20 test đạt trên RTL/netlist và GLS tt/ss/ff; statement, branch ≥90%; 95% là mục tiêu nội bộ |
| R15 | P1 | V1 dẫn `apb_uart_tb.v` và nói root `sim` chạy toàn lõi | Kiểm tra workspace tại ngày lập v2 | Chưa thấy `apb_uart_tb.v`; root Makefile đang chuyển `sim` sang `baud_gen`. Chưa có bằng chứng chạy 36 test top |
| R16 | P1 | Nhắc 2FF nhưng chỉ kích bất đồng bộ chưa chứng minh cấu trúc đồng bộ | §13/Q6 và §3 | Kiểm tra netlist ≥2 FF trên cả `rx`, `cts_n`; mô phỏng không chứng minh metastability |

## 2. Các điểm đặc tả cần chốt

Các điểm này phải có quyết định và cập nhật oracle trước khi đóng sign-off. Vẫn có thể triển khai và chạy các bài không phụ thuộc chúng.

| ID | Mâu thuẫn/thiếu định nghĩa | Quy tắc tạm thời và cách xử lý |
|---|---|---|
| SPEC-01 | HTML §2, §12 yêu cầu `rts_n=1` sau reset; §11 nói `rts_n=0` khi `rx_dis=0, rx_done=0`, trong khi CFG reset 0. RTL `apb_regs` hiện gán `rts_n=CFG[6] \| rx_done`, nên cho 0 ở trạng thái reset | Giữ hai quan sát riêng: yêu cầu reset theo câu chữ là 1; trạng thái hoạt động rỗng là 0. Chưa xác định mốc chuyển 1→0. Ghi mismatch/reset là vấn đề mở, không waiver ngầm và không công bố tuân thủ đầy đủ |
| SPEC-02 | Bảng E3 §8 không nói rõ mọi trường hợp TXDATA với strobe không ghi byte dữ liệu; mã JS minh họa xét strobe khác 0. JS cũng có thể báo E3 cho `soft_rst+start_tx` khi bận, trái §12 | Ưu tiên quy tắc reset được viết rõ ở §12: reset hợp lệ không lỗi, thắng start. Tách TXDATA-busy theo 16 strobe; chốt các lane chỉ RFU trước khi quyết định pass/fail các trường hợp mơ hồ |
| SPEC-03 | Không nêu thứ tự khi đọc RXDATA đúng cạnh hoàn tất khung mới | Bắt buộc test trước/sau cạnh; trường hợp trùng cạnh ghi kết quả riêng, chờ chốt giữ dữ liệu mới hay ưu tiên xóa. Không lấy RTL làm oracle |
| SPEC-04 | Chưa mô tả đầy đủ `start_tx` lúc `tx_dis=1`, hoặc đổi disable ở biên nhận khung | Kiểm tra các bảo đảm rõ: TX đã disable không phát; RX đã disable không nhận và RTS=1; STAT phản chiếu disable. Ghi rõ các biên chưa định nghĩa, không tự đặt thời gian/đáp ứng bus mới |

HTML là nguồn chính của lần phản biện này. Chỉ dẫn sang đặc tả 1.1 trong HTML không có nghĩa toàn văn đặc tả hoặc bộ 20 test đã có sẵn trong workspace. Không suy đoán nội dung 108 test ẩn. Ví dụ tương tác JavaScript giúp minh họa nhưng không được dùng để ghi đè yêu cầu viết rõ khi hai phần mâu thuẫn.

## 3. Phạm vi và mô hình tham chiếu

Kiểm chứng lõi `apb_uart` qua đúng các cổng: `pclk`, `presetn`, `psel`, `penable`, `pwrite`, `paddr[11:0]`, `pstrb[3:0]`, `pwdata[31:0]`, `pready`, `pslverr`, `prdata[31:0]`, `rx`, `cts_n`, `tx`, `rts_n`, `irq`. Tích hợp thật các module con. Testbench chức năng **chỉ truy cập DUT qua cổng**: không force, không đọc FSM/tick/`rx_valid` nội bộ; quan sát RX busy qua `STAT[3]`.

`spi2apb` và wrapper `tt_um_hust_apb_uart` có bộ kiểm tra riêng theo HTML §2, §9–10, không nằm trong các TC_TOP bên dưới. Tuy vậy, nghiệm thu tape-out vẫn phải có bằng chứng wrapper, STA, LEC, layout và GLS; PASS ở lõi không thay thế chúng.

### 3.1. Thanh ghi và cấu hình

| Thanh ghi | Địa chỉ | Quyền | Reset | Bit có nghĩa |
|---|---|---|---|---|
| TXDATA | 0x000 | RW | 0 | [7:0] dữ liệu |
| RXDATA | 0x004 | RO | 0 | [7:0] dữ liệu; đọc xóa các cờ nhận/lỗi |
| CFG | 0x008 | RW | 0 | [1:0] số bit; [2] stop; [3] parity enable; [4] parity chẵn; [5] TX disable; [6] RX disable |
| CTRL | 0x00C | Lệnh, đọc 0 | 0 | [0] start, [8] reset mềm |
| STAT | 0x010 | RO | 1 | [0] tx_done; [1] rx_done; [2] parity_err; [3] rx_busy; [4] tx_dis; [5] rx_dis; [6] frame_err; [7] overrun |
| BAUD | 0x014 | RW | 0x900D | [11:0] div_int ≥1; [15:12] div_frac |
| IER | 0x018 | RW | 0 | [0] TX; [1] RX; [2] lỗi |

RFU đọc 0, ghi không tác dụng. RXDATA zero-extend theo số bit nhận. Đọc STAT không xóa cờ; đọc RXDATA xóa `rx_done`, `parity_err`, `frame_err`, `overrun`.

Với `N=5..8`, `S=1..2`, `P_en∈{0,1}`, `P_even∈{0,1}`:

```text
CFG = (N-5) | ((S-1)<<2) | (P_en<<3) | (P_even<<4)
      | (tx_dis<<5) | (rx_dis<<6)
```

Parity None dùng `P_en=0`; giá trị `P_even` không đổi khung. Dùng bit RFU/bit không tác dụng làm bài riêng. Ví dụ chuẩn: 5N1=0x00, 8N1=0x03, 8N2=0x07, 7E1=0x1A, 8O1=0x0B, 8E2=0x1F. Parity tính trên **N bit thấp**: even=`xor(data[N-1:0])`, odd là đảo của even.

### 3.2. Baud và thời gian

`pclk=25 MHz`, `Tclk=40 ns`. Dùng công thức HTML §5, không sao chép đầu ra của DUT vào expected:

```text
Q = round(25_000_000 / baud_target)
div_int = floor(Q/16); div_frac = Q mod 16
BAUD = (div_frac<<12) | div_int
Tbit_actual = Q × 40 ns
baud_actual = 25_000_000 / Q
error_percent = 100 × (baud_actual / baud_target - 1)
```

| Baud mục tiêu | BAUD | Q (pclk/bit) | Baud thực (bps) | Sai số (%) | Loại |
|---:|---:|---:|---:|---:|---|
| 2400 | 0x128B | 10417 | 2399,923 | -0,0032 | Bắt buộc |
| 4800 | 0x8145 | 5208 | 4800,307 | +0,0064 | Bắt buộc |
| 9600 | 0xC0A2 | 2604 | 9600,614 | +0,0064 | Bắt buộc |
| 19200 | 0x6051 | 1302 | 19201,229 | +0,0064 | Bắt buộc |
| 38400 | 0xB028 | 651 | 38402,458 | +0,0064 | Bắt buộc |
| 57600 | 0x201B | 434 | 57603,687 | +0,0064 | Bắt buộc |
| 115200 | 0x900D | 217 | 115207,373 | +0,0064 | Bắt buộc |
| 230400 | 0xD006 | 109 | 229357,798 | -0,4523 | Cộng điểm |
| 460800 | 0x6003 | 54 | 462962,963 | +0,4694 | Cộng điểm |
| 921600 | 0xB001 | 27 | 925925,926 | +0,4694 | Cộng điểm |

Tại 115200, start bit đủ dài là **8680 ns**, khung 8N1 là **86800 ns**. Với bộ tích lũy §5, 16 khoảng tick đầy đủ có tổng đúng Q chu kỳ. Đo độ dài bit từ các mẫu tạo chuyển mức, đặc biệt start với data bit 0 là 1; không thể suy ra mọi ranh giới bit chỉ từ cạnh khi các bit kề nhau cùng mức. Dùng bộ giải mã lấy mẫu giữa bit và pattern 0x55/0xAA để kiểm tra thời gian; đo stop từ ranh giới cuối khung và quan hệ `tx_done`, không chờ cạnh stop không tồn tại.

Trên RTL lý tưởng, dùng độ phân giải mô phỏng cho so sánh độ dài bit, không cho phép sai 1% để che lỗi mất tick. Tách ngưỡng **sai số baud so với mục tiêu ≤1%** khỏi lượng tử tick. GLS/SDF dùng cửa sổ lấy mẫu và budget trễ cổng được ghi trong cấu hình chạy.

RX dùng nguồn thời gian độc lập: `baud_ext=baud_target×(1+delta)`, `Tbit_ext=1e9/baud_ext ns`; `delta=−0,02; 0; +0,02`. Không lấy `Tbit_ext=Tbit_DUT` cho bài dung sai. Quét pha start so với pclk và pha bộ chia bằng nhiều thời gian chờ trước start, không cần đọc tick nội bộ.

### 3.3. Bus, ngắt và reset

APB BFM phát SETUP rồi ACCESS, giữ ổn định địa chỉ/điều khiển/dữ liệu trong giao dịch; `pready=1`. Chốt `prdata`, `pslverr` tại cạnh kết thúc ACCESS **trước khi hiệu ứng ghi đổi trạng thái**. Kiểm tra trạng thái cập nhật sau NBA bằng clocking block hoặc scheduling tương đương để tránh race. Đọc đặt `pstrb=0`. Cho phép giữ PSEL khi giao dịch kế tiếp có SETUP mới; không giữ ACCESS thêm khi giao dịch đã hoàn tất.

Ghi hợp lệ cập nhật theo byte lane rồi mask RFU. E5 xét **giá trị BAUD sau merge**, không xét toàn bộ `pwdata`. Với giao dịch bị lỗi, không thay thanh ghi/khởi động TX/xóa cờ RX. Nếu UART vẫn chạy đồng thời, so sánh với mô hình có các sự kiện UART hợp lệ; không đòi mọi STAT đứng yên.

```text
irq_expected = (IER[0] & STAT[0])
             | (IER[1] & STAT[1])
             | (IER[2] & (STAT[2] | STAT[6] | STAT[7]))
```

Khi nguồn/mask đổi và ổn định, IRQ phải phản ánh trong ≤2 cạnh pclk tiếp theo và giữ đúng mức. Đọc STAT không acknowledge IRQ. Xóa một nguồn vẫn phải giữ IRQ nếu còn nguồn khác được enable.

Đặt `C0` là cạnh hoàn tất ACCESS ghi CTRL với `pstrb[1]=1, pwdata[8]=1`. Các hiệu ứng reset ngoài phải hoàn tất chậm nhất `C0+2`; giao dịch có cạnh hoàn tất từ `C0+3` phải được nhận bình thường. Lập waveform theo mốc này trong TB; không suy ra độ rộng xung reset nội bộ. Kiểm tra lệnh trong cửa sổ reset riêng và không dùng kết quả để tự đặt hành vi chưa được HTML quy định. `soft_rst+start_tx` hợp lệ phải reset, không phát và không báo lỗi, kể cả TX đang bận.

## 4. Môi trường và tiêu chí pass chung

- APB master/monitor; UART driver độc lập; TX decoder; CTS driver; mô hình thanh ghi và scoreboard hàng đợi một byte cho RX; checker IRQ/RTS theo đặc tả đã chốt.
- Monitor TX hoạt động **trước** khi ghi start hoặc nhả CTS, tránh bỏ lỡ start. Driver RX/CTS chuyển mức lệch cạnh pclk; thêm pha gần cạnh nhưng không tạo race mô phỏng.
- Mỗi testcase độc lập, reset và thiết lập cấu hình rõ; TC_TOP_20 tự dựng trạng thái chờ CTS, không phụ thuộc đã chạy TC_TOP_19.
- Mỗi instance lưu ID, baud, CFG, pattern, pha, seed, expected/actual, thời gian sự kiện. Có timeout cho APB, start, kết thúc khung và toàn test; timeout là FAIL, không treo vô hạn.
- Dữ liệu tối thiểu: 0x00, 0xFF, 0x55, 0xAA, walking-one và mẫu random có seed; mask theo N. So sánh thứ tự và số khung để phát hiện mất/lặp/khung ngoài ý muốn.
- Mọi bài bắt buộc chỉ PASS nếu các checker liên quan đều chạy và đạt; không coi không có giao dịch là PASS. X/Z tại đầu ra đang được lấy mẫu là lỗi sau cửa sổ reset đã quy định.

## 5. Danh mục testcase v2 và truy vết

Giữ 36 ID để truy vết v1; mỗi ID là một **họ testcase có tham số**, không đồng nghĩa chỉ chạy 36 stimulus. Các hàng “mở rộng” do kế hoạch đề xuất được tách khỏi nghĩa vụ trong HTML. Mỗi hàng phải có log và kết quả riêng cho từng instance.

| ID | Yêu cầu nguồn | Stimulus và kết quả mong đợi v2 |
|---|---|---|
| TC_TOP_01 | §2, §13 | Reset cứng khi idle và khi TX/RX đang chạy; TX=1, IRQ=0, PREADY=1, PSLVERR=0; kiểm tra RTS theo SPEC-01. Nhả reset lệch pha, không có khung/IRQ giả |
| TC_TOP_02 | §4 | Đọc đủ 7 thanh ghi, đúng bảng reset; CFG=0 là 5N1. CTRL đọc 0; đọc STAT không xóa cờ |
| TC_TOP_03 | §4 | Ghi riêng RFU trong TXDATA/CFG/BAUD/IER và CTRL với bit lệnh=0; đọc RFU=0, trường hữu hiệu không đổi. Kiểm tra CTRL tự đọc 0 sau từng lệnh riêng |
| TC_TOP_04 | §5–6, §11 | Ghi CFG=0x03, BAUD=0x900D; phát 0xA5. Đúng LSB-first, start 8680 ns, đủ stop; tx_done xuống sau start command và lên ở cuối stop trong ≤2 pclk |
| TC_TOP_05 | §4, §6 | TX N=5,6,7,8 với dữ liệu có bit cao=1; chỉ phát N bit thấp, không dư bit; kiểm tra thứ tự bằng cả mẫu thay đổi bit |
| TC_TOP_06 | §6 | TX parity even/odd trên cả N; chọn dữ liệu có số bit 1 chẵn/lẻ và bit cao bị mask; parity đúng theo N bit thấp |
| TC_TOP_07 | §6 | TX 8E2 CFG=0x1F; đủ 12 bit, đủ 2 stop. Không tuyên bố hoàn tất trước cuối stop cuối |
| TC_TOP_08 | §11 | Gửi ≥3 ký tự ngay khi phần mềm phục vụ được; đúng thứ tự, không mất/lặp, đủ stop; đo gap, không yêu cầu gap=0 |
| TC_TOP_09 | §4, §7 | RX độc lập 8N1, 0x5A; RXDATA đúng, rx_done xuất hiện trong ≤1 bit sau mẫu stop cuối; đọc RXDATA xóa cờ, đọc STAT không xóa |
| TC_TOP_10 | §4, §7 | RX N=5,6,7,8; phần cao RXDATA bằng 0; dùng byte cũ nhiều bit 1 rồi nhận N nhỏ để bắt dữ liệu dư |
| TC_TOP_11 | §7 | RX 1/2 stop; thu thành công sau mẫu stop cuối, rx_busy về 0; thử start kế tiếp sớm để kiểm tra không đợi thêm nửa stop cuối |
| TC_TOP_12 | §7 | ≥3 khung RX liên tiếp, không idle thêm ngoài stop; đọc RXDATA kịp trước khung mới hoàn tất; đúng dữ liệu/thứ tự và không overrun |
| TC_TOP_13 | §7 | RX delta=−2%,0,+2% cho đủ 24 dạng khung; nhiều pha và back-to-back, đọc kịp. Đúng RXDATA, không parity/frame/overrun. ±3% là khảo sát cộng điểm riêng |
| TC_TOP_14 | §4, §7 | Chèn parity sai even và odd, buffer ban đầu rỗng; dữ liệu vẫn đọc được, parity_err=1; cờ giữ qua đọc STAT và xóa khi đọc RXDATA |
| TC_TOP_15 | §7 | Stop thứ nhất=0 với 1 và 2 stop; frame_err=1; đọc RXDATA xóa lỗi. Sau đó trả RX idle và nhận khung tốt để kiểm tra hồi phục |
| TC_TOP_16 | §7 | Hai stop, stop 1=1 stop 2=0; frame_err=1. Thêm cả hai stop sai và cả hai đúng để phân biệt checker từng stop |
| TC_TOP_17 | §4, §11 | Nhận A chưa đọc rồi B khác A, cố ý bỏ qua RTS; overrun=1, giữ A. Đọc RXDATA xóa cờ nhận/lỗi; nhận C sau đó thành công |
| TC_TOP_18 | §7 | Xung thấp <0,4 bit khi idle, nhiều pha; không rx_done/lỗi/IRQ RX giả, rx_busy trở về 0; ngay sau đó khung tốt vẫn thu được. Quét gần nửa bit là mở rộng, không cam kết ngưỡng ngoài yêu cầu |
| TC_TOP_19 | §11 | CTS=1 đã ổn định, ghi dữ liệu/start; tx_done=0 nhưng TX idle trong cửa sổ quan sát hữu hạn; E3/E4 vẫn áp dụng lúc chờ CTS |
| TC_TOP_20 | §3, §11 | Tự dựng pending TX rồi nhả CTS lệch pha; chỉ một khung đúng dữ liệu được phát sau đồng bộ. Không yêu cầu đúng một pha tick nội bộ; timeout triển khai phải ghi rõ là budget TB |
| TC_TOP_21 | §11 | CTS lên 1 giữa start/data/parity/stop; khung đang phát không bị cắt. Lệnh khung sau bị giữ khi CTS vẫn cao |
| TC_TOP_22 | §4, §11 | Trong hoạt động, RTS=rx_dis OR rx_done: rỗng→nhận đầy→đọc→rỗng; disable/enable RX và bản sao STAT. Reset kiểm tra riêng theo SPEC-01 |
| TC_TOP_23 | §12 | Enable TX IRQ khi idle: IRQ phải lên dù chưa phát; start làm nguồn xuống; hoàn tất làm lên trong ≤2 pclk; giữ mức khi nguồn còn |
| TC_TOP_24 | §12 | Chỉ enable RX IRQ; nhận→IRQ lên; STAT read không xóa; RXDATA read→nguồn và IRQ xuống trong thời hạn |
| TC_TOP_25 | §12 | Chỉ enable lỗi; tạo riêng parity/frame/overrun; IRQ đúng cho từng nguồn, clear qua RXDATA; không cần bật RX IRQ |
| TC_TOP_26 | §12 | Các mask 0..7, nguồn đơn và nhiều nguồn; bật/tắt mask khi nguồn đang có; IRQ đúng OR, ≤2 pclk; xóa một nguồn không làm mất nguồn còn lại |
| TC_TOP_27 | §12 | Soft reset tại start/data/parity/stop và lúc pending CTS; TX idle trong 2 pclk, bỏ khung cũ, mọi thanh ghi về reset, không phát lại dữ liệu cũ |
| TC_TOP_28 | §12 | Soft reset trong RX và khi có dữ liệu/lỗi treo; rx_busy/rx_done/lỗi về 0, RXDATA reset; sau khi trả RX idle, nhận khung tốt. Không đọc `rx_valid` nội bộ |
| TC_TOP_29 | §12 | Dựng IRQ=1; soft reset xóa IRQ trong 2 pclk, phục hồi APB từ C0+3. Thử reset+start khi idle/busy, byte lane 1 có/không chọn, lệnh đọc lại 0; reset hợp lệ không PSLVERR |
| TC_TOP_30 | §6, §11 | Loopback ngoài TX→RX, CTS chủ động=0; phát/thu 8N1, kiểm tra độc lập TX và APB RX. Nối thêm RTS→CTS ở lượt riêng sau khi làm rõ SPEC-01 |
| TC_TOP_31 | §5 | Cả 7 baud bắt buộc: đo TX độc lập, RX từ nguồn độc lập và loopback; sai số TX ≤1%. Không dùng loopback làm chứng cứ duy nhất |
| TC_TOP_32 | §5, cộng điểm | Ba baud cao: đo baud TX, RX độc lập và loopback; báo cáo riêng, không dùng để thay phần bắt buộc |
| TC_TOP_33 | §6–7 | TX/RX đủ 24 khung trên 7 baud bắt buộc, delta=0; đối chiếu dữ liệu/parity/stop và loopback bổ trợ. RX ±2% quét thêm theo TC_TOP_13 |
| TC_TOP_34 | §8 E1/E2 | Đọc/ghi địa chỉ ngoài bảng, không căn 4 byte, alias cao như 0x100; E1, đọc trả 0. Ghi RXDATA/STAT→E2; không tác dụng phụ |
| TC_TOP_35 | §8 E3/E4 | TX đang phát hoặc pending: TXDATA/start→E3; TX bận hoặc RX busy: CFG lane 0, BAUD lane 0/1→E4. Thử ghi cùng giá trị; lane không hữu hiệu và reset ưu tiên kiểm tra riêng |
| TC_TOP_36 | §4, §8 E5 | Merge byte với 16 strobe; BAUD sau merge div_int=0→E5 và giữ giá trị cũ. Ví dụ từ 0x900D ghi lane 0 giá trị 0→lỗi; từ 0x910D ghi lane 0 giá trị 0→0x9100 hợp lệ. Lane 1 đổi div_frac và div_int[11:8]; RFU lanes không tác dụng |

Ma trận APB bổ sung cho TC_TOP_34–36: địa chỉ × đọc/ghi × strobe × trạng thái idle/TX active/TX pending/RX busy. Thử `psel=0` hoặc SETUP với dữ liệu giống lệnh để chắc chắn không commit sớm. Giao dịch lỗi không tự xóa cờ đang treo. `pstrb=0000` không ghi/lệnh ở địa chỉ RW hợp lệ; không mặc định miễn E1/E2 cho địa chỉ sai/RO. Các trường hợp mơ hồ ở SPEC-02 phải được ghi trạng thái riêng.

Ngoài 36 họ trên, thêm instance vào TC_TOP_05/10/22 cho TX/RX disable và STAT mirror; vào TC_TOP_30 cho **full-duplex thực**: TX phát A đồng thời BFM ngoài lái RX nhận B khác A, ở các pha chồng lấn khác nhau. Loopback chỉ có một luồng dữ liệu nên không tự chứng minh hai luồng độc lập.

## 6. Coverage và truy vết 20 test công khai

### 6.1. Functional coverage

| Nhóm bin/cross | Nghĩa vụ tối thiểu | Bằng chứng |
|---|---|---|
| Hướng TX/RX × baud × N × parity × stop | 2×7×4×3×2 = **336** tổ hợp danh định | TC_TOP_31/33; mỗi bin chỉ hit sau so sánh PASS |
| RX baud × 24 khung × delta | 7×24×3 = **504** tổ hợp | TC_TOP_13, gồm delta=0; không cộng trùng thành tổng testcase |
| Pha RX/CTS | Pha pclk 0,1/4,1/2,3/4 chu kỳ; thêm nhiều delay start qua một chu kỳ tick danh định | Log pha/delay thực, TC_TOP_13/18/20 |
| Parity/frame/overrun | Từng lỗi, clear, giữ qua STAT, khung hồi phục | TC_TOP_14–17/25 |
| IRQ | 8 mask, nguồn đơn/đồng thời, assert/deassert/giữ mức | TC_TOP_23–26 |
| Reset | Cứng/mềm × idle/pending/TX/RX/cờ treo; reset+start; strobe | TC_TOP_01/27–29 |
| APB | E1–E5, strobe 0..15, lỗi không tác dụng phụ, SETUP không commit | TC_TOP_03/34–36, SPEC-02 được chốt |
| Disable và flow | TX/RX disable, STAT mirror, CTS pending/release/mid-frame, RTS đầy/rỗng | TC_TOP_19–22 và instance bổ sung |

100% ở đây là **100% bin bắt buộc đã định nghĩa và được checker xác nhận**, không phải bằng chứng thiết kế tuyệt đối không lỗi. Các cross không hợp lệ phải có lý do loại trừ được duyệt. Các bài cộng điểm và khảo sát ngoài đặc tả báo riêng. Random seed và số khung là thông số regression, không thay thế những bin directed bắt buộc.

### 6.2. Code coverage và bộ test chấm

Ngưỡng bắt buộc theo HTML §13: **statement ≥90%, branch ≥90%**, dùng Questa/vcover và lưu báo cáo theo module cùng báo cáo tổng. Statement ≥95% là mục tiêu nội bộ nếu có thời gian. Bin chức năng không thay coverage mã. Mỗi nhánh chưa phủ phải có test bổ sung hoặc giải trình/loại trừ có người duyệt; không bỏ qua cảnh báo để đạt số đẹp.

HTML chỉ nêu có **20 test công khai**, không cung cấp tên/nội dung từng test. Trước G3 cần nhập manifest từ bộ test thật, đủ 20 hàng có: `public_test_id`, yêu cầu nguồn, TC_TOP liên quan, command, trạng thái RTL, netlist Yosys, GLS tt/ss/ff và đường dẫn log. Không tự gán TC_TOP_01–20 là 20 test công khai; không tự ghi PASS khi chưa chạy.

## 7. Triển khai regression và bằng chứng nghiệm thu

Hiện trạng kiểm tra khi viết v2: có RTL top và các testbench module con; **chưa thấy testbench `apb_uart_tb.v`**. [Makefile](Makefile) ở gốc hiện chạy `baud_gen`, vì vậy `mingw32-make sim` chưa chứng minh lõi tích hợp đã được kiểm chứng. Các file phản biện được v1 nhắc tới nằm trong thư mục `review/`; chúng là nguồn tham khảo triển khai, không thay thế HTML.

Các việc cần thực hiện tiếp theo, chưa được coi là đã làm trong lần sửa tài liệu này:

1. Tạo TB top với mô hình độc lập và checker qua cổng; tạo manifest tham số cho 36 họ TC và manifest 20 test công khai.
2. Thêm target chạy top riêng với source list gồm top, apb_regs, baud_gen, uart_tx, uart_rx; bảo đảm log nêu đúng DUT và test đang chạy.
3. Chạy directed trước, sau đó các ma trận bắt buộc và seed tái lập; báo summary số instance chạy/pass/fail/skip/blocked. FAIL hoặc timeout trả exit code khác 0; thiếu test bắt buộc không được sign-off.
4. Chạy lại bộ 20 test trên netlist Yosys, rồi GLS có SDF ở tt/ss/ff theo gate tương ứng. Giữ nguyên giao dịch qua cổng; dùng thư viện cell và sampling phù hợp trễ SDF.
5. Lưu revision nguồn, tool/version, cấu hình, seed, command, log, coverage report, waveform lỗi và báo cáo SDF annotation. SDF chưa annotate đúng hoặc có timing violation chưa giải quyết thì chưa đủ chứng cứ GLS.

| Gate theo HTML | Thời hạn năm 2026 | Điều kiện/bằng chứng liên quan |
|---|---|---|
| G1 | 10/11 | Ánh xạ yêu cầu→test; bảng register/baud đúng; quyết định các SPEC mở được theo dõi |
| G2 | 14/11 | Verilator `--lint-only -Wall`: 0 `%Warning`; Yosys không latch; một clock pclk; cấu trúc ≥2FF cho RX/CTS; tuân thủ Q1–Q7 |
| G3/G4 | 18/11 | 20 test công khai PASS trên RTL và netlist Yosys; statement/branch ≥90%; TB chỉ qua cổng; log đủ |
| G6 | 21/11 | SDC 40 ns và I/O delay; setup WS≥0 corner ss, hold WS≥0 các corner theo checklist; eqy tương đương RTL/netlist |
| G7 | 24/11 | LibreLane hoàn tất, tile 1×1; setup/hold sau route WS≥0 |
| G8/G9 | 26/11, 23:59 | 20 test công khai PASS GLS/SDF tt/ss/ff; Magic/KLayout DRC=0; LVS khớp; antenna=0; GitHub Actions TT xanh; báo cáo phần E đủ 10 mục theo tài liệu chấm gốc |

Lint, kiểm tra cấu trúc CDC, STA và LEC là các bằng chứng riêng; không suy ra chúng từ functional simulation. Mục 1 HTML chỉ nhắc bộ 108 test ẩn khi bảo vệ, không cung cấp nội dung để lập danh sách hay cam kết pass trước.

## 8. Điều kiện đóng kế hoạch

- Mọi P0 đã sửa trong oracle; SPEC-01…04 có quyết định hoặc giới hạn được người duyệt chấp nhận rõ ràng. Không tự gắn nhãn Approved/Frozen.
- Đủ instance bắt buộc của 36 họ TC và 20 test công khai đã chạy, không FAIL/timeout/skip không giải trình; coverage đạt ngưỡng với báo cáo thật.
- Mọi mismatch có phân loại lỗi RTL, lỗi TB hoặc vấn đề đặc tả; việc chỉnh expected để khớp RTL phải có căn cứ yêu cầu.
- Ghi riêng trạng thái hoàn thành DV lõi, wrapper, netlist và sign-off vật lý; chỉ công bố tape-out ready khi có đủ bằng chứng ở các gate.

**Trạng thái của v2 khi lập:** đã hoàn tất phản biện và chỉnh kế hoạch bằng đối chiếu tài liệu, bảng bit/công thức và hiện trạng tệp. Chưa triển khai TB top, chưa chạy regression mới, chưa có kết quả coverage hoặc sign-off phần cứng.
