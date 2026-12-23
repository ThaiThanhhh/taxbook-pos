import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/auth/data/firebase_phone_auth_service.dart';
import 'package:dt13_pos/features/auth/data/registration_api.dart';
import 'package:dt13_pos/features/auth/data/registration_coordinator.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final firebaseRegistrationEnabledProvider = Provider<bool>((ref) {
  final env = ref.watch(appEnvProvider);

  return !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      env.flavor == Flavor.dev &&
      !env.useFakeAuth;
}, name: 'firebaseRegistrationEnabled');

final registrationFirebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  if (!ref.watch(firebaseRegistrationEnabledProvider)) {
    throw StateError('Firebase registration is disabled');
  }

  return FirebaseAuth.instance;
}, name: 'registrationFirebaseAuth');

/// Shared phone-auth service for registration and login. Keeping one service
/// instance prevents concurrent Firebase phone sign-in exchanges.
final firebasePhoneAuthServiceProvider = Provider<FirebasePhoneAuthService>((
  ref,
) {
  return FirebasePhoneAuthService(ref.watch(registrationFirebaseAuthProvider));
}, name: 'firebasePhoneAuthService');

final registrationCoordinatorProvider = Provider<RegistrationCoordinator?>((
  ref,
) {
  if (!ref.watch(firebaseRegistrationEnabledProvider)) {
    return null;
  }

  return RegistrationCoordinator(
    api: RegistrationApi(ref.watch(authDioProvider)),
    phoneAuth: ref.watch(firebasePhoneAuthServiceProvider),
  );
}, name: 'registrationCoordinator');
