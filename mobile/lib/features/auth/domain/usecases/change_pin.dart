import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Đổi mã PIN khi đang đăng nhập (Tùy chỉnh → Đổi mã PIN). Cần phiên đang
/// đăng nhập. Cả hai PIN chỉ đi qua hàm này, không được lưu hay log.
final class ChangePin {
  const ChangePin(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<void> call({
    required String currentPin,
    required String newPin,
  }) async {
    final current = await _store.read();
    if (current == null) throw const SessionExpired();
    await _repository.changePin(
      current,
      currentPin: currentPin,
      newPin: newPin,
    );
  }
}
