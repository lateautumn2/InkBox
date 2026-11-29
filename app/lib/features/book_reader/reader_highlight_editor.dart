import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import 'reader_highlight_canvas.dart';

enum HighlightAction { save, delete, copy, listen }

typedef HighlightEdit = ({HighlightAction action, String color, String note});

Future<HighlightEdit?> editReaderHighlight(
  BuildContext context, {
  required String excerpt,
  required String color,
  String note = '',
  bool existing = false,
  bool focusNote = false,
}) => showModalBottomSheet<HighlightEdit>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: kMaxModalWidth),
  builder: (context) => _HighlightEditor(
    excerpt: excerpt,
    initialColor: color,
    initialNote: note,
    existing: existing,
    focusNote: focusNote,
  ),
);

class _HighlightEditor extends StatefulWidget {
  const _HighlightEditor({
    required this.excerpt,
    required this.initialColor,
    required this.initialNote,
    required this.existing,
    required this.focusNote,
  });
  final String excerpt;
  final String initialColor;
  final String initialNote;
  final bool existing;
  final bool focusNote;

  @override
  State<_HighlightEditor> createState() => _HighlightEditorState();
}

class _HighlightEditorState extends State<_HighlightEditor> {
  late final _note = TextEditingController(text: widget.initialNote);
  late var _color = widget.initialColor;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _finish(HighlightAction action) => Navigator.pop<HighlightEdit>(
    context,
    (action: action, color: _color, note: _note.text.trim()),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final choices = [
      ...kReaderHighlightColors,
      if (!kReaderHighlightColors.contains(widget.initialColor.toUpperCase()))
        widget.initialColor,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.subtleBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const InkIconWidget(InkIcon.note, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.existing
                          ? l10n.editNoteTitle
                          : l10n.readerPanelHighlight,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.copy,
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    onPressed: () => _finish(HighlightAction.copy),
                  ),
                  IconButton(
                    tooltip: l10n.readAloudLabel,
                    icon: const InkIconWidget(InkIcon.tts, size: 19),
                    onPressed: () => _finish(HighlightAction.listen),
                  ),
                  if (widget.existing)
                    IconButton(
                      tooltip: l10n.deleteHighlightAction,
                      icon: const InkIconWidget(InkIcon.trash, size: 18),
                      onPressed: () => _finish(HighlightAction.delete),
                    ),
                ],
              ),
              Text(
                l10n.readerPanelExcerpt,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.inkMuted.withValues(alpha: .09),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.excerpt,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.readerPanelPalette,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              Wrap(
                children: [
                  for (final hex in choices)
                    Semantics(
                      selected: _color.toLowerCase() == hex.toLowerCase(),
                      label: l10n.readerPanelColor(hex),
                      child: InkWell(
                        key: ValueKey('annotation-color-$hex'),
                        customBorder: const CircleBorder(),
                        onTap: () => setState(() => _color = hex),
                        child: SizedBox.square(
                          dimension: 38,
                          child: Center(
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: parseHexColor(hex),
                                border: Border.all(
                                  color:
                                      _color.toUpperCase() == hex.toUpperCase()
                                      ? tokens.inkPrimary
                                      : tokens.subtleBorder,
                                  width:
                                      _color.toUpperCase() == hex.toUpperCase()
                                      ? 2
                                      : 0.5,
                                ),
                              ),
                              child: _color.toLowerCase() == hex.toLowerCase()
                                  ? Icon(
                                      Icons.check,
                                      size: 17,
                                      color:
                                          parseHexColor(hex)
                                                  .computeLuminance() >
                                              .36
                                          ? Colors.black87
                                          : Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                l10n.readerPanelNoteLabel,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 5),
              TextField(
                controller: _note,
                autofocus: widget.focusNote,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: l10n.readerPanelNoteHint,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l10n.cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _finish(HighlightAction.save),
                    child: Text(l10n.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
