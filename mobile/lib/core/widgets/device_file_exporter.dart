import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Kết quả lưu tệp xuất (PDF / CSV) về thiết bị.
@immutable
class ExportedFileResult {
  const ExportedFileResult({
    required this.fileName,
    required this.location,
    this.opened = false,
  });

  final String fileName;
  final String location;
  final bool opened;
}

/// Giao diện lưu tệp PDF / CSV ra bộ nhớ thiết bị và mở nếu có ứng dụng phù hợp.
abstract class DeviceFileExporter {
  Future<ExportedFileResult> saveAndOpen({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    bool openAfterSave = true,
  });

  /// Mã hóa CSV dạng UTF-8 kèm BOM để Excel / Google Sheets hiển thị đúng dấu tiếng Việt.
  static Uint8List encodeCsvUtf8WithBom(String csvContent) {
    final utf8Bytes = utf8.encode(csvContent);
    final result = Uint8List(3 + utf8Bytes.length);
    result[0] = 0xEF;
    result[1] = 0xBB;
    result[2] = 0xBF;
    result.setRange(3, result.length, utf8Bytes);
    return result;
  }

  /// Làm sạch tên tệp để không chứa ký tự đặc biệt hoặc path traversal.
  static String sanitizeFileName(String raw, {required String fallback}) {
    final base = raw.split('/').last.split('\\').last.trim();
    final cleaned = base.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return cleaned.isEmpty ? fallback : cleaned;
  }
}

class PlatformDeviceFileExporter implements DeviceFileExporter {
  const PlatformDeviceFileExporter();

  static const MethodChannel _channel = MethodChannel(
    'vn.dt13.dt13_pos/file_export',
  );

  @override
  Future<ExportedFileResult> saveAndOpen({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    bool openAfterSave = true,
  }) async {
    final safeName = DeviceFileExporter.sanitizeFileName(
      fileName,
      fallback: 'taxbook_export.bin',
    );
    if (bytes.isEmpty) {
      throw const FormatException('Tệp xuất đang trống.');
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('saveToDownloads', {
            'fileName': safeName,
            'mimeType': mimeType,
            'bytes': bytes,
            'openAfterSave': openAfterSave,
          });
      if (raw == null) {
        throw const FileSystemException(
          'Không nhận được phản hồi khi lưu tệp.',
        );
      }
      return ExportedFileResult(
        fileName: (raw['fileName'] as String?) ?? safeName,
        location: (raw['location'] as String?) ?? 'Tải xuống/$safeName',
        opened: raw['opened'] as bool? ?? false,
      );
    }

    final dir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return ExportedFileResult(
      fileName: safeName,
      location: file.path,
      opened: false,
    );
  }
}

final deviceFileExporterProvider = Provider<DeviceFileExporter>(
  (ref) => const PlatformDeviceFileExporter(),
);
