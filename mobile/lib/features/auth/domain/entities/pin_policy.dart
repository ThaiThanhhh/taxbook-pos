/// Quy tắc mã PIN 6 số. Dart thuần, dùng chung cho app và bản giả.
abstract final class PinPolicy {
  static const int length = 6;
  static const String overflowMessage = 'Chỉ nhập 6 số';

  /// Sai PIN hiện tại (khi đổi số) tối đa bấy nhiêu lần trước khi bị khóa.
  static const int maxAttempts = 5;

  /// Thời gian khóa chức năng đổi số.
  static const Duration lockDuration = Duration(minutes: 15);

  /// Đúng 6 chữ số.
  static bool isFormat(String pin) => _six.hasMatch(pin);

  static final RegExp _six = RegExp(r'^[0-9]{6}$');

  /// PIN quá dễ đoán. Chỉ xét PIN đúng định dạng.
  ///
  /// - cả 6 số giống nhau (000000, 111111)
  /// - dãy tăng/giảm liên tiếp, kể cả vòng 9→0 (123456, 654321, 890123)
  /// - lặp khối 2 hoặc 3 số (121212, 123123, 112112)
  /// - từng cặp số giống nhau (112233, 001122)
  /// - ngày-tháng-năm sinh dạng ddMMyy hợp lệ (010190, 150385)
  /// - vài dãy bàn phím quen thuộc (159753, 147258…)
  static bool isWeak(String pin) {
    if (!isFormat(pin)) return false;
    final d = [for (final c in pin.codeUnits) c - 0x30];

    if (d.every((x) => x == d[0])) return true;
    if (_stepsBy(d, 1) || _stepsBy(d, 9)) return true;
    if (_repeats(d, 2) || _repeats(d, 3)) return true;
    if (d[0] == d[1] && d[2] == d[3] && d[4] == d[5]) return true;
    if (_looksLikeDate(d)) return true;
    return _keyboardRuns.contains(pin);
  }

  /// Mỗi số hơn số trước [step] đơn vị (mod 10). step 1 = tăng, 9 = giảm.
  static bool _stepsBy(List<int> d, int step) {
    for (var i = 1; i < d.length; i++) {
      if ((d[i - 1] + step) % 10 != d[i]) return false;
    }
    return true;
  }

  static bool _repeats(List<int> d, int period) {
    for (var i = period; i < d.length; i++) {
      if (d[i] != d[i - period]) return false;
    }
    return true;
  }

  static bool _looksLikeDate(List<int> d) {
    final day = d[0] * 10 + d[1];
    final month = d[2] * 10 + d[3];
    if (month < 1 || month > 12 || day < 1) return false;
    const days = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    return day <= days[month - 1];
  }

  static const Set<String> _keyboardRuns = {
    '159753',
    '147258',
    '258369',
    '369258',
    '789456',
    '789123',
    '456456',
  };
}
