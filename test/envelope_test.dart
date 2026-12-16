import 'package:kiso/kiso.dart';
import 'package:test/test.dart';

void main() {
  final notes = JsonFormat<String>(
    'test.note',
    version: 3,
    migrations: {
      1: (body) => {'text': body},
      2: (body) => {...body! as JsonMap, 'pinned': false},
    },
    schema: Schema.object(
      required: {'text': Schema.string(), 'pinned': Schema.boolean()},
    ),
    decode: (body) => (body! as JsonMap)['text']! as String,
    encode: (text) => {'text': text, 'pinned': false},
  );

  test('should round-trip with a revision', () {
    final json = notes.encode('hi', revision: 4);
    expect(json, {
      'format': 'test.note',
      'version': 3,
      'revision': 4,
      'body': {'text': 'hi', 'pinned': false},
    });
    final decoded = notes.decode(json);
    expect((decoded.body, decoded.revision), ('hi', 4));
  });

  test('should migrate old bodies forward one version at a time', () {
    final json = {'format': 'test.note', 'version': 1, 'body': 'old'};
    expect(notes.decode(json).body, 'old');
  });

  test('should reject unknown versions, fields and bad bodies', () {
    Matcher fails(ResultCode code, String path) => throwsA(
      isA<DecodeException>()
          .having((e) => e.code, 'code', code)
          .having((e) => e.path, 'path', path),
    );
    final base = {
      'format': 'test.note',
      'version': 3,
      'body': <String, Object?>{},
    };
    expect(
      () => notes.decode({...base, 'version': 4}),
      fails(ResultCode.unsupportedVersion, '/version'),
    );
    expect(
      () => notes.decode({...base, 'extra': 1}),
      fails(ResultCode.invalid, '/extra'),
    );
    expect(
      () => notes.decode({...base, 'format': 'test.other'}),
      fails(ResultCode.invalid, '/format'),
    );
    expect(() => notes.decode(base), fails(ResultCode.invalid, '/body/text'));
  });

  test('should refuse a gap in migrations', () {
    expect(
      () => JsonFormat<Object?>(
        'test.gap',
        version: 3,
        migrations: {1: (b) => b},
        decode: (b) => b,
        encode: (v) => v,
      ),
      throwsArgumentError,
    );
  });
}
