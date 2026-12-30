# Giai đoạn 2 — sandbox PostgreSQL 16 riêng

Chỉ dùng database `taxbook_sales_test` trên PostgreSQL 16 mới. Compose project
`taxbook-stage2` dùng volume `taxbook-stage2_stage2_pgdata`, không dùng volume
hay cổng 55434 của Vincent. PostgreSQL chỉ publish 55435 trên loopback; API
port 3000 cũng publish trên loopback của **postgres** vì Backend và invoice
worker dùng `network_mode: service:postgres`. AI/OCR chạy container riêng trên
Compose network; không có cổng host, Backend gọi `http://ai:8000`.

1. Copy `infra/stage2.env.example` thành `.env.stage2` (Git bỏ qua tệp này). Thay
   password trong cả `POSTGRES_PASSWORD` và `STAGE2_DATABASE_URL` bằng cùng
   một giá trị mạnh, thay `JWT_SECRET`. DSN phải là
   `127.0.0.1:5432/taxbook_sales_test` **bên trong container**.
   Trỏ `FIREBASE_ADMIN_JSON_HOST_PATH` và `AUTH_PIN_PEPPER_HOST_PATH` tới hai
   tệp sandbox Dev ở ngoài repository. Backend bind mount cả hai ở chế độ
   read-only; `GOOGLE_APPLICATION_CREDENTIALS` trỏ vào JSON trong container,
   `FIREBASE_PROJECT_ID=taxbook-pos-dev`. Lệnh khởi động local đọc PIN Pepper
   từ file vào biến môi trường mà không ghi giá trị vào log hoặc image.
   Tệp `mobile/config/env/firebase.local.json` dành cho Flutter/Trinh chỉ chứa
   bốn client defines, được Git ignore; không commit tệp này.
2. Kiểm tra cổng 3000/55435 còn trống và không có project `taxbook-stage2`
   trước khi khởi động. Không chạy `docker compose down -v` trên project cũ.
3. `docker compose --env-file .env.stage2 -f compose.stage2.yml config --quiet`
4. `docker compose --env-file .env.stage2 -f compose.stage2.yml up -d --build`
5. Xem `docker compose --env-file .env.stage2 -f compose.stage2.yml logs migrate`.
   Runner áp 29 SQL steps theo thứ tự workflow `backend-sales.yml`, gồm
   `tax-demo-confirmation.sql` (bước 28) và `027_tax_declaration_inputs.sql`
   (bước 29). Nó chỉ chấp nhận loopback **cổng 5432 nội bộ**, từ chối cổng
   Vincent 55434; cũng từ chối database đã có bảng
   mà chưa có lịch sử, history có lỗ hổng và checksum thay đổi. Chạy lại
   chỉ xác minh checksum, không thi hành lại DDL.
6. Invoice worker **không tự khởi động**. Chỉ bật profile `invoice-worker` sau
   khi cấu hình mock provider thành công (`INVOICE_MOCK_MODE=SUCCESS`).

Sau migration, service one-shot `seed-tax-draft` tự nạp `2026.3-draft` với
trạng thái `DRAFT_UNVERIFIED` vào database sandbox. Service này chỉ chạy khi
`NODE_ENV=development`, `TAX_DEMO_ENABLED=true` và DSN nội bộ là
`127.0.0.1:5432/taxbook_sales_test`. Chạy lại giữ nguyên ID; nếu cùng version
nhưng khác fixture thì dừng, không ghi đè. Backend và Invoice Worker đợi
service này hoàn tất. Backend healthcheck gọi `/api/v1/health` và kiểm tra
PostgreSQL bằng `SELECT 1`; AI healthcheck gọi `/healthcheck` trong container.
Seed gọi `verifyManifest()` của runner chung để kiểm tra manifest 29 bước trước
khi kết nối DB; lịch sử được so với cùng danh sách `files` và
`isCompatibleChecksum()` (LF chuẩn hóa, raw hoặc CRLF cũ). Không duy trì số
bước hay thuật toán checksum riêng. Checksum lạ vẫn bị từ chối.
Backend khai báo tường minh `TAX_DEMO_READ_VERSION=2026.3-draft` cho luồng
đọc thông báo thuế sandbox. Cấu hình này chỉ có hiệu lực với container mới;
không restart stack QA đang phục vụ chỉ để áp dụng giá trị vốn đã là mặc định.

Workflow `stage2-images.yml` build Backend và AI, chạy AI tests trong image,
và xác minh migration + nạp draft hai lần trên PostgreSQL 16 tạm thời không
publish cổng và không dùng volume Stage2/Vincent. Không chạy workflow này
trên database Phase2 đang phục vụ QA.
CI mount `api/` chỉ đọc tại `/api` để OpenAPI contract tests của AI chạy thật.

CI Sales gọi cùng `npm run db:migrate:sales`, không duy trì runner SQL thứ hai.
Runner này chỉ phục vụ sandbox Sales; không thay thế rehearsal runner của Tài
trên schema Ledger riêng. Upgrade phải thử trên **bản sao** database sandbox
có `sales_migration_history`; không tự baseline hoặc chạy trên database nhóm.
Biên bản ghép runner, K0–K9, bản sao Phase2 và giới hạn đối với Vincent:
[PHASE2_SHARED_DB_RUNNER_2026-12-30.md](../backend/docs/handoff/PHASE2_SHARED_DB_RUNNER_2026-12-30.md).

Flutter sandbox: `API_BASE_URL` trỏ API host loopback (Android emulator dùng
`http://10.0.2.2:3000/api/v1`). Backend hiện chỉ cho posting v2 khi
`NODE_ENV=test` **và** `SALES_POSTING_V2=true`; compose không bật các biến này,
nên payload `posting_version: 2` sẽ vào luồng review `SECTOR_POSTING_UNSUPPORTED`
thay vì ghi sổ. Chỉ test v2 trong harness test riêng, không bật cờ trên service
demo. Flutter hiện không gắn `posting_version: 2` trong `mobile/lib`; không
được coi việc mở API là đã xác nhận end-to-end v2.
