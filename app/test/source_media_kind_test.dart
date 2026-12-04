import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/features/online/source_engine.dart';

void main() {
  test('distinguishes Reading R source types from Qingyue per-title types', () {
    expect(SourceMediaKind.legado(null), SourceMediaKind.text);
    expect(SourceMediaKind.legado('0'), SourceMediaKind.text);
    expect(SourceMediaKind.legado(1), SourceMediaKind.audio);
    expect(SourceMediaKind.legado('2'), SourceMediaKind.comic);
    expect(SourceMediaKind.legado(3), SourceMediaKind.file);
    expect(SourceMediaKind.legado('4'), SourceMediaKind.video);
    expect(SourceMediaKind.qingyue(null), SourceMediaKind.text);
    expect(SourceMediaKind.qingyue(0), SourceMediaKind.text);
    expect(SourceMediaKind.qingyue('1'), SourceMediaKind.audio);
    expect(SourceMediaKind.qingyue(2), SourceMediaKind.comic);
    expect(SourceMediaKind.qingyue(3), SourceMediaKind.unknown);
    expect(SourceMediaKind.qingyue(4), SourceMediaKind.unknown);
  });

  test('does not treat malformed or future type values as novels', () {
    for (final value in ['', true, {}, 0.5, -1, 99]) {
      expect(SourceMediaKind.legado(value), SourceMediaKind.unknown);
      expect(SourceMediaKind.qingyue(value), SourceMediaKind.unknown);
    }
    expect(SourceMediaKind.stored('future'), SourceMediaKind.unknown);
  });

  test('old editions remain novels; media and genres survive round trips', () {
    const json = {'bookUrl': 'original', 'name': 'Title', 'kind': '历史'};
    final oldEdition = SourceBook.fromJson(29, json);
    expect(oldEdition.mediaKind, SourceMediaKind.text);
    expect(oldEdition.toJson(), isNot(contains('mediaKind')));

    final audio = SourceBook.fromJson(
      29,
      json,
      mediaKind: SourceMediaKind.audio,
    ).withNativeId('new-id');
    final stored = SourceBook.fromJson(29, audio.toJson());
    expect(stored.mediaKind, SourceMediaKind.audio);
    expect(stored.nativeId, 'new-id');
    expect(stored.kind, '历史');
  });
}
