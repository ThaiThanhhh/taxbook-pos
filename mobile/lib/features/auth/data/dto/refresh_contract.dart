/// Wire format for the current backend, separate from legacy generated DTOs.
final class RotatedTokens {
  factory RotatedTokens.fromJson(Object? body) {
    if (body is! Map<String, dynamic>) throw const FormatException();
    String requiredString(String key) {
      final Object? value = body[key];
      if (value is! String || value.isEmpty || value.trim() != value) {
        throw const FormatException();
      }
      return value;
    }

    final Object? seconds = body['expires_in'];
    final role = requiredString('role');
    final household = requiredString('household_id');
    if (seconds is! int ||
        seconds <= 0 ||
        seconds > 2147483647 ||
        !{'OWNER', 'STAFF', 'ACCOUNTANT', 'ADMIN'}.contains(role) ||
        household.runes.length > 200) {
      throw const FormatException();
    }
    return RotatedTokens._(
      requiredString('access_token'),
      requiredString('refresh_token'),
      seconds,
      household,
      role,
    );
  }

  const RotatedTokens._(
    this.accessToken,
    this.refreshToken,
    this.expiresIn,
    this.householdId,
    this.role,
  );
  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String householdId;
  final String role;
}
