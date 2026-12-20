import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/outline_button.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:flutter/material.dart';

class OrderHistoryFilterDialog extends StatefulWidget {
  const OrderHistoryFilterDialog({required this.initial, super.key});

  final OrderHistoryOptions initial;

  @override
  State<OrderHistoryFilterDialog> createState() =>
      _OrderHistoryFilterDialogState();
}

class _OrderHistoryFilterDialogState extends State<OrderHistoryFilterDialog> {
  static final _datePattern = RegExp(r'^([0-9]{2})/([0-9]{2})/([0-9]{4})$');
  late final TextEditingController _from;
  late final TextEditingController _through;
  late _StatusOption _status;
  String? _fromError;
  String? _throughError;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _from = TextEditingController(text: _formatDay(initial.fromVn));
    _through = TextEditingController(text: _formatDay(initial.throughVn));
    _status = _StatusOption.values.firstWhere(
      (option) => option.status == initial.status,
    );
  }

  @override
  void dispose() {
    _from.dispose();
    _through.dispose();
    super.dispose();
  }

  static String _formatDay(DateTime? day) {
    if (day == null) return '';
    return '${day.day.toString().padLeft(2, '0')}/'
        '${day.month.toString().padLeft(2, '0')}/'
        '${day.year.toString().padLeft(4, '0')}';
  }

  static DateTime? _parseDay(String text) {
    final match = _datePattern.firstMatch(text);
    if (match == null) return null;
    final day = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final year = int.parse(match[3]!);
    // DateTime chỉ mang ngày lịch ở đây; DAO mới đổi sang thời điểm UTC.
    final date = DateTime.utc(year, month, day);
    return year >= 1 && _formatDay(date) == text ? date : null;
  }

  void _apply() {
    final fromText = _from.text.trim();
    final throughText = _through.text.trim();
    final from = _parseDay(fromText);
    final through = _parseDay(throughText);
    const invalidDay = 'Nhập ngày dạng dd/mm/yyyy.';
    final fromError = fromText.isNotEmpty && from == null ? invalidDay : null;
    final throughError = throughText.isNotEmpty && through == null
        ? invalidDay
        : from != null && through != null && through.isBefore(from)
        ? 'Ngày cuối không được trước ngày đầu.'
        : null;
    if (fromError != null || throughError != null) {
      setState(() {
        _fromError = fromError;
        _throughError = throughError;
      });
      return;
    }
    Navigator.pop<OrderHistoryOptions>(context, (
      fromVn: from,
      throughVn: through,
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
          const Text(
            'Theo giờ Việt Nam. Có thể để trống ngày.',
            style: AppTypography.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.padding / 2),
          AppTextField(
            controller: _from,
            label: 'Từ ngày',
            hint: 'dd/mm/yyyy',
            errorText: _fromError,
          ),
          const SizedBox(height: AppSpacing.padding / 2),
          AppTextField(
            controller: _through,
            label: 'Đến ngày',
            hint: 'dd/mm/yyyy',
            errorText: _throughError,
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
        ],
      ),
      actions: [
        OutlineButton(label: 'Đóng', onPressed: () => Navigator.pop(context)),
        PrimaryButton(label: 'Áp dụng', onPressed: _apply),
      ],
    );
  }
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
