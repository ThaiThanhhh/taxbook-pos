import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

/// Nhóm ngành của hộ kinh doanh, theo taxonomy 6 nhóm BA v2 (draft). [code] trùng tên `TaxSector` ở feature
/// thuế (GOODS_DISTRIBUTION, SERVICE, ...) để hai bên ánh xạ 1-1.
enum Industry {
  goodsDistribution(
    code: 'GOODS_DISTRIBUTION',
    label: 'Tạp hóa / Bán lẻ hàng hóa',
    taxSummary: 'GTGT 1% · TNCN 0.5%',
    emoji: '🏪',
  ),
  service(
    code: 'SERVICE',
    label: 'Dịch vụ',
    taxSummary: 'GTGT 5% · TNCN 2%',
    emoji: '🔧',
  ),
  productionTransport(
    code: 'PRODUCTION_TRANSPORT',
    label: 'Sản xuất / Vận tải / Ăn uống',
    taxSummary: 'GTGT 3% · TNCN 1.5%',
    emoji: '🍜',
  ),
  rentalAgent(
    code: 'RENTAL_AGENT',
    label: 'Cho thuê / Đại lý',
    taxSummary: 'GTGT 5% · TNCN 5%',
    emoji: '🏠',
  ),
  digitalContent(
    code: 'DIGITAL_CONTENT',
    label: 'Nội dung số',
    taxSummary: 'GTGT 5% · TNCN 5%',
    emoji: '🎬',
  ),
  other(
    code: 'OTHER',
    label: 'Hoạt động kinh doanh khác',
    taxSummary: 'GTGT 2% · TNCN 1%',
    emoji: '🧾',
  );

  const Industry({
    required this.code,
    required this.label,
    required this.taxSummary,
    required this.emoji,
  });

  /// Mã chuẩn ADR-012. Đây là giá trị được lưu và gửi đi, không phải [name].
  final String code;

  /// Nhãn hiển thị trên UI.
  final String label;

  /// Tóm tắt tỷ lệ thuế theo ngành, ví dụ "GTGT 3% · TNCN 1.5%".
  final String taxSummary;

  final String emoji;

  /// Nhóm mặc định khi chưa chọn hoặc gặp mã không nhận ra.
  static const Industry defaultIndustry = Industry.goodsDistribution;

  /// Mã cũ (trước ADR-012) đã có thể nằm trong bộ nhớ máy → nhóm mới.
  /// lowercase legacy label `other` remains mapped to the old production group.
  static const Map<String, Industry> _legacy = {
    'fb': Industry.productionTransport,
    'cafe': Industry.productionTransport,
    'other': Industry.productionTransport,
    'grocery': Industry.goodsDistribution,
    'fashion': Industry.goodsDistribution,
    'repair': Industry.service,
  };

  /// Chuyển chuỗi đã lưu về [Industry]: nhận mã chuẩn, rồi mã cũ. Chuỗi lạ
  /// hoặc null → [defaultIndustry] (không làm hỏng dữ liệu cũ).
  static Industry parse(String? raw) {
    if (raw == null) return defaultIndustry;
    for (final i in Industry.values) {
      if (i.code == raw) return i;
    }
    return _legacy[raw] ?? defaultIndustry;
  }
}

/// Chế độ mở luồng M-11 → M-13.
///
/// - [onboarding]: lần đầu thiết lập hộ; hoàn tất gọi `completeHouseholdSetup`
///   và về Trang chủ.
/// - [edit]: chủ hộ mở lại để sửa ngành / phương pháp thuế; hoàn tất chỉ lưu,
///   không đổi cờ đã thiết lập, quay về nơi gọi (Tùy chỉnh).
enum BusinessSetupMode { onboarding, edit }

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
      industry.code,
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
/// Khởi tạo mặc định: [Industry.defaultIndustry], chưa có tên.
class BusinessSetupDraft {
  const BusinessSetupDraft({
    this.shopName = '',
    this.address = '',
    this.phone = '',
    this.industry = Industry.defaultIndustry,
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
final businessSetupDraftProvider = StateProvider<BusinessSetupDraft>((ref) {
  ref.watch(authControllerProvider.select((a) => a.value?.loginId));
  return const BusinessSetupDraft();
});
