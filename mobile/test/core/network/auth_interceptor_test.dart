import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Máy chủ giả: chỉ chấp nhận `Bearer demo-new-token`, còn lại 401.
final class _FakeServer implements HttpClientAdapter {
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final ok = options.headers['Authorization'] == 'Bearer demo-new-token';
    return ResponseBody.fromString(
      jsonEncode({'ok': ok}),
      ok ? 200 : 401,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final class _MemoryTokens implements TokenStorage {
  _MemoryTokens(this.token);

  String? token;

  @override
  Future<String?> readAccessToken() async => token;

  @override
  Future<void> saveAccessToken(String value) async => token = value;

  @override
  Future<void> clear() async => token = null;
}

({Dio dio, _MemoryTokens tokens, _FakeServer server, List<String> events})
_build({required Future<bool> Function(_MemoryTokens) refresh}) {
  final tokens = _MemoryTokens('old-token');
  final server = _FakeServer();
  final events = <String>[];
  final dio = Dio(BaseOptions(baseUrl: 'http://test.local'))
    ..httpClientAdapter = server;
  dio.interceptors.add(
    AuthInterceptor(
      tokens,
      dio: dio,
      refresher: () {
        events.add('refresh');
        return refresh(tokens);
      },
      onSessionExpired: () => events.add('expired'),
    ),
  );
  return (dio: dio, tokens: tokens, server: server, events: events);
}

void main() {
  test('401 → refresh đúng 1 lần dù 3 request chạy song song', () async {
    final h = _build(
      refresh: (tokens) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        tokens.token = 'demo-new-token';
        return true;
      },
    );

    final results = await Future.wait([
      h.dio.get<dynamic>('/a'),
      h.dio.get<dynamic>('/b'),
      h.dio.get<dynamic>('/c'),
    ]);

    expect(results.map((r) => r.statusCode), [200, 200, 200]);
    expect(h.events.where((e) => e == 'refresh'), hasLength(1));
    expect(h.events, isNot(contains('expired')));
    // 3 lần đầu 401 + 3 lần gửi lại.
    expect(h.server.calls, 6);
  });

  test('refresh thất bại (phiên chết) → đăng xuất, trả lỗi 401', () async {
    final h = _build(refresh: (_) async => false);

    await expectLater(
      Future.wait([h.dio.get<dynamic>('/a'), h.dio.get<dynamic>('/b')]),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          401,
        ),
      ),
    );

    expect(h.events.where((e) => e == 'refresh'), hasLength(1));
    expect(h.events, contains('expired'));
  });

  test('refresh gặp lỗi mạng → giữ phiên, không đăng xuất', () async {
    final h = _build(refresh: (_) async => throw Exception('mất mạng'));

    await expectLater(h.dio.get<dynamic>('/a'), throwsA(isA<DioException>()));

    expect(h.events, ['refresh']);
    expect(h.tokens.token, 'old-token');
  });

  test('chỉ gửi lại 1 lần: token mới vẫn 401 thì không lặp vô hạn', () async {
    final h = _build(
      refresh: (tokens) async {
        tokens.token = 'demo-still-bad';
        return true;
      },
    );

    await expectLater(h.dio.get<dynamic>('/a'), throwsA(isA<DioException>()));

    expect(h.events.where((e) => e == 'refresh'), hasLength(1));
    expect(h.server.calls, 2);
  });

  test('request skipAuth không gắn token và không kích hoạt refresh', () async {
    final h = _build(refresh: (_) async => true);

    await expectLater(
      h.dio.post<dynamic>(
        '/auth/otp/request',
        options: Options(extra: {AuthInterceptor.skipAuthKey: true}),
      ),
      throwsA(isA<DioException>()),
    );

    expect(h.events, isEmpty);
    expect(h.server.calls, 1);
  });

  test(
    'đã có token mới từ lần refresh trước → gửi lại, không refresh nữa',
    () async {
      final h = _build(refresh: (_) async => true);
      // Request đi với token cũ, trong lúc đó kho đã được làm mới.
      final first = h.dio.get<dynamic>('/slow');
      await Future<void>.delayed(Duration.zero);
      h.tokens.token = 'demo-new-token';

      final res = await first;

      expect(res.statusCode, 200);
      expect(h.events, isEmpty);
    },
  );
}
