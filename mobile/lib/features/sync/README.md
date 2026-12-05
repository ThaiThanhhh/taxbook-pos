Offline sync — Gia Bảo

Hàng đợi đồng bộ, retry, idempotency và xử lý xung đột.

## F11 – OutboxWorker (chưa nối vào app)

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
`failed_permanent` không bao giờ được gửi lại. Chưa có: remote Dio thật,
tự chạy khi mở app, theo dõi mạng.
