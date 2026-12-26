import 'dart:async';

import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

void main() {
  const scope = 'household.test.';
  const key = 'dt13_pos.${scope}shop_profile';
  const legacyName = 'dt13_pos.account.shop_name';
  const legacyPending = 'dt13_pos.account.shop_pending_sync';
  const edit = ShopProfile(shopName: 'Edited', pendingSync: true);
  const remote = ShopProfile(shopName: 'Server');
  final stamp = DateTime.utc(2026);
  late Map<String, String> values;
  late _Storage native;
  late bool active;
  late ScopedShopProfileStore store;
  Completer<void>? writing;
  Completer<void>? release;
  bool fail = false;

  ScopedShopProfileStore create({
    String namespace = scope,
    bool Function()? guard,
  }) => ScopedShopProfileStore(
    scope: namespace,
    accountId: 'account',
    active: guard ?? () => active,
    storage: native,
  );

  Future<void> hydrate(
    ScopedShopProfileStore target, {
    ShopProfile snapshot = remote,
    DateTime? at,
  }) => target.acceptServer(
    snapshot,
    at ?? stamp,
    checkRequest: () {},
    hasTaxCode: false,
  );

  setUp(() {
    values = {};
    native = _Storage();
    active = true;
    fail = false;
    writing = null;
    release = null;
    when(
      () => native.read(key: any(named: 'key')),
    ).thenAnswer((call) async => values[call.namedArguments[#key]]);
    when(
      () => native.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((call) async {
      if (fail) throw StateError('write failure');
      final ready = writing;
      if (ready != null &&
          !ready.isCompleted &&
          call.namedArguments[#key] != '${scope}onboarding_undo') {
        ready.complete();
        await release!.future;
      }
      values[call.namedArguments[#key] as String] =
          call.namedArguments[#value] as String;
    });
    when(() => native.delete(key: any(named: 'key'))).thenAnswer((call) async {
      values.remove(call.namedArguments[#key]);
    });
    store = create();
  });

  for (final conflict in [false, true]) {
    test(
      conflict
          ? 'T20 preserve both pending edits'
          : 'T19 envelope before migration',
      () async {
        values.addAll({legacyName: 'Edited', legacyPending: '1'});
        final offline = remote.copyWith(pendingSync: conflict);
        await store.save(offline);
        expect(await create().load(), offline);
        await hydrate(create());
        final committed = values[key];
        await hydrate(create());
        expect(values[key], committed);
        expect(await create().load(), conflict ? offline : edit);
        expect(await create().loadLegacyConflict(), conflict ? edit : isNull);
        expect(await create().loadServerSnapshot(), remote);
        expect(values[legacyPending], '1');
      },
    );
  }

  SecureOnboardingPrefs prefs(bool Function() guard) =>
      SecureOnboardingPrefs.scoped(scope, active: guard, storage: native);
  BusinessSetup setup(String name) =>
      BusinessSetupDraft(shopName: name).toSetupOrNull()!;
  for (final scenario in [
    'T23 logout during done',
    'T24 relogin during setup',
    'T25 undo fails',
  ]) {
    test(scenario, () async {
      final old = prefs(() => active);
      await old.saveSetup(setup('Original'));
      writing = Completer<void>();
      release = Completer<void>();
      final done = scenario.startsWith('T23');
      final stale = done ? old.markDone() : old.saveSetup(setup('Stale'));
      final rejected = expectLater(stale, throwsStateError);
      await writing!.future;
      active = false;
      final next = prefs(() => true);
      final replace = scenario.startsWith('T24');
      final pending = replace ? next.saveSetup(setup('New login')) : null;
      fail = scenario.startsWith('T25');
      release!.complete();
      await rejected;
      if (fail) expect(values['${scope}onboarding_undo'], isNotNull);
      fail = false;
      await pending;
      final reopened = prefs(() => true);
      expect(await reopened.isDone(), isFalse);
      expect(
        (await reopened.readSetup())!.shopName,
        replace ? 'New login' : 'Original',
      );
      expect(values['${scope}onboarding_undo'], isNull);
      expect(values['${scope}onboarding_v1_done'], isNull);
    });
  }

  test(
    'T08 verified migration is idempotent and retains pending source',
    () async {
      values.addAll({legacyName: 'Edited', legacyPending: '1'});
      expect(await store.load(), isNull);
      await hydrate(store);
      final committed = values[key];
      await hydrate(create());
      expect(await create().load(), edit);
      expect(await create().loadServerSnapshot(), remote);
      expect(values[key], committed);
      expect(values[legacyName], 'Edited');
      expect(values[legacyPending], '1');
    },
  );

  test('T11 interrupted migration can retry without altering source', () async {
    values.addAll({legacyName: 'Edited', legacyPending: '1'});
    fail = true;
    await expectLater(hydrate(store), throwsStateError);
    expect(values[key], isNull);
    expect(values[legacyPending], '1');
    fail = false;
    await hydrate(create());
    expect(await create().load(), edit);
  });

  test(
    'T11 a failed replacement leaves the verified record readable',
    () async {
      await store.save(edit);
      fail = true;
      await expectLater(store.save(remote), throwsStateError);
      expect(await create().load(), edit);
    },
  );

  for (final raw in ['{bad json', '{"version":2}']) {
    test(
      'corrupt or unsupported envelope is not silently replaced: $raw',
      () async {
        values[key] = raw;
        await expectLater(store.load(), throwsFormatException);
        await expectLater(hydrate(store), throwsFormatException);
        expect(values[key], raw);
      },
    );
  }

  test(
    'T10 local edit while GET waits and older snapshot after newer GET',
    () async {
      final response = Completer<void>();
      final older = response.future.then((_) => hydrate(store));
      await store.save(edit);
      const newer = ShopProfile(shopName: 'Newer');
      await hydrate(create(), snapshot: newer, at: DateTime.utc(2027));
      response.complete();
      await older;
      expect(await store.load(), edit);
      expect(await store.loadServerSnapshot(), newer);
    },
  );

  test(
    'T13/T14 old write rolls back before recreated store can commit',
    () async {
      await store.save(edit);
      writing = Completer<void>();
      release = Completer<void>();
      final stale = hydrate(store);
      final failed = expectLater(stale, throwsStateError);
      await writing!.future;
      active = false;
      final next = create(guard: () => true);
      final newEdit = edit.copyWith(shopName: 'New login');
      final newWrite = next.save(newEdit);
      release!.complete();
      await failed;
      await newWrite;
      expect(await next.load(), newEdit);
      expect(await next.loadServerSnapshot(), isNull);
    },
  );

  test('account A to B and back uses independent envelopes', () async {
    await store.save(edit);
    final other = create(namespace: 'other.');
    expect(await other.load(), isNull);
    await other.save(remote);
    expect(await create().load(), edit);
    expect(await other.load(), remote);
  });
}
