# KẾ HOẠCH KIỂM CHỨNG `baud_gen`
## APB-UART — Design Verification Plan

- **Tên tài liệu:** `baud_gen_dv_plan.md`
- **Phiên bản:** 1.2
- **Trạng thái:** Bản cập nhật đề xuất — cần đối chiếu RTL thực tế trước khi sign-off
- **Cơ sở đặc tả:** `HD-APB-UART-tuong-tac.html`, đặc tả APB-UART 1.1 ngày 01/11/2026
- **Phạm vi:** Unit-level verification cho `baud_gen`; một số kiểm tra register/APB được tách riêng ở integration-level.

> **Lưu ý về nguồn:** Bản kế hoạch 1.2 này được biên soạn lại từ các nội dung và phản biện đã có trong cuộc trao đổi, kết hợp với các định nghĩa đọc được trong đặc tả 1.1. Tệp `baud_gen_dv_plan.md` bản gốc không hiện diện trong nguồn tệp truy xuất được ở lượt này, vì vậy đây là bản tái cấu trúc hoàn chỉnh theo thông tin hiện có, không phải bản sửa trực tiếp từng dòng của tệp gốc. Những điểm chưa được đặc tả xác nhận được đánh dấu **TBD / cần xác nhận**, không tự giả định hành vi RTL.

---

## 1. Mục tiêu kiểm chứng

Mục tiêu là xác nhận `baud_gen` tạo tín hiệu `tick` đúng theo bộ chia phân số BAUD, hoạt động đúng khi reset, duy trì được độ chính xác tích lũy qua nhiều chu kỳ và không tạo trạng thái bất hợp lệ.

Các mục tiêu cụ thể:

1. Kiểm tra quan hệ giữa `div_int`, `div_frac`, `cnt`, `acc` và `tick`.
2. Kiểm tra khoảng cách giữa các lần phát tick theo bộ tích lũy phân số.
3. Kiểm tra tổng số chu kỳ `pclk` trong 16 tick của một bit UART.
4. Kiểm tra reset bất đồng bộ active-low.
5. Kiểm tra các giá trị biên hợp lệ của `div_int` và `div_frac`.
6. Kiểm tra cấu hình BAUD mặc định và đường ghi BAUD ở cấp tích hợp APB.
7. Kiểm tra hành vi khi cấu hình thay đổi theo đúng hợp đồng giao tiếp của hệ thống.
8. Xây dựng Reference Model độc lập, scoreboard, assertions và functional coverage.
9. Đảm bảo regression có thể tái hiện bằng seed và có báo cáo PASS/FAIL rõ ràng.

### 1.1. Ngoài phạm vi Unit-level

Các nội dung sau không được gán nhầm thành trách nhiệm riêng của `baud_gen`:

- Giải mã địa chỉ thanh ghi BAUD.
- Giá trị reset của thanh ghi BAUD trong APB register bank.
- Quy tắc `pslverr` khi ghi BAUD không hợp lệ.
- Điều kiện cho phép ghi BAUD khi UART đang phát hoặc nhận.
- Kiểm tra giao dịch APB.

Các nội dung trên thuộc register-level hoặc integration-level và được liệt kê ở mục 8.

---

## 2. Cơ sở đặc tả và định nghĩa chức năng

### 2.1. Công thức bộ chia

Theo đặc tả 1.1, hệ số chia thực:

\[
D = div\_int + \frac{div\_frac}{16}
\]

Tần số baud lý tưởng:

\[
baud = \frac{f_{pclk}}{16D}
\]

Một bit UART dài 16 tick. Vì vậy, tổng số chu kỳ `pclk` trong một bit phải là:

\[
N_{bit}=16 \cdot div\_int + div\_frac
\]

Trong 16 khoảng tick, có:

- `div_frac` khoảng dài `div_int + 1` chu kỳ `pclk`.
- `16 - div_frac` khoảng dài `div_int` chu kỳ `pclk`.

Tổng số chu kỳ vẫn bằng `16*div_int + div_frac`.

### 2.2. Các trường và trạng thái

| Tên | Vai trò | Miền giá trị / độ rộng theo đặc tả |
|---|---|---|
| `div_int` | Phần nguyên của hệ số chia, trường cấu hình BAUD | 12 bit; hợp lệ từ 1 đến 4095 |
| `div_frac` | Phần lẻ theo đơn vị 1/16 | 4 bit; 0 đến 15 |
| `cnt` | Đếm chu kỳ `pclk` trong một khoảng tick | 12 bit; đếm 0 đến `L-1` |
| `acc` | Tích lũy phần lẻ | 4 bit; 0 đến 15 |
| `tick` | Xung enable cho UART TX/RX | Xung rộng một chu kỳ `pclk` theo đặc tả |

Trong đó:

\[
L = div\_int + carry
\]

`carry` được xác định khi phép cộng phần lẻ vượt qua 15.

### 2.3. Quy tắc tích lũy

Tại mỗi lần phát tick, cập nhật phần lẻ:

\[
sum = acc + div\_frac
\]

\[
carry =
\begin{cases}
1 & sum \ge 16\\
0 & sum < 16
\end{cases}
\]

\[
acc_{next}=sum \bmod 16
\]

Khoảng cách của tick tương ứng được xác định bởi:

\[
L=div\_int+carry
\]

**Điểm cần khóa với RTL:** Đặc tả mô tả `cnt` đếm `0 ... L-1`, sau đó phát `tick` và về 0. Cần kiểm tra RTL thực hiện việc tính carry, chọn L, cập nhật `acc` và kết thúc đếm theo đúng cùng một quy ước chu kỳ. Testbench không được tự suy diễn một thứ tự cập nhật khác với RTL contract đã chốt.

### 2.4. Ràng buộc trạng thái

Các bất biến cần kiểm tra:

\[
0 \le acc \le 15
\]

\[
0 \le cnt \le div\_int
\]

Ngoài ra:

- `tick` phải tuân theo định nghĩa xung một chu kỳ `pclk`.
- `tick` không được dùng làm clock cho các flip-flop khác; đây là clock-enable.
- Khi reset được kích hoạt, trạng thái `cnt`, `acc`, `tick` phải về 0 theo mô tả reset của module.

### 2.5. Cấu hình không hợp lệ

Ở cấp APB, đặc tả quy định ghi BAUD mà `div_int` sau khi ghi bằng 0 sẽ gây lỗi E5 (`pslverr=1`).

Do đó:

- Unit-level `baud_gen`: mặc định chỉ kích thích miền `div_int` từ 1 đến 4095.
- Integration-level: kiểm tra ghi `div_int=0` bị từ chối và không cập nhật cấu hình.
- Không đưa `div_int=0` vào phép tính kỳ vọng của bộ chia như một cấu hình hợp lệ.

---

## 3. Phạm vi và giao diện DUT

### 3.1. DUT

DUT là module `baud_gen`.

Các tín hiệu dự kiến theo mô tả thiết kế:

| Tín hiệu | Hướng | Mô tả |
|---|---|---|
| `pclk` | Input | Clock hệ thống |
| `presetn` | Input | Reset bất đồng bộ, active-low |
| `div_int[11:0]` | Input | Phần nguyên hệ số chia |
| `div_frac[3:0]` | Input | Phần phân số |
| `tick` | Output | Xung enable định thời UART |

Tên cổng và độ rộng phải được đối chiếu với module RTL thực tế trước khi biên dịch testbench. Nếu RTL dùng tên khác, cập nhật adapter/interface testbench; không thay đổi ý nghĩa tín hiệu.

### 3.2. Clock và reset

- `pclk` là clock duy nhất của `baud_gen`.
- Reset active-low, bất đồng bộ.
- Testbench tạo clock liên tục và điều khiển reset tách khỏi cạnh lấy mẫu để tránh race condition.
- Kiểm tra assertion reset ngay khi `presetn` xuống 0.
- Kiểm tra hoạt động trở lại sau khi nhả reset theo quy tắc đồng bộ/khởi động được xác nhận trong RTL.

**TBD:** Đặc tả cấp hệ thống xác nhận reset bất đồng bộ active-low, nhưng cần xác nhận chính xác reset release của riêng `baud_gen` có được đồng bộ hóa hay không.

---

## 4. Phân loại kiểm chứng

| Cấp | Phạm vi | Cách kiểm tra |
|---|---|---|
| Unit-level | `baud_gen` | Kích trực tiếp `div_int`, `div_frac`; đo `tick`, kiểm tra mô hình |
| Register-level | Thanh ghi BAUD | Đọc/ghi BAUD, kiểm tra reset và trường bit |
| Integration-level | `apb_uart` + `baud_gen` | Kiểm tra đường BAUD từ APB tới bộ sinh tick và điều kiện cho phép ghi |

Không dùng testcase Unit-level để kết luận thanh ghi APB reset đúng; cũng không dùng testcase register-level để thay thế kiểm tra chu kỳ chi tiết của `baud_gen`.

---

## 5. Reference Model và Scoreboard

### 5.1. Nguyên tắc độc lập

Reference Model phải độc lập về cách biểu diễn so với RTL:

- Mô hình dùng phép cộng số nguyên, phép chia và modulo để tính carry/phần dư.
- Không sao chép nguyên văn cấu trúc counter hoặc biểu thức cắt bit từ RTL.
- Không đọc trạng thái nội bộ DUT để tạo expected result.
- Chỉ dùng trạng thái nội bộ DUT để debug nếu được cho phép; không dùng chúng làm nguồn expected.

### 5.2. Thuật toán tham chiếu

Với mỗi khoảng tick:

1. Bắt đầu từ `acc_model`.
2. Tính `sum_model = acc_model + div_frac`.
3. Tính `carry_model = sum_model / 16`.
4. Tính `acc_next = sum_model % 16`.
5. Tính `L_model = div_int + carry_model`.
6. Dự đoán khoảng cách từ tick hiện tại đến tick tiếp theo theo quy ước đếm đã khóa với RTL.
7. Cập nhật `acc_model`.

Pseudocode:

```text
sum_model   = acc_model + div_frac
carry_model = sum_model / 16
acc_next    = sum_model % 16
L_model     = div_int + carry_model
```

Mô hình cần có một định nghĩa rõ về mốc thời gian: tick được quan sát tại cạnh `pclk` nào và khoảng cách được tính giữa hai lần quan sát tick ra sao. Không trộn lẫn số chu kỳ đếm trước tick với số cạnh clock giữa hai sự kiện.

### 5.3. Scoreboard

Scoreboard cần:

- Ghi timestamp theo số chu kỳ `pclk`.
- Ghi lại từng chu kỳ `tick` được lấy mẫu.
- So sánh khoảng cách quan sát với `L_model`.
- Kiểm tra tổng số chu kỳ qua 16 tick.
- Kiểm tra trạng thái accumulator kỳ vọng qua từng tick nếu có điểm quan sát phù hợp.
- Báo lỗi đầu tiên kèm cấu hình, seed, số chu kỳ và lịch sử tick gần nhất.
- Không chỉ so sánh số cạnh lên `tick` khi `tick` có thể ở mức HIGH trong các chu kỳ liên tiếp.

### 5.4. Quy ước đo 16 khoảng tick

Để đo đủ 16 khoảng thời gian, cần quan sát 17 mốc tick liên tiếp:

\[
T_{16}=t_{16}-t_0
\]

Trong đó `t0` là mốc tick đầu tiên và `t16` là mốc tick thứ 17 theo cách đánh số bắt đầu từ 0.

Kỳ vọng:

\[
T_{16}=16 \cdot div\_int + div\_frac
\]

Không lấy hiệu giữa tick thứ nhất và tick thứ 16 rồi gọi đó là 16 khoảng; hiệu đó chỉ chứa 15 khoảng.

Nếu testcase bắt đầu đo từ reset thay vì tick đầu tiên, phải mô tả rõ độ trễ khởi động ban đầu và không cộng nhầm độ trễ này vào chu kỳ steady-state.

### 5.5. Xử lý tick liên tiếp

Ở cấu hình nhanh, một tick có thể xuất hiện sau chỉ một chu kỳ `pclk`. Khi hai sự kiện tick nằm ở hai chu kỳ clock liên tiếp, tín hiệu `tick` có thể được lấy mẫu HIGH ở các chu kỳ liên tiếp.

Vì vậy:

- Lấy mẫu `tick` ở mọi cạnh `pclk`.
- Đếm mỗi chu kỳ có `tick==1` theo hợp đồng tín hiệu.
- Không chỉ dùng `@(posedge tick)` để đếm sự kiện.
- Phân biệt “số chu kỳ tick HIGH” với “số cạnh lên của tín hiệu tick”.
- Kiểm tra waveform và chu kỳ lấy mẫu để xác nhận cách RTL biểu diễn tick liên tiếp.

---

## 6. Danh sách testcase

### 6.1. Tổng hợp

| ID | Tên testcase | Mục tiêu | Ưu tiên |
|---|---|---|---|
| TC01 | `ASYNC_RESET` | Reset bất đồng bộ | P0 |
| TC02 | `BAUD_STANDARD_CONFIG` | Các cấu hình baud chuẩn | P0 |
| TC03 | `DYNAMIC_RECONFIG` | Thay đổi cấu hình theo hợp đồng | P0 |
| TC04 | `INTEGER_DIV_ONLY` | `div_frac=0` | P0 |
| TC05 | `MID_OPERATION_RESET` | Reset giữa chu kỳ | P0 |
| TC06 | `REGISTER_BAUD_RESET` | Reset thanh ghi BAUD qua APB | P1 |
| TC07 | `BOUNDARY_VALUE` | Giá trị min/max hợp lệ | P0 |
| TC08 | `RANDOM_STRESS` | Kiểm tra ngẫu nhiên có ràng buộc | P1 |
| TC09 | `ACCUMULATOR_CARRY` | Carry và phần dư accumulator | P0 |
| TC10 | `TICK_INTERVAL` | Khoảng cách tick và tổng 16 khoảng | P0 |
| TC11 | `INVALID_BAUD_WRITE` | Từ chối `div_int=0` ở APB | P1 |
| TC12 | `CONFIG_UPDATE_GUARD` | Chặn ghi cấu hình khi TX/RX bận | P1 |
| TC13 | `RESET_AT_TICK_BOUNDARY` | Reset gần thời điểm phát tick | P0 |

### 6.2. TC01 — ASYNC_RESET

**Mục tiêu:** Xác nhận reset bất đồng bộ active-low đưa trạng thái về giá trị reset.

**Stimulus:**

1. Chạy DUT với một cấu hình hợp lệ.
2. Kích hoạt reset khi DUT đang idle.
3. Kích hoạt reset khi đang đếm, nếu có thể xác định qua quan sát tick hoặc trạng thái debug.
4. Giữ reset đủ thời gian.
5. Nhả reset và chạy lại.

**Expected:**

- `tick=0` khi reset được kích hoạt.
- `cnt=0`, `acc=0` theo reset contract của module.
- Sau nhả reset, DUT khởi động và tạo tick đúng.
- Không phát tick giả trong thời gian reset.

**Pass:** Mọi tín hiệu reset quan sát được phù hợp contract; không có sai lệch scoreboard sau khởi động.

### 6.3. TC02 — BAUD_STANDARD_CONFIG

**Mục tiêu:** Kiểm tra bộ chia với 10 cấu hình chuẩn trong bảng baud 25 MHz.

Bảng cấu hình tính theo công thức làm tròn `q = round(16 * f_pclk / (16 * baud))`, giới hạn `q >= 16`, `div_int=floor(q/16)`, `div_frac=q mod 16`.

| Baud (bit/s) | `div_int` | `div_frac` | BAUD (hex) | Sai số xấp xỉ |
|---:|---:|---:|---:|---:|
| 2400 | 651 | 1 | `0x128B` | -0.0032% |
| 4800 | 325 | 8 | `0x8145` | +0.0064% |
| 9600 | 162 | 12 | `0xC0A2` | +0.0064% |
| 19200 | 81 | 6 | `0x6051` | +0.0064% |
| 38400 | 40 | 11 | `0xB028` | +0.0064% |
| 57600 | 27 | 2 | `0x201B` | +0.0064% |
| 115200 | 13 | 9 | `0x900D` | +0.0064% |
| 230400 | 6 | 13 | `0xD006` | -0.4523% |
| 460800 | 3 | 6 | `0x6003` | +0.4694% |
| 921600 | 1 | 11 | `0xB001` | +0.4694% |

**Phân loại:** Đặc tả 1.1 đánh dấu các tốc độ đến 115200 là bắt buộc; 230400, 460800 và 921600 là cấu hình cộng điểm. Bảng trên đưa cả 10 cấu hình vào regression mở rộng.

**Stimulus:**

- Reset.
- Nạp từng cặp `div_int`, `div_frac`.
- Đợi tick đầu tiên.
- Đo tối thiểu 16 khoảng tick; khuyến nghị đo nhiều bit để kiểm tra tích lũy dài hạn.

**Expected:**

- Mỗi khoảng tick khớp mô hình.
- Tổng 16 khoảng tick bằng `16*div_int + div_frac`.
- Không có sai lệch tích lũy qua nhiều bit.

### 6.4. TC03 — DYNAMIC_RECONFIG

**Mục tiêu:** Xác nhận việc thay đổi cấu hình không tạo trạng thái sai trong phạm vi giao thức được đặc tả.

**Điểm quan trọng từ đặc tả hệ thống:**

Thanh ghi BAUD chỉ được cập nhật khi `tx_done=1` và `rx_busy=0`. Ghi BAUD khi TX chưa xong hoặc RX đang bận gây lỗi E4. Vì vậy, ở cấp `apb_uart`, không được coi việc thay đổi BAUD giữa khung đang phát/nhận là thao tác hợp lệ.

**Các nhánh kiểm tra:**

1. **Integration-level, cập nhật hợp lệ:** đợi `tx_done=1` và `rx_busy=0`, ghi BAUD mới, xác nhận thanh ghi và đầu vào `baud_gen` nhận cấu hình mới.
2. **Integration-level, cập nhật không hợp lệ:** thử ghi BAUD khi `tx_done=0` hoặc `rx_busy=1`; kỳ vọng E4, `pslverr=1`, cấu hình cũ không đổi.
3. **Unit-level, thay đổi trực tiếp input:** chỉ thực hiện nếu interface contract của `baud_gen` cho phép input đổi khi đang chạy. Nếu chưa có quy định, đánh dấu TBD và không dùng testcase này để kết luận pass/fail RTL.

**TBD cần chốt với RTL designer:** Khi input `div_int/div_frac` đổi trực tiếp trong lúc `cnt` khác 0, module giữ `cnt`, xóa `cnt`, hay chỉ áp dụng cấu hình mới ở ranh giới tick? Đặc tả 1.1 hiện có xác nhận guard ở thanh ghi APB nhưng chưa mô tả đầy đủ chính sách của Unit-level `baud_gen` khi input đổi bất kỳ thời điểm nào.

**Không mặc định chọn phương án reset counter hoặc shadow register nếu RTL/spec chưa xác nhận.**

### 6.5. TC04 — INTEGER_DIV_ONLY

**Mục tiêu:** Kiểm tra trường hợp không có phần lẻ.

**Stimulus:**

- `div_frac=0`.
- Chọn một số giá trị `div_int` đại diện: 1, 2, 10, 13, 4095.

**Expected:**

- `acc` không phát sinh carry.
- Mọi khoảng tick có độ dài `div_int`.
- Tổng 16 khoảng tick bằng `16*div_int`.
- Không có tick sớm hoặc muộn.

### 6.6. TC05 — MID_OPERATION_RESET

**Mục tiêu:** Reset trong lúc đang đếm.

**Stimulus:**

- Chạy cấu hình có `div_frac != 0`.
- Kích reset tại thời điểm không trùng tick.
- Lặp lại với reset gần thời điểm tick.

**Expected:**

- Reset đưa `tick`, `cnt`, `acc` về trạng thái reset.
- Không tiếp tục chu kỳ cũ sau reset.
- Sau nhả reset, chuỗi tick mới khớp mô hình khởi tạo lại.

### 6.7. TC06 — REGISTER_BAUD_RESET

**Cấp:** Register-level / Integration-level.

**Mục tiêu:** Kiểm tra thanh ghi BAUD reset mặc định.

**Expected theo đặc tả 1.1:**

- Địa chỉ BAUD: `0x014`.
- Giá trị reset: `0x0000900D`.
- `div_int = BAUD[11:0] = 13`.
- `div_frac = BAUD[15:12] = 9`.

**Trình tự:**

1. Reset hệ thống.
2. Đọc BAUD qua APB.
3. So sánh với `0x0000900D`.
4. Xác nhận các trường được nối đến `baud_gen`.
5. Quan sát tick và xác nhận khoảng chia theo 13 + 9/16.

Không dùng testcase này thay cho kiểm tra Unit-level `baud_gen`.

### 6.8. TC07 — BOUNDARY_VALUE

**Mục tiêu:** Kiểm tra biên hợp lệ của trường cấu hình.

| Subcase | `div_int` | `div_frac` | Mục đích |
|---|---:|---:|---|
| 07A | 1 | 0 | Hệ số chia nhỏ nhất nguyên |
| 07B | 1 | 15 | Phần lẻ lớn nhất tại phần nguyên nhỏ nhất |
| 07C | 4095 | 0 | Phần nguyên lớn nhất |
| 07D | 4095 | 15 | Cấu hình lớn nhất |
| 07E | 10 | 1 | Phần lẻ nhỏ nhất khác 0 |
| 07F | 10 | 8 | Carry xen kẽ/đại diện |
| 07G | 10 | 15 | Tần suất carry cao |

**Expected:**

- Không tràn hoặc cắt mất carry.
- `acc` luôn trong 0–15.
- `cnt` không vượt miền được đặc tả.
- Khoảng tick và tổng 16 khoảng khớp mô hình.

### 6.9. TC08 — RANDOM_STRESS

**Mục tiêu:** Kiểm tra nhiều cấu hình và trình tự reset có kiểm soát.

**Random hóa có ràng buộc:**

- `div_int` trong [1, 4095].
- `div_frac` trong [0, 15].
- Thời gian chạy trước reset.
- Thời điểm reset, tránh race ở cùng delta-cycle với cạnh lấy mẫu.
- Thứ tự cấu hình và số khoảng tick cần đo.

**Yêu cầu:**

- Lưu seed cho từng lượt.
- Lưu cấu hình tại thời điểm lỗi.
- Giới hạn số chu kỳ chạy để tránh treo regression.
- Có thể tái hiện lỗi bằng seed đã lưu.
- Không random thay đổi input giữa chừng nếu hành vi đó chưa được đặc tả.

### 6.10. TC09 — ACCUMULATOR_CARRY

**Mục tiêu:** Bao phủ cả carry=0 và carry=1.

**Stimulus:**

- `div_frac=0`: không có carry.
- `div_frac=1`: carry thưa.
- `div_frac=8`: carry có tần suất trung bình.
- `div_frac=15`: carry thường xuyên.

**Expected:**

- `acc_next = (acc + div_frac) mod 16`.
- Carry bằng 1 khi tổng trước modulo lớn hơn hoặc bằng 16.
- Trong 16 lần cập nhật accumulator, số lần carry bằng `div_frac`.
- Sau 16 lần cập nhật, accumulator trở lại giá trị ban đầu.

### 6.11. TC10 — TICK_INTERVAL

**Mục tiêu:** Kiểm tra khoảng cách tick và tổng thời gian.

**Expected:**

- Mỗi khoảng tick chỉ có thể là `div_int` hoặc `div_int+1` chu kỳ theo mô hình.
- Trong 16 khoảng, có đúng `div_frac` khoảng dài `div_int+1`.
- Tổng bằng `16*div_int + div_frac`.
- Không có khoảng tick ngoài hai giá trị hợp lệ.
- Đo đủ 16 khoảng bằng 17 mốc tick liên tiếp.

### 6.12. TC11 — INVALID_BAUD_WRITE

**Cấp:** Register-level / Integration-level.

**Mục tiêu:** Kiểm tra quy tắc E5.

**Stimulus:**

- Ghi BAUD sao cho `div_int` sau khi ghi bằng 0.

**Expected theo đặc tả:**

- `pslverr=1`.
- Không cập nhật thanh ghi BAUD.
- Cấu hình cũ tiếp tục được giữ.
- Không đưa cấu hình `div_int=0` vào `baud_gen` như một cấu hình hợp lệ.

### 6.13. TC12 — CONFIG_UPDATE_GUARD

**Cấp:** Integration-level.

**Mục tiêu:** Kiểm tra quy tắc E4 đối với BAUD.

**Subcase:**

- Ghi BAUD khi `tx_done=0`.
- Ghi BAUD khi `rx_busy=1`.
- Ghi BAUD khi `tx_done=1` và `rx_busy=0`.

**Expected:**

- Hai trường hợp đầu: E4, `pslverr=1`, không cập nhật BAUD.
- Trường hợp cuối: ghi được nếu không vi phạm điều kiện lỗi khác.

### 6.14. TC13 — RESET_AT_TICK_BOUNDARY

**Mục tiêu:** Kiểm tra reset ở vùng thời gian nhạy cảm.

**Stimulus:**

- Reset khi đang idle.
- Reset ngay trước mốc tick dự kiến.
- Reset tại chu kỳ tick được lấy mẫu.
- Reset ngay sau tick.

**Expected:**

- Trạng thái reset đúng theo bất đồng bộ active-low.
- Không có tick tiếp tục từ chu kỳ cũ sau khi reset đã được xác nhận.
- Sau nhả reset, bộ đếm bắt đầu theo trạng thái reset.
- Không yêu cầu một tick đầu tiên ở thời điểm cụ thể nếu reset-release latency chưa được đặc tả; thay vào đó, kiểm tra chuỗi steady-state sau khi khởi động.

---

## 7. Assertions đề xuất

Các assertion dưới đây là mô tả ý tưởng. Cần điều chỉnh cú pháp và sampling region theo interface, tên tín hiệu và quy ước chu kỳ thực tế của RTL.

### 7.1. Reset

```systemverilog
// Ý tưởng: tick phải về 0 khi reset active.
assert property (@(posedge pclk)
    !presetn |-> !tick
);
```

Vì reset là bất đồng bộ, cần thêm kiểm tra riêng tại thời điểm `negedge presetn`; assertion chỉ lấy mẫu ở `posedge pclk` không chứng minh được phản ứng bất đồng bộ ngay lập tức.

### 7.2. Miền accumulator và counter

```systemverilog
assert property (@(posedge pclk) disable iff (!presetn)
    acc inside {[0:15]}
);
```

Với `cnt`, cần đối chiếu giới hạn chính xác theo trạng thái và quy ước terminal count. Không viết assertion đơn giản `cnt <= div_int` nếu RTL có thể có một chu kỳ chuyển trạng thái hoặc giá trị trung gian được cho phép bởi implementation contract.

### 7.3. Độ rộng tick

Nếu contract xác nhận tick là pulse đúng một chu kỳ và không có tick ở hai chu kỳ liền nhau, có thể dùng assertion kiểm tra pulse. Tuy nhiên, đặc tả 1.1 nêu `tick` rộng một chu kỳ và ví dụ 921600 có các khoảng tick dài 1 hoặc 2 chu kỳ `pclk`; do đó cần làm rõ “xung liên tiếp” ở đây là hai sự kiện cách nhau một chu kỳ hay tín hiệu HIGH liền nhiều chu kỳ.

Không áp dụng assertion cấm `tick` HIGH hai chu kỳ liên tiếp nếu thiết kế biểu diễn các sự kiện tick cách nhau đúng một chu kỳ bằng hai mẫu HIGH liền nhau. Thay vào đó, kiểm tra số chu kỳ lấy mẫu HIGH và khoảng cách tick theo mô hình.

### 7.4. Assertion khoảng tick

Nên ưu tiên kiểm tra khoảng cách bằng scoreboard dựa trên timestamp. Assertion SVA có thể bổ sung sau khi quy ước sự kiện tick và sampling region được thống nhất.

---

## 8. Kiểm tra Register / APB liên quan BAUD

Phần này không thuộc Unit-level `baud_gen`, nhưng cần có để xác nhận đường cấu hình.

### 8.1. Register BAUD

| Thuộc tính | Giá trị |
|---|---|
| Địa chỉ | `0x014` |
| Reset | `0x0000900D` |
| `div_int` | `[11:0]` |
| `div_frac` | `[15:12]` |
| Quyền | RW |

### 8.2. Điều kiện lỗi liên quan BAUD

Theo đặc tả 1.1:

- **E4:** Ghi BAUD có `pstrb[0]` hoặc `pstrb[1]` bằng 1 khi `tx_done=0` hoặc `rx_busy=1`.
- **E5:** Ghi BAUD mà `div_int` sau khi ghi bằng 0.

Khi giao dịch ghi lỗi:

- `pslverr=1`.
- Không thanh ghi nào đổi.
- Không cập nhật cấu hình đến `baud_gen`.

Cần kiểm tra cả trường hợp ghi byte lane thấp, byte lane cao và ghi cả hai lane theo quy tắc `pstrb` của APB-UART.

### 8.3. Không đồng nhất hai khái niệm

- `BAUD=0x900D` là giá trị reset của thanh ghi BAUD.
- `cnt=0`, `acc=0`, `tick=0` là trạng thái reset của `baud_gen` theo reset contract.

Đây là hai lớp trạng thái khác nhau và cần được kiểm tra ở hai cấp khác nhau.

---

## 9. Functional Coverage

### 9.1. Coverpoint

| Coverpoint | Bin đề xuất |
|---|---|
| `div_int` | Min=1, small=2..15, medium, max=4095 |
| `div_frac` | 0, 1, 2..7, 8, 9..14, 15 |
| Carry | carry=0, carry=1 |
| Tick interval | `div_int`, `div_int+1` |
| Reset phase | idle, counting, near tick, after tick |
| Baud class | mandatory, extension |
| Update condition | allowed, TX busy, RX busy |
| Accumulator | 0..15 |

### 9.2. Cross coverage

| Cross | Mục tiêu |
|---|---|
| `div_int × div_frac` | Kết hợp phần nguyên và phần lẻ |
| `div_frac × carry` | Bao phủ cả có và không carry |
| `reset_phase × div_frac` | Reset tại nhiều trạng thái tích lũy |
| `baud_class × tick_interval` | Kiểm tra tốc độ thấp và cao |
| `update_condition × APB result` | Đảm bảo E4 và cập nhật hợp lệ |

### 9.3. Mục tiêu coverage

- 10/10 cấu hình chuẩn đã chạy trong regression mở rộng.
- Tất cả bin `div_frac` đã được hit.
- Cả carry=0 và carry=1 đã được hit.
- Các trạng thái reset mục tiêu đã được hit.
- Tất cả cross quan trọng được hit hoặc có waiver kèm lý do.
- Không dùng code coverage thay cho functional coverage.

Mục tiêu statement/branch coverage 90% được nêu ở tài liệu dự án là mục tiêu cấp kiểm chứng hệ thống; không tự động áp dụng thành ngưỡng bắt buộc riêng cho Unit-level `baud_gen` nếu chưa được nhóm dự án xác nhận.

---

## 10. File cấu hình `baudrate.hex`

Nếu testbench sử dụng `baudrate.hex`, cần kiểm tra tính hợp lệ của file trước khi chạy testcase.

### 10.1. Kiểm tra file

- File mở thành công.
- File không rỗng.
- Đọc đủ số cấu hình được khai báo.
- Không có dòng sai định dạng.
- Giá trị không vượt 16 bit.
- Tách đúng `div_int[11:0]` và `div_frac[15:12]`.
- Không chấp nhận `div_int=0` như cấu hình hợp lệ.

### 10.2. Xử lý lỗi

Ví dụ SystemVerilog:

```systemverilog
if (fd == 0)
    $fatal(1, "Cannot open baudrate.hex");

if (num_read != EXPECTED_CONFIG_COUNT)
    $fatal(1, "Invalid number of baud configurations");

if (baud_value[11:0] == 0)
    $fatal(1, "Invalid BAUD: div_int must be non-zero");
```

Đoạn mã trên là khung minh họa; cần điều chỉnh cách đọc file, kiểu biến và kiểm tra từng dòng theo format file thực tế.

**TBD:** Cần xác nhận file `baudrate.hex` hiện tại có đúng 10 dòng cấu hình theo bảng mục 6.3 hay không. Không kết luận nội dung file khi chưa kiểm tra file thực tế.

---

## 11. Regression và môi trường mô phỏng

### 11.1. Môi trường

- Simulator: Questa/ModelSim theo môi trường dự án.
- Ngôn ngữ testbench: SystemVerilog hoặc Verilog theo cấu trúc repository.
- Clock: `pclk` theo cấu hình dự án; bảng baud tham chiếu trong đặc tả dùng 25 MHz.
- Waveform: VCD hoặc định dạng waveform được simulator hỗ trợ.
- Mỗi testcase có timeout.
- Regression lưu seed, log, cấu hình và kết quả.

### 11.2. Regression tối thiểu

| Nhóm | Testcase |
|---|---|
| Reset | TC01, TC05, TC13 |
| Cấu hình chuẩn | TC02 |
| Phần nguyên | TC04 |
| Biên | TC07 |
| Accumulator | TC09 |
| Tick interval | TC10 |
| Random | TC08 |
| APB integration | TC06, TC11, TC12 |
| Reconfiguration | TC03 |

### 11.3. Timeout và log

Mỗi testcase phải:

- Có timeout theo số chu kỳ `pclk`.
- In tên testcase và cấu hình đang chạy.
- In seed nếu có random.
- Khi fail, ghi timestamp, khoảng tick kỳ vọng, khoảng tick thực tế và cấu hình BAUD.
- Kết thúc bằng một trạng thái rõ ràng: PASS hoặc FAIL.
- Regression tổng hợp số testcase pass/fail/timeout.

Không được coi việc tạo được VCD là bằng chứng DUT đúng.

---

## 12. Tiêu chí PASS/FAIL

### 12.1. PASS

Một testcase PASS khi:

1. Stimulus được thực thi đầy đủ.
2. Không có assertion failure.
3. Scoreboard không phát hiện sai lệch.
4. Không timeout.
5. Các expected result của testcase được kiểm tra đầy đủ.
6. Các điều kiện coverage tương ứng được ghi nhận.

### 12.2. FAIL

Một testcase FAIL nếu xảy ra ít nhất một trong các trường hợp:

- Sai khoảng cách tick.
- Sai tổng chu kỳ trong 16 khoảng tick.
- Sai trạng thái reset.
- `acc` hoặc `cnt` vi phạm miền hợp lệ.
- Tick sai theo contract.
- BAUD register cập nhật khi giao dịch phải bị từ chối.
- `pslverr` không đúng với E4/E5.
- Reference Model và DUT sai lệch.
- Testcase timeout.
- Không nạp được cấu hình đầu vào hợp lệ.

### 12.3. Sign-off checklist

| Hạng mục | Điều kiện |
|---|---|
| Test execution | 100% testcase trong regression đã thực thi |
| Scoreboard | `error_count = 0` |
| Assertions | Không có assertion failure |
| Standard baud | 7 tốc độ bắt buộc đạt; 3 tốc độ mở rộng có báo cáo riêng |
| Boundary | Đã kiểm tra `div_int` min/max và `div_frac` min/max |
| Reset | Đã kiểm tra idle, counting và tick boundary |
| Carry | Đã hit carry=0 và carry=1 |
| Tick interval | Đã kiểm tra đủ 16 khoảng bằng 17 mốc |
| APB integration | Đã kiểm tra reset BAUD, E4 và E5 |
| Random | Seed và log có thể tái hiện |
| Coverage | Đạt mục tiêu đã thống nhất; waiver được ghi rõ |
| Waveform | Có waveform cho testcase đại diện và mọi lỗi |
| Review | Các TBD về update policy và reset release đã được đóng |

---

## 13. Các điểm cần xác nhận trước khi đóng kế hoạch

Các mục sau không được tự giả định; cần xác nhận với RTL designer hoặc đặc tả chính thức:

| ID | Câu hỏi cần xác nhận | Ảnh hưởng |
|---|---|---|
| TBD-01 | `baud_gen` có cho phép `div_int/div_frac` đổi trực tiếp khi đang đếm không? | TC03 Unit-level |
| TBD-02 | Nếu input đổi khi `cnt != 0`, `cnt` và `acc` được giữ, reset hay cập nhật ở ranh giới nào? | Golden Model, scoreboard |
| TBD-03 | Tick ở hai chu kỳ `pclk` liên tiếp được biểu diễn thành hai mẫu HIGH liền nhau hay một dạng pulse khác? | Assertion, event counter |
| TBD-04 | Reset release có đồng bộ hóa trong `baud_gen` không? | Reset testcase |
| TBD-05 | Tên cổng và tên trạng thái thực tế trong RTL là gì? | Compile testbench |
| TBD-06 | File `baudrate.hex` hiện có format và số dòng chính xác ra sao? | File loader |
| TBD-07 | 10 cấu hình chuẩn có được yêu cầu chạy toàn bộ hay chỉ 7 cấu hình bắt buộc? | Regression/sign-off |

Đặc tả 1.1 đã xác nhận điều kiện ghi BAUD ở cấp APB: chỉ cập nhật khi `tx_done=1` và `rx_busy=0`. Điều đó không tự động giải quyết chính sách thay đổi input trực tiếp của Unit-level `baud_gen`.

---

## 14. Kết luận

Phiên bản 1.2 mở rộng kế hoạch từ kiểm tra các cấu hình baud danh định sang kiểm tra đầy đủ hơn về:

- Tính đúng đắn của bộ tích lũy phân số.
- Khoảng cách tick và tổng chu kỳ.
- Reset và giá trị biên.
- Tính độc lập của Reference Model.
- Dynamic reconfiguration theo đúng hợp đồng APB-UART.
- Functional coverage và regression sign-off.

**Điều kiện quan trọng trước khi triển khai:** Chốt các mục TBD-01 đến TBD-07, đặc biệt là chính sách cập nhật cấu hình và cách biểu diễn tick liên tiếp. Khi chưa chốt, không được biến các giả định đó thành expected result của scoreboard.

**Kết luận review:** Bản 1.2 là cơ sở triển khai testbench tốt hơn bản trước, nhưng chỉ được sign-off sau khi các TBD ảnh hưởng đến hành vi DUT được xác nhận và các testcase P0 đạt PASS.
