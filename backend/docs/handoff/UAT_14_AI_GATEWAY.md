# UAT-14 và tích hợp Backend–AI

Thái Văn Thành xác nhận UAT-14 đã đạt với nguồn Backend thật. Ngày 20/12/2026, lợi nhuận demo là 550 ₫, dòng tiền vào 1.000 ₫ và ra 450 ₫. Top Products trả Rice `qty=1` và Tea `qty=2`. Trợ lý trả `is_mock=false`. Kiểm thử bàn giao này tập trung vào dữ liệu thuế và Gateway.

## Dữ liệu thuế sandbox

Khởi động Backend từ `backend/` với `npm run build` và `npm run start:prod`. Script này nạp `.env` và dùng `NODE_ENV` trong cấu hình; môi trường bàn kiểm thử là `development`. `DATABASE_URL` trỏ tới `taxbook_sales_test` trên loopback. Bật `TAX_DEMO_ENABLED=true` và `TAX_DEMO_READ_VERSION=2026.2-draft-uat14`. Sau khi đã có fixture Reports cho `report-house-a`, chạy:

```powershell
node --env-file=.env test/sql/uat14-tax-fixture.cjs
```

Script chỉ dùng tài khoản ADMIN trong tiến trình seed cục bộ. Tham số và kỳ dùng khóa idempotency cố định. Nhắc hạn dùng khóa trùng lặp theo hộ, phiên bản, loại kỳ, nhãn kỳ và số ngày báo trước. Hai lần chạy lại trên PostgreSQL giữ nguyên ID của cả ba bản ghi. Token để Thành hoặc Mobile sử dụng được tạo ngay trước buổi thử bằng `npm run token:demo -- report-house-a`, vai trò OWNER, hạn 15 phút.

| GET với JWT OWNER | Kết quả HTTP 200 |
| --- | --- |
| `/api/v1/tax/params?as_of=2026-12-20` | `2026.2-draft-uat14`, bản sao fixture BA v2, `DRAFT_UNVERIFIED`, `approved_by=null`, `official=false`. Ngưỡng trong fixture 1.000.000.000 ₫. |
| `/api/v1/tax/periods` | Kỳ `2026-12` ở trạng thái DRAFT. Doanh thu kỳ và doanh thu lũy kế đều 800 ₫. Tax Engine sandbox tính VAT 0 ₫ và PIT 0 ₫, `official=false`. |
| `/api/v1/tax/demo/reminders` | Kỳ năm 2026, hạn thử nghiệm 01/02/2027, nhắc trước 7 ngày vào 25/01/2027, `Asia/Ho_Chi_Minh`, `official=false`, `delivered=false`. |

Ngày nhắc thử lấy từ lịch B0 của fixture BA, có điều chỉnh cuối tuần. API danh sách lấy hộ từ JWT. OWNER chỉ đọc nhắc hạn của phiên bản sandbox được chọn. API tạo và hoàn thành nhắc hạn vẫn yêu cầu ADMIN. API tham số ưu tiên bộ đã được duyệt. Kỳ thuế chỉ hiển thị kết quả sandbox khi snapshot còn khớp phiên bản Ledger và tham số đang ghim.

## Gateway và kiểm thử

Đặt `AI_SERVICE_URL` thành origin của AI Service do Thành vận hành. Khi chạy cùng máy, origin dev là `http://127.0.0.1:8000`. Khi chạy hai máy, dùng origin được hai bên xác nhận trên Wi‑Fi Private và kiểm tra `GET /ai/health` trả `data_source=backend`. Cấu hình phía AI dùng `AI_DATA_SOURCE=backend`, `BACKEND_API_URL` trỏ tới NestJS và `AI_TODAY=2026-12-20` trong buổi thử.

| Route Gateway | Hợp đồng |
| --- | --- |
| `POST /api/v1/ai/ask` | JSON `question`, tùy chọn `period`. Deadline 15 giây. |
| `POST /api/v1/ai/expense-ocr` | Một multipart field `image`, JPEG/PNG/WebP, tối đa 5 MiB. Gateway nhận MIME mặc định của Dio khi chữ ký tệp xác định được loại ảnh. Deadline 20 giây. |
| `GET /api/v1/ai/suggestions` | Chuyển query tới route gợi ý. Deadline 15 giây. |

Cả ba route kiểm JWT bằng `LedgerAuthGuard` trước khi chuyển nguyên Authorization. Gateway dùng các đường dẫn upstream cố định, giữ HTTP status và JSON của AI, trả `503 PROVIDER_UNAVAILABLE` khi upstream lỗi kết nối, quá hạn, trả JSON không hợp lệ hoặc trả câu trả lời mock. AI tiếp tục dùng JWT đó khi đọc NestJS. Hai host chỉ cần cho phép các kết nối ứng dụng cần thiết trên Wi‑Fi Private. Dừng listener LAN hoặc chuyển `HOST` về loopback trước khi xóa các rule tạm `TaxBook-UAT14-Private` và `TaxBook-UAT14-BlockOtherProfiles`.

Kiểm thử qua AI thật trên máy Thành trả HTTP 200 cho thuế kỳ, câu hỏi gần ngưỡng, nhắc hạn, gợi ý và OCR ảnh mờ `LOW_QUALITY`. JWT hộ khác nhận `NO_DATA` khi hỏi hạn kê khai. Thiếu JWT nhận 401. Jest Gateway kiểm cả JWT sai, từ chối household trong payload, giữ JSON 422 của upstream, file quá giới hạn và hai timeout.

Flutter chạy đạt 17 test repository và màn hình trợ lý/OCR hiện có. Ca riêng dùng `AssistantRepository` và JWT OWNER thật qua NestJS và AI của Thành trả 200 cho cả hỏi hạn và OCR. Khi chạy cùng bộ test Flutter, ca gọi LAN đã rơi vào fallback ở lượt đầu. Deadline phía Mobile cần được kiểm lại trên thiết bị.

PR #92 đã nhận các commit Backend. GitHub báo `DIRTY` do xung đột với nhánh đích ở workflow Mobile và các file DB, sync, test hóa đơn của Mobile. Chưa có check run trên SHA mới. Build NestJS, OpenAPI lint, 4 test Gateway, 51 test Ledger/Tax và fixture kiểm trực tiếp trên PostgreSQL đều đã chạy cục bộ.

## Review PR #97

- Ba mapping Reports khớp contract và bằng chứng UAT-14. Chưa đề nghị approve toàn PR. Các kiểm tra GitHub của PR xanh, job Python chạy suite ở `tests/`, không xác nhận số 148 của `ai/tests/`. Môi trường Windows cục bộ chạy AI suite được 147 pass và 1 fail OCR khi thiếu Tesseract. Kiểm thử OCR trực tiếp qua máy Thành cho HTTP 200 `LOW_QUALITY`.
- `ai/app/services/backend_client.py:47–69` dùng chung 404 cho endpoint tùy chọn và Reports bắt buộc. Một ngày 404 có thể bị bỏ qua và cho tổng thiếu. Chuyển lỗi của Reports bắt buộc thành lỗi nguồn, đồng thời giới hạn số ngày và ngân sách thời gian của cả truy vấn. Khoảng năm hiện phát sinh đến 366 request tuần tự.
- `ai/app/services/backend_client.py:69,145–155` cùng `ai/app/services/assistant_service.py:285` biến số đơn chưa có thành 0. Chỉ hiển thị số đơn khi contract cung cấp giá trị.
- `ai/app/services/backend_client.py:85–94,113–125` có thể cộng trùng khi các kỳ chồng nhau hoặc báo lũy kế từ 20 trang chưa đầy đủ. Dùng `ytd_revenue_vnd` từ Backend khi có, và báo thiếu dữ liệu nếu không chứng minh được đầy đủ và không chồng lấn.
- `ai/app/services/backend_client.py:98–109` bỏ ID và cờ `official/delivered` ở nhắc hạn fallback. Giữ metadata nguồn và nêu rõ lịch sandbox trong câu trả lời. Nhắc hạn demo chỉ đọc được bằng OWNER khi Backend cục bộ bật cấu hình sandbox.
- `mobile/lib/features/assistant/data/assistant_repository.dart:13–14` có deadline riêng 4 giây cho hỏi đáp và 6 giây cho OCR. Thiết bị có thể chuyển sang fallback sớm hơn Gateway. Cần kiểm thử trên app và thống nhất các deadline với Mobile.
