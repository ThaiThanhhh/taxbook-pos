import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dt13_pos/core/ports/id_generator.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/utils/uuid_v7_id_generator.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/ledger/data/bank_statement_repository.dart';
import 'package:dt13_pos/features/ledger/domain/bank_statement_model.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BankStatementsScreen extends ConsumerStatefulWidget {
  const BankStatementsScreen({super.key});

  @override
  ConsumerState<BankStatementsScreen> createState() =>
      _BankStatementsScreenState();
}

class _BankStatementsScreenState extends ConsumerState<BankStatementsScreen> {
  static const _sampleCsv =
      'date,description,amount_vnd\n'
      '2026-12-01,Thanh toan don hang mau,1250000\n'
      '2026-12-02,Mua vat tu mau,-350000\n';

  String? _selectedStatus = 'MATCHED';
  bool _isImporting = false;
  final Set<String> _matchingLineIds = {};
  final Map<String, BankLine> _offlineLineUpdates = {};
  final Map<String, String> _pendingMatchKeys = {};
  late final IdGenerator _ids;

  @override
  void initState() {
    super.initState();
    _ids = UuidV7IdGenerator(ref.read(clockProvider));
  }

  Future<void> _pickCsv() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'CSV', extensions: ['csv']),
        ],
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      await _importCsv(bytes, file.name);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Không thể đọc tệp CSV: $error');
    }
  }

  Future<void> _importSample() async {
    await _importCsv(
      Uint8List.fromList(utf8.encode(_sampleCsv)),
      'sao_ke_mau.csv',
    );
  }

  Future<void> _importCsv(Uint8List bytes, String filename) async {
    if (_isImporting) return;
    setState(() => _isImporting = true);
    try {
      final result = await ref
          .read(bankStatementRepositoryProvider)
          .importCsv(bytes, filename);
      if (!mounted) return;
      _showMessage(_importMessage(result));
      _refreshMatches();
    } catch (error) {
      if (!mounted) return;
      _showMessage('Không thể nhập sao kê: $error');
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  String _importMessage(BankImportResult result) {
    if (result.isOfflineFallback) {
      return 'Đang ngoại tuyến: tệp chưa được tải lên; đang hiển thị sao kê mẫu để demo.';
    }
    return 'Đã nhập ${result.importedCount} dòng; '
        '${result.errorCount} dòng cần xác nhận.';
  }

  Future<void> _matchLine(BankLine line) async {
    if (_matchingLineIds.contains(line.id)) return;
    final repository = ref.read(bankStatementRepositoryProvider);
    final isOfflineDemo =
        ref
            .read(bankStatementMatchesProvider(_selectedStatus))
            .value
            ?.isOfflineFallback ==
        true;
    final matched = line.status != 'MATCHED';
    if (isOfflineDemo && !repository.isServerKnown(line.id)) {
      try {
        final updated = repository.matchOfflineLine(
          line.id,
          matched: matched,
        );
        if (!mounted) return;
        setState(() => _offlineLineUpdates[line.id] = updated);
        _showMessage('Đã cập nhật tạm trên thiết bị khi ngoại tuyến.');
      } catch (error) {
        if (!mounted) return;
        _showMessage('Không thể cập nhật đối soát: $error');
      }
      return;
    }
    final actionKey = '${line.id}:$matched';
    final idempotencyKey = _pendingMatchKeys.putIfAbsent(
      actionKey,
      _ids.newId,
    );
    setState(() => _matchingLineIds.add(line.id));
    try {
      final updated = await repository.matchLine(
        line.id,
        matched: matched,
        idempotencyKey: idempotencyKey,
      );
      if (!updated.syncPending) _pendingMatchKeys.remove(actionKey);
      if (!mounted) return;
      if (updated.syncPending) {
        setState(() => _offlineLineUpdates[line.id] = updated);
      }
      _showMessage(updated.syncPending
          ? 'Đã lưu yêu cầu trên thiết bị; đang chờ máy chủ đồng bộ.'
          : updated.status == 'MATCHED'
              ? 'Đã chốt khớp.'
              : 'Đã bỏ khớp.');
      _refreshMatches();
    } catch (error) {
      if (!mounted) return;
      _showMessage('Không thể cập nhật đối soát: $error');
    } finally {
      if (mounted) setState(() => _matchingLineIds.remove(line.id));
    }
  }

  void _refreshMatches() {
    ref.invalidate(bankStatementMatchesProvider('MATCHED'));
    ref.invalidate(bankStatementMatchesProvider('UNMATCHED'));
    ref.invalidate(bankStatementMatchesProvider(null));
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _tab({required String label, required String? status}) {
    final selected = _selectedStatus == status;
    return Expanded(
      child: Material(
        color: selected ? AppColors.primaryContainer : AppColors.surface,
        child: InkWell(
          onTap: () => setState(() => _selectedStatus = status),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              label,
              style: AppTypography.labelLarge.copyWith(
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = ref.watch(bankStatementMatchesProvider(_selectedStatus));
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        title: const Text('Sao kê & Đối soát'),
      ),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 2),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.padding),
            child: CustomPaint(
              painter: _DashedBorderPainter(),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.padding),
                child: Column(
                  children: [
                    const Icon(
                      Icons.upload_file_outlined,
                      size: 32,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Nhập tệp sao kê định dạng CSV',
                      style: AppTypography.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isImporting ? null : _pickCsv,
                          icon: const Icon(Icons.folder_open_outlined),
                          label: const Text('Chọn tệp CSV'),
                        ),
                        TextButton.icon(
                          onPressed: _isImporting ? null : _importSample,
                          icon: const Icon(Icons.science_outlined),
                          label: const Text('Dùng CSV mẫu'),
                        ),
                      ],
                    ),
                    if (_isImporting) ...[
                      const SizedBox(height: 8),
                      const CircularProgressIndicator(),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: Row(
                children: [
                  _tab(label: 'Khớp tự động', status: 'MATCHED'),
                  const SizedBox(
                    width: 1,
                    height: 48,
                    child: ColoredBox(color: AppColors.border),
                  ),
                  _tab(label: 'Cần xác nhận', status: 'UNMATCHED'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: matches.when(
              data: _buildLines,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => ErrorState(
                message: error.toString(),
                onRetry: () => ref.invalidate(
                  bankStatementMatchesProvider(_selectedStatus),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLines(BankStatementMatchResult result) {
    if (!result.isOfflineFallback) {
      final serverIds = result.items.map((line) => line.id).toSet();
      _offlineLineUpdates.removeWhere(
        (id, line) => line.syncPending && serverIds.contains(id),
      );
    }
    final lines = result.items
        .map(
          (line) => result.isOfflineFallback
              ? _offlineLineUpdates[line.id] ?? line
              : line,
        )
        .where(
          (line) => _selectedStatus == null || line.status == _selectedStatus,
        )
        .toList();
    if (result.isOfflineFallback) {
      for (final line in _offlineLineUpdates.values) {
        if ((_selectedStatus == null || line.status == _selectedStatus) &&
            !lines.any((item) => item.id == line.id)) {
          lines.add(line);
        }
      }
    }

    if (lines.isEmpty) {
      return Center(
        child: Text(
          _selectedStatus == 'MATCHED'
              ? 'Chưa có dòng sao kê khớp tự động'
              : 'Không có dòng sao kê cần xác nhận',
          style: AppTypography.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        4,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      children: [
        if (result.isOfflineFallback)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningContainer,
              borderRadius: BorderRadius.circular(AppSpacing.radius),
            ),
            child: Text(
              'Ngoại tuyến: đang hiển thị dữ liệu sao kê mẫu trên thiết bị.',
              style: AppTypography.bodySmall.copyWith(color: AppColors.warning),
            ),
          ),
        for (final line in lines) ...[
          _BankLineCard(
            line: line,
            isUpdating: _matchingLineIds.contains(line.id),
            onAction: () => _matchLine(line),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _BankLineCard extends StatelessWidget {
  const _BankLineCard({
    required this.line,
    required this.isUpdating,
    required this.onAction,
  });

  final BankLine line;
  final bool isUpdating;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final isMatched = line.status == 'MATCHED';
    final date = DateTime.tryParse(line.date);
    final dateLabel = date == null
        ? line.date
        : '${date.day.toString().padLeft(2, '0')}/'
              '${date.month.toString().padLeft(2, '0')}/${date.year}';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.account_balance_outlined,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dateLabel, style: AppTypography.labelMedium),
                    if (line.syncPending) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Chờ máy chủ đồng bộ',
                        style: AppTypography.labelMedium.copyWith(
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(line.description, style: AppTypography.bodyLarge),
                    if (line.suggestedEntryTitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Gợi ý: ${line.suggestedEntryTitle}',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                MoneyFormat.format(line.amountVnd),
                style: AppTypography.money.copyWith(
                  color: line.amountVnd < 0
                      ? AppColors.error
                      : AppColors.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: isUpdating ? null : onAction,
              child: Text(isMatched ? 'Bỏ khớp' : 'Chốt khớp'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final border = RRect.fromRectAndRadius(rect, const Radius.circular(12));
    final path = Path()..addRRect(border);
    final paint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + 8, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + 5;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) => false;
}
