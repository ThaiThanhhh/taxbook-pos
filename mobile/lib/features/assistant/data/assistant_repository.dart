import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/assistant/domain/chat_message.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';

class AssistantRepository {
  AssistantRepository(this._api, {this.allowOfflineFallback = true});

  final ApiClient _api;
  final bool allowOfflineFallback;
  static const Duration _askTimeout = Duration(seconds: 4);
  static const Duration _ocrTimeout = Duration(seconds: 6);

  Future<AskResponse> askQuestion(String question) async {
    final trimmedQuestion = question.trim();
    if (trimmedQuestion.isEmpty) {
      throw ArgumentError.value(
        question,
        'question',
        'Câu hỏi không được để trống.',
      );
    }

    try {
      final response = await _api
          .post<Object?>(
            '/ai/ask',
            data: {'question': trimmedQuestion},
            options: allowOfflineFallback
                ? null
                : Options(receiveTimeout: const Duration(seconds: 17)),
          )
          .timeout(
            allowOfflineFallback ? _askTimeout : const Duration(seconds: 18),
          );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Phản hồi trợ lý AI không hợp lệ.');
      }
      return AskResponse.fromJson(data);
    } on TimeoutException {
      if (!allowOfflineFallback) rethrow;
      return _fallbackFor(trimmedQuestion);
    } on DioException catch (error) {
      if (!allowOfflineFallback || !_shouldUseFallback(error)) rethrow;
      return _fallbackFor(trimmedQuestion);
    }
  }

  /// Gửi ảnh hóa đơn lên `POST /ai/expense-ocr` (multipart/form-data, field `image`).
  /// Trả về bản nháp để người dùng đối soát trước khi xác nhận ghi sổ (NT-09).
  Future<OcrInvoiceResult> scanExpenseInvoice({
    required Uint8List imageBytes,
    required String filename,
  }) async {
    final formData = FormData.fromMap({
      'image': MultipartFile.fromBytes(imageBytes, filename: filename),
    });

    try {
      final response = await _api
          .post<Object?>(
            '/ai/expense-ocr',
            data: formData,
            options: Options(
              contentType: 'multipart/form-data',
              receiveTimeout: allowOfflineFallback
                  ? null
                  : const Duration(seconds: 22),
            ),
          )
          .timeout(
            allowOfflineFallback ? _ocrTimeout : const Duration(seconds: 23),
          );
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Phản hồi nhận diện hóa đơn không hợp lệ.');
      }
      return OcrInvoiceResult.fromJson(data, fallbackFilename: filename);
    } on TimeoutException {
      if (!allowOfflineFallback) rethrow;
      return OcrInvoiceResult(filename: filename, needUserConfirmation: true);
    } on DioException catch (error) {
      if (!allowOfflineFallback || !_shouldUseFallback(error)) rethrow;
      return OcrInvoiceResult(filename: filename, needUserConfirmation: true);
    }
  }

  bool _shouldUseFallback(DioException error) {
    final status = error.response?.statusCode;
    if (status == 404 || status == 501 || status == 502 || status == 503) {
      return true;
    }

    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };
  }

  AskResponse _fallbackFor(String question) {
    final normalizedQuestion = question.toLowerCase();

    if (_containsAny(normalizedQuestion, [
      'hóa đơn',
      'hoá đơn',
      'ocr',
      'ghi sổ',
      'chi phí',
    ])) {
      return const AskResponse(
        answer:
            'Quy trình gồm chụp hóa đơn, để AI bóc tách thông tin, sau đó '
            'chủ hộ đối soát. Hóa đơn chỉ được ghi vào sổ chi phí sau khi '
            'chủ hộ bấm “Xác nhận & Ghi sổ chi phí”.',
        sources: [AnswerSource(type: 'SRS', id: 'FR-OCR-CONFIRM')],
        isFallback: true,
      );
    }

    if (_containsAny(normalizedQuestion, ['đa ngành', 'nhiều ngành'])) {
      return const AskResponse(
        answer:
            'Hộ kinh doanh hoạt động đa ngành nghề phải theo dõi doanh thu '
            'riêng từng nhóm ngành để áp dụng đúng thuế suất tương ứng. '
            'Ngưỡng miễn thuế 1 tỷ VND/năm (BR-06) được xét trên tổng doanh '
            'thu của tất cả các ngành cộng lại.',
        sources: [AnswerSource(type: 'LAW', id: 'HKDN-2026-MULTI-SECTOR')],
        isFallback: true,
      );
    }

    if (_containsAny(normalizedQuestion, [
      'doanh thu',
      'ngưỡng',
      'miễn thuế',
      '1 tỷ',
      '1.000.000.000',
    ])) {
      return const AskResponse(
        answer:
            'Theo quy tắc BR-06, hộ kinh doanh có doanh thu năm không quá '
            '1 tỷ VND được miễn thuế GTGT và thuế TNCN.',
        sources: [AnswerSource(type: 'LAW', id: 'HKDN-2026-BR06')],
        isFallback: true,
      );
    }

    if (_containsAny(normalizedQuestion, [
      'thuế suất',
      'ngành nghề',
      'gtgt',
      'tncn',
      'goods_distribution',
      'service',
      'production_transport',
      'rental_agent',
      'digital_content',
    ])) {
      return const AskResponse(
        answer:
            'Thuế suất theo 5 nhóm ngành nghề chuẩn (ADR-012): '
            'Phân phối hàng hóa (GOODS_DISTRIBUTION) GTGT 1%, TNCN 0,5%; '
            'Dịch vụ (SERVICE) GTGT 5%, TNCN 2%; '
            'Sản xuất, vận tải, ăn uống (PRODUCTION_TRANSPORT) GTGT 3%, TNCN 1,5%; '
            'Cho thuê tài sản, đại lý (RENTAL_AGENT) GTGT 5%, TNCN 5%; '
            'Nội dung số (DIGITAL_CONTENT) GTGT 5%, TNCN 2%.',
        sources: [AnswerSource(type: 'LAW', id: 'HKDN-2026-RATES')],
        isFallback: true,
      );
    }

    const refusalReason =
        'Trợ lý chỉ hỗ trợ giải đáp nghiệp vụ bán hàng, sổ sách và thuế '
        'Hộ kinh doanh 2026.';
    return const AskResponse(
      answer: refusalReason,
      refused: true,
      refusalReason: refusalReason,
      isFallback: true,
    );
  }

  bool _containsAny(String text, List<String> terms) {
    return terms.any(text.contains);
  }
}
