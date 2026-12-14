import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_settings_provider.g.dart';

/// Khoá lưu trong SecureStorage.
abstract final class BankSettingsKeys {
  static const String bankBin = 'dt13_pos.bank_bin';
  static const String accountNumber = 'dt13_pos.bank_account_number';
  static const String accountName = 'dt13_pos.bank_account_name';
}

/// Implementation dùng [FlutterSecureStorage].
///
/// Mặc định trả chuỗi rỗng khi khoá chưa tồn tại — không seed số mẫu.
final class SecureBankSettingsStore implements BankSettingsStore {
  const SecureBankSettingsStore({
    this.storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  });

  final FlutterSecureStorage storage;

  @override
  Future<BankSettings> load() async {
    final bin = await storage.read(key: BankSettingsKeys.bankBin) ?? '';
    final account =
        await storage.read(key: BankSettingsKeys.accountNumber) ?? '';
    final name = await storage.read(key: BankSettingsKeys.accountName) ?? '';
    return BankSettings(
      bankBin: bin,
      accountNumber: account,
      accountName: name,
    );
  }

  @override
  Future<void> save(BankSettings settings) async {
    await storage.write(
      key: BankSettingsKeys.bankBin,
      value: settings.bankBin,
    );
    await storage.write(
      key: BankSettingsKeys.accountNumber,
      value: settings.accountNumber,
    );
    await storage.write(
      key: BankSettingsKeys.accountName,
      value: settings.accountName,
    );
  }
}

/// Provider cho [BankSettingsStore]. Override trong test bằng fake.
@Riverpod(keepAlive: true)
BankSettingsStore bankSettingsStore(Ref ref) =>
    const SecureBankSettingsStore();

/// Trạng thái cài đặt ngân hàng: load từ store, cập nhật khi lưu.
///
/// Dùng [AsyncNotifier] vì load() là async. UI watch provider này để hiện
/// form hoặc skeleton.
@riverpod
class BankSettingsNotifier extends _$BankSettingsNotifier {
  @override
  Future<BankSettings> build() =>
      ref.watch(bankSettingsStoreProvider).load();

  /// Lưu và cập nhật state.
  Future<void> save(BankSettings settings) async {
    await ref.read(bankSettingsStoreProvider).save(settings);
    state = AsyncData(settings);
  }
}
