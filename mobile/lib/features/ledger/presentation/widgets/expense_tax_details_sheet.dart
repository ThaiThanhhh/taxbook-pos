import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/expense_tax_details.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// BottomSheet bổ sung chứng từ & phân loại thuế cho khoản chi đã ghi sổ
/// (`PATCH /expenses/{expense_id}/tax-details`).
class ExpenseTaxDetailsSheet extends ConsumerStatefulWidget {
  const ExpenseTaxDetailsSheet({
    required this.expenseId,
    this.expenseTitle,
    this.amountVnd,
    super.key,
  });

  final String expenseId;
  final String? expenseTitle;
  final int? amountVnd;

  static Future<bool?> show(
    BuildContext context, {
    required String expenseId,
    String? expenseTitle,
    int? amountVnd,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ExpenseTaxDetailsSheet(
        expenseId: expenseId,
        expenseTitle: expenseTitle,
        amountVnd: amountVnd,
      ),
    );
  }

  @override
  ConsumerState<ExpenseTaxDetailsSheet> createState() =>
      _ExpenseTaxDetailsSheetState();
}

class _ExpenseTaxDetailsSheetState
    extends ConsumerState<ExpenseTaxDetailsSheet> {
  static const Uuid _uuid = Uuid();

  final _documentNumberController = TextEditingController();
  final _documentImageUrlController = TextEditingController();

  bool _businessRelated = true;
  ExpenseDocumentType _documentType = ExpenseDocumentType.INVOICE;
  ExpenseKind _expenseKind = ExpenseKind.ORDINARY;
  TaxSector? _sector;
  bool _isSaving = false;
  String? _error;
  final Map<String, String> _pendingKeys = {};

  @override
  void dispose() {
    _documentNumberController.dispose();
    _documentImageUrlController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final trimmedNumber = _documentNumberController.text.trim();
    final trimmedImageUrl = _documentImageUrlController.text.trim();
    if (_documentType != ExpenseDocumentType.NONE &&
        trimmedNumber.isEmpty &&
        trimmedImageUrl.isEmpty) {
      setState(
        () => _error =
            'Với hóa đơn hoặc chứng từ khác, cần nhập số chứng từ hoặc đường dẫn ảnh để được tính là chi phí hợp lệ.',
      );
      return;
    }

    final details = ExpenseTaxDetails(
      businessRelated: _businessRelated,
      documentType: _documentType,
      documentNumber: _documentType == ExpenseDocumentType.NONE
          ? null
          : trimmedNumber,
      documentImageUrl: _documentType == ExpenseDocumentType.NONE
          ? null
          : trimmedImageUrl,
      expenseKind: _expenseKind,
      sectorCode: _sector?.name,
    );

    final fingerprint = jsonEncode([widget.expenseId, details.toJson()]);
    final idempotencyKey = _pendingKeys.putIfAbsent(fingerprint, _uuid.v4);

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      await ref
          .read(ledgerRepositoryProvider)
          .updateExpenseTaxDetails(
            expenseId: widget.expenseId,
            details: details,
            idempotencyKey: idempotencyKey,
          );
      _pendingKeys.clear();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Không thể cập nhật chứng từ: $error');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.padding,
        AppSpacing.padding,
        AppSpacing.padding,
        bottomInset + AppSpacing.padding,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Bổ sung chứng từ chi phí',
                    style: AppTypography.titleSmall,
                  ),
                ),
                IconButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (widget.expenseTitle != null || widget.amountVnd != null) ...[
              Text(
                [
                  if (widget.expenseTitle != null) widget.expenseTitle!,
                  if (widget.amountVnd != null)
                    MoneyFormat.format(widget.amountVnd!),
                ].join(' • '),
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Phục vụ hoạt động kinh doanh'),
              value: _businessRelated,
              onChanged: _isSaving
                  ? null
                  : (value) => setState(() {
                      _businessRelated = value;
                      _error = null;
                    }),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<ExpenseDocumentType>(
              initialValue: _documentType,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Loại chứng từ',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final type in ExpenseDocumentType.values)
                  DropdownMenuItem(
                    value: type,
                    child: Text(type.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() {
                          _documentType = value;
                          _error = null;
                        });
                      }
                    },
            ),
            if (_documentType != ExpenseDocumentType.NONE) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _documentNumberController,
                enabled: !_isSaving,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Số hóa đơn / Chứng từ',
                  hintText: 'VD: HD-2026-00123',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _documentImageUrlController,
                enabled: !_isSaving,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Đường dẫn ảnh chứng từ (tùy chọn)',
                  hintText: 'https://...',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<ExpenseKind>(
              initialValue: _expenseKind,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Phân loại chi phí',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final kind in ExpenseKind.values)
                  DropdownMenuItem(
                    value: kind,
                    child: Text(kind.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() {
                          _expenseKind = value;
                          _error = null;
                        });
                      }
                    },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<TaxSector?>(
              initialValue: _sector,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Nhóm ngành phân bổ (tùy chọn)',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<TaxSector?>(
                  value: null,
                  child: Text(
                    'Dùng chung toàn hộ',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                for (final sector in TaxSector.values)
                  DropdownMenuItem<TaxSector?>(
                    value: sector,
                    child: Text(
                      _sectorName(sector),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) => setState(() {
                      _sector = value;
                      _error = null;
                    }),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: AppTypography.bodySmall.copyWith(color: AppColors.error),
              ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(
              label: 'Lưu chứng từ chi phí',
              isLoading: _isSaving,
              onPressed: _isSaving ? null : () => unawaited(_submit()),
            ),
          ],
        ),
      ),
    );
  }
}

String _sectorName(TaxSector sector) => switch (sector) {
  TaxSector.GOODS_DISTRIBUTION => 'Phân phối, cung cấp hàng hóa',
  TaxSector.SERVICE => 'Dịch vụ',
  TaxSector.PRODUCTION_TRANSPORT => 'Sản xuất, vận tải, ăn uống',
  TaxSector.RENTAL_AGENT => 'Cho thuê tài sản, đại lý',
  TaxSector.DIGITAL_CONTENT => 'Nội dung thông tin số',
  TaxSector.OTHER => 'Hoạt động kinh doanh khác',
};
