import 'dart:convert';

import 'package:dt13_pos/core/db/current_account.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

part 'scoped_shop_profile_store.dart';

/// Thông tin hộ kinh doanh hiện trên màn Tùy chỉnh. Mỗi tài khoản một bản.
final class ShopProfile {
  const ShopProfile({
    this.shopName = '',
    this.ownerName = '',
    this.address = '',
    this.taxCode = '',
    this.pendingSync = false,
  });

  final String shopName;
  final String ownerName;
  final String address;

  /// Mã số thuế, chỉ lưu máy. Kiểm hợp lệ ở màn nhập, không ở model.
  final String taxCode;

  /// true = đã lưu máy nhưng chưa đồng bộ lên server.
  final bool pendingSync;

  ShopProfile copyWith({
    String? shopName,
    String? ownerName,
    String? address,
    String? taxCode,
    bool? pendingSync,
  }) => ShopProfile(
    shopName: shopName ?? this.shopName,
    ownerName: ownerName ?? this.ownerName,
    address: address ?? this.address,
    taxCode: taxCode ?? this.taxCode,
    pendingSync: pendingSync ?? this.pendingSync,
  );

  @override
  bool operator ==(Object other) =>
      other is ShopProfile &&
      other.shopName == shopName &&
      other.ownerName == ownerName &&
      other.address == address &&
      other.taxCode == taxCode &&
      other.pendingSync == pendingSync;

  @override
  int get hashCode =>
      Object.hash(shopName, ownerName, address, taxCode, pendingSync);
}

/// Port lưu hồ sơ quán của MỘT tài khoản. `load` trả `null` khi chưa lưu.
abstract interface class ShopProfileStore {
  Future<ShopProfile?> load();
  Future<void> save(ShopProfile profile);

  /// Backend đã nhận bản mới nhất → hạ cờ `pendingSync`.
  Future<void> markSynced();
}

/// Bản RAM (test, hoặc khi chưa đăng nhập).
final class MemoryShopProfileStore implements ShopProfileStore {
  MemoryShopProfileStore([this._value]);

  ShopProfile? _value;

  @override
  Future<ShopProfile?> load() async => _value;

  @override
  Future<void> save(ShopProfile profile) async => _value = profile;

  @override
  Future<void> markSynced() async =>
      _value = _value?.copyWith(pendingSync: false);
}

/// Lưu trong Keystore / Keychain, khóa theo [accountId].
final class SecureShopProfileStore implements ShopProfileStore {
  const SecureShopProfileStore(
    this.accountId, {
    FlutterSecureStorage storage = _storage,
  }) : _backend = storage;
  final FlutterSecureStorage _backend;

  final String accountId;

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  String _k(String f) => 'dt13_pos.$accountId.shop_$f';

  @override
  Future<ShopProfile?> load() async {
    final name = await _backend.read(key: _k('name'));
    final owner = await _backend.read(key: _k('owner'));
    final address = await _backend.read(key: _k('address'));
    final tax = await _backend.read(key: _k('tax'));
    final pending = await _backend.read(key: _k('pending_sync'));
    if (name == null && owner == null && address == null && tax == null) {
      return null;
    }
    return ShopProfile(
      shopName: name ?? '',
      ownerName: owner ?? '',
      address: address ?? '',
      taxCode: tax ?? '',
      pendingSync: pending == '1',
    );
  }

  @override
  Future<void> save(ShopProfile profile) async {
    await _backend.write(key: _k('name'), value: profile.shopName);
    await _backend.write(key: _k('owner'), value: profile.ownerName);
    await _backend.write(key: _k('address'), value: profile.address);
    await _backend.write(key: _k('tax'), value: profile.taxCode);
    await _backend.write(
      key: _k('pending_sync'),
      value: profile.pendingSync ? '1' : '0',
    );
  }

  @override
  Future<void> markSynced() async {
    await _backend.write(key: _k('pending_sync'), value: '0');
  }
}

/// Store của tài khoản đang đăng nhập. Test override bằng store RAM.
final shopProfileStoreProvider = Provider<ShopProfileStore>((ref) {
  final accountId = ref.watch(currentAccountIdProvider);
  if (accountId == null) return MemoryShopProfileStore();
  if (ref.watch(fakeAuthActiveProvider)) {
    return SecureShopProfileStore(accountId);
  }
  final scope = ref.watch(onboardingScopeProvider);
  final identity = ref.watch(
    authControllerProvider.select((a) {
      final s = a.value;
      return (s?.user?.id, s?.householdId, s?.loginId);
    }),
  );
  if (scope == null || identity.$3 == null) return MemoryShopProfileStore();
  return ScopedShopProfileStore(
    scope: scope,
    accountId: accountId,
    active: () {
      if (!ref.mounted) return false;
      final s = ref.read(authControllerProvider).value;
      return (s?.user?.id, s?.householdId, s?.loginId) == identity;
    },
  );
}, name: 'shopProfileStore');

/// Hồ sơ quán hiện tại. Chưa lưu gì → tên chủ hộ lấy từ tài khoản đăng ký,
/// các trường còn lại để trống. Dựng lại khi đổi tài khoản.
final shopProfileProvider =
    AsyncNotifierProvider<ShopProfileNotifier, ShopProfile>(
      ShopProfileNotifier.new,
      name: 'shopProfile',
    );

class ShopProfileNotifier extends AsyncNotifier<ShopProfile> {
  ShopProfileStore? _source;

  @override
  Future<ShopProfile> build() async {
    final store = ref.watch(shopProfileStoreProvider);
    // AsyncLoading otherwise exposes the previous account via .value.
    if (_source != null && !identical(_source, store)) {
      state = const AsyncData(ShopProfile());
    }
    _source = store;
    final fake = ref.watch(fakeAuthActiveProvider);
    final fullName = ref.watch(
      authControllerProvider.select((a) => a.value?.user?.fullName),
    );
    final stored = await store.load();
    if (!fake || !ref.mounted) {
      return stored ?? ShopProfile(ownerName: fullName ?? '');
    }
    if (stored != null && stored.shopName.isNotEmpty) return stored;

    // Migration 1: shopName chưa có → đọc bản setup lưu lúc đăng ký
    // (onboarding prefs, secure storage). Đây là nguồn gốc của tên quán
    // khi tài khoản vừa đăng ký xong trên thiết bị này.
    // try/catch: store hỏng (vd. plugin chưa có trong test) không được
    // làm sập màn hồ sơ — bỏ qua, rơi xuống nguồn fallback sau.
    BusinessSetup? registered;
    try {
      registered = await ref.watch(onboardingPrefsProvider).readSetup();
    } catch (_) {
      registered = null;
    }
    if (registered != null && registered.shopName.isNotEmpty) {
      final base = stored ?? const ShopProfile();
      return base.copyWith(
        shopName: registered.shopName,
        address: registered.address ?? base.address,
      );
    }

    // Migration 2: thử lấy từ businessProfileNotifierProvider
    // (nguồn duy nhất cho ngành + phương pháp thuế). Dùng valueOrNull để không
    // block khi provider chưa load; khi provider load xong sẽ trigger rebuild.
    final migName =
        ref.watch(businessProfileNotifierProvider).value?.businessName ?? '';

    final base = stored ?? ShopProfile(ownerName: fullName ?? '');
    if (migName.isEmpty) return base;
    return base.copyWith(shopName: migName);
  }

  /// Lưu máy + cắm cờ chờ đồng bộ. Khi có server sẽ push ra ngoài đây.
  Future<void> save(ShopProfile profile) async {
    final toSave = profile.copyWith(pendingSync: true);
    final store = ref.read(shopProfileStoreProvider);
    await store.save(toSave);
    if (ref.mounted && identical(store, ref.read(shopProfileStoreProvider))) {
      state = AsyncData(toSave);
    }
  }
}
