import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/vnd_live_group_formatter.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

const _expenseCategories = [
  'Văn phòng phẩm',
  'Chi phí vận hành',
  'Hàng hóa',
  'Khác',
];

class OcrConfirmationScreen extends ConsumerStatefulWidget {
  const OcrConfirmationScreen({
    required this.initialData,
    this.filePath,
    this.imageBytes,
    super.key,
  }) : assert(filePath != null || imageBytes != null),
       assert(filePath == null || imageBytes == null);

  final OcrInvoiceResult initialData;
  final String? filePath;
  final Uint8List? imageBytes;

  @override
  ConsumerState<OcrConfirmationScreen> createState() =>
      _OcrConfirmationScreenState();
}

class _OcrConfirmationScreenState extends ConsumerState<OcrConfirmationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController taxCodeController;
  late final TextEditingController invoiceDateController;
  late final TextEditingController totalAmountController;
  static const Uuid _uuid = Uuid();
  String? _pendingExpenseId;
  final Map<String, String> _pendingCreateIdempotencyKeys = {};
  String? _confirmIdempotencyKey;

  @override
  void initState() {
    super.initState();
    final initialState = ref.read(
      ocrConfirmationFormProvider(widget.initialData),
    );
    taxCodeController = TextEditingController(text: initialState.taxCode);
    invoiceDateController = TextEditingController(
      text: initialState.invoiceDate,
    );
    totalAmountController = TextEditingController(
      text: initialState.totalAmount,
    );
  }

  @override
  void dispose() {
    taxCodeController.dispose();
    invoiceDateController.dispose();
    totalAmountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final formProvider = ocrConfirmationFormProvider(widget.initialData);
    final formState = ref.watch(formProvider);
    final hasTaxCode = formState.taxCode.trim().isNotEmpty;
    final hasValidDate = _parseInvoiceDate(formState.invoiceDate) != null;
    final hasValidAmount = _parseAmountVnd(formState.totalAmount) != null;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 4,
          titleTextStyle: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            color: AppColors.onPrimary,
          ),
          title: const Text('Đối soát hóa đơn'),
          actions: [
            IconButton(
              icon: const Icon(Icons.smart_toy_outlined),
              tooltip: 'Hỏi Trợ lý AI',
              onPressed: () => context.push(AppRoutes.assistant),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(flex: 4, child: _buildImagePreview()),
              Expanded(
                flex: 6,
                child: Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Kiểm tra thông tin hóa đơn',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  context.push(AppRoutes.assistant),
                              icon: const Icon(
                                Icons.smart_toy_outlined,
                                size: 18,
                              ),
                              label: const Text('Hỏi AI'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _VerificationStatusStrip(
                          filename: widget.initialData.filename,
                          hasTaxCode: hasTaxCode,
                          hasValidDate: hasValidDate,
                          hasValidAmount: hasValidAmount,
                        ),
                        if (widget.initialData.isLowQuality) ...[
                          const SizedBox(height: 8),
                          const _LowQualityBanner(),
                        ],
                        if (widget.initialData.warnings.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          _OcrWarningsBanner(
                            warnings: widget.initialData.warnings,
                          ),
                        ],
                        if (widget.initialData.needUserConfirmation) ...[
                          const SizedBox(height: 8),
                          _ConfirmationNotice(
                            isEmptyDraft:
                                !hasTaxCode && !hasValidDate && !hasValidAmount,
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: taxCodeController,
                          readOnly: _pendingExpenseId != null,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: const InputDecoration(
                            labelText: 'Mã số thuế bên bán (nếu có)',
                            hintText:
                                'Nhập MST nhà cung cấp nếu trên hóa đơn có in',
                            border: OutlineInputBorder(),
                          ),
                          textInputAction: TextInputAction.next,
                          onChanged: ref
                              .read(formProvider.notifier)
                              .updateTaxCode,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: invoiceDateController,
                          readOnly: _pendingExpenseId != null,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: const InputDecoration(
                            labelText: 'Ngày hóa đơn',
                            hintText: 'DD/MM/YYYY',
                            border: OutlineInputBorder(),
                            suffixIcon: Icon(Icons.calendar_today_outlined),
                          ),
                          keyboardType: TextInputType.datetime,
                          textInputAction: TextInputAction.next,
                          validator: _validateInvoiceDate,
                          onChanged: ref
                              .read(formProvider.notifier)
                              .updateInvoiceDate,
                          onTap: _pickInvoiceDate,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: totalAmountController,
                          readOnly: _pendingExpenseId != null,
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          decoration: const InputDecoration(
                            labelText: 'Tổng tiền (VND)',
                            border: OutlineInputBorder(),
                            suffixText: '₫',
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: const [VndLiveGroupFormatter()],
                          textInputAction: TextInputAction.done,
                          validator: _validateTotalAmount,
                          onChanged: ref
                              .read(formProvider.notifier)
                              .updateTotalAmount,
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: formState.category,
                          decoration: const InputDecoration(
                            labelText: 'Danh mục chi phí',
                            border: OutlineInputBorder(),
                          ),
                          items: _expenseCategories
                              .map(
                                (category) => DropdownMenuItem(
                                  value: category,
                                  child: Text(category),
                                ),
                              )
                              .toList(),
                          onChanged: _pendingExpenseId != null
                              ? null
                              : (category) {
                                  if (category != null) {
                                    ref
                                        .read(formProvider.notifier)
                                        .updateCategory(category);
                                  }
                                },
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Hóa đơn chỉ được ghi vào sổ chi phí sau khi bạn kiểm tra và bấm xác nhận bên dưới.',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: formState.isSubmitting ? null : _submit,
                    child: formState.isSubmitting
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Xác nhận & Ghi sổ chi phí'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImagePreview() {
    final imagePath = widget.filePath;
    final bytes = widget.imageBytes;
    Image? image;
    if (imagePath != null) {
      image = Image.file(
        File(imagePath),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) =>
            const Center(child: Text('Không thể tải ảnh hóa đơn')),
      );
    } else if (bytes != null) {
      image = Image.memory(
        bytes,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) =>
            const Center(child: Text('Không thể tải ảnh hóa đơn')),
      );
    }

    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.all(12),
      child: image ?? const Center(child: Text('Không có ảnh hóa đơn')),
    );
  }

  Future<void> _pickInvoiceDate() async {
    final currentDate = _parseInvoiceDate(invoiceDateController.text);
    final now = DateTime.now();
    final initialDate = currentDate ?? now;
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 10),
    );
    if (selectedDate == null || !mounted) return;

    final formattedDate =
        '${selectedDate.day.toString().padLeft(2, '0')}/'
        '${selectedDate.month.toString().padLeft(2, '0')}/'
        '${selectedDate.year.toString().padLeft(4, '0')}';
    invoiceDateController.text = formattedDate;
    ref
        .read(ocrConfirmationFormProvider(widget.initialData).notifier)
        .updateInvoiceDate(formattedDate);
  }

  String? _validateInvoiceDate(String? value) {
    if (_parseInvoiceDate(value ?? '') == null) {
      return 'Nhập ngày theo định dạng DD/MM/YYYY.';
    }
    return null;
  }

  String? _validateTotalAmount(String? value) {
    if (_parseAmountVnd(value ?? '') == null) {
      return 'Nhập số tiền nguyên VND hợp lệ (từ 1 đến 9.007.199.254.740.991 ₫).';
    }
    return null;
  }

  DateTime? _parseInvoiceDate(String value) {
    final match = RegExp(
      r'^(\d{1,2})/(\d{1,2})/(\d{4})$',
    ).firstMatch(value.trim());
    if (match == null) return null;

    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  int? _parseAmountVnd(String value) =>
      MoneyFormat.parseStrictPositiveVnd(value);

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final formProvider = ocrConfirmationFormProvider(widget.initialData);
    final formState = ref.read(formProvider);
    final parsedAmountVnd = _parseAmountVnd(formState.totalAmount);
    if (parsedAmountVnd == null) {
      _showError(
        'Nhập số tiền nguyên VND hợp lệ (từ 1 đến 9.007.199.254.740.991 ₫).',
      );
      return;
    }
    final updatedResult = OcrInvoiceResult(
      filename: widget.initialData.filename,
      taxCode: formState.taxCode.trim().isEmpty
          ? null
          : formState.taxCode.trim(),
      invoiceDate: formState.invoiceDate,
      totalAmount: parsedAmountVnd.toDouble(),
      needUserConfirmation: widget.initialData.needUserConfirmation,
    );

    late final LedgerEntry entry;
    try {
      entry = updatedResult.toLedgerEntry(category: formState.category);
    } on FormatException catch (error) {
      _showError(error.message);
      return;
    } on StateError catch (error) {
      _showError(error.message);
      return;
    }

    final payloadFingerprint = jsonEncode([
      entry.entryDate,
      entry.amountVnd,
      entry.category ?? '',
      entry.note ?? '',
    ]);

    ref.read(formProvider.notifier).setSubmitting(true);
    try {
      final repository = ref.read(ledgerRepositoryProvider);
      if (_pendingExpenseId == null) {
        final createKey = _pendingCreateIdempotencyKeys.putIfAbsent(
          payloadFingerprint,
          _uuid.v4,
        );
        final expenseId = await repository.createOcrExpense(
          entry,
          idempotencyKey: createKey,
        );
        _pendingCreateIdempotencyKeys.clear();
        if (mounted) {
          setState(() => _pendingExpenseId = expenseId);
        } else {
          _pendingExpenseId = expenseId;
        }
      }
      _confirmIdempotencyKey ??= _uuid.v4();
      await repository.confirmExpense(
        _pendingExpenseId!,
        idempotencyKey: _confirmIdempotencyKey,
      );

      final entryDate = DateTime.parse(entry.entryDate);
      ref.invalidate(
        ledgerPageProvider(from: entryDate, to: entryDate, book: 'EXPENSE'),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã ghi sổ chi phí thành công.')),
      );
      Navigator.of(context).pop();
    } on LedgerException catch (error) {
      if (mounted) _showError(error.message);
    } catch (error) {
      if (mounted) _showError('Không thể ghi sổ chi phí: $error');
    } finally {
      if (mounted) {
        ref.read(formProvider.notifier).setSubmitting(false);
      }
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _VerificationStatusStrip extends StatelessWidget {
  const _VerificationStatusStrip({
    required this.filename,
    required this.hasTaxCode,
    required this.hasValidDate,
    required this.hasValidAmount,
  });

  final String filename;
  final bool hasTaxCode;
  final bool hasValidDate;
  final bool hasValidAmount;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _FieldStatusBadge(label: 'Tệp: $filename', isOk: true, neutral: true),
        _FieldStatusBadge(
          label: hasTaxCode ? 'Có MST' : 'Chưa có MST',
          isOk: hasTaxCode,
        ),
        _FieldStatusBadge(
          label: hasValidDate ? 'Ngày hợp lệ' : 'Cần kiểm tra ngày',
          isOk: hasValidDate,
        ),
        _FieldStatusBadge(
          label: hasValidAmount ? 'Số tiền hợp lệ' : 'Cần nhập số tiền',
          isOk: hasValidAmount,
        ),
      ],
    );
  }
}

class _FieldStatusBadge extends StatelessWidget {
  const _FieldStatusBadge({
    required this.label,
    required this.isOk,
    this.neutral = false,
  });

  final String label;
  final bool isOk;
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (neutral) {
      bg = AppColors.background;
      fg = AppColors.textSecondary;
    } else if (isOk) {
      bg = AppColors.success.withValues(alpha: 0.12);
      fg = AppColors.success;
    } else {
      bg = AppColors.warningContainer;
      fg = AppColors.warning;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: AppTypography.bodySmall.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LowQualityBanner extends StatelessWidget {
  const _LowQualityBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningContainer,
        borderRadius: BorderRadius.circular(8),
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
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ảnh hóa đơn bị mờ hoặc thiếu nét',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Kết quả nhận diện có thể thiếu chính xác. Vui lòng đối chiếu hóa đơn gốc hoặc nhập tay lại trước khi xác nhận ghi sổ.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    final router = GoRouter.maybeOf(context);
                    if (router != null) {
                      unawaited(
                        router.pushReplacement(AppRoutes.manualExpense),
                      );
                    }
                  },
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: const Text('Chuyển sang Nhập chi phí tay'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OcrWarningsBanner extends StatelessWidget {
  const _OcrWarningsBanner({required this.warnings});

  final List<OcrWarning> warnings;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningContainer,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: AppColors.warning,
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                'Lưu ý cần kiểm tra',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < warnings.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '• ',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Expanded(
                  child: Text(
                    warnings[i].message,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ConfirmationNotice extends StatelessWidget {
  const _ConfirmationNotice({this.isEmptyDraft = false});

  final bool isEmptyDraft;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryContainer,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.info_outline,
              color: AppColors.onPrimaryContainer,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vui lòng kiểm tra lại thông tin AI đã nhận diện.',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (isEmptyDraft) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Khi ngoại tuyến hoặc dịch vụ nhận diện đang tạm gián đoạn, bạn có thể xem ảnh hóa đơn và nhập tay để xác nhận ghi sổ.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.onPrimaryContainer,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final ocrConfirmationFormProvider = NotifierProvider.autoDispose
    .family<
      OcrConfirmationFormNotifier,
      OcrConfirmationFormState,
      OcrInvoiceResult
    >(OcrConfirmationFormNotifier.new);

class OcrConfirmationFormNotifier extends Notifier<OcrConfirmationFormState> {
  OcrConfirmationFormNotifier(this.initialData);

  final OcrInvoiceResult initialData;

  @override
  OcrConfirmationFormState build() {
    return OcrConfirmationFormState(
      taxCode: initialData.taxCode ?? '',
      invoiceDate: initialData.invoiceDate ?? '',
      totalAmount: _formatInitialAmount(initialData.totalAmount),
    );
  }

  static String _formatInitialAmount(double? amount) {
    if (amount == null) return '';
    if (amount.isFinite &&
        amount > 0 &&
        amount <= OcrInvoiceResult.maxSafeMoneyVnd &&
        amount == amount.truncateToDouble()) {
      return amount.toInt().toString();
    }
    return amount.toString();
  }

  void updateTaxCode(String value) {
    state = state.copyWith(taxCode: value);
  }

  void updateInvoiceDate(String value) {
    state = state.copyWith(invoiceDate: value);
  }

  void updateTotalAmount(String value) {
    state = state.copyWith(totalAmount: value);
  }

  void updateCategory(String value) {
    state = state.copyWith(category: value);
  }

  void setSubmitting(bool value) {
    state = state.copyWith(isSubmitting: value);
  }
}

class OcrConfirmationFormState {
  const OcrConfirmationFormState({
    required this.taxCode,
    required this.invoiceDate,
    required this.totalAmount,
    this.category = 'Khác',
    this.isSubmitting = false,
  });

  final String taxCode;
  final String invoiceDate;
  final String totalAmount;
  final String category;
  final bool isSubmitting;

  OcrConfirmationFormState copyWith({
    String? taxCode,
    String? invoiceDate,
    String? totalAmount,
    String? category,
    bool? isSubmitting,
  }) {
    return OcrConfirmationFormState(
      taxCode: taxCode ?? this.taxCode,
      invoiceDate: invoiceDate ?? this.invoiceDate,
      totalAmount: totalAmount ?? this.totalAmount,
      category: category ?? this.category,
      isSubmitting: isSubmitting ?? this.isSubmitting,
    );
  }
}
