# Demo nhanh · 3 phút

**Người trình bày:** Lê Hoài Bảo (052205001004) · **Mentor:** Chung Zen

Mở Web Demo và khôi phục dữ liệu trước khi bắt đầu. Nếu chạy toàn bộ mất thời gian, dùng một lượt đã chạy thật trước buổi trình bày và giữ cửa sổ kết quả mở. Các giá trị dưới đây là tiêu chí quan sát cho fixture.

| Thời gian | Trang, thao tác và kết quả mong đợi | Lời thoại |
| --- | --- | --- |
| 0:00–0:25 | Tổng quan, xác nhận dữ liệu ban đầu trước khi chạy. | “Em là Lê Hoài Bảo, phụ trách Backend Ledger & Tax. Giao diện này giúp em trình bày các nghiệp vụ đã tích hợp vào backend. Dữ liệu đầu vào là fixture, còn kết quả được xử lý và lưu bằng PostgreSQL.” |
| 0:25–1:15 | Kịch bản tự động → **Chạy toàn bộ demo**. Mở kết quả ghi doanh thu, thử trùng, rollback và reversal. | “Em chạy cả kịch bản để các bước đi theo đúng thứ tự. Gửi lại cùng giao dịch không tạo thêm doanh thu. Khi giả lập lỗi, cả giao dịch của caller và Ledger rollback. Hủy giữ bút toán gốc và thêm bút toán đảo. Tiếp theo em xem các khoản chi và dữ liệu ngân hàng.” |
| 1:15–2:00 | Sổ thu chi hoặc Tổng hợp theo kỳ. Kiểm tra 150.000 ₫ doanh thu, 50.000 ₫ chi phí và 5 bút toán thu chi. Mở Đối soát ngân hàng để xem dòng đã khớp. | “Chi phí tay 20.000 vào sổ ngay. OCR nháp 30.000 chỉ được cộng sau xác nhận. CSV nhập lại không tạo dòng trùng, và gợi ý cần người dùng xác nhận. Tổng thu 150.000, tổng chi 50.000. Em sẽ dùng đúng tổng này để giải thích snapshot.” |
| 2:00–3:00 | Snapshot kỳ thuế. Chỉ phần đọc lại, trạng thái DRAFT và kết quả stale, revision 8 → 9. Mở kết quả cách ly nếu mentor hỏi. | “Snapshot được lưu và đọc lại từ kết nối PostgreSQL mới. Khi em sửa ghi chú, tiền giữ nguyên nhưng revision tăng và snapshot chuyển stale. Hộ khác bị từ chối đọc chéo. Phần em bàn giao ở đây là dữ liệu nháp kỳ thuế. Tính thuế chính thức còn chờ quy tắc đã duyệt.” |

Nếu màn hình không trả trạng thái đạt, mở phản hồi thao tác và nói rõ bước dừng. [Kịch bản 5 phút](DEMO-SCRIPT-5MIN.md)
