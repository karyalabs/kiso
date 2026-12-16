/// A JSON object: string keys, JSON values.
typedef JsonMap = Map<String, Object?>;

/// A JSON array of JSON values.
typedef JsonList = List<Object?>;

/// Whether [value] is plain JSON all the way down.
///
/// JSON is `null`, `bool`, finite `num`, `String`, a `List` of JSON and a
/// `Map` with `String` keys and JSON values. Anything else, including NaN,
/// infinities and non-string keys, is not.
bool isJson(Object? value) => switch (value) {
  null || bool() || String() => true,
  num() => value.isFinite,
  List() => value.every(isJson),
  Map() => value.entries.every((e) => e.key is String && isJson(e.value)),
  _ => false,
};

/// Deep structural equality for JSON values.
///
/// Maps compare by key set, not key order. `1` and `1.0` are equal, as they
/// are in JSON.
bool jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  return switch ((a, b)) {
    (final num x, final num y) => x == y,
    (final List<Object?> x, final List<Object?> y) =>
      x.length == y.length &&
          Iterable<int>.generate(x.length).every((i) => jsonEquals(x[i], y[i])),
    (final Map<Object?, Object?> x, final Map<Object?, Object?> y) =>
      x.length == y.length &&
          x.keys.every((k) => y.containsKey(k) && jsonEquals(x[k], y[k])),
    _ => a == b,
  };
}

/// A hash code consistent with [jsonEquals].
int jsonHash(Object? value) => switch (value) {
  num() when value == value.truncate() => value.toInt().hashCode,
  List() => Object.hashAll(value.map(jsonHash)),
  Map() => Object.hashAllUnordered(
    value.entries.map((e) => Object.hash(e.key, jsonHash(e.value))),
  ),
  _ => value.hashCode,
};

/// A location inside a JSON value, as defined by RFC 6901.
///
/// The root is `''`. Each token names an object key or an array index:
/// `/tiles/0/title`. Use [JsonPointer.parse] for the string form and
/// [JsonPointer.new] for tokens.
final class JsonPointer {
  /// Creates a pointer from unescaped [tokens].
  JsonPointer(Iterable<String> tokens) : tokens = List.unmodifiable(tokens);

  /// Parses the RFC 6901 string form, such as `/a/b~1c/0`.
  ///
  /// Throws [FormatException] when [pointer] is not empty and does not start
  /// with `/`.
  factory JsonPointer.parse(String pointer) {
    if (pointer.isEmpty) return root;
    if (!pointer.startsWith('/')) {
      throw FormatException('A JSON Pointer starts with "/".', pointer);
    }
    return JsonPointer(
      pointer
          .substring(1)
          .split('/')
          .map((t) => t.replaceAll('~1', '/').replaceAll('~0', '~')),
    );
  }

  /// The pointer to the whole value.
  static final JsonPointer root = JsonPointer(const []);

  /// Unescaped reference tokens, outermost first.
  final List<String> tokens;

  /// Whether this points at the whole value.
  bool get isRoot => tokens.isEmpty;

  /// The pointer one level up. The root's parent is the root.
  JsonPointer get parent =>
      isRoot ? this : JsonPointer(tokens.take(tokens.length - 1));

  /// This pointer extended by [token].
  JsonPointer operator /(Object token) => JsonPointer([...tokens, '$token']);

  @override
  bool operator ==(Object other) =>
      other is JsonPointer && jsonEquals(other.tokens, tokens);

  @override
  int get hashCode => Object.hashAll(tokens);

  /// The RFC 6901 string form.
  @override
  String toString() => tokens
      .map((t) => '/${t.replaceAll('~', '~0').replaceAll('/', '~1')}')
      .join();
}
