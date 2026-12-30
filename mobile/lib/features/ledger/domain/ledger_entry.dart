import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:flutter/foundation.dart';

@immutable
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.book,
    required this.entryDate,
    required this.type,
    required this.amountVnd,
    this.refType,
    this.refId,
    this.category,
    this.note,
  });

  factory LedgerEntry.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final book = json['book'];
    final entryDate = json['entry_date'];
    final type = json['type'];
    if (id is! String ||
        book is! String ||
        entryDate is! String ||
        type is! String) {
      throw const FormatException('Dữ liệu bút toán sổ thu chi không hợp lệ.');
    }
    return LedgerEntry(
      id: id,
      book: book,
      entryDate: entryDate,
      type: type,
      amountVnd: MoneyFormat.parseJsonInt(
        json['amount_vnd'],
        field: 'amount_vnd',
        allowNegative: true,
      ),
      refType: json['ref_type'] as String?,
      refId: json['ref_id'] as String?,
      category: json['category'] as String?,
      note: json['note'] as String?,
    );
  }

  final String id;
  final String book;
  final String entryDate;
  final String type;
  final int amountVnd;
  final String? refType;
  final String? refId;
  final String? category;
  final String? note;

  bool get isExpense => type == 'EXPENSE';
  bool get isReversal => refType == 'SALE_REVERSAL';
  int get signedAmount => isExpense ? -amountVnd.abs() : amountVnd;
  bool get isNegative => signedAmount < 0;

  String get title {
    if (isReversal) return 'Hủy đơn';
    if (isExpense) return category ?? 'Chi phí';
    if (refType == 'SALE_PAYMENT') return 'Thanh toán đơn hàng';
    if (refType == 'SALE') return 'Bán hàng';
    return 'Sổ $_bookLabelName';
  }

  String get subtitle {
    final bookText = 'Sổ $_bookLabelName';
    if (isReversal) {
      final reason = note != null && note!.isNotEmpty ? ' • Lý do: $note' : '';
      return '$bookText$reason';
    }
    if (refType == 'SALE' && category != null) {
      return '$bookText • ${_sectorLabel(category!)}';
    }
    return bookText;
  }

  String get _bookLabelName {
    switch (book) {
      case 'REVENUE':
        return 'doanh thu';
      case 'EXPENSE':
        return 'chi phí';
      case 'CASH':
        return 'tiền mặt';
      case 'BANK':
        return 'ngân hàng';
      default:
        return book.toLowerCase();
    }
  }

  String _sectorLabel(String sector) {
    switch (sector) {
      case 'SERVICE':
        return 'Dịch vụ';
      case 'GOODS_DISTRIBUTION':
        return 'Phân phối hàng hóa';
      case 'PRODUCTION_TRANSPORT':
      case 'OTHER':
        return 'Sản xuất / Vận tải';
      case 'RENTAL_AGENT':
        return 'Cho thuê tài sản / Đại lý';
      case 'DIGITAL_CONTENT':
        return 'Nội dung số';
      default:
        return sector;
    }
  }
}
