import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/report_exporter.dart';
import 'package:dt13_pos/features/reports/domain/top_product.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DailyProfit export', () {
    const profit = DailyProfit(
      date: '2026-01-02',
      revenueVnd: 1250000,
      expenseVnd: 250000,
      profitVnd: 1000000,
    );

    test('định dạng bản tóm tắt và CSV tiếng Việt khi có lãi', () {
      expect(
        ReportExporter.formatDailyProfitText(profit),
        'BÁO CÁO LÃI/LỖ TRONG NGÀY\n'
        'Ngày: 02/01/2026\n'
        'Tổng doanh thu: 1.250.000 ₫\n'
        'Tổng chi phí: 250.000 ₫\n'
        'Lãi trong ngày: 1.000.000 ₫',
      );
      expect(
        ReportExporter.formatDailyProfitCsv(profit),
        'Ngày,Tổng doanh thu (VND),Tổng chi phí (VND),Lãi / Lỗ (VND),Kết quả\n'
        '02/01/2026,1250000,250000,1000000,Lãi',
      );
    });

    test('định dạng khoản lỗ có dấu âm trong bản tóm tắt và CSV', () {
      final loss = DailyProfit(
        date: profit.date,
        revenueVnd: 100000,
        expenseVnd: 350000,
        profitVnd: -250000,
      );

      expect(
        ReportExporter.formatDailyProfitText(loss),
        contains('Lỗ trong ngày: -250.000 ₫'),
      );
      expect(
        ReportExporter.formatDailyProfitCsv(loss),
        endsWith('02/01/2026,100000,350000,-250000,Lỗ'),
      );
    });
  });

  test('định dạng danh sách sản phẩm bán chạy dạng text và CSV tiếng Việt', () {
    const products = [
      TopProduct(productId: 'p-1', name: 'Cà phê', qty: 12, revenueVnd: 600000),
      TopProduct(
        productId: 'p,2',
        name: 'Trà "đặc biệt"',
        qty: 4,
        revenueVnd: 320000,
      ),
    ];

    expect(
      ReportExporter.formatTopProductsText(
        products,
        from: DateTime(2026, 1, 1),
        to: DateTime(2026, 1, 31),
      ),
      'BÁO CÁO SẢN PHẨM BÁN CHẠY\n'
      'Thời gian: 01/01/2026 - 31/01/2026\n'
      '\n'
      '1. Cà phê\n'
      '   Số lượng đã bán: 12\n'
      '   Doanh thu: 600.000 ₫\n'
      '\n'
      '2. Trà "đặc biệt"\n'
      '   Số lượng đã bán: 4\n'
      '   Doanh thu: 320.000 ₫',
    );
    expect(
      ReportExporter.formatTopProductsCsv(products),
      'STT,Mã sản phẩm,Tên sản phẩm,Số lượng bán,Doanh thu (VND)\n'
      '1,p-1,Cà phê,12,600000\n'
      '2,"p,2","Trà ""đặc biệt""",4,320000\n'
      'Tổng cộng,,,16,920000',
    );
  });

  test(
    'định dạng báo cáo dòng tiền dạng text và CSV tiếng Việt kèm tổng cộng',
    () {
      const days = [
        CashflowDay(date: '2026-12-20', inflowVnd: 1500000, outflowVnd: 400000),
        CashflowDay(date: '2026-12-21', inflowVnd: 300000, outflowVnd: 500000),
      ];

      expect(
        ReportExporter.formatCashflowText(
          days,
          from: DateTime(2026, 12, 20),
          to: DateTime(2026, 12, 21),
        ),
        'BÁO CÁO DÒNG TIỀN\n'
        'Thời gian: 20/12/2026 - 21/12/2026\n'
        'Tổng tiền vào: 1.800.000 ₫\n'
        'Tổng tiền ra: 900.000 ₫\n'
        'Dòng tiền ròng: 900.000 ₫\n'
        '\n'
        '1. 20/12/2026\n'
        '   Tiền vào: 1.500.000 ₫\n'
        '   Tiền ra: 400.000 ₫\n'
        '   Dòng tiền ròng: 1.100.000 ₫\n'
        '\n'
        '2. 21/12/2026\n'
        '   Tiền vào: 300.000 ₫\n'
        '   Tiền ra: 500.000 ₫\n'
        '   Dòng tiền ròng: -200.000 ₫',
      );
      expect(
        ReportExporter.formatCashflowCsv(days),
        'Ngày,Tổng tiền vào (VND),Tổng tiền ra (VND),Dòng tiền ròng (VND),'
        'Tiền mặt vào (VND),Tiền mặt ra (VND),'
        'Chuyển khoản vào (VND),Chuyển khoản ra (VND),'
        'Kênh khác vào (VND),Kênh khác ra (VND)\n'
        '20/12/2026,1500000,400000,1100000,0,0,0,0,0,0\n'
        '21/12/2026,300000,500000,-200000,0,0,0,0,0,0\n'
        'Tổng cộng,1800000,900000,900000,0,0,0,0,0,0',
      );
    },
  );

  test('xuất báo cáo dòng tiền mở rộng có Tiền mặt, Chuyển khoản và Khác', () {
    const days = [
      CashflowDay(
        date: '2026-12-20',
        inflowVnd: 1500000,
        outflowVnd: 400000,
        cashInflowVnd: 900000,
        cashOutflowVnd: 250000,
        bankInflowVnd: 500000,
        bankOutflowVnd: 150000,
        otherInflowVnd: 100000,
        otherOutflowVnd: 0,
      ),
    ];

    final text = ReportExporter.formatCashflowText(
      days,
      from: DateTime(2026, 12, 20),
      to: DateTime(2026, 12, 20),
    );
    expect(text, contains('Tiền mặt: vào 900.000 ₫ / ra 250.000 ₫'));
    expect(text, contains('Chuyển khoản: vào 500.000 ₫ / ra 150.000 ₫'));
    expect(text, contains('Khác / Thẻ: vào 100.000 ₫ / ra 0 ₫'));

    expect(
      ReportExporter.formatCashflowCsv(days),
      'Ngày,Tổng tiền vào (VND),Tổng tiền ra (VND),Dòng tiền ròng (VND),'
      'Tiền mặt vào (VND),Tiền mặt ra (VND),'
      'Chuyển khoản vào (VND),Chuyển khoản ra (VND),'
      'Kênh khác vào (VND),Kênh khác ra (VND)\n'
      '20/12/2026,1500000,400000,1100000,900000,250000,500000,150000,100000,0\n'
      'Tổng cộng,1500000,400000,1100000,900000,250000,500000,150000,100000,0',
    );
  });
}
