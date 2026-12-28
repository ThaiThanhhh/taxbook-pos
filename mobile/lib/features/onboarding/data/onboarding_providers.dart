import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_repository.dart';
import 'package:dt13_pos/features/onboarding/domain/business_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'onboarding_providers.g.dart';

@riverpod
OnboardingRepository onboardingRepository(Ref ref) {
  final scope = ref.watch(onboardingScopeProvider);
  if (scope != '') {
    ref.watch(authControllerProvider.select((a) => a.value?.loginId));
  }
  return OnboardingRepository(scope: scope);
}

@Riverpod(keepAlive: true)
class BusinessProfileNotifier extends _$BusinessProfileNotifier {
  OnboardingRepository? _source;

  @override
  Future<BusinessProfile?> build() {
    final repository = ref.watch(onboardingRepositoryProvider);
    if (_source != null && !identical(_source, repository)) {
      state = const AsyncData(null);
    }
    _source = repository;
    return repository.getBusinessProfile();
  }

  Future<void> saveBusinessProfile(BusinessProfile profile) async {
    final repository = ref.read(onboardingRepositoryProvider);
    bool current() =>
        ref.mounted &&
        identical(repository, ref.read(onboardingRepositoryProvider));
    try {
      await repository.saveBusinessProfile(profile);
      if (current()) state = AsyncData(profile);
    } catch (error, stackTrace) {
      if (current()) state = AsyncError(error, stackTrace);
      rethrow;
    }
  }
}

final businessProfileNotifierProvider = businessProfileProvider;

@riverpod
Future<bool> isOnboardingCompleted(Ref ref) {
  return ref.watch(onboardingRepositoryProvider).isOnboardingCompleted();
}
