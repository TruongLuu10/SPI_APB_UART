# KẾ HOẠCH KIỂM CHỨNG THIẾT KẾ (DV PLAN) — PHIÊN BẢN v2.2
## KHỐI UART TX & UART RX

> **Tài liệu tham chiếu:** Đặc tả kỹ thuật [**`uart_tx_rx/uart_tx_rx_spec_v2.md`**](file:///e:/Lab_EDABK/TKS_slide/APB_UART_FINAL/uart_tx_rx/uart_tx_rx_spec_v2.md) và tài liệu chuẩn [**`HD-APB-UART-tuong-tac.html`**](file:///e:/Lab_EDABK/TKS_slide/APB_UART_FINAL/HD-APB-UART-tuong-tac.html) (Mục 3, 4, 5, 6, 7, 8).  
> **Cập nhật v2.2:** Phân định rõ cấp độ kiểm chứng (Unit Level vs. Integration Level), chuẩn hóa ranh giới Glitch theo chu kỳ tick thực tế, bổ sung kiểm tra ưu tiên Soft Reset và assertion xung `tx_done` giữa các khung Back-to-Back.

---

## 1. Môi trường & Phân định Cấp độ Kiểm chứng

### 1.1. Cấu hình môi trường Testbench
* **Clock hệ thống (`pclk`):** $25\text{ MHz}$ ($T_{pclk} = 40\text{ ns}$). Mọi Flip-Flop tuần tự chỉ dùng duy nhất clock này.
* **Clock enable (`baud_tick`):** Xung enable rộng đúng 1 chu kỳ $pclk$ từ `baud_gen`. Tuyệt đối không dùng làm clock cho flip-flop.
* **Phân định phạm vi kiểm chứng (Verification Scope):**
  * **Cấp độ Module Đơn lẻ (Unit Level - Khối `uart_tx`, `uart_rx`):** Kiểm chứng FSM, datapath dịch bit, kiểm tra chẵn lẻ, đo độ rộng xung `rx_valid` (1 pclk), lọc nhiễu glitch tại tick 8, dung sai tốc độ $\pm 2.0\%$.
  * **Cấp độ Tích hợp Thanh ghi (Integration Level - `apb_regs` + `uart_tx` + `uart_rx`):** Kiểm chứng bắt tay `rts_n = rx_dis | rx_done`, quản lý hàng đợi `RXDATA`, lỗi `overrun`, đọc xóa 4 cờ và giải quyết tranh chấp (Race Condition) khi CPU đọc trùng thời điểm `rx_valid`.

---

## 2. Kế hoạch Kiểm chứng Khối Phát (`uart_tx`)

| Testcase ID | Chức năng kiểm chứng | Điều kiện kích thích (Stimulus) | Điều kiện dừng kiểm chứng & Tiêu chí Pass/Fail |
| :--- | :--- | :--- | :--- |
| **TC_TX_01**<br>Reset & Mức giữ `tx_done` | Kiểm tra trạng thái mức sau Reset của `tx_done` (bằng 1) và đảm bảo **`tx_done` giữ nguyên mức 1 liên tục** khi ở trạng thái rỗi (tránh lỗi kẹt mức hoặc pulse ảo). | 1. Kéo `presetn = 0` trong 3 chu kỳ `pclk`, `cts_n = 0`, `tx_dis = 0`.<br>2. Nhả `presetn = 1`. Không cấp lệnh phát.<br>3. Giám sát liên tục trong $200\text{ chu kỳ pclk}$. | **Dừng:** Sau $200\text{ chu kỳ pclk}$.<br>**Tiêu chí PASS:**<br>• `tx == 1'b1` trong suốt thời gian rỗi.<br>• `tx_done == 1'b1` **liên tục 100% thời gian**, không bị nhấp nháy hay tự hạ xuống 0. |
| **TC_TX_02**<br>Khung chuẩn 8N1 | Kiểm tra phát khung chuẩn: 1 Start (0), 8 Data (LSB trước), 0 Parity, 1 Stop (1). Đo đủ $16\text{ ticks/bit}$ ($160\text{ ticks}$). | 1. `CFG`: 8-bit, không parity, 1 stop.<br>2. `tx_data = 8'hA5`, `cts_n = 0`.<br>3. Kích xung `start = 1` trong 1 chu kỳ `pclk`. | **Dừng:** Bắt được sườn lên `tx_done: 0 -> 1`.<br>**Tiêu chí PASS:**<br>• `tx_done` hạ xuống 0 khi vào `TX_START`.<br>• Từng bit đo đúng $16\text{ ticks}$; tổng khung đúng $160\text{ ticks}$.<br>• Kết thúc stop bit: `tx_done` lên 1 và giữ nguyên. |
| **TC_TX_03**<br>Che bit cao 5N1 & 6N1 | Kiểm tra che các bit cao khi phát khung ngắn $N=5$ và $N=6$, chỉ truyền đúng $N$ bit thấp. | 1. Cấu hình 5N1: `tx_data = 8'hEF` (chỉ phát `5'h0F`).<br>2. Cấu hình 6N1: `tx_data = 8'hF5` (chỉ phát `6'h35`). | **Dừng:** `tx_done` hoàn tất từng khung.<br>**Tiêu chí PASS:**<br>• Khung 5N1: Dài đúng $7\text{ bit} = 112\text{ ticks}$; các bit `[7:5]` không được xuất hiện.<br>• Khung 6N1: Dài đúng $8\text{ bit} = 128\text{ ticks}$; các bit `[7:6]` không được xuất hiện. |
| **TC_TX_04**<br>Parity Chẵn (7E1 & 5E1) | Kiểm tra tính toán Parity Chẵn (`parity_type = 1`: tổng số bit 1 là chẵn) cho dữ liệu 7-bit và 5-bit. | 1. 7E1: Phát `8'h55` (4 bit 1 $\to$ par=0); phát `8'h53` (3 bit 1 $\to$ par=1).<br>2. 5E1: Phát `8'h0B` (3 bit 1 $\to$ par=1); phát `8'h0F` (4 bit 1 $\to$ par=0). | **Dừng:** Sau khi phát xong 4 khung.<br>**Tiêu chí PASS:**<br>• Bit parity tại vị trí $N+1$ phát ra đúng mức logic tính toán.<br>• Các bit cao của `tx_data` không được tham gia tính parity. |
| **TC_TX_05**<br>Parity Lẻ (8O1 & 6O1) | Kiểm tra tính toán Parity Lẻ (`parity_type = 0`: tổng số bit 1 là lẻ) cho dữ liệu 8-bit và 6-bit. | 1. 8O1: Phát `8'h3C` (4 bit 1 $\to$ par=1); phát `8'h3B` (5 bit 1 $\to$ par=0).<br>2. 6O1: Phát `8'h15` (3 bit 1 $\to$ par=0); phát `8'h14` (2 bit 1 $\to$ par=1). | **Dừng:** Sau khi phát xong các khung.<br>**Tiêu chí PASS:**<br>• Bit parity phát đúng quy tắc `parity_type = 0`. |
| **TC_TX_06**<br>Khung cực đại 8E2 | Kiểm tra khung dài nhất: 8 data + Even Parity + 2 Stop bits ($12\text{ bit} = 192\text{ ticks}$). | Cấu hình 8E2, phát `tx_data = 8'hFF`. | **Dừng:** `tx_done` lên 1.<br>**Tiêu chí PASS:**<br>• Đo chính xác $32\text{ ticks}$ mức cao của 2 stop bit liên tiếp.<br>• `tx_done` chỉ lên 1 sau đúng $192\text{ ticks}$. |
| **TC_TX_07**<br>CTS Chờ & Thời điểm `tx_done` hạ | Kiểm tra cơ chế chờ CTS và **xác nhận thời điểm `tx_done` hạ** theo quyết định triển khai Spec v2.0 (Mục 4.5 & Mục 10 điểm 3). | 1. Đặt `cts_n = 1` (chưa cho phép).<br>2. Kích `start = 1`. Giữ `cts_n = 1` trong $50\text{ ticks}$.<br>3. Kiểm tra `tx_done` trong lúc chờ.<br>4. Kéo `cts_n = 0`. | **Dừng:** Khung phát hoàn tất.<br>**Tiêu chí PASS:**<br>• **Trong $50\text{ ticks}$ chờ CTS (`TX_WAIT_CTS`):** `tx == 1` VÀ `tx_done == 1` (quyết định thiết kế: TX chưa chiếm kênh truyền, không kéo bận giả).<br>• **Ngay chu kỳ clock sau khi `cts_n = 0`:** FSM vào `TX_START`, `tx_done` hạ xuống 0 và bắt đầu phát Start bit. |
| **TC_TX_08**<br>CTS đổi giữa khung | Kiểm tra tính bất biến của khung phát khi CTS đổi mức giữa chừng (Mục 4.4). | Bắt đầu phát byte. Khi đang ở Data bit thứ 3, kéo `cts_n = 1`. | **Dừng:** Khung phát hoàn tất.<br>**Tiêu chí PASS:**<br>• TX không bị treo hoặc dừng, phát trọn vẹn đến hết stop bit cuối.<br>• `tx_done` lên 1 đúng thời hạn. |
| **TC_TX_09**<br>Cấm phát `tx_dis` | Kiểm tra cấm phát: `tx_dis = 1` chặn toàn bộ lệnh phát mới. | Cài `CFG.tx_dis = 1`. Kích `start = 1`. | **Dừng:** Sau $50\text{ ticks}$.<br>**Tiêu chí PASS:**<br>• `tx` luôn giữ 1, `tx_done` luôn giữ 1. |
| **TC_TX_10**<br>Phát Back-to-Back & Assertion Xung | Kiểm tra truyền liên tục nhiều byte không khoảng trống và **xác nhận `tx_done` có xung chuyển đổi rõ ràng giữa 2 khung**. | Ngay chu kỳ clock `tx_done` vừa lên 1, kích ngay `start = 1` cho byte kế tiếp. Lặp lại 3 byte liên tiếp. | **Dừng:** Byte 3 hoàn tất.<br>**Tiêu chí PASS:**<br>• **Assertion:** `tx_done` bắt buộc phải lên mức 1 ít nhất 1 chu kỳ `pclk` ở cuối stop bit của byte trước rồi mới hạ xuống 0 cho byte sau (bảo đảm CPU/phần cứng nhận diện được sườn hoàn tất).<br>• Không có khoảng tick trễ dư thừa ngoài quy định. |
| **TC_TX_11**<br>Soft Reset: Hủy khung & Ưu tiên Reset | Kiểm tra `CTRL[8]` (`soft_rst`) hủy ngay khung phát dở và **ưu tiên tuyệt đối khi kích đồng thời với `start`** (Spec Mục 7.2). | • **Sub-case A:** Kích `soft_rst = 1` khi đang ở Data bit 4.<br>• **Sub-case B:** Kích đồng thời `soft_rst = 1` và `start = 1` trong cùng 1 chu kỳ clock. | **Dừng:** Sau 4 chu kỳ `pclk`.<br>**Tiêu chí PASS:**<br>• Sub-case A: Đường `tx` lập tức về 1, `tx_done` khôi phục về 1 trong vòng 2 chu kỳ `pclk`.<br>• Sub-case B: `soft_rst` ưu tiên thắng hoàn toàn, lệnh phát bị hủy, không có Start bit nào được phát ra. |

---

## 3. Kế hoạch Kiểm chứng Khối Thu (`uart_rx`) — Unit Level

| Testcase ID | Chức năng kiểm chứng | Điều kiện kích thích (Stimulus) | Điều kiện dừng kiểm chứng & Tiêu chí Pass/Fail |
| :--- | :--- | :--- | :--- |
| **TC_RX_01**<br>Reset & Trạng thái rỗi | Kiểm tra trạng thái rỗi sau reset: `rx_busy = 0`, `rx_valid = 0`. | Kéo `presetn = 0` 3 cycles, nhả reset, giữ `rx = 1`. | **Dừng:** Sau 20 cycles.<br>**Tiêu chí PASS:** `rx_busy == 0`, `rx_valid == 0`. |
| **TC_RX_02**<br>Nhận chuẩn 8N1 | Kiểm tra thu nhận khung chuẩn 8N1 danh định. | BFM phát byte `8'h5A`. | **Dừng:** Stop bit kết thúc.<br>**Tiêu chí PASS:** `rx_data == 8'h5A`, `parity_err == 0`, `frame_err == 0`, `rx_valid` xuất hiện. |
| **TC_RX_03**<br>Căn lề dữ liệu 5, 6, 7 bit | Kiểm tra nhận khung ngắn: bắt buộc các bit cao `rx_data[7:N] == 0` (Spec Mục 3, 5.4). | 1. 5N1: Gửi `5'h13`.<br>2. 6N1: Gửi `6'h2B`.<br>3. 7E1: Gửi `7'h6D`. | **Dừng:** Nhận xong 3 khung.<br>**Tiêu chí PASS:**<br>• 5-bit: `rx_data == 8'h13` (`[7:5] == 3'b000`).<br>• 6-bit: `rx_data == 8'h2B` (`[7:6] == 2'b00`).<br>• 7-bit: `rx_data == 8'h6D` (`rx_data[7] == 1'b0`). |
| **TC_RX_04**<br>Parity Chẵn đa cấu hình | Kiểm tra Even Parity trên khung 7E1 và 5E1: nhận đúng và phát hiện đảo bit parity. | 1. Gửi đúng parity trên 7E1 và 5E1.<br>2. Gửi cố tình sai bit parity trên 7E1 và 5E1. | **Dừng:** Nhận xong từng khung.<br>**Tiêu chí PASS:**<br>• Khung đúng: `parity_err == 0`.<br>• Khung sai: `parity_err == 1`. |
| **TC_RX_05**<br>Parity Lẻ đa cấu hình | Kiểm tra Odd Parity trên khung 8O1 và 6O1: đúng và sai. | 1. Gửi đúng parity trên 8O1 và 6O1.<br>2. Gửi sai parity trên 8O1 và 6O1. | **Dừng:** Nhận xong từng khung.<br>**Tiêu chí PASS:** Cờ `parity_err` phản ánh chính xác kết quả kiểm tra. |
| **TC_RX_06**<br>Kiểm tra 2 Stop bits | Kiểm tra bắt lỗi `frame_err` khi thiếu Stop 1 hoặc thiếu Stop 2 trong chế độ 2-Stop. | 1. Stop 1 = 1, Stop 2 = 1.<br>2. Stop 1 = 0, Stop 2 = 1 (lỗi stop 1).<br>3. Stop 1 = 1, Stop 2 = 0 (lỗi stop 2). | **Dừng:** Nhận xong 3 khung.<br>**Tiêu chí PASS:** Khung 1: `frame_err = 0`. Khung 2 và 3: `frame_err = 1`. |
| **TC_RX_07**<br>Ranh giới Glitch & Biến thiên Pha | Kiểm tra khả năng khử nhiễu glitch dựa trên điểm lấy mẫu tick 8 thực tế trong phần cứng (bỏ số thập phân lý thuyết). | • **Sub-case A (Nhiễu ngắn < tick 8):** Bơm xung mức 0 dài 2, 4, 6 ticks bắt đầu tại tick 0 (kết thúc ở tick 1, 3, 5, trước tick 8). Thử nghiệm lệch pha 0, 2, 4 chu kỳ `pclk`.<br>• **Sub-case B (Xung qua tick 8):** Bơm xung mức 0 dài 6 ticks bắt đầu lệch tại tick 3 (kéo dài đến tick 9, bao trùm tick 8). | **Dừng:** Sau $20\text{ ticks}$ từ mỗi xung.<br>**Tiêu chí PASS:**<br>• Sub-case A: Tại tick 8, `sync_rx == 1` $\to$ hủy khung, về IDLE, `rx_busy` về 0, **tuyệt đối không sinh xung `rx_valid`**.<br>• Sub-case B: Tại tick 8, `sync_rx == 0` $\to$ mạch nhận diện đúng Start bit và tiếp tục tạo khung nhận dữ liệu. |
| **TC_RX_08**<br>Dung sai Baud nhanh (+2.0%) | Kiểm tra nhận đúng khi máy phát nhanh hơn $+2.0\%$ trên cả khung dài 8E2 (12 bit) và khung ngắn 5N1 (7 bit). | BFM phát với $T_{bit} = 0.98 \times T_{nom}$. Phát 2 byte liên tiếp. | **Dừng:** Nhận xong 2 byte.<br>**Tiêu chí PASS:**<br>• Nhận đúng 100% dữ liệu.<br>• Thoát về IDLE sớm tại tick 8 của bit stop cuối giúp bắt trọn Start bit của byte 2.<br>• `frame_err == 0`. |
| **TC_RX_09**<br>Dung sai Baud chậm (-2.0%) | Kiểm tra nhận đúng khi máy phát chậm hơn $-2.0\%$ ($T_{bit} = 1.02 \times T_{nom}$). | BFM phát khung 8E2 và 8N1 chậm hơn 2.0%. | **Dừng:** Nhận xong khung.<br>**Tiêu chí PASS:** Nhận đúng dữ liệu, `frame_err == 0`. |
| **TC_RX_10**<br>Cấm thu `rx_dis` | Kiểm tra cấm thu: không nhận khung khi `rx_dis = 1`. | Cài `CFG.rx_dis = 1`. BFM bơm khung 8N1 hợp lệ vào `rx`. | **Dừng:** Sau $180\text{ ticks}$.<br>**Tiêu chí PASS:** `rx_busy == 0`, không sinh xung `rx_valid`. |
| **TC_RX_12**<br>Đo Pulse-Width xung `rx_valid` | Kiểm tra độ rộng xung của `rx_valid` phải **rộng đúng 1 chu kỳ `pclk`** (loại trừ lỗi kẹt mức cao). | Kết nối Real-time Pulse Monitor theo dõi tín hiệu `rx_valid` khi nhận byte 8N1. | **Dừng:** Sau khi `rx_valid` kích hoạt.<br>**Tiêu chí PASS:**<br>• `rx_valid` lên 1 ở chu kỳ lấy mẫu bit stop cuối.<br>• Chu kỳ `pclk` ngay sau đó: `rx_valid` **bắt buộc phải hạ về 0** (độ rộng đúng $1\text{ T}_{pclk} = 40\text{ ns}$). |
| **TC_RX_13**<br>Soft Reset hủy khung RX | Kiểm tra `CTRL[8]` (`soft_rst`) hủy ngay khung RX đang nhận dở (Mục 7.2). | Khi RX đang nhận ở Data bit 3, kích xung `soft_rst = 1`. | **Dừng:** Sau 4 chu kỳ `pclk`.<br>**Tiêu chí PASS:**<br>• RX lập tức về `RX_IDLE`, `rx_busy` hạ về 0.<br>• **Không sinh xung `rx_valid`** cho khung bị hủy. |

---

## 4. Kế hoạch Kiểm chứng Tích hợp Tầng Thanh ghi & Hệ thống (Integration Level)

> **Môi trường:** Wrapper tích hợp `apb_regs` + `uart_tx` + `uart_rx`. Giao tiếp qua bus APB mô phỏng.

| Testcase ID | Chức năng kiểm chứng | Điều kiện kích thích (Stimulus) | Điều kiện dừng kiểm chứng & Tiêu chí Pass/Fail |
| :--- | :--- | :--- | :--- |
| **TC_INT_01**<br>Logic Điều khiển Bắt tay `rts_n` | Kiểm tra toàn diện công thức $\mathbf{rts\_n = rx\_dis \mid rx\_done}$ ở cả 2 nhánh kích hoạt (Spec Mục 5.9). | • **Nhánh 1 (`rx_dis`):** Cài `rx_dis = 1, rx_done = 0` $\to$ kiểm tra `rts_n`.<br>• **Nhánh 2 (`rx_done`):** Cài `rx_dis = 0`. Cho RX nhận xong 1 byte mà CPU chưa đọc $\to$ kiểm tra `rts_n`.<br>• **Nhánh 3 (Khôi phục):** Đọc thanh ghi `RXDATA` (xóa `rx_done = 0`). | **Dừng:** Sau lệnh đọc `RXDATA`.<br>**Tiêu chí PASS:**<br>• Nhánh 1: `rts_n == 1`.<br>• Nhánh 2: `rts_n == 1` ngay khi `rx_done` lên 1.<br>• Nhánh 3: `rts_n` lập tức hạ về 0 sau khi `RXDATA` được đọc. |
| **TC_INT_02**<br>Overrun & Xóa đủ 4 Cờ | Kiểm tra cờ `overrun` và **xóa toàn bộ 4 cờ** (`rx_done`, `parity_err`, `frame_err`, `overrun`) khi đọc `RXDATA` (Mục 6.3). | 1. Bơm byte 1 có lỗi parity $\to$ `rx_done=1, parity_err=1`.<br>2. Không đọc RXDATA. Bơm tiếp byte 2 có lỗi frame $\to$ `overrun=1, frame_err=1`.<br>3. Kiểm tra cả 4 cờ đều đang bằng 1.<br>4. Thực hiện đọc APB thanh ghi `RXDATA`. | **Dừng:** Sau lệnh đọc RXDATA.<br>**Tiêu chí PASS:**<br>• Trước khi đọc: `RXDATA` giữ nguyên byte 1 cũ, `overrun == 1`.<br>• **Sau khi đọc:** Cả 4 cờ (`rx_done`, `parity_err`, `frame_err`, `overrun`) **đồng thời bị xóa về 0**. |
| **TC_INT_03**<br>Race Condition: Đọc RXDATA trùng `rx_valid` | Kiểm tra xử lý đồng thời khi CPU đọc `RXDATA` đúng vào chu kỳ `rx_valid` kích hoạt (Spec Mục 10 điểm 5). | Điều khiển CPU phát lệnh đọc APB `RXDATA` trùng khít vào chu kỳ $pclk$ mà `uart_rx` bắn xung `rx_valid = 1` của byte mới. | **Dừng:** 2 chu kỳ sau giao dịch APB.<br>**Tiêu chí PASS:**<br>• Dữ liệu mới không bị mất.<br>• Cờ `rx_done` được set đúng cho byte mới (không bị xóa nhầm bởi lệnh đọc của byte cũ).<br>• Không kích hoạt sai cờ `overrun`. |
| **TC_INT_04**<br>Loopback Đa cấu hình Khép kín | Nối trực tiếp `tx -> rx`, `rts_n -> cts_n`, truyền chuỗi dữ liệu ngẫu nhiên qua thanh ghi APB. | Truyền liên tục 20 byte qua các cấu hình xoay vòng: 5N1, 6O1, 7E1, 8N1, 8E2. | **Dừng:** Nhận đủ 20 byte.<br>**Tiêu chí PASS:** 100% byte nhận khớp hoàn toàn với byte phát, không phát sinh bất kỳ cờ lỗi nào. |

---

## 5. Ma trận Độ Bao Phủ (Coverage Matrix) Hoàn chỉnh

| Hạng mục kiểm chứng | Các trường hợp cụ thể được bao phủ | Testcase đảm nhiệm |
| :--- | :--- | :--- |
| **Độ dài dữ liệu ($N$)** | $5\text{ bit}, 6\text{ bit}, 7\text{ bit}, 8\text{ bit}$ | TC_TX_02, 03, 04, 05, 06; TC_RX_02, 03, 04, 05, 06 |
| **Cấu hình Parity** | • Không Parity (5N1, 6N1, 8N1)<br>• Parity Chẵn (5E1, 7E1, 8E2)<br>• Parity Lẻ (6O1, 8O1) | TC_TX_02, 03, 04, 05, 06; TC_RX_02, 03, 04, 05, 06 |
| **Cấu hình Stop Bit** | $1\text{ stop bit}$ và $2\text{ stop bits}$ | TC_TX_02, 06; TC_RX_02, 06 |
| **Bắt tay CTS / RTS** | • Chờ CTS (`tx_done=1` trong khi chờ)<br>• Đổi CTS giữa khung<br>• $rts\_n = rx\_dis \mid rx\_done$ (đủ 2 nhánh) | TC_TX_07, 08; TC_INT_01 |
| **Khử nhiễu Glitch** | Kiểm tra ranh giới tick 8: dưới tick 8 hủy khung, bao trùm tick 8 tạo khung (đa pha) | TC_RX_07 |
| **Dung sai Baud** | $+2.0\%$ (nhanh) và $-2.0\%$ (chậm) trên cả khung 12 bit và 7 bit | TC_RX_08, TC_RX_09 |
| **Độ rộng xung `rx_valid`** | Đúng 1 chu kỳ $pclk$ ($40\text{ ns}$), không kẹt mức cao | TC_RX_12 |
| **Soft Reset (`CTRL[8]`)** | • Hủy khung đang phát (TX) và đang nhận (RX)<br>• Kích đồng thời `soft_rst` và `start_tx` (reset ưu tiên) | TC_TX_11, TC_RX_13 |
| **Quản lý Hàng đợi & Race Condition** | • Overrun khi chưa đọc<br>• Đọc xóa đồng thời 4 cờ<br>• Đọc RXDATA trùng chu kỳ `rx_valid` | TC_INT_02, TC_INT_03 |
