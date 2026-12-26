# M-61 Cashflow — bàn giao Backend

PR Mobile #102, HEAD `f9d737d`, dùng `GET /api/v1/reports/cashflow?from=YYYY-MM-DD&to=YYYY-MM-DD` qua ApiClient chung. Hai đầu khoảng ngày được tính theo `entry_date`. Backend yêu cầu JWT hợp lệ và lấy household từ JWT. Ngày tăng dần, mỗi ngày có tối đa một dòng. Phạm vi rỗng trả `{"items":[]}`.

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

OpenAPI hiện chỉ cung cấp tổng theo ngày. UI/UX UC-13 yêu cầu tách tiền mặt và chuyển khoản; cần BA, Mobile và Backend thống nhất hợp đồng trước khi gọi phần tách kênh là đạt. PR #102 còn cần xử lý ngày có số 0, ròng bằng 0, dữ liệu xuất nhất quán và giới hạn retry lỗi cố định. PR này đang bao gồm commit M-52 của PR #101.
