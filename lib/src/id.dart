import 'dart:math';

const _crockford = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
final _secure = Random.secure();

/// Creates a new id: 26 characters, sortable by creation time, and random
/// enough that two devices never collide.
///
/// The format is ULID: 48 bits of milliseconds since the epoch, then 80
/// random bits, in Crockford base32. Ids are opaque; never parse the time
/// back out. Pass [now] and [random] only to make tests deterministic.
String newId({DateTime? now, Random? random}) {
  final rng = random ?? _secure;
  var time = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final chars = List.filled(26, '0');
  for (var i = 9; i >= 0; i--) {
    chars[i] = _crockford[time % 32];
    time ~/= 32;
  }
  for (var i = 10; i < 26; i++) {
    chars[i] = _crockford[rng.nextInt(32)];
  }
  return chars.join();
}

/// Returns [id] if it is a valid id, and throws [ArgumentError] if it is
/// blank.
///
/// A blank id is a programmer error, so it throws instead of returning a
/// result. [name] is the parameter name used in the error.
String checkId(String id, [String name = 'id']) {
  if (id.trim().isEmpty) {
    throw ArgumentError.value(id, name, 'An id must not be blank.');
  }
  return id;
}

final _typeIdPattern = RegExp(
  r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+(@[1-9][0-9]*)?$',
);

/// The name of a kind of thing, namespaced by its owner and optionally
/// pinned to a major version: `tagflow.paragraph`, `canvas.github.repo@1`.
///
/// A reader that does not know a type id treats the thing as unsupported. It
/// never guesses from a similar name.
final class TypeId {
  /// Creates a type id. [name] has at least two dot-separated lowercase
  /// segments; [version], when given, is at least 1.
  ///
  /// Throws [ArgumentError] when either is malformed.
  TypeId(this.name, {this.version}) {
    if (!_typeIdPattern.hasMatch(name) || name.contains('@')) {
      throw ArgumentError.value(name, 'name', 'Expected "owner.kind".');
    }
    if (version != null && version! < 1) {
      throw ArgumentError.value(version, 'version', 'Must be at least 1.');
    }
  }

  /// Parses `owner.kind` or `owner.kind@1`.
  ///
  /// Throws [FormatException] when [source] is malformed.
  factory TypeId.parse(String source) {
    final id = tryParse(source);
    if (id == null) {
      throw FormatException('Expected "owner.kind" or "owner.kind@1".', source);
    }
    return id;
  }

  /// Parses [source], or returns `null` when it is malformed.
  static TypeId? tryParse(String source) {
    if (!_typeIdPattern.hasMatch(source)) return null;
    final at = source.indexOf('@');
    if (at < 0) return TypeId(source);
    return TypeId(
      source.substring(0, at),
      version: int.parse(source.substring(at + 1)),
    );
  }

  /// The dotted name, such as `canvas.github.repo`.
  final String name;

  /// The major version, or `null` when the type id is not versioned.
  final int? version;

  /// The first segment: the package or app that owns the type.
  String get owner => name.substring(0, name.indexOf('.'));

  @override
  bool operator ==(Object other) =>
      other is TypeId && other.name == name && other.version == version;

  @override
  int get hashCode => Object.hash(name, version);

  @override
  String toString() => version == null ? name : '$name@$version';
}
