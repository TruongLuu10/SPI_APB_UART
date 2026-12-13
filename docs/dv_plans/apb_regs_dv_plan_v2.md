# KẾ HOẠCH KIỂM CHỨNG THIẾT KẾ (DV PLAN) — `apb_regs`
## Phiên bản 2.0 — Bản chính thức đã đóng băng hoàn toàn

> **Trạng thái:** **KẾ HOẠCH KIỂM CHỨNG CHÍNH THỨC — ĐÃ ĐÓNG BĂNG HOÀN TOÀN (Approved & Frozen)**  
> **Đối tượng:** APB4 slave, register bank, TX/RX status, IRQ và soft reset của `apb_regs`.  
> **Đặc tả chức năng đối chiếu:** `apb_regs_v2.md` (Architecture Frozen).  
> **Tài liệu nguồn hệ thống:** `HD-APB-UART-tuong-tac.html`, các mục về register map, APB/`pslverr`, tương tác TX/RX, IRQ và reset mềm.  
> **Phạm vi:** Kiểm chứng chức năng và giao thức ở cấp module `apb_regs`. Toàn bộ 53 testcase được hiện thực trong Testbench tự kiểm tra `apb_regs_tb.v`.

---

## 0. Lịch sử phiên bản và kết quả phản biện

### 0.1. Các lỗi/thiếu sót được khắc phục

| ID | Vấn đề của DV plan đầu vào | Khắc phục trong V2.0 |
|---|---|---|
| DV01 | Tài liệu tự ghi là V2.0 dù chưa có revision history và tiêu chí đóng băng | Ghi rõ đây là bản phản biện V2.0; thêm phạm vi, traceability, exit criteria và danh sách TBC |
| DV02 | TC_APB_04 chỉ quan sát SETUP/IDLE, chưa kiểm tra dữ liệu đọc và lỗi trong ACCESS | Bổ sung kiểm tra `prdata`, `pslverr`, `pready` trong toàn bộ SETUP/ACCESS/IDLE và tại cạnh hoàn tất |
| DV03 | Chưa kiểm tra đầy đủ back-to-back transfer và ổn định control/address | Bổ sung APB protocol checks và testcase riêng cho giao dịch liên tiếp |
| DV04 | TC_APB_15 có bước “ghi BAUD=0x9000 (đã lỗi)” không rõ trạng thái vì giao dịch lỗi không thể cập nhật thanh ghi | Thay bằng các vector E5 xác định, kiểm tra merge byte lane từ giá trị cũ |
| DV05 | TC_APB_16 dùng địa chỉ `0x001` để mô tả E1+E2; hai điều kiện này không đồng thời đúng theo decode địa chỉ | Thay bằng tổ hợp E4+E5 trên cùng giao dịch BAUD; chỉ kiểm tra `pslverr` và không-commit, không áp đặt mã lỗi ưu tiên |
| DV06 | Test TX pending chỉ bao phủ một đường đi; chưa kiểm tra TXDATA, CTRL và pending bị giữ | Bổ sung pending guard cho cả TXDATA và CTRL, back-to-back command, clear pending và reset pending |
| DV07 | TC_APB_20 coi `tx_dis` là no-op không lỗi dù đặc tả V2.0 đánh dấu đây là đề xuất cần chủ sở hữu xác nhận | Giữ test kiểm tra không phát TX; tiêu chí `pslverr` được đánh dấu TBC, không dùng làm tiêu chí release bắt buộc trước khi chốt |
| DV08 | TC_APB_23/24 chưa mô tả rõ thứ tự lấy mẫu bus và cập nhật trạng thái ở cạnh clock | Quy định CPU lấy `prdata` cũ trong ACCESS; tại cạnh hoàn tất, sự kiện `rx_valid` được ưu tiên nạp byte mới khi đọc RXDATA đồng thời |
| DV09 | IRQ test chưa tách độ trễ đăng ký với thời điểm cờ/IER cập nhật | Bổ sung timeline theo cạnh clock, test assert/deassert và test nhiều nguồn đồng thời |
| DV10 | Test soft reset chưa kiểm tra truy cập trong hai chu kỳ reset và ưu tiên với sự kiện RX | Bổ sung test reset đang active, bỏ qua write thường, không `pslverr` do reset, reset ưu tiên `rx_valid`/read/write |
| DV11 | Chưa có assertion/protocol checker và functional coverage đủ để chứng minh hoàn tất | Bổ sung SVA gợi ý, coverage matrix, cross coverage và exit criteria |
| DV12 | Một số tiêu chí dùng “ngay lập tức”, “không glitch”, “đúng 1 chu kỳ” nhưng không chỉ rõ sampling region | Chuẩn hóa cách lấy mẫu tại cạnh `pclk`, sau cập nhật NBA và trong khoảng giữa hai cạnh clock |

### 0.2. Quy ước mức độ yêu cầu

- **REQ:** Yêu cầu được nêu trong đặc tả chức năng V2.0.
- **CLARIFIED:** Quy tắc được làm rõ trong đặc tả V2.0 để tạo hành vi RTL/DV xác định.
- **TBC:** Cần chủ sở hữu thiết kế xác nhận. Không được tự biến thành điều kiện PASS/FAIL chính thức trước khi phê duyệt.

### 0.3. Những điểm không được tự suy diễn

1. Hành vi `pslverr` khi `start_tx=1` nhưng `tx_dis=1` là TBC; V2.0 đề xuất không phát lệnh và không tạo mã lỗi mới.
2. Reset cứng được mô tả nguồn là asynchronous/synchronous chưa chốt. V2.0 đề xuất assertion bất đồng bộ, deassertion đồng bộ; DV phải dùng đúng phương án RTL đã được phê duyệt.
3. Nếu `uart_tx` không đảm bảo `tx_done` xuống 0 sau khi nhận `start_tx`, cơ chế `tx_launch_pending` cần handshake/ack riêng. Testbench module-level phải mô phỏng phản hồi `tx_done` theo hợp đồng đã chốt.
4. `pstrb=0` với thanh ghi RO: đặc tả V2.0 quy định vẫn báo E2; phải giữ nguyên quy tắc này trong test.
5. Thời điểm bắt đầu hai chu kỳ `soft_rst` được đo từ cạnh clock chấp nhận lệnh CTRL; phải thống nhất waveform/clocking block để tránh lệch một chu kỳ trong testbench.

---

## 1. Mục tiêu, phạm vi và chiến lược kiểm chứng

### 1.1. Mục tiêu

Chứng minh `apb_regs` đáp ứng:
- APB4 SETUP/ACCESS, `pready=1`, back-to-back transfer.
- Decode đầy đủ địa chỉ 12-bit, alignment và register map 7 thanh ghi.
- Byte strobe theo từng lane, RFU và no-op.
- Các điều kiện lỗi E1–E5, không commit giao dịch lỗi.
- TX command một chu kỳ và `tx_launch_pending`.
- RX data/status, overrun, read side-effect và race cùng chu kỳ.
- IRQ đăng ký một tầng FF, độ trễ xác định.
- Soft reset hai chu kỳ, ưu tiên cao nhất.
- Reset cứng và giá trị reset của register/output.

### 1.2. Ngoài phạm vi

- Độ chính xác baud, parity sampling, start/stop-bit sampling của `uart_rx`.
- Serializer timing và waveform TX của `uart_tx`.
- Tính toán fractional baud trong `baud_gen`.
- CDC giữa `pclk` và clock khác (nếu top-level có).
- Tính đúng đắn điện học/timing pad của `rts_n`, `irq`.

Các khối ngoài phạm vi được mô phỏng bằng stub/BFM có hành vi điều khiển được.

### 1.3. Môi trường testbench

| Thành phần | Cấu hình |
|---|---|
| Clock | `pclk=25 MHz`, `T=40 ns` theo đặc tả dự án |
| Reset | `presetn` active-low; assertion/deassertion theo phương án reset đã được chốt |
| APB Master BFM | Tạo SETUP, ACCESS, back-to-back; không đổi control/address giữa SETUP và ACCESS |
| UART TX BFM | Điều khiển `tx_done`; phản hồi start bằng cách hạ `tx_done=0`, sau đó hoàn tất và đưa lên 1 |
| UART RX BFM | Phát `rx_valid`, `rx_data_in`, `parity_err_in`, `frame_err_in`, `rx_busy` |
| Scoreboard | Mô hình tham chiếu 7 thanh ghi, cờ RX, pending, IRQ và soft reset |
| Monitor | Ghi transaction APB, trạng thái trước/sau cạnh clock, xung `start_tx`, `soft_rst`, `irq` |
| Assertions | APB protocol, pulse width, no-commit-on-error, reset priority, RX race |

### 1.4. Quy ước lấy mẫu

- Dữ liệu APB được kiểm tra trong ACCESS trước cạnh clock kết thúc giao dịch.
- Side-effect tuần tự được kiểm tra sau cạnh `posedge pclk` và sau vùng cập nhật NBA (ví dụ clocking block input skew phù hợp hoặc sample ở vùng Observed/Reactive).
- `start_tx`/`soft_rst` được đo theo số chu kỳ clock mà tín hiệu ở mức 1, không đo bằng delay tuyệt đối tùy ý.
- `irq` được kiểm tra theo chu kỳ: nếu `irq_comb` thay đổi do trạng thái/IER cập nhật tại cạnh N, FF `irq` phản ánh giá trị tương ứng ở cạnh tiếp theo theo định nghĩa RTL đã chốt. Scoreboard phải dùng cùng quy ước old-state/new-state với RTL.

---

## 2. Mô hình tham chiếu và quy tắc chung

### 2.1. Register map cần kiểm tra

| Offset | Register | Reset | Read expectation |
|---:|---|---:|---|
| `0x000` | `TXDATA` | `0x0000_0000` | `[7:0]` là dữ liệu TX; `[31:8]=0` |
| `0x004` | `RXDATA` | `0x0000_0000` | `[7:0]` là byte RX; `[31:8]=0`; read có side-effect |
| `0x008` | `CFG` | `0x0000_0000` | Chỉ `[6:0]` có nghĩa |
| `0x00C` | `CTRL` | `0x0000_0000` | Luôn đọc 0 |
| `0x010` | `STAT` | `0x0000_0001` | Trạng thái động; `[31:8]=0` |
| `0x014` | `BAUD` | `0x0000_900D` | `div_int=0x00D`, `div_frac=9` |
| `0x018` | `IER` | `0x0000_0000` | Chỉ `[2:0]` có nghĩa |

### 2.2. Quy tắc commit

Một write chỉ được cập nhật nếu:
`apb_access && pwrite && !pslverr && !soft_rst_active`.

Mọi write có `pslverr=1` phải không gây:
- Thay đổi bất kỳ thanh ghi nào.
- Xung `start_tx`.
- Xóa/đặt cờ RX do side-effect APB.
- Thay đổi `tx_launch_pending`, trừ các cập nhật độc lập do handshake TX đã được xác định.

### 2.3. Quy tắc RX

- `rx_valid && !rx_done`: lưu byte mới, chốt parity/frame error, set `rx_done`.
- `rx_valid && rx_done`: giữ byte cũ và lỗi cũ, set `overrun`, bỏ byte mới.
- Đọc RXDATA hợp lệ: clear `rx_done`, `parity_err`, `frame_err`, `overrun`.
- Đọc RXDATA đồng thời `rx_valid`: CPU đọc byte cũ; tại cạnh clock lưu byte mới, `rx_done=1`, lỗi theo byte mới, `overrun=0`.
- `soft_rst` đang active có ưu tiên trên APB và sự kiện RX; cờ/data được giữ ở giá trị reset trong thời gian reset.

### 2.4. Quy tắc IRQ

`irq_comb = (tx_done_ie & tx_done) | (rx_done_ie & rx_done) | (err_ie & (parity_err | frame_err | overrun))`.

`irq` là bản đăng ký của `irq_comb` qua một FF. Không yêu cầu `irq` đổi tổ hợp ngay cùng chu kỳ cờ thay đổi; kiểm tra chính xác độ trễ theo cạnh clock.

### 2.5. Quy tắc soft reset

- Ghi `CTRL.soft_rst` bằng `pstrb[1] && pwdata[8]` yêu cầu reset mềm.
- `soft_rst` active đúng hai chu kỳ `pclk`.
- Reset mềm ưu tiên hơn `start_tx`, E3, RX event và các cập nhật APB thông thường.
- Trong thời gian reset mềm: `pready=1`; giao dịch write thông thường bị bỏ qua; không phát `pslverr` do reset; các thanh ghi/cờ ở trạng thái reset.
- Sau khi reset kết thúc, peripheral nhận giao dịch mới bình thường.

---

## 3. Testcases chi tiết

**Tổng số testcase: 53.** Số lượng tăng so với bản đầu vào vì các tình huống trước đây gộp chung đã được tách thành testcase độc lập để dễ trace, debug và đo coverage. Mỗi testcase phải ghi log transaction, kết quả scoreboard và assertion failures. Các test có sub-case phải được report riêng trong regression.

### Nhóm A — Reset, register map và APB protocol

| ID | Mục tiêu | Stimulus | PASS criteria |
|---|---|---|---|
| `TC_APB_01` | Reset cứng và giá trị mặc định | Assert `presetn=0`; giữ tối thiểu 3 chu kỳ; deassert theo phương án đã chốt; không truy cập bus | Sau reset: TXDATA/RXDATA/CFG/IER=0; CTRL read=0; STAT=`1`; BAUD=`0x900D`; `tx_data=0`, `start_tx=0`, `soft_rst=0`, cờ RX=0, `irq=0`, `pready=1`; `rts_n=0` khi `rx_dis=0` và `rx_done=0` |
| `TC_APB_02` | Đọc tuần tự 7 thanh ghi | Read lần lượt `0x000..0x018` theo register map | Không lỗi; dữ liệu khớp reset values; CTRL trả 0; STAT phản ánh `tx_done=1` và các trạng thái khác reset |
| `TC_APB_03` | RFU read-zero | Đọc từng thanh ghi sau reset; sau đó ghi các giá trị có bit RFU=1 vào các lane/field có thể ghi và đọc lại | RFU luôn đọc 0; RFU không làm thay đổi field hợp lệ; không phát sinh side-effect ngoài định nghĩa |
| `TC_APB_04` | Timing SETUP/ACCESS/IDLE | Thực hiện read hợp lệ, write hợp lệ, read địa chỉ lỗi; quan sát từng pha | `pready=1` mọi chu kỳ; `pslverr=0` ngoài ACCESS; `prdata=0` ngoài ACCESS theo V2.0; trong ACCESS `prdata/pslverr` đúng; commit chỉ tại cạnh kết thúc ACCESS |
| `TC_APB_05` | Back-to-back APB transfers | Thực hiện write rồi read; tiếp tục read/write liên tiếp, không thêm IDLE cycle | Mỗi transfer có SETUP và ACCESS đúng; địa chỉ/control ổn định qua SETUP→ACCESS; không lặp commit; kết quả từng transfer đúng |
| `TC_APB_06` | Address/control stability | Thử BFM chuẩn và negative protocol test thay đổi `paddr`, `pwrite`, `pwdata`, `pstrb` trong ACCESS | BFM chuẩn không vi phạm; protocol checker phát hiện vi phạm ở negative test. Không dùng hành vi DUT sau vi phạm master làm tiêu chí chức năng nếu spec không định nghĩa |

### Nhóm B — Byte strobe và register update

| ID | Mục tiêu | Stimulus | PASS criteria |
|---|---|---|---|
| `TC_APB_07` | TXDATA lane 0 và RFU lanes | Ghi TXDATA với `pstrb=0001`, sau đó `1110`, sau đó `1111` khi TX available | Chỉ lane 0 cập nhật `[7:0]`; lane 1–3 không đổi field; RFU read 0 |
| `TC_APB_08` | CFG lane 0 | Ghi các mẫu cấu hình `0x7F`, `0x55`, rồi ghi `pstrb=1110` | Lane 0 cập nhật đủ `[6:0]`; strobe không chứa lane 0 không đổi CFG; RFU `[31:7]` đọc 0 |
| `TC_APB_09` | BAUD lane 0 | Từ reset `0x900D`, ghi lane 0 = `0x34` (`pstrb=0001`) | BAUD=`0x9034`; byte lane 1 giữ nguyên |
| `TC_APB_10` | BAUD lane 1 | Từ BAUD=`0x9034`, ghi lane 1=`0xA1` (`pstrb=0010`) | BAUD=`0xA134`; `div_int=0x134`, `div_frac=0xA` |
| `TC_APB_11` | BAUD RFU lanes | Ghi `pstrb=1100`, `pwdata=0xFFFF_0000` | BAUD không đổi, không lỗi |
| `TC_APB_12` | IER lane 0 và RFU | Ghi IER lane 0=`0x07`, sau đó strobe lane 1–3 | IER `[2:0]=111`; lane RFU không ảnh hưởng |
| `TC_APB_13` | No-op `pstrb=0` trên RW | Ghi TXDATA/CFG/BAUD/IER với `pstrb=0000`, kể cả khi TX/RX busy | Không đổi register; không xung `start_tx`; không E3/E4/E5 |
| `TC_APB_14` | No-op chỉ strobe RFU | Ghi TXDATA/CFG/BAUD/IER với strobe chỉ ở lane không chứa field hợp lệ | Không đổi register; không lỗi theo quy tắc no-op V2.0 |
| `TC_APB_15` | Write vào RO với `pstrb=0` và nonzero | Write RXDATA/STAT lần lượt với `pstrb=0000`, `0001`, `1111` | Tất cả write transaction vào RXDATA/STAT báo E2; không thay đổi data/status |

### Nhóm C — Decode địa chỉ và E1–E5

| ID | Mục tiêu | Stimulus | PASS criteria |
|---|---|---|---|
| `TC_APB_16` | E1 địa chỉ ngoài map | Read/write `0x01C`, `0x020`, `0x040`, `0x100`, `0xFFC` | ACCESS: `pslverr=1`; read `prdata=0`; write không commit |
| `TC_APB_17` | E1 địa chỉ unaligned | Read/write `0x001`, `0x002`, `0x003`, `0x005`, `0x00E`, `0x015` | ACCESS: `pslverr=1`; read 0; không side-effect |
| `TC_APB_18` | E2 ghi RXDATA/STAT | Write RXDATA và STAT với các pattern strobe `0`, `1`, `F` | `pslverr=1` trong mọi trường hợp; không đổi RXDATA/cờ/STAT |
| `TC_APB_19` | E3 ghi TXDATA khi `tx_done=0` | Đặt `tx_done=0`; ghi TXDATA lane 0 | `pslverr=1`; TXDATA giữ nguyên; không start pulse |
| `TC_APB_20` | E3 ghi TXDATA khi pending | Chấp nhận một start; giữ `tx_done=1` và `tx_launch_pending=1`; ghi TXDATA lane 0 | `pslverr=1`; TXDATA giữ nguyên |
| `TC_APB_21` | E3 CTRL start khi TX busy | `tx_done=0`; ghi `CTRL.start_tx=1` | `pslverr=1`; `start_tx=0`; pending không bị set bởi giao dịch lỗi |
| `TC_APB_22` | E3 CTRL start khi pending | Sau start đầu tiên, trước khi `tx_done` xuống 0, gửi start thứ hai qua back-to-back APB | Giao dịch thứ hai báo E3; không có xung start thứ hai |
| `TC_APB_23` | E4 CFG khi TX/RX busy | Subcase A: `tx_done=0`; Subcase B: `rx_busy=1`; ghi CFG lane 0 | Mỗi subcase báo E4; CFG giữ nguyên |
| `TC_APB_24` | E4 BAUD khi TX/RX busy | Subcase A: TX busy; B: RX busy; ghi lane 0 hoặc lane 1 | E4; BAUD giữ nguyên toàn bộ |
| `TC_APB_25` | E4 BAUD khi `tx_launch_pending` | Sau start được nhận, giữ pending=1; ghi BAUD lane 0/1 khi `tx_done` vẫn high | Theo điều kiện TX available V2.0: không chấp nhận update khi pending; lỗi E4 hoặc lỗi theo biểu thức RTL đã phê duyệt phải được thống nhất trước release |
| `TC_APB_26` | E5 BAUD div_int bằng 0 sau merge | Từ reset `0x900D`, ghi lane 0=`0x00` trong khi lane 1 cũ có high nibble div_int=0; sau đó thử vector ghi đồng thời hai lane tạo div_int=0 | `pslverr=1`; BAUD giữ nguyên giá trị hợp lệ trước giao dịch; không cập nhật một phần |
| `TC_APB_27` | E5 merge không tạo nhầm lỗi | Từ `0x900D`, ghi lane 1=`0x10` hoặc một giá trị giữ `div_int != 0`; thử ghi lane 0/1 riêng lẻ với divisor hợp lệ | Không E5; các lane được strobe cập nhật, lane không strobe giữ nguyên |
| `TC_APB_28` | Multi-error E4 + E5 | Đặt TX/RX busy; ghi BAUD với lane tác động và giá trị sau merge làm `div_int=0` | `pslverr=1`; BAUD không đổi; không giả định thứ tự ưu tiên hay mã lỗi riêng; coverage ghi nhận đồng thời E4/E5 |

**Lưu ý TC_APB_25:** Đặc tả V2.0 mô tả `tx_available` có xét `tx_launch_pending`; E4 trong bảng lỗi cần được thống nhất nếu implementation dùng cùng guard cho CFG/BAUD. Nếu nhóm RTL giữ E4 chỉ dựa trên `tx_done`/`rx_busy`, testcase này phải được chuyển thành assertion/decision test sau khi chốt spec, không tự ép một diễn giải.

### Nhóm D — TX command, pending và disable

| ID | Mục tiêu | Stimulus | PASS criteria |
|---|---|---|---|
| `TC_APB_29` | TX happy path và pulse width | Ghi TXDATA=`0xA5`; ghi CTRL.start; theo dõi ít nhất 4 chu kỳ | `tx_data=0xA5`; `start_tx` lên đúng 1 chu kỳ rồi về 0; pending được set |
| `TC_APB_30` | Pending giữ trong cửa sổ `tx_done` còn high | Start hợp lệ; giữ `tx_done=1` thêm nhiều chu kỳ; gửi lệnh start thứ hai | Pending vẫn 1; lệnh thứ hai không phát và báo E3 |
| `TC_APB_31` | Pending clear khi TX nhận lệnh | Sau start, kéo `tx_done` xuống 0 theo handshake BFM | `tx_launch_pending` clear đúng quy tắc; không tạo start pulse ngoài ý muốn |
| `TC_APB_32` | Gửi byte tiếp theo sau hoàn tất | Sau pending clear, mô phỏng TX hoàn tất (`tx_done=1`); ghi TXDATA mới và CTRL.start | Giao dịch mới được chấp nhận; phát đúng một pulse mới |
| `TC_APB_33` | `tx_dis` khóa phát | Set CFG.tx_dis=1 khi UART rảnh; ghi CTRL.start | Không có `start_tx`; TXDATA không tự phát. Kết quả `pslverr` là TBC theo quyết định chủ sở hữu; test phải report riêng và không gate release trước khi chốt |
| `TC_APB_34` | Start=0 và strobe không hiệu lực | Ghi CTRL với `pwdata[0]=0`, hoặc `pstrb[0]=0`; kiểm tra riêng soft_rst bit không set | Không phát `start_tx`; không set pending; không lỗi E3 |
| `TC_APB_35` | Reset pending | Set pending bằng start; kích soft reset | `tx_launch_pending=0`, `start_tx=0`; sau reset, khi `tx_done` reset/ready, lệnh mới hoạt động bình thường |

### Nhóm E — RX data, cờ trạng thái và race

| ID | Mục tiêu | Stimulus | PASS criteria |
|---|---|---|---|
| `TC_APB_36` | RX nhận byte khi buffer rỗng | `rx_done=0`; pulse `rx_valid` với byte `0x5A`, không lỗi | RXDATA=`0x5A`; `rx_done=1`; parity/frame/overrun=0; `rts_n=1` nếu `rx_dis=0` |
| `TC_APB_37` | RX latch lỗi parity/frame | `rx_valid=1`, byte xác định, parity_err_in=1 hoặc frame_err_in=1 | Byte và cờ lỗi tương ứng được chốt; STAT phản ánh đúng |
| `TC_APB_38` | Overrun giữ byte cũ | Nạp byte cũ `0x5A`; khi `rx_done=1`, gửi byte mới `0xFF` | RXDATA vẫn `0x5A`; cờ lỗi cũ giữ nguyên; `overrun=1`; `rx_done=1` |
| `TC_APB_39` | Read RXDATA clear 4 cờ | Set rx_done/parity_err/frame_err/overrun; đọc RXDATA hợp lệ | ACCESS trả byte trước clear; sau cạnh hoàn tất, cả 4 cờ bằng 0; RXDATA không bị xóa; `rts_n` hạ nếu `rx_dis=0` |
| `TC_APB_40` | Race read RXDATA và `rx_valid` | Buffer chứa byte cũ; thực hiện read RXDATA, đồng thời pulse `rx_valid` với byte mới đúng cạnh kết thúc ACCESS | `prdata` trong ACCESS là byte cũ; sau cạnh clock RXDATA là byte mới; `rx_done=1`; lỗi theo byte mới; `overrun=0` |
| `TC_APB_41` | `rx_valid` khi buffer rỗng và read không xảy ra | Đặt rx_done=0; pulse rx_valid ở cùng chu kỳ với giao dịch APB không liên quan | Byte mới được lưu; cờ RX set; giao dịch APB khác hoàn tất bình thường |
| `TC_APB_42` | `rts_n` theo `rx_dis` và `rx_done` | Thử đủ 4 tổ hợp (`rx_dis`, `rx_done`) | `rts_n == rx_dis | rx_done` ở mọi tổ hợp |
| `TC_APB_43` | RX event trong soft reset | Khi soft_rst active, phát `rx_valid=1` | Reset ưu tiên: RXDATA/cờ RX ở trạng thái reset; event không được lưu lại |

### Nhóm F — IRQ và soft reset

| ID | Mục tiêu | Stimulus | PASS criteria |
|---|---|---|---|
| `TC_APB_44` | IRQ từng nguồn độc lập | Enable từng bit IER; lần lượt tạo `tx_done`, `rx_done`, parity/frame/overrun | IRQ phản ánh OR logic qua một FF; mỗi nguồn chỉ tác động khi IE tương ứng bật |
| `TC_APB_45` | IRQ nhiều nguồn đồng thời | Enable nhiều IE; đồng thời assert hai hoặc ba nguồn | `irq` vẫn chỉ là một mức active; deassert một nguồn không hạ IRQ nếu nguồn khác còn active |
| `TC_APB_46` | IRQ disable và clear | Disable IER; clear RX flags bằng read RXDATA; quan sát IRQ | IRQ hạ theo độ trễ một FF; không có phản ứng tổ hợp tức thời |
| `TC_APB_47` | IRQ latency assert/deassert | Tạo thay đổi `irq_comb` tại cạnh N; quan sát các cạnh N, N+1, N+2 | `irq` đổi đúng độ trễ một chu kỳ theo định nghĩa FF; không kéo dài ngoài một chu kỳ thêm |
| `TC_APB_48` | Soft reset pulse width và reset values | Set các thanh ghi/cờ khác 0; ghi CTRL.soft_rst | `soft_rst` active đúng 2 chu kỳ; start bị hủy; thanh ghi về reset values; pending=0; IRQ=0 theo reset |
| `TC_APB_49` | Soft reset ưu tiên E3 và start | Khi TX busy/pending, ghi đồng thời `soft_rst=1` và `start_tx=1` trong CTRL | Không E3; reset được chấp nhận; không có start pulse |
| `TC_APB_50` | APB write trong thời gian soft reset | Trong hai chu kỳ soft_rst active, thử write TXDATA/CFG/BAUD/IER/CTRL thường | `pready=1`; write thường bị bỏ qua; không có `pslverr` do reset; register vẫn reset |
| `TC_APB_51` | Soft reset ưu tiên RX read/rx_valid | Cùng chu kỳ reset, thử đọc RXDATA và tạo rx_valid | Reset ưu tiên; không giữ byte/cờ mới; hành vi `prdata` theo quy ước đọc trong reset đã chốt |
| `TC_APB_52` | Soft reset hoàn tất và phục hồi | Sau đủ 2 chu kỳ reset, phát giao dịch hợp lệ và RX event mới | Peripheral nhận giao dịch/event mới; không còn pending; baud trở về `0x900D`; các cờ ban đầu |
| `TC_APB_53` | Soft reset không bị kéo dài/retrigger ngoài ý muốn | Ghi soft_rst một lần; trong active period thử ghi thêm soft_rst | Xung reset đầu tiên đúng 2 chu kỳ; không kéo dài ngoài quy định. Cách xử lý yêu cầu reset thứ hai trong active period cần TBC nếu spec chưa quy định |

> **Ghi chú số lượng:** Danh sách đánh số liên tục tới `TC_APB_53` vì V2.0 tách các tình huống trước đây gộp trong một testcase. Nếu dự án cần giới hạn 36 test sequence, có thể nhóm các testcase cùng nhóm thành subcase; không được bỏ các scenario bắt buộc chỉ để giữ con số 28.

---

## 4. Assertions / Protocol checks đề xuất

Các assertion dưới đây là pseudocode SVA. Cần điều chỉnh tên internal signal và sampling region theo RTL thực tế.

### 4.1. APB protocol

```systemverilog
// PREADY luôn high
assert property (@(posedge pclk) pready == 1'b1);

// PSLVERR không có hiệu lực ngoài ACCESS
assert property (@(posedge pclk)
  !(psel && penable) |-> !pslverr);

// PRDATA bằng 0 ngoài ACCESS theo quy ước V2.0
assert property (@(posedge pclk)
  !(psel && penable) |-> (prdata == 32'h0));

// Khi SETUP tiếp theo ACCESS, control/address phải ổn định.
// Dùng $stable trong ACCESS so với SETUP đã được monitor lưu.
```

### 4.2. Commit và lỗi

```systemverilog
// Giao dịch write lỗi không được tạo start pulse
assert property (@(posedge pclk)
  (psel && penable && pwrite && pslverr) |=> !start_tx);

// Start pulse không kéo dài hai chu kỳ liên tiếp
assert property (@(posedge pclk)
  start_tx |=> !start_tx);

// Không commit register khi write lỗi
// So sánh register snapshot trước/sau, loại trừ cập nhật độc lập từ RX/TX.
```

### 4.3. RX

```systemverilog
// Overrun không được ghi đè byte cũ khi buffer đang đầy
// Nếu rx_done=1 và rx_valid=1, RXDATA giữ nguyên trừ trường hợp
// đọc RXDATA đồng thời rx_valid theo priority rule.
```

### 4.4. Reset mềm

```systemverilog
// Soft reset active đúng hai chu kỳ.
// Mẫu assertion cần dùng counter/reference model để tránh sai lệch
// do thời điểm phát soft_rst là registered hay combinational.

// Trong reset active, không được phát start_tx.
assert property (@(posedge pclk)
  soft_rst |-> !start_tx);
```

### 4.5. IRQ

```systemverilog
// irq phải là phiên bản đăng ký của irq_comb.
// assert property (@(posedge pclk) irq == $past(irq_comb));
// Điều chỉnh reset-disable và quy ước old/new state theo RTL.
```

Không dùng assertion trên như mã RTL copy-paste nếu `irq_comb` và cờ được cập nhật cùng một always block nonblocking; scoreboard phải mô phỏng đúng giá trị RHS trước cạnh clock.

---

## 5. Functional coverage plan

### 5.1. Coverpoints tối thiểu

| Coverage item | Bin/giá trị cần cover |
|---|---|
| `paddr` | 7 địa chỉ hợp lệ; địa chỉ ngoài map; unaligned |
| `pwrite` | Read, write |
| `pstrb` | `0000`, từng lane đơn, lane 0+1, RFU-only, `1111` |
| `pslverr` | No error, E1, E2, E3, E4, E5, multi-condition |
| TX state | `tx_done=0/1`, pending=0/1, `tx_dis=0/1` |
| RX state | `rx_busy=0/1`, `rx_done=0/1`, `rx_valid=0/1` |
| RX errors | parity, frame, overrun từng loại và kết hợp |
| RX access race | read RXDATA không race; read + rx_valid |
| IRQ | từng IE riêng, nhiều IE, không IE, assert/deassert |
| Soft reset | request, active cycle 1, active cycle 2, released |
| APB sequencing | IDLE, SETUP, ACCESS, back-to-back |
| BAUD merge | lane0-only, lane1-only, both lanes, RFU-only, result zero/nonzero |

### 5.2. Cross coverage bắt buộc

- `paddr × pwrite × pstrb × pslverr`.
- `TX state (tx_done, tx_launch_pending, tx_dis) × TXDATA/CTRL write`.
- `TX/RX busy × CFG/BAUD write`.
- `BAUD strobe × new_div_int_zero/nonzero × busy`.
- `rx_done × rx_valid × read_RXDATA`.
- `parity_err/frame_err/overrun × IER.err_ie`.
- `soft_rst_active × APB operation × rx_valid`.
- `IER enable × irq source combination`.

### 5.3. Coverage closure

- Mọi địa chỉ hợp lệ phải được read và write phù hợp quyền truy cập.
- Mọi mã lỗi E1–E5 phải được hit ít nhất một lần.
- Phải hit `pstrb=0`, RFU-only và từng lane hợp lệ.
- Phải hit pending window (`tx_done=1 && tx_launch_pending=1`).
- Phải hit RX overrun và read/rx_valid race.
- Phải hit từng nguồn IRQ, nhiều nguồn IRQ đồng thời, assert/deassert.
- Phải hit soft reset với TX busy, RX event và APB write trong reset.
- Các bin TBC phải được report riêng, không tính vào coverage closure chính thức trước khi chốt spec.

---

## 6. Scoreboard và kiểm tra tự động

### 6.1. Reference model

Scoreboard duy trì:
- `txdata_ref`, `rxdata_ref`, `cfg_ref`, `baud_ref`, `ier_ref`.
- `rx_done_ref`, `parity_err_ref`, `frame_err_ref`, `overrun_ref`.
- `tx_launch_pending_ref`.
- `soft_rst_count_ref`.
- `irq_ref` theo một chu kỳ đăng ký.

### 6.2. Thứ tự cập nhật model tại mỗi cạnh clock

Thứ tự khuyến nghị để phản ánh đặc tả:
1. Nếu reset cứng active: reset toàn bộ model.
2. Else nếu soft reset đang active: duy trì trạng thái reset; bỏ qua write thường và RX event.
3. Else nếu giao dịch CTRL soft reset được chấp nhận: bắt đầu reset mềm, ưu tiên trên start và RX event cùng cạnh.
4. Else xử lý APB read/write hợp lệ, bao gồm read side-effect RXDATA.
5. Xử lý `rx_valid`; nếu cùng cạnh read RXDATA, nhận byte mới ưu tiên hơn clear.
6. Cập nhật `tx_launch_pending` theo handshake `tx_done`.
7. Tính `irq_comb` từ trạng thái/IER theo quy ước RTL, rồi cập nhật `irq` qua FF.

**Quan trọng:** thứ tự trên là mô hình hóa đề xuất từ các quy tắc ưu tiên. Nếu RTL dùng một quy tắc đồng bộ khác đã được chủ sở hữu phê duyệt, scoreboard phải bám theo đặc tả đã chốt, không tự ép thứ tự này.

### 6.3. Snapshot cho giao dịch lỗi

Trước mỗi write có khả năng lỗi, lưu snapshot các thanh ghi/cờ. Sau cạnh hoàn tất ACCESS, so sánh:
- Register bị truy cập không đổi.
- Các register không liên quan không đổi.
- Không có `start_tx` pulse nếu lệnh bị từ chối.
- Không có side-effect read-clear.
- Các cập nhật độc lập từ hardware (`rx_valid`, `tx_done`) phải được mask/kiểm tra riêng để không báo false failure.

---

## 7. Regression, random và stress tests

Sau directed tests, chạy thêm:

1. **Constrained-random APB:** random địa chỉ hợp lệ/không hợp lệ, read/write, strobe, dữ liệu; giữ protocol APB hợp lệ.
2. **Random busy-state:** random `tx_done`, `rx_busy`, pending theo handshake hợp lệ; không tạo tổ hợp phi vật lý nếu BFM không cho phép.
3. **Random RX events:** random byte và parity/frame error, có kiểm soát `rx_done` để cover empty/full/overrun.
4. **Random APB/RX concurrency:** tạo read RXDATA trùng `rx_valid`, write register khác trùng RX event, soft reset trùng RX event.
5. **Long back-to-back:** hàng trăm giao dịch liên tục, kiểm tra không duplicate commit và không mất transaction.
6. **Reset stress:** assert reset cứng trong IDLE/SETUP/ACCESS; reset mềm khi TX busy, RX busy, pending và IRQ active. Hành vi reset cứng giữa transfer cần xác nhận theo system reset contract.
7. **Seed reproducibility:** log seed, transaction trace, register snapshot và waveform khi fail.

---

## 8. Ma trận traceability

| Requirement | Testcases |
|---|---|
| Reset values / reset outputs | TC_APB_01, 02, 35, 48, 52 |
| APB SETUP/ACCESS/zero wait | TC_APB_04, 05, 06 |
| Address decode / alignment | TC_APB_16, 17 |
| Register map / RFU | TC_APB_02, 03 |
| Byte strobe / no-op | TC_APB_07–14 |
| E1 | TC_APB_16, 17 |
| E2 | TC_APB_15, 18 |
| E3 | TC_APB_19–22 |
| E4 | TC_APB_23–25, 28 |
| E5 | TC_APB_26–28 |
| TX pulse / pending | TC_APB_29–32, 35 |
| TX disable | TC_APB_33 |
| CTRL no-op | TC_APB_34 |
| RX latch / error / overrun | TC_APB_36–38 |
| RX read clear / race | TC_APB_39, 40 |
| RX event concurrency / RTS | TC_APB_41–43 |
| IRQ | TC_APB_44–47 |
| Soft reset | TC_APB_48–53 |

---

## 9. Tiêu chí PASS/FAIL và Exit Criteria

### 9.1. PASS cho từng testcase

Một testcase PASS khi:
- Stimulus hoàn tất đúng protocol.
- Mọi expected value khớp DUT.
- Không có assertion failure.
- Không có unexpected X/Z trên output được kiểm tra.
- Scoreboard không phát hiện mismatch.
- Test không kết thúc do timeout.

### 9.2. Regression exit criteria

Chỉ đề xuất đóng regression khi:
1. Tất cả directed test bắt buộc đã PASS.
2. E1–E5 đều được cover.
3. Các tình huống pending, overrun, RX race, IRQ latency và soft reset priority đều được cover.
4. Functional coverage đạt 100% các bin bắt buộc đã phê duyệt; TBC được tách riêng.
5. Không còn assertion failure.
6. Không còn mismatch scoreboard.
7. Random regression chạy đủ số seed/số giao dịch do dự án quy định; lưu lại seed và log.
8. Các điểm TBC có owner, quyết định và ngày phê duyệt trước khi freeze RTL.

### 9.3. Severity

- **FAIL:** sai register value, sai pslverr, commit khi lỗi, pulse sai độ rộng, sai RX race, reset sai độ rộng/ưu tiên, IRQ sai độ trễ.
- **BLOCKED/TBC:** kết quả phụ thuộc quyết định chưa chốt như `tx_dis` + `pslverr`, reset cứng async/sync, retrigger soft reset.
- **WARNING:** coverage bin chưa hit hoặc random chưa đủ; không được báo regression PASS nếu thiếu bin bắt buộc.

---

## 10. Bảng Quyết định Thiết kế đã Đóng băng Hoàn toàn (Đã giải quyết 10/10 TBC)

| ID | Vấn đề kỹ thuật | Quyết định đóng băng trong RTL & DV | Trạng thái |
|---|---|---|:---:|
| TBC01 | Reset cứng assertion/deassertion chính thức là async hay sync? | Sử dụng **Asynchronous assertion** (`negedge presetn`), Synchronous deassertion tại cấp hệ thống. Đồng bộ với toàn bộ các khối con `uart_tx`, `uart_rx`, `baud_gen`. | **FROZEN** |
| TBC02 | `tx_dis=1` nhưng phần mềm ghi `CTRL.start_tx=1`: `pslverr=0` no-op hay báo lỗi? | Coi là lệnh bị khóa (**No-op**): Không phát xung `start_tx`, không báo lỗi APB nếu `tx_done=1` (`pslverr=0`), không tự ý gán thêm mã lỗi mới ngoài E1–E5. | **FROZEN** |
| TBC03 | `tx_launch_pending` clear khi `tx_done` xuống 0 có đảm bảo ở mọi implementation không? | Đã kiểm chứng: `uart_tx` luôn kéo `tx_done=0` khi nhận xung `start_tx`. Trong `apb_regs`, `tx_launch_pending` clear khi `!tx_done`. | **FROZEN** |
| TBC04 | Khi `tx_launch_pending=1`, write CFG/BAUD bị E4 hay chỉ bị cấm theo điều kiện khác? | Báo lỗi **E4** vì bộ phát đang trong quá trình khởi động (kênh phát sắp bận). | **FROZEN** |
| TBC05 | Read APB trong 2 chu kỳ soft reset trả giá trị reset hay bị coi là read bình thường? | `pready=1`, trả về giá trị reset của thanh ghi tương ứng, không sinh side-effect. | **FROZEN** |
| TBC06 | Ghi `soft_rst` lần nữa khi reset đang active có kéo dài/retrigger reset không? | Nạp lại bộ đếm `soft_rst_cnt <= 2'd2` để đảm bảo chu kỳ reset tiếp diễn đầy đủ. | **FROZEN** |
| TBC07 | `soft_rst` bắt đầu ngay tại cạnh chấp nhận lệnh hay sau cạnh đó? | Tín hiệu `soft_rst` tích cực trong **đúng 2 chu kỳ clock $pclk$** kể từ chu kỳ kế tiếp sau cạnh chấp nhận lệnh ghi `CTRL`. | **FROZEN** |
| TBC08 | IRQ register lấy `irq_comb` từ trạng thái trước cạnh hay sau cạnh? | `irq` đăng ký qua 1 tầng Flip-Flop, nhận giá trị `irq_comb` trễ đúng 1 chu kỳ $pclk$ ($\le 2$ chu kỳ theo spec). | **FROZEN** |
| TBC09 | Khi reset mềm và IRQ source cùng xảy ra, IRQ bị clear thế nào? | Trong thời gian `soft_rst_active`, `irq` bị ép về `1'b0` ngay lập tức. | **FROZEN** |
| TBC10 | APB write trong reset active bị bỏ qua hoàn toàn hay giao dịch CTRL soft reset có thể được nhận lại? | Giao dịch write thông thường bị bỏ qua (không commit); giao dịch `soft_rst` có thể nạp lại bộ đếm. | **FROZEN** |

---

## 11. Checklist trước khi chạy DV

- [ ] RTL port list khớp đặc tả `apb_regs_v2.md`.
- [ ] Internal visibility cho `tx_launch_pending` có phương án: bind assertion, expose debug hoặc kiểm tra gián tiếp.
- [ ] APB BFM tuân thủ SETUP/ACCESS và back-to-back.
- [ ] UART TX BFM phản hồi `start_tx` đúng handshake.
- [ ] UART RX BFM tạo được đồng thời `rx_valid` với APB read.
- [ ] Scoreboard dùng cùng thứ tự ưu tiên đã chốt.
- [ ] Clocking block tránh race giữa driver/monitor/DUT NBA.
- [ ] Tất cả TBC đã được ghi nhận owner và disposition.
- [ ] Regression log lưu seed, testcase, transaction history và waveform khi fail.

---

## 12. Kết luận

DV Plan V2.0 chuyển kế hoạch từ danh sách testcases định tính sang kế hoạch có thể triển khai và đo coverage. Các sửa đổi quan trọng nhất là:
- Sửa testcase E5 và multi-error để stimulus thực sự tạo điều kiện lỗi được mô tả.
- Kiểm tra `tx_launch_pending` cả trên TXDATA và CTRL.
- Định nghĩa rõ sampling tại ACCESS và cạnh clock cho RX race.
- Tách độ trễ IRQ một FF khỏi phản ứng tổ hợp.
- Kiểm tra soft reset trong toàn bộ khoảng active, không chỉ tại giao dịch kích hoạt.
- Bổ sung assertions, scoreboard, cross coverage và exit criteria.
- Đánh dấu các điểm chưa được đặc tả xác định là TBC thay vì tự chọn một hành vi.

**Không được tuyên bố DV sign-off chỉ dựa trên việc 28/36/53 testcase PASS.** Sign-off cần đồng thời thỏa mãn traceability, assertion, scoreboard, coverage closure và phê duyệt toàn bộ TBC.
