import 'package:flutter/services.dart';

/// Tự động chèn dấu `.` ngăn cách mỗi 3 chữ số khi người dùng nhập số tiền VND
/// (vd `1000000000` → `1.000.000.000`), nhưng **không tự cắt hay sửa ký tự sai**
/// như `100.5`, `0.500`, `-100`, `1e20` hoặc số vượt trần để bộ kiểm tra nghiêm
/// ngặt vẫn bắt và báo lỗi chính xác.
class VndLiveGroupFormatter extends TextInputFormatter {
  const VndLiveGroupFormatter();

  static final RegExp _allowedChars = RegExp(r'^[0-9.]+$');
  static final RegExp _groupedPattern = RegExp(
    r'^[1-9][0-9]{0,2}(?:\.[0-9]{3})+$',
  );
  static final RegExp _validPriorText = RegExp(
    r'^(?:|[0-9]+|[1-9][0-9]{0,2}(?:\.[0-9]{3})+)$',
  );

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;

    // Giữ nguyên chuỗi có ký tự lạ (-, e, khoảng trắng, chữ...) hoặc số thập phân '0.xxx'
    // để validator từ chối.
    if (!_allowedChars.hasMatch(text) || text.startsWith('0.')) {
      return newValue;
    }

    final oldDots = '.'.allMatches(oldValue.text).length;
    final newDots = '.'.allMatches(text).length;

    // Nếu có dấu '.' không phải nhóm nghìn chuẩn (vd '100.5', hoặc thay trực tiếp từ
    // chuỗi lỗi cũ sang chuỗi có dấu '.'), giữ nguyên để validator báo lỗi số thập phân.
    if (newDots > 0 &&
        !_groupedPattern.hasMatch(text) &&
        (newDots > oldDots || !_validPriorText.hasMatch(oldValue.text))) {
      return newValue;
    }

    final selectionEnd = newValue.selection.end.clamp(0, text.length);
    var digitsBeforeCursor = 0;
    for (var i = 0; i < selectionEnd; i++) {
      final code = text.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        digitsBeforeCursor++;
      }
    }

    var digits = text.replaceAll('.', '');
    if (digits.isEmpty) return newValue;

    final originalLength = digits.length;
    digits = digits.replaceFirst(RegExp(r'^0+(?=[0-9])'), '');
    final trimmedLeadingZeros = originalLength - digits.length;
    if (trimmedLeadingZeros > 0) {
      digitsBeforeCursor = (digitsBeforeCursor - trimmedLeadingZeros).clamp(
        0,
        digits.length,
      );
    }

    final formatted = groupDigits(digits);
    var newCursor = 0;
    var seenDigits = 0;
    while (newCursor < formatted.length && seenDigits < digitsBeforeCursor) {
      final code = formatted.codeUnitAt(newCursor);
      if (code >= 48 && code <= 57) {
        seenDigits++;
      }
      newCursor++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: newCursor),
    );
  }

  static String groupDigits(String digits) {
    final buffer = StringBuffer();
    final len = digits.length;
    for (var i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
