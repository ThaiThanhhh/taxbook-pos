import 'package:flutter_riverpod/legacy.dart';

/// Ngành hàng của hộ kinh doanh. Tỷ lệ thuế khoán gắn với từng ngành.
enum Industry {
  fb('Ăn uống / F&B', 'GTGT 3% · TNCN 1.5%', '🍜'),
  grocery('Tạp hóa', 'GTGT 1% · TNCN 0.5%', '🏪'),
  repair('Sửa chữa', 'GTGT 5% · TNCN 2%', '🔧'),
  cafe('Cà phê / Giải khát', 'GTGT 3% · TNCN 1.5%', '☕'),
  fashion('Thời trang', 'GTGT 3% · TNCN 1.5%', '👕'),
  other('Khác', 'Nhóm chung', '📦');

  const Industry(this.label, this.taxSummary, this.emoji);

  /// Nhãn hiển thị trên UI.
  final String label;

  /// Tóm tắt tỷ lệ thuế theo ngành, ví dụ "GTGT 3% · TNCN 1.5%".
  final String taxSummary;

  final String emoji;

  /// Chuyển chuỗi đã lưu về [Industry]. Chuỗi lạ → [Industry.fb]
  /// (mặc định an toàn khi thêm ngành mới nhưng chưa migrate dữ liệu cũ).
  static Industry parse(String? raw) => Industry.values.firstWhere(
    (i) => i.name == raw,
    orElse: () => Industry.fb,
  );

  /// Số sản phẩm mẫu sẽ nạp ở bước hoàn tất (M-13), theo ngành.
  int get sampleProductCount =>
      this == Industry.grocery || this == Industry.repair ? 30 : 30;

  /// Mô tả nhóm dữ liệu mẫu hiển thị ở M-13.
  String get sampleProductLine {
    switch (this) {
      case Industry.fb:
      case Industry.cafe:
        return '30 món theo ngành F&B';
      case Industry.grocery:
        return '30 món theo ngành tạp hóa';
      case Industry.repair:
        return '30 món theo ngành sửa chữa';
      case Industry.fashion:
        return '30 món theo ngành thời trang';
      case Industry.other:
        return '30 món theo nhóm chung';
    }
  }
}

/// Thông tin hộ kinh doanh thu thập ở các bước onboarding M-11 → M-12.
class BusinessSetup {
  const BusinessSetup({
    required this.shopName,
    this.address,
    required this.phone,
    required this.industry,
  });

  /// Tên quán — trường bắt buộc duy nhất của luồng.
  final String shopName;

  /// Địa chỉ, có thể bỏ trống.
  final String? address;

  final String phone;

  final Industry industry;

  /// Bản sao với ngành đã thay đổi.
  BusinessSetup copyWith({Industry? industry}) => BusinessSetup(
    shopName: shopName,
    address: address,
    phone: phone,
    industry: industry ?? this.industry,
  );

  /// Mã hoá một dòng để lưu vào secure storage. Không dùng JSON để giữ
  /// dependency tối thiểu — các trường ngăn bằng `|`, dữ liệu người dùng
  /// nhập được escape ký tự đó.
  String encode() {
    String esc(String s) => s.replaceAll('|', '/');
    return [
      esc(shopName),
      esc(address ?? ''),
      esc(phone),
      industry.name,
    ].join('|');
  }

  /// Ngược lại với [encode]. Chuỗi rỗng/null → null để caller phân biệt
  /// "chưa từng lưu" với "lưu rồi nhưng trống".
  static BusinessSetup? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split('|');
    if (parts.length != 4) return null;
    final name = parts[0].trim();
    if (name.isEmpty) return null;
    return BusinessSetup(
      shopName: name,
      address: parts[1].isEmpty ? null : parts[1],
      phone: parts[2],
      industry: Industry.parse(parts[3]),
    );
  }

  /// Dòng thuế khoán hiển thị ở M-13, ví dụ "Khoán · GTGT 3% · TNCN 1.5%".
  String get taxMethodLine => 'Khoán · ${industry.taxSummary}';
}

/// Trạng thái onboarding đang dựng dở, dùng chung giữa M-11/M-12/M-13.
///
/// Khởi tạo mặc định: ngành `F&B`, chưa có tên.
class BusinessSetupDraft {
  const BusinessSetupDraft({
    this.shopName = '',
    this.address = '',
    this.phone = '',
    this.industry = Industry.fb,
  });

  final String shopName;
  final String address;
  final String phone;
  final Industry industry;

  BusinessSetupDraft copyWith({
    String? shopName,
    String? address,
    String? phone,
    Industry? industry,
  }) => BusinessSetupDraft(
    shopName: shopName ?? this.shopName,
    address: address ?? this.address,
    phone: phone ?? this.phone,
    industry: industry ?? this.industry,
  );

  /// Chỉ dựng [BusinessSetup] khi tên quán hợp lệ.
  BusinessSetup? toSetupOrNull() {
    final name = shopName.trim();
    if (name.isEmpty) return null;
    return BusinessSetup(
      shopName: name,
      address: address.trim().isEmpty ? null : address.trim(),
      phone: phone.trim(),
      industry: industry,
    );
  }
}

/// Draft dùng chung toàn app trong một phiên onboarding.
/// StateProvider vì đây là state mutable nhỏ, chỉ chạm trong luồng onboarding.
final businessSetupDraftProvider = StateProvider<BusinessSetupDraft>(
  (_) => const BusinessSetupDraft(),
);
