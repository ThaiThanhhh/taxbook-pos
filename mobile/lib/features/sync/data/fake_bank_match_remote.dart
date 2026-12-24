import 'package:dt13_pos/features/sync/domain/bank_match_remote.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

/// Fake opt-in cho dev; không gọi mạng. Chống trùng key trong phiên app.
final class FakeBankMatchRemote implements BankMatchRemote {
  final _seenKeys = <String>{};

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async =>
      SyncAck(statusCode: _seenKeys.add(idempotencyKey) ? 201 : 200);
}
