# iDempiere Vietnam Accounting (Thông tư 99/2025/TT-BTC)

Hệ thống tài khoản và năm báo cáo tài chính theo Thông tư 99/2025/TT-BTC cho **iDempiere 14**, lấy số thẳng từ sổ cái. Kèm một bảng kê thuế GTGT để đối chiếu trước khi kê khai.

> **English summary:** Vietnamese chart of accounts and statutory financial statements (balance sheet B01, income statement B02, indirect cash flow B03, notes B09, trial balance S06) and an optional input/output VAT listing, under Circular 99/2025/TT-BTC for iDempiere 14 on PostgreSQL. Reports are SQL functions plus Jasper forms, so the running server needs no restart. **Beta: have a chief accountant review before statutory use.**

> **Bản thử nghiệm.** Chưa được kế toán trưởng hay kiểm toán xác nhận. Đọc mục [Giới hạn](#giới-hạn) trước khi dùng để nộp báo cáo.

| Báo cáo | Mẫu | Xem thử |
|---|---|---|
| Báo cáo tình hình tài chính | B01-DN | [PDF](docs/sample/B01_DN.pdf) |
| Báo cáo kết quả hoạt động kinh doanh | B02-DN | [PDF](docs/sample/B02_DN.pdf) |
| Báo cáo lưu chuyển tiền tệ, phương pháp gián tiếp | B03-DN | [PDF](docs/sample/B03_DN.pdf) |
| Bản thuyết minh báo cáo tài chính | B09-DN | [PDF](docs/sample/B09_DN.pdf) |
| Bảng cân đối số phát sinh | S06-DN | [PDF](docs/sample/S06_DN.pdf) |
| Bảng kê thuế GTGT mua vào, bán ra (tùy chọn) | Để đối chiếu, không phải mẫu nhà nước | [PDF](docs/sample/BANG_KE_THUE_GTGT.pdf) |

Số liệu trong bản xem thử là của một công ty không có thật, sinh từ [test/but-toan.csv](test/but-toan.csv).

## Cài đặt

Cần: iDempiere 14, PostgreSQL, JDK 17 trở lên, `psql`, Bash. Mới thử trên macOS với PostgreSQL 18 và JDK 21; chưa thử trên Linux, Windows và Oracle.

**Sao lưu database trước.** Không cần dừng server.

```bash
export IDEMPIERE_HOME=/duong/dan/idempiere-server
export PGPASSWORD=...        # hoặc dùng ~/.pgpass
```

Trong các lệnh dưới, `idempiere` là tên database, `"Tên tenant"` phải gõ đúng như tên trong hệ thống.

| Bước | Làm ở đâu | Kết quả |
|---|---|---|
| 1a. Chọn tệp CSV (chỉ khi tạo tenant mới) | Cửa sổ Initial Client Setup | Có tenant mới, nhưng mới có một phần tài khoản |
| 1b. `./run.sh tai-khoan` | Terminal | Đủ 224 tài khoản, xếp thành cây |
| 2. `./run.sh cai` | Terminal | Có 5 báo cáo trong menu |
| 3. `./run.sh thue` (không bắt buộc) | Terminal | Báo cáo thuế hóa đơn in gọn theo mua vào, bán ra, thuế suất |

Tenant đã có sổ theo số hiệu Việt Nam thì bỏ qua bước 1a.

### 1a. Chọn tệp CSV khi tạo tenant

Mở cửa sổ **Initial Client Setup**, bỏ chọn *Use Default CoA*, chọn tệp [coa/tt99.csv](coa/tt99.csv).

iDempiere **không nạp hết** tệp này. Nó chỉ lấy những tài khoản cần để tự hạch toán, ví dụ tài khoản phải thu khi xuất hóa đơn; trong tệp, đó là các dòng có ghi mã mặc định như `B_INTERESTREV_ACCT`. Vì vậy cần thêm bước 1b.

### 1b. Bổ sung tài khoản

```bash
./run.sh tai-khoan idempiere "Tên tenant"
```

Lệnh đọc lại chính tệp CSV đó và:

- thêm các tài khoản còn thiếu;
- xếp tài khoản con dưới tài khoản cha, ví dụ 41111 → 4111 → 411;
- sửa lại những tên bị iDempiere bỏ mất dấu phẩy.

Ngoài việc trả lại dấu phẩy, lệnh không đổi tên, loại hay số dư của tài khoản đã có. Chạy lại khi tệp CSV có thêm tài khoản.

### 2. Cài báo cáo

```bash
./run.sh cai idempiere "Tên tenant"
```

iDempiere không có sẵn báo cáo theo mẫu Việt Nam, nên lệnh này thêm vào:

- **Quy tắc xếp tài khoản:** tài khoản nào vào chỉ tiêu nào, ví dụ 1311 vào mã 131 của B01.
- **Công thức tính:** các bảng và hàm `vn_fs_*`, đọc sổ cái rồi cộng theo quy tắc trên.
- **Mẫu in và menu** của 5 báo cáo, chỉ cấp quyền cho vai trò của tenant được nêu.
- **Cửa sổ "Nội dung thuyết minh B09"** (bảng `VN_FS_Note`) để nhập phần lời, vì sổ cái chỉ có số.

Đăng xuất rồi đăng nhập lại, gõ `B01`, `B02`, `B03`, `B09` hoặc `S06` vào ô tìm menu.

Báo cáo lấy số từ sổ cái mỗi lần mở, nên bút toán ghi sổ sau này tự có trong báo cáo, không cần chạy lại lệnh. Chỉ chạy lại khi sửa quy tắc trong `reports/mau/` hoặc tải bản mới của repo; lời thuyết minh đã sửa được giữ nguyên.

Lệnh không sửa chứng từ hay sổ cái. Các bảng `vn_fs_*` dùng chung cho mọi tenant trong database.

### 3. Bảng kê thuế GTGT (không bắt buộc)

```bash
./run.sh thue idempiere "Tên tenant"              # chỉ mẫu in
./run.sh thue idempiere "Tên tenant" khoan-nop    # thêm ba khoản nộp thuế
```

iDempiere có sẵn báo cáo **Invoice Tax** nhưng in hơn một trăm cột. Lệnh này thêm mẫu in **Bảng kê thuế GTGT** chỉ 9 cột, cộng theo mua vào, bán ra và thuế suất. Nếu tenant đã có mẫu in mặc định cho báo cáo này thì mẫu đó vẫn là mặc định.

Với `khoan-nop`, lệnh thêm ba khoản mục (Charge) để ghi tiền nộp thuế thẳng trên sổ phụ ngân hàng:

| Khoản mục | Tài khoản |
|---|---|
| Nộp thuế GTGT | 33311 |
| Nộp thuế thu nhập doanh nghiệp | 3334 |
| Nộp thuế thu nhập cá nhân | 3335 |

Thiếu một trong ba tài khoản thì lệnh báo lỗi và không thêm gì. Chạy lại không sinh trùng, không đổi mẫu in hay khoản mục đã có. Muốn cài lại mẫu in thì đổi tên mẫu cũ rồi chạy lệnh.

Xem báo cáo: mở **Invoice Tax**, chọn khoảng **ngày hạch toán** của kỳ. Vai trò phân quyền thủ công phải được cấp quyền cho báo cáo này.

### 4. Xuất bằng lệnh (không bắt buộc)

```bash
./run.sh xuat idempiere "Tên tenant" TenUser ./ra 2026-01-01 2026-12-31
```

## Dùng báo cáo

- Trọn năm 01/01 đến 31/12 in mẫu năm; khoảng khác in mẫu giữa niên độ, ví dụ B01a-DN.
- Đơn vị để trống là cộng gộp mọi đơn vị người dùng được xem.
- Dòng **CẢNH BÁO** màu đỏ hiện khi tài sản lệch nguồn vốn, tiền lệch sổ cái, thuyết minh lệch báo cáo, có tài khoản chưa xếp vào chỉ tiêu, hoặc tài khoản kỹ thuật 998x còn số dư.
- Bảng kê thuế: cột **Bán ra** đánh dấu là hóa đơn bán, không đánh dấu là hóa đơn mua. `N Σ` là tổng mua vào, `Y Σ` là tổng bán ra. Dòng `Σ` cuối cùng cộng lẫn cả hai, bỏ qua.
- B09: sửa phần lời ở cửa sổ **Nội dung thuyết minh B09**. Chỗ còn `[Cần bổ sung: ...]` in màu đỏ. Lời mẫu chỉ là gợi ý, không phải chính sách kế toán của doanh nghiệp bạn.

## Hệ thống tài khoản

[coa/tt99.csv](coa/tt99.csv) có 224 tài khoản:

- **184 tài khoản theo Phụ lục II**, trong đó 71 tài khoản cấp 1. Tên 82111 và 82112 được rút gọn cho vừa độ dài ô.
- **40 tài khoản bổ sung**, ghi rõ ở cột `Account_Description`. iDempiere cần một số tài khoản riêng để tự hạch toán (ví dụ 3313 hàng đã nhận chưa có hóa đơn, 998x tài khoản kỹ thuật); số còn lại để thuyết minh tách được doanh thu, chi phí (515x, 632x, 635x).

Điều 11 Thông tư 99/2025/TT-BTC cho phép doanh nghiệp sửa đổi, bổ sung tài khoản, nhưng phải **ban hành Quy chế hạch toán kế toán** nêu rõ sự cần thiết. Dùng tệp này nghĩa là bạn cần quy chế đó.

Tài khoản đầu 62 đặt loại *Asset* và xếp vào hàng tồn kho, để phần chưa kết chuyển sang 154 không làm lệch lãi lỗ.

Công ty cổ phần cần ghi vốn vào 41111 (phổ thông) và 41112 (ưu đãi). Vốn ghi ở 4111 chung vẫn vào mã 411 nhưng không hiện ở 411a, 411b.

## Đổi cách xếp tài khoản

Sửa tệp trong `reports/mau/` rồi chạy lại `./run.sh cai`. Tài khoản được so theo **phần đầu dài nhất**, nên tài khoản con bạn tự thêm sẽ theo tài khoản cha.

| Tệp | Nội dung |
|---|---|
| `tai-khoan.csv` | Tài khoản nào vào chỉ tiêu nào của B01, B02 |
| `luu-chuyen.csv` | Tài khoản nào vào chỉ tiêu nào của B03 |
| `chi-tieu.csv` | Danh sách chỉ tiêu và công thức |
| `thuyet-minh-*.csv` | Mục, dòng và lời mẫu của B09 |

Đổi bố cục in: sửa [tools/tao-mau-in.py](tools/tao-mau-in.py) rồi chạy, đừng sửa tay tệp `.jrxml`.

## Giới hạn

- **Nguồn đối chiếu.** Điều 11 được đọc từ bản PDF có chữ ký số. Phụ lục II, mẫu B01, B02, B03 và hướng dẫn lập ở Phụ lục IV được đối chiếu với **bản chép lại** của bên thứ ba, chưa đối chiếu với bản có chữ ký. Mẫu B09 phần V đến IX chưa đối chiếu được.
- **B09, số mục:** bản này nhảy từ V sang VII. Cần kiểm tra lại với bản gốc.
- **Ngắn hạn và dài hạn chưa được tách.** Phải thu, phải trả, vay, trái phiếu thường, chi phí chờ phân bổ, dự phòng phải trả đều vào ngắn hạn. Trái phiếu giữ đến ngày đáo hạn chỉ tách được khi có bảng `inv_*` của plugin đầu tư [idempiere-vn-investment](https://github.com/umiigata/idempiere-vn-investment); không có thì bỏ qua.
- **Không hợp nhất.** Nhiều đơn vị chỉ được cộng gộp; doanh thu, giá vốn nội bộ chưa loại trừ.
- **Tương đương tiền** (mã 112) và tiền bị hạn chế sử dụng chưa tách khỏi 1281 và 111, 112.
- **B02:** thanh lý tài sản cố định và bất động sản đầu tư chưa bù trừ thành số thuần; lãi trên cổ phiếu để trống.
- **B03:** trả nợ mua tài sản cố định qua 331 nằm ở mã 11 thay vì 21; lãi vay trích trước rồi mới trả nằm ở mã 11 thay vì 14; chênh lệch tỷ giá chưa thực hiện (mã 04) và lãi lỗ thanh lý tài sản cố định chưa tách. Tổng lưu chuyển tiền vẫn khớp.
- **B09** chưa tách được theo ngân hàng, nhóm tài sản, kỳ hạn vay và bên liên quan; phải ghi bằng lời. Lời không lưu riêng từng năm.
- **Bảng kê thuế GTGT chỉ để đối chiếu,** không phải tờ khai và không nộp được cho cơ quan thuế. Bảng lấy từ hóa đơn, không lấy từ sổ cái, nên:
  - có cả hóa đơn còn nháp: hoàn tất hoặc hủy hết trước khi in;
  - không có thuế ghi bằng bút toán tay;
  - hóa đơn ngoại tệ hiện theo nguyên tệ và cộng chung với VND, nên dòng cộng sẽ sai nếu kỳ đó có hóa đơn ngoại tệ;
  - không biết hóa đơn mua vào có đủ điều kiện khấu trừ hay không.
- Chỉ lập cho doanh nghiệp đáp ứng giả định hoạt động liên tục, đồng tiền kế toán VND.

## Kiểm tra

```bash
createdb vnacct_test
pg_restore --no-owner -d vnacct_test ban-sao-luu-idempiere-14-sach.dump
test/run.sh vnacct_test
```

Tập lệnh tạo một tenant mẫu bằng chính [coa/tt99.csv](coa/tt99.csv), ghi sổ 87 bút toán qua máy kế toán của iDempiere, rồi chạy 237 phép so sánh: từng chỉ tiêu với [số mong đợi](test/mong-doi.csv), B09 với B01 và B02, từng tháng, sang năm sau, trước và sau kết chuyển 911. Sau đó thử cài lại, cài cho tenant thứ hai, và in bảng kê thuế từ 6 hóa đơn mẫu để so với [kết quả mong đợi](test/mong-doi-bang-ke.csv). Chỉ chạy được trên database có tên kết thúc bằng `_test`.

## Đóng góp

Cần nhất là kế toán soát `reports/mau/*.csv` và đối chiếu với văn bản gốc. Khi báo lỗi, hãy nêu mã chỉ tiêu, bút toán và điều khoản liên quan; **đừng gửi số liệu thật của doanh nghiệp**.

## Nguồn

- [Thông tư 99/2025/TT-BTC, bản PDF có chữ ký số](https://static3.luatvietnam.vn/uploaded/others/2025/10/30/tt99_3010133637.pdf) (phần thân, không có phụ lục)
- [Phụ lục II](https://vplsdms.vn/phu-luc-ii-thong-tu-so-992025tt-btc-ngay-27102025) và [hướng dẫn lập ở Phụ lục IV](https://vplsdms.vn/upload/post/PLIV_M2_99_2025_BTC.pdf), bản chép lại của bên thứ ba

## Giấy phép

[GNU GPL](LICENSE), phiên bản 2 hoặc (tùy bạn chọn) bất kỳ phiên bản nào về sau; cùng giấy phép với iDempiere. Phần mềm được cung cấp nguyên trạng, không bảo hành; người lập và ký báo cáo chịu trách nhiệm về số liệu.
