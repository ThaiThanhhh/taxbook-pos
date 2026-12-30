import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OcrInvoiceResult', () {
    test('đọc dữ liệu OCR và ánh xạ thành bút toán chi phí', () {
      final result = OcrInvoiceResult.fromJson({
        'filename': 'invoice.jpg',
        'extracted_data': {
          'tax_code': '0123456789',
          'invoice_date': '05/11/2026',
          'total_amount': 150000,
          'need_user_confirmation': true,
        },
      });

      expect(result.filename, 'invoice.jpg');
      expect(result.taxCode, '0123456789');
      expect(result.needUserConfirmation, isTrue);

      final entry = result.toLedgerEntry(
        category: 'Văn phòng phẩm',
        customNote: 'Mua giấy',
      );
      expect(entry.book, 'EXPENSE');
      expect(entry.type, 'EXPENSE');
      expect(entry.refType, 'EXPENSE');
      expect(entry.entryDate, '2026-11-05');
      expect(entry.amountVnd, 150000);
      expect(entry.category, 'Văn phòng phẩm');
      expect(entry.note, '0123456789 • Mua giấy');
    });

    test('dùng seller_vat_code và ngày hiện tại khi ngày hóa đơn null', () {
      final result = OcrInvoiceResult.fromJson({
        'filename': 'invoice.jpg',
        'extracted_data': {
          'seller_vat_code': '9876543210',
          'total_amount': 100000,
        },
      });

      final entry = result.toLedgerEntry(category: 'Khác');
      final today = DateTime.now();
      final expectedDate =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-'
          '${today.day.toString().padLeft(2, '0')}';
      expect(entry.entryDate, expectedDate);
      expect(entry.note, '9876543210');
    });

    test('báo lỗi khi thiếu tổng tiền', () {
      final result = OcrInvoiceResult.fromJson({
        'filename': 'invoice.jpg',
        'extracted_data': <String, dynamic>{},
      });

      expect(() => result.toLedgerEntry(category: 'Khác'), throwsStateError);
    });

    test('chấp nhận mốc trên cùng 9007199254740991', () {
      const result = OcrInvoiceResult(
        filename: 'max.jpg',
        invoiceDate: '05/11/2026',
        totalAmount: 9007199254740991,
        needUserConfirmation: true,
      );

      final entry = result.toLedgerEntry(category: 'Hàng hóa');
      expect(entry.amountVnd, OcrInvoiceResult.maxSafeMoneyVnd);
    });

    test(
      'chặn số thập phân, 1e20, ngay sau mốc trên cùng, không hữu hạn và <= 0 trước toInt()',
      () {
        const invalidAmounts = <double>[
          100.5,
          150000.75,
          9007199254740992,
          1e20,
          double.nan,
          double.infinity,
          double.negativeInfinity,
          0,
          -100,
        ];

        for (final amount in invalidAmounts) {
          final result = OcrInvoiceResult(
            filename: 'bad.jpg',
            invoiceDate: '05/11/2026',
            totalAmount: amount,
            needUserConfirmation: true,
          );
          expect(
            () => result.toLedgerEntry(category: 'Khác'),
            throwsFormatException,
            reason: 'Phải chặn số tiền không hợp lệ: $amount',
          );
        }
      },
    );

    test('nhận diện đúng status LOW_QUALITY và DRAFT theo chuẩn OpenAPI', () {
      final lowQuality = OcrInvoiceResult.fromJson({
        'status': 'LOW_QUALITY',
        'confidence': 0.35,
        'draft': {
          'date': '2026-12-20',
          'amount_vnd': 180000,
          'category': 'Nhập hàng',
          'vendor': 'Cửa hàng A',
        },
      });
      expect(lowQuality.isLowQuality, isTrue);
      expect(lowQuality.needUserConfirmation, isTrue);
      expect(lowQuality.invoiceDate, '20/12/2026');
      expect(lowQuality.totalAmount, 180000);
      expect(lowQuality.suggestedCategory, 'Nhập hàng');

      final draft = OcrInvoiceResult.fromJson({
        'status': 'DRAFT',
        'confidence': 0.92,
        'draft': {
          'date': '2026-12-21',
          'amount_vnd': 250000,
          'category': 'Điện / Nước',
        },
      });
      expect(draft.isLowQuality, isFalse);
      expect(draft.needUserConfirmation, isTrue);
    });
  });
}
