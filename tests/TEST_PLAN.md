# Kế hoạch kiểm thử DT13 "Bán là có sổ"

Chủ: Tấn Tài (QA/DevOps) · Phiên bản v0.3 · Theo SRS v1.0 (dự thảo)

## 1. Phạm vi
- Hợp đồng API (api/openapi.yaml), đồng bộ offline, số thuế, E2E, tải, bảo mật, khả dụng.
- Không thử với dữ liệu hộ thật. Mọi dữ liệu do tools/seed sinh ra, seed cố định.

## 2. Thư mục test (khớp cột "Nơi chạy" của UAT)
| Thư mục | Nội dung |
|---|---|
| tests/e2e | UAT-01, 03 (app + backend + hóa đơn) |
| tests/acceptance | UAT-02, 05, 06, 07, 09, 11, 12, 13, 15 |
| tests/tax | UAT-10, đọc tax-test-vectors.csv và bảng giảng viên |
| tests/load | UAT-16 (NFR-02) |
| tests/contract | NFR-05, kiểm tra api/openapi.yaml |
| tests/sync | UAT-01, 02 và kịch bản mất mạng 80 đơn, chạy trên máy chủ giả (chưa cần backend) |
| tests/cau_hinh.py | BASE_URL và TOKEN dùng chung, đổi môi trường bằng biến, không sửa test |
| tools/mock-invoice-provider | UAT-04 |
| ai/tests | UAT-08, 14 (Văn Thành chủ) |

## 3. Môi trường
| Môi trường | Dùng để | Cách chạy |
|---|---|---|
| Mock | Test hợp đồng | Prism, cổng 4010, Authorization: Bearer test |
| Máy chủ giả | Test đồng bộ khi chưa có backend | tests/sync/may_chu_gia.py, chạy trong Python |
| Local | Backend + PostgreSQL thật | docker compose (bổ sung tuần 3) |
| Demo | Diễn tập nghiệm thu | (bổ sung tuần 4) |

Đổi máy chủ cần test bằng biến BASE_URL (mặc định http://localhost:4010).

## 4. Tiêu chí nghiệm thu (theo đề)
- 50 hộ, 5 nhóm ngành, 20.000 giao dịch.
- 100% hóa đơn đồng bộ đúng sau kịch bản mất mạng (80 đơn, đúng thứ tự, không trùng số).
- Số thuế khớp bảng giảng viên cho mọi nhóm ngành, sai lệch 0 đồng.
- 5 chủ hộ thật hoàn thành đơn đầu dưới 3 phút, không cần hướng dẫn.

## 5. Ma trận truy vết
| UAT | Tình huống | Yêu cầu | Test case | Nơi chạy |
|---|---|---|---|---|
| 01 | Bán offline 20 đơn rồi đồng bộ | FR-04, 05 | TC-E2E-001 | tests/e2e |
| 02 | Gửi lại gói đồng bộ, không trùng | FR-05, NFR-03 | TC-SYNC-001 | tests/sync, tests/acceptance |
| 03 | Đơn offline nhận số hóa đơn chính thức | FR-06, 07 | TC-E2E-002 | tests/e2e |
| 04 | Nhà cung cấp hóa đơn lỗi, outbox thử lại | FR-07 | TC-INV-001 | tools/mock-invoice-provider |
| 05 | Hủy đơn, sổ cái cân bằng | FR-08, BR-02 | TC-LED-001 | tests/acceptance |
| 06 | Ngày ghi sổ đúng khi đồng bộ trễ | FR-09 | TC-LED-002 | tests/acceptance |
| 07 | Nhập chi phí tay, lãi đổi đúng | FR-10 | TC-LED-003, TC-API-005 | tests/acceptance |
| 08 | OCR chi phí, người dùng xác nhận | FR-10 | TC-AI-001 | ai/tests |
| 09 | Đối soát sao kê >= 80% | FR-11 | TC-LED-004 | tests/acceptance |
| 10 | Tờ khai nháp khớp bảng giảng viên | FR-12, 13 | TC-TAX-001..006 | tests/tax |
| 11 | Đổi tham số thuế, kỳ cũ không đổi | FR-17, BR-04 | TC-TAX-007 | tests/acceptance |
| 12 | Chốt kỳ rồi sửa, PERIOD_LOCKED | FR-13, BR-03 | TC-TAX-008 | tests/acceptance |
| 13 | Cảnh báo ngưỡng 80% | FR-14 | TC-TAX-009 | tests/acceptance |
| 14 | Hỏi AI "hôm nay lãi bao nhiêu" | FR-16 | TC-AI-002 | ai/tests |
| 15 | Hộ A không thấy dữ liệu hộ B | NFR-04 | TC-SEC-001, TC-SEC-003, TC-SEC-004 | tests/acceptance; môi trường nghiệm thu |
| 16 | Tải: 100 đơn đồng bộ dưới 30 giây | NFR-02 | TC-LOAD-002 | tests/load |
| – | ErrorEnvelope thống nhất, khớp hợp đồng | NFR-05 | TC-API-001 | tests/contract |
| – | Lưu đơn offline dưới 1 giây | NFR-01 | TC-PERF-001 | Android thực tế |
| – | Force-stop và mở lại app | NFR-01 | TC-E2E-003 | Android thực tế |

## 6. Test thuế
- Nguồn kỳ vọng: tax-test-vectors.csv (TV-01..06) rồi bảng của giảng viên.
- Tiền là số nguyên VND, so sánh bằng, không dung sai.
- Tính độc lập: tests/tax có hàm tính riêng đọc config/tax/ để đối chiếu với backend.
- Biên bắt buộc: doanh thu đúng 1 tỷ (TV-04) và 1 tỷ + 1 đồng (TV-05).

## 7. Điều kiện hợp nhất PR
- CI xanh và ít nhất 1 review.

## 8. Việc chờ chốt
- Quy tắc làm tròn tiền thuế (BR mới).
- 5 nhóm ngành: theo trao đổi Thái đã chốt bỏ OTHER (còn GOODS_DISTRIBUTION, SERVICE, PRODUCTION_TRANSPORT, RENTAL_AGENT, DIGITAL_CONTENT). Chờ Thái cập nhật tax-params và tax-rules trong repo.
- Nhóm ngành của quán cơm, sửa xe.
- Mốc biên: "từ 1 tỷ trở xuống" hay "trên 1 tỷ".
- Bảng đối chiếu của giảng viên.
- Tham số thuế đang DRAFT_UNVERIFIED.

## 9. Test case bổ sung (tuần 2 đến tuần 4)
| Test case | Nội dung | Nơi chạy |
|---|---|---|
| TC-SYNC-001 | Gửi lại lô, không tạo thêm đơn, số hóa đơn giữ nguyên (UAT-02) | tests/sync |
| TC-SYNC-002 | Quán cơm mất mạng 80 đơn, đủ đơn, đúng thứ tự, không trùng số | tests/sync |
| TC-SYNC-003 | Bán offline 20 đơn, mỗi đơn một số hóa đơn riêng | tests/sync |
| TC-SYNC-004 | Gửi lộn xộn thứ tự, số hóa đơn vẫn theo local_seq | tests/sync |
| TC-SYNC-005 | Hai thiết bị cùng đồng bộ, không trùng số hóa đơn | tests/sync |
| TC-SYNC-006 | Sai token trả 401, không lưu đơn | tests/sync |
| TC-SYNC-007..012 | Gọi thẳng backend thật POST /api/v1/sync/sales: thiếu token, sai token, client_op_id không phải UUID, gửi lại không trùng, gửi lộn xộn, quá 200 đơn | tests/sync/test_dong_bo_http.py (chờ backend) |
| TC-API-002 | Không token bị từ chối 401 | tests/contract |
| TC-API-003 | Có token trả 200 và JSON hợp lệ | tests/contract |
| TC-API-004 | Kỳ thuế có đủ trường id, label, revenue_vnd, vat_vnd, pit_vnd, status | tests/contract |
| TC-TAX-010 | Đọc bảng đối chiếu CSV của BA, so với hàm tính thuế | tests/tax/test_bang_csv.py |
| TC-SEC-002 | Quét bí mật rò rỉ trong các file Git theo dõi | tests/security/quet_bi_mat.py |
| TC-LOAD-001 | 100 đơn đồng bộ dưới 30 giây | tests/load/test_tai_100_don.py |
| TC-LOAD-002 | 100 đơn đồng bộ dưới 30 giây (backend thật) | tests/load/test_tai_100_don_http.py |
| TC-API-005 | POST /expenses thiếu Idempotency-Key trả 422 (UAT-07) | tests/acceptance/test_nghiem_thu_ledger.py |
| TC-API-006 | Khoản chi có số tiền không phải số nguyên trả 422 | tests/acceptance/test_nghiem_thu_ledger.py |
| TC-SEC-003 | API sổ cái không token trả 401 (NFR-04) | tests/acceptance/test_nghiem_thu_ledger.py |
| TC-SEC-004 | Kiểm tra quyền theo vai trò (NFR-04); đối chiếu ma trận quyền | Backend và môi trường nghiệm thu |
| TC-PERF-001 | Lưu đơn offline: cả 30/30 đơn dưới 1 giây (NFR-01) | Android thực tế; Gia Bảo đo |
| TC-E2E-003 | Force-stop và mở lại app: đơn offline đã lưu vẫn còn, không mất hoặc trùng khi đồng bộ | Android thực tế |

## 10. Kết quả chạy (cập nhật 04/12/2026)
| Nhóm | Số test | Kết quả | Chạy trên | Lệnh |
|---|---|---|---|---|
| TC-TAX-001..006 | 6 | Đạt 6/6 | hàm tính độc lập | python tests/tax/test_tax_vectors.py |
| TC-TAX-010 | 6 dòng | Đạt 6/6 dòng | hàm tính độc lập | python tests/tax/test_bang_csv.py |
| TC-SYNC-001..006 | 6 | Đạt 6/6 | máy chủ giả | python tests/sync/test_dong_bo.py |
| TC-SYNC-007..012 | 6 | Chưa chạy (tự bỏ qua) | cần backend thật và BACKEND_TOKEN | python tests/sync/test_dong_bo_http.py |
| TC-API-002..004 | 3 | Đạt 3/3 | mock Prism cổng 4010 | python tests/contract/test_hop_dong_mock.py |
| TC-LOAD-001 | 1 | Đạt (chỉ trên máy chủ giả) | máy chủ giả | python tests/load/test_tai_100_don.py |
| TC-SEC-002 | 1 | Đạt, 0 cảnh báo | các file Git theo dõi | python tests/security/quet_bi_mat.py |
| Còn lại | | Chưa chạy | cần backend thật hoặc phần của nhóm khác | |

Tổng cộng 18 test case đạt trong bảng Test_case_DT13_QA.xlsx. Dữ liệu giả lập: 50 hộ, 20.000 giao dịch, 8.314 dòng sao kê, 80 đơn kịch bản mất mạng (tools/seed, SEED=2026).

Lưu ý: backend thật trả `sale_id`, `status`, `duplicate` cho mỗi đơn và chưa trả số hóa đơn ngay khi đồng bộ. Các kiểm tra số hóa đơn (TC-SYNC-001..005) hiện chỉ đúng trên máy chủ giả, cần chốt với Dũng cách kiểm tra trên backend thật.

## 11. Tiêu chí TC-PERF-001 (BA xác nhận 31/12/2026)
- Đo bằng bản release hoặc profile; không dùng bản debug.
- Đo 30 đơn offline trên Android thực tế, dùng dữ liệu QA; ghi thiết bị, phiên bản app và điều kiện đo.
- Bắt đầu khi bấm xác nhận; kết thúc khi giao diện hiện "Đã lưu đơn".
- PASS chỉ khi cả 30/30 đơn lưu thành công và mỗi đơn dưới 1 giây (nghiêm ngặt dưới 1000 ms). Một đơn từ 1000 ms trở lên hoặc không lưu thành công là FAIL; thiếu số đo thì chưa đủ bằng chứng nghiệm thu.
- Lưu đủ 30 số đo riêng lẻ; không dùng trung bình thay cho tiêu chí từng đơn.
- NFR-01: PARTIAL, chờ số đo của Gia Bảo và bằng chứng E2E trên thiết bị.
- NFR-04: PARTIAL, chờ bằng chứng Firebase, phân tách hộ thực tế và HTTPS của Dũng.
- Mục 10 là kết quả lịch sử; không thay đổi kết quả hoặc chạy lại 482 test.
