Offline sync — Gia Bảo

Hàng đợi đồng bộ, retry, idempotency và xử lý xung đột.

## F11 – OutboxWorker

- `domain/` Dart thuần, không Flutter/drift/Dio, không import feature khác.
  - `sync_remote.dart` — `SyncRemote.send(payload, idempotencyKey)` → `SyncAck`
    (statusCode, retryable, orderId?). Lỗi truyền: `SyncTransportException`.
  - `outbox_store.dart` — cổng đọc/ghi bảng `outbox`.
  - `backoff.dart` — `baseBackoff`: 2s, 4s, 8s… từ attempt 9 là 300s; jitter
    0..999 ms từ `Random` tiêm vào.
  - `outbox_worker.dart` — `OutboxWorker.run()`.
- `data/drift_outbox_store.dart` — `OutboxStore` trên drift, chỉ sửa `outbox`.

Một lượt `run()`:

1. Lượt trước chưa xong → trả `skipped`, không gửi.
2. `sending` có `updated_at` cũ hơn 2 phút → `pending`.
3. `failed_retryable` đã tới `next_attempt_at` → `pending`.
4. Lấy tối đa 50 `pending` theo `created_at`, rồi `id`.
5. Từng mục: `pending → sending → done | failed_retryable | failed_permanent`.
   200/201 → done; 422 hoặc `retryable: false` → failed_permanent; hết giờ,
   mất mạng, 5xx → failed_retryable kèm `next_attempt_at`.

Gửi lại luôn dùng đúng `payload_json` và `idempotency_key` đã lưu.
`failed_permanent` không bao giờ được gửi lại.

## F12 – gắn worker vào đời sống app (không workmanager)

- `domain/sync_coordinator.dart` – gọi `OutboxWorker.run()` khi: mạng
  `false → true`, app resume, SaveOrder lưu xong (qua `core/ports/sync_trigger.dart`).
  Đang có lượt thì chỉ hẹn thêm một lượt, không chạy song song; mutex F11 vẫn giữ.
- `start()` và `onResume()` đưa `sending` cũ hơn 2 phút về `pending`
  trước khi gửi, dùng `clockProvider`.
- `presentation/sync_lifecycle_host.dart` – bọc `MaterialApp.builder`.
- Banner màn bán đọc `core/db/outbox_summary_provider.dart` và
  `core/network/network_status_provider.dart`.
- Bank statement match/unmatch uses a separate `bank_match_outbox` table in the
  account-scoped SQLite file. The exact request body and `Idempotency-Key` are
  persisted before it is reported as queued; the existing lifecycle coordinator
  replays it on startup, resume, or network recovery. A server 409/422 is kept
  as `CONFLICT` for review, while transport/5xx failures remain pending. This
  queue does not claim that a match is confirmed until the server responds.

## F13 – gửi từng đơn

- PR này chạy **fake ở dev** (`ENABLE_FAKE_SYNC=true`), chưa nối mock P2.
  Fake không gọi mạng; chỉ dùng dữ liệu thử, vì outbox đã `done` sẽ không gửi lại.
- Khi không dùng fake, `SyncRemoteDio` dùng `ApiClient` để POST lên
  `ORDERS_PATH` (`/v1/orders`) tính từ gốc của `API_BASE_URL`.
  Gửi nguyên JSON từ SaveOrder và lấy `Idempotency-Key` từ outbox.
  Đây là payload tạm; chưa đối chiếu `OrderCreate` của hợp đồng thật.
- Body không đọc được → `UNPARSEABLE`, thử lại bằng cùng key, kể cả khi
  mã HTTP là 200/201. Prod kiểm tra URL trước khi dựng app.
