# Hướng dẫn Reports DEMO cho Thành

Tài liệu này mô tả cách gọi Reports sandbox trong backend TaxBook POS. Không kết nối database production và không dùng số liệu làm báo cáo kế toán/thuế chính thức.

## 1. Bật chế độ DEMO

Trong `backend/.env` cục bộ (không commit file này), dùng một database PostgreSQL test riêng:

```dotenv
NODE_ENV=development
REPORTS_MODE=DEMO
DATABASE_URL=postgresql://dt13:<local-test-password>@127.0.0.1:5432/taxbook_sales_test
JWT_SECRET=<random-local-secret-at-least-32-characters>
JWT_ISSUER=taxbook-pos
JWT_AUDIENCE=taxbook-pos-api
PORT=3000
```

Reports guard từ chối `NODE_ENV=production`, mọi `REPORTS_MODE` khác `DEMO`, hostname không phải loopback, và database không có tên chính xác `taxbook_sales_test`. Chỉ dựng database test disposable; không trỏ biến này vào shared/staging/production DB.

Khởi động Backend từ thư mục `backend`:

```bash
npm ci
npm run build
npm run start:dev
```

Base URL: `http://127.0.0.1:3000/api/v1`.

## 2. JWT và household scope

Mọi endpoint Reports yêu cầu `Authorization: Bearer <JWT>` hợp lệ theo `JWT_SECRET`, issuer và audience ở trên. Controller lấy `household_id` từ JWT; client không truyền household ID trong query để chọn tenant.

Để thử local, dùng `npm run token:demo -- <existing-test-household-id>` sau khi build. Lệnh này chỉ ký JWT OWNER cục bộ hạn 15 phút, không tạo account, không kiểm tra user thật và không được dùng ở production. Household ID phải là fixture đã có dữ liệu trong database test; không dùng token giả này để đại diện cho Auth/Firebase E2E.

Ví dụ Bash:

```bash
cd backend
TOKEN="$(npm run token:demo -- report-house-a | tail -n 1)"
curl -H "Authorization: Bearer $TOKEN" \
  'http://127.0.0.1:3000/api/v1/reports/daily-profit?date=2026-12-20'
```

Nếu token thiếu/hết hạn, API trả 401; token không có quyền phù hợp trả 403; guard sai cấu hình sandbox trả 503.

## 3. Endpoint và mẫu dữ liệu sandbox

Các mẫu dưới đây lấy từ fixture test `reports.test.ts` chạy trên sandbox PostgreSQL-compatible. Đây là dữ liệu giả, không phải kết quả production.

### Lợi nhuận theo một ngày

```http
GET /api/v1/reports/daily-profit?date=2026-12-20
Authorization: Bearer <JWT>
```

```json
{"date":"2026-12-20","revenue_vnd":800,"expense_vnd":250,"profit_vnd":550}
```

Lưu ý: endpoint hiện nhận đúng một tham số `date`, không nhận `from`/`to`.

### Sản phẩm bán chạy

```http
GET /api/v1/reports/top-products?from=2026-12-02&to=2026-12-02&limit=10
Authorization: Bearer <JWT>
```

```json
{"items":[{"product_id":"rice","name":"Rice","qty":1,"revenue_vnd":85},{"product_id":"tea","name":"Tea","qty":2,"revenue_vnd":85}]}
```

### Dòng tiền

```http
GET /api/v1/reports/cashflow?from=2026-12-20&to=2026-12-20
Authorization: Bearer <JWT>
```

```json
{"items":[{"date":"2026-12-20","inflow_vnd":1000,"outflow_vnd":200}]}
```

Cashflow mới chỉ tính bút toán tiền mặt và ngân hàng đã ghi sổ. Fixture UAT-14 giữ nguyên. Kết quả cũ 450 ₫ có thêm 250 ₫ chi phí thuần chưa có bút toán thanh toán; kết quả hiện tại là 200 ₫. Daily Profit vẫn tính lợi nhuận 550 ₫. Xem `src/modules/reports/README.md`.

## 4. Trợ lý AI đọc Reports

Cấu hình AI cục bộ để chọn backend thay mock:

```dotenv
AI_DATA_SOURCE=backend
BACKEND_API_URL=http://127.0.0.1:3000/api/v1
BACKEND_TIMEOUT_S=3
```

Gọi `POST /ai/ask` với **cùng JWT người dùng** trong header Authorization; AI backend client chuyển tiếp bearer token và không nhận `household_id` trong payload:

```bash
curl -X POST 'http://127.0.0.1:8000/ai/ask' \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"question":"Hôm nay lãi bao nhiêu?"}'
```

`AI_DATA_SOURCE=mock` chỉ đọc fixture JSON; không dùng mode đó làm bằng chứng Reports từ backend thật.

**Contract cần Thành xử lý/kiểm tra trong PR #94 hoặc follow-up trước khi nói AI→Reports hoạt động:** code `BackendClient` hiện gửi `from`/`to` cho `/reports/daily-profit`, trong khi API cần `date`; `top-products` response trả `name`/`qty` nhưng mapper hiện đọc `name` (fallback có) và `quantity` (không khớp `qty`); `cashflow` API trả `items` ngày với `inflow_vnd`/`outflow_vnd`, còn mapper AI đang tìm object `cash`/`bank`. Vì vậy config trên chỉ bật datasource; chưa đủ để xác nhận mọi câu hỏi Reports chạy đúng cho tới khi mapping được sửa và có contract test. PR #94 hiện sửa OpenAPI error envelope/OCR nhưng vẫn cần kiểm tra scope Reports riêng.

## 5. Kiểm thử và an toàn

- `npm run test:reports` kiểm tra service, guard, validation, tenant isolation và sample responses.
- `npm run test:reports:postgres` chạy test PostgreSQL khi có `TEST_DATABASE_URL` tới database test cô lập.
- Workflow `Backend Sales and Inventory` chạy test Reports cùng PostgreSQL service.
- Không seed dữ liệu vào production; không log/commit JWT hoặc secret; không coi DEMO response là số liệu thuế/kế toán chính thức.
