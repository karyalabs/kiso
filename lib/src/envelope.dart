import 'package:kiso/src/json.dart';
import 'package:kiso/src/result.dart';
import 'package:kiso/src/schema.dart';

/// Everything saved or sent: what the [body] is, which major [version] of
/// that format it uses, and the [revision] of live state.
///
/// ```json
/// {"format": "canvas.board", "version": 1, "revision": 42, "body": {}}
/// ```
final class Envelope<T> {
  /// Creates an envelope.
  const Envelope({
    required this.format,
    required this.version,
    required this.body,
    this.revision,
  });

  /// Decodes the outer shape of [json] without looking at the body.
  ///
  /// Strict: [json] must be an object with exactly these four fields, a
  /// nonblank `format`, a positive integer `version`, an optional
  /// non-negative integer `revision`, and a JSON `body`. Throws
  /// [DecodeException] otherwise.
  static Envelope<Object?> fromJson(Object? json) {
    if (json is! Map) throw _invalid('Expected an envelope object.', '', json);
    for (final key in json.keys) {
      if (!_fields.contains(key)) {
        throw _invalid('Unexpected field "$key".', '/$key', json);
      }
    }
    final format = json['format'];
    if (format is! String || format.trim().isEmpty) {
      throw _invalid('Expected a format name.', '/format', json);
    }
    final version = json['version'];
    if (version is! int || version < 1) {
      throw _invalid('Expected a positive integer.', '/version', json);
    }
    final revision = json['revision'];
    if (revision != null && (revision is! int || revision < 0)) {
      throw _invalid('Expected a non-negative integer.', '/revision', json);
    }
    if (!json.containsKey('body') || !isJson(json['body'])) {
      throw _invalid('Expected a JSON body.', '/body', json);
    }
    return Envelope(
      format: format,
      version: version,
      revision: revision as int?,
      body: json['body'],
    );
  }

  static const _fields = {'format', 'version', 'revision', 'body'};

  /// The format name, usually a type id such as `canvas.board`.
  final String format;

  /// The format's major version.
  final int version;

  /// The revision of live state; `null` for stored or static values.
  final int? revision;

  /// The payload.
  final T body;

  /// The JSON form. [body] must already be JSON.
  JsonMap toJson() => {
    'format': format,
    'version': version,
    if (revision != null) 'revision': revision,
    'body': body,
  };
}

DecodeException _invalid(String message, String path, Object? source) =>
    DecodeException(message, path: path, source: source);

/// Upgrades a body from one version to the next.
typedef Migration = Object? Function(Object? body);

/// A named, versioned JSON format for one type: how to encode it, decode it
/// strictly, and migrate old saved bodies forward.
///
/// ```dart
/// final boards = JsonFormat<Board>(
///   'canvas.board',
///   version: 2,
///   schema: boardSchema,
///   migrations: {1: addGridColumns},
///   decode: Board.fromJson,
///   encode: (board) => board.toJson(),
/// );
///
/// final json = boards.encode(board, revision: 7);
/// final board = boards.decode(json).body;
/// ```
final class JsonFormat<T> {
  /// Creates a format at [version].
  ///
  /// [migrations] maps each older version `n` to the step that turns an
  /// `n` body into an `n + 1` body. Every version from the oldest migration
  /// up to [version] must have one. [schema], when given, checks the body
  /// after migration and before [decode].
  JsonFormat(
    this.name, {
    required this.version,
    required T Function(Object? body) decode,
    required Object? Function(T value) encode,
    Map<int, Migration> migrations = const {},
    this.schema,
  }) : _decode = decode,
       _encode = encode,
       migrations = Map.unmodifiable(migrations) {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Must not be blank.');
    }
    if (version < 1) {
      throw ArgumentError.value(version, 'version', 'Must be at least 1.');
    }
    for (final from in migrations.keys) {
      if (from < 1 || from >= version) {
        throw ArgumentError.value(from, 'migrations', 'Out of range.');
      }
    }
    if (migrations.isNotEmpty) {
      final oldest = migrations.keys.reduce((a, b) => a < b ? a : b);
      for (var v = oldest; v < version; v++) {
        if (!migrations.containsKey(v)) {
          throw ArgumentError.value(v, 'migrations', 'Missing a step.');
        }
      }
    }
  }

  /// The format name written to every envelope.
  final String name;

  /// The current major version. [encode] always writes this one.
  final int version;

  /// Forward migrations by the version they upgrade from.
  final Map<int, Migration> migrations;

  /// Checks the migrated body before decoding.
  final Schema? schema;

  final T Function(Object? body) _decode;
  final Object? Function(T value) _encode;

  /// The oldest version [decode] can read.
  int get oldestVersion => migrations.isEmpty
      ? version
      : migrations.keys.reduce((a, b) => a < b ? a : b);

  /// Wraps [value] in an envelope at the current [version].
  JsonMap encode(T value, {int? revision}) => Envelope(
    format: name,
    version: version,
    revision: revision,
    body: _encode(value),
  ).toJson();

  /// Decodes [json], migrating an older body forward one version at a time.
  ///
  /// Throws [DecodeException] with [ResultCode.unsupportedVersion] for a
  /// version outside [oldestVersion]..[version], and with
  /// [ResultCode.invalid] for anything else that is wrong. A
  /// [DecodeException] thrown by the body decoder gets `/body` put in front
  /// of its path, so decoders write paths relative to the body.
  Envelope<T> decode(Object? json) {
    final raw = Envelope.fromJson(json);
    if (raw.format != name) {
      throw _invalid('Expected format "$name".', '/format', json);
    }
    if (raw.version < oldestVersion || raw.version > version) {
      throw DecodeException(
        'Cannot read $name version ${raw.version}.',
        code: ResultCode.unsupportedVersion,
        path: '/version',
        source: json,
      );
    }
    var body = raw.body;
    for (var v = raw.version; v < version; v++) {
      body = migrations[v]!(body);
    }
    if (schema case final schema?) {
      final errors = schema.validate(body);
      if (errors.isNotEmpty) {
        throw _invalid(errors.join(', '), '/body${errors.first.path}', json);
      }
    }
    final T value;
    try {
      value = _decode(body);
    } on DecodeException catch (e) {
      throw DecodeException(
        e.message,
        code: e.code,
        path: '/body${e.path}',
        source: json,
      );
    } on Object catch (error) {
      throw _invalid('Could not decode body: $error', '/body', json);
    }
    return Envelope(
      format: name,
      version: version,
      revision: raw.revision,
      body: value,
    );
  }
}
