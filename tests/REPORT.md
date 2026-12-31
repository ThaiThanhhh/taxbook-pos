# Báo cáo kiểm thử DT13 "Bán là có sổ"

Người lập: Tấn Tài (QA/DevOps) · Cập nhật: 07/12/2026 · Theo TEST_PLAN v0.1 · Bảng test case chi tiết: Test_case_DT13_QA.xlsx

## 1. Tóm tắt
- Có **52 test case**, đã chạy và **đạt 33**, **6 chờ backend** (test đồng bộ POST /sync/sales, tự bỏ qua khi chưa có backend), **13 chưa chạy** (cần phần của nhóm khác). Chưa có test nào thất bại.
- Đã chạy **8 test nghiệm thu trên backend Ledger/Tax thật** (chạy cục bộ với Postgres, cả 8 đạt). Các test còn lại chạy trên hàm tính độc lập, máy chủ giả và mock.
- Test của backend (do nhóm viết): 40 test, 39 đạt, 1 bỏ qua vì cần Postgres. npm audit: 26 lỗ hổng, **tất cả nằm ở gói dev**, phần chạy thật (runtime) là 0.
- Dữ liệu giả lập đạt yêu cầu đề: 50 hộ, 5 nhóm ngành, 20.000 giao dịch.
- Hạ tầng: có Docker Compose (Postgres và mock API), có CI chạy test, lint OpenAPI và quét bí mật rò rỉ (đã nằm trên main).
- Bảo mật: có threat model v0.1 (14 mối đe dọa) và công cụ quét bí mật, kết quả trên main là 0 cảnh báo.
- **Tất cả PR của phần QA/DevOps (#13 đến #38) đã được merge vào main ngày 05/12.** Sau khi merge phát hiện test nghiệm thu làm CI đỏ (pytest tính lỗi thiếu token là FAIL, không phải SKIP); bản sửa đã được merge ngày 06/12 (PR #41).

## 2. Kết quả chạy
| Nhóm test | Mã TC | Số test | Kết quả | Chạy trên | Lệnh chạy lại |
|---|---|---|---|---|---|
| Số thuế | TC-TAX-001..006 | 6 | Đạt 6/6 | hàm tính độc lập | python tests/tax/test_tax_vectors.py |
| Bảng đối chiếu CSV của BA | TC-TAX-010 | 6 dòng | Đạt 6/6 dòng | hàm tính độc lập | python tests/tax/test_bang_csv.py |
| Đồng bộ offline | TC-SYNC-001..006 | 6 | Đạt 6/6 | máy chủ giả | python tests/sync/test_dong_bo.py |
| Đồng bộ (backend thật) | TC-SYNC-007..012 | 6 | Chưa chạy (tự bỏ qua) | backend thật, cần BACKEND_TOKEN | python tests/sync/test_dong_bo_http.py |
| Nghiệm thu Ledger/Tax (backend thật) | TC-ACC-001..008 | 8 | Đạt 8/8 (05/12, chạy cục bộ) | backend Ledger/Tax + Postgres cục bộ | python tests/acceptance/test_nghiem_thu_ledger.py (cần BACKEND_TOKEN, BACKEND_TOKEN_B) |
| Hợp đồng API | TC-API-002..004 | 3 | Đạt 3/3 | mock Prism cổng 4010 | python tests/contract/test_hop_dong_mock.py |
| Tải | TC-LOAD-001 | 1 | Đạt | máy chủ giả | python tests/load/test_tai_100_don.py |
| Bảo mật | TC-SEC-002 | 1 | Đạt (0 cảnh báo) | các file Git theo dõi | python tests/security/quet_bi_mat.py |

Kịch bản chính của đề (quán cơm mất mạng, bán 80 đơn): **TC-SYNC-002 đạt**. Đủ 80 đơn, số hóa đơn liên tục HD0000001 đến HD0000080, đúng thứ tự local_seq, gửi lại lô thì không trùng. Mã đơn client_op_id đã đổi sang UUID để khớp backend.

**Lưu ý về test tải:** 100 đơn đồng bộ mất khoảng 0,0001 giây, nhưng đó là máy chủ giả trong bộ nhớ. Kết quả này **chưa chứng minh được tốc độ của backend thật**. Cần đo lại qua BASE_URL khi backend sẵn sàng.

## 3. Dữ liệu giả lập
| Hạng mục | Số lượng |
|---|---|
| Hộ kinh doanh | 50 |
| Giao dịch | 20.000 |
| Dòng sao kê ngân hàng giả (có khoảng 5% dòng nhiễu) | 8.314 |
| Đơn kịch bản mất mạng | 80 |

Sinh bằng tools/seed/sinh_du_lieu.py, SEED=2026 (cố định). Không dùng dữ liệu hộ thật.

## 4. Vấn đề phát hiện (không phải lỗi của test)
| # | Vấn đề | Tác động | Cần ai xử lý |
|---|---|---|---|
| 1 | Họp 06/12 đã chốt 5 nhóm ngành và bỏ OTHER, nhưng config/tax/tax-params.v0.json trên main vẫn còn OTHER và chỉ có tỷ lệ cho 3 nhóm. Tỷ lệ RENTAL_AGENT và DIGITAL_CONTENT nằm trong tax-params.v1-draft.json, chưa vào config/tax | Hàm tính thuế báo lỗi nếu gặp 2 nhóm này; dữ liệu giả đang dùng cả 5 nhóm | Hoài Bảo (hạn 09/12) |
| 2 | tax-rules.md ghi ánh xạ ngành cho 3 hộ khảo sát là "phỏng đoán, cần xác nhận". Họp 06/12: "Ăn uống" tạm là PRODUCTION_TRANSPORT | Nhóm ngành của sửa xe chưa xác nhận hẳn | Thái |
| 3 | Quy tắc làm tròn đã chốt (ADR-017): cắt phần lẻ xuống đồng, một lần cho mỗi sắc thuế, nhóm ngành và kỳ; không làm tròn từng dòng | Hàm đối chiếu đã khớp quy tắc; test làm tròn đã viết (đã merge), chạy trên API thật khi có calculate | Đã chốt |
| 4 | Mốc biên đã chốt (ADR-018): cận trên thuộc khung dưới (≤ 1 tỷ miễn; > 1–3 tỷ; > 3–50 tỷ; > 50 tỷ) | Test biên 1/3/50 tỷ đã viết (đã merge); chạy trên API thật khi có calculate | Đã chốt |
| 5 | Tham số thuế đang DRAFT_UNVERIFIED | Chưa dùng làm bảng đối chiếu chính thức | Thái |
| 6 | File tax-test-vectors.csv không phải UTF-8 (chữ có dấu bị lỗi) | Test đã đọc dự phòng bằng cp1252, chỉ đọc các cột số | Thái |
| 7 | POST /sync/sales đã vào main (PR #27) nhưng chỉ chạy trên database tên taxbook_sales_test ở máy local, cần thêm bảng Sales và bảng cấu hình ngành theo từng hộ (sales_accounting_config); backend kiểm tra client_op_id phải là UUID | Test đồng bộ và test tải trên backend thật cần dựng database này trước | Tài (đang dựng) |
| 8 | Docker Compose ban đầu mở cổng 5432 và 4010 ra cả mạng LAN | Đã sửa, cổng chỉ mở cho 127.0.0.1 (PR #35) | Đã xong |
| 9 | Có 7 file .pyc (do Python tự sinh) đã bị commit vào thư mục ai/ | Làm repo bẩn, dễ gây xung đột khi merge | Thành (hạn 07/12) |

## 5. Rủi ro và việc chưa làm
- Test đồng bộ (TC-SYNC-007..012) và test tải 100 đơn **chưa chạy trên backend thật**, nên chưa có số giây đo được. POST /sync/sales đã có trên main nhưng cần database sandbox taxbook_sales_test. Phần Ledger/Tax đã chạy thật.
- Test biên 1/3/50 tỷ và làm tròn đã viết nhưng mới chạy trên hàm đối chiếu độc lập; chưa chạy trên API thật vì POST /tax/periods/{id}/calculate chưa có.
- Main chưa bật bảo vệ nhánh (cần quyền chủ repo).
- Chưa chạy npm audit cho mobile, và chưa chạy pip-audit cho ai/.
- Phân quyền giữa các hộ đã được test trên Ledger (hộ B không thấy và không xác nhận được dữ liệu hộ A). Chưa test cho các API khác khi có.
- Chưa test khóa kỳ thuế (cần dữ liệu kỳ đã khóa trong DB).
- Chưa làm: bảng đối chiếu của giảng viên (test đã sẵn sàng, chỉ cần file CSV), test tờ khai, đối soát sao kê (TC-LED-004), test E2E với app.

## 6. Kế hoạch tuần tới
1. Chạy TC-SYNC-007..012 và TC-LOAD-001 trên backend thật, ghi số giây đo được (hạn 07/12).
2. Chạy npm audit cho mobile và pip-audit cho ai/.
3. Viết test khóa kỳ thuế (UAT-12) khi có dữ liệu kỳ đã khóa.
4. Thêm test cho nhóm RENTAL_AGENT và DIGITAL_CONTENT khi tax-params.v1-draft.json vào config/tax.
5. Chạy bảng đối chiếu của giảng viên khi có file.
6. Chạy test biên và làm tròn trên API thật khi POST /tax/periods/{id}/calculate có (hạn 10/12). Hiện main mới có hàm lõi tính thuế, chưa có đường API.
7. Kịch bản demo Gate 2: đã soạn (tests/demo/DEMO_GATE2.md, chờ merge); phần bán trên app thật cần nhánh integration/mobile của Gia Bảo; số hóa đơn chính thức liên tục chưa kiểm tra được vì backend chưa trả invoice_no.

## 7. Trạng thái PR
| PR | Nội dung | Trạng thái |
|---|---|---|
| #13 | Kế hoạch kiểm thử | Đã merge 05/12 |
| #16 | .env.example | Đã merge 05/12 |
| #17 | Test thuế (6 vector và đọc CSV) | Đã merge 05/12 |
| #20 | Bộ sinh dữ liệu giả | Đã merge 05/12 |
| #28 | CI (GitHub Actions, có quét bí mật) | Đã merge 05/12 |
| #29 | Test đồng bộ offline (UUID) | Đã merge 05/12 |
| #31 | BASE_URL và test hợp đồng API | Đã merge 05/12 |
| #32 | Báo cáo kiểm thử | Đã merge 05/12 |
| #35 | Docker Compose và hướng dẫn chạy | Đã merge 05/12 |
| #36 | Threat model và công cụ quét bí mật | Đã merge 05/12 |
| #37 | Khung test tải 100 đơn | Đã merge 05/12 |
| #38 | 8 test nghiệm thu Ledger/Tax trên backend thật | Đã merge 05/12 (có lỗi SKIP/FAIL trên CI, xem bản sửa) |
| #41 | Sửa test nghiệm thu để pytest tính SKIP khi thiếu token | Đã merge 06/12 |
| #42 | Test biên 1/3/50 tỷ, làm tròn; cập nhật báo cáo | Chờ duyệt |
| tan-tai/demo-gate2 | Test tải 100 đơn trên backend thật, script và kịch bản demo 80 đơn | Chờ tạo PR |

## Kết quả chạy trên backend thật (11/12/2026)

- TC-SYNC-007..012 (tests/sync/test_dong_bo_http.py): 6/6 đạt (sau khi sửa kỳ vọng 400 thành 422 theo openapi, PR #44).
- TC-LOAD-002 (100 đơn, 1 lô): 13 đến 16 giây (đo 13,228 và 16,408 giây), giới hạn 30 giây, đạt.
- Kịch bản demo Gate 2 (tests/demo/demo_80_don.py): 80 đơn, tổng 6.374.000 đồng, sổ cái khớp, gửi lại không trùng.
- Chưa kiểm tra được: số hóa đơn chính thức liên tục, vì backend chưa trả invoice_no và hóa đơn mock là mã băm.

### Phát hiện cho nhóm

- Ngày sổ cái (entry_date) lấy theo ngày server nhận, không theo ngày bán; đơn offline qua nửa đêm bị ghi sang ngày sau. Cần Dũng và Thái chốt cách xử lý.
- 7 file .pyc đang nằm trong ai/ (issue #9, người xử lý: Thành).
- Test biên 1/3/50 tỷ chưa chạy được trên API thật vì chưa có POST /tax/periods/{id}/calculate trên main (đang có nhánh feat/tax-remote-calculate).
- Nhóm AI áp ngưỡng miễn thuế 200 triệu (PR #51), trong khi quyết định nhóm là miễn thuế khi doanh thu không quá 1 tỷ; cần chốt.

## Cập nhật ngày 20/12/2026

Kiểm tra lại trên `main` (99a8692, sau PR #66 merge `integration/mobile`).

- Quét bí mật: 629 file, 0 cảnh báo. `tests/security/quet_bi_mat.py` đã được Gia Bảo sửa (fe9a5e3, 13/12): thêm giá trị `fake-` và bỏ qua tham số Dart có tên. Hạn chế đã biết: danh sách cho phép áp theo cả dòng, nên dòng có `fake-`, `test`, `demo` bị bỏ qua hoàn toàn.
- Test thuế biên (1 tỷ, 3 tỷ, 50 tỷ) và làm tròn: 9/9 OK ở mức hàm đối chiếu. Đã thêm TC-TAX-011 đến TC-TAX-019 vào file Excel.
- Chưa chạy test thuế qua API thật: `POST /tax/periods/{id}/calculate` chưa đăng ký có chủ đích và trả 404 (khẳng định trong `backend/src/modules/ledger/ledger.test.ts`, ghi trong `backend/docs/handoff/REQUIREMENTS_STATUS.md` và `backend/INTEGRATION_STATUS.md`). Lý do: cấu hình thuế còn `DRAFT_UNVERIFIED`, chờ BA duyệt tham số và chính sách API. `openapi.yaml` có định nghĩa endpoint này nên đây là chênh lệch đã được backend ghi nhận.
- Số hóa đơn liên tục vẫn chưa kiểm tra được: backend chưa trả `invoice_no`. Nhánh `feature/QDung-backend-sales-invoice` hiện chỉ có phần đăng nhập và đăng ký, chưa thấy ai làm số hóa đơn. Cần nhóm quyết định người phụ trách.
- Ngưỡng miễn thuế: mobile dùng 1.000.000.000; kho luật bên AI không còn chứa số ngưỡng, nên hết mâu thuẫn với con số 200 triệu (số này chỉ còn là dữ liệu mẫu trong `backend/src/modules/tax/tax.test.ts`).
- File `.pyc` trong `ai/`: còn 5 file đang được git theo dõi (trước đó 7).
- Excel: 46 test case, 26 Đạt, 5 Chờ backend, 15 Chưa chạy, 0 Không đạt.

## Đối chiếu hằng số thuế giữa hàm đối chiếu, mobile và backend (20/12/2026)

Test mới `tests/tax/test_doi_chieu_hang_so.py` đọc trực tiếp mã nguồn của ba nơi (không cần backend, không cần Flutter): hàm đối chiếu `tests/tax/tinh_thue.py`, mobile (`tax_params.dart`, `tax_engine.dart`) và backend (`config/tax/*.json`, `tax-params.ts`).

Khớp nhau:
- Ngưỡng 1 tỷ, 3 tỷ, 50 tỷ và mức thuế lợi nhuận 15%, 17%, 20% giữa hàm đối chiếu và mobile.
- Ngưỡng miễn thuế 1 tỷ trong config backend.
- Tỷ lệ GTGT và TNCN của 3 ngành chung (GOODS_DISTRIBUTION, SERVICE, PRODUCTION_TRANSPORT) giữa cả ba nơi.

Lệch (đã ghi nhận bằng một test `expectedFailure`, CI vẫn xanh):
- Bộ ngành không giống nhau. Mobile có 5 ngành (thêm RENTAL_AGENT, DIGITAL_CONTENT). Hàm đối chiếu có 3 ngành. Config backend và hằng `sectors` trong `backend/src/modules/tax/tax-params.ts` có 4 ngành, gồm OTHER (nhóm đã quyết bỏ) và thiếu 2 ngành mới.
- `validateParams` của backend bắt buộc có tỷ lệ cho OTHER, nên khi bỏ OTHER khỏi config, backend sẽ báo "Invalid rates for OTHER"; còn hộ thuộc RENTAL_AGENT hoặc DIGITAL_CONTENT sẽ bị báo "Unknown sector".
- Tỷ lệ của RENTAL_AGENT (GTGT 5%, TNCN 5%) và DIGITAL_CONTENT (GTGT 5%, TNCN 2%) hiện chỉ có trong mobile, chưa có trong config backend; cần nguồn xác nhận.

Ghi chú thêm:
- `calculateTax` của backend chỉ có cách tính theo doanh thu, không có mốc 1/3/50 tỷ và không có phương pháp theo lợi nhuận; các mốc nằm ở mobile. Vì vậy test biên qua API chỉ áp dụng được nếu backend bổ sung mốc.
- Test thuế của mobile có các ca 1 tỷ + 1 đồng, 3 tỷ, 50 tỷ, 50 tỷ + 1 đồng, nhưng khi tìm theo số không thấy ca 3 tỷ + 1 đồng (mốc chuyển từ 15% sang 17%).
- Câu hỏi mở trong config: GTGT tính trên toàn bộ doanh thu hay chỉ phần vượt ngưỡng. Mobile và hàm đối chiếu đang tính trên toàn bộ doanh thu.
- Mobile đọc tỷ lệ từ JSON theo quy ước "nhỏ hơn 1 là phân số, từ 1 trở lên là phần trăm": giá trị 0.5 ghi theo phần trăm sẽ bị hiểu thành 50%. Mức độ thấp vì config hiện dùng phân số.

## Kết quả test nghiệm thu sổ cái trên backend thật (20/12/2026)

Chạy `python tests/acceptance/test_nghiem_thu_ledger.py` trên backend thật (Postgres `taxbook_sales_test`, hai hộ ho-a và ho-b): **8 OK, 0 SKIP, 0 FAIL**.

- Chi phí gửi lại cùng `Idempotency-Key` không trùng, cùng key khác nội dung bị từ chối (UAT-07).
- Thiếu `Idempotency-Key` và số tiền không phải số nguyên đều trả 422; không có token trả 401.
- Hộ khác không xem được sổ cái và không xác nhận được khoản của hộ A (UAT-15).
- Tham số thuế chưa duyệt trả 404 hoặc bảng thuế.

Đã ghi vào Excel: TC-SEC-001 chuyển sang Đạt; thêm TC-LED-005, TC-LED-006, TC-API-002, TC-API-003, TC-SEC-002, TC-TAX-020. Tổng: 52 test case, 33 Đạt, 5 Chờ backend, 14 Chưa chạy, 0 Không đạt.

Vẫn chưa có bằng chứng cho: hủy đơn và cân bằng sổ cái (TC-LED-001), ngày ghi sổ khi đồng bộ trễ (TC-LED-002, đã biết ngày ghi sổ đang theo ngày server nhận), lãi đổi đúng sau khi nhập chi phí (TC-LED-003), đối soát sao kê (TC-LED-004), kỳ thuế bị khóa (TC-TAX-008).

## Kiểm tra khuôn lỗi ErrorEnvelope trên backend thật (20/12/2026)

Test mới `tests/contract/test_error_envelope.py` (TC-API-001) gửi các yêu cầu lỗi lên backend thật và kiểm tra phản hồi theo `ErrorEnvelope` trong `api/openapi.yaml` (có `error.code` thuộc 7 mã của hợp đồng, `message` và `trace_id`): **8 OK, 0 SKIP, 0 FAIL**.

- 401 khi không có token và khi token sai.
- 422 khi thiếu `Idempotency-Key`, khi ngày sai định dạng ở `/ledger`, khi đồng bộ với body rỗng.
- 404 khi đơn không tồn tại và khi đường dẫn không tồn tại.
- JSON hỏng bị từ chối đúng khuôn (400 hoặc 422, mã VALIDATION_FAILED).
- Test tự bỏ qua khi không có backend nên CI không bị ảnh hưởng.

Chưa kiểm: 403, 409, PERIOD_LOCKED, PROVIDER_UNAVAILABLE, vì cần API hoặc dữ liệu chưa có.

Điều chỉnh: TC-TAX-020 (tham số thuế chưa duyệt trả 404 hoặc bảng thuế) chuyển từ Đạt sang Chờ backend. Backend chưa có controller cho `/tax/params`, nên 404 có thể đến từ việc đường dẫn chưa tồn tại; test chấp nhận cả hai kết quả nên bằng chứng yếu.

Tổng Excel sau cập nhật: 52 test case, 33 Đạt, 6 Chờ backend, 13 Chưa chạy, 0 Không đạt.

---

## Cap nhat QA NFR-04 - 31/12/2026

Nguoi kiem thu: Phan Tan Tai.
Checkpoint: main 1e149e1.
Moi truong: PostgreSQL 16 sandbox, du lieu gia lap.

| Bo kiem thu | PASS | FAIL | SKIP |
|---|---:|---:|---:|
| Auth HTTP | 14 | 0 | 0 |
| Auth Unit | 125 | 0 | 0 |
| Sales/Catalog/Sync/Households | 275 | 0 | 0 |
| Ledger Integration | 57 | 0 | 0 |
| Tax Demo Integration | 8 | 0 | 0 |
| Reports PostgreSQL | 3 | 0 | 0 |
| Tong | 482 | 0 | 0 |

Migration runner: 29/29 steps applied.
TC-SEC-002: 995 file Git, 0 canh bao.
PIN hashing: 12/12, da nam trong Auth Unit.

### Bang chung TC-SEC-001

- Ledger va Tax Period: household isolation.
- Tax Snapshot: tu choi truy cap khac household.
- Sales: ho so huu doc duoc don; ho khac nhan null.
- Catalog/Inventory: tu choi truy cap va thay doi
  du lieu cua household khac.
- Reports: household isolation tren PostgreSQL that.
- JWT: tu choi token sai, het han va role khong hop le.
- Auth: OTP replay protection, refresh rotation, logout.
- Database error: khong lo SQL noi bo.

### File bang chung QA luu cuc bo

- ket_qua_nfr04_auth_http.txt
- ket_qua_nfr04_auth_unit.txt
- ket_qua_nfr04_sales.txt
- ket_qua_nfr04_ledger.txt
- ket_qua_nfr04_tax.txt
- ket_qua_nfr04_reports.txt
- ket_qua_nfr04_security.txt

### Ket luan

- Backend regression: 482/482 PASS.
- TC-SEC-001: PASS trong pham vi Backend da kiem chung.
- TC-SEC-002: PASS theo pham vi scanner.
- NFR-04 / UAT-15: PARTIAL.
- Cho Quang Dung cung cap bang chung Firebase Auth that,
  membership va HTTPS/TLS.
- PR #110 merged at 4c26ca9; BA confirmed no repeat of the 482-test run is required.

482 la tong test qua cac bo kiem thu, khong phai
482 test bao mat rieng biet.
Ket qua nay khong thay the thong ke test case trong Excel.
Thue sandbox van la DRAFT_UNVERIFIED, official=false.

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
