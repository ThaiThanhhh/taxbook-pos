import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/login_api.dart';
import 'package:dt13_pos/features/auth/data/login_coordinator.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_registration_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Login uses exactly the same Android/dev/real-Firebase gate as registration.
final firebaseLoginEnabledProvider = Provider<bool>((ref) {
  return ref.watch(firebaseRegistrationEnabledProvider);
}, name: 'firebaseLoginEnabled');

final loginCoordinatorProvider = Provider<LoginCoordinator?>((ref) {
  if (!ref.watch(firebaseLoginEnabledProvider)) return null;

  final coordinator = LoginCoordinator(
    api: LoginApi(ref.watch(authDioProvider)),
    phoneAuth: ref.watch(firebasePhoneAuthServiceProvider),
    nowUtc: ref.watch(clockProvider).nowUtc,
  );
  ref.onDispose(coordinator.discard);
  return coordinator;
}, name: 'loginCoordinator');
