import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';

/// Keeps EPUB media out of the text layout so saved text anchors stay valid.
class ReaderEpubExtrasSheet extends StatefulWidget {
  const ReaderEpubExtrasSheet({
    super.key,
    required this.chapterTitle,
    required this.illustrations,
    required this.footnotes,
    required this.loadIllustration,
  });

  final String chapterTitle;
  final List<String> illustrations;
  final List<String> footnotes;
  final Future<Uint8List> Function(String href) loadIllustration;

  @override
  State<ReaderEpubExtrasSheet> createState() => _ReaderEpubExtrasSheetState();
}

class _ReaderEpubExtrasSheetState extends State<ReaderEpubExtrasSheet> {
  int? _openIndex;
  Future<Uint8List?>? _image;

  void _toggle(int index) {
    setState(() {
      _openIndex = _openIndex == index ? null : index;
      _image = _openIndex == null ? null : _loadIllustration(index);
    });
  }

  Future<Uint8List?> _loadIllustration(int index) async {
    try {
      return await widget.loadIllustration(widget.illustrations[index]);
    } catch (_) {
      // A missing or broken archive entry must not affect the chapter.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: (MediaQuery.sizeOf(context).height * .68).clamp(
          0.0,
          constraints.maxHeight,
        ),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.readerEpubExtras,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text(widget.chapterTitle, style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 12),
                  if (widget.illustrations.isNotEmpty)
                    Text(
                      l10n.readerEpubIllustrations,
                      style: theme.textTheme.titleMedium,
                    ),
                ],
              ),
            ),
            SliverList.builder(
              itemCount: widget.illustrations.length,
              itemBuilder: (context, index) {
                final open = _openIndex == index;
                final title = l10n.readerEpubIllustration(index + 1);
                Widget unavailable() => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l10n.readerEpubIllustrationUnavailable),
                );
                return Column(
                  children: [
                    Semantics(
                      expanded: open,
                      child: ListTile(
                        title: Text(title),
                        trailing: Icon(
                          open ? Icons.expand_less : Icons.expand_more,
                        ),
                        onTap: () => _toggle(index),
                      ),
                    ),
                    if (open)
                      FutureBuilder<Uint8List?>(
                        key: ValueKey(index),
                        future: _image,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
                            return const Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(),
                            );
                          }
                          final bytes = snapshot.data;
                          if (bytes == null || bytes.isEmpty) {
                            return unavailable();
                          }
                          return LayoutBuilder(
                            builder: (context, box) => Image(
                              image: ResizeImage(
                                MemoryImage(bytes),
                                width:
                                    (box.maxWidth *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .round()
                                        .clamp(1, 1200),
                                height: 1200,
                                policy: ResizeImagePolicy.fit,
                              ),
                              semanticLabel: title,
                              fit: BoxFit.contain,
                              width: box.maxWidth,
                              height: 320,
                              errorBuilder: (_, _, _) => unavailable(),
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
            if (widget.footnotes.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                  child: Text(
                    l10n.readerEpubFootnotes,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: widget.footnotes.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SelectableText(
                    '${index + 1}. ${widget.footnotes[index]}',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
