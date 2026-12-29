# M-61 Cashflow — bàn giao Backend

## Hợp đồng M-52 và M-61 hiện hành

Theo UC-10, khi chủ hộ đã thanh toán toàn bộ chi phí vào ngày nhập, gửi `POST /api/v1/expenses` với JWT, `Idempotency-Key` dạng UUID và phương thức `CASH` hoặc `BANK_TRANSFER`.

```json
{"date":"2026-12-20","amount_vnd":200000,"category":"supplies","source":"MANUAL","payment_method":"BANK_TRANSFER"}
```

HTTP 201 trả `confirmed: true` và `payment_method: "BANK_TRANSFER"` cùng thông tin chi phí. Ledger ghi một dòng `EXPENSE` +200.000 và một dòng `BANK` −200.000 trong cùng transaction. Daily Profit tính chi phí từ dòng `EXPENSE`. Cashflow chỉ cộng 200.000 vào dòng tiền ra. `CASH` ghi dòng tiền vào sổ tiền mặt theo cùng nguyên tắc. Gửi lại cùng key và payload trả cùng ID. Mobile cần đưa `payment_method` vào fingerprint để tránh dùng lại key khi người dùng đổi phương thức.

Request cũ không có `payment_method` vẫn ghi chi phí và không tạo biến động tiền. Việc thiếu phương thức chưa xác lập công nợ. OCR chỉ là nháp cho tới khi xác nhận ghi sổ và không tự suy ra đã trả tiền. Cần BA chốt vòng đời chi phí chưa trả, thanh toán sau hoặc từng phần, quyền sửa/hủy và thời điểm ghi điều chỉnh kế toán so với hoàn tiền thực tế. Cashflow tiếp tục trả tổng theo ngày. Cần thống nhất cách phân nhóm thẻ/QR/chuyển khoản trước khi mở trường tách kênh theo UC-13.

PR #101 `1ac3a64` đã có lựa chọn tiền mặt/chuyển khoản ở UI. Trinh cần nối lựa chọn vào payload. PR #102 `ac5ecf7` giữ nguyên HEAD, nên trạng thái review cũ vẫn áp dụng.

`GET /api/v1/reports/cashflow?from=YYYY-MM-DD&to=YYYY-MM-DD` dùng ApiClient chung. Hai đầu khoảng ngày được tính theo `entry_date`. Backend yêu cầu JWT hợp lệ và lấy household từ JWT. Ngày tăng dần, mỗi ngày có tối đa một dòng. Phạm vi rỗng trả `{"items":[]}`.

Sandbox chạy với `NODE_ENV=development`, `REPORTS_MODE=DEMO` và PostgreSQL `taxbook_sales_test` trên loopback. Backend đã kiểm thử ở `http://127.0.0.1:3000/api/v1`. Chỉ dùng IP LAN đã được xác nhận trên mạng Private khi chạy từ máy khác.

## Fixture và kết quả thật

Hộ `report-house-a`, khoảng `2026-12-01` đến `2026-12-20`, HTTP 200.

```json
{"items":[{"date":"2026-12-20","inflow_vnd":1000,"outflow_vnd":200}]}
```

Ròng là 800 ₫. PostgreSQL có một bút toán tiền vào 1.000 ₫ và hai bút toán tiền ra 100 ₫ mỗi khoản. Fixture giữ nguyên. Số lịch sử 450 ₫ bao gồm thêm 250 ₫ chi phí thuần chưa có bút toán thanh toán. Daily Profit vẫn là 550 ₫. Cashflow dùng dấu của bút toán `CASH`/`BANK`, gồm khoản hoàn trả và đảo thanh toán. Ngày hủy theo ngày bút toán Ledger hiện hành.

Các ca kiểm gồm ngày sai, khoảng ngược hoặc thiếu tham số trả 422; token thiếu/sai/hết hạn trả 401; JWT hộ khác không đọc được dòng tiền của fixture. Regression PostgreSQL kiểm bán có thanh toán, hoàn một phần, đảo phần còn lại, chạy lại idempotent và chi phí chưa có thanh toán.

## Mobile integration

Đặt `API_BASE_URL` thành Base URL đã xác nhận, `ENABLE_FAKE_AUTH=false` và `ENABLE_FAKE_SYNC=false`. Nếu kiểm cả UI với Auth thật, cần Firebase test; khi chưa có, dùng JWT OWNER trong bộ nhớ của test harness Flutter. Tạo khi cần từ `backend/` bằng `npm run token:demo -- report-house-a`, hạn 15 phút. Dùng bộ lọc tùy chọn theo ngày fixture, không theo ngày máy hiện tại.

PR #102 chứa commit M-52 của #101. Regression trước đã xác nhận ngày 0 và CSV. Review hiện hành còn yêu cầu từ chối số tiền vượt giới hạn trước khi parse.
