import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

/// Fake opt-in cho dev, không gọi mạng. Chống trùng chỉ trong phiên app.
final class FakeSyncRemote implements SyncRemote {
  final _seenKeys = <String>{};

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async =>
      SyncAck(statusCode: _seenKeys.add(idempotencyKey) ? 201 : 200);
}
