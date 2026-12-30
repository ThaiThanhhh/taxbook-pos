import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_repository.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The screen watches this provider throughout submission. Token rotation
/// keeps the same loginId; logout or a new login disposes the old operation.
final householdOnboardingProvider = Provider.autoDispose<HouseholdOnboarding?>((
  ref,
) {
  if (ref.watch(fakeAuthActiveProvider)) return null;
  final (login, account, home, owner, verified) = ref.watch(
    authControllerProvider.select((a) {
      final s = a.asData?.value;
      return (
        s?.loginId,
        s?.user?.id,
        s?.householdId,
        s?.user?.isOwner,
        s?.localPinVerified,
      );
    }),
  );
  if (login == null ||
      account == null ||
      home == null ||
      owner != true ||
      verified != true) {
    return null;
  }
  final repo = ref.watch(householdRepositoryProvider);
  if (repo == null) return null;
  return HouseholdOnboarding._(
    ref,
    repo,
    login,
    account,
    home,
    ref.watch(_recoveryProvider),
  );
});

// Retain ambiguous PUT intent across screen/repository disposal, not logins.
final _recoveryProvider = Provider<_Recovery>((ref) {
  ref.watch(authControllerProvider.select((a) => a.value?.loginId));
  return _Recovery();
});

class _Recovery {
  bool readFirst = false;
}

/// Observe identity, not completion: writing the GET result must not trigger GET.
final restoreHouseholdProvider = FutureProvider.autoDispose<void>((ref) async {
  final operation = ref.watch(householdOnboardingProvider);
  if (operation == null || operation._synced) return;
  final auth = ref.read(authControllerProvider).value;
  if (auth?.checkingHousehold != true &&
      auth?.householdSetupDone != true &&
      !operation._recovery.readFirst) {
    return;
  }
  await operation.restore();
}, retry: (_, _) => null);

final class HouseholdOnboarding {
  HouseholdOnboarding._(
    this._ref,
    this._repository,
    this._login,
    this._account,
    this._home,
    this._recovery,
  );
  final Ref _ref;
  final HouseholdRepository _repository;
  final String _login;
  final String _account;
  final String _home;
  final _Recovery _recovery;
  bool _synced = false;
  bool _busy = false;

  void _check() {
    if (!_ref.mounted) throw HouseholdFailure.cancelled;
    final auth = _ref.read(authControllerProvider).asData?.value;
    if (auth?.loginId != _login ||
        auth?.user?.id != _account ||
        auth?.householdId != _home ||
        auth?.localPinVerified != true ||
        auth?.user?.isOwner != true) {
      throw HouseholdFailure.sessionMismatch;
    }
  }

  Future<void> _checkStore() async {
    _check();
    final session = await _ref.read(sessionStoreProvider).read();
    _check();
    if (session == null) throw HouseholdFailure.unauthenticated;
    if (session.loginId != _login ||
        session.user.id != _account ||
        session.householdId != _home) {
      throw HouseholdFailure.sessionMismatch;
    }
    if (session.role != 'OWNER' || !session.user.isOwner) {
      throw HouseholdFailure.forbidden;
    }
  }

  Future<void> restore() async {
    if (_busy) throw HouseholdFailure.busy;
    _busy = true;
    try {
      await _checkStore();
      final profile = await _repository.readCurrent();
      _check();
      if (profile.householdSetupDone) {
        await _persist(profile);
      }
      _check();
      await _ref
          .read(authControllerProvider.notifier)
          .reconcileHousehold(profile, _login);
      _check();
      if (!profile.householdSetupDone) {
        final store = _ref.read(shopProfileStoreProvider);
        if (store is ScopedShopProfileStore) {
          try {
            await store.migrateVerifiedLegacy(_check);
          } on Exception {
            // Cache recovery can resume on the next verified GET or PUT.
          }
          _check();
          _ref.invalidate(shopProfileProvider);
        }
      }
      _recovery.readFirst = false;
      _synced = true;
    } finally {
      _busy = false;
    }
  }

  Future<void> submit(
    BusinessSetup setup, {
    required bool Function() active,
  }) async {
    if (_busy) throw HouseholdFailure.busy;
    _busy = true;
    try {
      await _checkStore();
      if (!active()) throw HouseholdFailure.cancelled;
      final profile = await _completeOrRead(setup);
      _check();
      if (!active()) throw HouseholdFailure.cancelled;
      // A local failure after commit is retried as a GET, not another PUT.
      _recovery.readFirst = true;
      await _persist(profile);
      _check();
      if (!active()) throw HouseholdFailure.cancelled;
      await _ref
          .read(authControllerProvider.notifier)
          .completeHouseholdSetup(confirmed: profile, expectedLoginId: _login);
      _synced = true;
      _recovery.readFirst = false;
    } finally {
      _busy = false;
    }
  }

  Future<Household> _completeOrRead(BusinessSetup setup) async {
    if (_recovery.readFirst) {
      final current = await _repository.readCurrent();
      if (!current.householdSetupDone) {
        _recovery.readFirst = false;
        throw HouseholdFailure.timeout;
      }
      return current;
    }
    try {
      _recovery.readFirst = true;
      return await _repository.completeOnboarding(setup);
    } on HouseholdFailure catch (failure) {
      if (!failure.reconcileAfterPut) _recovery.readFirst = false;
      if (!failure.reconcileAfterPut || failure == HouseholdFailure.cancelled) {
        rethrow;
      }
      _recovery.readFirst = true;
      await _checkStore();
      final current = await _repository.readCurrent();
      if (!current.householdSetupDone) {
        _recovery.readFirst = false;
        rethrow;
      }
      return current;
    }
  }

  Future<void> _persist(Household profile) async {
    await _checkStore();
    if (profile.householdId != _home) throw HouseholdFailure.sessionMismatch;
    final setup = profile.toBusinessSetup();
    if (!profile.householdSetupDone ||
        profile.onboardingCompletedAt == null ||
        setup == null) {
      throw HouseholdFailure.malformed;
    }
    final prefs = _ref.read(onboardingPrefsProvider);
    final store = _ref.read(shopProfileStoreProvider);
    final server = ShopProfile(
      shopName: setup.shopName,
      ownerName: profile.ownerName,
      address: setup.address ?? '',
      taxCode: profile.taxCode ?? '',
    );
    if (store is ScopedShopProfileStore) {
      final accepted = await store.acceptServer(
        server,
        profile.updatedAt,
        checkRequest: _check,
        hasTaxCode: profile.taxCode != null,
      );
      if (!accepted) return;
    } else {
      final previous = await store.load();
      _check();
      if (previous?.pendingSync != true) {
        await store.save(
          server.copyWith(taxCode: profile.taxCode ?? previous?.taxCode),
        );
      }
    }
    _check();
    _ref.invalidate(shopProfileProvider);
    await prefs.saveSetup(setup);
    _check();
    await prefs.markDone();
    _check();
  }
}
