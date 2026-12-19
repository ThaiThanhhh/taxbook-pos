import 'dart:math' as math;

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// 6 ô mã xác nhận 46×60, radius 12, cách nhau 8.
/// Rỗng: surface + viền line · đang nhập: viền primary 2 + con trỏ nháy ·
/// đã điền: nền primarySoft + viền primary, số 28 bold primary ·
/// LỖI: nền errorLight + viền error 2, rung ngang 3 lần trong 300 ms.
class OtpBoxes extends StatefulWidget {
  const OtpBoxes({
    required this.code,
    this.dimmed = false,
    this.blinkCursor = true,
    this.hasError = false,
    this.errorVersion = 0,
    this.focused = true,
    this.obscure = false,
    this.noun = 'Mã xác nhận',
    this.onTap,
    super.key,
  });

  static const int length = 6;
  static const Duration shakeDuration = Duration(milliseconds: 300);

  /// Biên độ rung (dp).
  static const double shakeAmplitude = 8;

  final String code;

  /// Đang kiểm tra mã: ô mờ.
  final bool dimmed;

  /// Tắt khi chụp golden / test để không có animation vô hạn.
  final bool blinkCursor;

  /// 6 ô chuyển sang màu lỗi.
  final bool hasError;

  /// Tăng lên mỗi lần sai để chạy đúng 1 lần rung (không rung lại khi
  /// widget chỉ dựng lại).
  final int errorVersion;

  /// `false` khi đang khóa / hết hạn: không có ô nào đang chờ nhập.
  final bool focused;

  /// Che số bằng • (nhập PIN). Mã SMS để `false`.
  final bool obscure;

  /// Tên đọc cho TalkBack. Mặc định là "Mã xác nhận"; PIN đổi thành "Mã PIN".
  final String noun;

  /// Bấm vào hàng ô để chuyển con trỏ tới đây. Không tự nhảy khi hàng trên đủ số.
  final VoidCallback? onTap;

  @override
  State<OtpBoxes> createState() => OtpBoxesState();
}

@visibleForTesting
class OtpBoxesState extends State<OtpBoxes>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: OtpBoxes.shakeDuration,
  );

  /// Số lần rung đã chạy; để test kiểm "chỉ 1 lần cho mỗi lần sai".
  int shakes = 0;

  @override
  void initState() {
    super.initState();
    if (widget.hasError && widget.errorVersion > 0) _runShake();
  }

  @override
  void didUpdateWidget(OtpBoxes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasError && widget.errorVersion != oldWidget.errorVersion) {
      _runShake();
    }
  }

  void _runShake() {
    shakes++;
    _shake.forward(from: 0);
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  /// 3 chu kỳ sin, tắt dần: đúng 3 lần rung trong 300 ms.
  double _dx(double t) =>
      math.sin(t * 3 * 2 * math.pi) * (1 - t) * OtpBoxes.shakeAmplitude;

  @override
  Widget build(BuildContext context) {
    final code = widget.code;
    // Đủ số vẫn giữ con trỏ ở ô cuối của hàng này, không nhảy sang hàng dưới.
    // Trạng thái lỗi: không ô nào chờ nhập (giữ runnable rung kể cả khi đủ 6).
    final active = widget.focused && !widget.hasError
        ? (code.length < OtpBoxes.length ? code.length : OtpBoxes.length - 1)
        : -1;
    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        label: widget.hasError
            ? '${widget.noun} chưa đúng'
            : '${widget.noun} 6 số, đã nhập ${code.length} số',
        excludeSemantics: true,
        child: Opacity(
          opacity: widget.dimmed ? 0.4 : 1,
          child: AnimatedBuilder(
            animation: _shake,
            builder: (_, child) => Transform.translate(
              offset: Offset(_dx(_shake.value), 0),
              child: child,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < OtpBoxes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _Box(
                    key: ValueKey('otp-box-$i'),
                    digit: i < code.length ? code[i] : null,
                    active: i == active,
                    trailingCursor: i == active && i < code.length,
                    blink: widget.blinkCursor,
                    error: widget.hasError,
                    obscure: widget.obscure,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.digit,
    required this.active,
    required this.blink,
    required this.error,
    required this.obscure,
    this.trailingCursor = false,
    super.key,
  });

  final String? digit;
  final bool active;
  final bool blink;
  final bool error;
  final bool obscure;
  final bool trailingCursor;

  @override
  Widget build(BuildContext context) {
    final filled = digit != null;
    final (bg, border, width) = error
        ? (AppColors.errorLight, AppColors.error, 2.0)
        : filled
        ? (AppColors.primarySoft, AppColors.primary, trailingCursor ? 2.0 : 1.5)
        : active
        ? (AppColors.surface, AppColors.primary, 2.0)
        : (AppColors.surface, AppColors.line, 1.5);
    return Container(
      width: 46,
      height: 60,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        border: Border.all(color: border, width: width),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (filled)
            Text(
              obscure ? '•' : digit!,
              style: AppTypography.headlineLarge.copyWith(
                fontSize: 28,
                color: error ? AppColors.error : AppColors.primary,
              ),
            ),
          if (active && !filled) _Cursor(blink: blink),
          if (trailingCursor)
            const Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(right: 6),
                child: _Cursor(blink: false),
              ),
            ),
        ],
      ),
    );
  }
}

class _Cursor extends StatefulWidget {
  const _Cursor({required this.blink});

  final bool blink;

  @override
  State<_Cursor> createState() => _CursorState();
}

class _CursorState extends State<_Cursor> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.blink) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const bar = SizedBox(
      width: 2,
      height: 28,
      child: ColoredBox(color: AppColors.primary),
    );
    return widget.blink ? FadeTransition(opacity: _c, child: bar) : bar;
  }
}
