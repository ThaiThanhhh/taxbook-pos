# Demo chi tiết · 10 phút

**Người trình bày:** Lê Hoài Bảo · **Mentor:** Chung Zen

Mở Web Demo trên trình duyệt, bộ nghiệm thu và báo cáo kiểm thử. Bắt đầu trên schema demo sạch. Các số liệu là giá trị kỳ vọng của fixture.

| Thời gian | Trang, thao tác và tiêu chí quan sát | Lời thoại |
| --- | --- | --- |
| 0:00–0:50 | Tổng quan. Khu vực request/response và số liệu đầu phiên. Giới thiệu PR #6–#9. | “Em phụ trách sổ thu chi và nền tảng dữ liệu kỳ thuế nháp. #6 tích hợp NestJS, #7 làm chắc xử lý lỗi và khóa, #8 tổng hợp theo kỳ, #9 lưu snapshot và rehearsal. Em sẽ mở từng luồng rồi đối chiếu với kết quả kiểm thử.” |
| 0:50–2:10 | Doanh thu bán hàng → **Tạo giao dịch mẫu**, **Thử gửi trùng giao dịch**, **Thử rollback**. Xem cùng ID và số lần ghi. | “Fixture 150.000 chuyển khoản QR đi qua chung transaction với Ledger. Hệ thống giữ ngày bán và khóa định danh nghiệp vụ. Em cố ý làm caller lỗi sau khi ghi để kiểm tra cả hai phía rollback. Sau đó em kiểm tra trường hợp hủy đã ghi sổ.” |
| 2:10–2:55 | Doanh thu bán hàng → **Hủy giao dịch**. Sổ thu chi → xem chứng từ CASH 50.000 và bút toán đảo. | “Giao dịch đã ghi sổ cần truy vết được. Fixture hủy riêng 50.000 có dòng gốc và dòng đảo, nên doanh thu ròng trở về 150.000. Bây giờ em thêm chi phí.” |
| 2:55–4:15 | Quản lý chi phí → **Thêm chi phí**. Xác nhận OCR → **Tạo bản nháp OCR**, xem tổng trước xác nhận, **Xác nhận OCR** và thử lại. | “Khoản 20.000 nhập tay được ghi ngay. OCR nháp 30.000 chưa đưa vào sổ. Xác nhận lần đầu ghi chi phí, lần sau giữ nguyên tổng 50.000. Ở đây em minh họa xác nhận dữ liệu nháp của backend. Bước nhận dạng hóa đơn từ ảnh thuộc phần AI.” |
| 4:15–5:20 | Đối soát ngân hàng → **Nhập CSV**, nhập lại, xem gợi ý, **Xác nhận đối soát**. Chọn **Thử kỳ đã khóa** và xem kết quả. | “Dòng ngân hàng 150.000 khớp ứng viên dựa trên dữ liệu giao dịch. Import lặp thêm 0 dòng. Xác nhận giữ liên kết. Trường hợp đã khóa được kiểm tra qua bài kiểm thử kỳ CONFIRMED và các liên kết cũ/mới. Em chuyển sang tổng hợp kỳ.” |
| 5:20–6:25 | Sổ thu chi và Tổng hợp theo kỳ → xem ngày 30/10, tháng 10 và khoảng 01/10–31/10/2026. Chỉ dòng thu, chi, reversal và dòng CASH/BANK. | “Các chế độ này dùng cùng Ledger. Năm bút toán thu chi gồm một sale giữ hiệu lực, sale đã đảo, chính bút toán đảo và hai chi phí. Tổng thu 150.000, tổng chi 50.000. Snapshot sẽ ghi lại bộ đầu vào này.” |
| 6:25–8:05 | Snapshot kỳ thuế → **Tạo snapshot** hai lần; **Đọc lại bằng kết nối mới**, **Kiểm tra snapshot** fresh; **Thay đổi dữ liệu**; **Kiểm tra snapshot** stale. Đọc ID, totals, revision và lý do. | “Em thấy cùng ID và trạng thái DRAFT. Đọc bằng kết nối PostgreSQL mới cho thấy dữ liệu còn trong DB. Sửa note giữ nguyên tổng, revision 8 tăng lên 9 và kết quả đánh dấu LEDGER_REVISION_CHANGED. Em vẫn có thể xem tổng tại thời điểm tạo snapshot.” |
| 8:05–9:10 | Bảo mật và kiểm thử → **Chạy kiểm tra bảo mật**, **Kiểm tra cách ly dữ liệu**, **Thử ghi đồng thời**; mở bằng chứng migration rollback. | “Thông tin hộ đến từ JWT test. Backend từ chối thiếu quyền hoặc truy cập dữ liệu hộ khác. Hai kết nối độc lập được dùng trong bài kiểm thử đồng thời. Migration dùng tracking và checksum. Bài có lỗi cố ý kiểm tra DDL lẫn history rollback.” |
| 9:10–10:00 | Kịch bản tự động. Chỉ cách chạy lại và **Khôi phục dữ liệu demo**. Mở báo cáo test/CI. | “Em có thể lặp lại kịch bản trên schema test mới. Phần đã tích hợp là nền tảng Ledger và snapshot nháp. Sales/Auth thật, migration production và quy tắc thuế còn phụ thuộc đầu vào nhóm. Em dừng ở phần có bằng chứng chạy.” |

Nếu buổi demo gặp lỗi, xem thao tác lỗi trước khi reset, dùng bản chụp màn hình và báo cáo đã thu từ lần chạy thật để giải thích.
