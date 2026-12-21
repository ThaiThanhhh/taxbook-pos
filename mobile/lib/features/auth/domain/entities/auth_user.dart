import 'package:dt13_pos/core/utils/pii_mask.dart';

/// Chủ hộ đã đăng nhập. Dart thuần: không Flutter, không Dio.
final class AuthUser {
  const AuthUser({
    required this.id,
    required this.phone,
    required this.fullName,
    required this.householdSetupDone,
    this.isOwner = true,
  });

  final String id;
  final String phone;
  final String fullName;

  /// `false` → router ép sang /onboarding (M-14).
  final bool householdSetupDone;

  /// Chủ hộ mới được khai báo/sửa thông tin hộ kinh doanh. Nhân viên thì
  /// dashboard ẩn tile "Khai báo hộ" và route `/business-setup` từ chối.
  /// Mặc định `true`: tài khoản hiện tại của app đều là chủ hộ, và dữ liệu
  /// máy chủ cũ chưa có trường role → parse về true.
  final bool isOwner;

  AuthUser copyWith({
    String? fullName,
    bool? householdSetupDone,
    bool? isOwner,
  }) => AuthUser(
    id: id,
    phone: phone,
    fullName: fullName ?? this.fullName,
    householdSetupDone: householdSetupDone ?? this.householdSetupDone,
    isOwner: isOwner ?? this.isOwner,
  );

  @override
  bool operator ==(Object other) =>
      other is AuthUser &&
      other.id == id &&
      other.phone == phone &&
      other.fullName == fullName &&
      other.householdSetupDone == householdSetupDone &&
      other.isOwner == isOwner;

  @override
  int get hashCode =>
      Object.hash(id, phone, fullName, householdSetupDone, isOwner);

  /// Chỉ in SĐT đã che; không in tên.
  @override
  String toString() =>
      'AuthUser(id: $id, phone: ${PiiMask.phone(phone)}, '
      'setupDone: $householdSetupDone)';
}
