import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Ảnh minh họa món: icon + màu (offline, không cần file ảnh).
abstract final class ProductIllustration {
  static ({IconData icon, Color background, Color foreground}) forProduct({
    required String id,
    required String name,
    String? imageKey,
  }) {
    final key = (imageKey ?? id).toLowerCase();
    final label = name.toLowerCase();

    if (_match(key, label, const [
      'tra',
      'tea',
      'sam',
      'mia',
      'nuoc',
      'sua',
      'sting',
      'coca',
      'suoi',
    ])) {
      return (
        icon: Icons.local_cafe_outlined,
        background: const Color(0xFFE0F2FE),
        foreground: const Color(0xFF0369A1),
      );
    }
    if (_match(key, label, const [
      'com',
      'suon',
      'cha',
      'bi',
      'trung',
      'dac-biet',
    ])) {
      return (
        icon: Icons.restaurant,
        background: AppColors.primarySoft,
        foreground: AppColors.primary,
      );
    }
    if (_match(key, label, const ['canh', 'rau', 'dau'])) {
      return (
        icon: Icons.ramen_dining_outlined,
        background: const Color(0xFFDCFCE7),
        foreground: AppColors.success,
      );
    }
    if (_match(key, label, const ['khan'])) {
      return (
        icon: Icons.dry_cleaning_outlined,
        background: AppColors.warningLight,
        foreground: AppColors.warning,
      );
    }
    return (
      icon: Icons.restaurant_menu,
      background: AppColors.primarySoft,
      foreground: AppColors.primary,
    );
  }

  static bool _match(String key, String name, List<String> tokens) {
    for (final t in tokens) {
      if (key.contains(t) || name.contains(t)) return true;
    }
    return false;
  }
}
