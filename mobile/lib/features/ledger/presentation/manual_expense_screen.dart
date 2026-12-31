import 'dart:async';
import 'dart:convert';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/core/widgets/vnd_live_group_formatter.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

/// Ngưỡng chi phí tiền mặt theo BA Tax Rules v2.0 mục 1.2:
/// từ 5.000.000 ₫ trở lên phải thanh toán không dùng tiền mặt mới được trừ thuế.
const int kCashDeductibleThresholdVnd = 5000000;

const _otherCategoryLabel = 'Khác';

const _suggestedCategories = <String>[
  'Nhập hàng',
  'Nguyên liệu',
  'Điện / Nước',
  'Thuê mặt bằng',
  'Vận chuyển',
  _otherCategoryLabel,
];

enum ExpensePaymentMethod {
  cash('Tiền mặt', 'CASH'),
  bankTransfer('Chuyển khoản', 'BANK_TRANSFER');

  const ExpensePaymentMethod(this.label, this.apiValue);
  final String label;
  final String apiValue;
}

/// M-52 · Nhập chi phí tay (POST /expenses với source = MANUAL).
class ManualExpenseScreen extends ConsumerStatefulWidget {
  const ManualExpenseScreen({super.key, this.initialDate});

  final DateTime? initialDate;

  @override
  ConsumerState<ManualExpenseScreen> createState() =>
      _ManualExpenseScreenState();
}

class _ManualExpenseScreenState extends ConsumerState<ManualExpenseScreen> {
  static const Uuid _uuid = Uuid();
  static final DateFormat _displayDate = DateFormat('dd/MM/yyyy');
  static final DateFormat _apiDate = DateFormat('yyyy-MM-dd');

  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _customCategoryController = TextEditingController();
  final _vendorController = TextEditingController();

  late DateTime _selectedDate;
  String _selectedCategoryChip = _suggestedCategories.first;
  ExpensePaymentMethod _paymentMethod = ExpensePaymentMethod.cash;
  bool _isSubmitting = false;
  String? _submitError;
  final Map<String, String> _pendingIdempotencyKeys = {};

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(base.year, base.month, base.day);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _customCategoryController.dispose();
    _vendorController.dispose();
    super.dispose();
  }

  int? get _parsedAmountVnd =>
      MoneyFormat.parseStrictPositiveVnd(_amountController.text);

  bool get _isCustomCategory => _selectedCategoryChip == _otherCategoryLabel;

  String get _effectiveCategory => _isCustomCategory
      ? _customCategoryController.text.trim()
      : _selectedCategoryChip;

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  bool get _showCashThresholdWarning =>
      _paymentMethod == ExpensePaymentMethod.cash &&
      (_parsedAmountVnd ?? 0) >= kCashDeductibleThresholdVnd;

  Future<void> _pickDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDate = DateTime(picked.year, picked.month, picked.day);
      _submitError = null;
    });
  }

  void _selectCategoryChip(String category) {
    setState(() {
      _selectedCategoryChip = category;
      if (category != _otherCategoryLabel) {
        _customCategoryController.clear();
      }
      _submitError = null;
    });
  }

  String _resolveIdempotencyKey({
    required String dateStr,
    required int amountVnd,
    required String category,
    required String vendor,
    required String paymentMethod,
  }) {
    final fingerprint = jsonEncode([
      dateStr,
      amountVnd,
      category,
      vendor,
      paymentMethod,
    ]);
    return _pendingIdempotencyKeys.putIfAbsent(fingerprint, _uuid.v4);
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final amountVnd = _parsedAmountVnd;
    if (amountVnd == null) return;
    final category = _effectiveCategory;
    final vendor = _vendorController.text.trim();
    final dateStr = _apiDate.format(_selectedDate);
    final paymentMethod = _paymentMethod.apiValue;
    final key = _resolveIdempotencyKey(
      dateStr: dateStr,
      amountVnd: amountVnd,
      category: category,
      vendor: vendor,
      paymentMethod: paymentMethod,
    );

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      await ref
          .read(ledgerRepositoryProvider)
          .createManualExpense(
            date: _selectedDate,
            amountVnd: amountVnd,
            category: category,
            vendor: vendor.isEmpty ? null : vendor,
            paymentMethod: paymentMethod,
            idempotencyKey: key,
          );
      if (!mounted) return;

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      ref.invalidate(ledgerPageProvider);
      ref.invalidate(dailyProfitProvider(_selectedDate));
      if (_selectedDate != today) {
        ref.invalidate(dailyProfitProvider(today));
      }

      _pendingIdempotencyKeys.clear();

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Đã ghi sổ chi phí ${MoneyFormat.format(amountVnd)} ($category).',
            ),
          ),
        );
      if (context.canPop()) {
        context.pop(true);
      }
    } on LedgerException catch (error) {
      if (!mounted) return;
      setState(() => _submitError = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitError = 'Không thể lưu chi phí: $error');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          leading: const AppBackButton(),
          titleSpacing: 4,
          titleTextStyle: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            color: AppColors.onPrimary,
          ),
          title: const Text('Nhập chi phí tay'),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.padding,
                12,
                AppSpacing.padding,
                12,
              ),
              child: PrimaryButton(
                label: 'Lưu chi phí',
                isLoading: _isSubmitting,
                onPressed: _isSubmitting ? null : () => unawaited(_submit()),
              ),
            ),
          ),
        ),
        body: Scrollbar(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.padding),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Thông tin khoản chi',
                          style: AppTypography.titleSmall,
                        ),
                        const SizedBox(height: 16),
                        _DatePickerField(
                          dateLabel: _displayDate.format(_selectedDate),
                          isToday: _isToday,
                          onTap: _isSubmitting ? null : _pickDate,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _amountController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [VndLiveGroupFormatter()],
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          style: AppTypography.bodyLarge.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          decoration: const InputDecoration(
                            label: _RequiredLabel('Số tiền'),
                            hintText: 'Ví dụ: 350.000',
                            suffixText: MoneyFormat.symbol,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() => _submitError = null),
                          validator: (value) {
                            final raw = value ?? '';
                            if (raw.trim().isEmpty) {
                              return 'Vui lòng nhập số tiền lớn hơn 0';
                            }
                            if (MoneyFormat.parseStrictPositiveVnd(raw) ==
                                null) {
                              return 'Nhập số tiền nguyên VND hợp lệ (từ 1 đến 9.007.199.254.740.991 ₫)';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        const _RequiredLabel(
                          'Danh mục chi phí',
                          style: AppTypography.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final item in _suggestedCategories)
                              ChoiceChip(
                                label: Text(item),
                                selected: _selectedCategoryChip == item,
                                onSelected: _isSubmitting
                                    ? null
                                    : (_) => _selectCategoryChip(item),
                              ),
                          ],
                        ),
                        if (_isCustomCategory) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _customCategoryController,
                            enabled: !_isSubmitting,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.sentences,
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            maxLength: 80,
                            decoration: const InputDecoration(
                              label: _RequiredLabel('Tên danh mục khác'),
                              hintText: 'Ví dụ: Sửa máy in, Mua bao bì',
                              counterText: '',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) =>
                                setState(() => _submitError = null),
                            validator: (value) {
                              if (!_isCustomCategory) return null;
                              if (value == null || value.trim().isEmpty) {
                                return 'Vui lòng nhập tên danh mục chi phí';
                              }
                              return null;
                            },
                          ),
                        ],
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _vendorController,
                          enabled: !_isSubmitting,
                          textInputAction: TextInputAction.done,
                          textCapitalization: TextCapitalization.words,
                          autocorrect: false,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          maxLength: 100,
                          decoration: const InputDecoration(
                            labelText: 'Nhà cung cấp / Người nhận',
                            hintText: 'Không bắt buộc (VD: Đại lý Minh Tâm)',
                            counterText: '',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() => _submitError = null),
                          onFieldSubmitted: (_) => unawaited(_submit()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Hình thức thanh toán',
                          style: AppTypography.titleSmall,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (
                              var i = 0;
                              i < ExpensePaymentMethod.values.length;
                              i++
                            ) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(
                                child: _PaymentMethodOption(
                                  method: ExpensePaymentMethod.values[i],
                                  selected:
                                      _paymentMethod ==
                                      ExpensePaymentMethod.values[i],
                                  enabled: !_isSubmitting,
                                  onTap: () => setState(() {
                                    _paymentMethod =
                                        ExpensePaymentMethod.values[i];
                                    _submitError = null;
                                  }),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (_showCashThresholdWarning) ...[
                          const SizedBox(height: 12),
                          const _CashThresholdWarningBanner(),
                        ],
                      ],
                    ),
                  ),
                  if (_submitError != null) ...[
                    const SizedBox(height: 16),
                    _ErrorBanner(message: _submitError!),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RequiredLabel extends StatelessWidget {
  const _RequiredLabel(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        text: text,
        style: style,
        children: const [
          TextSpan(
            text: ' *',
            style: TextStyle(
              color: AppColors.error,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DatePickerField extends StatelessWidget {
  const _DatePickerField({
    required this.dateLabel,
    required this.isToday,
    required this.onTap,
  });

  final String dateLabel;
  final bool isToday;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSpacing.radius),
      child: InputDecorator(
        decoration: const InputDecoration(
          label: _RequiredLabel('Ngày chi phí'),
          border: OutlineInputBorder(),
          prefixIcon: Icon(
            Icons.calendar_today_outlined,
            color: AppColors.primary,
          ),
          suffixIcon: Icon(Icons.chevron_right),
        ),
        child: Row(
          children: [
            Text(
              dateLabel,
              style: AppTypography.bodyLarge.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (isToday) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Hôm nay',
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PaymentMethodOption extends StatelessWidget {
  const _PaymentMethodOption({
    required this.method,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final ExpensePaymentMethod method;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = method == ExpensePaymentMethod.cash
        ? Icons.payments_outlined
        : Icons.account_balance_outlined;

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(AppSpacing.radius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryContainer : AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                method.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: AppTypography.bodyMedium.copyWith(
                  color: selected
                      ? AppColors.onPrimaryContainer
                      : AppColors.textPrimary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashThresholdWarningBanner extends StatelessWidget {
  const _CashThresholdWarningBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningContainer,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Khoản chi tiền mặt từ 5.000.000 ₫ trở lên không được tính '
              'vào chi phí được trừ khi tính thuế theo thu nhập. Khuyến nghị '
              'thanh toán chuyển khoản (vẫn có thể lưu ghi sổ).',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorContainer,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: AppColors.error, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTypography.bodySmall.copyWith(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }
}
