import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Nút nổi Trợ lý AI dùng chung (có thể kéo thả, bấm mở màn Trợ lý AI).
class FloatingAiBubble extends StatefulWidget {
  const FloatingAiBubble({
    super.key,
    this.initialRight = 16,
    this.initialBottom = 20,
    this.onTap,
  });

  final double initialRight;
  final double initialBottom;
  final VoidCallback? onTap;

  @override
  State<FloatingAiBubble> createState() => _FloatingAiBubbleState();
}

class _FloatingAiBubbleState extends State<FloatingAiBubble> {
  late double _right;
  late double _bottom;

  @override
  void initState() {
    super.initState();
    _right = widget.initialRight;
    _bottom = widget.initialBottom;
  }

  void _handleTap(BuildContext context) {
    if (widget.onTap != null) {
      widget.onTap!();
      return;
    }
    unawaited(context.push(AppRoutes.assistant));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    const bubbleSize = 56.0;

    return Positioned(
      right: _right.clamp(8.0, size.width - bubbleSize - 8.0),
      bottom: _bottom.clamp(8.0, size.height - bubbleSize - 120.0),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _right -= details.delta.dx;
            _bottom -= details.delta.dy;
          });
        },
        onTap: () => _handleTap(context),
        child: Semantics(
          button: true,
          label: 'Mở Trợ lý AI thuế',
          child: SizedBox(
            width: bubbleSize + 6,
            height: bubbleSize + 6,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.45),
                          blurRadius: 16,
                          spreadRadius: 3,
                        ),
                        BoxShadow(
                          color: const Color(
                            0xFF4ADE80,
                          ).withValues(alpha: 0.35),
                          blurRadius: 16,
                          spreadRadius: 3,
                        ),
                      ],
                    ),
                    child: const Material(
                      elevation: 6,
                      color: AppColors.primary,
                      shape: CircleBorder(
                        side: BorderSide(color: Colors.white, width: 2),
                      ),
                      child: SizedBox(
                        width: bubbleSize,
                        height: bubbleSize,
                        child: Icon(
                          Icons.smart_toy_outlined,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: const Text(
                      'AI',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
