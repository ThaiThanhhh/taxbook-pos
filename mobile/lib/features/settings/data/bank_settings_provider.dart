import 'package:dt13_pos/core/db/current_account.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_settings_provider.g.dart';

/// Tiền tố khoá. Khóa thật = `$_prefix<accountId>.<tên trường>`.
/// Test truyền prefix khác để tránh xung đột giữa tài khoản.
abstract final class BankSettingsKeys {
  static const String _prefix = 'dt13_pos.';
  static String bankBin(String accountId) => '$_prefix$accountId.bank_bin';
  static String accountNumber(String accountId) =>
      '$_prefix$accountId.bank_account_number';
  static String accountName(String accountId) =>
      '$_prefix$accountId.bank_account_name';
  static String qrImage(String accountId) => '$_prefix$accountId.bank_qr_image';
  static String pendingSync(String accountId) =>
      '$_prefix$accountId.bank_pending_sync';
}

/// Implementation dùng [FlutterSecureStorage], khóa theo [accountId].
///
/// Mặc định trả chuỗi rỗng khi khoá chưa tồn tại — không seed số mẫu.
final class SecureBankSettingsStore implements BankSettingsStore {
  const SecureBankSettingsStore(this.accountId);

  final String accountId;

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  @override
  Future<BankSettings> load() async {
    final bin =
        await _storage.read(key: BankSettingsKeys.bankBin(accountId)) ?? '';
    final account =
        await _storage.read(key: BankSettingsKeys.accountNumber(accountId)) ??
        '';
    final name =
        await _storage.read(key: BankSettingsKeys.accountName(accountId)) ?? '';
    final qr =
        await _storage.read(key: BankSettingsKeys.qrImage(accountId)) ?? '';
    final pending = await _storage.read(
      key: BankSettingsKeys.pendingSync(accountId),
    );
    return BankSettings(
      bankBin: bin,
      accountNumber: account,
      accountName: name,
      qrImageBase64: qr,
      pendingSync: pending == '1',
    );
  }

  @override
  Future<void> save(BankSettings settings) async {
    await _storage.write(
      key: BankSettingsKeys.bankBin(accountId),
      value: settings.bankBin,
    );
    await _storage.write(
      key: BankSettingsKeys.accountNumber(accountId),
      value: settings.accountNumber,
    );
    await _storage.write(
      key: BankSettingsKeys.accountName(accountId),
      value: settings.accountName,
    );
    await _storage.write(
      key: BankSettingsKeys.qrImage(accountId),
      value: settings.qrImageBase64,
    );
    await _storage.write(
      key: BankSettingsKeys.pendingSync(accountId),
      value: '1',
    );
  }

  @override
  Future<void> markSynced() async {
    await _storage.write(
      key: BankSettingsKeys.pendingSync(accountId),
      value: '0',
    );
  }
}

/// Provider cho [BankSettingsStore]. Override trong test bằng fake.
/// [currentAccountIdProvider] cho biết tài khoản hiện tại; nếu chưa đăng nhập
/// trả [MemoryBankSettingsStore] rỗng để không throw.
@Riverpod(keepAlive: true)
BankSettingsStore bankSettingsStore(Ref ref) {
  final accountId = ref.watch(currentAccountIdProvider);
  if (accountId == null) return MemoryBankSettingsStore();
  return SecureBankSettingsStore(accountId);
}

/// Store trong RAM, dùng cho test và tình huống chưa đăng nhập.
final class MemoryBankSettingsStore implements BankSettingsStore {
  MemoryBankSettingsStore([BankSettings initial = const BankSettings()])
    : _current = initial;

  BankSettings _current;

  @override
  Future<BankSettings> load() async => _current;

  @override
  Future<void> save(BankSettings settings) async =>
      _current = settings.copyWith(pendingSync: true);

  @override
  Future<void> markSynced() async =>
      _current = _current.copyWith(pendingSync: false);
}

/// Trạng thái cài đặt ngân hàng: load từ store, cập nhật khi lưu.
/// Reset khi tài khoản thay đổi (phụ thuộc vào [bankSettingsStoreProvider]
/// mà provider đó phụ thuộc [currentAccountIdProvider]).
@riverpod
class BankSettingsNotifier extends _$BankSettingsNotifier {
  @override
  Future<BankSettings> build() => ref.watch(bankSettingsStoreProvider).load();

  /// Lưu và cập nhật state. Cắm cờ pendingSync để worker đồng bộ sau.
  Future<void> save(BankSettings settings) async {
    final toSave = settings.copyWith(pendingSync: true);
    await ref.read(bankSettingsStoreProvider).save(toSave);
    state = AsyncData(toSave);
  }
}
