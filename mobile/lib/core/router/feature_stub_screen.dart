import 'package:flutter/material.dart';

/// Màn tạm cho tính năng do người khác làm (Sổ thu chi, Báo cáo, Thuế,
/// Trợ lý, Đối soát hóa đơn). Chỉ giữ chỗ route + khung tab; khi nhánh thật
/// merge thì thay `builder` trong `app_router.dart`, xóa file này.
class FeatureStubScreen extends StatelessWidget {
  const FeatureStubScreen({
    required this.title,
    this.icon = Icons.construction_outlined,
    super.key,
  });

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48),
            const SizedBox(height: 12),
            Text('$title — đang phát triển'),
          ],
        ),
      ),
    );
  }
}
