import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/top_product.dart';
import 'package:intl/intl.dart';

abstract final class ReportExporter {
  static final DateFormat _displayDate = DateFormat('dd/MM/yyyy');
  static final NumberFormat _vnd = NumberFormat('#,##0', 'vi_VN');

  static String formatDailyProfitText(DailyProfit profit) {
    final parsed = DateTime.tryParse(profit.date);
    final dateLabel = parsed != null
        ? _displayDate.format(parsed)
        : profit.date;
    final result = StringBuffer()
      ..writeln('BÁO CÁO LÃI/LỖ TRONG NGÀY')
      ..writeln('Ngày: $dateLabel')
      ..writeln('Tổng doanh thu: ${_formatVnd(profit.revenueVnd)}')
      ..writeln('Tổng chi phí: ${_formatVnd(profit.expenseVnd)}')
      ..write(
        '${profit.profitVnd < 0 ? 'Lỗ' : 'Lãi'} trong ngày: '
        '${_formatVnd(profit.profitVnd)}',
      );
    return result.toString();
  }

  static String formatDailyProfitCsv(DailyProfit profit) {
    final parsed = DateTime.tryParse(profit.date);
    final dateLabel = parsed != null
        ? _displayDate.format(parsed)
        : profit.date;
    final status = profit.profitVnd < 0 ? 'Lỗ' : 'Lãi';
    return [
      'Ngày,Tổng doanh thu (VND),Tổng chi phí (VND),Lãi / Lỗ (VND),Kết quả',
      '${_escapeCsv(dateLabel)},${profit.revenueVnd},'
          '${profit.expenseVnd},${profit.profitVnd},$status',
    ].join('\n');
  }

  static String formatTopProductsText(
    List<TopProduct> products, {
    required DateTime from,
    required DateTime to,
  }) {
    final result = StringBuffer()
      ..writeln('BÁO CÁO SẢN PHẨM BÁN CHẠY')
      ..writeln(
        'Thời gian: ${_displayDate.format(from)} - ${_displayDate.format(to)}',
      );
    if (products.isEmpty) {
      result.write('Không có sản phẩm bán trong khoảng thời gian này.');
      return result.toString();
    }

    for (var index = 0; index < products.length; index++) {
      final product = products[index];
      result
        ..writeln()
        ..writeln('${index + 1}. ${product.name}')
        ..writeln('   Số lượng đã bán: ${product.qty}')
        ..write('   Doanh thu: ${_formatVnd(product.revenueVnd)}');
      if (index < products.length - 1) result.writeln();
    }
    return result.toString();
  }

  static String formatTopProductsCsv(List<TopProduct> products) {
    final rows = <String>[
      'STT,Mã sản phẩm,Tên sản phẩm,Số lượng bán,Doanh thu (VND)',
    ];
    var totalQty = 0;
    var totalRevenue = 0;
    for (var index = 0; index < products.length; index++) {
      final product = products[index];
      totalQty += product.qty;
      totalRevenue += product.revenueVnd;
      rows.add(
        '${index + 1},${_escapeCsv(product.productId)},'
        '${_escapeCsv(product.name)},${product.qty},${product.revenueVnd}',
      );
    }
    if (products.isNotEmpty) {
      rows.add('Tổng cộng,,,$totalQty,$totalRevenue');
    }
    return rows.join('\n');
  }

  static String formatCashflowText(
    List<CashflowDay> days, {
    required DateTime from,
    required DateTime to,
  }) {
    final totalInflow = days.fold<int>(0, (sum, day) => sum + day.inflowVnd);
    final totalOutflow = days.fold<int>(0, (sum, day) => sum + day.outflowVnd);
    final totalNet = totalInflow - totalOutflow;
    final hasBreakdown = days.any((day) => day.hasChannelBreakdown);
    final totalCashIn = days.fold<int>(
      0,
      (sum, day) => sum + day.cashInflowVnd,
    );
    final totalCashOut = days.fold<int>(
      0,
      (sum, day) => sum + day.cashOutflowVnd,
    );
    final totalBankIn = days.fold<int>(
      0,
      (sum, day) => sum + day.bankInflowVnd,
    );
    final totalBankOut = days.fold<int>(
      0,
      (sum, day) => sum + day.bankOutflowVnd,
    );
    final totalOtherIn = days.fold<int>(
      0,
      (sum, day) => sum + day.otherInflowVnd,
    );
    final totalOtherOut = days.fold<int>(
      0,
      (sum, day) => sum + day.otherOutflowVnd,
    );

    final result = StringBuffer()
      ..writeln('BÁO CÁO DÒNG TIỀN')
      ..writeln(
        'Thời gian: ${_displayDate.format(from)} - ${_displayDate.format(to)}',
      )
      ..writeln('Tổng tiền vào: ${_formatVnd(totalInflow)}')
      ..writeln('Tổng tiền ra: ${_formatVnd(totalOutflow)}')
      ..write('Dòng tiền ròng: ${_formatVnd(totalNet)}');

    if (hasBreakdown) {
      result
        ..writeln()
        ..write(
          '  • Tiền mặt: vào ${_formatVnd(totalCashIn)} / ra ${_formatVnd(totalCashOut)}',
        )
        ..writeln()
        ..write(
          '  • Chuyển khoản: vào ${_formatVnd(totalBankIn)} / ra ${_formatVnd(totalBankOut)}',
        );
      if (totalOtherIn > 0 || totalOtherOut > 0) {
        result
          ..writeln()
          ..write(
            '  • Khác / Thẻ: vào ${_formatVnd(totalOtherIn)} / ra ${_formatVnd(totalOtherOut)}',
          );
      }
    }

    if (days.isEmpty) {
      result
        ..writeln()
        ..write('Không có giao dịch dòng tiền trong khoảng thời gian này.');
      return result.toString();
    }

    for (var index = 0; index < days.length; index++) {
      final day = days[index];
      final parsed = day.parsedDate;
      final label = parsed != null ? _displayDate.format(parsed) : day.date;
      result
        ..writeln()
        ..writeln()
        ..writeln('${index + 1}. $label')
        ..writeln('   Tiền vào: ${_formatVnd(day.inflowVnd)}')
        ..writeln('   Tiền ra: ${_formatVnd(day.outflowVnd)}')
        ..write('   Dòng tiền ròng: ${_formatVnd(day.netVnd)}');
      if (day.hasChannelBreakdown) {
        result
          ..writeln()
          ..write(
            '   Tiền mặt: +${_formatVnd(day.cashInflowVnd)} / -${_formatVnd(day.cashOutflowVnd)}',
          )
          ..writeln()
          ..write(
            '   Chuyển khoản: +${_formatVnd(day.bankInflowVnd)} / -${_formatVnd(day.bankOutflowVnd)}',
          );
        if (day.otherInflowVnd > 0 || day.otherOutflowVnd > 0) {
          result
            ..writeln()
            ..write(
              '   Khác / Thẻ: +${_formatVnd(day.otherInflowVnd)} / -${_formatVnd(day.otherOutflowVnd)}',
            );
        }
      }
    }
    return result.toString();
  }

  static String formatCashflowCsv(List<CashflowDay> days) {
    final rows = <String>[
      'Ngày,Tổng tiền vào (VND),Tổng tiền ra (VND),Dòng tiền ròng (VND),'
          'Tiền mặt vào (VND),Tiền mặt ra (VND),'
          'Chuyển khoản vào (VND),Chuyển khoản ra (VND),'
          'Kênh khác vào (VND),Kênh khác ra (VND)',
    ];
    var totalIn = 0;
    var totalOut = 0;
    var totalCashIn = 0;
    var totalCashOut = 0;
    var totalBankIn = 0;
    var totalBankOut = 0;
    var totalOtherIn = 0;
    var totalOtherOut = 0;

    for (final day in days) {
      final parsed = day.parsedDate;
      final dateLabel = parsed != null ? _displayDate.format(parsed) : day.date;
      totalIn += day.inflowVnd;
      totalOut += day.outflowVnd;
      totalCashIn += day.cashInflowVnd;
      totalCashOut += day.cashOutflowVnd;
      totalBankIn += day.bankInflowVnd;
      totalBankOut += day.bankOutflowVnd;
      totalOtherIn += day.otherInflowVnd;
      totalOtherOut += day.otherOutflowVnd;
      rows.add(
        '${_escapeCsv(dateLabel)},${day.inflowVnd},${day.outflowVnd},${day.netVnd},'
        '${day.cashInflowVnd},${day.cashOutflowVnd},'
        '${day.bankInflowVnd},${day.bankOutflowVnd},'
        '${day.otherInflowVnd},${day.otherOutflowVnd}',
      );
    }
    if (days.isNotEmpty) {
      rows.add(
        'Tổng cộng,$totalIn,$totalOut,${totalIn - totalOut},'
        '$totalCashIn,$totalCashOut,'
        '$totalBankIn,$totalBankOut,'
        '$totalOtherIn,$totalOtherOut',
      );
    }
    return rows.join('\n');
  }

  static String _formatVnd(int amount) {
    final sign = amount < 0 ? '-' : '';
    return '$sign${_vnd.format(amount.abs())} ₫';
  }

  static String _escapeCsv(String value) {
    if (!value.contains(',') &&
        !value.contains('"') &&
        !value.contains('\n') &&
        !value.contains('\r')) {
      return value;
    }
    return '"${value.replaceAll('"', '""')}"';
  }
}
