import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/assistant/data/assistant_repository.dart';
import 'package:dt13_pos/features/home/data/reminders_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final base = env['TAXBOOK_UAT_BASE_URL'];
  final token = env['TAXBOOK_UAT_OWNER_JWT'];
  final image = env['TAXBOOK_UAT_OCR_IMAGE'];

  test(
    'Mobile reads sandbox services and AI with a valid OWNER token',
    () async {
      final tokens = InMemoryTokenStorage();
      await tokens.saveAccessToken(token!);
      final api = ApiClient(
        env: AppEnv(
          flavor: Flavor.dev,
          apiBaseUrl: base!,
          enableHttpLog: false,
        ),
        tokenStorage: tokens,
      );
      addTearDown(() => api.dio.close(force: true));

      final ledger = await api.get<Map<String, dynamic>>('/ledger');
      expect(ledger.data?['items'], isNotEmpty);
      final profit = await api.get<Map<String, dynamic>>(
        '/reports/daily-profit',
        queryParameters: {'date': '2026-12-20'},
      );
      expect(profit.data?['profit_vnd'], 550);
      final periods = await api.get<Map<String, dynamic>>('/tax/periods');
      expect(
        periods.data?['items'],
        contains(containsPair('label', '2026-12')),
      );
      final reminders = await RemoteRemindersRepository(
        api,
        useTaxDemo: true,
      ).listReminders();
      expect(reminders.isOfflineFallback, isFalse);
      expect(reminders.items.single.dueDate, '2027-02-01');
      final suggestions = await api.get<Map<String, dynamic>>(
        '/ai/suggestions',
      );
      expect(suggestions.data?['suggestions'], isNotEmpty);

      final assistant = AssistantRepository(api, allowOfflineFallback: false);
      const questions = {
        'Hôm nay lãi bao nhiêu?': '550',
        'Dòng tiền tháng này thế nào?': '1.000',
        'Món nào bán chạy nhất tháng này?': 'Rice',
        'Thuế tạm tính kỳ này là bao nhiêu?': '800',
        'Doanh thu năm nay đã gần ngưỡng chưa?': '1.000.000.000',
        'Hạn kê khai thuế khi nào?': '01/02/2027',
      };
      for (final entry in questions.entries) {
        final answer = await assistant.askQuestion(entry.key);
        expect(answer.isFallback, isFalse, reason: entry.key);
        expect(answer.refused, isFalse, reason: entry.key);
        expect(answer.answer, contains(entry.value), reason: entry.key);
        expect(answer.sources, isNotEmpty, reason: entry.key);
      }

      final ocr = await assistant.scanExpenseInvoice(
        imageBytes: await File(image!).readAsBytes(),
        filename: 'sandbox.png',
      );
      expect(ocr.confidence, isNotNull);
      expect(ocr.needUserConfirmation, isTrue);

      await tokens.saveAccessToken('fake-access-regression-test');
      await expectLater(
        api.get<Object?>('/ai/suggestions'),
        throwsA(
          isA<DioException>().having(
            (error) => error.response?.statusCode,
            'fake token HTTP status',
            401,
          ),
        ),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: base == null || token == null || image == null
        ? 'Set TAXBOOK_UAT_BASE_URL, TAXBOOK_UAT_OWNER_JWT and TAXBOOK_UAT_OCR_IMAGE'
        : false,
  );
}
