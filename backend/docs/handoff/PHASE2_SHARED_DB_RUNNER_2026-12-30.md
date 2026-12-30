# Bàn giao runner chung PostgreSQL 16 — PR #112 (30/12/2026)

## Phạm vi và nguồn

- Nền PR #112: `ab558be`; ghép chính xác commit Tấn Tài
  `337bb3d7448c40e1c6995d2c5cd353b9196845de` bằng cherry-pick local
  `ccd9b1e8851ed87bf819d0142f1ffde247b1deb0`. Sau checkpoint runner,
  tích hợp `origin/main` tại `cc0749a74af8a71882bc3ede55435e56f250ab56`
  bằng merge local `a23e6c84ec6e4c8457f9d89520fba1ee40f7170c`, không conflict.
- Manifest chính thức `backend/migrations/sales-migration-manifest.json` có 29
  bước, gồm `tax-demo-confirmation.sql` và `027_tax_declaration_inputs.sql`.
  Runner `backend/scripts/sales-migrations.cjs` kiểm tra đường dẫn, thứ tự,
  SHA-256 chuẩn hóa LF và lịch sử trước khi áp bước mới.
- Seed `backend/scripts/seed-tax-draft.cjs` dùng `verifyManifest()` và
  `isCompatibleChecksum()` từ runner; không giữ bảng checksum hay số bước thứ
  hai. Chỉ cho phép sandbox `NODE_ENV=development`, `TAX_DEMO_ENABLED=true`,
  DSN loopback `5432/taxbook_sales_test` bên trong namespace PostgreSQL.

## Bằng chứng test cách ly

| Kiểm tra | Kết quả |
| --- | --- |
| K0–K9 của Tài (`infra/test_migration_runner.py`) | 15 đạt, 0 sai; gồm database sạch, rerun, manifest/checksum sai, CRLF legacy, nâng cấp 28→29 trên test DB và API export |
| `docker compose -f compose.stage2.yml config --quiet` | PASS với biến giả, không dùng cấu hình QA thật |
| Build Compose chỉ `migrate` và `seed-tax-draft` | PASS; không build AI/OCR hoặc restart stack QA |
| PostgreSQL 16 tạm, không publish cổng/không gắn volume | Lần đầu áp 29, lần hai áp 0 và xác minh 29 |
| Seed trên DB sạch | Hai lần PASS; `tax_param_set` có đúng 1 bản `2026.3-draft`, cùng ID |
| Seed với checksum CRLF cũ / checksum giả | Chấp nhận CRLF; từ chối checksum giả; chỉ thử trên DB tạm |
| Bản sao Phase2 từ `pg_dump -Fc` | Restore PASS; runner áp 0/xác minh 29; seed hai lần PASS |
| So sánh bản sao gốc với bản sao đã chạy runner+seed | Hash schema và data sau khi lọc comment/marker `pg_dump` ngẫu nhiên đều **trùng**; 39 bảng, 29 history và 1 tax-param trước/sau |

Backup Phase2 được tạo bằng `pg_dump -Fc` chỉ đọc, nằm **ngoài Git** dưới
`%TEMP%/taxbook-pr112-db-rehearsal/phase2.dump`, ACL giới hạn user local và
SYSTEM. Kích thước 135812 byte, SHA-256
`9AF20B7589EBD98844DB2B2304174E84C825148E5F0177E078670C6A83D5CEA0`.
Dump có thể chứa dữ liệu QA; không tải lên, không commit hoặc gửi cho bên thứ ba.
Mọi thao tác restore/migrate/seed chỉ chạy trên container PostgreSQL tạm không
publish cổng. Không chạy migration lên Phase2 hay Vincent.

## Lịch sử database đang chạy và giới hạn triển khai

- Phase2 `127.0.0.1:55435/taxbook_sales_test`: truy vấn chỉ đọc cho thấy
  `sales_migration_history` đủ 29/29 và 39 bảng public. Bản sao nâng cấp
  **29→29**, không chứng minh nâng cấp một Phase2 đang thiếu bước.
- Vincent `127.0.0.1:55434/taxbook_sales_test`: truy vấn chỉ đọc cho thấy
  30 bảng public và **không có** `sales_migration_history`. Runner chung
  không được tự baseline hoặc chạy trên Vincent; cần Bảo/Tài thống nhất mapping
  schema, backup/rollback và lịch sử tương thích trước khi xét chuyển đổi.
- K5 đã chứng minh nâng cấp **28→29 trên DB test độc lập**, không phải bản sao
  dữ liệu Vincent. Chưa có phê duyệt migration production hoặc chuyển dữ liệu.
- Compose hiện giữ một PostgreSQL 16 và database nghiệp vụ `taxbook_sales_test`
  dùng chung cho Backend/Invoice Worker; AI/OCR chạy container riêng. Không
  thay đổi guard sandbox, secret, volume hay dịch vụ đang phục vụ Trinh.

## Kiểm tra tích hợp PR #111 sau merge

Build Backend test-stage từ source đã merge PASS. Test tập trung: Sales batch
offline review/retry 1/1; Sales Sync trên PostgreSQL 16 **tạm** không publish
cổng 3/3 (imported period, Full Refund `PERIOD_LOCKED`, Cancel đơn tháng trước);
Ledger tax confirmation 1/1 và Ledger property snapshot 1/1. Tổng 6/6 test
được chọn PASS. Test Ledger đầu tiên thiếu mount fixture `/app/tax` trong
test-stage nên báo 500; chạy lại với `tax/` và `config/tax/` mount read-only PASS.
Không chạy toàn bộ regression, không dùng database Phase2/Vincent.

## Khi triển khai sau review

1. Review commit runner của Tài và diff seed trên PR #112; chốt owner của
   manifest/runner chung, không duy trì runner thứ hai.
2. Lấy backup/kiểm tra restore trong môi trường test riêng; chỉ áp trên DB có
   lịch sử hợp lệ và DSN đã kiểm tra. Nếu không có history như Vincent, dừng.
3. Giữ migrate/seed one-shot hoàn tất trước Backend/Worker; bảo toàn các guard
   `NODE_ENV`, `TAX_DEMO_ENABLED`, DSN loopback và không expose DB ra ngoài.
