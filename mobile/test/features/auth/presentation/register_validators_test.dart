import 'package:dt13_pos/features/auth/presentation/utils/register_validators.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NameValidator', () {
    test('tên hợp lệ → null', () {
      for (final ok in [
        'Lan',
        'Nguyễn Thị Lan',
        'nguyễn thị lan',
        'Đặng Văn Ơn',
        'Trần  Văn   Bình',
        '  Lê Hoa  ',
        'A B',
        'Nguyễn Văn A 2',
      ]) {
        expect(NameValidator.error(ok), isNull, reason: ok);
      }
    });

    test('rỗng / chỉ khoảng trắng → nhắc nhập', () {
      expect(NameValidator.error(''), 'Bạn nhập họ và tên nhé');
      expect(NameValidator.error('    '), 'Bạn nhập họ và tên nhé');
    });

    test('1 ký tự → quá ngắn (cần ≥ 2)', () {
      expect(NameValidator.error('A'), 'Họ và tên cần từ 2 ký tự');
      expect(NameValidator.error(' B '), 'Họ và tên cần từ 2 ký tự');
    });

    test('đúng 2 ký tự và đúng 60 ký tự → hợp lệ; 61 → quá dài', () {
      expect(NameValidator.error('Lê'), isNull);
      expect(NameValidator.error('a' * 60), isNull);
      expect(NameValidator.error('a' * 61), 'Họ và tên tối đa 60 ký tự');
    });

    test('toàn số (hoặc số và ký hiệu) → bị chặn', () {
      for (final bad in [
        '12',
        '123456',
        '0901234567',
        '1 2 3',
        '12-34',
        '!!',
      ]) {
        expect(
          NameValidator.error(bad),
          'Họ và tên cần có chữ, không chỉ số',
          reason: bad,
        );
      }
    });

    test('đếm theo ký tự, không theo byte: 60 chữ có dấu vẫn hợp lệ', () {
      expect(NameValidator.error('ễ' * 60), isNull);
      expect(NameValidator.error('ễ' * 61), isNotNull);
    });

    test('normalize: hoa đầu từ, gộp khoảng trắng, còn lại viết thường', () {
      expect(NameValidator.normalize('  nguyễn   VĂN an '), 'Nguyễn Văn An');
      expect(NameValidator.normalize('đặng thị ƠN'), 'Đặng Thị Ơn');
      expect(NameValidator.normalize(''), '');
      expect(NameValidator.normalize('   '), '');
    });
  });

  group('TaxCodeValidator', () {
    test('rỗng → hợp lệ và bỏ qua (clean = null)', () {
      expect(TaxCodeValidator.error(''), isNull);
      expect(TaxCodeValidator.error('   '), isNull);
      expect(TaxCodeValidator.clean(''), isNull);
    });

    test('10 số và 13 số → hợp lệ', () {
      expect(TaxCodeValidator.error('0101234567'), isNull);
      expect(TaxCodeValidator.error('0101234567001'), isNull);
      expect(TaxCodeValidator.clean('0101234567'), '0101234567');
    });

    test(
      'chấp nhận gạch / khoảng trắng / chấm khi dán; gửi lên chỉ còn số',
      () {
        expect(TaxCodeValidator.error('0101234567-001'), isNull);
        expect(TaxCodeValidator.clean('0101234567-001'), '0101234567001');
        expect(TaxCodeValidator.clean(' 0101 234 567 '), '0101234567');
        expect(TaxCodeValidator.clean('0101.234.567'), '0101234567');
      },
    );

    test('sai độ dài (9, 11, 12, 14 số) → chặn', () {
      for (final n in [1, 5, 9, 11, 12, 14, 20]) {
        expect(
          TaxCodeValidator.error('1' * n),
          TaxCodeValidator.errorMessage,
          reason: '$n số',
        );
        expect(TaxCodeValidator.clean('1' * n), isNull, reason: '$n số');
      }
    });

    test('có chữ cái / ký tự lạ → chặn', () {
      for (final bad in [
        '010123456A',
        'abcdefghij',
        '01012345 6x',
        '０１０１２３４５６７',
      ]) {
        expect(TaxCodeValidator.error(bad), isNotNull, reason: bad);
        expect(TaxCodeValidator.clean(bad), isNull, reason: bad);
      }
    });
  });
}
