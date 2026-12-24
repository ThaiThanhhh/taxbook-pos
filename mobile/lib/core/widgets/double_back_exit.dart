import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Bọc màn GỐC (Trang chủ, Đăng nhập, Chào mừng): nút back hệ thống xử lý theo
/// thứ tự
///   1. còn trang bên dưới (vào bằng `push`) → quay lại trang đó;
///   2. [onBack] trả `true` (vd. đang ở tab khác → về tab Trang chủ);
///   3. bấm lần 1 → báo "Bấm back lần nữa để thoát", bấm lần 2 trong
///      [window] → thoát app.
///
/// Màn không phải gốc KHÔNG cần bọc: Navigator tự pop về màn trước.
class DoubleBackExit extends StatefulWidget {
  const DoubleBackExit({
    required this.child,
    this.onBack,
    this.window = const Duration(seconds: 2),
    super.key,
  });

  static const String hint = 'Bấm back lần nữa để thoát';

  final Widget child;

  /// Trả `true` nếu đã tự xử lý back (không tính là lần bấm thoát).
  final bool Function()? onBack;

  /// Khoảng thời gian cho lần bấm thứ hai.
  final Duration window;

  @override
  State<DoubleBackExit> createState() => _DoubleBackExitState();
}

class _DoubleBackExitState extends State<DoubleBackExit> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _onPop(bool didPop, Object? result) {
    if (didPop) return;
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
      return;
    }
    if (widget.onBack?.call() ?? false) return;

    if (_timer?.isActive ?? false) {
      _timer?.cancel();
      unawaited(SystemNavigator.pop());
      return;
    }
    _timer = Timer(widget.window, () {});
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(DoubleBackExit.hint),
          duration: widget.window,
        ),
      );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: _onPop,
    child: widget.child,
  );
}
