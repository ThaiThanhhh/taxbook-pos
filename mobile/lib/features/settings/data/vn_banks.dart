/// Danh sách ~50 ngân hàng lớn Việt Nam, bundle tĩnh để chạy offline.
/// BIN = mã chuẩn Napas (6 số). Dữ liệu tham khảo từ danh sách Napas 2024.
library;

final class VnBank {
  const VnBank({
    required this.bin,
    required this.shortName,
    required this.name,
  });

  final String bin;
  final String shortName;
  final String name;

  @override
  String toString() => '$shortName – $name';
}

const List<VnBank> vnBanks = [
  VnBank(
    bin: '970432',
    shortName: 'VPBank',
    name: 'Ngân hàng Việt Nam Thịnh Vượng',
  ),
  VnBank(
    bin: '970436',
    shortName: 'Vietcombank',
    name: 'Ngân hàng Ngoại thương VN',
  ),
  VnBank(bin: '970422', shortName: 'MBBank', name: 'Ngân hàng Quân đội'),
  VnBank(
    bin: '970415',
    shortName: 'VietinBank',
    name: 'Ngân hàng Công thương VN',
  ),
  VnBank(
    bin: '970418',
    shortName: 'BIDV',
    name: 'Ngân hàng Đầu tư và Phát triển VN',
  ),
  VnBank(
    bin: '970403',
    shortName: 'Sacombank',
    name: 'Ngân hàng Sài Gòn Thương Tín',
  ),
  VnBank(
    bin: '970407',
    shortName: 'Techcombank',
    name: 'Ngân hàng Kỹ thương VN',
  ),
  VnBank(bin: '970416', shortName: 'ACB', name: 'Ngân hàng Á Châu'),
  VnBank(bin: '970423', shortName: 'TPBank', name: 'Ngân hàng Tiên Phong'),
  VnBank(bin: '970426', shortName: 'MSB', name: 'Ngân hàng Hàng hải VN'),
  VnBank(bin: '970427', shortName: 'VietABank', name: 'Ngân hàng Việt Á'),
  VnBank(bin: '970428', shortName: 'NamABank', name: 'Ngân hàng Nam Á'),
  VnBank(bin: '970429', shortName: 'SCB', name: 'Ngân hàng Sài Gòn'),
  VnBank(
    bin: '970430',
    shortName: 'PGBank',
    name: 'Ngân hàng Xăng dầu Petrolimex',
  ),
  VnBank(
    bin: '970431',
    shortName: 'Eximbank',
    name: 'Ngân hàng Xuất nhập khẩu VN',
  ),
  VnBank(
    bin: '970433',
    shortName: 'VietBank',
    name: 'Ngân hàng Việt Nam Thương Tín',
  ),
  VnBank(
    bin: '970437',
    shortName: 'HDBank',
    name: 'Ngân hàng Phát triển TP.HCM',
  ),
  VnBank(bin: '970438', shortName: 'BaoVietBank', name: 'Ngân hàng Bảo Việt'),
  VnBank(
    bin: '970439',
    shortName: 'PublicBank',
    name: 'Ngân hàng Public Việt Nam',
  ),
  VnBank(bin: '970440', shortName: 'SeABank', name: 'Ngân hàng Đông Nam Á'),
  VnBank(bin: '970441', shortName: 'VIB', name: 'Ngân hàng Quốc tế VN'),
  VnBank(bin: '970442', shortName: 'ABBank', name: 'Ngân hàng An Bình'),
  VnBank(bin: '970443', shortName: 'SHB', name: 'Ngân hàng Sài Gòn - Hà Nội'),
  VnBank(bin: '970444', shortName: 'CBBank', name: 'Ngân hàng Xây dựng VN'),
  VnBank(bin: '970445', shortName: 'OceanBank', name: 'Ngân hàng Đại Dương'),
  VnBank(
    bin: '970446',
    shortName: 'GPBank',
    name: 'Ngân hàng Dầu khí Toàn cầu',
  ),
  VnBank(bin: '970448', shortName: 'OCB', name: 'Ngân hàng Phương Đông'),
  VnBank(bin: '970449', shortName: 'LPBank', name: 'Ngân hàng Lộc Phát VN'),
  VnBank(bin: '970452', shortName: 'KienLongBank', name: 'Ngân hàng Kiên Long'),
  VnBank(
    bin: '970454',
    shortName: 'VietCapitalBank',
    name: 'Ngân hàng Bản Việt',
  ),
  VnBank(
    bin: '970455',
    shortName: 'IBKorea VN',
    name: 'Ngân hàng Công nghiệp Hàn Quốc – CN HCM',
  ),
  VnBank(bin: '970457', shortName: 'Woori', name: 'Ngân hàng Woori Việt Nam'),
  VnBank(bin: '970458', shortName: 'UOB', name: 'Ngân hàng United Overseas'),
  VnBank(bin: '970462', shortName: 'KBank', name: 'Ngân hàng KASIKORNBANK'),
  VnBank(
    bin: '970463',
    shortName: 'Co-opBank',
    name: 'Ngân hàng Hợp tác xã VN',
  ),
  VnBank(
    bin: '970480',
    shortName: 'SaigonBank',
    name: 'Ngân hàng Sài Gòn Công thương',
  ),
  VnBank(bin: '970481', shortName: 'BVBank', name: 'Ngân hàng Bắc Việt'),
  VnBank(bin: '970482', shortName: 'NCB', name: 'Ngân hàng Quốc dân'),
  VnBank(
    bin: '970489',
    shortName: 'Agribank',
    name: 'Ngân hàng Nông nghiệp và Phát triển NT',
  ),
  VnBank(
    bin: '970492',
    shortName: 'LienVietPostBank',
    name: 'Ngân hàng Bưu điện Liên Việt',
  ),
  VnBank(
    bin: '970498',
    shortName: 'ShinhanBank',
    name: 'Ngân hàng Shinhan Việt Nam',
  ),
  VnBank(bin: '970499', shortName: 'Cake', name: 'Ngân hàng số CAKE by VPBank'),
];
