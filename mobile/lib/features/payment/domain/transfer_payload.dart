/// F10 – tạo chuỗi payload cho QR chuyển khoản. Dart thuần.
///
/// **Chưa quét bằng app ngân hàng thật. Demo khách chỉ tiền mặt cho đến khi
/// format payload được xác nhận với nhóm backend.**
///
/// Format: `<bankBin>|<accountNumber>|<accountName>|<amountVnd>|<addInfo>`
/// Tên hàm là `transferPayloadText`, không phải VietQR — không bịa EMV format.
library;

/// Lỗi đầu vào của [transferPayloadText].
enum TransferPayloadError implements Exception {
  /// [amountVnd] phải ≥ 1.
  amountNotPositive,
}

/// Tạo chuỗi text payload cho QR chuyển khoản.
///
/// Trả `null` khi bất kỳ trường nào trong 3 trường tài khoản
/// ([bankBin], [accountNumber], [accountName]) rỗng hoặc toàn khoảng trắng.
///
/// Ném [TransferPayloadError.amountNotPositive] khi [amountVnd] < 1.
///
/// [addInfo] là nội dung chuyển khoản (ví dụ số phiếu); có thể rỗng.
String? transferPayloadText({
  required String bankBin,
  required String accountNumber,
  required String accountName,
  required int amountVnd,
  required String addInfo,
}) {
  if (amountVnd < 1) {
    throw TransferPayloadError.amountNotPositive;
  }
  if (bankBin.trim().isEmpty ||
      accountNumber.trim().isEmpty ||
      accountName.trim().isEmpty) {
    return null;
  }
  // Ghép text đơn giản: không bịa EMV/VietQR format nếu chưa khóa bằng fixture.
  // amountVnd là số nguyên không dấu chấm.
  return '$bankBin|$accountNumber|$accountName|$amountVnd|$addInfo';
}
