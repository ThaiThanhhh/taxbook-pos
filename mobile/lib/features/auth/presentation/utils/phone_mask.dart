import 'package:dt13_pos/core/utils/pii_mask.dart';

/// Che SĐT để hiện trên màn hình và ghi log: `0901234567` → `090****567`.
abstract final class PhoneMask {
  static String mask(String phone) => PiiMask.phone(phone);
}
