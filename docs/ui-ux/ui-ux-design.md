# UI/UX Design – DT13 "bán là có sổ"

Nov 29, 2026 · @Thái

## 0. Giới thiệu, phạm vi và quy ước

Tài liệu này mô tả cấu trúc trải nghiệm (user flow, sitemap, IA) của ứng dụng **"bán là có sổ"** (DT13): app di động offline-first cho hộ kinh doanh, bán hàng, ghi sổ và tự tính thuế tạm tính. Nó bám SRS v1.2, `api/openapi.yaml` 0.2.1, ERD/`schema.v1.sql`, ADR-001…016 và hai bản Figma của nhóm (12 frame "ĐT13 POS" và 11 frame "TaxBook POS"). Mọi quy tắc thuế là dữ liệu **DRAFT\_UNVERIFIED**, chờ giảng viên xác nhận.

### 0.1 Phạm vi

| Nhóm | Nội dung | Ghi chú |
| --- | --- | --- |
| Trong phạm vi | App di động (Flutter) cho chủ hộ/thu ngân: luồng đồng bộ, hóa đơn sandbox, sổ, thuế nháp, báo cáo, AI hỏi đáp | Giao diện chính của đề tài |
| Trong phạm vi (đề xuất) | Quản trị tham số thuế và nhật ký kiểm toán qua API `/admin/*` | Chưa có màn hình trong Figma; làm bằng công cụ gọi API hoặc trang quản trị tối giản |
| Ngoài phạm vi | Nộp thuế thật, kết nối nhà cung cấp hóa đơn thật, thanh toán thật qua ngân hàng | Đề bài dùng sandbox/mock; app không xác nhận tiền chuyển khoản từ ngân hàng |

### 0.2 Tác nhân

| Tác nhân | Vai trò (`Role` trong openapi) | Mô tả |
| --- | --- | --- |
| Chủ hộ | OWNER | Thiết lập hộ, quản lý sản phẩm, xem thuế, chốt kỳ, hủy đơn |
| Thu ngân | STAFF | Bán hàng, thu tiền, xem lịch sử đơn |
| Kế toán | ACCOUNTANT | Xem sổ, nhập chi phí/sao kê, xem tờ khai nháp (đề xuất: không bán hàng) |
| Quản trị | ADMIN | Tham số thuế có phiên bản, nhật ký kiểm toán |
| Hệ thống hóa đơn | – | Nhà cung cấp sandbox/mock, nhận hóa đơn qua outbox |
| Dịch vụ AI | – | FastAPI: OCR chứng từ và hỏi đáp số liệu |

### 0.3 Quy ước mã

| Mã | Ý nghĩa | Ví dụ |
| --- | --- | --- |
| UC-xx | Use case của chủ hộ/thu ngân (mục 1.1) | UC-04 Bán hàng |
| UC-Axx / UC-Sxx | Use case quản trị / luồng hệ thống (mục 1.2) | UC-A01, UC-S01 |
| M-xx | Màn hình mobile (mục 1.4.4) | M-31 Thanh toán tiền mặt |
| A-xx | Màn hình/chức năng quản trị (mục 1.4.5) | A-10 Tham số thuế |
| F-xx | Luồng điều hướng chính (mục 1.4.6) | F-03 Bán hàng offline |
| FR/BR/NFR | Yêu cầu trong SRS v1.2 | FR-05, BR-03 |
| US-xx | User story trong `user-stories.md` | US-05 |
| ADR-xxx | Quyết định kiến trúc | ADR-010 mã phiếu tạm |

### 0.4 Nguyên tắc trình bày một luồng

Mỗi luồng gồm: sơ đồ (với các luồng chính), bảng *Bước | Hành động người dùng | Phản hồi / kiểm tra của hệ thống | Tham chiếu*, dòng *Ngoại lệ* và dòng *Lưu ý*. Cột Tham chiếu ghi FR/BR/NFR, API và màn hình M-xx. Tài liệu viết theo trạng thái hiện tại của hợp đồng API; chỗ nào Figma hoặc code đang lệch SRS thì ghi rõ trong *Lưu ý* kèm ADR cần chốt.

## 1. UX Structure & Flow (User Flow, Sitemap, IA)

### 1.1 User Flow (chủ hộ / thu ngân – app di động)

#### 1.1.1 UC-01 · Đăng nhập

Tác nhân: Chủ hộ, Thu ngân · Màn hình: M-00, M-10 · API: `POST /auth/login`, `POST /auth/refresh`

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Mở app | Hiện M-00 ("Bán trên máy, gửi sau"). Nếu còn phiên hợp lệ (token hoặc refresh token) thì vào thẳng M-30 (hoặc M-14 nếu chưa thiết lập hộ); không thì sang M-10. | FR-01, M-00 |
| 2 | Nhập số điện thoại của quán và mã PIN 6 số | Kiểm tra tại app: SSĐT đúng định dạng; PIN đúng 6 chữ số (`^[0-9]{6}$`). Chưa đủ 6 số thì nút "Vào quán" không gửi yêu cầu, hiện "Nhập đủ 6 số." | ADR-011, M-10 |
| 3 | Bấm "Vào quán" | App gửi `phone`, `pin`, `device_id`; server trả token + thông tin hộ và vai trò. App lưu token an toàn trên máy, không lưu PIN. | `POST /auth/login` 200 |
| 4 | (Hệ thống) Đăng nhập thành công | Nếu hộ chưa thiết lập → UC-02. Nếu đã có → M-30 và chạy `GET /sync/changes` nền để kéo danh mục, giá, tham số thuế. | FR-05, UC-06 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Sai SSĐT hoặc PIN → 401, báo "Sai số điện thoại hoặc mã", không nêu cái nào sai; xoá ô PIN, giữ ô SSĐT. • Dữ liệu không hợp lệ → 422 (`VALIDATION_FAILED`), báo lỗi tại trường. • Token hết hạn khi đang dùng → app tự gọi `/auth/refresh`; refresh thất bại (401) mới đưa về M-10, **không xóa đơn đang chờ gửi** trên máy. • Chưa có mạng: máy đã từng đăng nhập và còn phiên thì vào được; máy mới thì báo cần mạng (đề xuất, chờ nhóm xác nhận). |  |
| **Lưu ý** |  | PIN 6 số cố định theo ADR-011. Frame Figma 03 hiện ghi "Bản dùng thử: đủ 6 số là vào được" – phải bỏ khi nối API thật (screen-review #5). Vai trò lấy từ token, không từ lựa chọn trên màn hình. |  |

#### 1.1.2 UC-02 · Thiết lập hộ kinh doanh (lần đầu)

Tác nhân: Chủ hộ · Màn hình: M-14, M-11, M-12, M-13 · Dữ liệu: `household` (sector, tax\_method)

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Xem màn Chào mừng, bấm "Bắt đầu thiết lập" | Hiện M-14; chỉ xuất hiện khi hộ chưa có thông tin | M-14 |
| 2 | Nhập tên cửa hàng, địa chỉ, số điện thoại | Tên bắt buộc (không rỗng sau khi cắt khoảng trắng đầu/cuối); địa chỉ và SSĐT kiểm tra định dạng. Nhập sai thì báo tại ô tương ứng. | M-11 |
| 3 | Chọn ngành hàng chính: Tạp hóa, Ăn uống (F&B), Dịch vụ, Khác | Ánh xạ sang `sector_code` theo ADR-012: Tạp hóa → GOODS\_DISTRIBUTION; Dịch vụ → SERVICE; Ăn uống → PRODUCTION\_TRANSPORT (chờ Q3); Khác → mở danh sách chọn một trong PRODUCTION\_TRANSPORT, RENTAL\_AGENT, DIGITAL\_CONTENT (không còn mã OTHER, nhóm chốt 5 nhóm ngày 14/11; ADR-012 sửa đổi 05/12). | BR-08, ADR-012, M-12 |
| 4 | Chọn cách tính TNCN ưa thích (mặc định: theo tỷ lệ trên doanh thu) | Giải thích ngắn bằng ngôn ngữ đời thường; có thể đổi sau trong Cài đặt. Chỉ có ý nghĩa khi doanh thu năm vượt 1 tỷ (đề xuất, chờ Q giảng viên). | BR-05, `tax_method` |
| 5 | Bấm "Xác nhận" | Lưu hộ và cấu hình; hiện M-13 "Đã hoàn tất thiết lập" với nút "Vào màn hình chính" → M-30. | M-13 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Thoát giữa chừng → lần sau mở app quay lại đúng bước đang dở, giữ dữ liệu đã nhập. • Mất mạng → vẫn lưu cục bộ và đồng bộ sau. • Ngành "Khác" → bắt buộc chọn một nhóm trong danh sách, không có mức mặc định. |  |
| **Lưu ý** |  | Mã ngành đặt theo **sản phẩm** (`product.sector_code`), ngành ở đây chỉ là mặc định khi tạo sản phẩm (ADR-012). Figma TaxBook (frame 03) còn 4 ô chưa ánh xạ; nhãn "F&B" cần đổi thống nhất với "Ăn uống" trong SRS. |  |

#### 1.1.3 UC-03 · Quản lý sản phẩm

Tác nhân: Chủ hộ · Màn hình: M-20, M-21 · API: `GET/POST /products`, `PUT /products/{product_id}`, `GET /products/by-barcode/{code}`

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Quản lý sản phẩm | Danh sách đọc từ SQLite (dùng được khi offline), có ô tìm theo tên/mã vạch, hiển thị giá, tồn, ngành thuế, trạng thái đồng bộ. | FR-02, M-20 |
| 2 | Bấm "Thêm sản phẩm" | Mở M-21: tên, giá bán (VND, số nguyên), mã vạch (tuỳ chọn, có nút quét), tồn kho, **ngành thuế** (mặc định theo ngành của hộ). | BR-01, BR-08 |
| 3 | Bấm "Lưu" | Kiểm tra: tên không rỗng; giá là số nguyên dương; tồn là số nguyên; mã vạch không trùng trong hộ. Lưu SQLite, đưa vào hàng đợi, gửi `POST /products` khi có mạng. | US-02, NFR-01 |
| 4 | Sửa sản phẩm (đổi giá, tồn, ngành) | Gửi kèm `version` đang có; server trả version mới. Đổi giá không đổi giá trên đơn đã lưu (mỗi dòng đơn giữ `unit_price_vnd` lúc bán). | `PUT /products/{id}`, BR-02 |
| 5 | Ẩn sản phẩm | Đặt `active = false`: không hiện ở M-30 nhưng giữ lịch sử và báo cáo cũ. Không xóa cứng sản phẩm đã có đơn. | BR-02 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • 409 (xung đột version) → "Sản phẩm đã được sửa ở máy khác", tải bản mới để người dùng sửa lại, không ghi đè. • Quét mã vạch không có → `GET /products/by-barcode/{code}` trả 404 → gợi ý thêm sản phẩm với mã vừa quét. • Giá/tồn sai định dạng → báo tại ô. |  |
| **Lưu ý** |  | Chưa có trong Figma (screen-review #10, ưu tiên Cao vì cần cho bán hàng). Còn mở: có cho bán khi tồn ≤ 0 hay không (SRS chưa nói); tồn giảm khi bán là US-21 (Should). |  |

#### 1.1.4 UC-04 · Bán hàng (tạo đơn)

Tác nhân: Thu ngân, Chủ hộ · Màn hình: M-30 · Dữ liệu: `sale`, `sale_item` (SQLite)

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Mở màn Bán hàng | Lưới sản phẩm đang bán (giá + tên, chữ to), thanh trạng thái luôn hiện số đơn "Chờ gửi" và trạng thái mạng. | FR-03, NFR-06, M-30 |
| 2 | Chạm một món để thêm vào giỏ; chạm lại để tăng số lượng; dùng +/− hoặc quét mã vạch | Giỏ cập nhật tức thì ("2 món – 50.000 ₫"); thêm một món tối đa 3 chạm. Quét mã vạch tra SQLite trước. | US-03, tiêu chí rà ≤3 chạm |
| 3 | (Tuỳ chọn) Nhập giảm giá cho đơn | `discount_vnd` là số nguyên, không vượt tổng tiền hàng; tổng = Σ(số lượng × đơn giá) − giảm giá. | BR-01 |
| 4 | Bấm "Thu tiền" | Chốt giỏ (khóa sửa), chuyển sang UC-05. | M-31 / M-32 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Giỏ trống → nút "Thu tiền" mờ, không bấm được. • Giảm giá lớn hơn tổng → báo lỗi tại ô. • Thoát app khi giỏ chưa thu tiền → giữ giỏ nháp trên máy, hỏi tiếp tục khi mở lại (đề xuất). • Sản phẩm bị ẩn ở máy khác → vẫn bán được trên đơn đang làm, đồng bộ sau. |  |
| **Lưu ý** |  | Phải hoạt động đầy đủ khi mất mạng, tạo đơn dưới 1 giây (NFR-01). Mọi số tiền ghi đơn vị đồng, không dùng thuật ngữ thuế khó hiểu. Giỏ không tính thuế trên màn này. |  |

#### 1.1.5 UC-05 · Thanh toán và lưu đơn

Tác nhân: Thu ngân, Chủ hộ · Màn hình: M-31, M-32, M-33 · `PaymentMethod`: CASH, QR\_TRANSFER (CARD có trong openapi, chưa có trong Figma)

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Từ M-30 bấm "Thu tiền" | Hiện tóm tắt đơn (món, số lượng, tổng) và hai tùy chọn: Tiền mặt, Chuyển khoản. | FR-03, M-31 |
| 2a | Chọn **Tiền mặt**, nhập "Khách đưa" (hoặc chạm gợi ý 50.000 / 100.000 / 200.000) | Tính "Tiền thối" = Khách đưa − Tổng. Thiếu tiền thì hiện số âm màu cảnh báo và nhãn "Chưa đủ tiền", không cho hoàn tất. | M-31, thành phần "Chưa đủ tiền" |
| 2b | Chọn **Chuyển khoản** | Nếu đã có đủ số tài khoản, tên chủ TK và mã ngân hàng (UC-17): vẽ mã QR kèm số tiền "Phải thu" và nội dung chuyển khoản = số phiếu. Chưa đủ thì M-32b: "Chưa có số tài khoản. Vào Cài đặt để nhập", **không vẽ QR**. | M-32, M-32b, UC-17 |
| 3 | Kiểm tra tiền đã vào (mắt người bán), bấm "Đã nhận tiền" | App **không chờ ngân hàng báo**; người bán tự xác nhận. | M-32, ngoài phạm vi: kết nối ngân hàng |
| 4 | (Hệ thống) Lưu đơn | Trong **một giao dịch SQLite**: sinh `client_op_id` (UUID), `local_seq` tăng dần theo thiết bị, `client_created_at`, `tmp_number` dạng `<mã máy>-<yymmdd>-<4 số>` (ví dụ A1-261113-0003); trạng thái PENDING\_SYNC; ghi `payments`; giảm tồn cục bộ. Sau đó hiện M-33. | FR-04, FR-06, ADR-010, ADR-006 |
| 5 | Trên M-33 chọn "Bán tiếp" hoặc "Xem đơn" | "Bán tiếp" về M-30 với giỏ trống; "Xem đơn" mở M-35. M-33 ghi "Chờ gửi – Máy sẽ tự gửi khi có mạng". | UC-06, UC-07 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Mất mạng → dòng "Không có mạng. Đơn vẫn lưu trên máy." hiện ở M-31, luồng không bị chặn. • Thanh toán hỗn hợp (tiền mặt + CK): tổng các khoản phải bằng tổng đơn; SRS cho phép nhiều hình thức nhưng Figma chưa có màn chia tiền. • Đóng app giữa lúc lưu → giao dịch SQLite hoàn tất hoặc không, không tạo đơn dở. • Trùng số phiếu → số phiếu chỉ để hiển thị, chống trùng dùng `client_op_id`. |  |
| **Lưu ý** |  | QR trên Figma là mẫu, chưa phải mã ngân hàng thật. Thiếu một trong ba thông tin tài khoản thì không hiện QR. Đơn đã lưu không sửa trên máy; sửa sai thì hủy (UC-08) rồi bán lại. |  |

#### 1.1.6 UC-06 · Bán offline và đồng bộ (góc nhìn người dùng)

Tác nhân: Thu ngân, Chủ hộ, hệ thống · Màn hình: M-30, M-34, M-91 · API: `POST /sync/sales`, `GET /sync/changes` (chi tiết kỹ thuật ở UC-S01)

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Bán bình thường khi mất mạng | Thanh trạng thái hiển thị "Chờ gửi: N” tăng theo số đơn chưa lên server; không popup làm gián đoạn. | FR-04, UAT-01 |
| 2 | Có mạng trở lại | App tự gửi các đơn PENDING\_SYNC theo thứ tự `local_seq`, tối đa một lô mỗi lần; không chặn thao tác bán. Mỗi đơn xong đổi nhãn sang "Đã đồng bộ". | FR-05, NFR-02 |
| 3 | (Tùy chọn) Mở M-91 xem trạng thái đồng bộ | Liệt kê đơn chờ gửi / lỗi, lần gửi gần nhất, nút "Gửi lại tất cả". | US-06 |
| 4 | (Hệ thống) Kéo thay đổi từ server | `GET /sync/changes?since=` trả số hóa đơn chính thức, giá/tồn, tham số thuế mới; app thay mã phiếu tạm bằng số chính thức khi có. | ADR-010, UAT-03 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Gửi lại cùng gói (mất phản hồi giữa chừng) → server trả `duplicate: true`, không tạo đơn thêm (UAT-02). • Đơn bị server từ chối (422) → nhãn "Lỗi" kèm mã lỗi, không tự thử vô hạn, không chặn các đơn sau. • Kỳ đã chốt → `PERIOD_LOCKED`; đơn ghi sổ theo `client_created_at` nên phải được xử lý có chủ đích (điểm còn mở, xem Phụ lục). • Mạng chập chờdn → thử lại dãn cách, người dùng không phải làm gì. |  |
| **Lưu ý** |  | Ngày ghi sổ = `client_created_at`, không phải lúc đồng bộ (FR-09, UAT-06). Trạng thái offline luôn nhìn thấy là tiêu chí rà màn hình. |  |

#### 1.1.7 UC-07 · Lịch sử và chi tiết đơn

Tác nhân: Thu ngân, Chủ hộ · Màn hình: M-34, M-35 · API: `GET /sales/{sale_id}`

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Lịch sử | Danh sách đơn nhóm theo ngày (mới nhất trên cùng): số phiếu, giờ, tổng tiền, nhãn trạng thái (Chờ gửi / Đã đồng bộ / Lỗi). Đọc từ SQLite. | M-34, US-06 |
| 2 | Mở một đơn | Chi tiết: dòng hàng, tổng, giờ lưu, trạng thái, khối Hóa đơn ("Chưa có hóa đơn. Máy sẽ hỏi lại khi có mạng" hoặc số hóa đơn). Đơn đã đồng bộ lấy thêm từ `GET /sales/{id}`. | M-35 |
| 3 | Đơn lỗi: bấm "Gửi lại" | Gửi lại đúng đơn đó với cùng `client_op_id`; hiện mã lỗi (ví dụ 422) để thật sự đọc được. | UC-06 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Không tìm thấy đơn trên server (404) → hiện bản lưu trên máy kèm nhãn "Chưa lên server". • Đơn đã hủy → nhãn CANCELED, còn xem được, không có nút hủy nữa. |  |
| **Lưu ý** |  | Figma dùng mã phiếu tạm làm tiêu đề đơn; khi có số hóa đơn chính thức thì hiển thị số đó thay thế (ADR-010). Đơn đã lưu không chỉnh sửa. |  |

#### 1.1.8 UC-08 · Hủy đơn

Tác nhân: Chủ hộ · Màn hình: M-35, M-36 · API: `POST /sales/{sale_id}/cancel` (200, 404, 409)

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Ở chi tiết đơn bấm "Hủy đơn" | Chỉ hiện với vai trò được phép (đề xuất: OWNER). Hiện M-36 hỏi lý do và xác nhận, nêu rõ "Đơn gốc vẫn được giữ, hệ thống ghi thêm một giao dịch hủy". | FR-08, M-36 |
| 2 | Nhập lý do, xác nhận | Gửi yêu cầu hủy. Server ghi **bút toán đảo** (`reversal_of`), trả lại tồn, hủy/đảo hóa đơn nếu đã xuất; sổ cái vẫn cân. Đơn chuyển CANCELED. | ADR-009, BR-02, UAT-05 |
| 3 | Xem kết quả | Quay lại chi tiết đơn với nhãn "Đã hủy", lý do và thời điểm; báo cáo và thuế nháp tính lại. | M-35 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Kỳ thuế đã chốt → 409 `PERIOD_LOCKED`, báo "Kỳ này đã chốt, không hủy được"; không sửa số liệu. • Đơn đã hủy trước đó → 409, báo đã hủy. • Không có mạng → chuyển sang hàng đợi, hiện "Chờ gửi" (đề xuất, chờ nhóm xác nhận). • Đơn còn PENDING\_SYNC → cần quy tắc (còn mở: chặn hủy cho đến khi đồng bộ, hay hủy cục bộ rồi gửi kèm). |  |
| **Lưu ý** |  | Đơn đã đồng bộ không bao giờ bị xóa, chỉ đảo (BR-02). Chưa có trong Figma (screen-review #9). |  |

#### 1.1.9 UC-09 · Hóa đơn điện tử (sandbox) và thử lại

Tác nhân: Chủ hộ, hệ thống hóa đơn · Màn hình: M-40, M-41 · API: `GET /invoices`, `GET /invoices/{id}`, `POST /invoices/{id}/retry` (202, 404, 503) · `InvoiceStatus`: ISSUED, SENT, REJECTED, CANCELED

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | (Tự động) Đơn đồng bộ thành công | Server tạo hóa đơn và đưa vào outbox; gọi nhà cung cấp sandbox/mock; thành công thì cấp **số hóa đơn chính thức**, đơn chuyển INVOICED. | FR-07, ADR-008, UC-S02 |
| 2 | Vào Danh sách hóa đơn | Lọc theo trạng thái; mỗi dòng: số hóa đơn hoặc mã phiếu tạm, tổng tiền, trạng thái bằng nhãn chữ (không chỉ màu). | M-40 |
| 3 | Mở hóa đơn bị từ chối/lỗi, bấm "Gửi lại" | Gọi `/invoices/{id}/retry`; nhận 202 thì hiện "Đang gửi lại" và cập nhật khi outbox có kết quả. | US-08, UAT-04 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Nhà cung cấp lỗi/quá tải → 503, outbox tự thử theo lịch, người dùng thấy "Đang chờ gửi lại" và số lần thử. • Hóa đơn REJECTED → hiện lý do từ nhà cung cấp. • Đơn hủy → hóa đơn chuyển CANCELED. • Hộ doanh thu năm ≤ 1 tỷ → hóa đơn không bắt buộc (BR-06), nhưng app vẫn cho xuất; đã vượt 1 tỷ → bắt buộc (UC-15 cảnh báo). |  |
| **Lưu ý** |  | Chỉ dùng sandbox/mock; app không tự xác lập đã gửi cơ quan thuế. Màn danh sách hóa đơn chưa có trong Figma (screen-review #11, ưu tiên Thấp). Chờ Q5 giảng viên: có được dùng nhà cung cấp thật không (ADR-008). |  |

#### 1.1.10 UC-10 · Nhập chi phí (tay và chụp chứng từ OCR)

Tác nhân: Chủ hộ, Kế toán, dịch vụ AI · Màn hình: M-50, M-52, M-53 · API: `POST /ai/expense-ocr`, `POST /expenses`, `POST /expenses/{id}/confirm`

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Ở M-50 bấm "+ Tạo phiếu ghi sổ / Quét OCR" | Chọn: nhập tay hoặc chụp chứng từ. | M-50 |
| 2a | **Nhập tay**: số tiền, nhóm chi phí, ngày chi, phương thức, ghi chú | Số tiền nguyên dương; ngày không ở tương lai. Lưu → `POST /expenses`; chi phí vào sổ và lãi thay đổi. | FR-10, US-11, UAT-07 |
| 2b | **Chụp chứng từ**: chụp hoặc chọn ảnh | Gửi `/ai/expense-ocr`; hiện M-53 với số tiền, ngày, nhà cung cấp AI đọc được (bản nháp) cạnh ảnh gốc, mỗi ô sửa được. | US-12, M-53 |
| 3 | Kiểm tra, sửa rồi bấm "Xác nhận" | `POST /expenses/{id}/confirm` mới ghi sổ. **Luôn có bước xác nhận của người**; bản nháp chưa xác nhận hiện "Chờ xác nhận" trong sổ và không tính vào lãi/thuế. | UAT-08, M-50 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Ảnh mờ/không đọc được → các ô để trống và nhắc chụp lại hoặc nhập tay, không tự điền số đoán. • AI lỗi (`PROVIDER_UNAVAILABLE`) → chuyển nhập tay, ảnh giữ lại để thử sau (ADR-004). • Offline → nhập tay vẫn lưu cục bộ; OCR cần mạng, ảnh xếp hàng đợi. • Chi phí ≥ 5 triệu thanh toán tiền mặt → cảnh báo có thể không được trừ khi tính thuế (quy tắc phụ trong tax-rules, DRAFT\_UNVERIFIED). • Kỳ đã chốt → `PERIOD_LOCKED`. |  |
| **Lưu ý** |  | Frame Figma 05 có nút quét OCR nhưng chưa có màn đích (screen-review #7, ưu tiên Cao): cần thiết kế *chụp ảnh → xem số AI đọc → sửa → lưu*. Chi phí chỉ ảnh hưởng thuế khi hộ chọn cách tính theo lợi nhuận. |  |

#### 1.1.11 UC-11 · Nhập sao kê và đối soát

Tác nhân: Chủ hộ, Kế toán · Màn hình: M-54 · API: `POST /bank-statements/import`, `GET /bank-statements/matches`, `POST /bank-statements/{line_id}/match` · `BankLineStatus`: MATCHED, UNMATCHED

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Chọn "Nhập sao kê" và tệp CSV | Kiểm tra định dạng và cột bắt buộc (ngày, số tiền, nội dung); gửi lên, nhận số dòng nhập và số dòng lỗi. | FR-11, US-13 |
| 2 | Xem danh sách dòng sao kê | Hai nhóm: "Khớp tự động" và "Cần xác nhận"; mỗi dòng gợi ý phiếu thu/chi trùng số tiền và ngày gần nhất. | `GET /bank-statements/matches` |
| 3 | Chốt hoặc bỏ khớp từng dòng | `POST /bank-statements/{line_id}/match` lưu lựa chọn; dòng chốt chuyển MATCHED và phiếu ở sổ hiện nhãn "Đã đối soát". | UAT-09 (tự khớp ≥80% dòng mẫu) |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Tệp sai định dạng → 422, nêu rõ dòng/cột lỗi, không nhập dòng nào nếu lỗi cấu trúc chung. • Nhập lại cùng tệp → không tạo dòng trùng (cần quy tắc khử trùng, còn mở). • Dòng không có phiếu tương ứng → UNMATCHED, gợi ý tạo chi phí/thu mới. |  |
| **Lưu ý** |  | Sao kê là file giả lập, không kết nối ngân hàng thật. Màn này chưa có trong Figma (screen-review #8, ưu tiên Trung bình). |  |

#### 1.1.12 UC-12 · Sổ thu chi theo ngày

Tác nhân: Chủ hộ, Kế toán · Màn hình: M-50, M-51 · API: `GET /ledger` (200, 403) · `LedgerEntryType`: REVENUE, EXPENSE, CASH, BANK

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Sổ thu chi | Danh sách giao dịch theo ngày với bộ lọc Tất cả / Thu / Chi; thu hiện dấu +, chi dấu − và trạng thái (Đã đối soát, Chờ xác nhận). | FR-09, US-10, M-50 |
| 2 | Chọn mẫu sổ và khoảng ngày (nếu cần) | `GET /ledger` theo mẫu sổ (S1a, S2a–S2e tùy mức doanh thu) và khoảng ngày; tổng khớp tổng đơn đã đồng bộ. | tax-rules §2 |
| 3 | Mở một giao dịch | M-51: số tiền, mã giao dịch (số phiếu), ngày giờ, phương thức, ghi chú; nút "Chỉnh sửa phiếu" chỉ dành cho phiếu chi phí chưa chốt kỳ. | M-51 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Không đủ quyền → 403. • Bút toán đảo từ hủy đơn hiện rõ là "Đảo của đơn …", không ẩn đơn gốc. • Phiếu thu từ bán hàng không sửa tay được, chỉ hủy đơn gốc. |  |
| **Lưu ý** |  | Ngày ghi sổ = ngày tạo đơn trên máy. Frame Figma 06 đặt tên "Mã giao dịch" = số phiếu tạm (A1-261113-0001). |  |

#### 1.1.13 UC-13 · Xem báo cáo kinh doanh

Tác nhân: Chủ hộ, Kế toán · Màn hình: M-60, M-61 · API: `GET /reports/daily-profit`, `/reports/top-products`, `/reports/cashflow`

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Báo cáo kinh doanh ngày | Hiện "Lãi trong ngày" lớn, dưới là Doanh thu và Chi phí; lãi = doanh thu − chi phí từ sổ cái (chỉ phần đã xác nhận); danh sách Top bán chạy. | FR-15, US-18, M-60 |
| 2 | Chọn ngày khác | Số liệu tính lại theo ngày ghi sổ (`client_created_at`), không theo ngày đồng bộ. | FR-09 |
| 3 | Bấm "Xem báo cáo chi tiết" | M-61 Dòng tiền vào/ra: tách Tiền mặt và Chuyển khoản, mỗi nhóm có Tiền vào, Tiền ra, Số dư thuần. | `GET /reports/cashflow` |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Ngày chưa có giao dịch → hiện "Chưa có số liệu", không hiện 0 gây hiểu nhầm. • Còn đơn Chờ gửi → dải báo cáo ghi chú "Chưa gồm N đơn chưa đồng bộ" hoặc tính cả đơn cục bộ (còn mở: nguồn số liệu khi offline). • Chi phí Chờ xác nhận không tính vào lãi. |  |
| **Lưu ý** |  | Con số phải khớp sổ cái (US-18). Thứ tự chi tiết/tab tùy thiết kế. Giá trị trong Figma là ví dụ (lãi +1.500.000, doanh thu 3.000.000, chi phí 1.500.000). |  |

#### 1.1.14 UC-14 · Thuế tạm tính, tờ khai nháp và chốt kỳ

Tác nhân: Chủ hộ, Kế toán · Màn hình: M-70, M-71, M-72 · API: `GET /tax/periods`, `POST /tax/periods/{id}/calculate`, `GET /tax/periods/{id}/return-draft`, `POST /tax/periods/{id}/confirm` · `TaxPeriodStatus`: DRAFT, CONFIRMED

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Thuế tạm tính | Hiện kỳ đang mở, **doanh thu từ đầu năm**, mức doanh thu hiện tại (≤ 1 tỷ, 1–3 tỷ, 3–50 tỷ, > 50 tỷ), nhãn "Tham số thuế chưa xác minh (DRAFT\_UNVERIFIED)", tổng thuế tạm tính. | FR-12, BR-05/06, M-70 |
| 2 | Bấm "Xem bảng phân bổ chi tiết" | M-71: doanh thu chia **theo ngành** (sản phẩm), mỗi ngành có số giao dịch, GTGT và TNCN theo tỷ lệ riêng. Ví dụ 30.000.000 đ: 18.500.000 (hàng hóa 1%) + 7.000.000 (dịch vụ 5%) + 4.500.000 (khác 2%) → GTGT 625.000; TNCN theo ngành 277.500. | tax-rules §3, screen-review #1 |
| 3 | Bấm "Tính lại" (kỳ DRAFT) | `calculate` chạy trên server với bộ tham số đang gắn vào kỳ; app **chỉ hiển thị kết quả** server (ADR-013). Khi offline, app hiện bản xem trước tính từ cùng bảng tham số đã tải, gắn nhãn "ước tính offline". | ADR-013, UAT-10 |
| 4 | (Doanh thu 1–3 tỷ) Chọn cách TNCN | Cách 1: (DT − 1 tỷ) × tỷ lệ; Cách 2: (DT − chi phí) × 15%. App hiện cả hai số để so sánh trước khi chọn. | BR-05, `PitMethod` |
| 5 | Mở "Tờ khai nháp" | `GET .../return-draft` hiện bản nháp theo mẫu; có dòng nhắc "Chỉ để tham khảo, không thay thế tư vấn thuế". | FR-13, M-72 |
| 6 | Bấm "Chốt kỳ" và xác nhận | Hỏi lại kèm cảnh báo "Sau khi chốt không sửa được số liệu kỳ này". `confirm` đổi kỳ sang CONFIRMED, khóa dữ liệu; kỳ giữ phiên bản tham số lúc tạo. | FR-13, BR-03, BR-04, UAT-12 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Kỳ đã CONFIRMED → `calculate` trả 409; nút Tính lại bị ẩn. • Sửa/hủy dữ liệu thuộc kỳ đã chốt → `PERIOD_LOCKED`. • Đổi tham số thuế sau này → kỳ cũ không đổi (UAT-11). • Kỳ còn đơn Chờ gửi/chi phí Chờ xác nhận → cảnh báo "Còn N mục chưa đồng bộ/xác nhận" trước khi cho chốt (đề xuất). • Không có bộ tham số hiệu lực → 404 `/tax/params`, hiện "Chưa có tham số thuế". |  |
| **Lưu ý** |  | Frame Figma 10 hiện áp 1% (GTGT) và 0,5% (TNCN) cho cả 30.000.000 đ (300.000 + 150.000 = 450.000) còn màn chi tiết chia ngành thì ra 625.000: phải sửa để lấy từ API, hiển thị theo ngành (screen-review #1, #2). Theo BR-06 hộ doanh thu năm ≤ 1 tỷ không phải nộp; màn hình phải nói rõ điều này thay vì chỉ hiện số tiền (cần giảng viên xác nhận cách trình bày số "nếu vượt ngưỡng"). |  |

#### 1.1.15 UC-15 · Cảnh báo gần ngưỡng 1 tỷ và nhắc hạn

Tác nhân: Chủ hộ · Màn hình: M-73, M-74 · API: `GET /reminders` · `Reminder.type`: TAX\_FILING, TAX\_PAYMENT, INVOICE\_ERROR, OTHER

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | (Tự động) Doanh thu năm đạt 80% ngưỡng | Hiện thẻ cảnh báo vàng trên M-70 và thông báo ở M-74: "Gần ngưỡng 1 tỷ, chuẩn bị hóa đơn điện tử". | FR-14, BR-09, UAT-13 |
| 2 | (Tự động) Đạt 100% ngưỡng | Cảnh báo đỏ: từ nay hóa đơn điện tử bắt buộc, nhắc đăng ký (tax-rules: trong 30 ngày); mở liên kết tới UC-09. | BR-06 |
| 3 | Vào Nhắc hạn & Thông báo | Danh sách nhắc: hạn kê khai/nộp thuế ("còn 5 ngày"), lỗi hóa đơn cần gửi lại, chi phí OCR chờ xác nhận ("2 hóa đơn chờ bạn"). Chạm một mục nhảy tới màn xử lý. | FR-14, US-19, M-74 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Chưa đủ dữ liệu để tính → không hiện cảnh báo giả. • Đã xử lý (ví dụ đã chốt kỳ) → nhắc tự đóng. • Thời điểm nhắc là trước hạn N ngày (N còn mở, US-19 Could). |  |
| **Lưu ý** |  | Mốc hạn kê khai phụ thuộc kỳ (năm, quý, tháng) và được lấy từ tham số thuế, không gán cứng trong app (BR-07, chờ giảng viên). Ngưỡng làm việc với doanh thu lũy kế từ đầu năm. |  |

#### 1.1.16 UC-16 · Hỏi đáp trợ lý AI

Tác nhân: Chủ hộ · Màn hình: M-80 · API: `POST /ai/ask` (200, 422)

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Mở Trợ lý, gõ câu hỏi (ví dụ "hôm nay lãi bao nhiêu") | Hộp chat đơn giản, gợi ý sẵn 3–4 câu hỏi thường gặp. | FR-16, US-20 |
| 2 | Gửi | `POST /ai/ask` trả câu trả lời **kèm nguồn** (`AnswerSource`: báo cáo/sổ/tham số đã dùng); hiển thị số liệu và chạm vào nguồn mở màn tương ứng. | UAT-14 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • AI không chắc hoặc không có dữ liệu → nói rõ, không bịa số. • Nhà cung cấp lỗi → `PROVIDER_UNAVAILABLE`, gợi ý xem báo cáo thủ công. • Câu hỏi ngoài phạm vi → từ chối lịch sự. • Offline → "Cần mạng để hỏi trợ lý". |  |
| **Lưu ý** |  | Phải trả đúng số có trong sổ; ưu tiên Thấp/tuần 8+ (screen-review #12). Chỉ đọc số liệu của chính hộ (NFR-04, UAT-15). |  |

#### 1.1.17 UC-17 · Cài đặt tài khoản nhận tiền và đăng xuất

Tác nhân: Chủ hộ · Màn hình: M-90

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Cài đặt, mục "Tài khoản nhận tiền" | Hiện 3 ô: Số tài khoản, Tên chủ tài khoản, Mã ngân hàng ("Chưa nhập" nếu trống). | M-90 |
| 2 | Nhập và lưu | Kiểm tra số tài khoản chỉ gồm chữ số; lưu trên máy (và đồng bộ nếu thiết kế cho phép). Thiếu một trong ba thì **không hiện mã QR** ở UC-05. | UC-05 |
| 3 | (Tuỳ chọn) Đổi ngành/phương pháp thuế, xem phiên bản tham số | Hiển thị phiên bản tham số đang dùng và ngày hiệu lực (chỉ đọc). | FR-12 |
| 4 | Bấm "Đăng xuất" | Hiện hỏi lại; nếu còn đơn Chờ gửi thì nhắc số đơn. **Đăng xuất không xóa đơn trên máy**; xóa token, về M-10. | UC-01 |
| **Ngoại lệ / Rẽ nhánh khác** |  | Số tài khoản sai định dạng → báo tại ô. Đăng xuất khi offline vẫn được, nhưng đăng nhập lại cần mạng. |  |
| **Lưu ý** |  | Màn Cài đặt trong Figma đã có (frame 11, ĐT13 POS) với dòng "Bản dùng thử"; thêm mục ngành/phương pháp thuế là đề xuất (screen-review #13). |  |

### 1.2 User Flow (quản trị và luồng hệ thống)

Phần này gồm hai loại: luồng của người quản trị (UC-A) và luồng chạy ngầm của hệ thống (UC-S) mà người dùng chỉ thấy kết quả. Giao diện quản trị chưa nằm trong Figma; các luồng dưới đây cần giữa nhóm xác nhận là làm trang web tối giản hay dùng công cụ gọi API.

#### 1.2.1 UC-A01 · Cập nhật bộ tham số thuế có phiên bản

Tác nhân: Quản trị (ADMIN) · Màn hình: A-10 · API: `GET /tax/params`, `PUT /admin/tax-param-sets` (201, 403, 422) · Dữ liệu: `tax_param_set`, `config/tax/tax-params.v1-draft.json`

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Tham số thuế | Hiện bộ tham số đang hiệu lực (phiên bản, trạng thái, ngày hiệu lực) và lịch sử các phiên bản; mỗi bộ ghi rõ đang DRAFT\_UNVERIFIED hay đã xác minh. | FR-17, US-16 |
| 2 | Bấm "Thêm phiên bản mới", nhập ngưỡng, tỷ lệ theo nhóm ngành, các mức doanh thu (`brackets`), phương pháp TNCN, ngày hiệu lực, nguồn văn bản | Kiểm tra: tỷ lệ trong 0–100%; các mức doanh thu liền nhau, không chồng lấn; ngày hiệu lực không trùng phiên bản khác; đủ 4 nhóm ngành bắt buộc. | BR-04, `TaxParamSetInput` |
| 3 | Lưu | `PUT /admin/tax-param-sets` tạo phiên bản mới (201). **Kỳ đã tạo giữ phiên bản cũ**; chỉ kỳ mới dùng phiên bản mới. Ghi nhật ký kiểm toán: người sửa và thời điểm. | UAT-11, FR-18 |
| 4 | (Tự động) Thiết bị kéo tham số mới | App nhận qua `GET /sync/changes`, hiện "Tham số thuế đã cập nhật" ở Nhắc & Thông báo. | ADR-007 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Không phải ADMIN → 403. • Dữ liệu sai → 422, nêu trường sai. • Phương pháp ngoài danh sách backend đang đọc (hiện loader chỉ đọc 4 nhóm ngành và hai phương pháp RATIO\_REVENUE, PROFIT\_15) → báo rõ chưa hỗ trợ. |  |
| **Lưu ý** |  | Ngưỡng 1 tỷ và tỷ lệ là dữ liệu, không gán cứng trong mã (ADR-007, ADR-013). Tất cả giá trị hiện tại là DRAFT\_UNVERIFIED cho đến khi giảng viên xác nhận. |  |

#### 1.2.2 UC-A02 · Xem nhật ký kiểm toán

Tác nhân: Quản trị · Màn hình: A-20 · Dữ liệu: `audit_log` · SRS: FR-18 (Should) – chưa có endpoint riêng trong openapi 0.2.1

| Bước | Hành động người dùng | Phản hồi / Kiểm tra của hệ thống | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Vào Nhật ký | Danh sách thao tác nhạy cảm: người, hành động, thời gian; lọc theo người/hành động/khoảng ngày. | FR-18 |
| 2 | Mở một dòng | Xem nội dung thay đổi (payload); chỉ đọc, không sửa/xóa. | `audit_log.payload` |
| **Ngoại lệ / Rẽ nhánh khác** |  | Không đủ quyền → 403. Payload không chứa PIN, token hay thông tin tài khoản đầy đủ. |  |
| **Lưu ý** |  | Ghi tối thiểu: đổi tham số thuế, chốt kỳ, hủy đơn, đổi vai trò. Cần thêm endpoint riêng nếu làm màn này. |  |

#### 1.2.3 UC-S01 · Đồng bộ đơn (hệ thống)

Thành phần: Mobile (SQLite), `modules/sync`, PostgreSQL, ledger, invoice outbox · API: `POST /sync/sales`, `GET /sync/changes`

&#91;embedded content: đồng bộ đơn · 3 cổng kiểm tra, 1 vòng thử lại\]

Máy gửi theo `local_seq`; server chặn trùng bằng `client_op_id`, còn lỗi nhà cung cấp hóa đơn chỉ đẩy đơn vào vòng thử lại của outbox, không chặn việc bán.

| Bước | Thành phần / sự kiện | Xử lý và kiểm tra | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Mobile: có mạng | Lấy các đơn PENDING\_SYNC theo `local_seq` tăng dần, gói thành `SyncSalesRequest` kèm `device_id`, mỗi đơn có `client_op_id`, `local_seq`, `client_created_at`, `tmp_number`, `items`, `discount_vnd`, `payments`. | ADR-006, FR-05 |
| 2 | Backend: nhận gói | Xác thực token, kiểm tra quyền theo hộ, kiểm tra định dạng từng đơn. | NFR-04 |
| 3 | Backend: ghi từng đơn | `INSERT ... ON CONFLICT (client_op_id) DO NOTHING`. Đơn mới: lưu đơn + dòng hàng + thanh toán, trừ kho (`stock_movement`), cập nhật `device.last_seq`. Đơn đã có: trả kết quả cũ với `duplicate: true`. | NFR-03, UAT-02 |
| 4 | Backend: ghi sổ | Tạo bút toán doanh thu và tiền (CASH/BANK) với ngày = `client_created_at`. | FR-09, UAT-06 |
| 5 | Backend: tạo hóa đơn | Tạo hóa đơn PENDING và đưa vào outbox (UC-S02). | FR-07 |
| 6 | Backend: trả phản hồi | `SyncSalesResponse`: mỗi đơn có `status` (SYNCED, INVOICED…), `duplicate`, `sale_id`, `invoice`, `error`. Một đơn lỗi không làm hỏng cả gói. | `SyncSaleResult` |
| 7 | Mobile: xử lý kết quả | Đơn SYNCED: đổi nhãn; đơn lỗi: nhãn "Lỗi" + mã lỗi; lấy `GET /sync/changes` để nhận số hóa đơn chính thức và thay mã phiếu tạm. | ADR-010, UC-06 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Kỳ đã chốt → `PERIOD_LOCKED` cho đơn thuộc kỳ đó. • Token hết hạn → 401, mobile refresh rồi gửi lại cùng gói. • Gói quá lớn → chia lô. Mục tiêu 100 đơn dưới 30 giây (NFR-02). |  |

#### 1.2.4 UC-S02 · Outbox hóa đơn và thử lại

Thành phần: `modules/invoice`, `invoice_outbox`, nhà cung cấp sandbox/mock (`tools/mock-invoice-provider`)

| Bước | Thành phần / sự kiện | Xử lý và kiểm tra | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Hóa đơn mới vào outbox | `invoice_outbox` trạng thái chờ, `attempts = 0`. | FR-07 |
| 2 | Worker gọi nhà cung cấp | Gửi nội dung hóa đơn; thành công → nhận `provider_ref` và số chính thức (`official_no`), hóa đơn ISSUED/SENT, đơn INVOICED. | ADR-008 |
| 3 | Lỗi tạm thời | Tăng `attempts`, đặt lịch thử lại, không tạo hóa đơn thứ hai cho cùng đơn. | US-08, UAT-04 |
| 4 | Bị từ chối | Hóa đơn REJECTED kèm lý do; tạo nhắc INVOICE\_ERROR cho chủ hộ (UC-15). | `Reminder` |
| 5 | Người dùng bấm Gửi lại | `POST /invoices/{id}/retry` đưa lại vào outbox (202). | UC-09 |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Nhà cung cấp ngoại tuyến lâu → 503 khi gửi lại thủ công. • Đơn hủy trong khi đang chờ → hủy hóa đơn thay vì phát hành. |  |

#### 1.2.5 UC-S03 · Tính thuế cho kỳ (hệ thống)

Thành phần: `modules/tax`, `config/tax`, `tax_period`, `tax_return_draft`

| Bước | Thành phần / sự kiện | Xử lý và kiểm tra | Tham chiếu |
| --- | --- | --- | --- |
| 1 | Nhận yêu cầu `calculate` | Kiểm tra kỳ thuộc hộ, trạng thái DRAFT; kỳ CONFIRMED → 409. | ADR-013 |
| 2 | Gom doanh thu | Tổng doanh thu theo `product.sector_code` trong khoảng kỳ, trừ hàng hủy (bút toán đảo), ngày theo `client_created_at`; cộng dồn từ đầu năm để xác định mức doanh thu. | BR-05, BR-08 |
| 3 | Áp bảng tham số | Dùng bộ tham số gắn vào kỳ: từng nhóm ngành × tỷ lệ GTGT; TNCN theo phương pháp đã chọn và mức doanh thu. | BR-04, BR-05 |
| 4 | Lưu kết quả | Cập nhật `vat_vnd`, `pit_vnd`, `method` của kỳ; ghi `tax_return_draft.detail` (chi tiết theo ngành) để app hiển thị. | `TaxPeriod` |
| **Ngoại lệ / Rẽ nhánh khác** |  | • Thiếu tham số → lỗi rõ ràng, không tính đoán. • Doanh thu năm ≤ 1 tỷ → số phải nộp = 0, nhưng vẫn trả chi tiết để giao diện giải thích. |  |

### 1.3 Sitemap

#### 1.3.1 Sơ đồ Sitemap tổng quát

App có 5 mục chính ở thanh điều hướng dưới (Bán hàng, Đơn, Sổ, Thuế, Thêm; đề xuất, xem 1.4.2) và một khu quản trị tách riêng. Sơ đồ bên dưới thể hiện cây màn hình; mã M-xx và A-xx trùng với bảng 1.4.4 và 1.4.5.

&#91;embedded content: sitemap app di động · 5 tab chính\]

Màn hình M-00, M-10 và nhóm thiết lập hộ chỉ xuất hiện khi chưa có phiên hoặc hộ chưa thiết lập; sau đó mọi đường đi bắt đầu từ thanh điều hướng dưới.

#### 1.3.2 Chi tiết Sitemap – Ứng dụng cho chủ hộ / thu ngân

| STT | Trang / Nhóm trang | Actor truy cập | Chức năng liên quan | Use Case liên quan | Figma |
| --- | --- | --- | --- | --- | --- |
| 1 | Mở app (M-00) | Tất cả | FR-01 | UC-01 | Có (ĐT13, frame 02) |
| 2 | Đăng nhập (M-10) | Chủ hộ, Thu ngân | FR-01 | UC-01 | Có (frame 03); cần sửa theo ADR-011 |
| 3 | Thiết lập hộ: Chào mừng, Thông tin, Ngành, Hoàn tất (M-14, M-11, M-12, M-13) | Chủ hộ | BR-08 | UC-02 | Có (TaxBook, frame 01–04) |
| 4 | Danh sách sản phẩm; Thêm/sửa sản phẩm (M-20, M-21) | Chủ hộ | FR-02 | UC-03 | Chưa |
| 5 | Bán hàng (M-30) | Thu ngân, Chủ hộ | FR-03, FR-04 | UC-04 | Có (frame 04) |
| 6 | Thanh toán: Tiền mặt, Chuyển khoản, Chưa có tài khoản (M-31, M-32, M-32b) | Thu ngân, Chủ hộ | FR-03, FR-06 | UC-05 | Có (frame 05–07) |
| 7 | Đã lưu trên máy (M-33) | Thu ngân, Chủ hộ | FR-04, FR-06 | UC-05 | Có (frame 08) |
| 8 | Lịch sử đơn; Chi tiết đơn (M-34, M-35) | Thu ngân, Chủ hộ | FR-05, FR-07 | UC-06, UC-07 | Có (frame 09–10) |
| 9 | Hủy đơn (M-36, hộp thoại) | Chủ hộ | FR-08 | UC-08 | Chưa |
| 10 | Danh sách hóa đơn; Chi tiết hóa đơn (M-40, M-41) | Chủ hộ | FR-07 | UC-09 | Chưa |
| 11 | Sổ thu chi; Chi tiết giao dịch (M-50, M-51) | Chủ hộ, Kế toán | FR-09 | UC-12 | Có (TaxBook, frame 05–06) |
| 12 | Nhập chi phí tay; Xác nhận OCR (M-52, M-53) | Chủ hộ, Kế toán | FR-10 | UC-10 | Chưa |
| 13 | Nhập sao kê, đối soát (M-54) | Chủ hộ, Kế toán | FR-11 | UC-11 | Chưa |
| 14 | Báo cáo lãi ngày; Dòng tiền (M-60, M-61) | Chủ hộ, Kế toán | FR-15 | UC-13 | Có (TaxBook, frame 07–08) |
| 15 | Thuế tạm tính; Chi tiết bảng tính; Tờ khai nháp và chốt kỳ (M-70, M-71, M-72) | Chủ hộ, Kế toán | FR-12, FR-13 | UC-14 | M-70, M-71 có (frame 10–11) nhưng cần sửa; M-72 chưa |
| 16 | Nhắc hạn & Thông báo (M-74) | Chủ hộ | FR-14 | UC-15 | Có (frame 09) |
| 17 | Trợ lý hỏi đáp (M-80) | Chủ hộ | FR-16 | UC-16 | Chưa |
| 18 | Cài đặt (M-90) | Chủ hộ | FR-06 | UC-17 | Có (ĐT13, frame 11) |

#### 1.3.3 Chi tiết Sitemap – Khu quản trị

| STT | Trang | Actor truy cập | Chức năng liên quan | Use Case liên quan | Ghi chú phân quyền |
| --- | --- | --- | --- | --- | --- |
| 1 | Tham số thuế (A-10) | Quản trị | FR-17 | UC-A01 | Chỉ ADMIN tạo phiên bản; chủ hộ chỉ xem phiên bản đang áp dụng ở Cài đặt |
| 2 | Nhật ký kiểm toán (A-20) | Quản trị | FR-18 | UC-A02 | Chỉ đọc; chủ hộ xem nhật ký của chính hộ là đề xuất, chưa chốt |

#### 1.3.4 Trang ngoại phạm vi

Không thiết kế: trang web tiếp thị, trang nộp thuế thật lên cơ quan thuế, màn hình kết nối ngân hàng thật, và giao diện nhà cung cấp hóa đơn (dùng sandbox/mock, không có giao diện).

#### 1.3.5 Thành phần không phải trang điều hướng

Các mục dưới đây xuất hiện trong luồng nhưng không phải trang sitemap (lớp phủ, thành phần dùng chung hoặc hệ thống ngoài), ghi riêng để tránh nhầm khi dựng wireframe.

| Thành phần | Loại | Vị trí xuất hiện |
| --- | --- | --- |
| Thanh trạng thái offline / "Chờ gửi: N" | Thành phần dùng chung | Đầu các màn M-30, M-34; nhấn mở M-91 |
| Trạng thái đồng bộ (M-91) | Tấm trượt (bottom sheet) | Mở từ thanh trạng thái; liệt kê đơn chờ gửi/lỗi, "Gửi lại tất cả" |
| Nhãn trạng thái Đã đồng bộ / Chờ gửi / Lỗi | Thành phần dùng chung | Danh sách đơn, chi tiết đơn (Figma frame 12) |
| Thẻ cảnh báo ngưỡng 1 tỷ (M-73) | Thẻ/banner | Trên M-70 và M-74, không có trang riêng |
| Hộp thoại xác nhận hủy đơn (M-36), chốt kỳ | Hộp thoại | Chi tiết đơn; Tờ khai nháp |
| Máy quét mã vạch / camera chụp chứng từ | Thành phần hệ điều hành | M-21, M-30, M-53; cần quyền camera |
| Mã QR chuyển khoản | Thành phần hiển thị | M-32; chỉ vẽ khi đủ 3 thông tin tài khoản |
| Hệ thống hóa đơn (sandbox/mock) | Hệ thống ngoài (API) | Qua backend, outbox; không có giao diện trực tiếp |
| Dịch vụ AI (OCR, hỏi đáp) | Hệ thống ngoài (API) | M-53, M-80 qua `/ai/*` |
| Ngân hàng | Không kết nối | App không nhận thông báo tiền vào; chỉ nhập sao kê CSV |

### 1.4 Information Architecture (IA)

#### 1.4.1 Nguyên tắc tổ chức

| ID | Nguyên tắc | Căn cứ |
| --- | --- | --- |
| NT-01 | Offline-first: bán hàng, lưu đơn, nhập chi phí tay, xem lịch sử đều dùng được khi mất mạng; trạng thái mạng và số đơn chờ gửi luôn nhìn thấy. | FR-04, NFR-01, ADR-002 |
| NT-02 | Một nguồn tính thuế: backend tính, app chỉ hiển thị; bản xem trước offline phải đọc cùng bảng tham số và gắn nhãn ước tính. | ADR-013 |
| NT-03 | Dữ liệu theo hộ: mỗi người dùng chỉ thấy dữ liệu của hộ mình; quyền thực thi ở API, không chỉ ẩn nút. | NFR-04, UAT-15 |
| NT-04 | Đơn đã lưu không sửa, không xóa; sai thì hủy bằng bút toán đảo và bán lại. | BR-02, ADR-009 |
| NT-05 | Kỳ thuế đã chốt thì khóa: mọi thao tác sửa/hủy dữ liệu kỳ đó bị chặn và giải thích bằng ngôn ngữ thường. | BR-03, `PERIOD_LOCKED` |
| NT-06 | Trạng thái hiển thị bằng nhãn chữ (Chờ gửi, Đã đồng bộ, Lỗi, Chờ xác nhận, Đã đối soát), không chỉ dùng màu. | NFR-06, Figma frame 12 |
| NT-07 | Bán một món trong không quá 3 chạm; chữ nội dung 16, nhãn 14, nút cao 52, vùng chạm tối thiểu 48; màu chủ đạo #145C4B. | screens.md, screen-review #3 |
| NT-08 | Mọi số tiền ghi đơn vị đồng (₫), số nguyên; tiếng Việt; tránh thuật ngữ thuế khó hiểu khi không cần; số thuế luôn kèm nhãn "tạm tính, chưa xác minh". | BR-01, NFR-06 |
| NT-09 | AI chỉ đề xuất, người dùng xác nhận mới ghi sổ; câu trả lời phải kèm nguồn. | FR-10, FR-16 |
| NT-10 | Tên app là "bán là có sổ", một bộ màu và một mã phiếu thống nhất. | screen-review #3, ADR-010 |

#### 1.4.2 Điều hướng toàn cục

Bố cục dưới đây là **đề xuất của BA**; Figma hiện chưa có thanh điều hướng dưới nên nhóm cần chốt trước khi dựng wireframe.

| Thành phần | Vị trí | Nội dung / hành vi | Hiển thị cho |
| --- | --- | --- | --- |
| Thanh điều hướng dưới | Đáy màn hình | 5 mục: **Bán hàng** (M-30), **Đơn** (M-34), **Sổ** (M-50), **Thuế** (M-70), **Thêm** (menu: Sản phẩm M-20, Hóa đơn M-40, Báo cáo M-60, Nhắc hạn M-74, Trợ lý M-80, Cài đặt M-90). Hiện sau khi đăng nhập và thiết lập hộ. | Theo quyền (1.4.3) |
| Thanh trạng thái | Đầu M-30, M-34 | Biểu tượng mạng, "Chờ gửi: N"; chạm mở M-91. | Chủ hộ, Thu ngân |
| Chuông nhắc | Đầu M-50, M-70 | Số nhắc chưa đọc; mở M-74. | Chủ hộ, Kế toán |
| Nút quay lại | Góc trái trên | Về màn trước; không có trên M-33 vì đơn đã lưu (chỉ "Bán tiếp" / "Xem đơn"). | Tất cả |
| Nút hành động chính | Đáy nội dung | Một nút chính mỗi màn (Thu tiền, Đã nhận tiền, Vào quán, Xác nhận); cao 52. | Tất cả |

#### 1.4.3 Phân quyền truy cập theo vai trò

Ký hiệu: Có = thao tác đầy đủ; Xem = chỉ xem; Không = không truy cập. SRS mới liệt kê bốn vai trò trong openapi (OWNER, STAFF, ACCOUNTANT, ADMIN) mà chưa có ma trận chi tiết, nên bảng này là **đề xuất cần nhóm và giảng viên chốt**.

| Chức năng | Chủ hộ (OWNER) | Thu ngân (STAFF) | Kế toán (ACCOUNTANT) | Quản trị (ADMIN) |
| --- | --- | --- | --- | --- |
| Bán hàng, thanh toán, xem lịch sử đơn | Có | Có | Xem | Không |
| Thêm/sửa/ẩn sản phẩm, đổi giá | Có | Xem | Xem | Không |
| Hủy đơn | Có | Không | Không | Không |
| Hóa đơn: xem, gửi lại | Có | Xem | Xem | Không |
| Sổ thu chi | Có | Không | Có | Không |
| Nhập chi phí, OCR, sao kê, đối soát | Có | Không | Có | Không |
| Báo cáo lãi, top hàng, dòng tiền | Có | Không | Có | Không |
| Thuế tạm tính, tờ khai nháp | Có | Không | Xem | Không |
| Chốt kỳ thuế | Có | Không | Không | Không |
| Trợ lý AI | Có | Không | Có | Không |
| Cài đặt tài khoản nhận tiền, ngành, phương pháp thuế | Có | Không | Không | Không |
| Tạo tài khoản nhân viên, gán vai trò | Có (trong hộ) | Không | Không | Không |
| Tham số thuế (tạo phiên bản) | Không | Không | Không | Có |
| Nhật ký kiểm toán | Không | Không | Không | Xem |

#### 1.4.4 IA ứng dụng di động

Mã M-xx định danh màn hình mobile, đối chiếu với mục 1.4.6. Cột Figma cho biết đã có khung vẽ hay chưa (ĐT13 = DT13\_POS\_Figma, 12 frame; TaxBook = taxbook\_11\_dt13\_figma, 11 frame).

| Mã | Màn hình | Nội dung / thành phần chính | Truy cập | Chức năng | Figma |
| --- | --- | --- | --- | --- | --- |
| **Khởi động và tài khoản** |  |  |  |  |  |
| M-00 | Mở app | Logo, khẩu hiệu "Bán trên máy, gửi sau"; kiểm tra phiên. | Tất cả | FR-01 | ĐT13 02 |
| M-10 | Đăng nhập | Số điện thoại, PIN 6 số, nút Vào quán, lỗi từng ô. | Công khai | FR-01, ADR-011 | ĐT13 03 |
| M-14 | Chào mừng | Giới thiệu ngắn, nút Bắt đầu thiết lập. | Chủ hộ (lần đầu) | BR-08 | TaxBook 01 |
| M-11 | Thông tin hộ kinh doanh | Tên cửa hàng, địa chỉ, số điện thoại. | Chủ hộ | BR-08 | TaxBook 02 |
| M-12 | Chọn ngành hàng | 4 ô (Tạp hóa, Ăn uống, Dịch vụ, Khác), mục Khác – nâng cao ẩn, phương pháp TNCN. | Chủ hộ | ADR-012 | TaxBook 03 (chưa ánh xạ) |
| M-13 | Hoàn tất thiết lập | Xác nhận, nút Vào màn hình chính. | Chủ hộ | BR-08 | TaxBook 04 |
| **Sản phẩm** |  |  |  |  |  |
| M-20 | Danh sách sản phẩm | Tìm kiếm, giá, tồn, ngành thuế, trạng thái đồng bộ, ẩn/hiện. | Chủ hộ; Xem: Thu ngân, Kế toán | FR-02 | Chưa |
| M-21 | Thêm / sửa sản phẩm | Tên, giá, mã vạch, tồn, ngành thuế. | Chủ hộ | FR-02, BR-08 | Chưa |
| **Bán hàng** |  |  |  |  |  |
| M-30 | Bán hàng | Lưới sản phẩm, giỏ, tổng, nút Thu tiền, thanh trạng thái. | Chủ hộ, Thu ngân | FR-03, FR-04 | ĐT13 04 |
| M-31 | Thanh toán tiền mặt | Tổng, Khách đưa, gợi ý mệnh giá, Tiền thối, nút Đã nhận tiền. | Chủ hộ, Thu ngân | FR-03 | ĐT13 05 |
| M-32 | Thanh toán chuyển khoản | QR, số tiền phải thu, nội dung = số phiếu, nút Đã nhận tiền. | Chủ hộ, Thu ngân | FR-03, FR-06 | ĐT13 07 |
| M-32b | Chưa có số tài khoản | Thông báo và nút Vào Cài đặt; không vẽ QR. | Chủ hộ, Thu ngân | FR-03 | ĐT13 06 |
| M-33 | Đã lưu trên máy | Số phiếu tạm, tổng, nhãn Chờ gửi, Bán tiếp, Xem đơn. | Chủ hộ, Thu ngân | FR-04, FR-06 | ĐT13 08 |
| M-34 | Lịch sử đơn | Nhóm theo ngày, số phiếu, giờ, tổng, nhãn trạng thái. | Chủ hộ, Thu ngân | FR-05 | ĐT13 09 |
| M-35 | Chi tiết đơn | Dòng hàng, tổng, trạng thái, khối hóa đơn, Gửi lại, Hủy đơn. | Chủ hộ, Thu ngân | FR-05, FR-07, FR-08 | ĐT13 10 (chưa có nút Hủy) |
| M-36 | Hủy đơn | Hộp thoại: lý do, giải thích bút toán đảo, Xác nhận. | Chủ hộ | FR-08 | Chưa |
| M-91 | Trạng thái đồng bộ | Tấm trượt: đơn chờ/lỗi, Gửi lại tất cả. | Chủ hộ, Thu ngân | FR-05 | Chưa |
| **Hóa đơn** |  |  |  |  |  |
| M-40 | Danh sách hóa đơn | Bộ lọc trạng thái, số hóa đơn, tổng, nhãn trạng thái. | Chủ hộ; Xem: Thu ngân, Kế toán | FR-07 | Chưa |
| M-41 | Chi tiết hóa đơn | Nội dung, số lần thử, lý do lỗi, Gửi lại. | Chủ hộ | FR-07 | Chưa |
| **Sổ và chi phí** |  |  |  |  |  |
| M-50 | Sổ thu chi | Bộ lọc Tất cả/Thu/Chi, danh sách theo ngày, nút Tạo phiếu / Quét OCR. | Chủ hộ, Kế toán | FR-09 | TaxBook 05 |
| M-51 | Chi tiết giao dịch | Số tiền, mã, ngày giờ, phương thức, ghi chú, Chỉnh sửa phiếu. | Chủ hộ, Kế toán | FR-09 | TaxBook 06 |
| M-52 | Nhập chi phí tay | Số tiền, nhóm, ngày, phương thức, ghi chú. | Chủ hộ, Kế toán | FR-10 | Chưa |
| M-53 | Chụp chứng từ và xác nhận OCR | Ảnh gốc, các ô AI đọc, sửa, Xác nhận. | Chủ hộ, Kế toán | FR-10 | Chưa |
| M-54 | Nhập sao kê, đối soát | Chọn CSV, danh sách Khớp tự động / Cần xác nhận. | Chủ hộ, Kế toán | FR-11 | Chưa |
| **Báo cáo** |  |  |  |  |  |
| M-60 | Báo cáo lãi ngày | Lãi, doanh thu, chi phí, top bán chạy. | Chủ hộ, Kế toán | FR-15 | TaxBook 07 |
| M-61 | Dòng tiền vào / ra | Tiền mặt, chuyển khoản: vào, ra, dư thuần. | Chủ hộ, Kế toán | FR-15 | TaxBook 08 |
| **Thuế** |  |  |  |  |  |
| M-70 | Thuế tạm tính | Doanh thu từ đầu năm, mức doanh thu, tổng thuế, nhãn chưa xác minh, thẻ cảnh báo ngưỡng (M-73). | Chủ hộ; Xem: Kế toán | FR-12, FR-14 | TaxBook 10 (cần sửa) |
| M-71 | Chi tiết bảng tính thuế | Doanh thu theo ngành, số giao dịch, GTGT, TNCN theo ngành, so sánh hai cách TNCN. | Chủ hộ; Xem: Kế toán | FR-12 | TaxBook 11 (cần sửa) |
| M-72 | Tờ khai nháp và chốt kỳ | Bản nháp theo mẫu, nút Chốt kỳ, hộp thoại xác nhận. | Chủ hộ | FR-13 | Chưa |
| M-74 | Nhắc hạn và thông báo | Nhắc nộp thuế, đối soát OCR, lỗi hóa đơn, cảnh báo ngưỡng. | Chủ hộ, Kế toán | FR-14 | TaxBook 09 |
| **Trợ lý và cài đặt** |  |  |  |  |  |
| M-80 | Trợ lý hỏi đáp | Hộp chat, gợi ý câu hỏi, nguồn số liệu. | Chủ hộ, Kế toán | FR-16 | Chưa |
| M-90 | Cài đặt | Tài khoản nhận tiền (3 ô), ngành, phương pháp thuế, phiên bản tham số, Đăng xuất. | Chủ hộ | FR-06 | ĐT13 11 |

#### 1.4.5 IA khu quản trị

Khu quản trị dùng đăng nhập riêng và vai trò ADMIN. Chưa có trong Figma.

| Mã | Trang | Nội dung / thành phần chính | Quyền | Chức năng |
| --- | --- | --- | --- | --- |
| A-10 | Tham số thuế | Phiên bản đang dùng, lịch sử, biểu mẫu thêm phiên bản (ngưỡng, tỷ lệ theo ngành, mức doanh thu, phương pháp, ngày hiệu lực, nguồn). | ADMIN | FR-17 |
| A-20 | Nhật ký kiểm toán | Danh sách thao tác nhạy cảm, bộ lọc, xem chi tiết chỉ đọc. | ADMIN | FR-18 |

#### 1.4.6 Luồng điều hướng chính

**Ứng dụng di động:**

| Mã | Luồng | Từ → Đến | Điều kiện | Quy tắc điều hướng |
| --- | --- | --- | --- | --- |
| F-01 | Mở app lần đầu | M-00 → M-10 → M-14 → M-11 → M-12 → M-13 → M-30 | Chưa có phiên, chưa thiết lập hộ | Thiết lập dở thì lần sau quay lại đúng bước. |
| F-02 | Mở app các lần sau | M-00 → M-30 (hoặc M-10 nếu hết phiên) | Đã thiết lập hộ | Refresh token tự động; refresh lỗi mới về M-10 và không xóa đơn trên máy. |
| F-03 | Bán hàng tiền mặt (dùng được offline) | M-30 → M-31 → M-33 → M-30 | Giỏ có ít nhất 1 món | Lưu đơn trong một giao dịch SQLite; M-33 không có nút quay lại. |
| F-04 | Bán hàng chuyển khoản | M-30 → M-32 → M-33; thiếu TK: M-32b → M-90 → M-32 | Đủ 3 thông tin tài khoản mới có QR | Không chờ ngân hàng; người bán bấm Đã nhận tiền. |
| F-05 | Đồng bộ nền | (nền) → M-34 / M-91 | Có mạng | Gửi theo `local_seq`; nhãn đổi từng đơn; số hóa đơn chính thức thay mã tạm. |
| F-06 | Xử lý đơn lỗi | M-34 → M-35 → Gửi lại → M-34 | Đơn trạng thái Lỗi | Hiện mã lỗi; gửi lại dùng cùng `client_op_id`. |
| F-07 | Hủy đơn | M-34 → M-35 → M-36 → M-35 | OWNER; kỳ chưa chốt | Bút toán đảo; kỳ đã chốt báo `PERIOD_LOCKED`. |
| F-08 | Hóa đơn lỗi | M-74 → M-41 → Gửi lại → M-40 | Hóa đơn REJECTED hoặc lỗi nhà cung cấp | 202 đang gửi lại; 503 thì để outbox thử lại. |
| F-09 | Nhập chi phí tay | M-50 → M-52 → M-50 | Quyền nhập chi phí | Ghi sổ ngay (đã xác nhận); đồng bộ sau nếu offline. |
| F-10 | Chi phí bằng OCR | M-50 → camera → M-53 → M-50 | Có mạng, có quyền camera | Bản nháp chờ xác nhận; chỉ ghi sổ sau khi người dùng xác nhận. |
| F-11 | Đối soát sao kê | M-50 → M-54 → M-50 | Có tệp CSV | Dòng khớp đánh dấu Đã đối soát ở M-50. |
| F-12 | Xem thuế và chốt kỳ | M-70 → M-71 → M-72 → chốt | Kỳ DRAFT | Chốt cần hộp thoại xác nhận; sau chốt không sửa được. |
| F-13 | Cảnh báo ngưỡng | M-70 hoặc M-74 → M-40 | Doanh thu năm ≥ 80% ngưỡng | Mở danh sách hóa đơn để chuẩn bị xuất hóa đơn. |
| F-14 | Hỏi trợ lý | M-80 → màn nguồn (M-60, M-50, M-70) | Có mạng | Chạm nguồn để đối chiếu số liệu. |

**Khu quản trị:**

| Mã | Luồng | Từ → Đến | Quy tắc |
| --- | --- | --- | --- |
| F-A1 | Thêm phiên bản tham số thuế | A-10 → biểu mẫu → A-10 | Chỉ ADMIN; kỳ cũ giữ phiên bản cũ; ghi nhật ký. |
| F-A2 | Xem nhật ký | A-20 | Chỉ đọc. |

## Phụ lục A. Ma trận truy vết

| FR | Use case | Màn hình | API chính |
| --- | --- | --- | --- |
| FR-01 Đăng nhập | UC-01, UC-02 | M-00, M-10, M-11–M-14 | `/auth/login`, `/auth/refresh` |
| FR-02 Sản phẩm, giá, tồn | UC-03 | M-20, M-21 | `/products`, `/products/{id}`, `/products/by-barcode/{code}` |
| FR-03 Tạo đơn, thanh toán | UC-04, UC-05 | M-30, M-31, M-32, M-32b | (lưu SQLite, gửi qua `/sync/sales`) |
| FR-04 Offline | UC-04–UC-06 | M-30, M-33, M-91 | – |
| FR-05 Đồng bộ idempotent | UC-06, UC-S01 | M-34, M-91 | `/sync/sales`, `/sync/changes` |
| FR-06 Mã phiếu tạm | UC-05, UC-07 | M-33, M-34, M-35 | `tmp_number` trong `SyncSaleInput` |
| FR-07 Hóa đơn sandbox, outbox | UC-09, UC-S02 | M-40, M-41, M-35 | `/invoices`, `/invoices/{id}/retry` |
| FR-08 Hủy bằng bút toán đảo | UC-08 | M-35, M-36 | `/sales/{id}/cancel` |
| FR-09 Sổ cái | UC-12 | M-50, M-51 | `/ledger` |
| FR-10 Chi phí, OCR | UC-10 | M-50, M-52, M-53 | `/expenses`, `/expenses/{id}/confirm`, `/ai/expense-ocr` |
| FR-11 Sao kê | UC-11 | M-54 | `/bank-statements/*` |
| FR-12 Tính thuế | UC-14, UC-S03 | M-70, M-71 | `/tax/params`, `/tax/periods/{id}/calculate` |
| FR-13 Tờ khai nháp, chốt kỳ | UC-14 | M-72 | `/tax/periods/{id}/return-draft`, `/confirm` |
| FR-14 Cảnh báo ngưỡng, nhắc hạn | UC-15 | M-70, M-73, M-74 | `/reminders` |
| FR-15 Báo cáo | UC-13 | M-60, M-61 | `/reports/*` |
| FR-16 AI hỏi đáp | UC-16 | M-80 | `/ai/ask` |
| FR-17 Tham số thuế | UC-A01 | A-10 | `/admin/tax-param-sets`, `/tax/params` |
| FR-18 Nhật ký kiểm toán | UC-A02 | A-20 | (chưa có endpoint) |

## Phụ lục B. Điểm còn mở cần nhóm hoặc giảng viên chốt

| # | Điểm mở | Ảnh hưởng | Ai chốt |
| --- | --- | --- | --- |
| 1 | Mã ngành: SRS v1.2 ghi GOODS, openapi 0.2.1 và tax-rules dùng GOODS\_DISTRIBUTION | M-12, M-21, M-71 | BA, Hoài Bảo |
| 2 | Nhãn "F&B" trong Figma TaxBook so với "Ăn uống" (ánh xạ PRODUCTION\_TRANSPORT chờ Q3) | M-12 | Giảng viên, Mai Trinh |
| 3 | Cách hiển thị số thuế khi doanh thu năm ≤ 1 tỷ (không phải nộp) so với ví dụ Figma áp 1% và 0,5% | M-70, M-71 | Giảng viên, BA |
| 4 | Hủy đơn đang Chờ gửi, và hủy khi offline | M-35, M-36 | Gia Bảo, Dũng |
| 5 | Kỳ đã chốt nhưng đơn offline cũ đồng bộ muộn: xử lý thế nào (báo `PERIOD_LOCKED` hay đưa sang kỳ sau) | M-34, UC-S01 | BA, Hoài Bảo, giảng viên |
| 6 | Có cho bán khi tồn ≤ 0 | M-30 | Chủ đề tài (nghiệp vụ), khảo sát thật |
| 7 | Thanh điều hướng dưới 5 mục và ma trận quyền 1.4.3 (đề xuất của BA) | Toàn app | Cả nhóm |
| 8 | Nhật ký kiểm toán và quản trị tham số: làm giao diện hay chỉ gọi API | A-10, A-20 | Cả nhóm |
| 9 | Nhập lại cùng tệp sao kê: quy tắc khử trùng | M-54 | Hoài Bảo |
| 10 | Chính sách đăng nhập lần đầu khi offline, giỏ nháp khi thoát app | M-10, M-30 | Dũng, Gia Bảo |
| 11 | Ngưỡng 1 tỷ, tỷ lệ, kỳ khai đều DRAFT\_UNVERIFIED, chờ Q1–Q10 giảng viên và văn bản gốc | Thuế | Giảng viên |

## Phụ lục C. Nguồn

SRS v1.2 (`docs/srs/srs-v1.md`), `user-stories.md`, `api/openapi.yaml` 0.2.1, `docs/erd` (ERD v0, `schema.v1.sql`), `docs/architecture` (`adr.md`, `decision-log-week3.md`, `screens.md`, `screen-review.md`, `to-be.mmd`, `sync-sequence.mmd`), `docs/tax-rules/tax-rules.md`, hai file Figma SVG của nhóm, và file mẫu cấu trúc "UI/UX DESIGN" (mục 1) do người dùng cung cấp.

> Bản xuất từ Claude Docs ngày 05/12/2026. Hai sơ đồ (sitemap, luồng đồng bộ) nằm ở bản trực tuyến; xem `docs/architecture/sync-sequence.png`, `to-be.png` cho luồng đồng bộ.
