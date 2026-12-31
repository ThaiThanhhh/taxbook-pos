import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/features/assistant/data/assistant_providers.dart';
import 'package:dt13_pos/features/assistant/domain/chat_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class AssistantChatScreen extends ConsumerStatefulWidget {
  const AssistantChatScreen({super.key, this.initialQuestion});

  final String? initialQuestion;

  @override
  ConsumerState<AssistantChatScreen> createState() =>
      _AssistantChatScreenState();
}

class _AssistantChatScreenState extends ConsumerState<AssistantChatScreen> {
  static const List<String> _suggestions = [
    'Doanh thu dưới 1 tỷ đóng thuế gì?',
    'Thuế suất từng ngành nghề 2026',
    'Cách ghi sổ hóa đơn OCR',
    'Hộ kinh doanh đa ngành tính thuế thế nào?',
  ];

  final TextEditingController _controller = TextEditingController();
  bool _hasPrefilledContext = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialQuestion?.trim();
    if (initial != null && initial.isNotEmpty) {
      _controller.text = initial;
      _hasPrefilledContext = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_restoreChat());
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(assistantChatProvider);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        appBar: AppBar(
          leading: const AppBackButton(),
          titleSpacing: 4,
          titleTextStyle: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            color: AppColors.onPrimary,
          ),
          title: const Text('Trợ lý AI thuế HKDN'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              iconSize: 28,
              tooltip: 'Xóa hội thoại',
              onPressed: () => unawaited(_clearChat()),
            ),
            IconButton(
              icon: const Icon(Icons.history_edu_outlined),
              iconSize: 28,
              tooltip: 'Lịch sử chat',
              onPressed: () => unawaited(_showHistory()),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 64,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.padding,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      for (final suggestion in _suggestions)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            label: Text(suggestion),
                            onPressed: chatState.isSending
                                ? null
                                : () => unawaited(_send(suggestion)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.padding,
                    vertical: 8,
                  ),
                  itemCount: chatState.messages.length,
                  itemBuilder: (context, index) {
                    final messageIndex = chatState.messages.length - index - 1;
                    return _MessageBubble(
                      message: chatState.messages[messageIndex],
                    );
                  },
                ),
              ),
              if (chatState.isSending)
                const LinearProgressIndicator(minHeight: 2),
              if (_hasPrefilledContext)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.padding,
                    8,
                    AppSpacing.padding,
                    0,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.receipt_long_outlined,
                          size: 16,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Đã điền sẵn thông tin hóa đơn để hỏi Trợ lý AI.',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              _buildComposer(chatState.isSending),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(bool isSending) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.padding),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              enabled: !isSending,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.send,
              onSubmitted: (text) => unawaited(_send(text)),
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              decoration: const InputDecoration(
                hintText: 'Nhập câu hỏi...',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Gửi câu hỏi',
            icon: const Icon(Icons.send),
            onPressed: isSending
                ? null
                : () => unawaited(_send(_controller.text)),
          ),
        ],
      ),
    );
  }

  Future<void> _send(String text) async {
    final question = text.trim();
    if (question.isEmpty) return;
    _controller.clear();
    if (_hasPrefilledContext) {
      setState(() => _hasPrefilledContext = false);
    }
    try {
      await ref.read(assistantChatProvider.notifier).sendMessage(question);
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể gửi câu hỏi: ${error.message ?? 'Lỗi kết nối.'}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể lưu hội thoại: $error')),
      );
    }
  }

  Future<void> _restoreChat() async {
    try {
      await ref.read(assistantChatProvider.notifier).ensureLoaded();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể tải lịch sử chat: $error')),
      );
    }
  }

  Future<void> _clearChat() async {
    try {
      await ref.read(assistantChatProvider.notifier).clearHistory();
      if (mounted) setState(() => _hasPrefilledContext = false);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể lưu hội thoại: $error')),
      );
    }
  }

  Future<void> _showHistory() async {
    final notifier = ref.read(assistantChatProvider.notifier);
    try {
      await notifier.ensureLoaded();
      if (!mounted) return;
      final conversations = notifier.conversations;
      final selected = await showModalBottomSheet<AssistantConversation>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'Lịch sử chat',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: conversations.isEmpty
                      ? const Center(
                          child: Text('Chưa có cuộc trò chuyện nào.'),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(AppSpacing.padding),
                          itemCount: conversations.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final conversation = conversations[index];
                            return ListTile(
                              leading: const Icon(Icons.chat_bubble_outline),
                              title: Text(
                                conversation.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                DateFormat(
                                  'dd/MM/yyyy HH:mm',
                                ).format(conversation.savedAt),
                              ),
                              onTap: () =>
                                  Navigator.of(context).pop(conversation),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      await notifier.restoreConversation(selected);
      setState(() => _hasPrefilledContext = false);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể mở cuộc trò chuyện: $error')),
      );
    }
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(AppSpacing.padding),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
          child: Text(
            message.content,
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.onPrimary,
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        margin: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message.content, style: AppTypography.bodyMedium),
              if (message.refused) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.warningContainer,
                    borderRadius: BorderRadius.circular(AppSpacing.radius),
                  ),
                  child: Text(
                    message.refusalReason ?? message.content,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.warning,
                    ),
                  ),
                ),
              ],
              if (message.sources.isNotEmpty || message.isFallback) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final source in message.sources)
                      _SourceChip(source: source),
                    if (message.isFallback)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          'Tra cứu nhanh ngoại tuyến',
                          style: AppTypography.labelSmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        backgroundColor: AppColors.background,
                        side: BorderSide.none,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ánh xạ mã màn hình `screen` do Trợ lý AI trả về sang route tương ứng (UC-16).
String? routeForSourceScreen(String? screen) {
  return switch (screen?.trim().toUpperCase()) {
    'M-50' => AppRoutes.ledger,
    'M-60' => AppRoutes.dailyProfit,
    'M-61' => AppRoutes.cashflow,
    'M-70' || 'M-71' => AppRoutes.tax,
    'M-72' => AppRoutes.taxReturnDraft,
    'M-74' => AppRoutes.notifications,
    'M-90' => AppRoutes.settings,
    _ => null,
  };
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.source});

  final AnswerSource source;

  @override
  Widget build(BuildContext context) {
    final route = routeForSourceScreen(source.screen);
    final labelText = (source.label != null && source.label!.isNotEmpty)
        ? 'Nguồn: ${source.label}'
        : 'Nguồn: ${source.type} • ${source.id}';

    if (route == null) {
      return Chip(
        visualDensity: VisualDensity.compact,
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(
            labelText,
            style: AppTypography.labelSmall,
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        backgroundColor: AppColors.primaryContainer,
        side: BorderSide.none,
      );
    }

    return ActionChip(
      visualDensity: VisualDensity.compact,
      avatar: const Icon(Icons.open_in_new, size: 14, color: AppColors.primary),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Text(
          labelText,
          style: AppTypography.labelSmall.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 2,
          softWrap: true,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      backgroundColor: AppColors.primaryContainer,
      side: BorderSide.none,
      onPressed: () {
        final router = GoRouter.maybeOf(context);
        if (router == null) return;
        if (route == AppRoutes.ledger || route == AppRoutes.settings) {
          router.go(route);
        } else {
          unawaited(router.push(route));
        }
      },
    );
  }
}
