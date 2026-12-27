import 'package:intl/intl.dart';

/// Định dạng tiền VND (số nguyên, không dùng double).
///
/// Dùng `intl` với locale `vi_VN` để nhóm hàng nghìn, rồi ép dấu ngăn cách
/// về `.` để mọi máy đều hiện `1.250.000` — không phụ thuộc locale thiết bị.
abstract final class MoneyFormat {
  static final NumberFormat _decimal = NumberFormat.decimalPattern('vi_VN');

  static const String symbol = '₫';

  /// Giới hạn số nguyên VND an toàn khớp Backend (`Number.MAX_SAFE_INTEGER`, 2^53 - 1).
  static const int maxSafeVnd = 9007199254740991;

  /// Đọc số tiền VND nguyên dương từ văn bản gốc người dùng nhập/dán.
  /// Chỉ chấp nhận chuỗi chữ số thuần hoặc dấu phân nhóm hàng nghìn hợp lệ
  /// (`.` hoặc `,` nhóm đúng 3 chữ số, không bắt đầu bằng `0`, vd `350.000`,
  /// `9.007.199.254.740.991`).
  /// Trả `null` cho phần thập phân (`100.5`, `0.500`), số âm (`-100`),
  /// ký pháp mũ (`1e20`), bằng `0`, hoặc vượt `9007199254740991`.
  static int? parseStrictPositiveVnd(String text) {
    final normalized = text.trim().replaceAll(RegExp(r'[\s₫]'), '');
    if (normalized.isEmpty) return null;

    final String digitsOnly;
    if (RegExp(r'^\d+$').hasMatch(normalized)) {
      digitsOnly = normalized;
    } else if (RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$').hasMatch(normalized)) {
      digitsOnly = normalized.replaceAll('.', '');
    } else if (RegExp(r'^[1-9]\d{0,2}(,\d{3})+$').hasMatch(normalized)) {
      digitsOnly = normalized.replaceAll(',', '');
    } else {
      return null;
    }

    final parsed = int.tryParse(digitsOnly);
    if (parsed == null || parsed <= 0 || parsed > maxSafeVnd) {
      return null;
    }
    return parsed;
  }

  /// `1250000` → `1.250.000 ₫`. Số âm: `-1.250.000 ₫`.
  static String format(int amount) {
    final sign = amount < 0 ? '-' : '';
    return '$sign${group(amount.abs())} $symbol';
  }

  /// Phần số cho ô nhập, không kèm ký hiệu: `1250000` → `1.250.000`.
  static String group(int amount) {
    final raw = _decimal.format(amount.abs());
    return raw.replaceAll(RegExp(r'[,\s\u00A0\u202F]'), '.');
  }

  /// `1.250.000` → `1250000`. Rỗng → null. Cắt ở 15 chữ số để không tràn int.
  static int? parseDigits(String text) {
    final digits = text.replaceAll(RegExp('[^0-9]'), '');
    if (digits.isEmpty) return null;
    final capped = digits.length > 15 ? digits.substring(0, 15) : digits;
    return int.tryParse(capped);
  }
}
