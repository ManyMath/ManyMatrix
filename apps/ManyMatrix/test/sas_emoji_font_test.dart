import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

const _fontDir = 'fonts/noto-emoji-sas';
const _variationSelector = 0xFE0F;

/// The code points the font maps to a glyph, read from its cmap table.
Set<int> _mappedCodePoints(ByteData font) {
  final tableCount = font.getUint16(4);
  int? cmap;
  for (var i = 0; i < tableCount; i++) {
    final record = 12 + 16 * i;
    final tag = String.fromCharCodes(<int>[
      for (var j = 0; j < 4; j++) font.getUint8(record + j),
    ]);
    if (tag == 'cmap') cmap = font.getUint32(record + 8);
  }
  if (cmap == null) throw StateError('the font has no cmap table');

  final mapped = <int>{};
  final subtables = font.getUint16(cmap + 2);
  for (var i = 0; i < subtables; i++) {
    final offset = cmap + font.getUint32(cmap + 4 + 8 * i + 4);
    switch (font.getUint16(offset)) {
      case 4:
        final segments = font.getUint16(offset + 6) ~/ 2;
        final ends = offset + 14;
        final starts = ends + 2 * segments + 2;
        final deltas = starts + 2 * segments;
        final rangeOffsets = deltas + 2 * segments;
        for (var s = 0; s < segments; s++) {
          final start = font.getUint16(starts + 2 * s);
          final end = font.getUint16(ends + 2 * s);
          final delta = font.getUint16(deltas + 2 * s);
          final rangeOffset = font.getUint16(rangeOffsets + 2 * s);
          for (var c = start; c <= end && c != 0xFFFF; c++) {
            var glyph = 0;
            if (rangeOffset == 0) {
              glyph = (c + delta) & 0xFFFF;
            } else {
              final at = rangeOffsets + 2 * s + rangeOffset + 2 * (c - start);
              glyph = font.getUint16(at);
              if (glyph != 0) glyph = (glyph + delta) & 0xFFFF;
            }
            if (glyph != 0) mapped.add(c);
          }
        }
      case 12:
        final groups = font.getUint32(offset + 12);
        for (var g = 0; g < groups; g++) {
          final group = offset + 16 + 12 * g;
          final start = font.getUint32(group);
          final end = font.getUint32(group + 4);
          final firstGlyph = font.getUint32(group + 8);
          for (var c = start; c <= end; c++) {
            if (firstGlyph + (c - start) != 0) mapped.add(c);
          }
        }
    }
  }
  return mapped;
}

Set<String> _tableTags(ByteData font) => <String>{
  for (var i = 0; i < font.getUint16(4); i++)
    String.fromCharCodes(<int>[
      for (var j = 0; j < 4; j++) font.getUint8(12 + 16 * i + j),
    ]),
};

void main() {
  final table =
      (jsonDecode(File('$_fontDir/sas-emoji.json').readAsStringSync())
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final font = ByteData.sublistView(
    File('$_fontDir/NotoColorEmoji-SAS.ttf').readAsBytesSync(),
  );

  test('the verification table has the 64 emoji in order', () {
    expect(table, hasLength(64));
    expect(
      <int>[for (final e in table) e['number'] as int],
      <int>[for (var i = 0; i < 64; i++) i],
    );
    expect(<String>{
      for (final e in table) e['emoji'] as String,
    }, hasLength(64));
  });

  test('the bundled font holds exactly the emoji of the table', () {
    final wanted = <int>{};
    for (final entry in table) {
      final runes = (entry['emoji'] as String).runes
          .where((r) => r != _variationSelector)
          .toList();
      expect(runes, hasLength(1), reason: '${entry['description']}');
      wanted.add(runes.single);
    }
    expect(_mappedCodePoints(font), wanted);
  });

  test('the bundled font is the color vector form the web renderer draws', () {
    expect(_tableTags(font), containsAll(<String>['COLR', 'CPAL', 'glyf']));
    expect(_tableTags(font), isNot(contains('CBDT')));
    expect(font.lengthInBytes, lessThan(128 * 1024));
  });

  test('the bundled font and its licence are declared in the app', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- family: NotoColorEmojiSas'));
    expect(pubspec, contains('- asset: $_fontDir/NotoColorEmoji-SAS.ttf'));
    expect(pubspec, contains('- $_fontDir/OFL.txt'));
  });
}
