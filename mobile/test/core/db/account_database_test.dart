import 'package:dt13_pos/core/constants/demo_account.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/features/sales/data/product_catalog_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mỗi tài khoản một file DB riêng; chỉ tài khoản demo mới có món mẫu.
void main() {
  group('appDatabaseFileNameFor', () {
    test('mỗi tài khoản một tên file khác nhau', () {
      final a = appDatabaseFileNameFor('fake-0901234567');
      final b = appDatabaseFileNameFor('fake-0912345678');
      expect(a, isNot(b));
      expect(a, 'dt13_pos_fake-0901234567.sqlite');
    });

    test(
      'cùng tài khoản luôn ra cùng tên file (đăng nhập lại thấy dữ liệu)',
      () {
        expect(
          appDatabaseFileNameFor('fake-0901234567'),
          appDatabaseFileNameFor('fake-0901234567'),
        );
      },
    );

    test('chưa đăng nhập → rỗng (dùng DB trong bộ nhớ, không ghi đĩa)', () {
      expect(appDatabaseFileNameFor(null), isEmpty);
      expect(appDatabaseFileNameFor(''), isEmpty);
      expect(appDatabaseFileNameFor('   '), isEmpty);
    });

    test('ký tự lạ trong id không thoát khỏi thư mục dữ liệu', () {
      final name = appDatabaseFileNameFor(r'../..\evil/id');
      expect(name, isNot(contains('/')));
      expect(name, isNot(contains(r'\')));
      expect(name, isNot(contains('..')));
      expect(name, endsWith('.sqlite'));
    });
  });

  group('shouldSeedDemoProducts', () {
    test('chỉ nạp khi fake auth VÀ là tài khoản demo', () {
      expect(
        shouldSeedDemoProducts(fakeAuth: true, isDemoAccount: true),
        isTrue,
      );
    });

    test('tài khoản mới (không phải demo) → để trống', () {
      expect(
        shouldSeedDemoProducts(fakeAuth: true, isDemoAccount: false),
        isFalse,
      );
    });

    test('không fake auth (staging/prod) → không bao giờ nạp', () {
      expect(
        shouldSeedDemoProducts(fakeAuth: false, isDemoAccount: true),
        isFalse,
      );
      expect(
        shouldSeedDemoProducts(fakeAuth: false, isDemoAccount: false),
        isFalse,
      );
    });
  });

  test('số demo là 0901234567', () => expect(kDemoPhone, '0901234567'));
}
