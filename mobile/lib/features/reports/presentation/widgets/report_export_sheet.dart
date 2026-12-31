import 'dart:async';
import 'dart:math' as math;

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/device_file_exporter.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _ReportContentMode { summary, csv }

class ReportExportSheet extends ConsumerStatefulWidget {
  const ReportExportSheet({
    required this.title,
    required this.textContent,
    required this.csvContent,
    required this.messenger,
    this.csvFileName,
    super.key,
  });

  final String title;
  final String textContent;
  final String csvContent;
  final String? csvFileName;
  final ScaffoldMessengerState messenger;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String textContent,
    required String csvContent,
    String? csvFileName,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ReportExportSheet(
        title: title,
        textContent: textContent,
        csvContent: csvContent,
        csvFileName: csvFileName,
        messenger: messenger,
      ),
    );
  }

  @override
  ConsumerState<ReportExportSheet> createState() => _ReportExportSheetState();
}

class _ReportExportSheetState extends ConsumerState<ReportExportSheet> {
  _ReportContentMode _mode = _ReportContentMode.summary;
  bool _isSavingCsv = false;

  String get _selectedContent => switch (_mode) {
    _ReportContentMode.summary => widget.textContent,
    _ReportContentMode.csv => widget.csvContent,
  };

  String get _resolvedCsvFileName {
    final explicit = widget.csvFileName?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return DeviceFileExporter.sanitizeFileName(
        explicit.toLowerCase().endsWith('.csv') ? explicit : '$explicit.csv',
        fallback: 'bao_cao.csv',
      );
    }
    return 'bao_cao_taxbook.csv';
  }

  @override
  Widget build(BuildContext context) {
    final isCsv = _mode == _ReportContentMode.csv;
    final bottomInset = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.padding,
        AppSpacing.padding,
        AppSpacing.padding,
        AppSpacing.padding + bottomInset,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: AppTypography.titleLarge),
            const SizedBox(height: AppSpacing.padding),
            SegmentedButton<_ReportContentMode>(
              segments: const [
                ButtonSegment(
                  value: _ReportContentMode.summary,
                  label: Text('Bản tóm tắt'),
                ),
                ButtonSegment(
                  value: _ReportContentMode.csv,
                  label: Text('Dữ liệu CSV'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) {
                setState(() => _mode = selection.first);
              },
            ),
            if (isCsv) ...[
              const SizedBox(height: 8),
              Text(
                'Tệp CSV chuẩn UTF-8 mở trực tiếp trên Excel hoặc Google Sheets.',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.padding),
            Expanded(
              child: AppCard(
                padding: const EdgeInsets.all(AppSpacing.padding),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _selectedContent,
                    style: isCsv
                        ? const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            height: 1.5,
                          )
                        : AppTypography.bodyMedium,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.padding),
            PrimaryButton(
              label: 'Xuất file CSV về máy',
              isLoading: _isSavingCsv,
              onPressed: _isSavingCsv ? null : () => unawaited(_exportCsv()),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _isSavingCsv ? null : () => unawaited(_copyContent()),
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: Text(
                isCsv ? 'Sao chép nội dung CSV' : 'Sao chép bản tóm tắt',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportCsv() async {
    if (_isSavingCsv) return;
    setState(() => _isSavingCsv = true);
    try {
      final bytes = DeviceFileExporter.encodeCsvUtf8WithBom(widget.csvContent);
      final saved = await ref
          .read(deviceFileExporterProvider)
          .saveAndOpen(
            bytes: bytes,
            fileName: _resolvedCsvFileName,
            mimeType: 'text/csv',
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Đã xuất file CSV vào ${saved.location}.')),
        );
    } catch (error) {
      if (!mounted) return;
      widget.messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Không thể xuất file CSV: $error')),
        );
    } finally {
      if (mounted) setState(() => _isSavingCsv = false);
    }
  }

  Future<void> _copyContent() async {
    try {
      await Clipboard.setData(ClipboardData(text: _selectedContent));
    } on PlatformException {
      widget.messenger.showSnackBar(
        const SnackBar(content: Text('Không thể sao chép báo cáo.')),
      );
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.messenger.showSnackBar(
      const SnackBar(content: Text('Đã sao chép báo cáo vào bộ nhớ tạm')),
    );
  }
}
