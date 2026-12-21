# Demo tiêu chuẩn · 5 phút

**Người trình bày:** Lê Hoài Bảo · **Mentor:** Chung Zen

Bắt đầu trên schema demo sạch. Chọn mỗi thao tác một lần, trừ các bước thử lặp. Đọc kết quả thực tế trước khi chuyển trang.

| Thời gian | Trang, thao tác và kết quả mong đợi | Lời thoại |
| --- | --- | --- |
| 0:00–0:30 | Tổng quan, xem số liệu đầu phiên và khu vực request/response. | “Em trình bày luồng dữ liệu từ lúc có giao dịch đến lúc lưu snapshot nháp. Đây là backend NestJS và PostgreSQL. Fixture mô phỏng đầu vào bán hàng và OCR.” |
| 0:30–1:25 | Doanh thu bán hàng → **Tạo giao dịch mẫu** → **Thử gửi trùng giao dịch** → **Thử rollback** → **Hủy giao dịch**. Xem kết quả từ request tương ứng. | “Doanh thu đầu tiên là 150.000. Gửi lại cùng ID trả trạng thái trùng. Test rollback cố ý làm caller lỗi để chứng minh dữ liệu không ghi dở. Bước hủy sử dụng giao dịch mẫu riêng 50.000, tạo reversal và giữ lịch sử. Tiếp theo em đưa chi phí vào sổ.” |
| 1:25–2:15 | Quản lý chi phí → **Thêm chi phí**. Xác nhận OCR → **Tạo bản nháp OCR**, xem chi vẫn 20.000, **Xác nhận OCR** hai lần. | “Khoản 20.000 nhập tay vào sổ ngay. Khoản nháp 30.000 cần xác nhận. Em nhấn xác nhận lại để kiểm chứng số chi dừng ở 50.000. Sau khi có hai phía thu chi, em đối chiếu tiền vào từ sao kê.” |
| 2:15–3:00 | Đối soát ngân hàng → **Nhập CSV** hai lần → **Xác nhận đối soát**. Xem một dòng nhập mới, lần hai thêm 0, trạng thái MATCHED. | “File trong repo có giao dịch ngân hàng 150.000. Backend gợi ý bút toán phù hợp, em xác nhận để lưu liên kết. Tiếp theo em đối chiếu với sổ tổng hợp.” |
| 3:00–3:45 | Sổ thu chi và Tổng hợp theo kỳ → xem ngày, tháng và khoảng tháng 10/2026. Kiểm tra 150.000 ₫, 50.000 ₫, 5 dòng. | “Các dòng BANK và CASH cho biết phương thức thanh toán. Phép tổng hợp chỉ cộng các bút toán thu và chi phù hợp, có tính reversal. Em tạo snapshot từ kết quả này.” |
| 3:45–5:00 | Snapshot kỳ thuế → **Tạo snapshot** hai lần → **Đọc lại bằng kết nối mới**, **Kiểm tra snapshot** khi fresh → **Thay đổi dữ liệu** → **Kiểm tra snapshot** khi stale → **Kiểm tra cách ly dữ liệu**. | “Tạo lại cùng đầu vào trả cùng ID. Em kiểm tra từ kết nối mới để thấy kết quả lưu trong PostgreSQL. Sửa ghi chú giữ nguyên tiền nhưng snapshot stale do revision thay đổi từ 8 sang 9. Hộ B không đọc được snapshot của hộ A. Phần thuế chính thức chờ BA chốt quy tắc.” |

## Phần Tax Demo V10 (thêm 1–2 phút, tùy buổi trình bày)

Trên cùng trang Snapshot kỳ thuế, chạy **Xác nhận kỳ demo**, **Tạo cảnh báo demo**,
**Tạo nhắc hạn demo**, rồi tải bản nháp PDF và XLSX. Chỉ vào trạng thái
`DEMO_CONFIRMED`, version `WEB_DEMO_FIXTURE`, `official=false` và `delivered=false`.
Nêu rõ đây là API sandbox với tham số giả lập chưa được BA duyệt, không phải tờ khai,
thông báo hay kết luận thuế chính thức. Các endpoint đích là API HTTP backend thật.

Để giữ thời lượng, chuẩn bị sẵn cửa sổ Web Demo và cửa sổ báo cáo kiểm thử. [Câu hỏi mentor](MENTOR-QA.md)
