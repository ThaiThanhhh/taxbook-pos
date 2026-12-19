import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/current_account.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_database_provider.g.dart';

/// Tên file SQLite theo tài khoản, trong thư mục dữ liệu riêng của app (không
/// phải bộ nhớ chung, không cần quyền đọc/ghi thẻ nhớ). Mỗi tài khoản một
/// file nên món, đơn, outbox không lẫn sang tài khoản khác.
///
/// Trả chuỗi rỗng khi chưa có tài khoản (chưa đăng nhập).
String appDatabaseFileNameFor(String? accountId) {
  final id = accountId?.trim() ?? '';
  if (id.isEmpty) return '';
  // Chỉ giữ ký tự an toàn cho tên file trên mọi hệ điều hành.
  final safe = id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
  return 'dt13_pos_$safe.sqlite';
}

/// Một kết nối DB cho tài khoản đang đăng nhập. Đổi tài khoản thì provider
/// dựng lại và mọi dao/catalog/sync gắn theo DB mới; file cũ được đóng.
///
/// Chưa đăng nhập: DB trong bộ nhớ (rỗng, không ghi đĩa), không tài khoản nào
/// nhìn thấy dữ liệu của tài khoản khác. File chỉ mở ở truy vấn đầu tiên
/// ([LazyDatabase]); SQLite chạy trên isolate nền để không giật UI.
///
/// Test override bằng `AppDatabase(NativeDatabase.memory())`.
@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final fileName = appDatabaseFileNameFor(ref.watch(currentAccountIdProvider));
  final db = AppDatabase(
    fileName.isEmpty
        ? NativeDatabase.memory()
        : LazyDatabase(() async {
            final dir = await getApplicationSupportDirectory();
            final file = File('${dir.path}${Platform.pathSeparator}$fileName');
            return NativeDatabase.createInBackground(file);
          }),
  );
  ref.onDispose(() => unawaited(db.close()));
  return db;
}
