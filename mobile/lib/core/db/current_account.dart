import 'package:dt13_pos/core/constants/demo_account.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Id tài khoản đang đăng nhập; `null` khi chưa đăng nhập. Chỉ đổi khi đổi
/// tài khoản (không đổi khi làm mới token) nên provider phụ thuộc vào đây
/// không bị dựng lại oan.
final currentAccountIdProvider = Provider<String?>(
  (ref) => ref.watch(authControllerProvider.select((a) => a.value?.user?.id)),
  name: 'currentAccountId',
);

/// Tài khoản đang đăng nhập có phải tài khoản demo không.
final isDemoAccountProvider = Provider<bool>(
  (ref) => ref.watch(
    authControllerProvider.select((a) => a.value?.user?.phone == kDemoPhone),
  ),
  name: 'isDemoAccount',
);
