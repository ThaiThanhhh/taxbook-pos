# PR #112 — Phase2 Reports/Tax QA checkpoint (2026-12-30)

## Phạm vi và bằng chứng

- PR #112 dùng nhánh remote `feature/giai-doan-2-postgres16-isolated`; checkpoint này chỉ gồm [Dockerfile](../../Dockerfile), [Compose Phase2](../../../compose.stage2.yml) và tài liệu này.
- Người dùng xác nhận QA Reports/Tax **4/4 PASS**: Reports daily-profit, Reports cashflow, Tax Demo và kỳ thuế 2026-Q4. Đây là kết quả nghiệm thu do người dùng cung cấp; không chạy lại regression tại checkpoint này.
- Đối chiếu PostgreSQL **chỉ đọc** trên Phase2 `taxbook_sales_test` (host `127.0.0.1:55435`): household QA `2127ca29-f560-494a-8a3f-b926c64c06ea` có OWNER hoạt động; kỳ `2026-Q4` là `DRAFT`, ngày `2026-10-01` đến `2026-12-31`, đã gắn tham số; đúng một bộ `2026.3-draft` có trạng thái `DRAFT_UNVERIFIED`.
- Backend đang dùng `NODE_ENV=development`, `REPORTS_MODE=DEMO`, `TAX_DEMO_ENABLED=true`, `SALES_REFUND_SANDBOX=true`, `SALES_REFUND_MOCK_PAYOUT=CONFIRMED`, Firebase Dev `taxbook-pos-dev`. Invoice Worker đang dùng `INVOICE_MOCK_MODE=SUCCESS`; AI/OCR và PostgreSQL Phase2 đang chạy. Không thay đổi cấu hình production.
- Image Backend có `tax/` và `backend/assets/` để nạp BA draft và font báo cáo. Các guard Auth và sandbox giữ nguyên. Không đưa credentials, token, PIN, Firebase local hoặc `.env.stage2` vào Git/image.

## Việc còn lại — Tài phụ trách migration runner

[Runner Phase2 hiện tại](../../scripts/sales-migrations.cjs) và CI [backend-sales.yml](../../../.github/workflows/backend-sales.yml) dùng manifest 29 bước, có thứ tự và SHA-256. **Tấn Tài** tiếp tục thống nhất một migration runner/manifest chính thức với nhóm: đối chiếu đủ 29 bước (gồm tax demo confirmation và 027), kiểm tra rerun/checksum và bản nâng cấp, xác định chính sách triển khai ngoài sandbox; tránh tạo runner thứ hai. Checkpoint này không sửa migration runner và không coi Phase2 sandbox là phê duyệt migration production.

Cập nhật sau checkpoint: kết quả tích hợp runner chung và thử trên bản sao
database được ghi riêng tại [biên bản runner](./PHASE2_SHARED_DB_RUNNER_2026-12-30.md).

## Khởi động lại trên cùng máy/volume khi về nhà

Chỉ dùng **các container và volume Phase2 đã có**. Trước khi chạy, xác minh Docker Desktop hoạt động, volume `taxbook-stage2_stage2_pgdata` vẫn tồn tại và cấu hình local ngoài repo còn đủ. Nếu thiếu volume hoặc image, **dừng để khôi phục từ backup**, không khởi tạo database rỗng. Không dùng cổng Vincent Store `55434`.

```powershell
docker volume inspect taxbook-stage2_stage2_pgdata
docker ps -a --filter name=taxbook-stage2
docker start taxbook-stage2-postgres-1
docker exec taxbook-stage2-postgres-1 pg_isready -U taxbook_stage2 -d taxbook_sales_test
docker start taxbook-stage2-backend-1 taxbook-stage2-ai-1 taxbook-stage2-invoice-worker-1
docker ps --filter name=taxbook-stage2
Invoke-WebRequest http://127.0.0.1:3000/api/v1 -UseBasicParsing
```

Các lệnh `docker start` chỉ khởi động lại container cũ, giữ nguyên volume, cấu hình Firebase Dev và Worker mock SUCCESS; không tự chạy migration. Backend API ở host `127.0.0.1:3000`; PostgreSQL Phase2 ở host `127.0.0.1:55435`, nhưng DSN **bên trong** Backend/Worker vẫn dùng loopback cổng `5432` do `network_mode: service:postgres`. File [stage2.env.example](../../../infra/stage2.env.example) chỉ là mẫu; file thật và secrets phải ở ngoài repository.

Nếu tunnel cũ không còn, sau khi API local trả 200 hãy chạy **một** Quick Tunnel chỉ đến Backend:

```powershell
cloudflared tunnel --url http://127.0.0.1:3000
```

Dùng binary `cloudflared` đã cài ở vị trí ổn định ngoài repo. Quick Tunnel có thể cấp hostname mới sau mỗi lần khởi động; kiểm tra HTTPS và cập nhật `API_BASE_URL=https://<hostname-moi>/api/v1` cho Trinh. Không tunnel PostgreSQL, AI/OCR hoặc trang QA local cổng 3011. Không chép secrets vào lệnh hoặc báo cáo.

## Notifications checkpoint — chưa nghiệm thu Phase2

- Backend regression tập trung PASS: lịch nhắc/idempotency và BA v2 trên sandbox test; PostgreSQL HTTP test PASS cho OWNER đọc `/tax/demo/reminders`, cô lập household, 401 khi thiếu Bearer và 403 khi OWNER thử tạo lịch. Không chạy lại regression lớn.
- Đối chiếu Phase2 chỉ đọc: household QA `2127ca29-f560-494a-8a3f-b926c64c06ea` có kỳ `2026-Q4` trạng thái `DRAFT`, gắn `2026.3-draft`, nhưng có **0 reminder** và chỉ một account OWNER. API tạo reminder yêu cầu ADMIN; không tạo fixture bằng SQL hoặc bỏ qua guard. Việc tạo lịch mẫu tạm hoãn đến khi có phiên ADMIN hợp lệ cùng household.
- Backend hiện dùng mặc định `TAX_DEMO_READ_VERSION=2026.3-draft`; Compose nay khai báo tường minh giá trị này cho lần dựng container tiếp theo. Không restart stack QA để áp dụng cấu hình vốn đã là mặc định.
- API local trả 401 cho `/tax/demo/reminders` và `/reminders` khi không có Bearer. Quick Tunnel không chạy tại thời điểm audit; bảo mật HTTPS từ ngoài chưa được xác minh. Không mở tunnel mới trong checkpoint này.

## AI/OCR — bằng chứng tích hợp PR #114 (sau checkpoint)

- PR #114 đã merge vào main tại `b70fba7d9aa331bcb0e73c7dd0bbe36bb1144f11`.
  Patch 7 file chỉ trong `ai/` được cherry-pick vào nhánh local PR #112 dưới
  commit `3f3a6c648543cd143200bea6bafaa14483056009`, sau đó nhánh PR #112
  được cập nhật từ `origin/main` dưới merge `30148e867d28ab38d724ba29aa7305fd679bd024`
  để PR diff không lặp lại code AI đã ở main. Không conflict với Backend,
  runner hoặc PR #111; không merge PR #112 vào main.
- Build image AI từ source này PASS. `pytest -q` trên bốn file bị ảnh hưởng
  [OCR ngày bằng chữ](../../../ai/tests/test_ocr_ngay_chu.py),
  [cách hỏi tự nhiên](../../../ai/tests/test_cach_hoi_tu_nhien.py),
  [thuế tháng khi chỉ có kỳ quý](../../../ai/tests/test_thue_thang_khi_chi_co_ky_quy.py)
  và [Backend review contract](../../../ai/tests/test_backend_review_97.py):
  **513 passed, 0 failed**, 2 cảnh báo không làm hỏng test. Container test
  không có network; không ghi Phase2/Vincent và không chạy toàn bộ AI suite.
- Các test xác minh OCR chọn ngày hóa đơn theo nhãn, không lấy nhầm hạn thanh
  toán; trợ lý hiểu cách hỏi hạn thuế/chi phí và phân biệt số thuế kỳ quý với
  kỳ tháng. Test contract dùng response mock; **chưa xác minh** số AI trả ra
  khớp Reports thật của household QA qua Backend Phase2, cũng chưa xác minh
  OCR hai ảnh mẫu rõ/mờ qua Backend thật. Không ghi các mục này là E2E PASS.
- Stack đang phục vụ Trinh không được build lại hoặc restart trong lần kiểm tra
  này; kết quả PR #114 chỉ áp dụng cho image test mới, chưa khẳng định đang
  chạy trên Phase2 hay tunnel.

## Nghiệm thu cuối sau merge PR #112 — trạng thái 31/12/2026

- `origin/main` hiện ở `91e0b0b864fca26d08c8e3af7ce408ee4a7fa530` (merge PR #109);
  PR #112 merge tại `e1af2546515f7e24579793baf0a49c23fec2152c`.
  Từ `e1af254` đến `91e0b0b`, chỉ `mobile/` thay đổi; Backend, AI, Compose,
  migration và config của stack đã build không đổi.
- Backup Phase2 `127.0.0.1:55435/taxbook_sales_test` được tạo bằng `pg_dump -Fc`
  chỉ đọc, 135812 byte, SHA-256
  `73AD5963052A394A1E79D72C75ABBA1803C5D2829FC78FEC340FCDF342F2C868`.
  Bản bền nằm ngoài Git tại
  `D:/TaxBookBackups/Phase2/phase2-final-main-91e0b0b-20261230.dump`, ACL chỉ
  cho tài khoản local và SYSTEM. Khôi phục thật trên PostgreSQL 16 tạm không
  publish cổng PASS: 39 bảng, 29 migration, 1 tham số `2026.3-draft`, đúng 1
  household QA, 1 OWNER active, kỳ `2026-Q4` vẫn `DRAFT`. Bản sao sau chạy
  runner/seed từ image mới: áp **0** migration, xác minh **29**, hash schema
  và dữ liệu không đổi. Không áp migration lên DB thật.
- Compose từ main đã build Backend, AI, migrate, seed và Invoice Worker.
  Chỉ AI, Backend, Worker được recreate bằng `--no-deps`; PostgreSQL container
  và volume `taxbook-stage2_stage2_pgdata` không đổi. Backend/API health 200,
  AI health tốt, Backend gọi AI nội bộ HTTP 200, Worker running với
  `INVOICE_MOCK_MODE=SUCCESS`. Firebase Dev `taxbook-pos-dev`: hai mount
  credentials/PIN pepper đọc được, Firebase Admin lấy access token thành công
  (không in token). API Reports và AI ASK/OCR đều trả 401 khi không có Bearer.
- **AI/OCR E2E qua Backend PASS theo ảnh chụp QA OWNER trên Chrome do người dùng
  cung cấp**: trang QA local `127.0.0.1:3011` yêu cầu đúng role OWNER và
  household QA trước khi gọi API. `GET /reports/daily-profit?date=2026-12-30`
  trả HTTP 200, `revenue=0`, `expense=355000`. AI ASK qua Backend trả HTTP 200,
  `status=ANSWERED`, `sources=2`, câu trả lời doanh thu 0 đ và chi phí
  355.000 đ; hai số khớp Reports.
- Hai ảnh OCR **tổng hợp, không phải hóa đơn thật** qua Backend trả HTTP 200:
  ảnh rõ `DRAFT`, ngày `2026-12-30`, `amount=25000`, cần người dùng xác nhận;
  ảnh mờ `LOW_QUALITY`, không có ngày/số tiền, cũng cần xác nhận. Sau lượt
  kiểm tra, truy vấn chỉ đọc trong `taxbook_sales_test` cho household QA vẫn
  có đúng **1 expense và 2 ledger entries**, bằng baseline trước lượt kiểm
  tra: OCR không tự ghi chi phí hoặc bút toán. Không lấy token từ ứng dụng,
  không fake Auth, không gửi OTP/PIN qua chat. Bằng chứng là ảnh chụp kết quả
  của trang QA và truy vấn đếm PostgreSQL, không phải log chứa credentials.
- PR #108 đã merge tại `c925a46495d392ba0003f177c93638a62aaf003f`;
  PR #109 đã merge tại `91e0b0b864fca26d08c8e3af7ce408ee4a7fa530`.
  Android nghiệm thu cùng Trinh cần APK từ main mới và phiên QA hợp lệ;
  checkpoint này chưa build/cài APK.

## Giới hạn checkpoint

Không reset database/volume, không sửa dữ liệu Vincent Store, không chạy lại regression cũ. PR #112 đã được merge; không tự merge thêm PR nào trong checkpoint này. Reports/Tax vẫn là sandbox demo với tham số thuế `DRAFT_UNVERIFIED`, không phải kết quả khai thuế chính thức.
