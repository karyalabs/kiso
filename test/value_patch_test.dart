import 'package:kiso/kiso.dart';
import 'package:test/test.dart';

void main() {
  test('should apply add, replace and remove without touching the input', () {
    final input = {
      'title': 'a',
      'tags': ['x'],
      'draft': true,
    };
    final result = applyValueOps(input, [
      ValueOp.replace('/title', 'b'),
      ValueOp.add('/tags/-', 'y'),
      ValueOp.add('/tags/0', 'w'),
      ValueOp.remove('/draft'),
    ]);
    expect(result.code, ResultCode.changed);
    expect(result.value, {
      'title': 'b',
      'tags': ['w', 'x', 'y'],
    });
    expect(input['draft'], isTrue);
  });

  test('should reject the whole patch when one path does not resolve', () {
    final result = applyValueOps(
      {'a': 1},
      [ValueOp.replace('/a', 2), ValueOp.replace('/missing', 3)],
    );
    expect(result.code, ResultCode.invalid);
    expect(applyValueOps([1], [ValueOp.add('/2', 0)]).code, ResultCode.invalid);
  });

  test('should diff into ops that reproduce the target', () {
    final cases = [
      (
        {
          'a': 1,
          'b': [1],
        },
        {
          'a': 2,
          'b': [1, 2, 3],
          'c': null,
        },
      ),
      (
        {
          'list': [1, 2, 3],
        },
        {
          'list': [1],
        },
      ),
      (
        {
          'list': [1, 2, 3],
        },
        {
          'list': [0, 1, 2, 3],
        },
      ),
      ('x', {'y': 1}),
    ];
    for (final (before, after) in cases) {
      final ops = diffJson(before, after);
      expect(applyValueOps(before, ops).value, after);
    }
    expect(
      diffJson(
        {
          'l': [1],
        },
        {
          'l': [1, 2],
        },
      ),
      [ValueOp.add('/l/1', 2)],
    );
  });

  test('should round-trip RFC 6902 JSON and reject extra fields', () {
    final op = ValueOp.add('/a~1b', [1]);
    expect(ValueOp.fromJson(op.toJson()), op);
    expect(
      () => ValueOp.fromJson({'op': 'remove', 'path': '/a', 'value': 1}),
      throwsA(isA<DecodeException>()),
    );
  });
}
