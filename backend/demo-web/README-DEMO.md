# Web Demo Ledger & Tax

Lê Hoài Bảo · 052205001004 · Demo cá nhân cho mentor Chung Zen.

## Khởi động trên Windows

Cần Node.js 22 trở lên, npm và PostgreSQL cài local có `initdb.exe`, `pg_ctl.exe`, `psql.exe`. Script dò thư mục cài mặc định. Nếu cài ở vị trí khác, đặt `DEMO_PG_BIN` tới thư mục `bin` trước khi chạy.

Nhấp đúp **START-DEMO.bat**, hoặc chạy từ thư mục này:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\START-DEMO.ps1
```

Mở [Web Demo](http://127.0.0.1:4317) nếu trình duyệt chưa tự mở. Chọn **Kịch bản tự động → Chạy toàn bộ demo** để tạo dữ liệu và chạy tất cả xác nhận. Để trình bày từng thao tác, chọn **Khôi phục dữ liệu demo** trước, rồi theo [kịch bản 5 phút](docs/DEMO-SCRIPT-5MIN.md).

| Script | Tác dụng |
| --- | --- |
| START-DEMO.ps1 | Chuẩn bị PostgreSQL riêng, cài dependencies, build NestJS, chạy Web Demo và mở trình duyệt. `-SkipInstall` dùng khi đã chạy npm ci, `-NoBrowser` dùng cho QA. |
| RESET-DEMO.ps1 | Thay schema đang trình bày bằng schema mới đã migration. Làm mới trình duyệt để thấy dữ liệu rỗng. |
| RUN-TESTS.ps1 | Build, lint, unit, PostgreSQL integration, migration rehearsal, demo CLI và production audit. Mỗi lần chạy dùng database ngẫu nhiên riêng và dọn khi kết thúc. |
| STOP-DEMO.ps1 | Yêu cầu server đóng phiên, dọn schema phiên rồi dừng instance PostgreSQL demo. |

Các script dùng cluster riêng dưới `%LOCALAPPDATA%\TaxBookMentorDemo`, cổng PostgreSQL 55439 và cổng Web 4317 trên loopback. Cluster PostgreSQL gốc trên máy có thể tiếp tục chạy. Tài khoản test và mã điều khiển được tạo riêng cho demo, lưu mã hóa bằng Windows DPAPI. Mỗi lần reset hoặc chạy tự động tạo schema mới ngẫu nhiên và dọn schema phiên trước. Demo CLI có vòng đời riêng.

Nếu cổng PostgreSQL mặc định không thể bind trên máy, có thể đặt `DEMO_PG_PORT` trước khi chạy script, ví dụ `$env:DEMO_PG_PORT='56439'`; mọi script demo đọc cùng giá trị này. Cổng phải từ 1024 đến 65535. Chỉ đổi cổng kết nối của cluster demo riêng, không sửa PostgreSQL service khác.

Có thể chạy thêm một bản Web Demo song song mà không dừng phiên đang mở bằng cách đặt `$env:DEMO_WEB_PORT='4318'` rồi chạy `START-DEMO.ps1 -SkipInstall`. Bản song song dùng schema demo riêng và file điều khiển riêng. Mục **Hộ kinh doanh** cho phép tạo hộ demo mới; hộ được lưu trong phiên hiện tại và xem sổ riêng. Khi reset hoặc dừng phiên đó, schema demo cùng hộ mới sẽ được dọn. Các thao tác fixture nghiệp vụ vẫn dành cho Hộ A/B.

Ví dụ với PostgreSQL demo đang dùng cổng 56439:

```powershell
$env:DEMO_PG_PORT='56439'
$env:DEMO_WEB_PORT='4318'
powershell -NoProfile -ExecutionPolicy Bypass -File .\START-DEMO.ps1 -SkipInstall
```

## Bằng chứng và trình bày

Trang **Snapshot kỳ thuế** cũng gọi Tax API sandbox thật: dùng parameter fixture chưa
được duyệt, tạo snapshot mới, xác nhận kỳ demo, rồi liệt kê cảnh báo ngưỡng và reminder.
Nút PDF/XLSX tải file do backend tạo. Tất cả đều `official=false`; không gửi thông báo.
Cluster local dùng đúng tên DB `taxbook_sales_test` theo guard của Tax sandbox.

Cảnh báo và lịch nhắc trên màn thuế đọc cấu hình BA v2 `2026.3-draft` từ
`tax/tax-params.2026.3-draft.json`, cộng doanh thu năm ròng của hộ từ Ledger. Demo hiển thị phiên bản,
khung doanh thu, hạn dự thảo, lịch nhắc 7/3/1 và lịch sử đổi trạng thái. Cấu hình còn
`DRAFT_UNVERIFIED`; ngày nghỉ chỉ được dùng nếu được truyền vào fixture cấu hình. Không gửi
thông báo thật và không coi hạn hiển thị là tư vấn pháp lý.

Trang **Doanh thu bán hàng** nhận giao dịch qua Ledger API backend. Chọn Tạp hóa Hoa Mai,
Quán cơm Bếp Nhà hoặc Tiệm sửa xe Minh Phát; giao dịch nhận đủ sáu mã ngành và chia tổng
tiền giữa tiền mặt/chuyển khoản. Màn thuế đọc danh mục ngành và ranh giới B0–B3 từ
`tax/tax-params.2026.3-draft.json` qua backend sau khi schema v2 được xác thực. Kết quả tính/confirm
trong demo vẫn dùng parameter fixture, chỉ để trình bày luồng sandbox; không phải phép tính
chính thức theo file BA, luôn `official=false`.
Hủy giao dịch tạo reversal toàn phần. Chọn **Hoàn tiền thử nghiệm** và nhập toàn bộ số tiền còn lại để hoàn toàn phần, hoặc nhập số nhỏ hơn để thử hoàn một phần qua Ledger adapter. Demo phân bổ CASH trước rồi QR transfer, ghi điều chỉnh âm theo ngành/phương thức và giữ dòng bán gốc. Backend tích hợp có API Full Refund của Sales ở chế độ payout sandbox; màn Web Demo dùng giao dịch fixture và đi qua Ledger adapter. Hoàn một phần chỉ dùng trong sandbox.

- [3 phút](docs/DEMO-SCRIPT-3MIN.md) · [5 phút](docs/DEMO-SCRIPT-5MIN.md) · [10 phút](docs/DEMO-SCRIPT-10MIN.md)
- [Câu hỏi mentor](docs/MENTOR-QA.md) · [Phạm vi và PR](docs/FUNCTIONAL-SCOPE.md)
- [Checklist nghiệm thu](docs/ACCEPTANCE-CHECKLIST.md) · [Kết quả test](docs/TEST-REPORT.md) · [Kiểm tra bảo mật](docs/SECURITY-REVIEW.md)

Phần tờ khai dự thảo tải PDF, XLSX và CSV từ endpoint backend sandbox. CSV dùng UTF-8 BOM và
được bảo vệ trước formula injection; mọi biểu mẫu chưa xác minh vẫn ghi `BẢN NHÁP`,
`official=false`. Việc tải không đồng nghĩa biểu mẫu pháp lý đã được duyệt.

Từ thư mục repository, tái chạy kiểm thử Chrome sau khi server sẵn sàng và các lệnh build đã hoàn tất. Nest build tạo lại dist, nơi Web Demo tải bài kiểm tra migration:

```powershell
npx --yes --package @playwright/cli playwright-cli -s=taxbook-qa open http://127.0.0.1:4317 --browser=chrome
npx --yes --package @playwright/cli playwright-cli -s=taxbook-qa run-code --filename backend/demo-web/browser-check.js
npx --yes --package @playwright/cli playwright-cli -s=taxbook-qa close
```

Kịch bản reset dữ liệu phiên, thử từng nút nghiệp vụ, rồi chạy tự động và giữ kết quả để trình bày. Snapshot chứa dữ liệu đầu vào **DRAFT**, với `official=false` và `tax_result=null`. Fake Sales và OCR nháp là fixture đầu vào. Phần xác nhận OCR thực thi nghiệp vụ Ledger; phần nhận dạng ảnh nằm ngoài demo này.

## Khi có sự cố

- **Không thấy PostgreSQL**. Kiểm tra cài đặt công cụ server và biến `DEMO_PG_BIN`.
- **Cổng 4317 hoặc 55439 bận**. Xác định tiến trình đang giữ cổng. Nếu là phiên demo, chạy STOP-DEMO rồi START-DEMO. Nếu là dịch vụ khác, giải phóng cổng bằng quy trình của dịch vụ đó.
- **Backend không sẵn sàng**. Xem `web.log`, `web-error.log` và `postgres.log` trong thư mục runtime. Nếu npm lỗi, chạy lại `npm ci` trong `backend`.
- **Thao tác báo 409**. Làm đúng thứ tự trong kịch bản, hoặc dùng **Chạy toàn bộ demo**. Thử kỳ đã khóa có 409 mong đợi ở API nội bộ.
- **Đang trình bày mà Web gặp lỗi**. Chạy `RUN-TESTS.ps1` để lấy bằng chứng CLI. Kết quả kiểm thử của lần chạy lỗi cần được ghi nhận riêng.


## Kiểm tra từng chức năng

Vào **Bảo mật và kiểm thử** rồi bấm từng nút **Chạy kiểm tra** để xem kết quả thực tế và tiến độ. Mỗi kiểm tra dùng schema tạm riêng, nên dữ liệu đang trình bày có thể tiếp tục sử dụng. Dùng **Kiểm tra cách ly dữ liệu** để chuẩn bị hộ B, sau đó chuyển hộ trên trang Sổ thu chi hoặc Snapshot. Nút **Chạy toàn bộ demo** chạy fixture chuẩn trên schema sạch; nút **Khôi phục dữ liệu demo** xóa dữ liệu phiên và đưa bảng nghiệm thu về 0/12.
