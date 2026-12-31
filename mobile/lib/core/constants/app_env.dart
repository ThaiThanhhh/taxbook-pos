import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_env.g.dart';

/// Môi trường build. Chọn bằng `--dart-define-from-file=config/env/<flavor>.json`.
enum Flavor { dev, staging, prod }

/// Cấu hình đọc từ `--dart-define` lúc compile (không đọc file lúc runtime,
/// nên không lộ cấu hình trong assets và tree-shake được theo môi trường).
@immutable
class AppEnv {
  const AppEnv({
    required this.flavor,
    required this.apiBaseUrl,
    required this.enableHttpLog,
    this.ordersPath = '',
    this.bankMatchPath = '',
    this.enableFakeSync = false,
    this.enableFakeAuth = false,
    this.enableTaxDemoReminders = false,
    this.pauseOfflineReplay = false,
    this.otpVoiceEnabled = false,
    this.phase2AllowedHost = '',
  });

  factory AppEnv.fromDartDefine() {
    const flavorName = String.fromEnvironment('FLAVOR', defaultValue: 'dev');
    const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
    const ordersPath = String.fromEnvironment('ORDERS_PATH');
    const bankMatchPath = String.fromEnvironment('BANK_MATCH_PATH');
    const enableFakeSync = bool.fromEnvironment('ENABLE_FAKE_SYNC');
    const enableFakeAuth = bool.fromEnvironment('ENABLE_FAKE_AUTH');
    const enableTaxDemoReminders = bool.fromEnvironment(
      'ENABLE_TAX_DEMO_REMINDERS',
    );
    const pauseOfflineReplay = bool.fromEnvironment('PAUSE_OFFLINE_REPLAY');
    const otpVoiceEnabled = bool.fromEnvironment('OTP_VOICE_ENABLED');
    const phase2AllowedHost = String.fromEnvironment('PHASE2_ALLOWED_HOST');
    const enableHttpLog = bool.fromEnvironment(
      'ENABLE_HTTP_LOG',
      defaultValue: true,
    );

    final flavor = Flavor.values.firstWhere(
      (f) => f.name == flavorName,
      orElse: () => throw StateError(
        'FLAVOR không hợp lệ: "$flavorName". Dùng dev | staging | prod.',
      ),
    );

    return AppEnv(
      flavor: flavor,
      apiBaseUrl: apiBaseUrl.trim(),
      ordersPath: ordersPath.trim(),
      bankMatchPath: bankMatchPath.trim(),
      enableFakeSync: enableFakeSync,
      enableFakeAuth: enableFakeAuth,
      enableTaxDemoReminders: enableTaxDemoReminders,
      pauseOfflineReplay: pauseOfflineReplay,
      otpVoiceEnabled: otpVoiceEnabled,
      phase2AllowedHost: phase2AllowedHost.trim().toLowerCase(),
      enableHttpLog: enableHttpLog && flavor != Flavor.prod,
    )..validateForStartup();
  }

  final Flavor flavor;
  final String apiBaseUrl;
  final String ordersPath;

  /// Đường dẫn endpoint bank match, ví dụ `/v1/bank-matches`.
  /// Rỗng → Dio impl ném lỗi khi thật sự gọi (không build fail).
  final String bankMatchPath;
  final bool enableFakeSync;
  final bool enableFakeAuth;
  final bool enableTaxDemoReminders;
  final bool pauseOfflineReplay;

  /// Hiện lựa chọn "Gọi điện đọc mã" khi máy chủ hỗ trợ (OTP_VOICE_ENABLED).
  final bool otpVoiceEnabled;

  /// Hostname HTTPS được phép cho ghi catalog/Sales Phase2. Rỗng = không mở.
  final String phase2AllowedHost;
  final bool enableHttpLog;

  bool get isProd => flavor == Flavor.prod;
  bool get useFakeSync => flavor == Flavor.dev && enableFakeSync;

  /// Đăng nhập giả (OTP luôn 123456). Chỉ flavor dev; staging/prod bỏ qua cờ.
  bool get useFakeAuth => flavor == Flavor.dev && enableFakeAuth;
  bool get useTaxDemoReminders =>
      flavor == Flavor.dev && !useFakeAuth && enableTaxDemoReminders;
  bool get shouldReplayOffline => flavor != Flavor.dev || !pauseOfflineReplay;

  /// Gọi trước khi dựng app. Không đưa URL thô vào lỗi/log.
  void validateForStartup() {
    if (isProd) {
      _resolveOrdersUrl();
      if (bankMatchPath.isNotEmpty) _resolveBankMatchUrl();
    }
  }

  Uri get ordersUrl => _resolveOrdersUrl();

  /// Null khi [bankMatchPath] rỗng (endpoint chưa cấu hình).
  Uri? get bankMatchUrl =>
      bankMatchPath.isEmpty ? null : _resolveBankMatchUrl();

  Uri _resolveOrdersUrl() {
    if (isProd && apiBaseUrl.toLowerCase().contains('example.com')) {
      throw StateError('Prod cần địa chỉ máy chủ thật (API_BASE_URL).');
    }
    final base = Uri.tryParse(apiBaseUrl.trim());
    if (base == null ||
        (base.scheme != 'https' && base.scheme != 'http') ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw StateError('API_BASE_URL phải là địa chỉ máy chủ HTTP(S).');
    }
    final path = Uri.tryParse(ordersPath.trim());
    if (path == null ||
        path.hasScheme ||
        path.hasAuthority ||
        !path.path.startsWith('/') ||
        path.hasQuery ||
        path.hasFragment) {
      throw StateError('ORDERS_PATH phải là đường dẫn từ gốc máy chủ.');
    }
    // ORDERS_PATH tính từ gốc máy chủ, không nối sau /api/v1 của API cũ.
    return base.resolveUri(path);
  }

  Uri _resolveBankMatchUrl() {
    final base = Uri.tryParse(apiBaseUrl.trim());
    if (base == null ||
        (base.scheme != 'https' && base.scheme != 'http') ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw StateError('API_BASE_URL phải là địa chỉ máy chủ HTTP(S).');
    }
    final path = Uri.tryParse(bankMatchPath.trim());
    if (path == null ||
        path.hasScheme ||
        path.hasAuthority ||
        !path.path.startsWith('/') ||
        path.hasQuery ||
        path.hasFragment) {
      throw StateError('BANK_MATCH_PATH phải là đường dẫn từ gốc máy chủ.');
    }
    return base.resolveUri(path);
  }
}

/// Override trong test bằng `appEnvProvider.overrideWithValue(...)`.
@Riverpod(keepAlive: true)
AppEnv appEnv(Ref ref) => AppEnv.fromDartDefine();
