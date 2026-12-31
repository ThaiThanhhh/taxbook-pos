import 'dart:convert';
import 'dart:typed_data';

import 'package:dt13_pos/core/widgets/device_file_exporter.dart';
import 'package:dt13_pos/features/reports/presentation/widgets/report_export_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingFileExporter implements DeviceFileExporter {
  final List<({Uint8List bytes, String fileName, String mimeType})> saved = [];

  @override
  Future<ExportedFileResult> saveAndOpen({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    bool openAfterSave = true,
  }) async {
    saved.add((bytes: bytes, fileName: fileName, mimeType: mimeType));
    return ExportedFileResult(
      fileName: fileName,
      location: 'Tải xuống/$fileName',
      opened: true,
    );
  }
}

void main() {
  testWidgets('Xuất file CSV về máy lưu đúng bytes UTF-8 BOM và tên tệp .csv', (
    tester,
  ) async {
    final exporter = _CapturingFileExporter();
    const csv = 'ngay,tien_vao_vnd,tien_ra_vnd\n2026-12-31,0,350000';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [deviceFileExporterProvider.overrideWithValue(exporter)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => ReportExportSheet.show(
                  context,
                  title: 'Xuất báo cáo dòng tiền',
                  textContent: 'Tóm tắt dòng tiền',
                  csvContent: csv,
                  csvFileName: 'bao_cao_dong_tien_20261231.csv',
                ),
                child: const Text('Mở xuất'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở xuất'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xuất file CSV về máy'));
    await tester.pumpAndSettle();

    expect(exporter.saved, hasLength(1));
    final file = exporter.saved.single;
    expect(file.fileName, 'bao_cao_dong_tien_20261231.csv');
    expect(file.mimeType, 'text/csv');
    // Kiểm tra có UTF-8 BOM (EF BB BF) và đúng nội dung CSV phía sau.
    expect(file.bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    expect(utf8.decode(file.bytes.sublist(3)), csv);
    expect(
      find.text(
        'Đã xuất file CSV vào Tải xuống/bao_cao_dong_tien_20261231.csv.',
      ),
      findsOneWidget,
    );
  });
}
