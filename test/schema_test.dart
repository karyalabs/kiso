import 'package:kiso/kiso.dart';
import 'package:test/test.dart';

void main() {
  final draft = Schema.object(
    name: 'Draft',
    required: {
      'title': Schema.string(),
      'status': Schema.string(oneOf: ['draft', 'published']),
      'tags': Schema.list(Schema.string(), minItems: 1),
      'author': Schema.object(
        required: {'name': Schema.string(pattern: r'^[A-Z][a-z]+$')},
        optional: {'score': Schema.integer(minimum: 0, maximum: 100)},
      ),
    },
    optional: {'note': Schema.string().nullable()},
  );

  test('should accept a valid value', () {
    expect(
      draft.validate({
        'title': 'Hi',
        'status': 'draft',
        'tags': ['a'],
        'author': {'name': 'Aria', 'score': 7.0},
        'note': null,
      }),
      isEmpty,
    );
  });

  test('should report every failure with a stable code and pointer', () {
    final errors = draft.validate({
      'status': 'queued',
      'tags': <Object?>[],
      'author': {'name': 'aria', 'score': 101},
      'extra': true,
    });
    expect(errors.map((e) => '$e'), [
      '/title: field.required',
      '/status: string.one_of',
      '/tags: list.min_items',
      '/author/name: string.pattern',
      '/author/score: integer.maximum',
      '/extra: field.unknown',
    ]);
  });

  test('should pick the tagged variant by its tag', () {
    final shape = Schema.tagged('type', {
      'circle': Schema.object(required: {'radius': Schema.number()}),
      'square': Schema.object(required: {'side': Schema.number()}),
    });
    expect(shape.accepts({'type': 'circle', 'radius': 2}), isTrue);
    expect(shape.validate({'type': 'circle', 'side': 2}).map((e) => '$e'), [
      '/radius: field.required',
      '/side: field.unknown',
    ]);
    expect(shape.validate({'type': 'hex'}).single.code, 'tag.unknown');
  });

  test('should export JSON Schema', () {
    final schema = Schema.object(
      required: {'n': Schema.integer(minimum: 1)},
      optional: {
        's': Schema.string(oneOf: ['a']),
      },
      description: 'thing',
    );
    expect(schema.toJsonSchema(), {
      'type': 'object',
      'properties': {
        'n': {'type': 'integer', 'minimum': 1},
        's': {
          'type': 'string',
          'enum': ['a'],
        },
      },
      'required': ['n'],
      'additionalProperties': false,
      'description': 'thing',
    });
  });

  test('should throw a decode exception from check', () {
    expect(
      () => Schema.boolean().check('yes'),
      throwsA(
        isA<DecodeException>().having(
          (e) => e.code,
          'code',
          ResultCode.invalid,
        ),
      ),
    );
  });
}
