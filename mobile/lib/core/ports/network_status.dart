/// Hợp đồng trạng thái mạng. Dart thuần: không Flutter, không plugin.
///
/// Bản thật: `ConnectivityNetworkStatus` (core/network, connectivity_plus).
/// Test dùng bản giả đẩy `true/false` bằng tay, không cần máy.
///
/// `isOnline == true` chỉ nghĩa là máy đang có Wi-Fi hoặc 4G, KHÔNG bảo đảm
/// ra được internet. Gửi hỏng thì outbox tự vào `failed_retryable` (F11).
library;

abstract interface class NetworkStatus {
  /// Phát giá trị mới mỗi khi trạng thái đổi (không phát lặp cùng giá trị).
  Stream<bool> get online;

  /// Trạng thái hiện tại, đọc đồng bộ.
  bool get isOnline;
}
