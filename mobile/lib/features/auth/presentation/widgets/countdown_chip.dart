import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:flutter/material.dart';

/// Dựng lại mỗi giây theo mốc UTC [until] (không cộng dồn, nên không lệch
/// khi app xuống nền). App quay lại thì tính lại ngay.
class CountdownBuilder extends StatefulWidget {
  const CountdownBuilder({
    required this.until,
    required this.nowUtc,
    required this.builder,
    this.onDone,
    super.key,
  });

  final DateTime until;
  final DateTime Function() nowUtc;
  final Widget Function(BuildContext context, Duration remaining) builder;

  /// Gọi đúng một lần khi hết giờ.
  final VoidCallback? onDone;

  @override
  State<CountdownBuilder> createState() => _CountdownBuilderState();
}

class _CountdownBuilderState extends State<CountdownBuilder>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _done = false;

  Duration get _remaining => widget.until.difference(widget.nowUtc());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void didUpdateWidget(CountdownBuilder old) {
    super.didUpdateWidget(old);
    if (old.until != widget.until) _start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  void _start() {
    _timer?.cancel();
    _done = false;
    if (_remaining <= Duration.zero) {
      _finish();
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (!mounted) return;
    setState(() {});
    if (_remaining <= Duration.zero) {
      _timer?.cancel();
      _finish();
    }
  }

  void _finish() {
    if (_done) return;
    _done = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onDone?.call();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _remaining);
}

/// Chip "Gửi lại sau 00:45": nền primarySoft, chữ primary 13sp.
class CountdownChip extends StatelessWidget {
  const CountdownChip({required this.remaining, super.key});

  final Duration remaining;

  @override
  Widget build(BuildContext context) {
    final text = 'Gửi lại sau ${formatMmSs(remaining)}';
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: const BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        child: Text(
          text,
          style: AppTypography.bodyMedium.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }
}
