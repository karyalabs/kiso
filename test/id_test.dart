import 'dart:math';

import 'package:kiso/kiso.dart';
import 'package:test/test.dart';

void main() {
  test('should create sortable ids', () {
    final early = newId(now: DateTime.utc(2026), random: Random(1));
    final late = newId(now: DateTime.utc(2027), random: Random(1));
    expect(early, hasLength(26));
    expect(early.compareTo(late), lessThan(0));
  });

  test('should parse type ids with an optional major version', () {
    expect(
      TypeId.parse('canvas.github.repo@1'),
      TypeId('canvas.github.repo', version: 1),
    );
    expect(TypeId.parse('tagflow.paragraph').version, isNull);
    for (final bad in ['paragraph', 'Canvas.x', 'a.b@0', 'a..b']) {
      expect(TypeId.tryParse(bad), isNull, reason: bad);
    }
  });

  test('should treat only plain JSON as JSON', () {
    expect(
      isJson({
        'a': [1, 2.5, null, true, 's'],
      }),
      isTrue,
    );
    expect(isJson({1: 'a'}), isFalse);
    expect(isJson(double.nan), isFalse);
    expect(
      jsonEquals(
        {
          'a': 1,
          'b': [1],
        },
        {
          'b': [1.0],
          'a': 1,
        },
      ),
      isTrue,
    );
  });
}
