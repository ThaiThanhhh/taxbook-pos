import 'dart:async';

import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/outline_button.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:flutter/material.dart';

/// Lọc đơn theo thời gian (7 ngày / 30 ngày / 1 tháng / Tùy chỉnh) và trạng thái
/// gửi. Mọi ngày là ngày lịch Việt Nam; hai đầu đều được tính trọn ngày.
class OrderHistoryFilterDialog extends StatefulWidget {
  const OrderHistoryFilterDialog({
    required this.initial,
    this.nowUtc,
    super.key,
  });

  final OrderHistoryOptions initial;

  /// Đồng hồ để tính "hôm nay". Mặc định là giờ máy.
  final DateTime Function()? nowUtc;

  static const Key startKey = ValueKey('filter-start-date');
  static const Key endKey = ValueKey('filter-end-date');

  @override
  State<OrderHistoryFilterDialog> createState() =>
      _OrderHistoryFilterDialogState();
}

enum _Range {
  days7('7 ngày'),
  days30('30 ngày'),
  month('1 tháng'),
  custom('Tùy chỉnh');

  const _Range(this.label);

  final String label;
}

class _OrderHistoryFilterDialogState extends State<OrderHistoryFilterDialog> {
  late final DateTime _today;
  late _StatusOption _status;
  _Range? _range;
  DateTime? _from;
  DateTime? _through;

  @override
  void initState() {
    super.initState();
    _today = _todayVn((widget.nowUtc ?? () => DateTime.now().toUtc())());
    final initial = widget.initial;
    _from = initial.fromVn;
    _through = initial.throughVn;
    _status = _StatusOption.values.firstWhere(
      (option) => option.status == initial.status,
    );
    _range = _detectRange();
  }

  /// Ngày lịch VN của [nowUtc], dạng `DateTime.utc(y, m, d)`.
  static DateTime _todayVn(DateTime nowUtc) {
    final vn = nowUtc.toUtc().add(kVietnamUtcOffset);
    return DateTime.utc(vn.year, vn.month, vn.day);
  }

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  /// Khoảng ngày của từng lựa chọn có sẵn, tính đến hết hôm nay.
  (DateTime, DateTime) _presetRange(_Range range) => switch (range) {
    _Range.days7 => (_today.subtract(const Duration(days: 6)), _today),
    _Range.days30 => (_today.subtract(const Duration(days: 29)), _today),
    _Range.month => (DateTime.utc(_today.year, _today.month, 1), _today),
    _Range.custom => (_from ?? _today, _through ?? _today),
  };

  _Range? _detectRange() {
    final from = _from;
    final through = _through;
    if (from == null && through == null) return null;
    for (final range in [_Range.days7, _Range.days30, _Range.month]) {
      final (start, end) = _presetRange(range);
      if (from == start && through == end) return range;
    }
    return _Range.custom;
  }

  void _select(_Range range) {
    setState(() {
      // Bấm lại lựa chọn đang chọn → bỏ lọc thời gian.
      if (_range == range) {
        _range = null;
        _from = null;
        _through = null;
        return;
      }
      _range = range;
      if (range != _Range.custom) {
        final (start, end) = _presetRange(range);
        _from = start;
        _through = end;
      }
    });
  }

  static String _format(DateTime? day) {
    if (day == null) return 'Chọn ngày';
    return '${day.day.toString().padLeft(2, '0')}/'
        '${day.month.toString().padLeft(2, '0')}/'
        '${day.year.toString().padLeft(4, '0')}';
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _from ?? _today,
      firstDate: DateTime(2020),
      lastDate: _today,
      helpText: 'Ngày bắt đầu',
    );
    if (!mounted || picked == null) return;
    setState(() {
      final start = _day(picked);
      _from = start;
      // Ngày kết thúc không được trước ngày bắt đầu.
      final end = _through;
      if (end != null && end.isBefore(start)) _through = start;
    });
  }

  Future<void> _pickEnd() async {
    final start = _from;
    final picked = await showDatePicker(
      context: context,
      initialDate: _through ?? _today,
      firstDate: start == null
          ? DateTime(2020)
          : DateTime(start.year, start.month, start.day),
      lastDate: _today,
      helpText: 'Ngày kết thúc',
    );
    if (!mounted || picked == null) return;
    setState(() => _through = _day(picked));
  }

  void _apply() {
    Navigator.pop<OrderHistoryOptions>(context, (
      fromVn: _from,
      throughVn: _through,
      status: _status.status,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Lọc đơn đã bán', style: AppTypography.titleMedium),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Thời gian', style: AppTypography.titleSmall),
          const SizedBox(height: AppSpacing.padding / 2),
          Wrap(
            spacing: AppSpacing.padding / 2,
            runSpacing: AppSpacing.padding / 2,
            children: [
              for (final range in _Range.values)
                ChoiceChip(
                  key: ValueKey('filter-range-${range.name}'),
                  label: Text(range.label),
                  selected: _range == range,
                  onSelected: (_) => _select(range),
                ),
            ],
          ),
          if (_range == _Range.custom) ...[
            const SizedBox(height: AppSpacing.padding / 2),
            _DateField(
              key: OrderHistoryFilterDialog.startKey,
              label: 'Ngày bắt đầu',
              value: _format(_from),
              filled: _from != null,
              onTap: () => unawaited(_pickStart()),
            ),
            const SizedBox(height: AppSpacing.padding / 2),
            _DateField(
              key: OrderHistoryFilterDialog.endKey,
              label: 'Ngày kết thúc',
              value: _format(_through),
              filled: _through != null,
              onTap: () => unawaited(_pickEnd()),
            ),
          ] else if (_from != null && _through != null) ...[
            const SizedBox(height: AppSpacing.padding / 2),
            Text(
              'Từ ${_format(_from)} đến ${_format(_through)}',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
            ),
          ],
          const SizedBox(height: AppSpacing.padding / 2),
          const Text(
            'Theo giờ Việt Nam, tính trọn cả ngày đầu và ngày cuối.',
            style: AppTypography.bodySmall,
          ),
          const SizedBox(height: AppSpacing.padding),
          const Text('Trạng thái gửi', style: AppTypography.titleSmall),
          RadioGroup<_StatusOption>(
            groupValue: _status,
            onChanged: (value) {
              if (value != null) setState(() => _status = value);
            },
            child: Column(
              children: [
                for (final option in _StatusOption.values)
                  RadioListTile<_StatusOption>(
                    value: option,
                    contentPadding: EdgeInsets.zero,
                    title: Text(option.label, style: AppTypography.bodyLarge),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.padding),
          // Hai nút một hàng, chia đều chiều ngang.
          Row(
            children: [
              Expanded(
                child: OutlineButton(
                  label: 'Đóng',
                  expanded: true,
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: AppSpacing.padding / 2),
              Expanded(
                child: PrimaryButton(
                  label: 'Áp dụng',
                  expanded: true,
                  onPressed: _apply,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ô chọn ngày: bấm để mở lịch, không gõ tay.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.filled,
    required this.onTap,
    super.key,
  });

  final String label;
  final String value;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.calendar_today_outlined),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
      ),
      child: Text(
        value,
        style: AppTypography.bodyLarge.copyWith(
          color: filled ? AppColors.ink : AppColors.muted,
        ),
      ),
    ),
  );
}

enum _StatusOption {
  all('Tất cả', null),
  synced('Đã đồng bộ', OrderHistoryStatus.synced),
  waiting('Chờ gửi', OrderHistoryStatus.waiting),
  error('Lỗi', OrderHistoryStatus.error);

  const _StatusOption(this.label, this.status);

  final String label;
  final OrderHistoryStatus? status;
}
