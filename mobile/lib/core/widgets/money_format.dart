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
  static const double _maxSafeVndDouble = 9007199254740991.0;

  /// Khớp cú pháp số tiền VND gốc trước khi bỏ dấu phân nhóm hay ký hiệu `₫`:
  /// - Cho phép khoảng trắng hai đầu (được `trim()` trước) và tối đa 1 ký hiệu `₫` ở cuối.
  /// - Chỉ cho phép chữ số ASCII thuần hoặc dấu phân nhóm hàng nghìn `.`/`,` đúng 3 chữ số
  ///   (nhóm đầu không bắt đầu bằng `0`, vd `350.000`, `9.007.199.254.740.991 ₫`).
  /// - Chặn ký tự/khoảng trắng chen giữa (`100₫5`, `1 2`), lặp ký hiệu (`100₫₫`),
  ///   phần thập phân (`100.5`, `0.500`), số âm (`-100`), ký pháp mũ (`1e20`).
  static final RegExp _strictPositiveVndPattern = RegExp(
    r'^([0-9]+|[1-9][0-9]{0,2}(?:\.[0-9]{3})+|[1-9][0-9]{0,2}(?:,[0-9]{3})+)(?:[ \u00A0]*₫)?$',
  );

  /// Đọc số tiền VND nguyên dương từ văn bản gốc người dùng nhập/dán.
  /// Kiểm tra cú pháp nguyên bản trước khi loại dấu phân nhóm hợp lệ và ký hiệu `₫`.
  /// Trả `null` nếu sai cú pháp, bằng `0`, hoặc vượt `9007199254740991`.
  static int? parseStrictPositiveVnd(String text) {
    final trimmed = text.trim();
    final match = _strictPositiveVndPattern.firstMatch(trimmed);
    if (match == null) return null;

    final rawNumber = match.group(1)!;
    final digitsOnly = rawNumber.replaceAll(RegExp('[.,]'), '');

    final parsed = int.tryParse(digitsOnly);
    if (parsed == null || parsed <= 0 || parsed > maxSafeVnd) {
      return null;
    }
    return parsed;
  }

  /// Đọc số nguyên VND từ JSON: chặn số thập phân lẻ, NaN/Infinity và giá trị
  /// vượt `±maxSafeVnd` trước khi gọi `toInt()`.
  static int parseJsonInt(
    Object? value, {
    required String field,
    bool allowNegative = false,
  }) {
    final minInt = allowNegative ? -maxSafeVnd : 0;
    final minDouble = allowNegative ? -_maxSafeVndDouble : 0.0;
    if (value is int) {
      if (value < minInt || value > maxSafeVnd) {
        throw FormatException(
          'Trường "$field" vượt giới hạn số nguyên an toàn ($minInt..$maxSafeVnd).',
        );
      }
      return value;
    }
    if (value is double) {
      if (!value.isFinite ||
          value < minDouble ||
          value > _maxSafeVndDouble ||
          value != value.truncateToDouble()) {
        throw FormatException(
          'Trường "$field" phải là số nguyên hợp lệ ($minInt..$maxSafeVnd).',
        );
      }
      return value.toInt();
    }
    throw FormatException('Trường "$field" phải là số nguyên VND hợp lệ.');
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
