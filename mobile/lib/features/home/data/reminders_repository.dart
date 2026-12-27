import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/home/domain/reminder_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract class RemindersRepository {
  Future<ReminderListResult> listReminders();
}

class RemoteRemindersRepository implements RemindersRepository {
  const RemoteRemindersRepository(this._api);

  final ApiClient _api;
  static const Duration _requestTimeout = Duration(seconds: 3);

  @override
  Future<ReminderListResult> listReminders() async {
    try {
      final response = await _api
          .get<Map<String, dynamic>>('/reminders')
          .timeout(_requestTimeout);
      final data = response.data;
      if (data == null || data['items'] is! List) {
        throw const FormatException(
          'Phản hồi danh sách nhắc hạn không hợp lệ.',
        );
      }
      final items = (data['items'] as List)
          .map((item) {
            if (item is! Map) {
              throw const FormatException('Mục nhắc hạn không hợp lệ.');
            }
            return ReminderItem.fromJson(Map<String, dynamic>.from(item));
          })
          .toList(growable: false);
      return ReminderListResult(items: items, isOfflineFallback: false);
    } on TimeoutException {
      return const ReminderListResult(items: [], isOfflineFallback: true);
    } on DioException catch (error) {
      if (!_isUnavailable(error)) rethrow;
      return const ReminderListResult(items: [], isOfflineFallback: true);
    }
  }

  bool _isUnavailable(DioException error) {
    final statusCode = error.response?.statusCode;
    return statusCode == null ||
        statusCode >= 500 ||
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout;
  }
}

Duration? _noRetry(int retryCount, Object error) => null;

final remindersRepositoryProvider = Provider<RemindersRepository>((ref) {
  return RemoteRemindersRepository(ref.watch(apiClientProvider));
});

final remindersProvider = FutureProvider<ReminderListResult>((ref) {
  return ref.watch(remindersRepositoryProvider).listReminders();
}, retry: _noRetry);
