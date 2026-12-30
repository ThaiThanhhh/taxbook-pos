# Bàn giao QA Ledger, Tax và Reports

Bản tái hiện hiện hành là [TV-14 đến TV-19 trên PostgreSQL 16](QA_BA_TAX_VECTORS_2026_3.md).
Dùng CSV BA 19 vector tại `40f3f69` / `2026.3-draft`. #92 đã merge
tại `7fdf0d3`; review phần bàn giao này trên #110. Các lệnh và số liệu
`2026.2-draft` bên dưới lưu bằng chứng lịch sử.

Checkpoint QA trước là `4b71f0e`. Backend cần nghiệm thu ở `c05f5d0eddfe6cf9478989e3a98f2bb3790e8724`. Commit bàn giao chỉ bổ sung runner và tài liệu. Bộ #104 tại `da477eb7750d78157e6fafbcaa3412d3d1ac2137` có 7 ca và nhánh #92 đã có bản tích hợp chạy theo challenge OTP.

## Chạy trên Windows

Cần Git, PowerShell 7, Node.js 24, npm, Python 3 và PostgreSQL 16 hoặc 17. Đổi `-PgBin` theo nơi cài PostgreSQL. Cổng mặc định là 55492 và có thể đổi bằng `-Port`.

```powershell
git clone https://github.com/ThaiThanhhh/taxbook-pos.git taxbook-pos-qa
Set-Location taxbook-pos-qa
git fetch origin pull/92/head
git switch --detach FETCH_HEAD
git rev-parse HEAD
pwsh -NoProfile -File backend/test/qa-handoff.ps1 -PgBin 'C:/Program Files/PostgreSQL/17/bin'
```

Runner tạo cụm PostgreSQL chỉ nghe trên loopback, phục vụ dữ liệu giả trong thư mục tạm và dừng PostgreSQL khi kết thúc. Nó tạo hai hộ, dùng verifier cục bộ cho hai proof sinh trong tiến trình QA, chạy API NestJS và nhận JWT thật từ Backend. Các bước kiểm tra challenge, số điện thoại, độ mới, PIN, refresh, guard và cách ly hộ vẫn chạy. Không cần Firebase token thật hoặc SMS. JWT secret tạo trong tiến trình, không cần sao chép thông tin đăng nhập. Kiểm thử Firebase thật cần một Firebase test project và proof mới của số test. Bài đó kiểm lớp tích hợp nhà cung cấp riêng.

`QA output directory` chứa log PostgreSQL, fixture và hai file JSON chấm điểm. Với CI hoặc workspace đã cài đúng dependencies, dùng thêm `-SkipInstall`.

## Nâng cấp bản sao database QA cũ

Ưu tiên dùng cụm mới theo lệnh trên. Khi cần bảo toàn fixture ở checkpoint cũ, sao lưu bằng `pg_dump -Fc` và phục hồi vào cụm QA riêng với tên `taxbook_sales_test`. Đối chiếu trạng thái schema trước khi chạy `psql -v ON_ERROR_STOP=1 -f <file>`. Với đúng schema Sales CI của `4b71f0e`, áp dụng lần lượt các file sau nếu chúng chưa được cài.

1. `backend/migrations/026_sales_accounting_six_sectors.sql`
2. `backend/migrations/proposals/tax-demo-confirmation.sql`. Phụ thuộc `tax-draft-snapshot.sql` và `snapshot-list-index.sql` đã có trong checkpoint CI cũ.
3. `backend/migrations/027_tax_declaration_inputs.sql`

Migration 026 bổ sung cấu hình còn thiếu. Migration 027 bổ sung cột chứng từ và các bảng audit, kỳ khai lịch sử. Khi không chắc bản cũ đã cài proposal nào, dùng cụm mới. Runner #104 cần database vừa migrate và chưa có tài khoản để tạo fixture ổn định.

## Tạo fixture UAT-09 riêng

```powershell
$seed = Join-Path ([IO.Path]::GetTempPath()) ('taxbook-seed-' + [guid]::NewGuid().ToString('N'))
git worktree add --detach $seed 9bc532c625203db13e8a6a4fc18e2751011bdaa4
python (Join-Path $seed 'tools/seed/sinh_du_lieu.py')
$fixture = Join-Path $seed 'tools/seed/out'
Get-FileHash -Algorithm SHA256 (Join-Path $fixture 'sao_ke.csv'), (Join-Path $fixture 'giao_dich.csv')
```

- `sao_ke.csv` SHA-256 `8454c6ddef24450b3eecf106bb09b576077875c5a3016ef2b03ce2f78ad2dae0`.
- `giao_dich.csv` SHA-256 `dea6ee0e528cab52eb2c76e27b5b05404ceb99432004199b0ba9b8a0718b2f94`.

Để chạy thủ công với PostgreSQL QA đang bật, đặt `TEST_DATABASE_URL` trỏ vào database dùng một lần có thành phần tên `test`. Runner benchmark tạo schema riêng trong database đó.

```powershell
Set-Location backend
npm run build
node dist/rehearsal/bank-qa-benchmark.js $fixture
node dist/rehearsal/bank-qa-benchmark.js $fixture --shift-one-day
```

BA chấm số đề xuất đúng trước xác nhận chia toàn bộ dòng sao kê, kể cả nhiễu. Đạt từ 80% với 0 đề xuất sai. Xác nhận vẫn là thao tác người dùng. Bản dời ngày giữ nguyên đáp án và dời 1.663 dòng sang ngày sau ở lúc import. Trình chấm đọc đáp án sau khi thu đề xuất.

## Kết quả Bảo tái hiện với PostgreSQL 17 (lịch sử)

Các kết quả dưới đây do Lê Hoài Bảo chạy tại Backend `c05f5d0` với
nguồn BA `b56116e` và tham số `2026.2-draft`. Kết quả hiện hành và phần
do Tấn Tài tự chạy nằm trong [báo cáo kiểm thử](FINAL_TEST_REPORT.md#bằng-chứng-qa-và-backend-khi-review-110).
Bộ hiện hành có 19 vector tại BA `40f3f69` với tham số `2026.3-draft`.

| Bộ kiểm tra | Kết quả |
| --- | --- |
| #104, NestJS với verifier test | 7 pass, 0 fail, 0 skip |
| Idempotency và pagination, gồm đơn QR | 8 pass, 0 fail, 0 skip |
| HTTP regression Tax và Pull Sync | 8 pass, 0 fail, 0 skip |
| Tax Engine và Reports, gồm 17 vector BA | 48 pass, 0 fail, 0 skip |
| Migration rehearsal | 3 pass, 0 fail, 0 skip |
| UAT-09 gốc và bản dời 1.663 dòng | Mỗi lượt 7.919/8.314 đề xuất đúng (95,25%), 0 sai, 395 thủ công, 0 tự chốt |

Theo cấu hình lịch sử trên, TV-17 qua API trả Q3 GTGT 24.000.000 VND và TNCN 1.750.000 VND. Q4 trả GTGT 8.000.000 VND và TNCN 3.500.000 VND. Q3 đã chốt sandbox giữ nguyên sau khi ghi Ledger Q4.

## Phạm vi xác nhận lại

- Chạy #104 và ca idempotency `test_b3_bank_match_gui_lai_va_doi_noi_dung` trên fixture có sản phẩm `p-001`, tồn kho và cấu hình hộ. Ca QR ấn định ngày tạo đơn là 19/11/2026. Khi chạy theo đồng hồ hiện tại, Backend đưa đơn vào `PENDING_REVIEW` với lý do `CROSS_DAY` và ca test skip vì chưa có doanh thu. Runner đặt giờ nhận của riêng fixture đó cùng ngày trong tiến trình test, rồi gọi chính bộ phân loại và luồng posting thật.
- Đối chiếu hai JSON UAT-09, TV-17 đến Q4, kết quả Q3 đã chốt, chứng từ chi phí, khai lịch sử, vai trò OWNER/ACCOUNTANT và `TAX_POLICY_UNAPPROVED`.
- Kiểm lại pull Sync khi ghi đồng thời, mốc đồng bộ, ngừng kinh doanh sản phẩm và cách ly hộ. Bộ hiện tại bao phủ các trường hợp này.
- Giữ bằng chứng QA cũ cho đo 100 đơn trong 10,994 giây và các ca Error Envelope, Ledger và pagination đã đạt ở `4b71f0e`. Runner tập trung vào phần bổ sung và ca cần tái hiện.
- Tại checkpoint lịch sử này, UAT-10 đạt tạm theo 17 vector BA. Hiện dùng bộ 19 vector Gate 3 cho phạm vi đồ án. Thuế chính thức vẫn khóa.
