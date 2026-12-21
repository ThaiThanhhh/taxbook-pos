/// Hợp đồng lưu/đọc Tùy chỉnh ngân hàng. Dart thuần: không Flutter, không drift.
///
/// Trường: [bankBin], [accountNumber], [accountName], [qrImageBase64].
/// Mặc định chuỗi rỗng. Không seed số tài khoản mẫu.
library;

/// Tùy chỉnh ngân hàng hiện tại.
final class BankSettings {
  const BankSettings({
    this.bankBin = '',
    this.accountNumber = '',
    this.accountName = '',
    this.qrImageBase64 = '',
    this.pendingSync = false,
  });

  /// BIN ngân hàng (ví dụ '970415'). Rỗng = chưa cài.
  final String bankBin;

  /// Số tài khoản. Rỗng = chưa cài.
  final String accountNumber;

  /// Tên chủ tài khoản. Rỗng = chưa cài.
  final String accountName;

  /// Ảnh QR do quán tải lên, nén JPEG rồi mã hóa base64. Rỗng = chưa có.
  final String qrImageBase64;

  /// true = đã lưu máy nhưng chưa đồng bộ lên server.
  final bool pendingSync;

  /// Ba trường chữ đều không rỗng và không toàn khoảng trắng.
  bool get isComplete =>
      bankBin.trim().isNotEmpty &&
      accountNumber.trim().isNotEmpty &&
      accountName.trim().isNotEmpty;

  BankSettings copyWith({
    String? bankBin,
    String? accountNumber,
    String? accountName,
    String? qrImageBase64,
    bool? pendingSync,
  }) => BankSettings(
    bankBin: bankBin ?? this.bankBin,
    accountNumber: accountNumber ?? this.accountNumber,
    accountName: accountName ?? this.accountName,
    qrImageBase64: qrImageBase64 ?? this.qrImageBase64,
    pendingSync: pendingSync ?? this.pendingSync,
  );

  @override
  bool operator ==(Object other) =>
      other is BankSettings &&
      other.bankBin == bankBin &&
      other.accountNumber == accountNumber &&
      other.accountName == accountName &&
      other.qrImageBase64 == qrImageBase64 &&
      other.pendingSync == pendingSync;

  @override
  int get hashCode => Object.hash(
    bankBin,
    accountNumber,
    accountName,
    qrImageBase64,
    pendingSync,
  );

  @override
  String toString() =>
      'BankSettings(bin: $bankBin, account: $accountNumber, name: $accountName, '
      'qr: ${qrImageBase64.isEmpty ? "none" : "${qrImageBase64.length}b"}, '
      'pendingSync: $pendingSync)';
}

/// Port đọc/ghi Tùy chỉnh ngân hàng. Dart thuần.
abstract interface class BankSettingsStore {
  Future<BankSettings> load();
  Future<void> save(BankSettings settings);

  /// Backend đã nhận bản mới nhất → hạ cờ `pendingSync`.
  Future<void> markSynced();
}
