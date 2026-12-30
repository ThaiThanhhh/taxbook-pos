import 'dart:convert';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/assistant/data/assistant_repository.dart';
import 'package:dt13_pos/features/assistant/domain/chat_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final assistantRepositoryProvider = Provider<AssistantRepository>((ref) {
  return AssistantRepository(
    ref.watch(apiClientProvider),
    allowOfflineFallback: ref.watch(appEnvProvider).useFakeAuth,
  );
});

class AssistantChatState {
  const AssistantChatState({required this.messages, this.isSending = false});

  final List<ChatMessage> messages;
  final bool isSending;

  AssistantChatState copyWith({List<ChatMessage>? messages, bool? isSending}) {
    return AssistantChatState(
      messages: messages ?? this.messages,
      isSending: isSending ?? this.isSending,
    );
  }
}

class AssistantConversation {
  const AssistantConversation({
    required this.id,
    required this.title,
    required this.savedAt,
    required this.messages,
  });

  final String id;
  final String title;
  final DateTime savedAt;
  final List<ChatMessage> messages;
}

class AssistantChatNotifier extends Notifier<AssistantChatState> {
  static const _currentConversationKey = 'assistant_current_conversation_v1';
  static const _savedConversationsKey = 'assistant_saved_conversations_v1';

  int _conversationGeneration = 0;
  bool _isLoaded = false;
  Future<void>? _loadFuture;
  List<AssistantConversation> _savedConversations = [];

  @override
  AssistantChatState build() => _welcomeState();

  List<AssistantConversation> get conversations {
    final result = [..._savedConversations];
    final current = _conversationFromMessages(state.messages);
    if (current != null) {
      result.removeWhere((conversation) => conversation.id == current.id);
      result.insert(0, current);
    }
    return List.unmodifiable(result);
  }

  Future<void> ensureLoaded() async {
    if (_isLoaded) return;
    _loadFuture ??= _loadFromPreferences();
    await _loadFuture;
  }

  Future<void> _loadFromPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    final rawSaved = preferences.getString(_savedConversationsKey);
    if (rawSaved != null) {
      final decoded = jsonDecode(rawSaved);
      if (decoded is! List) {
        throw const FormatException('Lịch sử chat lưu cục bộ không hợp lệ.');
      }
      _savedConversations = decoded
          .map((item) => _conversationFromJson(item as Map<String, dynamic>))
          .toList();
    }

    final rawCurrent = preferences.getString(_currentConversationKey);
    if (rawCurrent != null) {
      final decoded = jsonDecode(rawCurrent);
      if (decoded is! List) {
        throw const FormatException('Hội thoại chat lưu cục bộ không hợp lệ.');
      }
      final messages = decoded
          .map((item) => _messageFromJson(item as Map<String, dynamic>))
          .toList();
      if (messages.isNotEmpty) {
        state = AssistantChatState(messages: messages);
      }
    }
    _isLoaded = true;
  }

  Future<void> sendMessage(String text) async {
    await ensureLoaded();
    final question = text.trim();
    if (question.isEmpty || state.isSending) return;

    final generation = _conversationGeneration;
    final timestamp = DateTime.now();
    final userMessage = ChatMessage(
      id: 'user-${timestamp.microsecondsSinceEpoch}',
      content: question,
      isUser: true,
      timestamp: timestamp,
    );
    state = state.copyWith(
      messages: [...state.messages, userMessage],
      isSending: true,
    );
    await _persist();

    try {
      final response = await ref
          .read(assistantRepositoryProvider)
          .askQuestion(question);
      if (generation != _conversationGeneration) return;

      final answerTimestamp = DateTime.now();
      final assistantMessage = ChatMessage(
        id: 'assistant-${answerTimestamp.microsecondsSinceEpoch}',
        content: response.answer,
        isUser: false,
        timestamp: answerTimestamp,
        sources: response.sources,
        refused: response.refused,
        refusalReason: response.refusalReason,
        isFallback: response.isFallback,
      );
      state = state.copyWith(messages: [...state.messages, assistantMessage]);
      await _persist();
    } finally {
      if (generation == _conversationGeneration) {
        state = state.copyWith(isSending: false);
      }
    }
  }

  Future<void> clearHistory() async {
    await ensureLoaded();
    final current = _conversationFromMessages(state.messages);
    if (current != null) {
      _savedConversations.removeWhere(
        (conversation) => conversation.id == current.id,
      );
      _savedConversations.insert(0, current);
    }
    _conversationGeneration++;
    state = _welcomeState();
    await _persist();
  }

  Future<void> restoreConversation(AssistantConversation conversation) async {
    await ensureLoaded();
    final current = _conversationFromMessages(state.messages);
    if (current != null && current.id != conversation.id) {
      _savedConversations.removeWhere((saved) => saved.id == current.id);
      _savedConversations.insert(0, current);
    }
    _conversationGeneration++;
    state = AssistantChatState(messages: conversation.messages);
    await _persist();
  }

  Future<void> _persist() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _savedConversationsKey,
      jsonEncode(_savedConversations.map(_conversationToJson).toList()),
    );
    final current = await preferences.setString(
      _currentConversationKey,
      jsonEncode(state.messages.map(_messageToJson).toList()),
    );
    if (!saved || !current) {
      throw StateError('Không thể lưu lịch sử trò chuyện vào thiết bị.');
    }
  }

  AssistantConversation? _conversationFromMessages(List<ChatMessage> messages) {
    final firstUserMessage = messages.where((message) => message.isUser);
    if (firstUserMessage.isEmpty) return null;
    final first = firstUserMessage.first;
    return AssistantConversation(
      id: first.id,
      title: first.content,
      savedAt: first.timestamp,
      messages: List.unmodifiable(messages),
    );
  }

  static Map<String, Object?> _conversationToJson(
    AssistantConversation conversation,
  ) => {
    'id': conversation.id,
    'title': conversation.title,
    'savedAt': conversation.savedAt.toIso8601String(),
    'messages': conversation.messages.map(_messageToJson).toList(),
  };

  static AssistantConversation _conversationFromJson(
    Map<String, dynamic> json,
  ) {
    final messages = (json['messages'] as List)
        .map((item) => _messageFromJson(item as Map<String, dynamic>))
        .toList();
    return AssistantConversation(
      id: json['id'] as String,
      title: json['title'] as String,
      savedAt: DateTime.parse(json['savedAt'] as String),
      messages: List.unmodifiable(messages),
    );
  }

  static Map<String, Object?> _messageToJson(ChatMessage message) => {
    'id': message.id,
    'content': message.content,
    'isUser': message.isUser,
    'timestamp': message.timestamp.toIso8601String(),
    'sources': [
      for (final source in message.sources)
        {
          'type': source.type,
          'id': source.id,
          'fields': source.fields,
          if (source.screen != null) 'screen': source.screen,
          if (source.label != null) 'label': source.label,
        },
    ],
    'refused': message.refused,
    'refusalReason': message.refusalReason,
    'isFallback': message.isFallback,
  };

  static ChatMessage _messageFromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as String,
    content: json['content'] as String,
    isUser: json['isUser'] as bool,
    timestamp: DateTime.parse(json['timestamp'] as String),
    sources: (json['sources'] as List)
        .map((source) => AnswerSource.fromJson(source as Map<String, dynamic>))
        .toList(),
    refused: json['refused'] as bool? ?? false,
    refusalReason: json['refusalReason'] as String?,
    isFallback: json['isFallback'] as bool? ?? false,
  );

  AssistantChatState _welcomeState() {
    return AssistantChatState(
      messages: [
        ChatMessage(
          id: 'welcome',
          content:
              'Xin chào! Tôi là Trợ lý AI thuế HKDN 2026. Tôi có thể hỗ trợ '
              'về bán hàng, sổ sách và thuế hộ kinh doanh.',
          isUser: false,
          timestamp: DateTime.now(),
        ),
      ],
    );
  }
}

final assistantChatProvider =
    NotifierProvider<AssistantChatNotifier, AssistantChatState>(
      AssistantChatNotifier.new,
    );
