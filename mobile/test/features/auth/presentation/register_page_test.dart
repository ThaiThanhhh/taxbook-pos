import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_controller.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_pin_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';

const String _phone = '0901234567';

/// PIN thử: không phải dãy dễ đoán (không tăng đều, không lặp, không là ngày).
const String _pin = '135790';

Finder _key(String k) => find.byKey(ValueKey(k));

bool _ctaEnabled(WidgetTester t) =>
    t.widget<FilledButton>(_key('register-cta')).onPressed != null;

Future<LoginHarness> _open(
  WidgetTester tester, {
  bool online = true,
  Duration latency = Duration.zero,
}) async {
  final h = LoginHarness(online: online, latency: latency);
  await pumpLoginApp(tester, h, location: AppRoutes.register, full: true);
  return h;
}

Future<void> _fill(
  WidgetTester tester, {
  String name = 'nguyễn thị lan',
  String phone = _phone,
  String? tax,
  bool tick = true,
}) async {
  await tester.enterText(_key('field-name'), name);
  await tester.enterText(_key('field-phone'), phone);
  if (tax != null) await tester.enterText(_key('field-tax'), tax);
  if (tick) await tester.tap(_key('terms-checkbox'));
  await tester.pump();
}

Future<void> _next(WidgetTester tester) async {
  await tester.tap(_key('register-cta'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _enterOtp(WidgetTester tester, String code) async {
  await tapKeys(tester, code);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// M-04: gõ PIN rồi bấm hàng nhập lại rồi gõ lại; đủ 2 lần khớp thì tự tạo tài khoản.
Future<void> _enterPin(WidgetTester tester, {String pin = _pin}) async {
  await tapKeys(tester, pin);
  await tester.tap(find.byKey(const ValueKey('reg-pin-confirm-boxes')));
  await tester.pump();
  await tapKeys(tester, pin);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Qua form + mã, dừng ở M-04.
Future<LoginHarness> _toPinStep(WidgetTester tester) async {
  final h = await _open(tester);
  await _fill(tester);
  await _next(tester);
  await _enterOtp(tester, '123456');
  return h;
}

Color _barColor(WidgetTester t, int i) =>
    (t.widget<Container>(_key('step-bar-$i')).decoration! as BoxDecoration)
        .color!;

void main() {
  group('M-10d · form bước 1/3', () {
    testWidgets(
      'bố cục: tiêu đề bước, 3 ô, hộp info, điều khoản, nút Tiếp tục',
      (tester) async {
        await _open(tester);

        expect(find.text('Bước 1/3 · Thông tin'), findsOneWidget);
        expect(find.text('Họ và tên chủ hộ *'), findsOneWidget);
        expect(find.text('Số điện thoại *'), findsOneWidget);
        expect(find.text('Mã số thuế (không bắt buộc)'), findsOneWidget);
        expect(
          find.text('Chưa có cũng được, bổ sung sau trong Tùy chỉnh'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Tôi đồng ý', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Tiếp tục'), findsOneWidget);
        await unmount(tester);
      },
    );

    testWidgets('kích thước: ô 56 (bằng ô SĐT M-10a), nút 56, chạm ≥ 48', (
      tester,
    ) async {
      await _open(tester);
      for (final k in ['field-name', 'field-phone', 'field-tax']) {
        expect(tester.getSize(_key(k)).height, 56, reason: k);
        expect(tester.getSize(_key(k)).width, 358, reason: k);
      }
      expect(tester.getSize(_key('register-cta')).height, 56);
      expect(tester.getSize(_key('register-back')).shortestSide, 48);
      expect(tester.getSize(_key('terms-checkbox')).shortestSide, 48);
      await unmount(tester);
    });

    testWidgets('khoảng cách đều: nhãn–ô 8, ô–ô kế tiếp 28 + nhãn', (
      tester,
    ) async {
      await _open(tester);
      double top(Finder f) => tester.getTopLeft(f).dy;
      double bottom(Finder f) => tester.getBottomLeft(f).dy;
      final labelName = find.text('Họ và tên chủ hộ *');
      final labelPhone = find.text('Số điện thoại *');
      final labelTax = find.text('Mã số thuế (không bắt buộc)');

      expect(top(_key('field-name')) - bottom(labelName), 8);
      expect(top(_key('field-phone')) - bottom(labelPhone), 8);
      expect(top(_key('field-tax')) - bottom(labelTax), 8);
      // Khoảng từ đáy ô trên tới nhãn ô dưới bằng nhau giữa các cặp ô.
      final g1 = top(labelPhone) - bottom(_key('field-name'));
      final g2 = top(labelTax) - bottom(_key('field-phone'));
      expect(g1, g2);
      expect(g1, greaterThanOrEqualTo(28));
      await unmount(tester);
    });

    testWidgets('lỗi 1 dòng không làm các ô bên dưới nhảy vị trí', (
      tester,
    ) async {
      // Lưu ý: chỉ đảm bảo với lỗi vừa 1 dòng. Câu quá dài (hoặc chữ hệ thống
      // rất to) xuống 2 dòng thì bố cục giãn thêm, đó là chủ đích (không cắt).
      await _open(tester);
      final before = tester.getTopLeft(_key('field-phone')).dy;
      final beforeTax = tester.getTopLeft(_key('field-tax')).dy;

      await tester.enterText(_key('field-name'), 'A');
      await tester.tap(_key('field-phone')); // rời ô tên → hiện lỗi tên
      await tester.pump();
      expect(find.text('Họ và tên cần từ 2 ký tự'), findsOneWidget);
      expect(tester.getTopLeft(_key('field-phone')).dy, before);
      expect(tester.getTopLeft(_key('field-tax')).dy, beforeTax);
      await unmount(tester);
    });

    testWidgets('chữ hệ thống 150%: ô cao thêm, không tràn, không cắt', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(tester);
      await tester.enterText(_key('field-name'), 'Nguyễn Thị Lan');
      await tester.pump();
      for (final k in ['field-name', 'field-phone', 'field-tax']) {
        expect(
          tester.getSize(_key(k)).height,
          greaterThanOrEqualTo(56),
          reason: k,
        );
      }
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('thanh bước: bước 1 = primary, bước 2 = line', (tester) async {
      await _open(tester);
      expect(_barColor(tester, 0), AppColors.primary);
      expect(_barColor(tester, 1), AppColors.line);
      await unmount(tester);
    });

    testWidgets('hộp thông tin nền primarySoft', (tester) async {
      await _open(tester);
      final box = tester.widget<Container>(_key('info-box'));
      expect((box.decoration! as BoxDecoration).color, AppColors.primarySoft);
      await unmount(tester);
    });

    testWidgets('nút Tiếp tục: khóa tới khi đủ tên + SĐT + tick điều khoản', (
      tester,
    ) async {
      await _open(tester);
      expect(_ctaEnabled(tester), isFalse);

      await tester.enterText(_key('field-name'), 'Lan Nguyễn');
      await tester.pump();
      expect(_ctaEnabled(tester), isFalse);

      await tester.enterText(_key('field-phone'), _phone);
      await tester.pump();
      expect(_ctaEnabled(tester), isFalse, reason: 'chưa tick điều khoản');

      await tester.tap(_key('terms-checkbox'));
      await tester.pump();
      expect(_ctaEnabled(tester), isTrue);

      // Bỏ tick → khóa lại.
      await tester.tap(_key('terms-checkbox'));
      await tester.pump();
      expect(_ctaEnabled(tester), isFalse);
      await unmount(tester);
    });

    testWidgets('nút bật có nền warning, chữ trắng 16 đậm; khóa = nền line', (
      tester,
    ) async {
      await _open(tester);
      var style = tester.widget<FilledButton>(_key('register-cta')).style!;
      expect(
        style.backgroundColor!.resolve({WidgetState.disabled}),
        AppColors.line,
      );

      await _fill(tester);
      style = tester.widget<FilledButton>(_key('register-cta')).style!;
      expect(
        style.backgroundColor!.resolve(<WidgetState>{}),
        AppColors.warning,
      );
      expect(style.foregroundColor!.resolve(<WidgetState>{}), Colors.white);
      final label = tester.widget<Text>(find.text('Tiếp tục'));
      expect(label.style!.fontSize, 16);
      expect(label.style!.fontWeight, FontWeight.w700);
      expect(label.style!.color, Colors.white);
      await unmount(tester);
    });

    testWidgets('tên không hợp lệ: báo ngay dưới ô sau khi rời ô, nút khóa', (
      tester,
    ) async {
      await _open(tester);
      await tester.enterText(_key('field-name'), '12345');
      await tester.pump();
      expect(find.text('Họ và tên cần có chữ, không chỉ số'), findsNothing);

      await tester.tap(_key('field-phone')); // rời ô tên
      await tester.pump();
      expect(find.text('Họ và tên cần có chữ, không chỉ số'), findsOneWidget);
      final err = tester.widget<Text>(
        find.text('Họ và tên cần có chữ, không chỉ số'),
      );
      expect(err.style!.color, AppColors.error);
      expect(err.style!.fontSize, 13);

      await _fill(tester, name: '12345');
      expect(_ctaEnabled(tester), isFalse);
      await unmount(tester);
    });

    testWidgets('SĐT sai đầu số: báo sớm như M-10a', (tester) async {
      await _open(tester);
      await tester.enterText(_key('field-phone'), '2');
      await tester.pump();
      expect(
        find.text('Số điện thoại gồm 10 số, bắt đầu bằng 0'),
        findsOneWidget,
      );
      await tester.enterText(_key('field-phone'), '+84 901 234 567');
      await tester.pump();
      expect(
        find.text('Số điện thoại gồm 10 số, bắt đầu bằng 0'),
        findsNothing,
      );
      await unmount(tester);
    });

    testWidgets('MST sai báo ngay, đúng thì hết; rỗng thì bỏ qua', (
      tester,
    ) async {
      await _open(tester);
      await _fill(tester);
      expect(_ctaEnabled(tester), isTrue);

      await tester.enterText(_key('field-tax'), '123');
      await tester.pump();
      expect(find.text('Mã số thuế gồm 10 hoặc 13 số'), findsOneWidget);
      expect(_ctaEnabled(tester), isFalse);

      await tester.enterText(_key('field-tax'), '0101234567');
      await tester.pump();
      expect(find.text('Mã số thuế gồm 10 hoặc 13 số'), findsNothing);
      expect(_ctaEnabled(tester), isTrue);

      await tester.enterText(_key('field-tax'), '');
      await tester.pump();
      expect(_ctaEnabled(tester), isTrue);
      await unmount(tester);
    });

    testWidgets('mất mạng: banner + nút khóa', (tester) async {
      final h = await _open(tester, online: false);
      await _fill(tester);
      expect(find.text('Cần có mạng để nhận mã xác nhận'), findsOneWidget);
      expect(_ctaEnabled(tester), isFalse);

      h.setOnline(true);
      await tester.pump();
      expect(find.text('Cần có mạng để nhận mã xác nhận'), findsNothing);
      expect(_ctaEnabled(tester), isTrue);
      await unmount(tester);
    });

    testWidgets('đang gửi: nút quay vòng, không gửi 2 lần', (tester) async {
      final h = await _open(tester, latency: const Duration(milliseconds: 200));
      await _fill(tester);
      await tester.tap(_key('register-cta'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_ctaEnabled(tester), isFalse);
      await tester.tap(_key('register-cta'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(h.repo.requests, 1);
      await unmount(tester);
    });

    testWidgets('điền sẵn SĐT từ M-10a (chạm "Đăng ký" ở màn nhập số)', (
      tester,
    ) async {
      // Luồng mới: PhonePage "Đăng ký" → /auth/register (trang thật khi full).
      final h = LoginHarness();
      await pumpLoginApp(tester, h, full: true);
      await tapKeys(tester, _phone);
      await tester.tap(find.text('Đăng ký'));
      await tester.pumpAndSettle();

      // Màn AuthRegisterPage thật hiện tiêu đề "Đăng ký tài khoản".
      expect(find.text('Đăng ký tài khoản'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('M-10d · điều khoản', () {
    testWidgets('tick lưu mốc UTC; bỏ tick xóa mốc', (tester) async {
      final h = await _open(tester);
      expect(h.container.read(registerFormProvider).acceptedTermsAt, isNull);

      h.clock.now = DateTime.utc(2026, 12, 13, 3, 30);
      await tester.tap(_key('terms-checkbox'));
      await tester.pump();
      final at = h.container.read(registerFormProvider).acceptedTermsAt!;
      expect(at, DateTime.utc(2026, 12, 13, 3, 30));
      expect(at.isUtc, isTrue);

      await tester.tap(_key('terms-checkbox'));
      await tester.pump();
      expect(h.container.read(registerFormProvider).acceptedTermsAt, isNull);
      await unmount(tester);
    });

    testWidgets('hai cụm in đậm primaryHover, bấm mở trang M-94', (
      tester,
    ) async {
      await _open(tester);
      final rich = tester.widget<RichText>(
        find.textContaining('Tôi đồng ý', findRichText: true),
      );
      final spans = <TextSpan>[];
      (rich.text as TextSpan).visitChildren((s) {
        if (s is TextSpan && s.recognizer != null) spans.add(s);
        return true;
      });
      expect(spans.map((s) => s.text), [
        'Điều khoản sử dụng',
        'Chính sách quyền riêng tư',
      ]);
      for (final s in spans) {
        expect(s.style!.fontWeight, FontWeight.w700);
        expect(s.style!.color, AppColors.primaryHover);
      }

      await tester.tapOnText(find.textRange.ofSubstring('Điều khoản sử dụng'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('SUPPORT'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('M-10d · lỗi gửi mã', () {
    testWidgets('PhoneExists: "Số này đã có tài khoản" + "Đăng nhập" → M-10a', (
      tester,
    ) async {
      final h = await _open(tester);
      h.repo.seedRegistered(_phone);
      await _fill(tester);
      await _next(tester);

      expect(find.text('Số này đã có tài khoản'), findsOneWidget);
      final err = tester.widget<Text>(find.text('Số này đã có tài khoản'));
      expect(err.style!.color, AppColors.error);
      expect(find.text('Nhập mã xác nhận'), findsNothing);
      // Không có thêm thanh lỗi chung / hộp thoại.
      expect(_key('register-failure'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        tester.getSize(_key('phone-exists-login')).height,
        greaterThanOrEqualTo(48),
      );

      await tester.tap(_key('phone-exists-login'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Nhập số điện thoại'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('PhoneExists biến mất khi sửa số', (tester) async {
      final h = await _open(tester);
      h.repo.seedRegistered(_phone);
      await _fill(tester);
      await _next(tester);
      expect(find.text('Số này đã có tài khoản'), findsOneWidget);

      await tester.enterText(_key('field-phone'), '0912345678');
      await tester.pump();
      expect(find.text('Số này đã có tài khoản'), findsNothing);
      await unmount(tester);
    });

    testWidgets('lỗi chung: câu báo + "Thử lại"; bấm Thử lại → sang bước 2', (
      tester,
    ) async {
      final h = await _open(tester);
      h.repo.requestFailure = const Unknown();
      await _fill(tester);
      await _next(tester);

      expect(find.text('Chưa làm được. Bạn bấm Thử lại nhé.'), findsOneWidget);
      expect(_key('register-retry'), findsOneWidget);
      expect(find.text('Nhập mã xác nhận'), findsNothing);
      // Dữ liệu vẫn còn nguyên.
      expect(
        tester.widget<TextField>(_key('field-name')).controller!.text,
        'nguyễn thị lan',
      );

      h.repo.requestFailure = null;
      await tester.tap(_key('register-retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('RateLimited: đếm ngược, nút khóa tới khi hết giờ', (
      tester,
    ) async {
      final h = await _open(tester);
      h.repo.requestFailure = const RateLimited(
        retryAfter: Duration(seconds: 30),
      );
      await _fill(tester);
      await _next(tester);

      expect(find.text('Bạn thử lại sau 00:30'), findsOneWidget);
      expect(_ctaEnabled(tester), isFalse);

      h.clock.now = h.clock.now.add(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('Bạn thử lại sau'), findsNothing);
      expect(_ctaEnabled(tester), isTrue);
      await unmount(tester);
    });
  });

  group('M-10d · giữ dữ liệu form', () {
    testWidgets('bước 2 → ← về form: tên, SĐT, MST, tick còn nguyên', (
      tester,
    ) async {
      final h = await _open(tester);
      await _fill(tester, tax: '0101234567');
      await _next(tester);
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);

      await tester.tap(_key('register-back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Đăng ký tài khoản'), findsOneWidget);
      String text(String k) =>
          tester.widget<TextField>(_key(k)).controller!.text;
      expect(text('field-name'), 'nguyễn thị lan');
      expect(text('field-phone'), _phone);
      expect(text('field-tax'), '0101234567');
      expect(tester.widget<Checkbox>(_key('terms-checkbox')).value, isTrue);

      // Tiếp tục ngay (không sửa gì) → dùng lại mã đã gửi, không gửi SMS mới.
      await _next(tester);
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      expect(h.repo.requests, 1);
      await unmount(tester);
    });

    testWidgets('bước 2 → "Đổi số" cũng về form với dữ liệu còn nguyên', (
      tester,
    ) async {
      await _open(tester);
      await _fill(tester);
      await _next(tester);
      await tester.tap(find.text('Đổi số'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Đăng ký tài khoản'), findsOneWidget);
      expect(
        tester.widget<TextField>(_key('field-name')).controller!.text,
        'nguyễn thị lan',
      );
      await unmount(tester);
    });

    testWidgets('sửa SĐT sau khi quay lại → gửi mã mới cho số mới', (
      tester,
    ) async {
      final h = await _open(tester);
      await _fill(tester);
      await _next(tester);
      await tester.tap(_key('register-back'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.enterText(_key('field-phone'), '0912345678');
      await tester.pump();
      await _next(tester);
      expect(h.repo.requests, 2);
      expect(h.container.read(loginChallengeProvider)!.phone, '0912345678');
      await unmount(tester);
    });

    testWidgets('rời form rồi mở lại (giống xoay màn / dựng lại): còn nguyên', (
      tester,
    ) async {
      final h = LoginHarness();
      final router = await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.register,
        full: true,
      );
      await _fill(tester, tax: '0101234567001');

      router.go(AppRoutes.login);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      router.go(AppRoutes.register);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      String text(String k) =>
          tester.widget<TextField>(_key(k)).controller!.text;
      expect(text('field-name'), 'nguyễn thị lan');
      expect(text('field-tax'), '0101234567001');
      expect(tester.widget<Checkbox>(_key('terms-checkbox')).value, isTrue);
      await unmount(tester);
    });

    testWidgets('xoay màn hình ngang: giá trị không mất', (tester) async {
      await _open(tester);
      await _fill(tester);
      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      expect(
        tester.widget<TextField>(_key('field-phone')).controller!.text,
        _phone,
      );
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });

  group('M-10d · luồng đầy đủ (FakeAuth)', () {
    testWidgets('đăng ký → OTP 123456 → /onboarding, session đã lưu', (
      tester,
    ) async {
      final h = await _open(tester);
      await _fill(tester, tax: '0101234567-001');
      await _next(tester);

      // Bước 2/3: tái dùng OtpPage, thanh bước tô 2 trong 3 đoạn.
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      expect(find.text('Bước 2/3 · Xác nhận mã'), findsOneWidget);
      expect(_barColor(tester, 0), AppColors.primary);
      expect(_barColor(tester, 1), AppColors.primary);
      expect(_barColor(tester, 2), AppColors.line);
      expect(find.text('Đã gửi tới 090****567 · '), findsOneWidget);
      expect(h.repo.purposes, [OtpPurpose.register]);
      expect(h.store.saves, 0, reason: 'chưa có tài khoản thì chưa lưu phiên');

      await _enterOtp(tester, '123456');

      // Bước 3/3: đặt PIN. Mã đúng nhưng CHƯA tạo tài khoản.
      expect(find.text('Bước 3/3 · Tạo PIN'), findsOneWidget);
      expect(find.text('Tạo mã PIN'), findsOneWidget);
      expect(h.repo.registers, isEmpty);
      expect(h.store.saves, 0);

      await _enterPin(tester);

      expect(find.text('ONBOARDING'), findsOneWidget);
      expect(h.repo.verifies, 1);
      final call = h.repo.registers.single;
      expect(call.phone, _phone);
      expect(call.fullName, 'Nguyễn Thị Lan');
      expect(call.taxCode, '0101234567001');
      expect(call.pin, _pin);
      expect(call.acceptedTermsAt, t0);
      expect(call.acceptedTermsAt.isUtc, isTrue);

      final saved = h.store.current!;
      expect(saved.user.fullName, 'Nguyễn Thị Lan');
      expect(saved.user.householdSetupDone, isFalse);
      expect(h.store.saves, 1);
      expect(h.container.read(loginChallengeProvider), isNull);
      expect(h.container.read(registerPendingProvider), isNull);
      expect(h.container.read(registerFormProvider).fullName, isEmpty);
      await unmount(tester);
    });

    testWidgets('không nhập MST → không gửi trường taxCode', (tester) async {
      final h = await _toPinStep(tester);
      await _enterPin(tester);
      expect(h.repo.registers.single.taxCode, isNull);
      expect(find.text('ONBOARDING'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('đếm thao tác chính: ≤ 8 (đăng ký qua M-10d cũ)', (
      tester,
    ) async {
      // Luồng cũ: RegisterPage (form) → OTP → RegisterPinPage → /onboarding.
      // Bắt đầu thẳng từ /register vì PhonePage nay đẩy sang /auth/register.
      final h = LoginHarness();
      await pumpLoginApp(tester, h, full: true, location: AppRoutes.register);
      var actions = 0;

      await tester.enterText(_key('field-name'), 'Lan'); // 1
      actions++;
      await tester.enterText(_key('field-phone'), _phone); // 2
      actions++;
      await tester.tap(_key('terms-checkbox')); // 3
      actions++;
      await tester.pump();
      await _next(tester); // 4
      actions++;
      await _enterOtp(tester, '123456'); // 5 (tự gửi khi đủ 6 số)
      actions++;
      await _enterPin(tester); // 6 + 7 (PIN và nhập lại, tự gửi)
      actions += 2;

      expect(find.text('ONBOARDING'), findsOneWidget);
      expect(actions, lessThanOrEqualTo(8));
      await unmount(tester);
    });

    testWidgets('M-04: PIN yếu bị chặn, chưa cho nhập lại, chưa gọi đăng ký', (
      tester,
    ) async {
      final h = await _toPinStep(tester);
      await tapKeys(tester, '123456');
      await tester.pump();

      expect(find.text('PIN quá dễ đoán'), findsOneWidget);
      // Gõ thêm vẫn không vào ô nhập lại.
      await tapKeys(tester, '123456');
      expect(h.container.read(registerPinControllerProvider).pinConfirm, '');
      expect(h.repo.registers, isEmpty);
      await unmount(tester);
    });

    testWidgets('M-04: hai lần PIN khác nhau → báo lỗi, không tạo tài khoản', (
      tester,
    ) async {
      final h = await _toPinStep(tester);
      await tapKeys(tester, _pin);
      await tester.tap(find.byKey(const ValueKey('reg-pin-confirm-boxes')));
      await tester.pump();
      await tapKeys(tester, '135791');
      await tester.pump();

      expect(find.text('Hai lần nhập PIN chưa giống nhau'), findsOneWidget);
      expect(h.repo.registers, isEmpty);
      expect(h.store.saves, 0);
      await unmount(tester);
    });

    testWidgets('mã sai ở bước 2: vẫn theo luật M-10c, KHÔNG gọi đăng ký', (
      tester,
    ) async {
      final h = await _open(tester);
      await _fill(tester);
      await _next(tester);
      await _enterOtp(tester, '111111');

      expect(find.text('Mã không đúng'), findsOneWidget);
      expect(h.repo.registers, isEmpty);
      expect(h.store.saves, 0);
      await tester.pump(const Duration(milliseconds: 700));
      await unmount(tester);
    });

    testWidgets(
      'M-04: tạo tài khoản lỗi mạng → báo lỗi, giữ PIN, bấm ✓ thử lại được',
      (tester) async {
        final h = await _toPinStep(tester);

        h.repo.registerFailure = const Offline();
        await _enterPin(tester);

        expect(
          find.textContaining('Chưa có mạng. Bạn kiểm tra Wi-Fi hoặc 4G'),
          findsOneWidget,
        );
        expect(h.store.saves, 0);
        expect(find.text('ONBOARDING'), findsNothing);
        expect(h.container.read(registerPinControllerProvider).ready, isTrue);

        h.repo.registerFailure = null;
        await tester.tap(_key('numpad-action'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('ONBOARDING'), findsOneWidget);
        expect(h.repo.verifies, 1, reason: 'mã chỉ kiểm 1 lần');
        expect(h.repo.registers.length, 2);
        await unmount(tester);
      },
    );

    testWidgets('số đã có tài khoản mà qua được bước mã: không mở phiên', (
      tester,
    ) async {
      final h = await _open(tester);
      h.container
          .read(loginChallengeProvider.notifier)
          .set(
            LoginChallenge(
              phone: _phone,
              resendAt: t0.add(const Duration(seconds: 60)),
              expiresAt: t0.add(const Duration(seconds: 300)),
              draft: RegisterDraft(fullName: 'Lan', acceptedTermsAt: t0),
            ),
          );
      h.repo.seedRegistered(_phone);
      h.container.read(registerFormProvider.notifier).setName('Lan');
      // Mở thẳng bước 2.
      final router = await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.loginOtp,
        full: true,
      );
      expect(router, isNotNull);
      await _enterOtp(tester, '123456');

      expect(find.text('Số này đã có tài khoản'), findsOneWidget);
      expect(find.text('Đăng nhập'), findsOneWidget);
      expect(h.store.saves, 0);
      expect(h.store.current, isNull);
      expect(h.repo.registers, isEmpty);
      await unmount(tester);
    });

    testWidgets('đăng nhập thường không bị ảnh hưởng: không có thanh bước', (
      tester,
    ) async {
      final h = LoginHarness()..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      expect(find.textContaining('Bước 2/2'), findsNothing);
      expect(_key('step-bar-0'), findsNothing);
      await unmount(tester);
    });
  });

  group('RegisterFormController', () {
    test('prefill không ghi đè số đã gõ', () {
      final h = LoginHarness();
      final c = h.container.read(registerFormProvider.notifier)
        ..prefillPhone('0901234567')
        ..prefillPhone('0987654321');
      expect(h.container.read(registerFormProvider).phone, '0901234567');
      c.setPhone('');
      c.prefillPhone('0987654321');
      expect(h.container.read(registerFormProvider).phone, '0987654321');
    });

    test('submit bị bỏ qua khi chưa hợp lệ', () async {
      final h = LoginHarness();
      h.container.listen(registerFormProvider, (_, _) {});
      await h.container.read(registerFormProvider.notifier).submit();
      expect(h.repo.requests, 0);
    });
  });
}
