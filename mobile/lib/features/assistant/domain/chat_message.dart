class AnswerSource {
  const AnswerSource({
    required this.type,
    required this.id,
    this.fields,
    this.screen,
    this.label,
  });

  factory AnswerSource.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final List<String>? parsedFields;
    if (rawFields == null) {
      parsedFields = null;
    } else if (rawFields is List) {
      parsedFields = rawFields.map((e) => e.toString()).toList(growable: false);
    } else if (rawFields is Map) {
      parsedFields = rawFields.keys
          .map((e) => e.toString())
          .toList(growable: false);
    } else {
      throw const FormatException('Các trường nguồn trích dẫn không hợp lệ.');
    }

    final rawScreen = (json['screen'] as String?)?.trim();
    final rawLabel = (json['label'] as String?)?.trim();

    return AnswerSource(
      type: json['type'] as String,
      id: json['id'] as String,
      fields: parsedFields,
      screen: rawScreen != null && rawScreen.isNotEmpty ? rawScreen : null,
      label: rawLabel != null && rawLabel.isNotEmpty ? rawLabel : null,
    );
  }

  final String type;
  final String id;
  final List<String>? fields;
  final String? screen;
  final String? label;
}

class AskResponse {
  const AskResponse({
    required this.answer,
    this.sources = const [],
    this.refused = false,
    this.refusalReason,
    this.isFallback = false,
  });

  factory AskResponse.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'] ?? const <Object?>[];
    if (rawSources is! List<Object?>) {
      throw const FormatException('Danh sách nguồn trích dẫn không hợp lệ.');
    }

    final refused = json['refused'] as bool? ?? false;
    final refusalReason = json['refusal_reason'] as String?;
    final rawAnswer = json['answer'] as String?;
    final resolvedAnswer = (rawAnswer != null && rawAnswer.trim().isNotEmpty)
        ? rawAnswer
        : (refusalReason ?? 'Trợ lý chưa đủ dữ liệu để trả lời câu hỏi này.');

    return AskResponse(
      answer: resolvedAnswer,
      sources: rawSources
          .map((source) {
            if (source is! Map<String, dynamic>) {
              throw const FormatException('Nguồn trích dẫn không hợp lệ.');
            }
            return AnswerSource.fromJson(source);
          })
          .toList(growable: false),
      refused: refused,
      refusalReason: refusalReason,
    );
  }

  final String answer;
  final List<AnswerSource> sources;
  final bool refused;
  final String? refusalReason;
  final bool isFallback;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.content,
    required this.isUser,
    required this.timestamp,
    this.sources = const [],
    this.refused = false,
    this.refusalReason,
    this.isFallback = false,
  });

  final String id;
  final String content;
  final bool isUser;
  final DateTime timestamp;
  final List<AnswerSource> sources;
  final bool refused;
  final String? refusalReason;
  final bool isFallback;
}
