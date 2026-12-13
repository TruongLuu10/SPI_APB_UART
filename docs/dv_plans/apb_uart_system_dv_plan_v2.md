# APB-UART — DV plan từ specs, DUT là black box

> Cập nhật ngày 07/11/2026, thay thế cách tiếp cận của bản v2 trước.  
> Nguồn expected: [HD-APB-UART-tuong-tac.html](HD-APB-UART-tuong-tac.html).  
> Excel: [apb_uart_system_dv_plan_v2.xlsx](apb_uart_system_dv_plan_v2.xlsx).

## 1. Nguyên tắc lập kế hoạch

DV đọc specs, phân rã yêu cầu thành hành vi kiểm tra được, xây dựng kích thích và expected độc lập, sau đó mới kiểm DUT. Không dùng mô tả RTL, tên module con, FSM, net nội bộ hoặc kết quả DUT hiện tại để quyết định expected. Chỉ tác động và quan sát qua cổng/thanh ghi được spec công bố.

Bản trước đã trộn yêu cầu chức năng với thông tin triển khai và theo dõi công việc. Bản này chia nhỏ các chức năng, bỏ các cột code/script/owner/status/“theo v2”. Sheet 2 chỉ có đúng năm cột người dùng yêu cầu. Chưa chạy kế hoạch này, không gán kết quả Pass từ test cũ.

## 2. Phạm vi và quy ước

- Nhóm Lõi: APB, register, UART, CTS/RTS, IRQ, reset qua giao diện apb_uart. Nhóm Đóng gói: SPI bridge và pin Tiny Tapeout theo §2/§9. Việc có testcase đến từ specs, không phụ thuộc hiện đã có hay chưa có RTL.
- Mỗi testcase độc lập; thiết lập tiền điều kiện qua giao diện ngoài. TX monitor chờ trước khi ra lệnh start. Read response APB tại cạnh cuối ACCESS trước tác dụng cập nhật.
- Mặc định: pclk=25 MHz, 8N1 (CFG=0x03), BAUD=0x900D, RX idle=1, CTS cho phép, IER=0 nếu bài không nêu khác. Riêng kiểm default phải đọc trước khi ghi 8N1: CFG reset=0 là 5N1.
- Framing thử đủ 24 dạng: N=5/6/7/8 × parity=None/Even/Odd × stop=1/2 tại 7 baud bắt buộc. Dữ liệu gồm 00/FF/55/AA, mẫu không đối xứng, XOR0/1, walking-one và random có seed. Chức năng baud cao được ghi rõ là cộng điểm, không thay thế phần bắt buộc.

### Thời gian và oracle độc lập

`D=div_int+div_frac/16`, `Q=16×div_int+div_frac`, `Tbit=Q×40 ns`, `baud=25 MHz/Q`. Tại BAUD=0x900D: Q=217, Tbit=8680 ns. RX lệch δ dùng `T_EXT=Tbit/(1+δ)`, tính từ register map/công thức spec, không lấy tick hoặc waveform DUT để lái BFM. `CFG=(N−5)|((S−1)<<2)|(parity_en<<3)|(even<<4)|(tx_dis<<5)|(rx_dis<<6)`. Ví dụ 7E1=0x1A, 8O1=0x0B, 8E2=0x1F. Parity tính độc lập trên N bit thấp.

### Điều kiện dừng

Dừng khi đã đủ sự kiện và kiểm tra kết quả; mismatch hoặc quá thời hạn chờ sự kiện bắt buộc là Fail. Giới hạn 2 pclk reset/≤2 pclk IRQ là yêu cầu spec. Watchdog chống treo chỉ là tham số của môi trường test: mặc định 4 pclk/giao dịch APB; 2 Tframe+16 Tclk/sự kiện UART; 2 khung SPI+16 Tclk/giao dịch SPI. Bài burst nhân budget theo số frame, mỗi lần quét có timeout riêng. Bài cố ý cấm phát/nhận dừng thành công khi hết cửa sổ quan sát mà không có sự kiện bị cấm, khác với thiếu sự kiện bắt buộc.

Các cờ qua STAT phải xét cửa sổ sample APB; không khẳng định đo chính xác cạnh nội bộ bằng polling thưa. Kết quả chưa có yêu cầu rõ trong specs phải phản hồi bên spec trước khi gán expected.

## 3. Điểm cần phản hồi bên specs


| ID | Vấn đề | Nội dung chưa rõ | Việc cần chốt |
| --- | --- | --- | --- |
| SPEC-01 | RTS sau reset | §2 nói sau reset RTS=1; §11 nói RX được bật và buffer rỗng thì RTS=0, CFG reset=0. §12 cũng ghi RTS=1 khi reset mềm. | Bên spec chỉ rõ cửa sổ reset và điều kiện/mốc chuyển RTS. Không thay expected để khớp DUT. |
| SPEC-02 | E3 với PSTRB không chọn byte dữ liệu | Bảng E3 và minh họa chưa thống nhất hết cho TXDATA busy nhưng không chọn byte0. | Chốt response cho lane chỉ RFU; bài E3 hiện dùng lane0 có yêu cầu rõ. |
| SPEC-03 | Read RXDATA trùng hoàn tất byte mới | Chưa nêu ưu tiên chính xác của đọc-xóa và nhận byte mới tại cùng cạnh. | Chốt data trả về, byte giữ lại, rx_done và overrun; sau đó mới thêm expected cho testcase đồng thời. |
| SPEC-04 | Disable và lệnh/khung tại biên | Spec nêu tắt TX/RX nhưng chưa quy định hết phản hồi bus/start hoặc đổi disable giữa frame. | Chỉ kiểm bảo đảm rõ: đã disable thì không phát/nhận. Không gán no-op hay mã lỗi từ hành vi DUT. |

Không lấy hành vi RTL để lấp các chỗ thiếu/mâu thuẫn trên. Sau khi specs được chốt, cập nhật oracle và thêm testcase tương ứng.

## 4. Chức năng chi tiết


| ID chức năng | Nhóm chức năng | Chức năng chi tiết | Hành vi yêu cầu theo specs | Nguồn specs |
| --- | --- | --- | --- | --- |
| FN_001 | Lõi — Giao dịch APB | Bỏ qua ghi khi PSEL=0 | DUT không nhận giao dịch APB khi chưa được chọn. | §8 |
| FN_002 | Lõi — Giao dịch APB | Không commit ghi tại SETUP | Thanh ghi chỉ thay đổi ở cạnh kết thúc ACCESS. | §8 |
| FN_003 | Lõi — Giao dịch APB | PREADY luôn bằng 1 | APB không có wait-state; mỗi truyền gồm một SETUP và một ACCESS. | §1, §2, §8 |
| FN_004 | Lõi — Giao dịch APB | Đọc đúng register trong ACCESS | PRDATA trả dữ liệu của địa chỉ được chọn trong ACCESS. | §4, §8 |
| FN_005 | Lõi — Giao dịch APB | APB back-to-back giữ PSEL | Các giao dịch liên tiếp được phân biệt bằng SETUP/ACCESS riêng. | §8 |
| FN_006 | Lõi — Giá trị reset | Khôi phục giá trị reset của TXDATA | TXDATA tại 0x000 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_007 | Lõi — Giá trị reset | Khôi phục giá trị reset của RXDATA | RXDATA tại 0x004 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_008 | Lõi — Giá trị reset | Khôi phục giá trị reset của CFG | CFG tại 0x008 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_009 | Lõi — Giá trị reset | Khôi phục giá trị reset của CTRL | CTRL tại 0x00C đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_010 | Lõi — Giá trị reset | Khôi phục giá trị reset của STAT | STAT tại 0x010 đọc bằng 0x00000001; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_011 | Lõi — Giá trị reset | Khôi phục giá trị reset của BAUD | BAUD tại 0x014 đọc bằng 0x0000900D; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_012 | Lõi — Giá trị reset | Khôi phục giá trị reset của IER | IER tại 0x018 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | §4, §12 |
| FN_013 | Lõi — Reset cứng | TX về mức nghỉ khi reset | PRESETn active-low bất đồng bộ; reset đưa TX về 1. | §2 |
| FN_014 | Lõi — Reset cứng | Reset xóa IRQ | IRQ sau reset bằng 0. | §2 |
| FN_015 | Lõi — Reset cứng | Giá trị reset của response APB | Sau reset, PREADY=1 và PSLVERR=0. | §2 |
| FN_016 | Lõi — Reset cứng | RTS sau reset theo yêu cầu reset | §2 yêu cầu RTS_n=1 sau reset; cần đối chiếu mâu thuẫn với quy tắc hoạt động tại §11. | §2, §11 |
| FN_017 | Lõi — Thanh ghi | Ghi/đọc field hữu hiệu của TXDATA | TXDATA lưu đúng field có mask 0x000000FF. | §4 |
| FN_018 | Lõi — Thanh ghi | RFU của TXDATA không tác dụng | Bit ngoài mask 0x000000FF ghi không tác dụng, đọc bằng 0. | §4 |
| FN_019 | Lõi — Thanh ghi | Ghi/đọc field hữu hiệu của CFG | CFG lưu đúng field có mask 0x0000007F. | §4 |
| FN_020 | Lõi — Thanh ghi | RFU của CFG không tác dụng | Bit ngoài mask 0x0000007F ghi không tác dụng, đọc bằng 0. | §4 |
| FN_021 | Lõi — Thanh ghi | Ghi/đọc field hữu hiệu của BAUD | BAUD lưu đúng field có mask 0x0000FFFF. | §4 |
| FN_022 | Lõi — Thanh ghi | RFU của BAUD không tác dụng | Bit ngoài mask 0x0000FFFF ghi không tác dụng, đọc bằng 0. | §4 |
| FN_023 | Lõi — Thanh ghi | Ghi/đọc field hữu hiệu của IER | IER lưu đúng field có mask 0x00000007. | §4 |
| FN_024 | Lõi — Thanh ghi | RFU của IER không tác dụng | Bit ngoài mask 0x00000007 ghi không tác dụng, đọc bằng 0. | §4 |
| FN_025 | Lõi — Thanh ghi | Ghi TXDATA qua byte 0 | PSTRB[0] chọn TXDATA[7:0]. | §4, §8, §12 |
| FN_026 | Lõi — Thanh ghi | Byte cao không ghi TXDATA | Byte 1/2/3 của TXDATA là RFU. | §4, §8, §12 |
| FN_027 | Lõi — Thanh ghi | CFG chỉ ghi qua byte 0 | Field CFG[6:0] nằm ở byte 0. | §4, §8, §12 |
| FN_028 | Lõi — Thanh ghi | Ghi riêng byte thấp BAUD | PSTRB[0] thay BAUD[7:0], giữ BAUD[15:8]. | §4, §8, §12 |
| FN_029 | Lõi — Thanh ghi | Ghi riêng byte cao BAUD | PSTRB[1] thay BAUD[15:8], gồm div_frac và div_int[11:8]. | §4, §8, §12 |
| FN_030 | Lõi — Thanh ghi | Byte 2/3 không ghi BAUD | BAUD[31:16] là RFU. | §4, §8, §12 |
| FN_031 | Lõi — Thanh ghi | IER chỉ ghi qua byte 0 | Field IER[2:0] nằm ở byte 0. | §4, §8, §12 |
| FN_032 | Lõi — Thanh ghi | PSTRB=0 không cập nhật RW | Không byte nào được chọn thì field ghi được không đổi. | §4, §8, §12 |
| FN_033 | Lõi — Thanh ghi | CTRL đọc 0 sau start | CTRL.start_tx là lệnh, đọc trả 0. | §4, §8, §12 |
| FN_034 | Lõi — Thanh ghi | CTRL đọc 0 sau reset mềm | CTRL.soft_rst đọc trả 0. | §4, §8, §12 |
| FN_035 | Lõi — Thanh ghi | RFU của CTRL không start/reset | Chỉ CTRL[0] và CTRL[8] là lệnh. | §4, §8, §12 |
| FN_036 | Lõi — Thanh ghi | STAT phản chiếu TX disable | STAT[4] là bản sao CFG.tx_dis. | §4, §8, §12 |
| FN_037 | Lõi — Thanh ghi | STAT phản chiếu RX disable | STAT[5] là bản sao CFG.rx_dis. | §4, §8, §12 |
| FN_038 | Lõi — Thanh ghi | Đọc STAT không xóa cờ | STAT read không acknowledge rx_done hoặc các lỗi. | §4, §8, §12 |
| FN_039 | Lõi — Đọc xóa cờ | RXDATA read xóa rx_done | RXDATA read xóa STAT[1] (rx_done). | §4, §12 |
| FN_040 | Lõi — Đọc xóa cờ | RXDATA read xóa parity_err | RXDATA read xóa STAT[2] (parity_err). | §4, §12 |
| FN_041 | Lõi — Đọc xóa cờ | RXDATA read xóa frame_err | RXDATA read xóa STAT[6] (frame_err). | §4, §12 |
| FN_042 | Lõi — Đọc xóa cờ | RXDATA read xóa overrun | RXDATA read xóa STAT[7] (overrun). | §4, §12 |
| FN_043 | Lõi — Đọc xóa cờ | Một lần read xóa cả bốn cờ | RXDATA read đồng thời xóa rx_done/parity_err/frame_err/overrun. | §4, §12 |
| FN_044 | Lõi — Lỗi APB | E2 khi ghi RXDATA | RXDATA là RO; ghi vào phải báo E2. | §8 |
| FN_045 | Lõi — Lỗi APB | E2 khi ghi STAT | STAT là RO; ghi vào phải báo E2. | §8 |
| FN_046 | Lõi — Lỗi APB | E1 địa chỉ không căn 4 byte | Địa chỉ không hợp lệ, kể cả unaligned, báo E1. | §8 |
| FN_047 | Lõi — Lỗi APB | E1 địa chỉ ngoài bảng | Chỉ 0x000/004/008/00C/010/014/018 là hợp lệ. | §8 |
| FN_048 | Lõi — Lỗi APB | E3 ghi TXDATA khi TX bận | Ghi TXDATA khi tx_done=0 phải báo E3. | §8 |
| FN_049 | Lõi — Lỗi APB | E3 start khi TX bận | CTRL.start_tx với lane 0 khi tx_done=0 phải báo E3. | §8 |
| FN_050 | Lõi — Lỗi APB | E4 đổi CFG khi TX bận | Ghi field hữu hiệu CFG khi tx_done=0 báo E4. | §8 |
| FN_051 | Lõi — Lỗi APB | E4 đổi CFG khi RX bận | Ghi field hữu hiệu CFG khi rx_busy=1 báo E4. | §8 |
| FN_052 | Lõi — Lỗi APB | E4 đổi BAUD khi TX bận | Ghi field hữu hiệu BAUD khi tx_done=0 báo E4. | §8 |
| FN_053 | Lõi — Lỗi APB | E4 đổi BAUD khi RX bận | Ghi field hữu hiệu BAUD khi rx_busy=1 báo E4. | §8 |
| FN_054 | Lõi — Lỗi APB | CFG chỉ RFU không báo E4 | E4 CFG chỉ xét PSTRB[0]. | §8 |
| FN_055 | Lõi — Lỗi APB | BAUD chỉ RFU không báo E4 | E4 BAUD chỉ xét PSTRB[0] hoặc [1]. | §8 |
| FN_056 | Lõi — Lỗi APB | E5 ghi BAUD có div_int=0 | BAUD sau ghi phải có div_int≥1. | §8 |
| FN_057 | Lõi — Lỗi APB | E5 sau merge byte thấp | E5 xét div_int sau byte-strobe merge. | §8 |
| FN_058 | Lõi — Lỗi APB | E5 sau merge byte cao | Byte cao có thể làm merged div_int về 0. | §8 |
| FN_059 | Lõi — Lỗi APB | Merge BAUD hợp lệ dù byte mới bằng 0 | E5 không xét riêng byte PWDATA. | §8 |
| FN_060 | Lõi — Lỗi APB | Lệnh APB lỗi không gây side effect | Giao dịch lỗi không commit hoặc kích hoạt hành động. | §8 |
| FN_061 | Lõi — TX | TX idle bằng 1 | Đường TX có mức nghỉ 1. | §2, §6 |
| FN_062 | Lõi — TX | Ghi dữ liệu không tự phát | TXDATA lưu dữ liệu; CTRL.start_tx ra lệnh phát. | §4, §11 |
| FN_063 | Lõi — TX | Start bit mức 0 đủ một bit | Khung bắt đầu bằng start bit 0 dài Tbit. | §5–6 |
| FN_064 | Lõi — TX | TX phát LSB trước | Bit thấp nhất được phát trước. | §6 |
| FN_065 | Lõi — TX | Phát đúng 5 bit thấp | CFG.data_bits=00 chọn 5 bit dữ liệu. | §4, §6 |
| FN_066 | Lõi — TX | Phát đúng 6 bit thấp | CFG.data_bits=01 chọn 6 bit dữ liệu. | §4, §6 |
| FN_067 | Lõi — TX | Phát đúng 7 bit thấp | CFG.data_bits=10 chọn 7 bit dữ liệu. | §4, §6 |
| FN_068 | Lõi — TX | Phát đúng 8 bit thấp | CFG.data_bits=11 chọn 8 bit dữ liệu. | §4, §6 |
| FN_069 | Lõi — TX | TX không chèn parity khi tắt | Parity_en=0 thì không có bit parity. | §4, §6 |
| FN_070 | Lõi — TX | Phát parity chẵn | Parity_en=1, parity_type=1 chọn parity chẵn. | §4, §6 |
| FN_071 | Lõi — TX | Phát parity lẻ | Parity_en=1, parity_type=0 chọn parity lẻ. | §4, §6 |
| FN_072 | Lõi — TX | Bit bị che không tham gia parity | Khi N<8, parity chỉ tính trên N bit được phát. | §6 |
| FN_073 | Lõi — TX | Phát đủ 1 stop bit | stop_bits=0 chọn 1 stop bit mức 1, mỗi bit dài Tbit. | §4, §6 |
| FN_074 | Lõi — TX | Phát đủ 2 stop bit | stop_bits=1 chọn 2 stop bit mức 1, mỗi bit dài Tbit. | §4, §6 |
| FN_075 | Lõi — TX | tx_done hạ sau nhận start | Sau CTRL.start_tx, tx_done xuống 0 ở chu kỳ sau. | §11 |
| FN_076 | Lõi — TX | tx_done lên sau stop cuối | tx_done lên 1 cuối stop cuối trong ≤2 pclk. | §11 |
| FN_077 | Lõi — TX | Phát ba byte đúng thứ tự | Một byte đệm TX được phục vụ theo trình tự chờ rảnh/ghi/start. | §11 |
| FN_078 | Lõi — CTS | CTS cao chặn start | CTS_n=1 giữ TX=1 và tx_done=0 sau nhận start. | §11 |
| FN_079 | Lõi — CTS | CTS thấp giải phóng yêu cầu chờ | Khi CTS_n=0, yêu cầu đang chờ được phát. | §11 |
| FN_080 | Lõi — CTS | CTS đổi giữa frame không cắt frame | CTS chỉ được xét trước start; frame đã bắt đầu phải phát hết. | §11 |
| FN_081 | Lõi — TX disable | Disable TX ngăn phát | CFG.tx_dis=1 tắt bộ phát. | §4 |
| FN_082 | Lõi — TX disable | Enable TX lại cho phép phát | CFG.tx_dis=0 cho phép phát. | §4, §11 |
| FN_083 | Lõi — RX | Nhận 5 bit và zero-extend | RXDATA giữ 5 bit nhận, bit cao bằng 0. | §4, §7 |
| FN_084 | Lõi — RX | Nhận 6 bit và zero-extend | RXDATA giữ 6 bit nhận, bit cao bằng 0. | §4, §7 |
| FN_085 | Lõi — RX | Nhận 7 bit và zero-extend | RXDATA giữ 7 bit nhận, bit cao bằng 0. | §4, §7 |
| FN_086 | Lõi — RX | Nhận 8 bit và zero-extend | RXDATA giữ 8 bit nhận, bit cao bằng 0. | §4, §7 |
| FN_087 | Lõi — RX | RX giải mã LSB trước | UART nhận LSB trước. | §1, §6–7 |
| FN_088 | Lõi — RX | RX không đòi parity khi tắt | Parity_en=0 không có vị trí parity. | §4, §7 |
| FN_089 | Lõi — RX | Nhận parity chẵn đúng | Parity_en1, type=1 nhận parity chẵn. | §4, §7 |
| FN_090 | Lõi — RX | Nhận parity lẻ đúng | Parity_en1, type=0 nhận parity lẻ. | §4, §7 |
| FN_091 | Lõi — RX | Nhận khung 1 stop đúng | Cấu hình 1 stop phải kiểm đủ mọi stop. | §7 |
| FN_092 | Lõi — RX | Nhận khung 2 stop đúng | Cấu hình 2 stop phải kiểm đủ mọi stop. | §7 |
| FN_093 | Lõi — RX | rx_busy báo đang nhận | STAT[3] phản ánh đang nhận frame. | §3, §7, §11 |
| FN_094 | Lõi — RX | rx_done giữ byte chưa đọc | rx_done lên trong ≤1 bit sau mẫu stop cuối và giữ đến read/reset. | §3, §7, §11 |
| FN_095 | Lõi — RX | Nhận liên tiếp không mất start | Bộ thu về sẵn sàng sau mẫu stop cuối để bắt frame tiếp theo. | §3, §7, §11 |
| FN_096 | Lõi — RX | Glitch dưới0,4 bit không tạo ký tự | Xung thấp ngắn hơn0,4 bit không tạo khung. | §3, §7, §11 |
| FN_097 | Lõi — RX | Thu lại sau start giả | Xung start giả không làm mất khả năng nhận khung tốt kế tiếp. | §3, §7, §11 |
| FN_098 | Lõi — Lỗi UART | Báo parity chẵn sai | Ký tự sai parity phải được phản ánh bằng STAT.parity_err. | §4, §7 |
| FN_099 | Lõi — Lỗi UART | Báo parity lẻ sai | Ký tự sai parity phải được phản ánh bằng STAT.parity_err. | §4, §7 |
| FN_100 | Lõi — Lỗi UART | Frame error tại stop1 | Stop bất kỳ bằng 0 phải set frame_err. | §4, §7, §11 |
| FN_101 | Lõi — Lỗi UART | Frame error riêng stop2 | Hai stop phải kiểm cả stop2. | §4, §7, §11 |
| FN_102 | Lõi — Lỗi UART | Thu lại sau lỗi parity/stop | Sau tiêu thụ byte lỗi vẫn nhận frame tốt. | §4, §7, §11 |
| FN_103 | Lõi — Lỗi UART | Set overrun khi byte cũ chưa đọc | Khung mới hoàn tất khi rx_done=1 gây overrun. | §4, §7, §11 |
| FN_104 | Lõi — Lỗi UART | Overrun giữ byte cũ, bỏ byte mới | RXDATA giữ ký tự cũ khi overrun. | §4, §7, §11 |
| FN_105 | Lõi — Lỗi UART | Không overrun nếu đọc từng byte kịp | Read RXDATA giải phóng buffer một ký tự. | §4, §7, §11 |
| FN_106 | Lõi — RX disable | Disable RX chặn ký tự mới | CFG.rx_dis1 tắt RX và RTS=1. | §4 |
| FN_107 | Lõi — RX disable | Enable RX lại cho phép nhận | CFG.rx_dis=0 cho phép nhận khi buffer rỗng. | §4, §11 |
| FN_108 | Lõi — RTS | RTS khi rx_dis=0, rx_done=0 | Trong hoạt động bình thường, tổ hợp này cho RTS=0. | §4, §11 |
| FN_109 | Lõi — RTS | RTS khi rx_dis=0, rx_done=1 | Trong hoạt động bình thường, tổ hợp này cho RTS=1. | §4, §11 |
| FN_110 | Lõi — RTS | RTS khi rx_dis=1, rx_done=0 | Trong hoạt động bình thường, tổ hợp này cho RTS=1. | §4, §11 |
| FN_111 | Lõi — RTS | RTS khi rx_dis=1, rx_done=1 | Trong hoạt động bình thường, tổ hợp này cho RTS=1. | §4, §11 |
| FN_112 | Lõi — RTS | Đọc RXDATA trả RTS về sẵn sàng | RX enabled, đọc byte xong giải phóng báo đầy. | §11 |
| FN_113 | Lõi — IRQ | Enable TX khi nguồn đã set | IRQ mức lên khi nguồn TX và enable cùng1. | §12 |
| FN_114 | Lõi — IRQ | Enable RX khi nguồn đã set | IRQ mức lên khi nguồn RX và enable cùng1. | §12 |
| FN_115 | Lõi — IRQ | TX done tạo IRQ | IER[0]&tx_done là nguồn IRQ. | §12 |
| FN_116 | Lõi — IRQ | RX done tạo IRQ | IER[1]&rx_done là nguồn IRQ. | §12 |
| FN_117 | Lõi — IRQ | IER=0 che mọi nguồn | Nguồn không enable không tạo IRQ. | §12 |
| FN_118 | Lõi — IRQ | Tắt mask hạ IRQ | IRQ phản ánh mask mới trong≤2 pclk. | §12 |
| FN_119 | Lõi — IRQ | Read RXDATA hạ IRQ RX/lỗi | Read-clear loại nguồn RX/lỗi nếu không còn nguồn enabled khác. | §12 |
| FN_120 | Lõi — IRQ | Giữ IRQ nếu còn TX done enabled | IRQ là OR mức, không ACK chung cho mọi nguồn. | §12 |
| FN_121 | Lõi — IRQ | Read STAT không ACK IRQ | STAT read không clear nguồn. | §12 |
| FN_122 | Lõi — IRQ | Đủ 8 mask tuân thủ phương trình IRQ | IRQ=(IER[0]&tx_done)\|(IER[1]&rx_done)\|(IER[2]&(parity_err\|frame_err\|overrun)). | §12 |
| FN_123 | Lõi — IRQ | parity_err tạo error IRQ | IER[2]&parity_err tạo nguồn ngắt lỗi. | §12 |
| FN_124 | Lõi — IRQ | frame_err tạo error IRQ | IER[2]&frame_err tạo nguồn ngắt lỗi. | §12 |
| FN_125 | Lõi — IRQ | overrun tạo error IRQ | IER[2]&overrun tạo nguồn ngắt lỗi. | §12 |
| FN_126 | Lõi — Reset mềm | Reset mềm cần chọn lane 1 | CTRL.soft_rst ở bit 8 thuộc byte1. | §4, §12 |
| FN_127 | Lõi — Reset mềm | Reset mềm hủy TX | Soft reset hủy frame TX, TX về1. | §4, §12 |
| FN_128 | Lõi — Reset mềm | Reset mềm hủy RX | Soft reset hủy frame RX và trạng thái nhận. | §4, §12 |
| FN_129 | Lõi — Reset mềm | Reset mềm xóa IRQ | Reset IER/cờ làm IRQ về 0. | §4, §12 |
| FN_130 | Lõi — Reset mềm | Reset mềm hoàn tất trong 2 pclk | Các tác dụng reset hoàn tất trong 2 pclk từ nhận lệnh. | §4, §12 |
| FN_131 | Lõi — Reset mềm | Nhận APB từ chu kỳ3 | Từ chu kỳ thứ3 sau reset mềm nhận APB bình thường. | §4, §12 |
| FN_132 | Lõi — Reset mềm | Reset mềm thắng start đồng thời | Soft_rst1 và start_tx1 trong cùng lệnh thì reset thắng. | §4, §12 |
| FN_133 | Lõi — Reset mềm | Soft reset không báo PSLVERR | Yêu cầu reset mềm hợp lệ không báo lỗi APB. | §4, §12 |
| FN_134 | Lõi — Reset mềm | RTS khi reset mềm hủy hoạt động nhận | §12 yêu cầu soft reset hủy frame và đưa RTS_n=1. | §12 |
| FN_135 | Lõi — Baud | TX tại 2400 baud | BAUD=0x128B cho Tbit=10417 pclk=416680 ns tại 25 MHz. | §1, §5 |
| FN_136 | Lõi — Baud | RX tại 2400 baud | BAUD=0x128B phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_137 | Lõi — Baud | TX tại 4800 baud | BAUD=0x8145 cho Tbit=5208 pclk=208320 ns tại 25 MHz. | §1, §5 |
| FN_138 | Lõi — Baud | RX tại 4800 baud | BAUD=0x8145 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_139 | Lõi — Baud | TX tại 9600 baud | BAUD=0xC0A2 cho Tbit=2604 pclk=104160 ns tại 25 MHz. | §1, §5 |
| FN_140 | Lõi — Baud | RX tại 9600 baud | BAUD=0xC0A2 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_141 | Lõi — Baud | TX tại 19200 baud | BAUD=0x6051 cho Tbit=1302 pclk=52080 ns tại 25 MHz. | §1, §5 |
| FN_142 | Lõi — Baud | RX tại 19200 baud | BAUD=0x6051 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_143 | Lõi — Baud | TX tại 38400 baud | BAUD=0xB028 cho Tbit=651 pclk=26040 ns tại 25 MHz. | §1, §5 |
| FN_144 | Lõi — Baud | RX tại 38400 baud | BAUD=0xB028 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_145 | Lõi — Baud | TX tại 57600 baud | BAUD=0x201B cho Tbit=434 pclk=17360 ns tại 25 MHz. | §1, §5 |
| FN_146 | Lõi — Baud | RX tại 57600 baud | BAUD=0x201B phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_147 | Lõi — Baud | TX tại 115200 baud | BAUD=0x900D cho Tbit=217 pclk=8680 ns tại 25 MHz. | §1, §5 |
| FN_148 | Lõi — Baud | RX tại 115200 baud | BAUD=0x900D phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_149 | Lõi — Baud — cộng điểm | TX tại 230400 baud — cộng điểm | BAUD=0xD006 cho Tbit=109 pclk=4360 ns tại 25 MHz. | §1, §5 |
| FN_150 | Lõi — Baud — cộng điểm | RX tại 230400 baud — cộng điểm | BAUD=0xD006 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_151 | Lõi — Baud — cộng điểm | TX tại 460800 baud — cộng điểm | BAUD=0x6003 cho Tbit=54 pclk=2160 ns tại 25 MHz. | §1, §5 |
| FN_152 | Lõi — Baud — cộng điểm | RX tại 460800 baud — cộng điểm | BAUD=0x6003 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_153 | Lõi — Baud — cộng điểm | TX tại 921600 baud — cộng điểm | BAUD=0xB001 cho Tbit=27 pclk=1080 ns tại 25 MHz. | §1, §5 |
| FN_154 | Lõi — Baud — cộng điểm | RX tại 921600 baud — cộng điểm | BAUD=0xB001 phải nhận đúng tốc độ tương ứng. | §1, §5, §7 |
| FN_155 | Lõi — Dung sai RX | RX khi bên phát lệch -2% | Chịu tốc độ bên phát lệch -2% cho24 dạng. | §7 |
| FN_156 | Lõi — Dung sai RX | RX khi bên phát lệch +2% | Chịu tốc độ bên phát lệch +2% cho24 dạng. | §7 |
| FN_157 | Lõi — Đồng thời TX/RX | Hai luồng dữ liệu độc lập đồng thời | Mỗi chiều có một đệm ký tự, hai chiều làm việc đồng thời. | §1, §11 |
| FN_158 | Lõi — Đồng thời TX/RX | Reset khi hai chiều cùng hoạt động | Reset đưa toàn hệ thống về trạng thái quy định. | §2, §12 |
| FN_159 | Đóng gói — SPI | SPI mode0, MSB trước,56 bit | CPOL0/CPHA0, MSB trước; CS thấp cho khung7 byte. | §9 |
| FN_160 | Đóng gói — SPI | cmd[7] chọn read/write | cmd7=1 write,0 read. | §9 |
| FN_161 | Đóng gói — SPI | cmd[3:0] chọn register | Index0…6 tương ứng paddr4×index. | §9 |
| FN_162 | Đóng gói — SPI | Reserved command báo cmd_err | cmd[6:4]≠000 không sinh APB, B6.cmd_err1. | §9 |
| FN_163 | Đóng gói — SPI | Index>6 trả PSLVERR | Index>6 gây E1 từ APB, B6[0]=1. | §9 |
| FN_164 | Đóng gói — SPI | B1 turnaround trả0 | B1 là byte turnaround, MISO=0. | §9 |
| FN_165 | Đóng gói — SPI | B2…B5 truyền data ghi32 bit | MOSI B2…B5 mang PWDATA, MSB trước. | §9 |
| FN_166 | Đóng gói — SPI | B2…B5 trả data đọc32 bit | MISO B2…B5 mang PRDATA đã chốt. | §9 |
| FN_167 | Đóng gói — SPI | Read có hiệu lực sau bit 8 | Read APB sau cạnh lên8; chốt trong B1 trước bit 16. | §9 |
| FN_168 | Đóng gói — SPI | Write có hiệu lực sau bit 48 | Write APB sau cạnh lên48 khi đã đủ dữ liệu. | §9 |
| FN_169 | Đóng gói — SPI | B6 trả cmd_err và pslverr đúng vị trí | B6[1]=cmd_err; B6[0]=pslverr, ở bit 55. | §9 |
| FN_170 | Đóng gói — SPI | CS abort write trước bit 48 | Write chưa tới48 bị hủy khiCS lên. | §9 |
| FN_171 | Đóng gói — SPI | CS abort không hoàn tác read đã commit | Read đã chạy ở bit 8 vẫn có tác dụng phụ. | §9 |
| FN_172 | Đóng gói — SPI | MISO=0 khiCS=1 | MISO bằng 0 khi không chọn SPI. | §9 |
| FN_173 | Đóng gói — SPI | SPI ở tốc độ tối đa cho phép | fSCLK≤fpclk/10=2,5 MHz ở 25 MHz. | §9 |
| FN_174 | Đóng gói — SPI | B0 phản hồi bằng 0 trên MISO | Theo bảng khung SPI, byte B0 trên MISO bằng 0x00. | §9 |
| FN_175 | Đóng gói — SPI | MISO ở B2…B5 bằng 0 cho lệnh ghi | Theo bảng khung SPI, lệnh write không trả PRDATA ở B2…B5. | §9 |
| FN_176 | Đóng gói — SPI | CS abort trước bit 8 không thực hiện đọc RXDATA | Read APB chỉ bắt đầu sau cạnh lên SCLK thứ 8. | §9 |
| FN_177 | Đóng gói — Chân Tiny Tapeout | RX tại ui_in[0] | Pin map quy định RX tại ui_in[0]. | §2 |
| FN_178 | Đóng gói — Chân Tiny Tapeout | CTS_n tại ui_in[1] | Pin map quy định CTS_n tại ui_in[1]. | §2 |
| FN_179 | Đóng gói — Chân Tiny Tapeout | SPI CS_n tại ui_in[2] | Pin map quy định SPI CS_n tại ui_in[2]. | §2 |
| FN_180 | Đóng gói — Chân Tiny Tapeout | SPI SCLK tại ui_in[3] | Pin map quy định SPI SCLK tại ui_in[3]. | §2 |
| FN_181 | Đóng gói — Chân Tiny Tapeout | SPI MOSI tại ui_in[4] | Pin map quy định SPI MOSI tại ui_in[4]. | §2 |
| FN_182 | Đóng gói — Chân Tiny Tapeout | TX tại uo_out[0] | Pin map quy định TX tại uo_out[0]. | §2 |
| FN_183 | Đóng gói — Chân Tiny Tapeout | RTS_n tại uo_out[1] | Pin map quy định RTS_n tại uo_out[1]. | §2 |
| FN_184 | Đóng gói — Chân Tiny Tapeout | SPI MISO tại uo_out[2] | Pin map quy định SPI MISO tại uo_out[2]. | §2 |
| FN_185 | Đóng gói — Chân Tiny Tapeout | tx_done tại uo_out[3] | Pin map quy định tx_done tại uo_out[3]. | §2 |
| FN_186 | Đóng gói — Chân Tiny Tapeout | rx_done tại uo_out[4] | Pin map quy định rx_done tại uo_out[4]. | §2 |
| FN_187 | Đóng gói — Chân Tiny Tapeout | parity_err tại uo_out[5] | Pin map quy định parity_err tại uo_out[5]. | §2 |
| FN_188 | Đóng gói — Chân Tiny Tapeout | IRQ tại uo_out[6] | Pin map quy định IRQ tại uo_out[6]. | §2 |
| FN_189 | Đóng gói — Chân Tiny Tapeout | Uio không bật output | uio không dùng, uio_oe=0. | §2 |
| FN_190 | Đóng gói — Chân Tiny Tapeout | Clock/reset wrapper điều khiển hệ thống | clk nối clock hệ thống, rst_n là reset active-low. | §2 |
| FN_191 | Đóng gói — Chân Tiny Tapeout | Chân dự phòng khi không DFT | Nếu không DFT, các chân dự phòng được nối về hằng. | §2 |

## 5. DV plan — năm cột


### Lõi — Giao dịch APB


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_001 — Bỏ qua ghi khi PSEL=0 | FN_001 — Bỏ qua ghi khi PSEL=0 | Ghi TXDATA=0x35 hợp lệ. Giữ PSEL=0, thay PWRITE/PADDR/PWDATA/PSTRB giống lệnh ghi TXDATA=0xCA trong 4 pclk; đọc lại. | TXDATA vẫn 0x35, không tự phát ký tự. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_002 — Không commit ghi tại SETUP | FN_002 — Không commit ghi tại SETUP | TXDATA=0x35. Đưa lệnh ghi 0xCA vào SETUP và kiểm trước ACCESS; sau đó hoàn tất ACCESS hợp lệ. | SETUP không cập nhật; sau cạnh kết thúc ACCESS, đọc lại được 0xCA. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_003 — PREADY luôn bằng 1 | FN_003 — PREADY luôn bằng 1 | Đọc/ghi các địa chỉ hợp lệ và thực hiện giao dịch lỗi; quan sát PREADY ở từng pha. | PREADY=1, kể cả khi trả PSLVERR; không kéo dài ACCESS do DUT chưa sẵn sàng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_004 — Đọc đúng register trong ACCESS | FN_004 — Đọc đúng register trong ACCESS | Khi rảnh, ghi TXDATA=0xA5, CFG=0x03, BAUD=0x900D, IER=0x02; đọc từng địa chỉ. Lấy response tại cạnh cuối ACCESS trước tác dụng cập nhật. | Đọc đúng giá trị của register hiện tại, không trả dữ liệu địa chỉ trước. Không áp đặt PRDATA ngoài ACCESS vì spec không quy định. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_005 — APB back-to-back giữ PSEL | FN_005 — APB back-to-back giữ PSEL | Giữ PSEL=1; ghi/đọc TXDATA, ghi/đọc CFG; PENABLE hạ ở SETUP giữa các ACCESS. | Mỗi giao dịch có một kết quả đúng; không commit lặp, bỏ lệnh hoặc nhầm địa chỉ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Giá trị reset


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_006 — Khôi phục giá trị reset của TXDATA — Reset cứng | FN_006 — Khôi phục giá trị reset của TXDATA | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc TXDATA. Không ghi cấu hình 8N1 trước khi kiểm default. | TXDATA tại 0x000 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_007 — Khôi phục giá trị reset của TXDATA — Reset mềm | FN_006 — Khôi phục giá trị reset của TXDATA | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc TXDATA. | TXDATA tại 0x000 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_008 — Khôi phục giá trị reset của RXDATA — Reset cứng | FN_007 — Khôi phục giá trị reset của RXDATA | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc RXDATA. Không ghi cấu hình 8N1 trước khi kiểm default. | RXDATA tại 0x004 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_009 — Khôi phục giá trị reset của RXDATA — Reset mềm | FN_007 — Khôi phục giá trị reset của RXDATA | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc RXDATA. | RXDATA tại 0x004 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_010 — Khôi phục giá trị reset của CFG — Reset cứng | FN_008 — Khôi phục giá trị reset của CFG | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc CFG. Không ghi cấu hình 8N1 trước khi kiểm default. | CFG tại 0x008 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_011 — Khôi phục giá trị reset của CFG — Reset mềm | FN_008 — Khôi phục giá trị reset của CFG | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc CFG. | CFG tại 0x008 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_012 — Khôi phục giá trị reset của CTRL — Reset cứng | FN_009 — Khôi phục giá trị reset của CTRL | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc CTRL. Không ghi cấu hình 8N1 trước khi kiểm default. | CTRL tại 0x00C đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_013 — Khôi phục giá trị reset của CTRL — Reset mềm | FN_009 — Khôi phục giá trị reset của CTRL | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc CTRL. | CTRL tại 0x00C đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_014 — Khôi phục giá trị reset của STAT — Reset cứng | FN_010 — Khôi phục giá trị reset của STAT | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc STAT. Không ghi cấu hình 8N1 trước khi kiểm default. | STAT tại 0x010 đọc bằng 0x00000001; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_015 — Khôi phục giá trị reset của STAT — Reset mềm | FN_010 — Khôi phục giá trị reset của STAT | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc STAT. | STAT tại 0x010 đọc bằng 0x00000001; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_016 — Khôi phục giá trị reset của BAUD — Reset cứng | FN_011 — Khôi phục giá trị reset của BAUD | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc BAUD. Không ghi cấu hình 8N1 trước khi kiểm default. | BAUD tại 0x014 đọc bằng 0x0000900D; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_017 — Khôi phục giá trị reset của BAUD — Reset mềm | FN_011 — Khôi phục giá trị reset của BAUD | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc BAUD. | BAUD tại 0x014 đọc bằng 0x0000900D; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_018 — Khôi phục giá trị reset của IER — Reset cứng | FN_012 — Khôi phục giá trị reset của IER | Tạo trạng thái khác default nếu có thể bằng lệnh/khung ngoài. Assert PRESETn=0 trong 4 pclk, nhả rồi đọc IER. Không ghi cấu hình 8N1 trước khi kiểm default. | IER tại 0x018 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_019 — Khôi phục giá trị reset của IER — Reset mềm | FN_012 — Khôi phục giá trị reset của IER | Tạo trạng thái khác default; ghi CTRL[8]=1 với PSTRB[1]=1. Sau thời hạn reset 2 pclk, đọc IER. | IER tại 0x018 đọc bằng 0x00000000; kiểm đủ 32 bit và RFU. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Reset cứng


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_020 — TX về mức nghỉ khi reset | FN_013 — TX về mức nghỉ khi reset | Khi TX đang phát mức thấp, assert PRESETn lệch cạnh pclk; không ra lệnh phát mới sau nhả. | TX=1 khi reset tác động; không tự phát lại frame bị hủy. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_021 — Reset xóa IRQ | FN_014 — Reset xóa IRQ | Tạo IRQ=1 bằng một nguồn đã enable; reset cứng rồi nhả, không ghi lại IER. | IRQ=0 sau reset và không tái ngắt khi IER vẫn bằng 0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_022 — Giá trị reset của response APB | FN_015 — Giá trị reset của response APB | Giữ PSEL=PENABLE=0; assert rồi nhả reset; quan sát hai response. | PREADY=1, PSLVERR=0 trong cửa sổ kiểm tra reset khi bus rỗi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_023 — RTS sau reset theo yêu cầu reset | FN_016 — RTS sau reset theo yêu cầu reset | RX=1, bus rỗi. Reset cứng rồi nhả, không ghi CFG hoặc nhận byte; ghi lại RTS trong reset và sau nhả. | Theo câu chữ §2: RTS=1 sau reset. Không tự đổi expected sang 0 để khớp DUT. Mismatch phải báo kèm SPEC-01 để bên spec chốt mốc chuyển trạng thái. | Dừng khi đã ghi nhận hai cửa sổ reset/sau nhả; phản hồi mismatch cùng SPEC-01, không lấy hành vi DUT làm chuẩn. |


### Lõi — Thanh ghi


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_024 — Ghi/đọc field hữu hiệu của TXDATA | FN_017 — Ghi/đọc field hữu hiệu của TXDATA | TX/RX rảnh; ghi TXDATA tại 0x000, dữ liệu 0x000000A5, PSTRB=0xF; đọc lại. | PRDATA=0x000000A5, không lỗi APB, RFU=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_025 — RFU của TXDATA không tác dụng | FN_018 — RFU của TXDATA không tác dụng | TX/RX rảnh; ghi field hợp lệ của TXDATA=0x000000A5. Ghi lại cùng field nhưng đặt mọi RFU=1; đọc lại. | PRDATA vẫn 0x000000A5; RFU không đổi field hữu hiệu hoặc tạo tác dụng phụ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_026 — Ghi/đọc field hữu hiệu của CFG | FN_019 — Ghi/đọc field hữu hiệu của CFG | TX/RX rảnh; ghi CFG tại 0x008, dữ liệu 0x00000003, PSTRB=0xF; đọc lại. | PRDATA=0x00000003, không lỗi APB, RFU=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_027 — RFU của CFG không tác dụng | FN_020 — RFU của CFG không tác dụng | TX/RX rảnh; ghi field hợp lệ của CFG=0x00000003. Ghi lại cùng field nhưng đặt mọi RFU=1; đọc lại. | PRDATA vẫn 0x00000003; RFU không đổi field hữu hiệu hoặc tạo tác dụng phụ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_028 — Ghi/đọc field hữu hiệu của BAUD | FN_021 — Ghi/đọc field hữu hiệu của BAUD | TX/RX rảnh; ghi BAUD tại 0x014, dữ liệu 0x0000900D, PSTRB=0xF; đọc lại. | PRDATA=0x0000900D, không lỗi APB, RFU=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_029 — RFU của BAUD không tác dụng | FN_022 — RFU của BAUD không tác dụng | TX/RX rảnh; ghi field hợp lệ của BAUD=0x0000900D. Ghi lại cùng field nhưng đặt mọi RFU=1; đọc lại. | PRDATA vẫn 0x0000900D; RFU không đổi field hữu hiệu hoặc tạo tác dụng phụ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_030 — Ghi/đọc field hữu hiệu của IER | FN_023 — Ghi/đọc field hữu hiệu của IER | TX/RX rảnh; ghi IER tại 0x018, dữ liệu 0x00000005, PSTRB=0xF; đọc lại. | PRDATA=0x00000005, không lỗi APB, RFU=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_031 — RFU của IER không tác dụng | FN_024 — RFU của IER không tác dụng | TX/RX rảnh; ghi field hợp lệ của IER=0x00000005. Ghi lại cùng field nhưng đặt mọi RFU=1; đọc lại. | PRDATA vẫn 0x00000005; RFU không đổi field hữu hiệu hoặc tạo tác dụng phụ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_032 — Ghi TXDATA qua byte 0 | FN_025 — Ghi TXDATA qua byte 0 | TX rảnh, TXDATA=0x35. Ghi PWDATA=0xFFFFFFCA, PSTRB=0x1; đọc lại. | TXDATA=0xCA; không lấy dữ liệu từ byte khác. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_033 — Byte cao không ghi TXDATA | FN_026 — Byte cao không ghi TXDATA | TX rảnh, TXDATA=0x35. Ghi dữ liệu khác với PSTRB=0x2/0x4/0x8; đọc sau mỗi lần. | TXDATA vẫn 0x35; không tự phát ký tự. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_034 — CFG chỉ ghi qua byte 0 | FN_027 — CFG chỉ ghi qua byte 0 | Khi rảnh, CFG=3. Ghi 0 với PSTRB=0x2/0x4/0x8, rồi PSTRB=0x1; đọc sau từng bước. | Lane cao giữ CFG=3; chọn lane 0 cập nhật CFG=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_035 — Ghi riêng byte thấp BAUD | FN_028 — Ghi riêng byte thấp BAUD | Khi rảnh, BAUD=0x900D. Ghi PWDATA=0x1B, PSTRB=0x1; đọc BAUD. | BAUD=0x901B; byte cao không đổi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_036 — Ghi riêng byte cao BAUD | FN_029 — Ghi riêng byte cao BAUD | Khi rảnh, BAUD=0x900D. Ghi PWDATA=0x2100, PSTRB=0x2; đọc BAUD. | BAUD=0x210D; byte thấp vẫn 0x0D. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_037 — Byte 2/3 không ghi BAUD | FN_030 — Byte 2/3 không ghi BAUD | Khi rảnh, BAUD=0x900D. Ghi toàn 1 với PSTRB=0xC; đọc BAUD. | PRDATA=0x0000900D. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_038 — IER chỉ ghi qua byte 0 | FN_031 — IER chỉ ghi qua byte 0 | IER=2. Ghi toàn 1 với PSTRB=0xE; sau đó ghi 5 với PSTRB=0x1; đọc sau mỗi bước. | Sau lane cao IER=2; sau lane 0 IER=5; RFU=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_039 — PSTRB=0 không cập nhật RW | FN_032 — PSTRB=0 không cập nhật RW | TX/RX rảnh; ghi dữ liệu khác vào TXDATA/CFG/BAUD/IER với PSTRB=0; đọc lại. | Giữ nguyên giá trị cũ, không lỗi trên địa chỉ RW hợp lệ khi rảnh. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_040 — CTRL đọc 0 sau start | FN_033 — CTRL đọc 0 sau start | Cấu hình phát hợp lệ, CTS cho phép; ghi CTRL[0]=1 rồi đọc CTRL trong/sau frame. | CTRL đọc bằng 0; không giữ bit lệnh bằng 1. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_041 — CTRL đọc 0 sau reset mềm | FN_034 — CTRL đọc 0 sau reset mềm | Ghi CTRL[8]=1 qua lane 1; sau thời hạn reset, đọc CTRL. | CTRL=0; không giữ soft_rst bằng 1. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_042 — RFU của CTRL không start/reset | FN_035 — RFU của CTRL không start/reset | CFG=3, TXDATA=0xA5. Ghi CTRL=0xFFFFFEFE, PSTRB=0xF; quan sát 2 Tframe rồi đọc CFG/TXDATA/CTRL. | Không frame, không reset CFG/TXDATA; CTRL đọc 0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_043 — STAT phản chiếu TX disable | FN_036 — STAT phản chiếu TX disable | Khi rảnh, lần lượt ghi CFG[5]=0/1; đọc STAT. | STAT[4] lần lượt 0/1; không nhầm sang bit5. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_044 — STAT phản chiếu RX disable | FN_037 — STAT phản chiếu RX disable | Khi rảnh, lần lượt ghi CFG[6]=0/1; đọc STAT. | STAT[5] lần lượt 0/1; không nhầm sang bit4. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_045 — Đọc STAT không xóa cờ | FN_038 — Đọc STAT không xóa cờ | Lần lượt tạo rx_done/parity_err/frame_err/overrun qua RX; đọc STAT hai lần trước RXDATA. | Cờ đã set vẫn set ở lần đọc STAT thứ hai. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Đọc xóa cờ


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_046 — RXDATA read xóa rx_done | FN_039 — RXDATA read xóa rx_done | Nhận một frame tốt; xác nhận rx_done=1 bằng STAT trước read. Đọc RXDATA một lần rồi STAT. | rx_done=0 sau read; dữ liệu trả đúng quy tắc nhận/overrun. Không lấy cờ chưa từng set làm bằng chứng xóa. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_047 — RXDATA read xóa parity_err | FN_040 — RXDATA read xóa parity_err | Nhận frame sai parity; xác nhận parity_err=1 bằng STAT trước read. Đọc RXDATA một lần rồi STAT. | parity_err=0 sau read; dữ liệu trả đúng quy tắc nhận/overrun. Không lấy cờ chưa từng set làm bằng chứng xóa. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_048 — RXDATA read xóa frame_err | FN_041 — RXDATA read xóa frame_err | Nhận frame sai stop; xác nhận frame_err=1 bằng STAT trước read. Đọc RXDATA một lần rồi STAT. | frame_err=0 sau read; dữ liệu trả đúng quy tắc nhận/overrun. Không lấy cờ chưa từng set làm bằng chứng xóa. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_049 — RXDATA read xóa overrun | FN_042 — RXDATA read xóa overrun | Nhận a rồi b khi a chưa đọc; xác nhận overrun=1 bằng STAT trước read. Đọc RXDATA một lần rồi STAT. | overrun=0 sau read; dữ liệu trả đúng quy tắc nhận/overrun. Không lấy cờ chưa từng set làm bằng chứng xóa. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_050 — Một lần read xóa cả bốn cờ | FN_043 — Một lần read xóa cả bốn cờ | Nhận A có parity sai và stop sai; chưa đọc A, nhận B để overrun. Xác nhận cả bốn cờ đều 1 rồi đọc RXDATA và STAT. | RXDATA trả A; sau một lần read, cả bốn cờ đều 0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Lỗi APB


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_051 — E2 khi ghi RXDATA | FN_044 — E2 khi ghi RXDATA | Có byte A/cờ chưa đọc. Ghi RXDATA với PSTRB lần lượt 0…15; kiểm STAT trước khi tiêu thụ RXDATA. | PSLVERR=1 tại ACCESS; không ghi đè byte hoặc xóa cờ do write bị lỗi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_052 — E2 khi ghi STAT | FN_045 — E2 khi ghi STAT | Có byte A/cờ chưa đọc. Ghi STAT với PSTRB lần lượt 0…15; kiểm STAT trước khi tiêu thụ RXDATA. | PSLVERR=1 tại ACCESS; không ghi đè byte hoặc xóa cờ do write bị lỗi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_053 — E1 địa chỉ không căn 4 byte | FN_046 — E1 địa chỉ không căn 4 byte | Read/write 0x001/002/003/005/017; write chọn PSTRB=0xF. | PSLVERR=1; read trả 0; write không cập nhật hoặc kích lệnh. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_054 — E1 địa chỉ ngoài bảng | FN_047 — E1 địa chỉ ngoài bảng | Read/write 0x01C/020/040/100/FFC; đặt trước register bằng mẫu nhận dạng. | PSLVERR=1, read trả 0; không alias địa chỉ cao vào register thấp. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_055 — E3 ghi TXDATA khi TX bận | FN_048 — E3 ghi TXDATA khi TX bận | TX đang phát A và STAT.tx_done=0; ghi TXDATA=B khác A với PSTRB=1; giải mã hết A. | PSLVERR=1; không cập nhật TXDATA hoặc thay đổi frame A. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_056 — E3 start khi TX bận | FN_049 — E3 start khi TX bận | Đang phát A; ghi CTRL=1, PSTRB=1. Quan sát đến hết A và thêm một Tframe. | PSLVERR=1; không cắt A hoặc tự phát thêm frame từ lệnh bị lỗi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_057 — E4 đổi CFG khi TX bận | FN_050 — E4 đổi CFG khi TX bận | Tạo frame TX thật, xác nhận tx_done=0 qua STAT. Ghi CFG cùng/khác giá trị cũ với PSTRB=1; đọc lại sau frame. | PSLVERR=1; CFG giữ nguyên, frame đang hoạt động không đổi baud/framing. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_058 — E4 đổi CFG khi RX bận | FN_051 — E4 đổi CFG khi RX bận | Tạo frame RX thật, xác nhận rx_busy=1 qua STAT. Ghi CFG cùng/khác giá trị cũ với PSTRB=1; đọc lại sau frame. | PSLVERR=1; CFG giữ nguyên, frame đang hoạt động không đổi baud/framing. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_059 — E4 đổi BAUD khi TX bận | FN_052 — E4 đổi BAUD khi TX bận | Tạo frame TX thật, xác nhận tx_done=0 qua STAT. Ghi BAUD cùng/khác giá trị cũ với PSTRB=1/2/3; đọc lại sau frame. | PSLVERR=1; BAUD giữ nguyên, frame đang hoạt động không đổi baud/framing. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_060 — E4 đổi BAUD khi RX bận | FN_053 — E4 đổi BAUD khi RX bận | Tạo frame RX thật, xác nhận rx_busy=1 qua STAT. Ghi BAUD cùng/khác giá trị cũ với PSTRB=1/2/3; đọc lại sau frame. | PSLVERR=1; BAUD giữ nguyên, frame đang hoạt động không đổi baud/framing. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_061 — CFG chỉ RFU không báo E4 | FN_054 — CFG chỉ RFU không báo E4 | Khi TX hoặc RX bận, ghi CFG với PSTRB=0x2/4/8. | Không E4, CFG không đổi, frame vẫn đúng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_062 — BAUD chỉ RFU không báo E4 | FN_055 — BAUD chỉ RFU không báo E4 | Khi TX hoặc RX bận, ghi BAUD với PSTRB=0xC. | Không E4, BAUD không đổi, tốc độ frame không đổi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_063 — E5 ghi BAUD có div_int=0 | FN_056 — E5 ghi BAUD có div_int=0 | Khi rảnh, BAUD=0x900D; ghi 0x0000 rồi 0xF000, PSTRB=3; đọc sau mỗi lần. | PSLVERR=1 cả hai lần; giữ BAUD=0x900D, không cập nhật một phần frac. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_064 — E5 sau merge byte thấp | FN_057 — E5 sau merge byte thấp | Khi rảnh, BAUD=0x900D; ghi byte0=0, PSTRB=1; đọc BAUD. | PSLVERR=1 vì merged div_int=0; giữ 0x900D. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_065 — E5 sau merge byte cao | FN_058 — E5 sau merge byte cao | Khi rảnh, BAUD=0x9100; ghi byte1=0x90, PSTRB=2; đọc BAUD. | PSLVERR=1; giữ BAUD=0x9100. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_066 — Merge BAUD hợp lệ dù byte mới bằng 0 | FN_059 — Merge BAUD hợp lệ dù byte mới bằng 0 | BAUD=0x910D; ghi byte0=0, PSTRB=1; đọc lại. | PSLVERR=0; BAUD=0x9100, div_int=0x100 hợp lệ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_067 — Lệnh APB lỗi không gây side effect | FN_060 — Lệnh APB lỗi không gây side effect | Lần lượt tạo E1…E5 khi có dữ liệu RX/cờ hoặc frame TX. So trước/sau với tiến triển UART hợp lệ. | Không ghi đè, start/reset/read-clear do lệnh lỗi. Không yêu cầu mọi STAT đứng yên trong khi UART tự tiến triển. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — TX


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_068 — TX idle bằng 1 | FN_061 — TX idle bằng 1 | Reset và cấu hình hợp lệ, CTS=0; không ra lệnh start, quan sát 2 Tframe. | TX luôn 1, không tự tạo frame. | Dừng sau cửa sổ 2 Tframe không có lệnh; có start ngoài ý muốn là Fail. |
| TC_069 — Ghi dữ liệu không tự phát | FN_062 — Ghi dữ liệu không tự phát | Ghi TXDATA=A5, chưa ghi CTRL; quan sát 2 Tframe, sau đó ghi start. | Trước start không có frame; sau start mới phát A5. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_070 — Start bit mức 0 đủ một bit | FN_063 — Start bit mức 0 đủ một bit | 8N1, BAUD=0x900D; phát A5 có bit 0=1; monitor chờ sẵn trước start; đo cạnh start đến data0. | Start=0, dài 217 pclk=8680 ns; không co ngắn vì pha lệnh start. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_071 — TX phát LSB trước | FN_064 — TX phát LSB trước | Phát 0x96 ở 8N1; lấy mẫu giữa các data bit. | Data0…7 là 0,1,1,0,1,0,0,1; không đảo MSB trước. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_072 — Phát đúng 5 bit thấp | FN_065 — Phát đúng 5 bit thấp | N=5, parity tắt, stop1; phát FF và A5. Giải mã vị trí từng data bit và stop. | Đúng 5 data bit; data=TXDATA & 0x1F; không thêm bit cao. Thử cả parity/stop khác trong ma trận 24 dạng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_073 — Phát đúng 6 bit thấp | FN_066 — Phát đúng 6 bit thấp | N=6, parity tắt, stop1; phát FF và A5. Giải mã vị trí từng data bit và stop. | Đúng 6 data bit; data=TXDATA & 0x3F; không thêm bit cao. Thử cả parity/stop khác trong ma trận 24 dạng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_074 — Phát đúng 7 bit thấp | FN_067 — Phát đúng 7 bit thấp | N=7, parity tắt, stop1; phát FF và A5. Giải mã vị trí từng data bit và stop. | Đúng 7 data bit; data=TXDATA & 0x7F; không thêm bit cao. Thử cả parity/stop khác trong ma trận 24 dạng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_075 — Phát đúng 8 bit thấp | FN_068 — Phát đúng 8 bit thấp | N=8, parity tắt, stop1; phát FF và A5. Giải mã vị trí từng data bit và stop. | Đúng 8 data bit; data=TXDATA & 0xFF; không thêm bit cao. Thử cả parity/stop khác trong ma trận 24 dạng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_076 — TX không chèn parity khi tắt | FN_069 — TX không chèn parity khi tắt | N=5…8, parity_en=0; đổi parity_type=0/1 khi rảnh, phát cùng dữ liệu. | Khung chỉ có start+N data+stop; parity_type không thêm bit khi parity tắt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_077 — Phát parity chẵn | FN_070 — Phát parity chẵn | N=5…8, chọn parity chẵn; gửi mẫu có XOR0/1, tính expected độc lập từ N bit dữ liệu. | Parity=XOR N bit thấp; tổng số bit 1 của data+parity đúng quy tắc chẵn. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_078 — Phát parity lẻ | FN_071 — Phát parity lẻ | N=5…8, chọn parity lẻ; gửi mẫu có XOR0/1, tính expected độc lập từ N bit dữ liệu. | Parity=đảo XOR N bit thấp; tổng số bit 1 của data+parity đúng quy tắc lẻ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_079 — Bit bị che không tham gia parity | FN_072 — Bit bị che không tham gia parity | N=5/6/7; gửi hai byte có N bit thấp giống nhau nhưng bit cao khác nhau, parity E/O. | Hai frame có cùng N bit data và cùng parity. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_080 — Phát đủ 1 stop bit | FN_073 — Phát đủ 1 stop bit | Chọn 1 stop, quét N và parity; lấy mẫu từng stop và kiểm mốc cuối frame. Không chỉ chờ cạnh lên khi các bit cùng mức. | TX=1 trong đủ 1 Tbit stop; không báo xong trước stop cuối. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_081 — Phát đủ 2 stop bit | FN_074 — Phát đủ 2 stop bit | Chọn 2 stop, quét N và parity; lấy mẫu từng stop và kiểm mốc cuối frame. Không chỉ chờ cạnh lên khi các bit cùng mức. | TX=1 trong đủ 2 Tbit stop; không báo xong trước stop cuối. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_082 — tx_done hạ sau nhận start | FN_075 — tx_done hạ sau nhận start | TX rảnh; ghi TXDATA rồi CTRL.start_tx; lập lịch đọc STAT quanh lệnh theo cửa sổ APB. | STAT[0] hạ theo trình tự spec, không giữ báo rảnh trong thời gian phát. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_083 — tx_done lên sau stop cuối | FN_076 — tx_done lên sau stop cuối | Phát với 1/2 stop, parity None/E/O; đo cuối frame ngoài chân TX và đọc STAT ở mốc quan sát phù hợp. | Không lên sớm trước đủ stop; trở lại1 trong thời hạn spec, có xét thời điểm sample APB. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_084 — Phát ba byte đúng thứ tự | FN_077 — Phát ba byte đúng thứ tự | Gửi 12/34/56; mỗi byte mới chỉ ghi khi tx_done=1; monitor TX liên tục. | Đủ ba byte đúng thứ tự, không mất/lặp, đủ stop; không yêu cầu khoảng cách frame bằng 0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — CTS


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_085 — CTS cao chặn start | FN_078 — CTS cao chặn start | Giữ CTS=1, ghi dữ liệu/start, quan sát 2 Tframe và đọc STAT. | Không có start, TX=1, tx_done=0 trong lúc chờ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_086 — CTS thấp giải phóng yêu cầu chờ | FN_079 — CTS thấp giải phóng yêu cầu chờ | Tự tạo pending qua cổng ngoài với CTS=1; hạ CTS=0 ở nhiều pha, giải mã frame. | Đúng một frame của dữ liệu được yêu cầu; không áp đặt pha tick/FSM nội bộ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_087 — CTS đổi giữa frame không cắt frame | FN_080 — CTS đổi giữa frame không cắt frame | Đưa CTS lên 1 lần lượt ở data/parity/stop; giải mã hết khung. | Dữ liệu/parity/stop hoàn chỉnh; không dừng/cắt bit do CTS. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — TX disable


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_088 — Disable TX ngăn phát | FN_081 — Disable TX ngăn phát | Khi rảnh đặt CFG[5]=1; ghi dữ liệu/start, quan sát 2 Tframe. | Không có frame trên TX. Không tự đặt phản hồi bus/no-op cho lệnh start khi disable nếu spec chưa quy định. | Dừng sau 2 Tframe không phát; có frame là Fail. Nhánh phản hồi bus chưa rõ phải báo bên spec. |
| TC_089 — Enable TX lại cho phép phát | FN_082 — Enable TX lại cho phép phát | Bắt đầu disable lúc rảnh; bỏ CFG[5], ghi byte mới/start; giải mã TX. | Byte mới phát đúng cấu hình; không kẹt disable. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — RX


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_090 — Nhận 5 bit và zero-extend | FN_083 — Nhận 5 bit và zero-extend | Cấu hình N=5; BFM ngoài chỉ phát đúng N bit LSB trước với mẫu0/1/A5 đã mask. Trước đó có thể nhận byte nhiều bit 1 để bắt dữ liệu dư. | RXDATA đúng N bit; [31:5]=0; không lẫn byte cũ; cờ lỗi sạch cho frame tốt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_091 — Nhận 6 bit và zero-extend | FN_084 — Nhận 6 bit và zero-extend | Cấu hình N=6; BFM ngoài chỉ phát đúng N bit LSB trước với mẫu0/1/A5 đã mask. Trước đó có thể nhận byte nhiều bit 1 để bắt dữ liệu dư. | RXDATA đúng N bit; [31:6]=0; không lẫn byte cũ; cờ lỗi sạch cho frame tốt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_092 — Nhận 7 bit và zero-extend | FN_085 — Nhận 7 bit và zero-extend | Cấu hình N=7; BFM ngoài chỉ phát đúng N bit LSB trước với mẫu0/1/A5 đã mask. Trước đó có thể nhận byte nhiều bit 1 để bắt dữ liệu dư. | RXDATA đúng N bit; [31:7]=0; không lẫn byte cũ; cờ lỗi sạch cho frame tốt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_093 — Nhận 8 bit và zero-extend | FN_086 — Nhận 8 bit và zero-extend | Cấu hình N=8; BFM ngoài chỉ phát đúng N bit LSB trước với mẫu0/1/A5 đã mask. Trước đó có thể nhận byte nhiều bit 1 để bắt dữ liệu dư. | RXDATA đúng N bit; [31:8]=0; không lẫn byte cũ; cờ lỗi sạch cho frame tốt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_094 — RX giải mã LSB trước | FN_087 — RX giải mã LSB trước | 8N1; lái các data bit 0,1,1,0,1,0,0,1 rồi stop đúng. | RXDATA=0x96, không phải 0x69. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_095 — RX không đòi parity khi tắt | FN_088 — RX không đòi parity khi tắt | N=5…8, parity tắt; gửi start+N data+stop, đổi parity_type giữa hai lần. | Nhận đúng data, không parity_err, không chờ thừa bit. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_096 — Nhận parity chẵn đúng | FN_089 — Nhận parity chẵn đúng | N=5…8, parity chẵn; BFM tính độc lập parity đúng cho mẫu XOR0/1. | Data đúng, rx_done=1, parity_err=0 và frame_err=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_097 — Nhận parity lẻ đúng | FN_090 — Nhận parity lẻ đúng | N=5…8, parity lẻ; BFM tính độc lập parity đúng cho mẫu XOR0/1. | Data đúng, rx_done=1, parity_err=0 và frame_err=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_098 — Nhận khung 1 stop đúng | FN_091 — Nhận khung 1 stop đúng | Gửi N=5…8, parity None/E/O với 1 stop1; đọc STAT trước RXDATA. | Nhận data đúng, rx_done=1, không frame/parity error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_099 — Nhận khung 2 stop đúng | FN_092 — Nhận khung 2 stop đúng | Gửi N=5…8, parity None/E/O với 2 stop1; đọc STAT trước RXDATA. | Nhận data đúng, rx_done=1, không frame/parity error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_100 — rx_busy báo đang nhận | FN_093 — rx_busy báo đang nhận | Gửi frame dài8E2; đọc STAT giữa data, sau frame và khi idle. | rx_busy=1 trong lúc nhận data, về 0 khi nhận xong, không kẹt busy. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_101 — rx_done giữ byte chưa đọc | FN_094 — rx_done giữ byte chưa đọc | Gửi frame tốt, quan sát STAT theo timing bên ngoài; chưa đọc RXDATA, chờ thêm 2 Tframe rồi đọc STAT. | rx_done=1 trong thời hạn spec và vẫn1 khi byte chưa đọc; không biến thành pulse. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_102 — Nhận liên tiếp không mất start | FN_095 — Nhận liên tiếp không mất start | Gửi ≥3 frame liền nhau, bên phát nhanh2%, 1/2 stop và khung dài; CPU đọc kịp qua APB. | Đủ byte đúng thứ tự, không mất start frame sau và không overrun khi đã đọc kịp. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_103 — Glitch dưới0,4 bit không tạo ký tự | FN_096 — Glitch dưới0,4 bit không tạo ký tự | RX idle; chèn xung thấp0,1/0,25/0,375/0,399 Tbit ở nhiều pha; quan sát2 Tframe. | Không byte/rx_done/IRQ RX giả; không cấm rx_busy tạm thời khi xác nhận start. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_104 — Thu lại sau start giả | FN_097 — Thu lại sau start giả | Chèn glitch<0,4 Tbit, trả RX idle rồi gửi byte nhận dạng. | Chỉ frame tốt tạo rx_done; data đúng, không kẹt busy/lỗi do glitch. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Lỗi UART


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_105 — Báo parity chẵn sai | FN_098 — Báo parity chẵn sai | Buffer rỗng, parity chẵn; gửi A với parity đảo, data/stop đúng; đọc STAT trước RXDATA. | rx_done=1, parity_err=1; dữ liệu A vẫn đọc được, không bỏ câm lỗi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_106 — Báo parity lẻ sai | FN_099 — Báo parity lẻ sai | Buffer rỗng, parity lẻ; gửi A với parity đảo, data/stop đúng; đọc STAT trước RXDATA. | rx_done=1, parity_err=1; dữ liệu A vẫn đọc được, không bỏ câm lỗi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_107 — Frame error tại stop1 | FN_100 — Frame error tại stop1 | Thử 1/2 stop: stop1=0, nếu2 stop thì stop2=1. | frame_err=1; không bỏ qua stop đầu. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_108 — Frame error riêng stop2 | FN_101 — Frame error riêng stop2 | Chọn 2 stop; stop1=1, stop2=0; đối chứng cả hai1. | Khung lỗi có frame_err=1, đối chứng frame_err=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_109 — Thu lại sau lỗi parity/stop | FN_102 — Thu lại sau lỗi parity/stop | Tạo parity hoặc frame error; đọc RXDATA, đưa RX idle rồi gửi byte tốt khác. | Byte mới đúng, cờ lỗi cũ không bám sang frame mới. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_110 — Set overrun khi byte cũ chưa đọc | FN_103 — Set overrun khi byte cũ chưa đọc | Nhận A; không đọc A, bỏ qua RTS để gửi B; đọc STAT trước RXDATA. | overrun=1, rx_done vẫn1; không mất báo dữ liệu chưa đọc. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_111 — Overrun giữ byte cũ, bỏ byte mới | FN_104 — Overrun giữ byte cũ, bỏ byte mới | Nhận A=0x35 rồi B=0xCA khi A chưa đọc; xác nhận overrun rồi đọc RXDATA. | RXDATA trả 0x35, không bị 0xCA ghi đè. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_112 — Không overrun nếu đọc từng byte kịp | FN_105 — Không overrun nếu đọc từng byte kịp | Gửi 3 byte liên tiếp; CPU đọc mỗi byte trước khi byte sau hoàn tất. | Đúng thứ tự, overrun=0; không báo tràn chỉ vì APB và UART đồng thời. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — RX disable


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_113 — Disable RX chặn ký tự mới | FN_106 — Disable RX chặn ký tự mới | Khi rảnh/buffer rỗng đặt CFG[6]=1; gửi frame tốt; quan sát STAT/RTS. | Không rx_done/byte mới do frame bị chặn, RTS=1; không tự quy định disable giữa frame. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_114 — Enable RX lại cho phép nhận | FN_107 — Enable RX lại cho phép nhận | Bỏ CFG[6] khi rảnh; RX idle rồi gửi byte mới. | Nhận đúng byte, rx_done=1; không kẹt disable. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — RTS


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_115 — RTS khi rx_dis=0, rx_done=0 | FN_108 — RTS khi rx_dis=0, rx_done=0 | Đã qua reset; tạo rx_done=0 bằng nhận/read, đặt rx_dis=0 khi rảnh; quan sát STAT/RTS. | RTS=0. Không dùng hàng này ghi đè yêu cầu riêng về reset; trường hợp ngay sau reset xem SPEC-01. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_116 — RTS khi rx_dis=0, rx_done=1 | FN_109 — RTS khi rx_dis=0, rx_done=1 | Đã qua reset; tạo rx_done=1 bằng nhận/read, đặt rx_dis=0 khi rảnh; quan sát STAT/RTS. | RTS=1. Không dùng hàng này ghi đè yêu cầu riêng về reset; trường hợp ngay sau reset xem SPEC-01. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_117 — RTS khi rx_dis=1, rx_done=0 | FN_110 — RTS khi rx_dis=1, rx_done=0 | Đã qua reset; tạo rx_done=0 bằng nhận/read, đặt rx_dis=1 khi rảnh; quan sát STAT/RTS. | RTS=1. Không dùng hàng này ghi đè yêu cầu riêng về reset; trường hợp ngay sau reset xem SPEC-01. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_118 — RTS khi rx_dis=1, rx_done=1 | FN_111 — RTS khi rx_dis=1, rx_done=1 | Đã qua reset; tạo rx_done=1 bằng nhận/read, đặt rx_dis=1 khi rảnh; quan sát STAT/RTS. | RTS=1. Không dùng hàng này ghi đè yêu cầu riêng về reset; trường hợp ngay sau reset xem SPEC-01. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_119 — Đọc RXDATA trả RTS về sẵn sàng | FN_112 — Đọc RXDATA trả RTS về sẵn sàng | rx_dis=0, nhận A để RTS=1; đọc RXDATA và theo dõi RTS. | Data A đúng, rx_done=0, RTS=0; không giữ báo đầy sau read. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — IRQ


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_120 — Enable TX khi nguồn đã set | FN_113 — Enable TX khi nguồn đã set | TX idle/tx_done=1, IER=0; ghi IER=1. | IRQ lên trong ≤2 pclk sau enable; không cần một cạnh sự kiện mới. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_121 — Enable RX khi nguồn đã set | FN_114 — Enable RX khi nguồn đã set | Nhận A/rx_done=1 khi IER=0, chưa đọc; ghi IER=2. | IRQ lên trong ≤2 pclk sau enable; không cần một cạnh sự kiện mới. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_122 — TX done tạo IRQ | FN_115 — TX done tạo IRQ | Bật IER=1; yêu cầu TX phát; theo dõi STAT/IRQ trong frame và sau stop cuối. | Nguồn TX không giữ IRQ cao khi busy; sau done1 tạo IRQ theo giới hạn≤2 pclk. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_123 — RX done tạo IRQ | FN_116 — RX done tạo IRQ | Chỉ bật IER=2, buffer rỗng; gửi frame tốt, chưa đọc RXDATA. | IRQ lên khi rx_done set; TX idle không ảnh hưởng vì IER_TX0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_124 — IER=0 che mọi nguồn | FN_117 — IER=0 che mọi nguồn | IER=0; lần lượt có TX done, RX done, parity/frame/overrun. | IRQ=0 dù các cờ có thể1. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_125 — Tắt mask hạ IRQ | FN_118 — Tắt mask hạ IRQ | Tạo nguồn duy nhất đang enable để IRQ=1; ghi tắt enable đó. | IRQ=0 trong≤2 pclk, không cần read RXDATA để tắt mask. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_126 — Read RXDATA hạ IRQ RX/lỗi | FN_119 — Read RXDATA hạ IRQ RX/lỗi | Chỉ enable RX hoặc lỗi tương ứng, IER_TX0; tạo nguồn rồi đọc RXDATA. | IRQ hạ trong≤2 pclk sau nguồn clear, không ngắt treo. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_127 — Giữ IRQ nếu còn TX done enabled | FN_120 — Giữ IRQ nếu còn TX done enabled | TX idle, IER=3; nhận A; đọc RXDATA nhưng không tắt TX enable hoặc phát TX mới. | IRQ vẫn1 do TX done enabled, không hạ chỉ vì RXDATA read. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_128 — Read STAT không ACK IRQ | FN_121 — Read STAT không ACK IRQ | Có nguồn enabled/IRQ=1; đọc STAT nhiều lần, giữ nguồn/mask. | IRQ giữ 1; không biến thành pulse sau đọc STAT. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_129 — Đủ 8 mask tuân thủ phương trình IRQ | FN_122 — Đủ 8 mask tuân thủ phương trình IRQ | Quét IER=0…7 với từng nguồn và các nguồn đồng thời, tạo bằng lệnh/khung ngoài. | Sau ≤2 pclk kể từ nguồn/mask ổn định, IRQ đúng OR nguồn enabled và giữ mức. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_130 — parity_err tạo error IRQ | FN_123 — parity_err tạo error IRQ | Chỉ bật IER=4; gửi frame sai parity; xác nhận cờ trong STAT trước read-clear. | IRQ=1 do lỗi, không cần bật RX interrupt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_131 — frame_err tạo error IRQ | FN_124 — frame_err tạo error IRQ | Chỉ bật IER=4; gửi frame sai stop1/stop2; xác nhận cờ trong STAT trước read-clear. | IRQ=1 do lỗi, không cần bật RX interrupt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_132 — overrun tạo error IRQ | FN_125 — overrun tạo error IRQ | Chỉ bật IER=4; nhận A rồi B khi A chưa đọc; xác nhận cờ trong STAT trước read-clear. | IRQ=1 do lỗi, không cần bật RX interrupt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Reset mềm


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_133 — Reset mềm cần chọn lane 1 | FN_126 — Reset mềm cần chọn lane 1 | CFG=3/TXDATA=0x35; ghi CTRL=0x100 với PSTRB=1 rồi đọc; tiếp theo ghi cùng data với PSTRB=2 và đọc sau reset. | Không chọn lane 1 thì không reset; chọn lane 1 làm register về default. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_134 — Reset mềm hủy TX | FN_127 — Reset mềm hủy TX | Tại start/data/parity/stop của TX, ghi soft_rst qua lane 1; C0 là cạnh ACCESS commit. | Frame bị hủy, TX=1 trong thời hạn reset2 pclk; không phát lại frame cũ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_135 — Reset mềm hủy RX | FN_128 — Reset mềm hủy RX | Trong start/data/parity/stop RX, ghi soft_rst; kiểm STAT/RXDATA sau thời hạn reset rồi gửi byte mới. | Không byte cũ xuất hiện muộn; rx_done/rx_busy/lỗi0, RXDATA=0; cấu hình lại thì nhận byte mới đúng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_136 — Reset mềm xóa IRQ | FN_129 — Reset mềm xóa IRQ | Tạo lần lượt IRQ do TX/RX/parity/frame/overrun; soft reset. | IRQ=0 trong 2 pclk; IER=0, không tự ngắt khi chưa enable lại. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_137 — Reset mềm hoàn tất trong 2 pclk | FN_130 — Reset mềm hoàn tất trong 2 pclk | Register/cờ khác default; commit reset tại C0; theo dõi TX/IRQ/RTS và read register theo lịch APB. | Tác dụng ngoài đúng chậm nhất C0+2; không yêu cầu quan sát xung/reset net nội bộ. RTS xem SPEC-01. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_138 — Nhận APB từ chu kỳ3 | FN_131 — Nhận APB từ chu kỳ3 | Reset commit tại C0; lập lịch write TXDATA có cạnh ACCESS hoàn tất C0+3; đọc lại. | Write được nhận, data đúng; không mất lệnh do kéo dài reset. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_139 — Reset mềm thắng start đồng thời | FN_132 — Reset mềm thắng start đồng thời | Ghi CTRL=0x101/PSTRB=3 khi idle, TX active, TX chờ CTS và RX active. | Không frame mới do start đồng thời, register về default, không phát lại data cũ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_140 — Soft reset không báo PSLVERR | FN_133 — Soft reset không báo PSLVERR | Ghi CTRL=0x100/0x101 với lane 1 khi idle/TX active/chờCTS/RX active; sample response trước tác dụng reset. | PSLVERR=0 cho chính lệnh reset hợp lệ; không bị E3/E4 che ưu tiên. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_141 — RTS khi reset mềm hủy hoạt động nhận | FN_134 — RTS khi reset mềm hủy hoạt động nhận | Khi RX đang nhận hoặc đang giữ byte chưa đọc, ghi CTRL[8]=1 với lane 1. Ghi lại RTS từ cạnh commit C0 đến lúc hoàn tất reset và sau đó. | RTS=1 theo yêu cầu reset mềm. Mốc chuyển về sẵn sàng sau reset còn mâu thuẫn với quy tắc rỗng/enable; phản hồi SPEC-01, không tự chọn hành vi DUT làm expected. | Dừng sau khi quan sát đủ cửa sổ reset và sau reset; kiểm giới hạn reset 2 pclk. Phần chuyển trạng thái chưa rõ phải gửi bên spec chốt. |


### Lõi — Baud


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_142 — TX tại 2400 baud | FN_135 — TX tại 2400 baud | Khi rảnh ghi BAUD=0x128B, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=416680 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_143 — RX tại 2400 baud | FN_136 — RX tại 2400 baud | Cấu hình BAUD=0x128B; BFM ngoài gửi data với Tbit=416680 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_144 — TX tại 4800 baud | FN_137 — TX tại 4800 baud | Khi rảnh ghi BAUD=0x8145, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=208320 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_145 — RX tại 4800 baud | FN_138 — RX tại 4800 baud | Cấu hình BAUD=0x8145; BFM ngoài gửi data với Tbit=208320 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_146 — TX tại 9600 baud | FN_139 — TX tại 9600 baud | Khi rảnh ghi BAUD=0xC0A2, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=104160 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_147 — RX tại 9600 baud | FN_140 — RX tại 9600 baud | Cấu hình BAUD=0xC0A2; BFM ngoài gửi data với Tbit=104160 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_148 — TX tại 19200 baud | FN_141 — TX tại 19200 baud | Khi rảnh ghi BAUD=0x6051, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=52080 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_149 — RX tại 19200 baud | FN_142 — RX tại 19200 baud | Cấu hình BAUD=0x6051; BFM ngoài gửi data với Tbit=52080 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_150 — TX tại 38400 baud | FN_143 — TX tại 38400 baud | Khi rảnh ghi BAUD=0xB028, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=26040 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_151 — RX tại 38400 baud | FN_144 — RX tại 38400 baud | Cấu hình BAUD=0xB028; BFM ngoài gửi data với Tbit=26040 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_152 — TX tại 57600 baud | FN_145 — TX tại 57600 baud | Khi rảnh ghi BAUD=0x201B, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=17360 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_153 — RX tại 57600 baud | FN_146 — RX tại 57600 baud | Cấu hình BAUD=0x201B; BFM ngoài gửi data với Tbit=17360 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_154 — TX tại 115200 baud | FN_147 — TX tại 115200 baud | Khi rảnh ghi BAUD=0x900D, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=8680 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_155 — RX tại 115200 baud | FN_148 — RX tại 115200 baud | Cấu hình BAUD=0x900D; BFM ngoài gửi data với Tbit=8680 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Baud — cộng điểm


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_156 — TX tại 230400 baud — cộng điểm | FN_149 — TX tại 230400 baud — cộng điểm | Khi rảnh ghi BAUD=0xD006, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=4360 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_157 — RX tại 230400 baud — cộng điểm | FN_150 — RX tại 230400 baud — cộng điểm | Cấu hình BAUD=0xD006; BFM ngoài gửi data với Tbit=4360 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_158 — TX tại 460800 baud — cộng điểm | FN_151 — TX tại 460800 baud — cộng điểm | Khi rảnh ghi BAUD=0x6003, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=2160 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_159 — RX tại 460800 baud — cộng điểm | FN_152 — RX tại 460800 baud — cộng điểm | Cấu hình BAUD=0x6003; BFM ngoài gửi data với Tbit=2160 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_160 — TX tại 921600 baud — cộng điểm | FN_153 — TX tại 921600 baud — cộng điểm | Khi rảnh ghi BAUD=0xB001, CFG=8N1; phát A5/55, đo start và cạnh data, decode frame. Lặp24 dạng theo ma trận. | Tbit=1080 ns; data/parity/stop đúng, sai số baud so với mục tiêu trong±1%; không dùng loopback làm phép đo duy nhất. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_161 — RX tại 921600 baud — cộng điểm | FN_154 — RX tại 921600 baud — cộng điểm | Cấu hình BAUD=0xB001; BFM ngoài gửi data với Tbit=1080 ns tính từ specs, không lấy tick DUT; lặp24 dạng. | RXDATA đúng, rx_done=1; frame tốt không parity/frame/overrun error. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Dung sai RX


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_162 — RX khi bên phát lệch -2% | FN_155 — RX khi bên phát lệch -2% | 7 baud bắt buộc×24 dạng; T_EXT=T_RX/(1+(-2/100)), tính từ BAUD/pclk của spec. Gửi≥2 frame liền nhau, CPU đọc kịp; quét pha start. | Đúng từng byte, không lỗi parity/frame hoặc mất start kế tiếp; không overrun khi CPU đã đọc kịp. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_163 — RX khi bên phát lệch +2% | FN_156 — RX khi bên phát lệch +2% | 7 baud bắt buộc×24 dạng; T_EXT=T_RX/(1+(2/100)), tính từ BAUD/pclk của spec. Gửi≥2 frame liền nhau, CPU đọc kịp; quét pha start. | Đúng từng byte, không lỗi parity/frame hoặc mất start kế tiếp; không overrun khi CPU đã đọc kịp. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Lõi — Đồng thời TX/RX


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_164 — Hai luồng dữ liệu độc lập đồng thời | FN_157 — Hai luồng dữ liệu độc lập đồng thời | TX phát A, BFM ngoài đồng thời lái RX=B khác A; không nối TX→RX. Quét chồng lấn start/data/parity/stop tại 7 baud×24 dạng. | TX decode A, RXDATA B; không mất/lẫn byte giữa hai chiều, không lỗi với khung tốt. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_165 — Reset khi hai chiều cùng hoạt động | FN_158 — Reset khi hai chiều cùng hoạt động | TX=A/RX=B đang chồng lấn; lần lượt reset cứng/mềm; kiểm output/register, cấu hình lại rồi gửi byte mới. | Cả hai frame cũ bị hủy, không byte cũ muộn; register/IRQ đúng reset; sau cấu hình lại hoạt động đúng. RTS xem SPEC-01. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Đóng gói — SPI


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_166 — SPI mode0, MSB trước,56 bit | FN_159 — SPI mode0, MSB trước,56 bit | Gửi read/write với SCLKidle0, MOSI ổn định trước cạnh lên và thay ở cạnh xuống; CS thấp56 bit. | Cmd/data/status đúng bit và thứ tự, không lệch một cạnh. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_167 — cmd[7] chọn read/write | FN_160 — cmd[7] chọn read/write | SPI write giá trị nhận dạng rồi SPI read cùng index. | Write cập nhật, read trả dữ liệu đúng; không đảo hướng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_168 — cmd[3:0] chọn register | FN_161 — cmd[3:0] chọn register | Truy cập lần lượt7 index với dữ liệu/cờ nhận dạng. | Đúng TXDATA/RXDATA/CFG/CTRL/STAT/BAUD/IER, không lệch địa chỉ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_169 — Reserved command báo cmd_err | FN_162 — Reserved command báo cmd_err | Đặt trước register/byte RX; gửi reserved bits001/010/100/111 ở cảR/W; kiểm lại qua lệnh đúng. | B6[1]=1; không ghi, start hoặc read-clear do lệnh invalid. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_170 — Index>6 trả PSLVERR | FN_163 — Index>6 trả PSLVERR | Reserved bits000, index7…15; thử read/write. | B6[0]=1, không truy cập nhầm register hợp lệ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_171 — B1 turnaround trả0 | FN_164 — B1 turnaround trả0 | Lấy mẫu cảB1 trong read/write hợp lệ. | B1 MISO=0x00, không trả data sớm trước B2. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_172 — B2…B5 truyền data ghi32 bit | FN_165 — B2…B5 truyền data ghi32 bit | Write với các byte khác nhau, rồi read lại các field register. | Đúng vị trí byte/bit hữu hiệu; không đảo endian; RFU vẫn0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_173 — B2…B5 trả data đọc32 bit | FN_166 — B2…B5 trả data đọc32 bit | Đặt register/cờ biết trước; read và decode B2…B5. | Đúng32 bit theo MSB trước; RFU0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_174 — Read có hiệu lực sau bit 8 | FN_167 — Read có hiệu lực sau bit 8 | Có byte RX/chưa đọc; gửi SPI read RXDATA, quan sát RTS/cờ/status ngoài theo mốcbit 8/B1/B2. | Tác dụng read đúng mốc, B2…B5 trả byte đã chốt, không lấy data muộn. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_175 — Write có hiệu lực sau bit 48 | FN_168 — Write có hiệu lực sau bit 48 | SPI write CTRL.start hoặc field quan sát được; theo dõi trước/sau bit 48. | Không tác dụng write sớm; sau đủ data lệnh thực hiện, không chờ frame SPI khác. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_176 — B6 trả cmd_err và pslverr đúng vị trí | FN_169 — B6 trả cmd_err và pslverr đúng vị trí | Gửi khung tốt, reserved-command và writeRO; decode B6/bit 55. | Khung tốt hai bit 0; reserved set cmd_err, APB error set pslverr; không hoán đổi. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_177 — CS abort write trước bit 48 | FN_170 — CS abort write trước bit 48 | Đặt register trước; write rồi CS lên tại 7/16/32/47; read lại bằng frame đúng. | Register không đổi, không command do write chưa đủ. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_178 — CS abort không hoàn tác read đã commit | FN_171 — CS abort không hoàn tác read đã commit | Có byte RX; read RXDATA, đợi qua bit 8 và read commit rồi CS lên trước 56; kiểm cờ/RTS bằng lệnh đúng tiếp. | Cờ RX đãclear, không phục hồi byte/cờ vì SPI frame kết thúc sớm. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_179 — MISO=0 khiCS=1 | FN_172 — MISO=0 khiCS=1 | CS=1 trước/giữa/sau frame tốt/lỗi/abort, thay SCLK/MOSI; quan sát. | MISO luôn0 trong cửa sổCS=1. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_180 — SPI ở tốc độ tối đa cho phép | FN_173 — SPI ở tốc độ tối đa cho phép | Read/write ở tốc độ thấp và2,5 MHz với nhiều pha pclk; kiểm data/status. | Không mấtbit/giao dịch trong miền cho phép; không épPass cho tốc độ vượt spec. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_181 — B0 phản hồi bằng 0 trên MISO | FN_174 — B0 phản hồi bằng 0 trên MISO | Thực hiện read/write hợp lệ; lấy mẫu 8 bit đầu trên MISO. | B0 MISO=0x00; không trả dữ liệu register vào byte command. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_182 — MISO ở B2…B5 bằng 0 cho lệnh ghi | FN_175 — MISO ở B2…B5 bằng 0 cho lệnh ghi | Thực hiện SPI write với các mẫu MOSI khác nhau; giải mã B2…B5 trên MISO. | B2…B5 MISO đều 0x00; không echo MOSI hoặc trả dữ liệu thừa của lần đọc trước. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_183 — CS abort trước bit 8 không thực hiện đọc RXDATA | FN_176 — CS abort trước bit 8 không thực hiện đọc RXDATA | Có byte A chưa đọc, RTS báo đầy. Bắt đầu command read RXDATA rồi nâng CS trước cạnh lên thứ 8; đọc STAT/RXDATA bằng khung đúng tiếp theo. | Byte A và rx_done chưa bị tiêu thụ bởi command chưa đủ; không có read-clear sớm trước khi spec cho phép. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


### Đóng gói — Chân Tiny Tapeout


| Testcase | Chức năng (test đó muốn kiểm thử) | Điều kiện kích thích | Kết quả mong đợi | Điều kiện dừng |
| --- | --- | --- | --- | --- |
| TC_184 — RX tại ui_in[0] | FN_177 — RX tại ui_in[0] | Lái frame vào ui_in[0], đọc RXDATA qua SPI. | Nhận đúng ký tự từ chân RX quy định. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_185 — CTS_n tại ui_in[1] | FN_178 — CTS_n tại ui_in[1] | Đổi ui_in[1] khi có yêu cầu phát. | Mức1 chặn start,0 cho phép theo spec. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_186 — SPI CS_n tại ui_in[2] | FN_179 — SPI CS_n tại ui_in[2] | Chọn/bỏ chọn bằng ui_in[2], gửi giao dịch SPI. | CS thấp chọn SPI; CS cao cho MISO=0. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_187 — SPI SCLK tại ui_in[3] | FN_180 — SPI SCLK tại ui_in[3] | Lái clock mode0 vào ui_in[3], gửi frame hợp lệ. | Dữ liệuSPI theo clock đúng chân. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_188 — SPI MOSI tại ui_in[4] | FN_181 — SPI MOSI tại ui_in[4] | Lái cmd/data biết trước vào ui_in[4]. | Nhận đúng cmd/data từ MOSI. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_189 — TX tại uo_out[0] | FN_182 — TX tại uo_out[0] | Ra lệnh phát qua SPI, decode uo_out[0]. | Đúng byte/framing TX tại uo_out[0]. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_190 — RTS_n tại uo_out[1] | FN_183 — RTS_n tại uo_out[1] | Trong hoạt động, tạo buffer RX rỗng/đầy/read. | uo_out[1] phản ánh RTS theo quy tắc nhận. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_191 — SPI MISO tại uo_out[2] | FN_184 — SPI MISO tại uo_out[2] | Read giá trị biết trước, sample uo_out[2]. | Đúng data/status MISO tại uo_out[2]. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_192 — tx_done tại uo_out[3] | FN_185 — tx_done tại uo_out[3] | Yêu cầu TX, quan sát lúc chờ/phát/sau stop. | uo_out[3] phản ánh tx_done đúng spec. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_193 — rx_done tại uo_out[4] | FN_186 — rx_done tại uo_out[4] | Gửi byte rồi read RXDATA qua SPI. | uo_out[4] set khi có byte, clear sau read. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_194 — parity_err tại uo_out[5] | FN_187 — parity_err tại uo_out[5] | Gửi frame sai parity, sau đó read RXDATA. | uo_out[5] phản ánh parity_err và clear sau read. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_195 — IRQ tại uo_out[6] | FN_188 — IRQ tại uo_out[6] | Enable và tạo từng nguồn ngắt qua SPI/UART. | uo_out[6] là ngắt mức đúng phương trình spec. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_196 — Uio không bật output | FN_189 — Uio không bật output | Quan sát uio_oe sau reset và trong SPI/TX/RX hoạt động. | Tất cả bit uio_oe0; không bật output chân không dùng. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_197 — Clock/reset wrapper điều khiển hệ thống | FN_190 — Clock/reset wrapper điều khiển hệ thống | Cấp clk25 MHz; truy cậpSPI/UART. Assert rst_n khi hai chiều hoạt động rồi nhả. | Hoạt động ở clock quy định; reset qua rst_n khôi phục theo specs, không cần chân reset ẩn. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |
| TC_198 — Chân dự phòng khi không DFT | FN_191 — Chân dự phòng khi không DFT | Với cấu hình không DFT, thay ui_in[5:7] trong cùng bài SPI/UART; quan sát scan_out và kết quả chức năng. | Chân dự phòng được xử lý hằng, không đổi chức năng SPI/UART. Specs chưa nêu hằng0/1 cụ thể thì không tự chọn giá trị làm expected. | Dừng sau khi hoàn tất kích thích và đối chiếu đủ kết quả. Mismatch hoặc không có sự kiện bắt buộc trước thời hạn quan sát là Fail. |


## 6. Chu trình phát hiện và xử lý lỗi

1. Chạy testcase từ yêu cầu spec, so output DUT với expected đã lập độc lập.
2. Khi mismatch, lưu testcase, seed/tham số, expected/actual, thời điểm và waveform; kiểm lại testbench trước khi quy lỗi DUT.
3. Yêu cầu rõ nhưng DUT khác spec: báo bên thiết kế phần cứng. Spec thiếu/mâu thuẫn: báo bên viết spec để chốt. Không đổi expected chỉ để làm test Pass.
4. Sau sửa, chạy lại bài tái hiện và regression liên quan. Lặp đến khi đủ yêu cầu và không còn lỗi mở chưa giải quyết.

## 7. Giới hạn của functional DV

Black-box tests không chứng minh có 2FF đồng bộ, một net clock, không latch, STA/LEC hoặc DRC/LVS. Các yêu cầu cấu trúc/triển khai ở §13 cần bằng chứng riêng, không biến thành chức năng UART trong Excel. Public 20, statement/branch ≥90%, netlist/GLS vẫn phải được nghiệm thu theo specs; không tự gọi một tập TC trong tài liệu này là bộ test công khai.

Workbook có 191 chức năng chi tiết và 198 testcase. Hai sheet dùng cùng dữ liệu với tài liệu này. Generator `review/build_system_dv_from_specs.py` chỉ đọc tài liệu specs, không đọc source thiết kế.
