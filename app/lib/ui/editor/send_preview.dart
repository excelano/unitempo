// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import '../../app.dart';

enum SendKind {
  invitation,
  update,

  /// A meeting made anew in another calendar and cancelled in its own.
  move,
  cancel,
  cancelOccurrence,
  cancelSeries,
}

/// Shows what the change sends, before anything is sent, and resolves to
/// whether the user confirmed it. With no recipients it is a plain
/// confirmation.
Future<bool> showSendPreview(
  BuildContext context, {
  required SendKind kind,
  required String title,
  required DateTime startUtc,
  required DateTime endUtc,
  required List<String> recipients,
  TimeLocale? locale,
  String? repeats,
  String? description,
  List<String> notes = const [],
  String? explanation,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => _SendPreview(
      kind: kind,
      title: title,
      startUtc: startUtc,
      endUtc: endUtc,
      recipients: recipients,
      locale: locale ?? context.invitationLocale,
      repeats: repeats,
      description: description,
      notes: notes,
      explanation: explanation,
    ),
  );
  return confirmed ?? false;
}

class _SendPreview extends StatelessWidget {
  const _SendPreview({
    required this.kind,
    required this.title,
    required this.startUtc,
    required this.endUtc,
    required this.recipients,
    required this.locale,
    required this.repeats,
    required this.description,
    required this.notes,
    required this.explanation,
  });

  final SendKind kind;
  final String title;
  final DateTime startUtc, endUtc;
  final List<String> recipients;
  final TimeLocale locale;
  final String? repeats, description;
  final List<String> notes;

  /// Why the change sends what it does, above the provider's part.
  final String? explanation;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final sends = recipients.isNotEmpty;
    final cancelling = const {
      SendKind.cancel,
      SendKind.cancelOccurrence,
      SendKind.cancelSeries,
    }.contains(kind);

    final heading = switch (kind) {
      SendKind.invitation => l.previewInvitation,
      SendKind.update => l.previewUpdate,
      SendKind.move => l.previewMove,
      SendKind.cancel => sends ? l.previewCancellation : l.confirmDelete,
      SendKind.cancelOccurrence => l.previewCancelOccurrence,
      SendKind.cancelSeries => l.previewCancelSeries,
    };
    final action = switch ((sends, cancelling)) {
      (true, _) => l.send,
      (false, true) => l.delete,
      (false, false) => l.save,
    };

    Widget field(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          SelectableText(value),
        ],
      ),
    );

    return AlertDialog(
      title: Text(heading),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field(
                l.previewTo,
                sends ? recipients.join(', ') : l.previewNoOne,
              ),
              field(l.previewSubject, title),
              field(
                l.previewWhen,
                '${formatLong(startUtc, locale: locale)} – ${formatClock(endUtc)} UTC',
              ),
              if (repeats != null) field(l.previewRepeats, repeats!),
              if (description != null && !cancelling)
                field(l.previewDescription, description!),
              for (final note in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.schedule, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(note, style: theme.textTheme.bodySmall),
                      ),
                    ],
                  ),
                ),
              if (explanation case final text?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(text),
                ),
              if (sends)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l.previewProviderSends,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.back),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    );
  }
}
