# Kịch bản demo Gate 2: quán cơm mất mạng, bán 80 đơn

Người lập: Tấn Tài (QA/DevOps) · 07/12/2026 · Trạng thái: **bản nháp, chưa chạy thử trọn vẹn**

## 1. Yêu cầu của đề cần chứng minh
Quán cơm mất mạng 2 giờ giữa trưa và bán 80 đơn. Khi có mạng lại: đủ 80 đơn lên máy chủ, không trùng, đúng thứ tự, có số hóa đơn liên tục, và sổ cái ghi đủ doanh thu.

## 2. Hiện chứng minh được gì và chưa được gì

| Ý cần chứng minh | Cách chứng minh | Tình trạng |
|---|---|---|
| Đủ 80 đơn, không trùng khi gửi lại | `tests/demo/demo_80_don.py` gọi POST /sync/sales thật | Chạy được trên backend thật. Mới kiểm tra logic với máy chủ giả đơn giản, chưa chạy trên backend của Dũng |
| Đúng thứ tự local_seq dù gửi lộn xộn | Cùng script (4 lô, mỗi lô đảo ngược, lô cuối gửi trước) | Như trên |
| Sổ cái ghi đúng 1 dòng doanh thu mỗi đơn, tổng tiền khớp | Cùng script, đọc GET /ledger | Như trên |
| Bán thật trên app khi tắt mạng | Cần app Flutter chạy nối backend | **Chưa làm được**: chờ nhánh integration/mobile của Gia Bảo vào main |
| Số hóa đơn chính thức liên tục | Cần backend trả số hóa đơn tăng dần | **Chưa kiểm tra được**: POST /sync/sales chưa trả invoice_no, và hóa đơn mock hiện có số là chuỗi băm, không tăng dần |

Điểm cuối là một khoảng trống thật. Cần hỏi Dũng khi nào server cấp số hóa đơn liên tục (kỳ vọng theo đề), vì demo sẽ bị hỏi.

## 3. Chuẩn bị (làm trước buổi demo)
1. Postgres Docker chạy, database `taxbook_sales_test` đã có bảng Ledger, Sales và `sales_accounting_config` (xem hướng dẫn 6 bước dựng database sandbox).
2. Hộ `ho-a` đã khai báo mã ngành trong `sales_accounting_config`.
3. Backend bật bằng `npm.cmd start` với `DATABASE_URL` trỏ vào `taxbook_sales_test`.
4. Token: `$env:BACKEND_TOKEN = (npm.cmd run token:demo --silent -- ho-a).Trim()` (hết hạn sau 15 phút, lấy lại ngay trước khi demo).

## 4. Các bước demo (khoảng 5 phút)
1. **Giới thiệu (30 giây).** "Quán cơm mất mạng 2 giờ, bán 80 đơn. Em mô phỏng thiết bị bằng script vì app đang chờ nối."
2. **Chạy script (1 phút).**
   ```
   python tests\demo\demo_80_don.py
   ```
   Kết quả đúng: `80 don, tong ... dong, so cai khop, gui lai khong trung`, rồi `OK test_kich_ban_80_don_mat_mang`.
3. **Giải thích những gì vừa kiểm tra (1 phút).**
   - Gửi 4 lô, lô cuối gửi trước, mỗi lô đảo ngược: máy chủ vẫn trả kết quả theo local_seq.
   - Gửi lại cả 80 đơn: tất cả báo trùng, `sale_id` không đổi.
   - Sổ cái: mỗi đơn đúng 1 dòng REVENUE, tổng tiền khớp tổng 80 đơn.
4. **Trả lời thẳng về phần chưa có (1 phút).** "Số hóa đơn chính thức liên tục chưa chứng minh được vì backend chưa trả số hóa đơn; em đã ghi vào báo cáo cho Dũng."
5. **Đo tải (30 giây, nếu còn thời gian).**
   ```
   python tests\load\test_tai_100_don_http.py
   ```
   Đọc số giây in ra so với giới hạn 30 giây.
6. **Kết (30 giây).** Nêu 46 test case, 26 đạt, 0 thất bại, và các việc đang chờ (app nối backend, số hóa đơn, API calculate).

## 5. Nếu bước nào lỗi
- `SKIP ... 503`: hộ chưa có mã ngành trong `sales_accounting_config`; kiểm tra lại mục 3 bước 2 và token phải của `ho-a`.
- `SKIP ... backend chua chay`: chưa bật backend.
- `LOI ... tra 401`: token hết hạn, lấy lại.
- `LOI` khác: ghi nguyên dòng, không demo tiếp bước đó, báo Dũng (đây có thể là lỗi thật của backend).

## 6. Chưa làm
- Chạy thử toàn bộ trên backend thật (cần máy của Tài).
- Bán 80 đơn thật trên app khi tắt mạng.
- Kiểm tra số hóa đơn liên tục.
