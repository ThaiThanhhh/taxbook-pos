import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/vnd_live_group_formatter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const formatter = VndLiveGroupFormatter();

  TextEditingValue apply(String oldText, String newText, {int? cursor}) {
    return formatter.formatEditUpdate(
      TextEditingValue(
        text: oldText,
        selection: TextSelection.collapsed(offset: oldText.length),
      ),
      TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: cursor ?? newText.length),
      ),
    );
  }

  group('VndLiveGroupFormatter', () {
    test('tự chèn dấu chấm ngăn cách mỗi 3 chữ số khi nhập số tăng dần', () {
      expect(apply('', '350').text, '350');
      expect(apply('350', '3500').text, '3.500');
      expect(apply('3.500', '3.50000').text, '350.000');
      expect(apply('', '1000000000').text, '1.000.000.000');
      expect(apply('', '9007199254740991').text, '9.007.199.254.740.991');
      expect(
        MoneyFormat.parseStrictPositiveVnd(apply('', '9007199254740991').text),
        9007199254740991,
      );
    });

    test(
      'không cắt số vượt trần 9007199254740992 và giữ nguyên chuỗi sai để validator chặn',
      () {
        final overflow = apply('', '9007199254740992');
        expect(overflow.text, '9.007.199.254.740.992');
        expect(MoneyFormat.parseStrictPositiveVnd(overflow.text), isNull);

        expect(apply('', '100.5').text, '100.5');
        expect(apply('100.5', '0.500').text, '0.500');
        expect(apply('', '0.500').text, '0.500');
        expect(apply('100.5', '12.34').text, '12.34');
        expect(apply('', '-100').text, '-100');
        expect(apply('', '1e20').text, '1e20');
        expect(apply('', '100₫5').text, '100₫5');
        expect(apply('', '1 2').text, '1 2');
      },
    );

    test('giữ đúng vị trí con trỏ khi xóa chữ số và xử lý số 0 đầu', () {
      expect(apply('350.000', '350.00').text, '35.000');
      expect(apply('0', '05').text, '5');
      expect(apply('', '0').text, '0');

      final editedMid = apply('1.000.000', '1.5000.000', cursor: 3);
      expect(editedMid.text, '15.000.000');
      expect(editedMid.selection.baseOffset, 2);
    });
  });
}
