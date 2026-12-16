import 'package:kiso/src/json.dart';
import 'package:kiso/src/result.dart';

/// One way a value failed a [Schema].
final class SchemaError {
  /// Creates a schema error.
  const SchemaError(this.code, this.path, this.message);

  /// Stable dotted code, such as `string.pattern` or `field.required`.
  final String code;

  /// JSON Pointer to the failing value; `''` for the root.
  final String path;

  /// Human-readable reason.
  final String message;

  @override
  bool operator ==(Object other) =>
      other is SchemaError && other.code == code && other.path == path;

  @override
  int get hashCode => Object.hash(code, path);

  @override
  String toString() => '${path.isEmpty ? '/' : path}: $code';
}

/// The shape a JSON value must have.
///
/// Schemas compose from a few constructors:
///
/// ```dart
/// final draft = Schema.object(
///   required: {
///     'title': Schema.string(),
///     'tags': Schema.list(Schema.string(), minItems: 1),
///   },
///   optional: {'score': Schema.integer(minimum: 0, maximum: 100)},
/// );
/// draft.validate(json); // [] when valid
/// ```
///
/// Validation never throws for bad data and reports every failure. A schema
/// also exports itself as JSON Schema for model providers.
sealed class Schema {
  const Schema({this.description});

  /// Any string. [oneOf] limits it to fixed values; [pattern] to a regular
  /// expression that must match somewhere in the string (use `^` and `$`).
  const factory Schema.string({
    List<String> oneOf,
    String? pattern,
    String? description,
  }) = StringSchema;

  /// A whole number, as an `int` or a whole `double`.
  const factory Schema.integer({
    num? minimum,
    num? maximum,
    String? description,
  }) = IntegerSchema;

  /// Any finite number.
  const factory Schema.number({
    num? minimum,
    num? maximum,
    String? description,
  }) = NumberSchema;

  /// `true` or `false`.
  const factory Schema.boolean({String? description}) = BooleanSchema;

  /// Only `null`. Mostly useful in [Schema.anyOf]; see [nullable].
  const factory Schema.nullValue({String? description}) = NullSchema;

  /// Any JSON value. Use for opaque payloads that another layer validates.
  const factory Schema.json({String? description}) = AnyJsonSchema;

  /// A list whose items all match [items].
  const factory Schema.list(
    Schema items, {
    int? minItems,
    int? maxItems,
    String? description,
  }) = ListSchema;

  /// An object with [required] and [optional] fields.
  ///
  /// Unknown fields fail with `field.unknown` unless [allowUnknown] is true,
  /// so decoding at a trust boundary fails closed. A present `null` counts as
  /// a value: make a field accept it with [nullable].
  const factory Schema.object({
    Map<String, Schema> required,
    Map<String, Schema> optional,
    bool allowUnknown,
    String? name,
    String? description,
  }) = ObjectSchema;

  /// A value that matches at least one of [variants].
  const factory Schema.anyOf(List<Schema> variants, {String? description}) =
      AnyOfSchema;

  /// An object whose string field [tag] picks which of [variants] it must
  /// match. The variants describe the other fields and must not define [tag].
  ///
  /// Throws [ArgumentError] when a variant is not a [Schema.object].
  factory Schema.tagged(
    String tag,
    Map<String, Schema> variants, {
    String? description,
  }) => TaggedSchema(tag, {
    for (final MapEntry(:key, :value) in variants.entries)
      key: value is ObjectSchema
          ? value
          : throw ArgumentError.value(value, key, 'Expected Schema.object.'),
  }, description: description);

  /// Guidance for a model or a reader. Validation ignores it.
  final String? description;

  /// This schema, or `null`.
  Schema nullable() =>
      AnyOfSchema([this, const NullSchema()], description: description);

  /// Every way [value] fails this schema; empty when it is valid.
  List<SchemaError> validate(Object? value) {
    final errors = <SchemaError>[];
    _validate(value, JsonPointer.root, errors);
    return List.unmodifiable(errors);
  }

  /// Whether [value] is valid.
  bool accepts(Object? value) => validate(value).isEmpty;

  /// Throws a [DecodeException] with code [ResultCode.invalid] when [value]
  /// is not valid. Use at trust boundaries before decoding.
  void check(Object? value) {
    final errors = validate(value);
    if (errors.isEmpty) return;
    throw DecodeException(
      errors.join(', '),
      path: errors.first.path,
      source: value,
    );
  }

  /// This schema as a JSON Schema (2020-12) object.
  JsonMap toJsonSchema() => {
    ..._jsonSchema(),
    if (description != null) 'description': description,
  };

  void _validate(Object? value, JsonPointer at, List<SchemaError> errors);

  JsonMap _jsonSchema();
}

void _fail(List<SchemaError> errors, String code, JsonPointer at, String m) =>
    errors.add(SchemaError(code, '$at', m));

/// See [Schema.string].
final class StringSchema extends Schema {
  /// See [Schema.string].
  const StringSchema({this.oneOf = const [], this.pattern, super.description});

  /// Allowed values; empty allows any string.
  final List<String> oneOf;

  /// Regular expression the string must match.
  final String? pattern;

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value is! String) {
      return _fail(errors, 'string.expected', at, 'Expected a string.');
    }
    if (oneOf.isNotEmpty && !oneOf.contains(value)) {
      _fail(errors, 'string.one_of', at, 'Expected one of $oneOf.');
    }
    if (pattern case final p? when !RegExp(p).hasMatch(value)) {
      _fail(errors, 'string.pattern', at, 'Expected to match $p.');
    }
  }

  @override
  JsonMap _jsonSchema() => {
    'type': 'string',
    if (oneOf.isNotEmpty) 'enum': oneOf,
    if (pattern != null) 'pattern': pattern,
  };
}

/// See [Schema.number].
final class NumberSchema extends Schema {
  /// See [Schema.number].
  const NumberSchema({this.minimum, this.maximum, super.description});

  /// Smallest allowed value, inclusive.
  final num? minimum;

  /// Largest allowed value, inclusive.
  final num? maximum;

  String get _type => 'number';

  bool _matches(num value) => value.isFinite;

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value is! num || !_matches(value)) {
      return _fail(errors, '$_type.expected', at, 'Expected a $_type.');
    }
    if (minimum case final min? when value < min) {
      _fail(errors, '$_type.minimum', at, 'Expected at least $min.');
    }
    if (maximum case final max? when value > max) {
      _fail(errors, '$_type.maximum', at, 'Expected at most $max.');
    }
  }

  @override
  JsonMap _jsonSchema() => {
    'type': _type,
    if (minimum != null) 'minimum': minimum,
    if (maximum != null) 'maximum': maximum,
  };
}

/// See [Schema.integer].
final class IntegerSchema extends NumberSchema {
  /// See [Schema.integer].
  const IntegerSchema({super.minimum, super.maximum, super.description});

  @override
  String get _type => 'integer';

  @override
  bool _matches(num value) => value.isFinite && value == value.truncate();
}

/// See [Schema.boolean].
final class BooleanSchema extends Schema {
  /// See [Schema.boolean].
  const BooleanSchema({super.description});

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value is! bool) {
      _fail(errors, 'boolean.expected', at, 'Expected a boolean.');
    }
  }

  @override
  JsonMap _jsonSchema() => {'type': 'boolean'};
}

/// See [Schema.nullValue].
final class NullSchema extends Schema {
  /// See [Schema.nullValue].
  const NullSchema({super.description});

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value != null) _fail(errors, 'null.expected', at, 'Expected null.');
  }

  @override
  JsonMap _jsonSchema() => {'type': 'null'};
}

/// See [Schema.json].
final class AnyJsonSchema extends Schema {
  /// See [Schema.json].
  const AnyJsonSchema({super.description});

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (!isJson(value)) {
      _fail(errors, 'json.expected', at, 'Expected a plain JSON value.');
    }
  }

  @override
  JsonMap _jsonSchema() => {};
}

/// See [Schema.list].
final class ListSchema extends Schema {
  /// See [Schema.list].
  const ListSchema(
    this.items, {
    this.minItems,
    this.maxItems,
    super.description,
  });

  /// The schema every item must match.
  final Schema items;

  /// Fewest items allowed.
  final int? minItems;

  /// Most items allowed.
  final int? maxItems;

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value is! List) {
      return _fail(errors, 'list.expected', at, 'Expected a list.');
    }
    if (minItems case final min? when value.length < min) {
      _fail(errors, 'list.min_items', at, 'Expected at least $min items.');
    }
    if (maxItems case final max? when value.length > max) {
      _fail(errors, 'list.max_items', at, 'Expected at most $max items.');
    }
    for (var i = 0; i < value.length; i++) {
      items._validate(value[i], at / i, errors);
    }
  }

  @override
  JsonMap _jsonSchema() => {
    'type': 'array',
    'items': items.toJsonSchema(),
    if (minItems != null) 'minItems': minItems,
    if (maxItems != null) 'maxItems': maxItems,
  };
}

/// See [Schema.object].
final class ObjectSchema extends Schema {
  /// See [Schema.object].
  const ObjectSchema({
    this.required = const {},
    this.optional = const {},
    this.allowUnknown = false,
    this.name,
    super.description,
  });

  /// Fields that must be present.
  final Map<String, Schema> required;

  /// Fields that may be left out.
  final Map<String, Schema> optional;

  /// Whether fields not named in [required] or [optional] are allowed.
  final bool allowUnknown;

  /// A name for diagnostics and the JSON Schema `title`.
  final String? name;

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value is! Map || value.keys.any((k) => k is! String)) {
      return _fail(errors, 'object.expected', at, 'Expected an object.');
    }
    _validateFields(value, at, errors, skip: null);
  }

  void _validateFields(
    Map<Object?, Object?> value,
    JsonPointer at,
    List<SchemaError> errors, {
    required String? skip,
  }) {
    for (final MapEntry(:key, value: schema) in required.entries) {
      if (!value.containsKey(key)) {
        _fail(errors, 'field.required', at / key, 'Expected "$key".');
      } else {
        schema._validate(value[key], at / key, errors);
      }
    }
    for (final MapEntry(:key, value: schema) in optional.entries) {
      if (value.containsKey(key)) {
        schema._validate(value[key], at / key, errors);
      }
    }
    if (allowUnknown) return;
    for (final key in value.keys.cast<String>()) {
      if (key == skip) continue;
      if (!required.containsKey(key) && !optional.containsKey(key)) {
        _fail(errors, 'field.unknown', at / key, 'Unexpected "$key".');
      }
    }
  }

  @override
  JsonMap _jsonSchema() => {
    'type': 'object',
    if (name != null) 'title': name,
    'properties': {
      for (final MapEntry(:key, :value) in {...required, ...optional}.entries)
        key: value.toJsonSchema(),
    },
    'required': required.keys.toList(),
    'additionalProperties': allowUnknown,
  };
}

/// See [Schema.anyOf].
final class AnyOfSchema extends Schema {
  /// See [Schema.anyOf].
  const AnyOfSchema(this.variants, {super.description})
    : assert(variants.length > 0, 'anyOf needs at least one variant');

  /// The schemas a value may match.
  final List<Schema> variants;

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    for (final variant in variants) {
      final attempt = <SchemaError>[];
      variant._validate(value, at, attempt);
      if (attempt.isEmpty) return;
    }
    _fail(
      errors,
      'any_of.no_match',
      at,
      'Expected a value matching a variant.',
    );
  }

  @override
  JsonMap _jsonSchema() => {
    'anyOf': [for (final v in variants) v.toJsonSchema()],
  };
}

/// See [Schema.tagged].
final class TaggedSchema extends Schema {
  /// See [Schema.tagged].
  const TaggedSchema(this.tag, this.variants, {super.description})
    : assert(variants.length > 0, 'tagged needs at least one variant');

  /// The field that names the variant.
  final String tag;

  /// Variant schemas by tag value.
  final Map<String, ObjectSchema> variants;

  @override
  void _validate(Object? value, JsonPointer at, List<SchemaError> errors) {
    if (value is! Map || value.keys.any((k) => k is! String)) {
      return _fail(errors, 'object.expected', at, 'Expected an object.');
    }
    final name = value[tag];
    if (name is! String) {
      return _fail(errors, 'tag.expected', at / tag, 'Expected a string tag.');
    }
    final variant = variants[name];
    if (variant == null) {
      return _fail(errors, 'tag.unknown', at / tag, 'Unknown tag "$name".');
    }
    variant._validateFields(value, at, errors, skip: tag);
  }

  @override
  JsonMap _jsonSchema() => {
    'anyOf': [
      for (final MapEntry(key: name, value: variant) in variants.entries)
        ObjectSchema(
          required: {
            tag: StringSchema(oneOf: [name]),
            ...variant.required,
          },
          optional: variant.optional,
          allowUnknown: variant.allowUnknown,
          name: variant.name,
          description: variant.description,
        ).toJsonSchema(),
    ],
  };
}
