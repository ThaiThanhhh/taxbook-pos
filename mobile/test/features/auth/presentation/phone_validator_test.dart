import 'package:dt13_pos/features/auth/presentation/utils/phone_mask.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PhoneValidator.normalize', () {
    final cases = <String, String?>{
      // đúng
      '0901234567': '0901234567',
      '0351234567': '0351234567',
      '0561234567': '0561234567',
      '0771234567': '0771234567',
      '0831234567': '0831234567',
      // +84 → 0
      '+84901234567': '0901234567',
      // khoảng trắng, dấu chấm
      '090 123 4567': '0901234567',
      '090.123.4567': '0901234567',
      ' +84 90 123 4567 ': '0901234567',
      // sai đầu số
      '0201234567': null,
      '0401234567': null,
      '0601234567': null,
      '0101234567': null,
      '1901234567': null,
      // sai độ dài
      '090123456': null,
      '09012345678': null,
      '+8490123456': null,
      '+849012345678': null,
      // rỗng, không phải số
      '': null,
      '   ': null,
      'abcdefghij': null,
      '090123456a': null,
    };

    cases.forEach((input, expected) {
      test('"$input" → ${expected ?? 'không hợp lệ'}', () {
        expect(PhoneValidator.normalize(input), expected);
        expect(PhoneValidator.isValid(input), expected != null);
      });
    });
  });

  group('PhoneValidator.hasFormatError (đang gõ bằng numpad)', () {
    test('rỗng hoặc đang gõ đúng → chưa báo lỗi', () {
      for (final s in ['', '0', '09', '090', '0901234', '090123456']) {
        expect(PhoneValidator.hasFormatError(s), isFalse, reason: s);
      }
    });

    test('số đầu khác 0 hoặc sai đầu số → báo lỗi ngay', () {
      for (final s in ['1', '9', '02', '04', '01']) {
        expect(PhoneValidator.hasFormatError(s), isTrue, reason: s);
      }
    });

    test('đủ 10 số hợp lệ → không lỗi', () {
      expect(PhoneValidator.hasFormatError('0901234567'), isFalse);
    });
  });

  group('PhoneValidator.group', () {
    test('nhóm 3-3-4 và nhóm dần khi gõ', () {
      expect(PhoneValidator.group(''), '');
      expect(PhoneValidator.group('09'), '09');
      expect(PhoneValidator.group('0901'), '090 1');
      expect(PhoneValidator.group('0901234567'), '090 123 4567');
    });
  });

  group('PhoneMask', () {
    test('090****567, không lộ số giữa', () {
      expect(PhoneMask.mask('0901234567'), '090****567');
      expect(PhoneMask.mask('0901234567'), isNot(contains('1234')));
    });
  });
}
