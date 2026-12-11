import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/assistant_models.dart';
import '../../ai/assistant_providers.dart';
import '../../ai/gemini_rest_client.dart';
import '../../core/constants/app_tabs.dart';
import '../../core/theme/app_theme.dart';
import '../navigation/app_shell.dart';

/// Screen 4: Gemini REST chat assistant with local A* function calling and offline fallback.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _submit([String? overrideText]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty) return;
    if (ref.read(assistantChatProvider).isLoading) return;

    if (overrideText == null) {
      _inputController.clear();
    }
    await ref.read(assistantChatProvider.notifier).sendMessage(text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(assistantChatProvider);
    final hasApiKey = ref.watch(geminiRestClientProvider).hasApiKey;

    ref.listen<int>(
      assistantChatProvider.select((s) => s.messages.length),
      (_, _) => _scrollToBottom(),
    );

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = bottomInset > 0 ? 12.0 : 92.0;

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, bottomPadding),
        child: Column(
          children: [
            _AssistantHeader(hasApiKey: hasApiKey),
            if (!hasApiKey) ...[
              const SizedBox(height: 8),
              _MissingKeyBanner(
                onOpenDebug: () => ref
                    .read(selectedTabProvider.notifier)
                    .select(AppTab.debug),
              ),
            ] else if (chatState.lastError != null) ...[
              const SizedBox(height: 8),
              _StatusNoticeBanner(message: chatState.lastError!),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: chatState.messages.length +
                    (chatState.isLoading ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  if (index == chatState.messages.length) {
                    return const _TypingIndicatorBubble();
                  }
                  final message = chatState.messages[index];
                  return _ChatBubble(
                    message: message,
                    onTapClarification: (node) {
                      if (chatState.isLoading) return;
                      _submit('antar ke ${node.name ?? node.id}');
                    },
                    onStartRoute: (proposal) {
                      final started = ref
                          .read(assistantChatProvider.notifier)
                          .activateRouteProposal(proposal);
                      if (!started && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text(
                              'Posisi belum diketahui. Atur posisi dulu lewat Peta atau Scan.',
                            ),
                            action: SnackBarAction(
                              label: 'Buka Peta',
                              onPressed: () => ref
                                  .read(selectedTabProvider.notifier)
                                  .select(AppTab.map),
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            _ChatInputBar(
              controller: _inputController,
              isLoading: chatState.isLoading,
              onSend: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _AssistantHeader extends StatelessWidget {
  const _AssistantHeader({required this.hasApiKey});

  final bool hasApiKey;

  @override
  Widget build(BuildContext context) {
    return GlassPill(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            size: 20,
            color: AppTheme.seedColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Asisten Navigasi',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: (hasApiKey ? AppTheme.seedColor : Colors.orange.shade800)
                  .withValues(alpha: 0.14),
            ),
            child: Text(
              hasApiKey
                  ? GeminiRestClient.modelName
                  : 'Mode Lokal (tanpa key)',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: hasApiKey
                        ? AppTheme.seedColor
                        : Colors.orange.shade900,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MissingKeyBanner extends StatelessWidget {
  const _MissingKeyBanner({required this.onOpenDebug});

  final VoidCallback onOpenDebug;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.orange.shade800.withValues(alpha: 0.12),
        border: Border.all(
          color: Colors.orange.shade800.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.key_off_rounded,
            size: 16,
            color: Colors.orange.shade900,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Atur API key di Debug & Kalibrasi untuk memakai Gemini. Pencarian lokal tetap aktif.',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.orange.shade900,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          TextButton(
            onPressed: onOpenDebug,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('Atur'),
          ),
        ],
      ),
    );
  }
}

class _StatusNoticeBanner extends StatelessWidget {
  const _StatusNoticeBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: Colors.orange.shade800.withValues(alpha: 0.12),
        border: Border.all(
          color: Colors.orange.shade800.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: Colors.orange.shade900,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.orange.shade900,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.onTapClarification,
    required this.onStartRoute,
  });

  final AssistantMessage message;
  final ValueChanged<dynamic> onTapClarification;
  final ValueChanged<RouteProposal> onStartRoute;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.source == AssistantSource.user;
    final isError = message.source == AssistantSource.systemError;

    final badgeLabel = switch (message.source) {
      AssistantSource.gemini => 'Gemini',
      AssistantSource.offlineFallback => 'Pencarian Lokal',
      AssistantSource.systemError => 'Error',
      AssistantSource.user => null,
    };
    final badgeColor = switch (message.source) {
      AssistantSource.gemini => AppTheme.seedColor,
      AssistantSource.offlineFallback =>
        isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
      AssistantSource.systemError => scheme.error,
      AssistantSource.user => Colors.transparent,
    };

    final bubbleColor = isUser
        ? AppTheme.seedColor
        : isError
            ? scheme.errorContainer
            : isDark
                ? const Color(0xFF1E293B).withValues(alpha: 0.9)
                : Colors.white.withValues(alpha: 0.88);
    final bubbleTextColor = isUser
        ? Colors.white
        : isError
            ? scheme.onErrorContainer
            : scheme.onSurface;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.84,
        ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: bubbleColor,
            border: isUser
                ? null
                : Border.all(
                    color: isError
                        ? scheme.error.withValues(alpha: 0.45)
                        : scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (badgeLabel != null) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: badgeColor.withValues(alpha: 0.14),
                  ),
                  child: Text(
                    badgeLabel,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: badgeColor,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                message.text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: bubbleTextColor,
                    ),
              ),
              if (message.clarificationOptions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final node in message.clarificationOptions)
                      ActionChip(
                        label: Text('${node.name ?? node.id} (Lt. ${node.floor})'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => onTapClarification(node),
                      ),
                  ],
                ),
              ],
              if (message.routeProposal != null) ...[
                const SizedBox(height: 12),
                _StartRouteCard(
                  proposal: message.routeProposal!,
                  onStart: () => onStartRoute(message.routeProposal!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StartRouteCard extends StatelessWidget {
  const _StartRouteCard({
    required this.proposal,
    required this.onStart,
  });

  final RouteProposal proposal;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final String detailText;
    if (proposal.requiresPosition || proposal.walkingDistanceM == null) {
      detailText = 'Lt. ${proposal.destinationFloor} • Set posisi dulu';
    } else {
      final dist = '${proposal.walkingDistanceM!.toStringAsFixed(1)} m';
      final via = proposal.viaConnectorName != null
          ? ' • Lewat ${proposal.viaConnectorName}'
          : '';
      detailText = 'Lt. ${proposal.destinationFloor} • Jalan $dist$via';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: AppTheme.seedColor.withValues(alpha: 0.08),
        border: Border.all(
          color: AppTheme.seedColor.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.directions_walk_rounded,
                size: 18,
                color: AppTheme.seedColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      proposal.placeName,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    Text(
                      detailText,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: onStart,
            icon: const Icon(Icons.explore_rounded, size: 18),
            label: const Text('Mulai rute'),
          ),
        ],
      ),
    );
  }
}

class _TypingIndicatorBubble extends StatelessWidget {
  const _TypingIndicatorBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: GlassPill(
        borderRadius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              'Memproses permintaan...',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatInputBar extends StatelessWidget {
  const _ChatInputBar({
    required this.controller,
    required this.isLoading,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool isLoading;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return GlassPill(
      borderRadius: 999,
      padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              enabled: !isLoading,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: const InputDecoration(
                hintText: 'Tanya rute, mis. "antar ke 904"...',
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            tooltip: 'Kirim',
            onPressed: isLoading ? null : onSend,
            icon: const Icon(Icons.send_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
