/// Nơi lưu access token. Implementation production dùng kho khóa hệ điều hành.
abstract interface class TokenStorage {
  Future<String?> readAccessToken();
  Future<void> saveAccessToken(String token);
  Future<void> clear();
}

typedef BearerSnapshot = ({String access, String loginId});

abstract interface class ScopedTokenStorage implements TokenStorage {
  Future<BearerSnapshot?> readBearer();
}

/// Implementation lưu token trên RAM phục vụ unit và widget test.
class InMemoryTokenStorage implements TokenStorage {
  String? _token;

  @override
  Future<String?> readAccessToken() async => _token;

  @override
  Future<void> saveAccessToken(String token) async {
    _token = token;
  }

  @override
  Future<void> clear() async {
    _token = null;
  }
}
