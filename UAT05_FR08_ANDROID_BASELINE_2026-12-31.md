# UAT-05 / FR-08 Android — pre-worker-stop baseline

Observed 2026-12-31 18:08:42 +07:00. Source checkout: `1e149e19d2b95f7c3a29588fe9aad29604658b0b`. Phase2 household QA: `2127ca29-f560-494a-8a3f-b926c64c06ea`. Read-only observations; no UAT-05 Android result yet.

## Runtime

- PostgreSQL Phase2 on host loopback 55435: healthy; no Vincent Store access.
- Backend: healthy, local `/api/v1/health` HTTP 200.
- AI/OCR: healthy, internal `/healthcheck` HTTP 200.
- Quick Tunnel: `https://omaha-classifieds-what-conflicts.trycloudflare.com/api/v1`, HTTPS health 200, TLS verification result 0.
- Invoice Worker: running; no restart/stop yet. Outbox has two `ISSUED` jobs and zero jobs with active lease or processing-like status at observation time. Recheck immediately before any stop because this is a point-in-time result.

## Database baseline

| Item | Read-only result |
|---|---|
| Sales | 2 `INVOICED`, total 245000 VND |
| Revenue Ledger | `REVENUE` book on 2026-12-31: 245000 VND |
| Outbox | 2 `ISSUED`; 0 actively claimed |
| Products | `cơm`: tracked stock 96; `cơm gà`: untracked stock; 2 products total |

The existing two issued sales are not FR-08 cancellation fixtures. Record the new Android sale ID, local order ID, product and stock baseline before cancellation, then compare Sales status, original/reversal Ledger rows, stock movement and invoice outbox after cancellation.

## APK configuration and gate

The old Phase2 Flutter local file points to emulator HTTP and lacks `ENABLE_BACKEND_CATALOG_READ`, `ENABLE_BACKEND_CATALOG_WRITE`, `ENABLE_BACKEND_SALES_SYNC`, and `PAUSE_OFFLINE_REPLAY`. This is **not proof of the installed APK defines**. ADB was unavailable on this machine and no build artifact was identified as Gia Bảo's installed APK. Main's sandbox catalog target currently rejects HTTPS tunnel. Android UAT must verify the actual APK's defines and server Sale ID mapping before creating a new fixture.

## Pending procedure — only after explicit worker-stop confirmation

1. Recheck worker and outbox active leases; stop **only** `taxbook-stage2-invoice-worker-1`, leaving PostgreSQL, Backend, AI and tunnel untouched.
2. Confirm worker stopped; have Gia Bảo create one new QA sale through Android with valid OWNER session, stable operation ID, and verify `SYNCED`, Outbox `PENDING`/attempts 0, no invoice. Do not use existing issued sales.
3. In Android, cancel once with a stable UUID Idempotency-Key; verify server `CANCELED`, outbox `SUPPRESSED`, Ledger reversal and eligible stock return. Retry same key and verify no duplicate effects. Do not attempt write calls outside agreed QA scope.
4. Recheck read-only state, restart **only** the same Invoice Worker container, confirm it is running/healthy enough to process subsequent jobs, and append actual UAT-05 outcome. If the worker cannot restart, report immediately.

## Worker-stop checkpoint — 2026-12-31 18:15:11 +07:00

Immediately before stopping the Worker, a read-only query found zero claimed/processing/active-lease invoice jobs. Baseline remained 2 INVOICED sales totaling 245000 VND, REVENUE Ledger 245000 VND on 2026-12-31, stock `cơm` 96 and `cơm gà` untracked, and two ISSUED Outbox jobs. At the user's explicit confirmation, only `taxbook-stage2-invoice-worker-1` was stopped; it exited 0. PostgreSQL, Backend, AI and Quick Tunnel remain up/healthy. Backend local and tunnel HTTPS health both returned 200; AI health returned 200. Worker restart is required after Android FR-08 verification.

Status: **READY for Android sale creation; Invoice Worker stopped**. Backend focused QA 8/8 PASS is historical and was not rerun here.

## Android FR-08 read-only reconciliation

Gia Bảo canceled QA sale `6fab6c74-83c0-4255-8efb-eb3e74a7dd95` on Android. PostgreSQL Phase2 read-only check: **PASS**. The original sale remains with status `CANCELED` and original amount 50000 VND; exactly one cancellation record exists. Its Outbox is `SUPPRESSED`, attempts 0, with zero Invoice rows. Original CASH and REVENUE entries are each +50000 VND; exactly one linked `SALE_REVERSAL` for each is -50000 VND on the same accounting date. Household REVENUE book total for 2026-12-31 is 245000 VND. Stock movements for this sale are one `SALE_OUT -1` (balance 95) and one `SALE_RETURN +1` (balance 96); current `cơm` balance is 96. No Full Refund row exists for this sale. No duplicate reversal or stock return was found. Invoice Worker remains stopped pending explicit restart.

## Handoff pause checkpoint — 2026-12-31

NFR/Tax reporting acceptance is paused at user request. UAT-05 Android FR-08 remains PASS by the read-only reconciliation below. Worker is running again. The acceptance worktree and serving stack remain at source `1e149e1`; latest fetched `origin/main` is `c94eb83a0d4b58dfb7c853239c785ffa741a3c61`. No new Backend Sales/Invoice or Mobile source changes appear in that diff.

## Worker restart checkpoint — 2026-12-31 18:22 +07:00

At the user's explicit request, only `taxbook-stage2-invoice-worker-1` was restarted. It is running and logged its normal startup message. Backend, AI and PostgreSQL remain healthy; local Backend, AI and HTTPS tunnel health each returned 200, with tunnel TLS verification result 0. Read-only recheck of sale `6fab6c74-83c0-4255-8efb-eb3e74a7dd95`: `CANCELED`; Outbox `SUPPRESSED`, attempts 0; zero Invoice; exactly two linked reversals totaling -100000 VND (one CASH -50000 and one REVENUE -50000); exactly one `SALE_RETURN +1`; household revenue for 2026-12-31 remains 245000 VND and `cơm` stock remains 96. No duplicate effects were observed for this sale. Household Sale count is now 4 rather than 3; another QA sale `8255eb02-fe92-4d54-8980-d38ec6286f2d` is `CANCELED`, so the 'no new transaction' condition does not strictly hold. No regression was rerun and no source changes were made.
