/// Kiểm tra họ tên chủ hộ. Dart thuần.
abstract final class NameValidator {
  static const int minLength = 2;
  static const int maxLength = 60;

  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _hasLetter = RegExp(r'\p{L}', unicode: true);

  /// Bỏ khoảng trắng thừa, viết hoa chữ đầu mỗi từ, phần còn lại viết thường:
  /// `"  nguyễn   VĂN an "` → `"Nguyễn Văn An"`.
  static String normalize(String input) {
    final words = input.trim().split(_spaces).where((w) => w.isNotEmpty);
    return words
        .map((w) {
          final first = String.fromCharCode(w.runes.first);
          return first.toUpperCase() + w.substring(first.length).toLowerCase();
        })
        .join(' ');
  }

  /// `null` = hợp lệ; ngược lại là câu báo lỗi đơn giản.
  static String? error(String input) {
    final name = normalize(input);
    if (name.isEmpty) return 'Bạn nhập họ và tên nhé';
    if (name.runes.length < minLength) return 'Họ và tên cần từ 2 ký tự';
    if (name.runes.length > maxLength) return 'Họ và tên tối đa 60 ký tự';
    if (!_hasLetter.hasMatch(name)) return 'Họ và tên cần có chữ, không chỉ số';
    return null;
  }

  static bool isValid(String input) => error(input) == null;
}

/// Kiểm tra mã số thuế (không bắt buộc). Chỉ kiểm độ dài và chữ số; chưa
/// kiểm số cuối (checksum) vì máy chủ mới là nơi xác minh với cơ quan thuế.
abstract final class TaxCodeValidator {
  static const String errorMessage = 'Mã số thuế gồm 10 hoặc 13 số';

  static final RegExp _separators = RegExp(r'[\s\-.]');
  static final RegExp _digits = RegExp(r'^(?:[0-9]{10}|[0-9]{13})$');

  /// Bỏ khoảng trắng, dấu gạch, dấu chấm: `0101234567-001` → `0101234567001`.
  static String strip(String input) => input.replaceAll(_separators, '');

  /// Rỗng thì hợp lệ (bỏ qua). Có nhập thì phải đủ 10 hoặc 13 số.
  static String? error(String input) {
    final s = strip(input);
    if (s.isEmpty) return null;
    return _digits.hasMatch(s) ? null : errorMessage;
  }

  /// Giá trị gửi lên máy chủ: chỉ chữ số, hoặc `null` nếu bỏ trống / sai.
  static String? clean(String input) {
    final s = strip(input);
    return s.isNotEmpty && _digits.hasMatch(s) ? s : null;
  }
}
