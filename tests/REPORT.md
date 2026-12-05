# Báo cáo kiểm thử DT13 "Bán là có sổ"

Người lập: Tấn Tài (QA/DevOps) · Cập nhật: 05/12/2026 · Theo TEST_PLAN v0.1 · Bảng test case chi tiết: Test_case_DT13_QA.xlsx

## 1. Tóm tắt
- Có **46 test case**, đã chạy và **đạt 26**, **6 chờ backend** (test đồng bộ POST /sync/sales, tự bỏ qua khi chưa có backend), **14 chưa chạy** (cần phần của nhóm khác). Chưa có test nào thất bại.
- Đã chạy **8 test nghiệm thu trên backend Ledger/Tax thật** (chạy cục bộ với Postgres, cả 8 đạt). Các test còn lại chạy trên hàm tính độc lập, máy chủ giả và mock.
- Test của backend (do nhóm viết): 40 test, 39 đạt, 1 bỏ qua vì cần Postgres. npm audit: 26 lỗ hổng, **tất cả nằm ở gói dev**, phần chạy thật (runtime) là 0.
- Dữ liệu giả lập đạt yêu cầu đề: 50 hộ, 5 nhóm ngành, 20.000 giao dịch.
- Hạ tầng: có Docker Compose (Postgres và mock API), có CI chạy test, lint OpenAPI và quét bí mật rò rỉ.
- Bảo mật: có threat model v0.1 (14 mối đe dọa) và công cụ quét bí mật, kết quả trên main là 0 cảnh báo.
- **Chưa merge được PR nào vào main.** Tất cả đang chờ duyệt, main vẫn là bản ngày 07/11/2026.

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
| 1 | config/tax/tax-params.v0.json trên main vẫn còn nhóm OTHER và chỉ có 3 nhóm ngành (hàng hóa, dịch vụ, sản xuất/vận tải). Chưa có tỷ lệ cho RENTAL_AGENT và DIGITAL_CONTENT | Hàm tính thuế báo lỗi nếu gặp 2 nhóm này; dữ liệu giả đang dùng cả 5 nhóm | Thái |
| 2 | tax-rules.md ghi ánh xạ ngành cho 3 hộ khảo sát là "phỏng đoán, cần xác nhận" | Nhóm ngành của quán cơm và sửa xe chưa chắc | Thái |
| 3 | Chưa chốt quy tắc làm tròn tiền thuế | Test thuế đang dùng chia lấy phần nguyên, có thể lệch 1 đồng | Thái |
| 4 | Chưa chốt mốc biên đúng 1 tỷ và 3 tỷ | TC-TAX-004, 005 dựa theo bảng vector hiện có | Thái |
| 5 | Tham số thuế đang DRAFT_UNVERIFIED | Chưa dùng làm bảng đối chiếu chính thức | Thái |
| 6 | File tax-test-vectors.csv không phải UTF-8 (chữ có dấu bị lỗi) | Test đã đọc dự phòng bằng cp1252, chỉ đọc các cột số | Thái |
| 7 | POST /sync/sales đã viết trên nhánh feature/QDung-backend-sales-invoice nhưng **chưa merge vào main**; backend kiểm tra client_op_id phải là UUID | Chưa chạy được test đồng bộ và test tải trên backend thật | Dũng |
| 8 | Docker Compose ban đầu mở cổng 5432 và 4010 ra cả mạng LAN | Đã sửa, cổng chỉ mở cho 127.0.0.1 (PR #35) | Đã xong |
| 9 | Có 7 file .pyc (do Python tự sinh) đã bị commit vào thư mục ai/ | Làm repo bẩn, dễ gây xung đột khi merge | Người phụ trách ai/ (xóa và thêm .gitignore) |

## 5. Rủi ro và việc chưa làm
- Test đồng bộ và test tải vẫn chưa chạy trên backend thật (POST /sync/sales chưa có trên main). Phần Ledger/Tax đã chạy thật.
- Main chưa bật bảo vệ nhánh (cần quyền chủ repo).
- Chưa chạy npm audit cho mobile, và chưa chạy pip-audit cho ai/.
- Phân quyền giữa các hộ đã được test trên Ledger (hộ B không thấy và không xác nhận được dữ liệu hộ A). Chưa test cho các API khác khi có.
- Chưa test khóa kỳ thuế (cần dữ liệu kỳ đã khóa trong DB).
- Chưa làm: bảng đối chiếu của giảng viên (test đã sẵn sàng, chỉ cần file CSV), test tờ khai, đối soát sao kê (TC-LED-004), test E2E với app.

## 6. Kế hoạch tuần tới
1. Nhắn nhóm duyệt và merge các PR, bắt đầu từ #28 (CI) và #35 (Docker).
2. Khi nhánh sales-invoice được merge: chạy lại TC-SYNC và TC-LOAD-001 bằng BASE_URL trỏ vào backend thật.
3. Chạy npm audit cho mobile và pip-audit cho ai/.
4. Viết test khóa kỳ thuế (UAT-12) khi có dữ liệu kỳ đã khóa.
5. Thêm test cho nhóm RENTAL_AGENT và DIGITAL_CONTENT khi Thái có tỷ lệ.
6. Chạy bảng đối chiếu của giảng viên khi có file.

## 7. Trạng thái PR
| PR | Nội dung | Trạng thái |
|---|---|---|
| #13 | Kế hoạch kiểm thử | Chờ duyệt |
| #16 | .env.example | Chờ duyệt |
| #17 | Test thuế (6 vector và đọc CSV) | Chờ duyệt |
| #20 | Bộ sinh dữ liệu giả | Chờ duyệt |
| #28 | CI (GitHub Actions, có quét bí mật) | Chờ duyệt, CI xanh |
| #29 | Test đồng bộ offline (UUID) | Chờ duyệt |
| #31 | BASE_URL và test hợp đồng API | Chờ duyệt |
| #32 | Báo cáo kiểm thử | Chờ duyệt |
| #35 | Docker Compose và hướng dẫn chạy | Chờ duyệt |
| #36 | Threat model và công cụ quét bí mật | Chờ duyệt |
| tan-tai/load-test | Khung test tải 100 đơn | Chờ duyệt |
| tan-tai/acceptance-test | 8 test nghiệm thu Ledger/Tax trên backend thật | Chờ tạo/duyệt |
