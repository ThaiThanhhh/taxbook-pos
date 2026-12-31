# Tái hiện Gate 3 TV-14 đến TV-19 trên PostgreSQL 16

Nguồn kỳ vọng là [CSV BA TV-01 đến TV-19](../../../docs/test-plan/tax-test-vectors.csv)
tại BA `40f3f69`. Blob CSV `658ab632b414d962f827c78a19c2a32141f0e231`
khớp fixture Backend. Luồng thử dùng Backend sau #92 trên main `9e05443`,
tham số `2026.3-draft`, `DRAFT_UNVERIFIED` và `official=false`.

## Chạy lại

Dùng PowerShell từ root của nhánh `docs/hoai-bao-post-92-handoff`. Cần
Node theo workflow Backend và PostgreSQL 16 test riêng tên
`taxbook_sales_test`. Ví dụ dưới đây tạo container mới trên loopback, có
tên ngẫu nhiên và không gắn volume hiện có. Nếu đã có cụm QA riêng được
chuẩn bị bằng đủ 29 bước Sales CI, dùng DSN của cụm đó ở phần chạy script.

```powershell
$qaContainer = 'taxbook-qa-tv-' + [guid]::NewGuid().ToString('N')
$qaPassword = [guid]::NewGuid().ToString('N')
$qaPort = 55446
docker run -d --name $qaContainer -p "127.0.0.1:${qaPort}:5432" -e POSTGRES_USER=qa -e "POSTGRES_PASSWORD=$qaPassword" -e POSTGRES_DB=taxbook_sales_test postgres:16
if ($LASTEXITCODE -ne 0) { throw 'Không tạo được PostgreSQL test' }
$qaReady = $false
for ($attempt = 0; $attempt -lt 30; $attempt++) {
    docker exec $qaContainer pg_isready -h 127.0.0.1 -U qa -d taxbook_sales_test
    if ($LASTEXITCODE -eq 0) { $qaReady = $true; break }
    Start-Sleep -Seconds 1
}
if (!$qaReady) { throw 'PostgreSQL test chưa sẵn sàng' }
$ciDefinition = (git show '9e05443:.github/workflows/backend-sales.yml') -join "`n"
$migrationList = [regex]::Match($ciDefinition, '(?s)files=\((.*?)\)').Groups[1].Value
$sqlFiles = $migrationList.Trim() -split '\s+'
if ($sqlFiles.Count -ne 29) { throw 'Thiếu chuỗi 29 SQL của Sales CI' }
foreach ($sqlFile in $sqlFiles) {
    docker cp "backend/$sqlFile" "${qaContainer}:/tmp/qa-migration.sql"
    if ($LASTEXITCODE -ne 0) { throw "Copy migration thất bại: $sqlFile" }
    docker exec $qaContainer psql -U qa -d taxbook_sales_test -v ON_ERROR_STOP=1 -f /tmp/qa-migration.sql
    if ($LASTEXITCODE -ne 0) { throw "Migration thất bại: $sqlFile" }
}
$env:QA_TAX_DATABASE_URL = "postgresql://qa:${qaPassword}@127.0.0.1:${qaPort}/taxbook_sales_test"
Push-Location backend
try {
    npm ci
    if ($LASTEXITCODE -ne 0) { throw 'npm ci thất bại' }
    npm run build
    if ($LASTEXITCODE -ne 0) { throw 'Backend build thất bại' }
    node scripts/qa-ba-tax-vectors.cjs --isolated-test-db
    if ($LASTEXITCODE -ne 0) { throw 'Regression BA thất bại' }
} finally {
    Pop-Location
}
```

Script tạo hộ riêng mỗi lượt, tự mở NestJS trên cổng loopback động, giữ
guard và in ID household/kỳ/snapshot của các ca tự dựng. Các hộ TV-16/17
có tiền tố `tv17-` trong harness gốc. Script giữ dữ liệu QA trong cụm để
đối chiếu lại và không gửi SMS. Dừng container do chính lệnh trên tạo
bằng `docker stop $qaContainer` sau khi kiểm tra.

## Chỉ chạy TV-16 và TV-17 qua Sales HTTP

Từ `backend/`, dùng PostgreSQL 16 sandbox với 29 SQL đã áp dụng như trên.
Lệnh gọi đúng test mà Bảo đã chạy để nghiệm thu TV-16/17. Hai vector
được kiểm trong một ca Jest để Q4 đọc được kết quả Q3 đã xác nhận.

```powershell
$env:DATABASE_URL = $env:QA_TAX_DATABASE_URL
if (!$env:DATABASE_URL) { throw 'Cần DSN PostgreSQL 16 sandbox riêng' }
node --experimental-vm-modules node_modules/jest/bin/jest.js --runInBand --runTestsByPath src/modules/tax/ba-review.integration.spec.ts --testNamePattern 'TV-16/17.*2026.3-draft'
```

Fixture dùng một household mới tiền tố `tv17-`, múi giờ
`Asia/Ho_Chi_Minh`. Test đăng ký bộ tham số bằng
`POST /admin/tax-param-sets`, tạo kỳ bằng `POST /tax/periods`. Hai sản
phẩm tạo qua `POST /products` có `unit=item`, `product_version=1` lúc
bán, gồm GOODS với `price_vnd=300000000` và SERVICE với
`price_vnd=100000000`.

| Kỳ | Ngày gửi `client_created_at` | Doanh thu GOODS / SERVICE | GTGT / TNCN đã khai trước kỳ |
|---|---|---:|---:|
| Q1 01/01–31/03 | `2026-01-15T04:00:00Z` | 300.000.000 / 100.000.000 | 0 / 0 |
| Q2 01/04–30/06 | `2026-04-15T04:00:00Z` | 300.000.000 / 100.000.000 | 0 / 0 |
| TV-16 Q3 01/07–30/09 | `2026-07-15T04:00:00Z` | 300.000.000 / 100.000.000 | 0 / 0 |
| TV-17 Q4 01/10–31/12 | `2026-10-15T04:00:00Z` | 300.000.000 / 100.000.000 | 8.000.000 / 1.000.000 |

Chi phí hợp lệ là 0 ở cả bốn quý. Đây là cấu trúc payload
`POST /sync/sales` sau khi thay UUID và ID sản phẩm bằng giá trị trả về
từ fixture. Mỗi đơn có hai dòng hàng và một dòng thanh toán.

```json
{
  "device_id": "<UUID thiết bị>",
  "sales": [{
    "posting_version": 2,
    "client_op_id": "<UUID đơn mới>",
    "local_seq": 1,
    "client_created_at": "2026-07-15T04:00:00Z",
    "items": [
      {"product_id": "<ID GOODS>", "product_version": 1, "qty": 1, "unit_price_vnd": 300000000},
      {"product_id": "<ID SERVICE>", "product_version": 1, "qty": 1, "unit_price_vnd": 100000000}
    ],
    "payments": [{"method": "CASH", "amount_vnd": 400000000}]
  }]
}
```

1. Ghi Sales Q1, Q2, Q3 và kiểm mỗi đơn trả `SYNCED`. Fixture cố định giờ
   nhận đơn sau một phút để đi qua đúng luồng kiểm tra thời gian và ghi Ledger.
2. Gọi `POST /tax/demo/periods/{q3}/calculate` với
   `{"pit_method":"RATIO"}` và UUID `Idempotency-Key`. Backend tự đọc
   Ledger và dựng snapshot. Doanh thu riêng Q3 là 400.000.000, lũy kế là
   1.200.000.000.
3. Gọi `POST /tax/demo/periods/{q3}/confirm` với
   `{"pit_method":"RATIO","source_revision":"<revision từ preview Q3>"}`.
   Đọc lại Q3 bằng `GET /tax/periods/{q3}`. GTGT 8.000.000, TNCN
   1.000.000, `DEMO_CONFIRMED`, `official=false`.
4. Ghi Sales Q4 rồi chạy `calculate` cho Q4 với body chỉ có
   `pit_method`. Kết quả GTGT kỳ 8.000.000, TNCN phải nộp 2.000.000,
   GTGT lũy kế 16.000.000. Đọc lại Q3 và thử lại key confirm cũ, kết quả
   Q3 giữ nguyên. Test này dừng ở preview Q4.

Nếu gọi đường ADMIN với `calculation_input`, doanh thu riêng Q4 phải
khớp snapshot 400.000.000. Phần YTD trước Q4 là 1.200.000.000, gồm
900.000.000 GOODS và 300.000.000 SERVICE. Dùng section
[SNAPSHOT_INPUT_MISMATCH](#snapshot_input_mismatch) để kiểm riêng
snapshot và revision nếu nhận 409.

## Dữ liệu và thứ tự kiểm

Tất cả số dưới đây dùng VND. GOODS là `GOODS_DISTRIBUTION`, SERVICE là
`SERVICE`. Các ca TV-14/15/18/19 ghi doanh thu qua LedgerService vào
15/12/2026, tạo chi phí qua HTTP `/expenses` cùng ngày, dùng chuyển khoản,
hóa đơn và mã ngành. Tạo kỳ Q4 từ 01/10 đến 31/12 sau khi ghi sổ. Số GTGT
và TNCN đã khai trước kỳ đều bằng 0 cho bốn ca này.

| Ca | Doanh thu GOODS / SERVICE | Chi phí hợp lệ GOODS / SERVICE | GTGT | TNCN tỷ lệ | TNCN thu nhập |
|---|---:|---:|---:|---:|---:|
| TV-14 | 600.000.000 / 900.000.000 | 800.000.000 / 300.000.000 | 51.000.000 | 2.500.000 | 60.000.000 |
| TV-15 | 1.000.000.333 / 0 | 0 / 0 | 10.000.003 | 1 | 150.000.049 |
| TV-18 | 600.000.000 / 900.000.000 | 400.000.000 / 1.000.000.000 | 51.000.000 | 2.500.000 | 15.000.000 |
| TV-19 | 600.000.000 / 900.000.000 | 500.000.000 / 1.100.000.000 | 51.000.000 | 2.500.000 | 0 |

1. Đăng ký fixture tham số sandbox. Ghi Sales/Ledger và chi phí, sau đó tạo
   kỳ để Backend ghim tham số. Với ca Sales có nhiều quý, harness tạo kỳ
   trước rồi ghi Sales và chỉ tính khi Ledger đã có dữ liệu của kỳ.
2. ADMIN tạo snapshot bằng `POST /tax/demo/periods/{id}/snapshot`. Kiểm
   `totals.revenue_vnd`, `totals.expense_vnd` và mã kỳ. OWNER gọi
   `POST /tax/demo/periods/{id}/calculate` với `{"pit_method":"RATIO"}`
   hoặc `INCOME` và UUID `Idempotency-Key`. Backend tự đọc Ledger.
3. ACCOUNTANT gọi `POST /tax/demo/periods/{id}/confirm`, gửi cùng
   `pit_method` và `source_revision` từ preview. Retry cùng payload dùng
   lại key. Đọc `GET /tax/periods/{id}` và ADMIN đọc
   `GET /tax/demo/snapshots/{snapshot_id}`. Bốn ca trong script preview cả
   hai phương pháp, rồi xác nhận **một lần theo INCOME** trên mỗi hộ.

TV-16/17 dùng test có sẵn
[`ba-review.integration.spec.ts`](../../src/modules/tax/ba-review.integration.spec.ts).
Nó gọi Sales Sync HTTP thật với Posting v2, ghim đồng hồ nhận riêng của
fixture vào 15/01, 15/04, 15/07 và 15/10/2026 để mô phỏng bán đúng ngày.
Mỗi quý bán 300.000.000 GOODS và 100.000.000 SERVICE, trả tiền mặt
400.000.000, chi phí 0. Q1 và Q2 tính thuế 0. Q3 có lũy kế
1.200.000.000, đã khai trước Q3 bằng 0. Xác nhận Q3 với GTGT 8.000.000 và
TNCN 1.000.000 rồi mới ghi Sale Q4 và đọc lại Q3 đã khóa. Q4 có lũy kế
1.600.000.000, đọc số đã khai từ Q3, preview GTGT 8.000.000 và TNCN
2.000.000. GTGT lũy kế Q4 là 16.000.000. Test gốc xác nhận và đọc lại
Q3, tính nháp Q4.

## SNAPSHOT_INPUT_MISMATCH

Payload ADMIN dùng `snapshot_id`, `parameter_id` và
`calculation_input`. `as_of` phải là ngày kết thúc kỳ, snapshot phải
thuộc đúng hộ/kỳ và đúng bộ tham số. Tổng các sự kiện doanh thu trong
`period_revenue_events` sau điều chỉnh phải bằng
`snapshot.totals.revenue_vnd`. Ví dụ TV-17, tổng doanh thu **riêng Q4**
là 400.000.000. Phần lũy kế trước kỳ trong
`ytd_revenue_by_activity` là 900.000.000 GOODS và 300.000.000 SERVICE.
Số đã khai trước kỳ là GTGT 8.000.000 và TNCN 1.000.000. Đưa
1.600.000.000 vào doanh thu riêng Q4 sẽ làm sai đối chiếu.

Script kiểm chứng trên TV-14 rằng bỏ một dòng doanh thu trả
`409 SNAPSHOT_INPUT_MISMATCH`; gửi lại đúng doanh thu snapshot trả 200.
Nếu Ledger đã thay đổi, tạo snapshot mới trước khi tính lại. Nếu cần
đối chiếu chênh lệch, ghi hộ/kỳ, snapshot ID, revision và tổng theo ngành.
Payload OWNER chỉ dùng `pit_method` để tránh nhập trùng dữ liệu Ledger.

Bằng chứng của Bảo trên PostgreSQL 16 riêng gồm **19/19 vector ở engine**,
**một regression Sales HTTP gộp TV-16/17** và **bốn ca Tax HTTP bổ sung
TV-14/15/18/19**. Hai đường dùng cùng fixture BA. Ca bổ sung tạo doanh
thu qua LedgerService và không được tính là kiểm thử Sales Sync HTTP.
