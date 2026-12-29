import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dt13_pos/app.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';
import 'package:dt13_pos/firebase_options.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Chạy với: flutter run --dart-define-from-file=config/env/dev.json
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('vi', null);
  // Đổi tài khoản = mở DB của tài khoản mới khi DB cũ vừa đóng. Hai DB là hai
  // file khác nhau nên không có race; chỉ tắt cảnh báo của drift.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final env = AppEnv.fromDartDefine();

  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      env.flavor == Flavor.dev &&
      !env.useFakeAuth) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    AppLogger.d('Firebase initialized');
  }

  AppLogger.d('Start flavor=${env.flavor.name}');

  runApp(
    ProviderScope(
      overrides: [appEnvProvider.overrideWithValue(env)],
      child: const Dt13App(),
    ),
  );
}
