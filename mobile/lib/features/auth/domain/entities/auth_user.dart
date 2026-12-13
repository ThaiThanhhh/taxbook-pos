import 'package:dt13_pos/core/utils/pii_mask.dart';

/// Chủ hộ đã đăng nhập. Dart thuần: không Flutter, không Dio.
final class AuthUser {
  const AuthUser({
    required this.id,
    required this.phone,
    required this.fullName,
    required this.householdSetupDone,
  });

  final String id;
  final String phone;
  final String fullName;

  /// `false` → router ép sang /onboarding (M-14).
  final bool householdSetupDone;

  AuthUser copyWith({String? fullName, bool? householdSetupDone}) => AuthUser(
    id: id,
    phone: phone,
    fullName: fullName ?? this.fullName,
    householdSetupDone: householdSetupDone ?? this.householdSetupDone,
  );

  @override
  bool operator ==(Object other) =>
      other is AuthUser &&
      other.id == id &&
      other.phone == phone &&
      other.fullName == fullName &&
      other.householdSetupDone == householdSetupDone;

  @override
  int get hashCode => Object.hash(id, phone, fullName, householdSetupDone);

  /// Chỉ in SĐT đã che; không in tên.
  @override
  String toString() =>
      'AuthUser(id: $id, phone: ${PiiMask.phone(phone)}, '
      'setupDone: $householdSetupDone)';
}
