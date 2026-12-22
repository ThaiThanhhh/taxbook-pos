# Checklist nghiệm thu kỹ thuật

| Hạng mục | Đã xác minh | Bằng chứng có thể chạy lại |
| --- | --- | --- |
| Sales fixture, duplicate, rollback | Sale đầu vào ghi sổ; retry trả duplicate; lỗi caller để lại 0 dòng Sales và Ledger. | Trang **Doanh thu bán hàng** và demo CLI. |
| Hủy giao dịch | Bút toán gốc +50.000 ₫ vẫn có trong sổ; bút toán -50.000 ₫ trỏ về dòng gốc. | Bấm **Hủy giao dịch**, xem bảng và HTTP response. |
| Hoàn tiền một phần split-payment (sandbox) | Hoàn 40.000 ₫ từ sale 100.000 ₫ (40.000 CASH + 60.000 QR); ghi ngành và CASH âm, giảm doanh thu ròng 40.000 ₫, giữ dòng bán gốc. | Kiểm tra #12 tại **Bảo mật và kiểm thử**, `acceptance.cjs`, [ảnh hoàn tiền](../screenshots/09-refund.png). Ledger adapter fixture; chưa phải API refund Sales/Payment. |
| Chi phí tay và xác nhận OCR | Tay 20.000 ₫; tạo OCR 30.000 ₫ giữ nguyên tổng; confirm đưa tổng lên 50.000 ₫; confirm lại giữ nguyên. | Hai trang chi phí và OCR, `browser-check.js`. |
| Nhập CSV và đối soát | Nhập 1 dòng, nhập lại 0, gợi ý dẫn đến BANK posting, confirm → MATCHED. | [Ảnh đối soát](../screenshots/02-bank.png), thử fixture kỳ khóa trả `PERIOD_LOCKED`. |
| Tổng hợp ngày/tháng/khoảng | Ngày 30/10 và tháng 10/2026 cho 150.000 ₫ doanh thu, 50.000 ₫ chi phí, 5 dòng thu chi. CASH/BANK không tính thêm. | Trang tổng hợp, bộ lọc khoảng và [dashboard](../screenshots/01-dashboard.png). |
| Snapshot PostgreSQL | DRAFT, cùng ID khi retry, đọc sau khi đóng pool đọc cũ. CLI đóng cả app trước khi đọc lại. | Nút **Đọc lại bằng kết nối mới** đối chiếu trực tiếp cột PostgreSQL, [ảnh fresh](../screenshots/03-snapshot-fresh.png). |
| Snapshot stale | Thay note, tổng giữ nguyên, revision 8 → 9 và `LEDGER_REVISION_CHANGED`. | Nút thay đổi và kiểm tra, [ảnh stale](../screenshots/04-snapshot-stale.png). |
| JWT, household, đồng thời | 401 khi thiếu JWT; 403 STAFF; 200 OWNER; truy cập chéo 404; đúng một posting batch khi retry đồng thời. | Trang bảo mật, 40 bài Node trên PostgreSQL và demo CLI. |
| Migration rehearsal | 3 bài pass; fresh, replay, checksum, rollback, schema cũ và đồng thời. | Nút **Kiểm tra migration** hoặc `RUN-TESTS.ps1`. |
| Tờ khai nháp PDF/XLSX/CSV | Ba link gọi API backend sandbox và tải attachment đúng MIME/đuôi file; biểu mẫu ghi rõ draft. | Browser E2E và `tax-demo-return.test.ts`; không phải biểu mẫu pháp lý chính thức. |
| Khởi động và reset | Web bind loopback, reset rỗng và chạy lại toàn bộ thành công. | Script Windows và Chrome. |

## Nghiệm thu của nhóm

- [ ] Mentor Chung Zen xem demo và xác nhận phạm vi backend của Lê Hoài Bảo.
- [ ] Quang Dũng xác nhận contract Sales/payment, transaction hoặc outbox, Identity/Auth và household membership thật.
- [ ] Tấn Tài xác nhận kịch bản nhóm, bằng chứng CI và kế hoạch UAT.
- [ ] Dũng/DBA thống nhất numbering, rollback và rollout migration production.
- [ ] BA phê duyệt tham số và chính sách thuế, chốt kỳ, báo cáo trước khi nghiệm thu nghiệp vụ chính thức.
