/// Hợp đồng lưu/đọc cài đặt ngân hàng. Dart thuần: không Flutter, không drift.
///
/// Ba trường: [bankBin], [accountNumber], [accountName]. Mặc định chuỗi rỗng.
/// Không seed số tài khoản mẫu.
library;

/// Cài đặt ngân hàng hiện tại.
final class BankSettings {
  const BankSettings({
    this.bankBin = '',
    this.accountNumber = '',
    this.accountName = '',
  });

  /// BIN ngân hàng (ví dụ '970415'). Rỗng = chưa cài.
  final String bankBin;

  /// Số tài khoản. Rỗng = chưa cài.
  final String accountNumber;

  /// Tên chủ tài khoản. Rỗng = chưa cài.
  final String accountName;

  /// Tất cả 3 trường đều không rỗng và không toàn khoảng trắng.
  bool get isComplete =>
      bankBin.trim().isNotEmpty &&
      accountNumber.trim().isNotEmpty &&
      accountName.trim().isNotEmpty;

  BankSettings copyWith({
    String? bankBin,
    String? accountNumber,
    String? accountName,
  }) => BankSettings(
    bankBin: bankBin ?? this.bankBin,
    accountNumber: accountNumber ?? this.accountNumber,
    accountName: accountName ?? this.accountName,
  );

  @override
  bool operator ==(Object other) =>
      other is BankSettings &&
      other.bankBin == bankBin &&
      other.accountNumber == accountNumber &&
      other.accountName == accountName;

  @override
  int get hashCode => Object.hash(bankBin, accountNumber, accountName);

  @override
  String toString() =>
      'BankSettings(bin: $bankBin, account: $accountNumber, name: $accountName)';
}

/// Port đọc/ghi cài đặt ngân hàng. Dart thuần.
abstract interface class BankSettingsStore {
  Future<BankSettings> load();
  Future<void> save(BankSettings settings);
}
