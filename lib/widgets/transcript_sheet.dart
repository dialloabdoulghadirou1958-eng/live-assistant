import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/theme.dart';
import '../services/live_session_manager.dart';
import 'transcript_entry.dart';

/// Modal bottom sheet exposing the real-time conversation transcript collected
/// by [LiveSessionManager] without cluttering the serene live voice stage.
class TranscriptSheet extends StatelessWidget {
  const TranscriptSheet({super.key, required this.manager});

  final LiveSessionManager manager;

  static Future<void> show(BuildContext context, LiveSessionManager manager) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => TranscriptSheet(manager: manager),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final size = MediaQuery.sizeOf(context);
    final isNarrow = size.width < 420;
    final hPad = isNarrow ? AppSpace.lg : AppSpace.xxl;
    final maxHeight = size.height * 0.84;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ListenableBuilder(
          listenable: manager,
          builder: (context, _) {
            final items = manager.transcripts;

            return Column(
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
                              'Transcription',
                              style: AppText.headline.copyWith(
                                color: colors.ink,
                                fontSize: isNarrow ? 25 : 28,
                              ),
                            ),
                            if (items.isNotEmpty)
                              Text(
                                '${items.length} ${items.length > 1 ? 'échanges' : 'échange'}',
                                style: AppText.caption.copyWith(
                                  color: colors.inkMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      StudioIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Fermer la transcription',
                        semanticLabel: 'Fermer la transcription',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                const HairlineDivider(),
                if (items.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: hPad,
                      vertical: AppSpace.hero,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 32,
                          color: colors.inkMuted,
                        ),
                        const SizedBox(height: AppSpace.md),
                        Text(
                          'Aucune conversation en mémoire',
                          textAlign: TextAlign.center,
                          style: AppText.title.copyWith(color: colors.ink),
                        ),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          'Démarrez une session vocale pour voir apparaître vos '
                          'échanges ici en temps réel.',
                          textAlign: TextAlign.center,
                          style: AppText.bodySmall.copyWith(
                            color: colors.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      padding: EdgeInsets.symmetric(
                        horizontal: hPad,
                        vertical: AppSpace.sm,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return TranscriptEntry(
                          key: ValueKey(
                            '$index-${item.role}-${item.timestamp.microsecondsSinceEpoch}',
                          ),
                          item: item,
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
