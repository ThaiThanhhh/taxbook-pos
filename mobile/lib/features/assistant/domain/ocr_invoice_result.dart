import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';

class OcrWarning {
  const OcrWarning({required this.code, required this.message, this.field});

  factory OcrWarning.fromJson(Map<String, dynamic> json) {
    return OcrWarning(
      code: (json['code'] as String?)?.trim() ?? '',
      message: (json['message'] as String?)?.trim() ?? '',
      field: (json['field'] as String?)?.trim(),
    );
  }

  final String code;
  final String message;
  final String? field;
}

class OcrInvoiceResult {
  const OcrInvoiceResult({
    required this.filename,
    required this.needUserConfirmation,
    this.taxCode,
    this.invoiceDate,
    this.totalAmount,
    this.suggestedCategory,
    this.confidence,
    this.isLowQuality = false,
    this.warnings = const [],
  });

  factory OcrInvoiceResult.fromJson(
    Map<String, dynamic> json, {
    String fallbackFilename = 'hoa_don.jpg',
  }) {
    final filename = (json['filename'] as String?) ?? fallbackFilename;
    final warnings = _parseWarnings(json['warnings']);

    // Hỗ trợ định dạng chuẩn api/openapi.yaml: { status, draft: { date, amount_vnd, category, vendor }, confidence }
    final draft = json['draft'];
    if (draft is Map<String, dynamic>) {
      final status = json['status'] as String? ?? 'DRAFT';
      final rawDate = draft['date'] as String?;
      final rawTaxCode = draft['supplier_tax_code'] as String?;
      final rawVendor = draft['vendor'] as String?;
      return OcrInvoiceResult(
        filename: filename,
        taxCode: (rawTaxCode != null && rawTaxCode.trim().isNotEmpty)
            ? rawTaxCode.trim()
            : rawVendor,
        invoiceDate: _normalizeDateToDisplay(rawDate),
        totalAmount: (draft['amount_vnd'] as num?)?.toDouble(),
        suggestedCategory: draft['category'] as String?,
        confidence: (json['confidence'] as num?)?.toDouble(),
        needUserConfirmation: true,
        isLowQuality: status == 'LOW_QUALITY',
        warnings: warnings,
      );
    }

    // Hỗ trợ định dạng AI service: { filename, extracted_data: { tax_code, invoice_date, total_amount, need_user_confirmation } }
    final extractedData =
        json['extracted_data'] as Map<String, dynamic>? ?? const {};
    final status = json['status'] as String?;

    return OcrInvoiceResult(
      filename: filename,
      taxCode:
          (extractedData['tax_code'] ?? extractedData['seller_vat_code'])
              as String?,
      invoiceDate: _normalizeDateToDisplay(
        extractedData['invoice_date'] as String?,
      ),
      totalAmount: (extractedData['total_amount'] as num?)?.toDouble(),
      suggestedCategory: extractedData['category'] as String?,
      confidence: (json['confidence'] as num?)?.toDouble(),
      needUserConfirmation:
          extractedData['need_user_confirmation'] as bool? ?? true,
      isLowQuality:
          status == 'LOW_QUALITY' ||
          (extractedData['is_low_quality'] as bool? ?? false),
      warnings: warnings,
    );
  }

  static List<OcrWarning> _parseWarnings(Object? raw) {
    if (raw is! List) return const [];
    final result = <OcrWarning>[];
    for (final item in raw) {
      if (item is Map) {
        final warning = OcrWarning.fromJson(Map<String, dynamic>.from(item));
        if (warning.message.isNotEmpty) result.add(warning);
      } else if (item is String && item.trim().isNotEmpty) {
        result.add(OcrWarning(code: '', message: item.trim()));
      }
    }
    return List.unmodifiable(result);
  }

  static String? _normalizeDateToDisplay(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    // Chuyển YYYY-MM-DD (ISO từ openapi.yaml) sang DD/MM/YYYY cho form UI
    final isoMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(trimmed);
    if (isoMatch != null) {
      return '${isoMatch.group(3)}/${isoMatch.group(2)}/${isoMatch.group(1)}';
    }
    return trimmed;
  }

  /// Giới hạn số nguyên VND an toàn khớp Backend (`Number.MAX_SAFE_INTEGER`, 2^53 - 1).
  static const int maxSafeMoneyVnd = 9007199254740991;
  static const double _maxSafeMoneyVndDouble = 9007199254740991.0;

  /// Kiểm tra số tiền VND phải là số nguyên dương hữu hạn trong `1..maxSafeMoneyVnd`
  /// trước khi chuyển đổi sang `int`.
  static int parseSafePositiveVnd(num value) {
    if (value is int) {
      if (value <= 0 || value > maxSafeMoneyVnd) {
        throw const FormatException(
          'Tổng tiền phải là số nguyên VND từ 1 đến $maxSafeMoneyVnd.',
        );
      }
      return value;
    }
    final asDouble = value.toDouble();
    if (!asDouble.isFinite ||
        asDouble <= 0 ||
        asDouble > _maxSafeMoneyVndDouble ||
        asDouble != asDouble.truncateToDouble()) {
      throw const FormatException(
        'Tổng tiền phải là số nguyên VND hữu hạn từ 1 đến $maxSafeMoneyVnd.',
      );
    }
    return asDouble.toInt();
  }

  final String filename;
  final String? taxCode;
  final String? invoiceDate;
  final double? totalAmount;
  final String? suggestedCategory;
  final double? confidence;
  final bool needUserConfirmation;
  final bool isLowQuality;
  final List<OcrWarning> warnings;

  LedgerEntry toLedgerEntry({required String category, String? customNote}) {
    final amount = totalAmount;
    if (amount == null) {
      throw StateError('Không thể tạo bút toán khi chưa có tổng tiền hóa đơn.');
    }
    final amountVnd = parseSafePositiveVnd(amount);

    final noteParts = [taxCode, customNote]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();

    return LedgerEntry(
      id: 'ocr-${DateTime.now().microsecondsSinceEpoch}',
      book: 'EXPENSE',
      entryDate: _toEntryDate(),
      type: 'EXPENSE',
      amountVnd: amountVnd,
      refType: 'EXPENSE',
      category: category,
      note: noteParts.isEmpty ? null : noteParts.join(' • '),
    );
  }

  String _toEntryDate() {
    final date = invoiceDate;
    if (date == null) {
      return _formatDate(DateTime.now());
    }

    final parts = date.split('/');
    if (parts.length != 3) {
      throw FormatException('Ngày hóa đơn phải có định dạng DD/MM/YYYY.', date);
    }

    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) {
      throw FormatException('Ngày hóa đơn không hợp lệ.', date);
    }

    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      throw FormatException('Ngày hóa đơn không hợp lệ.', date);
    }
    return _formatDate(parsed);
  }

  String _formatDate(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}
