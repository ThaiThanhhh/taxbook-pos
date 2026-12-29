part of 'shop_profile.dart';

/// One committed value per account/household. The local edit and last
/// server snapshot are separate: receiving a snapshot never acknowledges
/// a pending edit. Legacy keys are read-only.
final class ScopedShopProfileStore implements ShopProfileStore {
  ScopedShopProfileStore({
    required this.scope,
    required this.accountId,
    required this.active,
    this.storage = SecureShopProfileStore._storage,
  });

  final String scope;
  final String accountId;
  final bool Function() active;
  final FlutterSecureStorage storage;
  FlutterSecureStorage get _storage => storage;
  static final _writes = <String, Future<void>>{};
  String get _key => 'dt13_pos.${scope}shop_profile';

  void _check() {
    if (!active()) throw StateError('Shop profile session changed');
  }

  Future<T> _locked<T>(Future<T> Function() work) async {
    final previous = _writes[_key] ?? Future<void>.value();
    final operation = previous.then((_) {
      _check();
      return work();
    });
    final tail = operation.then<void>((_) {}, onError: (Object _) {});
    _writes[_key] = tail;
    try {
      return await operation;
    } finally {
      _writes.removeWhere(
        (key, value) => key == _key && identical(value, tail),
      );
    }
  }

  static Map<String, Object?> _encode(ShopProfile profile) => {
    'name': profile.shopName,
    'owner': profile.ownerName,
    'address': profile.address,
    'tax': profile.taxCode,
    'pending': profile.pendingSync,
  };

  static ShopProfile _decode(Object? json) {
    if (json case {
      'name': final String name,
      'owner': final String owner,
      'address': final String address,
      'tax': final String tax,
      'pending': final bool pending,
    }) {
      return ShopProfile(
        shopName: name,
        ownerName: owner,
        address: address,
        taxCode: tax,
        pendingSync: pending,
      );
    }
    throw const FormatException('Invalid shop profile');
  }

  Future<_ShopRecord> _read() async {
    final raw = await _storage.read(key: _key);
    if (raw != null) {
      Object? json;
      try {
        json = jsonDecode(raw);
      } on FormatException {
        throw const FormatException('Invalid shop profile envelope');
      }
      if (json case {
        'version': 1,
        'local': final Object local,
        'server': final Object? server,
        'updated': final int? updated,
      }) {
        if ((server == null) != (updated == null)) {
          throw const FormatException('Invalid shop profile snapshot');
        }
        return (
          raw: raw,
          migrated: json['legacyChecked'] == true,
          conflict: json['legacyConflict'] == null
              ? null
              : _decode(json['legacyConflict']),
          local: _decode(local),
          server: server == null ? null : _decode(server),
          updated: updated,
        );
      }
      throw const FormatException('Unsupported shop profile envelope');
    }
    final scoped = await SecureShopProfileStore(
      scope,
      storage: _storage,
    ).load();
    return (
      raw: null,
      local: scoped,
      migrated: false,
      conflict: null,
      server: null,
      updated: null,
    );
  }

  // Only called under the scope lock after a verified Household response.
  // An existing v1 envelope may have been created offline before the first GET.
  Future<_ShopRecord> _verifiedRecord(void Function() checkRequest) async {
    final record = await _read();
    if (record.migrated) return record;
    _check();
    checkRequest();
    final legacy = await SecureShopProfileStore(
      accountId,
      storage: _storage,
    ).load();
    final local = record.local;
    final bothPending =
        local?.pendingSync == true && legacy?.pendingSync == true;
    final merged = (
      raw: record.raw,
      local: !bothPending && legacy?.pendingSync == true
          ? legacy
          : local ?? legacy,
      server: record.server,
      updated: record.updated,
      migrated: true,
      conflict: bothPending && local != legacy ? legacy : record.conflict,
    );
    if (merged.local != null) {
      await _commit(
        merged,
        merged.local!,
        server: merged.server,
        updated: merged.updated,
        checkRequest: checkRequest,
      );
      return _read();
    }
    return merged;
  }

  Future<ShopProfile?> loadLegacyConflict() => _locked(() async {
    final record = await _read();
    _check();
    return record.conflict;
  });

  Future<void> _commit(
    _ShopRecord previous,
    ShopProfile local, {
    ShopProfile? server,
    int? updated,
    void Function()? checkRequest,
  }) async {
    _check();
    checkRequest?.call();
    final raw = jsonEncode({
      'version': 1,
      'legacyChecked': previous.migrated,
      'legacyConflict': previous.conflict == null
          ? null
          : _encode(previous.conflict!),
      'local': _encode(local),
      'server': server == null ? null : _encode(server),
      'updated': updated,
    });
    if (raw == previous.raw) return;
    try {
      await _storage.write(key: _key, value: raw);
      if (await _storage.read(key: _key) != raw) {
        throw StateError('Shop profile commit could not be verified');
      }
      _check();
      checkRequest?.call();
    } catch (_) {
      // Compensate a write already in flight before releasing the scope lock.
      // If the platform also fails rollback, propagate failure to the caller.
      if (await _storage.read(key: _key) == previous.raw) rethrow;
      if (previous.raw == null) {
        await _storage.delete(key: _key);
      } else {
        await _storage.write(key: _key, value: previous.raw);
      }
      rethrow;
    }
  }

  @override
  Future<ShopProfile?> load() => _locked(() async {
    final record = await _read();
    _check();
    return record.local;
  });

  Future<ShopProfile?> loadServerSnapshot() => _locked(() async {
    final record = await _read();
    _check();
    return record.server;
  });

  @override
  Future<void> save(ShopProfile profile) => _locked(() async {
    final record = await _read();
    await _commit(
      record,
      profile,
      server: record.server,
      updated: record.updated,
    );
  });

  Future<void> migrateVerifiedLegacy(void Function() checkRequest) =>
      _locked(() async {
        await _verifiedRecord(checkRequest);
      });

  Future<bool> acceptServer(
    ShopProfile server,
    DateTime updatedAt, {
    required void Function() checkRequest,
    required bool hasTaxCode,
  }) => _locked(() async {
    final record = await _verifiedRecord(checkRequest);
    final stamp = updatedAt.microsecondsSinceEpoch;
    if (record.updated != null && record.updated! > stamp) return false;
    final previous = record.local;
    final local = previous?.pendingSync == true
        ? previous!
        : server.copyWith(
            taxCode: hasTaxCode ? server.taxCode : previous?.taxCode,
          );
    await _commit(
      record,
      local,
      server: server,
      updated: stamp,
      checkRequest: checkRequest,
    );
    return true;
  });

  @override
  Future<void> markSynced() async {
    // Household GET/PUT is not an acknowledgement of a local edit. No
    // caller currently has a matching edit revision to acknowledge.
  }
}

typedef _ShopRecord = ({
  bool migrated,
  ShopProfile? conflict,
  String? raw,
  ShopProfile? local,
  ShopProfile? server,
  int? updated,
});
