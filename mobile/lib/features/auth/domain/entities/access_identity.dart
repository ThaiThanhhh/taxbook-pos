import 'dart:convert';

/// Correlation only: the backend verifies JWT signatures and authorization.
typedef AccessIdentity = ({String account, String household, String? role});

AccessIdentity? accessIdentity(String? token) {
  final parts = token?.split('.');
  if (parts == null || parts.length != 3 || parts.any((p) => p.isEmpty)) {
    return null;
  }
  try {
    final Object? claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    if (claims is! Map<String, dynamic>) return null;
    final Object? account = claims['sub'];
    final Object? household = claims['household_id'];
    final Object? role = claims['role'];
    if (account is! String ||
        account.isEmpty ||
        household is! String ||
        household.isEmpty ||
        household.trim() != household ||
        household.runes.length > 200 ||
        (role != null && role is! String)) {
      return null;
    }
    return (account: account, household: household, role: role as String?);
  } on FormatException {
    return null;
  }
}
