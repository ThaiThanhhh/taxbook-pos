import 'package:flutter/foundation.dart';

@immutable
class ReminderItem {
  const ReminderItem({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.dueDate,
    required this.isRead,
  });

  factory ReminderItem.fromJson(Map<String, dynamic> json) {
    final type = json['kind'] ?? json['type'] ?? 'OTHER';
    final id = json['id'];
    final title = json['title'];
    final dueDate = json['due_date'] ?? json['dueDate'];
    if (id is! String || title is! String || dueDate is! String) {
      throw const FormatException('Dữ liệu nhắc hạn không hợp lệ.');
    }
    final cleanedTitle = title
        .replaceAll(RegExp(r'\s*\(sandbox\)\s*$', caseSensitive: false), '')
        .trim();
    final rawMessage = json['message'] as String? ?? cleanedTitle;
    final cleanedMessage = rawMessage
        .replaceAll(RegExp(r'\s*\(sandbox\)\s*$', caseSensitive: false), '')
        .trim();
    return ReminderItem(
      id: id,
      type: _validType(type),
      title: cleanedTitle,
      message: cleanedMessage,
      dueDate: dueDate,
      isRead: json['is_read'] as bool? ?? json['isRead'] as bool? ?? false,
    );
  }

  final String id;
  final String type;
  final String title;
  final String message;
  final String dueDate;
  final bool isRead;

  static String _validType(Object? type) {
    return switch (type) {
      'TAX_FILING' => 'TAX_FILING',
      'TAX_PAYMENT' => 'TAX_PAYMENT',
      'INVOICE_ERROR' => 'INVOICE_ERROR',
      'OTHER' => 'OTHER',
      _ => 'OTHER',
    };
  }
}

@immutable
class ReminderListResult {
  const ReminderListResult({
    required this.items,
    required this.isOfflineFallback,
  });

  final List<ReminderItem> items;
  final bool isOfflineFallback;
}
