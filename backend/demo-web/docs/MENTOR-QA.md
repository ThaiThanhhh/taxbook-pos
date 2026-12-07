# Câu hỏi mentor · Ledger & Tax

Phần trả lời dùng cho Lê Hoài Bảo (052205001004), thuyết trình với mentor Chung Zen.

| # | Mentor có thể hỏi | Trả lời gợi ý |
| --- | --- | --- |
| 1 | Phần em chịu trách nhiệm là gì? | Em tích hợp Ledger & Tax trên NestJS, hardening các giao dịch, tổng hợp theo kỳ, lưu Tax Draft Snapshot, migration rehearsal và demo. |
| 2 | Mối liên hệ giữa PR #6–#9? | #6 là PR tích hợp, #7 bổ sung hardening, #8 aggregation, #9 persistence/rehearsal/demo. Merge commit giữ lịch sử từng PR. |
| 3 | Fake Sales làm gì? | Nó lưu giao dịch fixture và gọi `LedgerService.recordSale` trong cùng transaction PostgreSQL. Adapter là caller minh họa để nghiệm thu contract, Sales HTTP sync trên main có adapter nối Ledger cùng transaction; Web Demo vẫn dùng fixture riêng để chạy lặp. |
| 4 | Tại sao phải dùng chung transaction? | Lỗi phát sinh sau khi Ledger nhận giao dịch sẽ rollback cả bản ghi caller và Ledger. Điều đó tránh một bên ghi thành công trong khi bên kia thất bại. |
| 5 | Hệ thống xử lý retry sale ra sao? | Định danh sale theo household, kết hợp ràng buộc/idempotency trong Ledger. Gửi lại cùng nội dung cho kết quả duplicate, chỉ có một lần ghi. |
| 6 | Tại sao hủy bằng reversal? | Bút toán ban đầu vẫn truy vết được. Bút toán đảo có giá trị triệt tiêu bút toán đó; gọi lại hủy được xử lý idempotent. |
| 7 | Hai người xác nhận OCR đồng thời thì sao? | Transaction và khóa của module bảo vệ lần chuyển trạng thái/giao dịch ghi sổ. Bộ test kiểm tra các yêu cầu lặp và đồng thời. |
| 8 | OCR đã đọc được ảnh thật chưa? | Demo dùng dữ liệu nháp làm đầu vào Backend. Phần đọc ảnh/OCR của nhóm AI được nghiệm thu riêng. |
| 9 | CSV nhập lặp dựa vào đâu để chống trùng? | Backend tạo định danh dòng ổn định theo dữ liệu nhập trong phạm vi hộ và bỏ qua dòng trùng; lần thứ hai fixture thêm 0. |
| 10 | CSV có tự đối soát toàn bộ không? | Luồng hiện tại gợi ý ứng viên rồi lưu liên kết khi có xác nhận. Chưa có bằng chứng đạt tỷ lệ tự khớp ≥80% như đề bài UAT dự thảo. |
| 11 | Kỳ khóa có ý nghĩa gì ở phần đối soát? | Guard bảo vệ ngày giao dịch trong kỳ CONFIRMED, kể cả bút toán đã được liên kết khi đổi hoặc bỏ match. Bộ test dựng kỳ CONFIRMED để kiểm tra. |
| 12 | Tại sao tổng đếm 5 bút toán? | Gồm sale 150.000, sale hủy 50.000, reversal cho sale hủy và hai chi phí 20.000 + 30.000. CASH/BANK là bút toán phương thức, nên chỉ cộng REVENUE/EXPENSE khi tính các tổng này. |
| 13 | Có thể gọi chênh lệch thu và chi là lợi nhuận không? | Chênh lệch này là phép trừ tổng Ledger của fixture. Báo cáo lợi nhuận còn cần định nghĩa, phân loại và chi phí theo nghiệp vụ đã chốt. |
| 14 | Snapshot được lưu ở đâu? | Dữ liệu nằm trong bảng `tax_draft_snapshot` của PostgreSQL. Đọc bằng pool mới sau khi lưu là bước chứng minh persistence. |
| 15 | Tạo snapshot hai lần có tạo hai bản không? | Cùng kỳ, input và source revision sẽ trả cùng ID. Snapshot của revision khác vẫn có thể truy vết về đầu vào tương ứng. |
| 16 | Tại sao thay note làm stale dù tiền không đổi? | Trigger tăng revision khi Ledger của kỳ thay đổi. Kiểm tra freshness so sánh revision gốc với hiện tại, thay đổi nội dung vẫn được phát hiện. |
| 17 | Vì sao revision demo là 8 rồi 9? | Các lần ghi thuộc kỳ trong fixture tạo revision 8 trước snapshot. Một lần cập nhật ghi chú cộng thêm một mức. Giá trị thực tế phụ thuộc lịch sử ghi của kỳ. |
| 18 | Snapshot có phải tờ khai thuế không? | Snapshot ghi lại tổng hợp và provenance ở DRAFT, với `official=false` và `tax_result=null`. Quy tắc nghiệp vụ và mẫu tờ khai còn chờ phê duyệt. |
| 19 | JWT ảnh hưởng gì đến household? | Guard xác minh claim token, sau đó đọc/ghi dữ liệu theo household của claim. Demo dùng JWT cục bộ; membership và identity production vẫn phụ thuộc tích hợp nhóm. |
| 20 | Bảo vệ snapshot chéo hộ được test thế nào? | Fixture tạo hai household. Đọc hoặc chuẩn bị snapshot của hộ A từ hộ B bị từ chối, truy vấn list/freshness của B chỉ có dữ liệu được phép. |
| 21 | Migration biết bước nào đã áp dụng ra sao? | Bảng `rehearsal_migration` lưu ID, checksum và thời gian. Runner kiểm tra history là prefix hợp lệ của kế hoạch và kiểm tra checksum. |
| 22 | Vì sao từng có vấn đề thứ tự migration? | Sắp xếp ID theo từ điển có thể đặt 10 trước 2. Runner hiện đối chiếu trực tiếp theo thứ tự manifest; regression bao phủ kế hoạch 12 bước. |
| 23 | Migration lỗi có để lại bảng dở không? | Rehearsal áp pending DDL và tracking trong transaction. Lỗi cố ý kiểm tra cả bảng mới và tracking cùng rollback. |
| 24 | Rehearsal đã triển khai production chưa? | Runner này chạy schema test mới, hoặc mô phỏng nâng legacy. Chuẩn hóa migration production, backup và deployment vẫn là việc Dũng/DBA chốt. |
| 25 | Vì sao chạy PostgreSQL thật? | Các test nhiều kết nối, khóa, transaction rollback và đọc lại từ pool mới cần xác minh hành vi thật. PGlite chỉ hỗ trợ luồng test được thiết kế cho embedded. |
| 26 | Giao diện demo ảnh hưởng API chung không? | Giao diện và thao tác demo chạy trên adapter test cục bộ. Hợp đồng API chung và phần mobile có vòng nghiệm thu riêng. |
| 27 | Cách chứng minh các con số một cách đáng tin? | Mở phản hồi thao tác thật và đối chiếu sổ/tổng hợp. Hiển thị snapshot ID, totals và revision đọc từ PostgreSQL. Báo cáo test ghi log từng lệnh và trạng thái thực. |
| 28 | Phần nào cần nhóm làm tiếp? | Dũng cung cấp Sales lifecycle, payment mapping, shared transaction/outbox, identity, household và production migration. BA duyệt tham số/cách tính/chốt kỳ và các báo cáo. Mobile/AI tiếp tục tích hợp giao diện và OCR. |

Nguồn: [biên bản nghiệm thu backend](../../docs/handoff/ACCEPTANCE.md), [đầu vào tích hợp](../../docs/handoff/DUNG_INTEGRATION.md), [rehearsal và fixture](../../DEMO_HANDOFF.md).
