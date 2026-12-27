# Ledger benchmark evidence

Run `npm run benchmark:ledger` from `backend` with `TEST_DATABASE_URL` pointing to a
disposable PostgreSQL database whose name contains `test`. The harness refuses
`DATABASE_URL`, creates an isolated rehearsal schema, runs the rehearsal migration
plan, and removes only that schema in `finally`. CI runs it on PostgreSQL 16. The
benchmark is not a production capacity guarantee; record the CI run and host for every
reported measurement.

## CSV ground truth

The deterministic 1,000-row input contains:

- 600 unique exact date-and-amount matches, each with one correct ledger entry.
- 100 lines with the same amount as a ledger entry on a different date.
- 100 lines with a same-date ledger entry but a different amount.
- 100 exact date-and-amount cases with two candidate ledger entries; the correct
  answer is known, but a safe unique-candidate suggestion must abstain.
- 100 statement-only extras and 50 ledger-only missing statements.

The script imports the CSV, reimports identical bytes, attempts a file with one bad
row and verifies that no rows were added. It reads all suggestions through actual
`BankService.list` keyset pages. Precision is correct suggestions divided by all
suggestions. `recall_unique_unambiguous` uses the 600 unique positives;
`recall_including_ambiguous` uses all 700 known positive transaction pairs. It also
reports false suggestions, ambiguous abstentions, page count and import latency.
Neither recall value is claimed as the BA's ≥80% acceptance metric: BA has not defined
that metric's denominator or how ambiguous transactions count. The API reports
`auto_matched: 0`; every suggestion still requires explicit user confirmation, and
the benchmark asserts no rows were confirmed by import.

## Ledger scale

For separate household IDs, the harness seeds 1,000, 10,000 and 100,000 ledger rows
inside the owned schema. It measures p50/p95 of first-page `LedgerService.list`,
`LedgerSummaryService.range`, and `TaxPeriodService.prepareSnapshot`; page size is 50
and each measurement warms up once before 20 samples (snapshot uses 10). It records
`EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)` for the first-page query, including plan node,
execution/planning time and shared blocks. These timings describe one GitHub Actions
PostgreSQL 16 run; compare like-for-like environments before proposing indexes.

## V4 recorded run

GitHub Actions run [`50691415560`](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50691415560)
completed successfully on PostgreSQL 16.16, commit `caadd132f6913cc07bcb8db7fb0522597c603de4`.
Measurements came from one shared GitHub Actions runner and are a comparison baseline,
not a service-level objective or production capacity claim.

| Ledger rows | List p50 / p95 / p99 (ms) | Aggregate p50 / p95 / p99 (ms) | Snapshot p50 / p95 / p99 (ms) | EXPLAIN current page query |
| ---: | ---: | ---: | ---: | --- |
| 1,000 | 1.01 / 1.60 / 2.51 | 0.55 / 0.59 / 0.63 | 1.68 / 2.75 / 2.75 | 0.612 ms; bitmap heap scan and sort |
| 10,000 | 5.06 / 5.50 / 6.13 | 2.21 / 2.32 / 2.49 | 3.38 / 5.34 / 5.34 | 5.127 ms; bitmap heap scan and sort |
| 50,000 | 16.66 / 16.92 / 17.13 | 12.67 / 12.74 / 12.76 | 13.89 / 14.00 / 14.00 | 19.703 ms; parallel sequential scan and gather merge |
| 100,000 | 25.58 / 25.79 / 26.39 | 13.82 / 14.12 / 14.16 | 17.62 / 24.17 / 24.17 | 28.108 ms; parallel sequential scan and gather merge |

Each listed operation used 20 samples except snapshot, which used 10. With these small
sample counts, p99 is the observed maximum and should not be treated as a production
tail-latency estimate. `EXPLAIN (ANALYZE, BUFFERS)` showed 27 shared-hit blocks at
1,000 rows, 236 at 10,000, and 2,634 at both 50,000 and 100,000. The last two plans
scan and sort a large candidate set for a page of 51 rows. The simplified predicate
query had the same broad plan and nearly identical query time, so removing optional
predicates alone is not supported as an optimization. A household/date/id index can
be evaluated separately after measuring write cost and confirming production query
shape; no index or schema change is included here.

### CSV sizes and correctness

| CSV rows | First import (ms) | First import rows/s | Retry p50 / p95 / p99 (ms) | Suggestions | Precision | Recall unique / including ambiguous |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 22.72 | 4,401.03 | 14.93 / 20.49 / 20.71 | 60 | 100% | 100% / 85.71% |
| 500 | 63.55 | 7,868.42 | 46.67 / 55.37 / 56.75 | 300 | 100% | 100% / 85.71% |
| 1,000 | 143.80 | 6,953.86 | 98.61 / 112.43 / 112.88 | 600 | 100% | 100% / 85.71% |
| 5,000 | 559.84 | 8,931.13 | 463.25 / 531.27 / 552.52 | 3,000 | 100% | 100% / 85.71% |

Coverage uses suggested statement lines / all statement lines. In this fixture it is
60% for each size (60/100, 300/500, 600/1,000, and 3,000/5,000). Coverage over
non-ambiguous statement rows is 66.67% because that denominator also includes the
known same-date/different-amount, same-amount/different-date, and statement-only rows.
All ambiguous rows were abstained (100% ambiguity abstention). The recall that counts
ambiguous rows as positives is shown only as a conservative diagnostic; it is not the
primary acceptance metric because the BA has not defined how ambiguity is scored.

Across each dataset, all suggestions were correct, with zero false suggestions, zero
automatic matches, and zero confirmed matches after import. Ambiguous exact rows were
abstained; same-amount/wrong-date, same-date/wrong-amount, extras and missing ledger
lines were part of the ground truth. Reimporting identical bytes added zero rows; an
invalid-row file was rejected without partial insertion. These precision/recall values
do not settle BA's ≥80% acceptance definition because the denominator and treatment of
ambiguous cases remain unapproved.

The Node benchmark runner reported 3,203.924 ms user CPU, 1,562.707 ms system CPU and
146.12 MiB peak RSS for the full run. PostgreSQL service CPU/RAM were not exposed by
this Actions harness and are not inferred from Node metrics.
## Kết quả UAT-09 từ bộ QA có đáp án

BA xác nhận ngưỡng ≥80% dùng tỷ lệ đề xuất đúng trước khi người dùng chốt, chia cho toàn bộ dòng mẫu kể cả nhiễu, với 0 đề xuất sai. UAT-09 **PASS trên bộ QA**. Bộ gốc có ngày sao kê trùng ngày bán.

| PostgreSQL, cùng bộ đáp án | Đề xuất đúng | Tỷ lệ toàn bộ | Đề xuất sai | Thủ công | Tự chốt |
| --- | ---: | ---: | ---: | ---: | ---: |
| Bộ gốc, trước và sau | 7.919 | 95,25% | 0 | 395 | 0 |
| Dời 1.663 dòng sang ngày sau, matcher `9827c78` | 6.340 | 76,26% | 0 | 1.974 | 0 |
| Cùng phép dời, matcher mới | 7.919 | 95,25% | 0 | 395 | 0 |

Chạy lại bằng tùy chọn `--shift-one-day` ở cuối lệnh benchmark. Runner dời mỗi dòng thứ năm trong bản chạy thử, giữ nguyên file nguồn và đáp án. Khi không có REF, ngày lệch chỉ được xét cho bút toán thanh toán đơn bán đã ghi sổ. Hai phiếu có cùng số tiền trong cửa sổ hoặc hai dòng cùng cạnh tranh một phiếu thì hệ thống không đề xuất. Bộ stress cũ vẫn giữ nhãn và kiểm tra đề xuất sai bằng 0.

Workbook `tests/Test_case_DT13_QA.xlsx` tại `5d7aabe` ghi TC-LED-004 dùng `sao_ke.csv`, kèm số lượng 8.314 dòng và khoảng 5% nhiễu. Nhánh `tan-tai/seed-data` tại `9bc532c625203db13e8a6a4fc18e2751011bdaa4` có generator với seed 2026, xuất chính xác số dòng nêu trong workbook và cột đáp án `giao_dich_id_khop`. Không tìm thấy bộ BA riêng trong các nhánh đã fetch. Dữ liệu QA này khác benchmark stress bên dưới.

Theo US-13, mẫu số là toàn bộ dòng mẫu, kể cả nhiễu. Tỷ lệ đề xuất đúng là `số dòng có suggested_ledger_id đúng với đáp án / tổng số dòng mẫu`. Precision dùng số đề xuất làm mẫu số. Recall dùng số dòng có cặp trong đáp án làm mẫu số. Đếm dòng tự chốt riêng vì UC-11 mô tả thao tác chốt hoặc bỏ khớp của người dùng.

| Bộ dữ liệu | Dòng | Đề xuất đúng | Đề xuất sai | Cần xử lý thủ công | Precision | Recall | Đúng / mọi dòng | Tự chốt |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Seed QA, 50 hộ, 20.000 giao dịch | 8.314 | 7.919 | 0 | 395 | 100% | 100% | 95,25% | 0 |
| Stress tổng hợp, cỡ 5.000 dòng | 5.000 | 3.000 | 0 | 2.000 | 100% | 85,71% tính cả mơ hồ | 60% | 0 |

Lần chạy QA dùng tất cả dòng nguồn, giữ nguyên số tiền và nội dung, nhóm theo hộ và chuyển ngày UTC sang `Asia/Ho_Chi_Minh` theo ngày ghi sổ. Runner chỉ đưa ba cột CSV hợp đồng vào `BankService`, rồi chấm riêng bằng cột đáp án. SHA-256 của `sao_ke.csv` là `8454c6ddef24450b3eecf106bb09b576077875c5a3016ef2b03ce2f78ad2dae0`. Tái tạo output bằng `tools/seed/sinh_du_lieu.py` ở commit QA nêu trên. Sau khi build Backend, chạy `node dist/rehearsal/bank-qa-benchmark.js <thu-muc-out>` trong `backend` với `TEST_DATABASE_URL` trỏ database test.

Matcher vẫn đòi một cặp duy nhất theo hộ và số tiền có dấu. Khi sao kê có đúng một `REF:<UUID>` khớp chính xác `ledger_entry.ref_id`, có thể gợi ý trong phạm vi lệch tối đa một ngày. Khi không có tín hiệu này, ngày phải trùng. REF sai hoặc mơ hồ, nhiều ứng viên, nhiều dòng tranh cùng bút toán và bút toán đã khớp đều được kiểm tra. Nội dung chuyển khoản giống nhau và mã `TXN` chưa có nguồn tương ứng trong Ledger không dùng để phá hòa. Regression riêng bao phủ split payment, refund, reversal, phân trang, retry và cách ly hộ.
