import 'dart:async';

import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/conversation_record.dart';
import '../services/live_session_manager.dart';
import 'studio_button.dart';
import 'studio_glyphs.dart';
import 'transcript_entry.dart';

enum _HistoryTab { live, archive }

/// Diapason modal sheet presenting both the active conversation transcript
/// (when live or in progress) and the locally persisted conversation history.
class HistorySheet extends StatefulWidget {
  const HistorySheet({super.key, required this.manager, this.onNewChat});

  final LiveSessionManager manager;
  final Future<void> Function()? onNewChat;

  static Future<void> show(
    BuildContext context,
    LiveSessionManager manager, {
    Future<void> Function()? onNewChat,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => HistorySheet(manager: manager, onNewChat: onNewChat),
    );
  }

  @override
  State<HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<HistorySheet> {
  late _HistoryTab _tab;
  ConversationRecord? _selected;

  @override
  void initState() {
    super.initState();
    final hasLive =
        widget.manager.isConnected || widget.manager.transcripts.isNotEmpty;
    if (widget.manager.isConnected ||
        (hasLive && widget.manager.history.isEmpty)) {
      _tab = _HistoryTab.live;
    } else {
      _tab = _HistoryTab.archive;
    }
  }

  Future<void> _handleNewChat() async {
    Navigator.of(context).pop();
    if (widget.onNewChat != null) {
      await widget.onNewChat!();
    } else {
      await widget.manager.startNewChat();
    }
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return AlertDialog(
          title: const Text('Effacer l’historique ?'),
          content: Text(
            'Toutes les conversations enregistrées sur cet appareil seront '
            'supprimées définitivement.',
            style: AppText.bodySmall.copyWith(
              color: colors.inkSoft,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            StudioButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              label: 'Tout effacer',
              variant: StudioButtonVariant.danger,
              expand: false,
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await widget.manager.history.clearAll();
      if (mounted) {
        setState(() => _selected = null);
      }
    }
  }

  void _copyConversation(ConversationRecord record) {
    final buffer = StringBuffer()
      ..writeln(record.title)
      ..writeln(
        '${_formatDayTime(record.updatedAt)} · ${record.model} (${record.transport})',
      )
      ..writeln();
    for (final m in record.messages) {
      final who = m.isUser ? 'VOUS' : 'GEMINI';
      buffer.writeln('[$who] ${m.text}');
    }
    Clipboard.setData(ClipboardData(text: buffer.toString().trimRight()));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Conversation copiée.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final size = MediaQuery.sizeOf(context);
    final isNarrow = size.width < 420;
    final hPad = isNarrow ? AppSpace.lg : AppSpace.xxl;
    final maxHeight = size.height * 0.86;
    final reduced = MediaQuery.disableAnimationsOf(context);

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ListenableBuilder(
          listenable: Listenable.merge([
            widget.manager,
            widget.manager.history,
          ]),
          builder: (context, _) {
            final records = widget.manager.history.records;
            final currentItems = widget.manager.transcripts;
            final showLiveToggle =
                widget.manager.isConnected || currentItems.isNotEmpty;

            if (!showLiveToggle && _tab == _HistoryTab.live) {
              _tab = _HistoryTab.archive;
            }

            final selected = _selected == null
                ? null
                : records.cast<ConversationRecord?>().firstWhere(
                    (r) => r?.id == _selected!.id,
                    orElse: () => _selected,
                  );

            return AnimatedSwitcher(
              duration: reduced ? Duration.zero : AppMotion.fast,
              switchInCurve: const Cubic(0.16, 1.0, 0.3, 1.0),
              child: selected != null
                  ? _ConversationDetailView(
                      key: ValueKey('detail-${selected.id}'),
                      record: selected,
                      hPad: hPad,
                      isNarrow: isNarrow,
                      onBack: () => setState(() => _selected = null),
                      onCopyAll: () => _copyConversation(selected),
                      onDelete: () async {
                        await widget.manager.deleteSavedConversation(
                          selected.id,
                        );
                        if (mounted) {
                          setState(() => _selected = null);
                        }
                      },
                      onClose: () => Navigator.of(context).pop(),
                    )
                  : Column(
                      key: const ValueKey('history-overview'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            0,
                            AppSpace.sm,
                            AppSpace.md,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _tab == _HistoryTab.live
                                          ? 'Session en cours'
                                          : 'Historique',
                                      style: AppText.headline.copyWith(
                                        color: colors.ink,
                                        fontSize: isNarrow ? 25 : 28,
                                      ),
                                    ),
                                    Text(
                                      _tab == _HistoryTab.live
                                          ? (currentItems.isEmpty
                                                ? 'En attente d’échanges'
                                                : '${currentItems.length} ${currentItems.length > 1 ? 'échanges' : 'échange'}')
                                          : (records.isEmpty
                                                ? 'Stockage local sur cet appareil'
                                                : '${records.length} ${records.length > 1 ? 'conversations' : 'conversation'}'),
                                      style: AppText.caption.copyWith(
                                        color: colors.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Tooltip(
                                message: 'Nouveau chat',
                                child: Semantics(
                                  button: true,
                                  label: 'Démarrer un nouveau chat',
                                  excludeSemantics: true,
                                  onTap: () => unawaited(_handleNewChat()),
                                  child: InkWell(
                                    onTap: () => unawaited(_handleNewChat()),
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.full,
                                    ),
                                    child: Container(
                                      height: 40,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSpace.md,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surfaceRaised,
                                        borderRadius: BorderRadius.circular(
                                          AppRadius.full,
                                        ),
                                        border: Border.all(
                                          color: colors.border,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          NewChatGlyph(
                                            size: 16,
                                            color: colors.ink,
                                            accentColor: colors.isDark
                                                ? const Color(0xFF2FF0FF)
                                                : colors.accent,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Nouveau',
                                            style: AppText.caption.copyWith(
                                              color: colors.ink,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (_tab == _HistoryTab.archive &&
                                  records.isNotEmpty)
                                StudioIconButton(
                                  icon: Icons.delete_sweep_outlined,
                                  tooltip: 'Tout effacer',
                                  semanticLabel: 'Effacer tout l’historique',
                                  foreground: colors.inkMuted,
                                  onPressed: () =>
                                      unawaited(_confirmClearAll(context)),
                                  iconSize: 19,
                                ),
                              StudioIconButton(
                                icon: Icons.close_rounded,
                                tooltip: 'Fermer',
                                semanticLabel: 'Fermer l’historique',
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                            ],
                          ),
                        ),
                        if (showLiveToggle)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              hPad,
                              0,
                              hPad,
                              AppSpace.md,
                            ),
                            child: _SheetTabSelector(
                              selected: _tab,
                              historyCount: records.length,
                              onChanged: (next) => setState(() => _tab = next),
                            ),
                          ),
                        const HairlineDivider(),
                        if (_tab == _HistoryTab.live)
                          currentItems.isEmpty
                              ? _EmptyState(
                                  hPad: hPad,
                                  icon: Icons.graphic_eq_rounded,
                                  title: 'Aucune parole transcrite',
                                  subtitle:
                                      'Parlez ou envoyez un message pour voir '
                                      'la transcription apparaître en direct.',
                                )
                              : Flexible(
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: hPad,
                                      vertical: AppSpace.sm,
                                    ),
                                    itemCount: currentItems.length,
                                    itemBuilder: (context, index) {
                                      final item = currentItems[index];
                                      return TranscriptEntry(
                                        key: ValueKey(
                                          'live-$index-${item.role}-${item.timestamp.microsecondsSinceEpoch}',
                                        ),
                                        item: item,
                                      );
                                    },
                                  ),
                                )
                        else if (records.isEmpty)
                          _EmptyState(
                            hPad: hPad,
                            glyph: HistoryGlyph(
                              size: 32,
                              color: colors.inkMuted,
                            ),
                            title: 'Aucune conversation enregistrée',
                            subtitle:
                                'Vos échanges vocaux et écrits apparaîtront '
                                'automatiquement ici.',
                          )
                        else
                          Flexible(
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: EdgeInsets.symmetric(
                                horizontal: hPad,
                                vertical: AppSpace.sm,
                              ),
                              itemCount: records.length,
                              separatorBuilder: (_, _) =>
                                  const HairlineDivider(),
                              itemBuilder: (context, index) {
                                final record = records[index];
                                return _HistoryRow(
                                  record: record,
                                  onTap: () =>
                                      setState(() => _selected = record),
                                  onDelete: () => unawaited(
                                    widget.manager.deleteSavedConversation(
                                      record.id,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

class _SheetTabSelector extends StatelessWidget {
  const _SheetTabSelector({
    required this.selected,
    required this.historyCount,
    required this.onChanged,
  });

  final _HistoryTab selected;
  final int historyCount;
  final ValueChanged<_HistoryTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          _buildSegment(
            colors: colors,
            reduced: reduced,
            tab: _HistoryTab.live,
            label: 'En cours',
          ),
          _buildSegment(
            colors: colors,
            reduced: reduced,
            tab: _HistoryTab.archive,
            label: historyCount > 0
                ? 'Historique ($historyCount)'
                : 'Historique',
          ),
        ],
      ),
    );
  }

  Widget _buildSegment({
    required AppColors colors,
    required bool reduced,
    required _HistoryTab tab,
    required String label,
  }) {
    final active = tab == selected;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        excludeSemantics: true,
        onTap: () => onChanged(tab),
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : AppMotion.micro,
          curve: AppMotion.emphasized,
          constraints: const BoxConstraints(minHeight: 42),
          decoration: BoxDecoration(
            color: active ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm + 1),
            border: Border.all(
              color: active ? colors.border : Colors.transparent,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm + 1),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onChanged(tab),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(
                      color: active ? colors.ink : colors.inkSoft,
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.record,
    required this.onTap,
    required this.onDelete,
  });

  final ConversationRecord record;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final count = record.exchangeCount;
    final preview = record.preview;
    final transportTag = record.transport == 'webrtc' ? 'WebRTC' : 'WS';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.title.copyWith(color: colors.ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${_formatDayTime(record.updatedAt)} · $count ${count > 1 ? 'échanges' : 'échange'} · $transportTag',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: colors.inkMuted),
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySmall.copyWith(color: colors.inkSoft),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            StudioIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Supprimer',
              semanticLabel: 'Supprimer la conversation ${record.title}',
              iconSize: 18,
              size: 48,
              foreground: colors.inkMuted,
              onPressed: onDelete,
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: colors.inkMuted),
          ],
        ),
      ),
    );
  }
}

class _ConversationDetailView extends StatelessWidget {
  const _ConversationDetailView({
    super.key,
    required this.record,
    required this.hPad,
    required this.isNarrow,
    required this.onBack,
    required this.onCopyAll,
    required this.onDelete,
    required this.onClose,
  });

  final ConversationRecord record;
  final double hPad;
  final bool isNarrow;
  final VoidCallback onBack;
  final VoidCallback onCopyAll;
  final VoidCallback onDelete;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final count = record.exchangeCount;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpace.sm,
            0,
            AppSpace.sm,
            AppSpace.md,
          ),
          child: Row(
            children: [
              StudioIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Retour à l’historique',
                semanticLabel: 'Retour à l’historique',
                onPressed: onBack,
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.screenTitle.copyWith(
                        color: colors.ink,
                        fontSize: isNarrow ? 17 : 18.5,
                      ),
                    ),
                    Text(
                      '${_formatDayTime(record.updatedAt)} · $count ${count > 1 ? 'échanges' : 'échange'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: colors.inkMuted),
                    ),
                  ],
                ),
              ),
              StudioIconButton(
                icon: Icons.copy_all_rounded,
                tooltip: 'Copier la conversation',
                semanticLabel: 'Copier toute la conversation',
                onPressed: onCopyAll,
                iconSize: 19,
              ),
              StudioIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: 'Supprimer',
                semanticLabel: 'Supprimer cette conversation',
                foreground: colors.inkMuted,
                onPressed: onDelete,
                iconSize: 19,
              ),
              StudioIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Fermer',
                semanticLabel: 'Fermer l’historique',
                onPressed: onClose,
              ),
            ],
          ),
        ),
        const HairlineDivider(),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.symmetric(
              horizontal: hPad,
              vertical: AppSpace.sm,
            ),
            itemCount: record.messages.length,
            itemBuilder: (context, index) {
              final msg = record.messages[index];
              return TranscriptEntry(
                key: ValueKey('hist-${record.id}-$index'),
                item: msg.toLiveTranscriptItem(),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.hPad,
    this.icon,
    this.glyph,
    required this.title,
    required this.subtitle,
  });

  final double hPad;
  final IconData? icon;
  final Widget? glyph;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: AppSpace.hero),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?glyph,
          if (glyph == null && icon != null)
            Icon(icon, size: 32, color: colors.inkMuted),
          const SizedBox(height: AppSpace.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppText.title.copyWith(color: colors.ink),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: AppText.bodySmall.copyWith(color: colors.inkSoft),
          ),
        ],
      ),
    );
  }
}

String _formatDayTime(DateTime dateTime) {
  final local = dateTime.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final hm =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';

  if (day == today) return 'Aujourd’hui · $hm';
  if (day == today.subtract(const Duration(days: 1))) return 'Hier · $hm';
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  return '$d/$m · $hm';
}
