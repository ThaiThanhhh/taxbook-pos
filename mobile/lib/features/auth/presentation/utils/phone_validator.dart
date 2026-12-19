/// Kiểm tra và chuẩn hóa số điện thoại Việt Nam. Dart thuần.
abstract final class PhoneValidator {
  static const String errorMessage = 'Số điện thoại gồm 10 số, bắt đầu bằng 0';
  static const String overflowMessage = 'Số điện thoại chỉ gồm 10 số';

  /// Đầu số hợp lệ (2 số đầu).
  static const Set<String> prefixes = {'03', '05', '07', '08', '09'};

  static const int length = 10;

  static final RegExp _ignored = RegExp(r'[\s.]');
  static final RegExp _tenDigits = RegExp(r'^[0-9]{10}$');

  /// Nhận `0xxxxxxxxx` hoặc `+84xxxxxxxxx` (cho phép khoảng trắng, dấu chấm).
  /// Trả `0xxxxxxxxx`, hoặc `null` nếu không hợp lệ.
  static String? normalize(String input) {
    var s = input.replaceAll(_ignored, '');
    if (s.startsWith('+84')) s = '0${s.substring(3)}';
    if (!_tenDigits.hasMatch(s)) return null;
    return prefixes.contains(s.substring(0, 2)) ? s : null;
  }

  static bool isValid(String input) => normalize(input) != null;

  /// Báo lỗi sớm khi người dùng đang gõ bằng bàn phím số: sai số đầu hoặc
  /// sai đầu số. Chưa gõ đủ nhưng chưa sai thì không báo.
  static bool hasFormatError(String digits) {
    if (digits.isEmpty) return false;
    if (!digits.startsWith('0')) return true;
    if (digits.length >= 2 && !prefixes.contains(digits.substring(0, 2))) {
      return true;
    }
    return digits.length == length && !isValid(digits);
  }

  /// `0901234567` → `090 123 4567` (gõ tới đâu nhóm tới đó).
  static String group(String digits) {
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 3 || i == 6) b.write(' ');
      b.write(digits[i]);
    }
    return b.toString();
  }
}
