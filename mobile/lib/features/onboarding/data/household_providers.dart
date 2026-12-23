import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_api.dart';
import 'package:dt13_pos/features/onboarding/data/household_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Watch while using the repository. Never cache a profile across sessions.
final householdRepositoryProvider = Provider.autoDispose<HouseholdRepository?>((
  ref,
) {
  if (ref.watch(appEnvProvider).useFakeAuth) return null;
  final identity = authControllerProvider.select((state) {
    final value = state.asData?.value;
    return (value?.user?.id, value?.householdId, value?.loginId);
  });
  final (account, householdId, loginId) = ref.watch(identity);
  if (account == null || account.isEmpty) return null;
  final api = HouseholdApi(
    ref.watch(apiClientProvider).dio,
    ref.watch(tokenStorageProvider),
    account,
    householdId: householdId,
    loginId: loginId,
  );
  ref.onDispose(api.dispose);
  return HouseholdRepository(api);
}, name: 'householdRepository');
