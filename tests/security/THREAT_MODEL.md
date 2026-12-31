# Mô hình mối đe dọa (Threat model) – DT13 "Bán là có sổ"

Phiên bản 0.2 – người soạn: Tấn Tài (QA/DevOps). Cần Ngọc Thái (BA) xem lại phần dữ liệu và quyền.
Phạm vi: app bán hàng offline-first, đồng bộ lên backend, sổ sách, tính thuế, AI/OCR, hạ tầng Docker và CI.

> Sections 1-4 are the historical v0.1 baseline. See section 5 for the latest QA status (31/12/2026).

## 1. Tài sản cần bảo vệ

| Mã | Tài sản | Vì sao quan trọng |
|---|---|---|
| A1 | Dữ liệu bán hàng, sổ sách, thuế của từng hộ | Là số tiền thật và nghĩa vụ thuế của hộ kinh doanh |
| A2 | Thông tin đăng nhập, token, khóa ký JWT | Lộ là mạo danh được mọi hộ |
| A3 | Ảnh hóa đơn, sao kê ngân hàng | Có thể chứa thông tin cá nhân và tài khoản |
| A4 | Tính toàn vẹn của đơn hàng và số hóa đơn | Trùng hoặc mất đơn gây sai thuế |
| A5 | Mã nguồn và cấu hình trong repo (repo đang Public) | Bất cứ ai cũng đọc được |

## 2. Các mối đe dọa và cách phòng

Cột "Trạng thái": **Có** là đã thấy trong code hoặc cấu hình; **Chưa** là chưa làm; **Chưa kiểm chứng** là có nhưng chưa có test chứng minh.

| Mã | Mối đe dọa | Tài sản | Cách phòng | Trạng thái | Kiểm thử liên quan |
|---|---|---|---|---|---|
| T1 | Hộ A xem hoặc sửa dữ liệu hộ B | A1 | `household_id` lấy từ token JWT, không nhận từ body hoặc header tự đặt; lọc theo hộ ở truy vấn | Có (backend Ledger/Tax). Chưa kiểm chứng với Sales | TC-SEC-001 (chưa chạy) |
| T2 | Gọi API không có hoặc sai token | A1, A2 | Guard kiểm tra JWT (chữ ký, hạn, issuer, audience, role) | Có | TC-API-002, TC-SYNC-006 |
| T3 | Lộ mật khẩu, khóa, token trong repo Public | A2, A5 | Không commit `.env`; chỉ có `.env.example` với giá trị mẫu; quét tự động bằng `tests/security/quet_bi_mat.py` | Có. Quét trên main: 0 cảnh báo | Chạy công cụ quét; nên thêm vào CI |
| T4 | Gửi lại đơn (mạng chập chờn hoặc kẻ gian phát lại) tạo đơn trùng | A4 | `client_op_id` kiểu UUID, chống trùng ở server; `Idempotency-Key` với chi phí | Có | TC-SYNC-001, TC-SYNC-002 |
| T5 | Số hóa đơn trùng hoặc đảo thứ tự | A4 | Server cấp số hóa đơn; xử lý theo `local_seq` | Có (máy chủ giả). Chưa kiểm chứng trên backend thật | TC-SYNC-004, TC-SYNC-005 |
| T6 | Sửa số liệu sau khi chốt kỳ thuế | A1, A4 | Khóa kỳ, trả `PERIOD_LOCKED` | Có một phần (Ledger/Tax) | TC-TAX-008 (chưa chạy) |
| T7 | Dữ liệu thật hoặc ảnh hóa đơn chưa che lọt vào repo | A3, A5 | Quy ước: chỉ dùng dữ liệu giả lập (`tools/seed`, SEED=2026); không commit ảnh gốc | Có quy ước. Chưa có công cụ kiểm ảnh | Rà soát thủ công trước khi merge |
| T8 | Cổng Postgres (5432) và mock (4010) mở ra mạng LAN | A1, A2 | Trước đây Docker Compose ánh xạ cổng ra mọi giao diện mạng; nay đã gắn `127.0.0.1:5432:5432` và `127.0.0.1:4010:4010`; mật khẩu demo `change_me` chỉ dùng local | Có (đã sửa trong PR #35, cổng chỉ mở cho 127.0.0.1) | `docker compose ps` |
| T9 | Khóa ký JWT yếu hoặc để mặc định | A2 | `JWT_SECRET` ngẫu nhiên từ 32 ký tự, đặt trong `.env` | Có yêu cầu trong README backend. Chưa kiểm chứng | Cần kiểm tra khi triển khai |
| T10 | Nhánh `main` bị đẩy trực tiếp hoặc merge khi chưa duyệt | A5 | Bật bảo vệ nhánh `main`, bắt buộc có người duyệt và CI xanh | **Chưa** (cần quyền chủ repo) | Việc cần làm |
| T11 | Thư viện có lỗ hổng đã biết | A5 | Chạy `npm audit` định kỳ cho `backend/`; `ai/` dùng `pip-audit`; `mobile/` là Flutter nên cần công cụ riêng | Có một phần: quét backend ngày 04/12 ra 26 lỗ hổng (1 nghiêm trọng, 2 cao) nhưng đều ở thư viện chỉ dùng khi phát triển; thư viện chạy thật ra 0. Chưa quét `ai/` và `mobile/` | `npm audit`, `npm audit --omit=dev` |
| T12 | OCR/AI đọc sai hoặc bị lừa, ghi sai chi phí | A1 | Chi phí OCR luôn ở trạng thái nháp, người dùng phải xác nhận mới ghi sổ | Có (theo README Ledger) | TC-AI-001 (chưa chạy) |
| T13 | CORS quá rộng cho API | A1 | Giới hạn nguồn được gọi theo môi trường | Chưa kiểm chứng (nhánh AI mới thêm cấu hình CORS) | Cần rà soát |
| T14 | Dữ liệu cá nhân trong sao kê bị lộ qua log | A3 | Không ghi nội dung sao kê và token vào log | Chưa kiểm chứng | Cần rà soát |

## 3. Việc cần làm theo thứ tự ưu tiên

1. Bật bảo vệ nhánh `main` (T10) – chủ repo.
2. Gắn cổng Docker vào `127.0.0.1` (T8) – Tấn Tài.
3. Quét `ai/` bằng pip-audit và theo dõi lỗ hổng thư viện dev của backend (T11) – Tấn Tài. Backend đã quét 04/12.
4. Viết và chạy TC-SEC-001: hộ A không thấy dữ liệu hộ B trên backend thật (T1) – Tấn Tài, sau khi Sales được merge.
5. Đưa `quet_bi_mat.py` vào CI (T3) – Tấn Tài.
6. Rà log và CORS (T13, T14) – nhờ Dũng và Hoài Bảo.

## 4. Những điều chưa biết

- Cách đăng nhập chung (Auth) chưa có `/auth/login`; ma trận quyền OWNER, ACCOUNTANT, STAFF cần Ngọc Thái chốt.
- Chưa chạy được test bảo mật trên backend thật vì `POST /sync/sales` mới nằm trên nhánh của Dũng, chưa merge vào `main`.

---

## 5. Cap nhat v0.2 - 31/12/2026

Checkpoint QA: main 1e149e1.
Nguoi kiem thu: Phan Tan Tai (QA/DevOps).
Moi truong: Backend local, PostgreSQL 16 sandbox,
du lieu gia lap, khong su dung database production.

| Ma | Bang chung moi | Trang thai |
|---|---|---|
| T1 | Ledger, Tax, Reports, Sales, Catalog va Inventory isolation | PASS trong pham vi test Backend |
| T2 | Auth HTTP 14/14, Auth Unit 125/125; JWT va role guard | PASS sandbox |
| T3 | Secret scanner: 995 file Git, 0 canh bao | PASS theo pham vi scanner |
| T4 | Sales regression va Ledger idempotency | PASS |
| T6 | Tax Demo confirmation va Ledger period lock | PASS sandbox |
| T8 | PostgreSQL QA chi bind 127.0.0.1 | PASS local |
| T9 | JWT guard, kiem tra secret va token expiry | PASS test; deployment pending |
| T15 | PIN hashing: scrypt, salt, pepper; 12 unit tests | PASS Backend |
| T16 | OTP replay, refresh rotation va logout | PASS voi verifier gia lap |
| T17 | Firebase membership va HTTPS/TLS | PENDING deployment evidence |

### Gioi han nghiem thu

- Auth HTTP su dung Firebase verifier gia lap.
- Sales HTTP guard test su dung service mock.
- Sales Repository isolation da chay tren PostgreSQL that.
- Tax Demo Integration su dung PGlite.
- Secret scanner dung regex, co allowlist va khong quet
  toan bo lich su Git.
- Chua xac minh Firebase that, membership production
  va HTTPS/TLS.
- T5, T7, T10, T11, T12, T13, T14 chua duoc
  nghiem thu lai trong checkpoint nay.

TC-SEC-001: PASS trong pham vi Backend da kiem chung.
TC-SEC-002: PASS theo pham vi scanner.
NFR-04 / UAT-15: PARTIAL, cho bang chung deployment.

### Test case ID reconciliation (BA review, PR #116)

- Excel row 50: TC-API-002 -> TC-API-005 (missing Idempotency-Key, HTTP 422).
- Excel row 51: TC-API-003 -> TC-API-006 (non-integer amount, HTTP 422).
- Excel row 52: TC-SEC-002 -> TC-SEC-003 (Ledger without token, HTTP 401).
- TC-SEC-002 is reserved for secret scanning: 995 tracked files, 0 warnings.
- Excel row 32: TC-LOAD-001 -> TC-LOAD-002 (100-order sync).
- Added TC-PERF-001 (offline save under 1 second) and TC-E2E-003
  (force-stop and recovery); both not run on Android yet.
- Added TC-SEC-004 (role-based authorization): sandbox guard evidence
  exists, but full role matrix and real Auth/membership evidence are pending.
- Earlier report sections retain historical IDs as recorded at those checkpoints.

### Scope of the 275-test group

- Command: `npm.cmd run test:unit -- src/modules/sales src/modules/catalog src/modules/sync src/modules/households`.
- Sales, Catalog, Sync and Households: 31 suites, 275 PASS, 0 FAIL, 0 SKIP.
- Includes `src/modules/sync/sync-changes.integration.spec.ts` (PASS).
- Does not include a separately selected `src/modules/invoice` suite.
  Invoice-related calls within selected Sales tests are not a standalone
  Invoice regression result.
- PR #110 merged at 4c26ca9. BA confirmed that a repeat of the 482 tests
  is not required. The recorded QA run remains tied to 1e149e1.
- NFR-04 / UAT-15 remains PARTIAL; real Firebase Auth, production membership
  and HTTPS/TLS are pending.

Excel tracker: 56 cases, 34 PASS, 15 not run, 7 waiting for backend,
0 FAIL. These are distinct from the 482 automated test results.
