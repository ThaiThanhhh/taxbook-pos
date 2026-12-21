# Kiểm tra bảo mật và ranh giới demo

| Hạng mục | Kiểm soát và bằng chứng |
| --- | --- |
| Database | Script khởi động một cluster riêng dùng SCRAM và kiểm tra `SHOW data_directory`. Adapter giới hạn đích kết nối về `taxbook_sales_test` trên loopback; tên DB khớp với guard của tax demo sandbox. |
| Reset | Chỉ dọn schema `taxbook_rehearsal_<uuid>` do phiên tạo. Lệnh reset qua HTTP thay phiên trong hàng đợi tuần tự trước khi dọn schema cũ. |
| Truy cập Web | Web và NestJS bind loopback. Web kiểm tra Host, yêu cầu Origin cùng trang và Content-Type JSON cho thao tác ghi. API nội bộ dùng JWT có chữ ký, issuer, audience, thời hạn và vai trò. |
| Cô lập | JWT thiếu → 401, STAFF → 403, OWNER → 200. Thử đọc snapshot và confirm OCR chéo household → 404. Sao kê của hộ A không xuất hiện trong danh sách hộ B. |
| Dữ liệu hiển thị | Browser nhận response nghiệp vụ và dữ liệu fixture. JWT, chuỗi kết nối và mã điều khiển dừng server được giữ phía server. Các lỗi 500 trả thông báo chung. |
| Tính toàn vẹn | Shared transaction rollback Sales/Ledger, idempotency, concurrent retry, guard kỳ khóa, tracking/checksum và rollback migration đều có kiểm thử PostgreSQL. |
| Phụ thuộc | `npm audit --omit=dev` ghi nhận 0 lỗ hổng. Audit do npm ci in ra cho toàn bộ dependency tree ghi 24 mục, gồm 2 high, 20 moderate và 2 low. Chưa thay phiên bản dependency của nhóm. |

Demo dành cho máy cá nhân tin cậy. Người dùng cục bộ có quyền truy cập máy và gửi HTTP thủ công có thể thao tác trên fixture của phiên. Khi tài khoản Windows thay đổi, các secret của phiên đã lưu bằng DPAPI có thể cần setup cluster mới. Luồng Web tách khỏi các route production. App NestJS demo sử dụng URL schema riêng và bộ JWT phát hành theo phiên.

Báo cáo là kiểm tra phạm vi demo. Kiểm thử an toàn production, xác thực và cấp quyền household thật, khóa kỳ thật và kế hoạch DB production cần thực hiện trong phạm vi tích hợp của nhóm.

Kiểm tra trực tiếp bằng HTTP xác nhận POST reset từ Origin khác trả 403.
