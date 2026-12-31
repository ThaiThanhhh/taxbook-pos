import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/core/widgets/vnd_live_group_formatter.dart';
import 'package:dt13_pos/features/tax/data/prior_declaration_history_store.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class _SectorRevenueRow {
  _SectorRevenueRow({required this.sector})
    : controller = TextEditingController();

  TaxSector sector;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

/// BottomSheet nhập tờ khai thuế lịch sử trước khi dùng app
/// (`POST /tax/demo/prior-declarations`), hỗ trợ hộ một hoặc nhiều nhóm ngành.
class PriorDeclarationSheet extends ConsumerStatefulWidget {
  const PriorDeclarationSheet({this.initialYear, super.key});

  final int? initialYear;

  static Future<TaxPriorDeclarationResult?> show(
    BuildContext context, {
    int? initialYear,
  }) {
    return showModalBottomSheet<TaxPriorDeclarationResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PriorDeclarationSheet(initialYear: initialYear),
    );
  }

  @override
  ConsumerState<PriorDeclarationSheet> createState() =>
      _PriorDeclarationSheetState();
}

class _PriorDeclarationSheetState extends ConsumerState<PriorDeclarationSheet> {
  static const Uuid _uuid = Uuid();
  static final RegExp _strictNonNegativeVndPattern = RegExp(
    r'^(?:[0-9]+|[0-9]{1,3}(?:[.,][0-9]{3})+)(?:\s*(?:₫|đ|Đ))?$',
  );

  late final TextEditingController _yearController;
  final List<_SectorRevenueRow> _sectorRows = [];
  final _expenseController = TextEditingController(text: '0');
  final _vatController = TextEditingController(text: '0');
  final _pitController = TextEditingController(text: '0');
  final _referenceController = TextEditingController();
  final _imageUrlController = TextEditingController();

  TaxPriorFilingPeriod _filingPeriod = TaxPriorFilingPeriod.QUARTER;
  int _periodNumber = 1;
  bool _isSaving = false;
  String? _error;
  final Map<String, String> _pendingKeys = {};

  @override
  void initState() {
    super.initState();
    _yearController = TextEditingController(
      text: '${widget.initialYear ?? DateTime.now().year}',
    );
    _sectorRows.add(_SectorRevenueRow(sector: TaxSector.GOODS_DISTRIBUTION));
  }

  @override
  void dispose() {
    _yearController.dispose();
    for (final row in _sectorRows) {
      row.dispose();
    }
    _expenseController.dispose();
    _vatController.dispose();
    _pitController.dispose();
    _referenceController.dispose();
    _imageUrlController.dispose();
    super.dispose();
  }

  void _addSectorRow() {
    final used = _sectorRows.map((row) => row.sector).toSet();
    final next = TaxSector.values.firstWhere(
      (sector) => !used.contains(sector),
      orElse: () => TaxSector.SERVICE,
    );
    setState(() {
      _sectorRows.add(_SectorRevenueRow(sector: next));
      _error = null;
    });
  }

  void _removeSectorRow(int index) {
    if (_sectorRows.length <= 1) return;
    final removed = _sectorRows.removeAt(index);
    removed.dispose();
    setState(() => _error = null);
  }

  int? _parseNonNegativeVnd(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (!_strictNonNegativeVndPattern.hasMatch(trimmed)) return null;
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    final parsed = BigInt.tryParse(digits);
    if (parsed == null || parsed < BigInt.zero) return null;
    if (parsed > BigInt.from(RemoteTaxPeriodRepository.maxSafeMoneyVnd)) {
      return null;
    }
    return parsed.toInt();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final year = int.tryParse(_yearController.text.trim());
    if (year == null || year < 2000 || year > 2100) {
      setState(() => _error = 'Năm tính thuế phải từ 2000 đến 2100.');
      return;
    }

    final revenueBySector = <String, int>{};
    for (final row in _sectorRows) {
      if (revenueBySector.containsKey(row.sector.name)) {
        setState(
          () => _error =
              'Nhóm ngành "${_priorSectorLabel(row.sector)}" đang bị chọn trùng.',
        );
        return;
      }
      final revenue = _parseNonNegativeVnd(row.controller.text);
      if (revenue == null) {
        setState(
          () => _error =
              'Doanh thu phải là số nguyên không âm, tối đa 9.007.199.254.740.991 ₫.',
        );
        return;
      }
      revenueBySector[row.sector.name] = revenue;
    }

    final expense = _parseNonNegativeVnd(_expenseController.text);
    if (expense == null) {
      setState(() => _error = 'Chi phí hợp lệ phải là số nguyên không âm.');
      return;
    }
    final vat = _parseNonNegativeVnd(_vatController.text);
    if (vat == null) {
      setState(
        () => _error = 'Thuế GTGT đã kê khai phải là số nguyên không âm.',
      );
      return;
    }
    final pit = _parseNonNegativeVnd(_pitController.text);
    if (pit == null) {
      setState(
        () => _error = 'Thuế TNCN đã kê khai phải là số nguyên không âm.',
      );
      return;
    }

    final reference = _referenceController.text.trim();
    final imageUrl = _imageUrlController.text.trim();
    if (reference.isEmpty && imageUrl.isEmpty) {
      setState(
        () => _error =
            'Cần nhập mã tờ khai đã nộp hoặc đường dẫn ảnh tờ khai để đối chiếu.',
      );
      return;
    }

    final input = TaxPriorDeclarationInput(
      taxYear: year,
      filingPeriod: _filingPeriod,
      periodNumber: _periodNumber,
      revenueBySector: revenueBySector,
      eligibleExpenseVnd: expense,
      vatDeclaredVnd: vat,
      pitDeclaredVnd: pit,
      declarationReference: reference.isEmpty ? null : reference,
      declarationImageUrl: imageUrl.isEmpty ? null : imageUrl,
    );

    final fingerprint = jsonEncode(input.toJson());
    final idempotencyKey = _pendingKeys.putIfAbsent(fingerprint, _uuid.v4);

    setState(() {
      _isSaving = true;
      _error = null;
    });

    final submitScopeKey = ref.read(priorDeclarationHistoryScopeProvider);
    try {
      final result = await ref
          .read(taxPeriodRepositoryProvider)
          .importPriorDeclaration(input, idempotencyKey: idempotencyKey);
      if (submitScopeKey != null) {
        ref
            .read(priorDeclarationHistoryProvider.notifier)
            .record(
              SavedPriorDeclaration.fromImport(input: input, result: result),
              expectedScopeKey: submitScopeKey,
            );
      }
      _pendingKeys.clear();
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on TaxPeriodRepositoryException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Không thể lưu kỳ thuế lịch sử: $error');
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
    final periodNumbers = List<int>.generate(
      _filingPeriod.maxPeriodNumber,
      (index) => index + 1,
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
                    'Nhập kỳ thuế đã kê khai trước đó',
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
            Text(
              'Ghi nhận số liệu kỳ đã kê khai trước khi dùng ứng dụng để tính đúng doanh thu lũy kế năm.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _yearController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    decoration: const InputDecoration(
                      labelText: 'Năm tính thuế *',
                      counterText: '',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<TaxPriorFilingPeriod>(
                    initialValue: _filingPeriod,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Loại kỳ *',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final period in TaxPriorFilingPeriod.values)
                        DropdownMenuItem(
                          value: period,
                          child: Text(
                            period.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _isSaving
                        ? null
                        : (value) {
                            if (value == null) return;
                            setState(() {
                              _filingPeriod = value;
                              if (_periodNumber > value.maxPeriodNumber) {
                                _periodNumber = 1;
                              }
                              _error = null;
                            });
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _periodNumber,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Kỳ số *',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final number in periodNumbers)
                  DropdownMenuItem(
                    value: number,
                    child: Text(
                      _periodNumberLabel(_filingPeriod, number),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() {
                          _periodNumber = value;
                          _error = null;
                        });
                      }
                    },
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < _sectorRows.length; index++) ...[
              if (index > 0) const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<TaxSector>(
                      key: ValueKey('sector-dropdown-$index'),
                      initialValue: _sectorRows[index].sector,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: _sectorRows.length == 1
                            ? 'Nhóm ngành doanh thu *'
                            : 'Nhóm ngành ${index + 1} *',
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final sector in TaxSector.values)
                          DropdownMenuItem(
                            value: sector,
                            child: Text(
                              _priorSectorLabel(sector),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _isSaving
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() {
                                  _sectorRows[index].sector = value;
                                  _error = null;
                                });
                              }
                            },
                    ),
                  ),
                  if (_sectorRows.length > 1) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Xóa nhóm ngành',
                      onPressed: _isSaving
                          ? null
                          : () => _removeSectorRow(index),
                      icon: const Icon(
                        Icons.remove_circle_outline,
                        color: AppColors.error,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: ValueKey('sector-revenue-$index'),
                controller: _sectorRows[index].controller,
                enabled: !_isSaving,
                keyboardType: TextInputType.number,
                inputFormatters: const [VndLiveGroupFormatter()],
                decoration: InputDecoration(
                  labelText: _sectorRows.length == 1
                      ? 'Doanh thu đã kê khai (₫) *'
                      : 'Doanh thu nhóm ngành ${index + 1} (₫) *',
                  hintText: 'VD: 600.000.000',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
            if (_sectorRows.length < TaxSector.values.length) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _isSaving ? null : _addSectorRow,
                  icon: const Icon(Icons.add),
                  label: const Text('Thêm nhóm ngành'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _expenseController,
              enabled: !_isSaving,
              keyboardType: TextInputType.number,
              inputFormatters: const [VndLiveGroupFormatter()],
              decoration: const InputDecoration(
                labelText: 'Chi phí hợp lệ (₫)',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _vatController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [VndLiveGroupFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'GTGT đã nộp (₫)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _pitController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [VndLiveGroupFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'TNCN đã nộp (₫)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _referenceController,
              enabled: !_isSaving,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Mã / Số tờ khai đã nộp *',
                hintText: 'VD: TK-2026-Q1-001',
                counterText: '',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _imageUrlController,
              enabled: !_isSaving,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Đường dẫn ảnh tờ khai (tùy chọn)',
                hintText: 'https://...',
                counterText: '',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _error = null),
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
              label: 'Lưu kỳ thuế lịch sử',
              isLoading: _isSaving,
              onPressed: _isSaving ? null : () => unawaited(_submit()),
            ),
          ],
        ),
      ),
    );
  }
}

String _periodNumberLabel(TaxPriorFilingPeriod filingPeriod, int number) {
  return switch (filingPeriod) {
    TaxPriorFilingPeriod.MONTH => 'Tháng $number',
    TaxPriorFilingPeriod.QUARTER => 'Quý $number',
    TaxPriorFilingPeriod.YEAR => 'Cả năm',
  };
}

String _priorSectorLabel(TaxSector sector) => switch (sector) {
  TaxSector.GOODS_DISTRIBUTION => 'Phân phối, cung cấp hàng hóa',
  TaxSector.SERVICE => 'Dịch vụ',
  TaxSector.PRODUCTION_TRANSPORT => 'Sản xuất, vận tải, ăn uống',
  TaxSector.RENTAL_AGENT => 'Cho thuê tài sản, đại lý',
  TaxSector.DIGITAL_CONTENT => 'Nội dung thông tin số',
  TaxSector.OTHER => 'Hoạt động kinh doanh khác',
};
