import 'package:kiso/src/json.dart';
import 'package:kiso/src/result.dart';

/// The three value patch operations: a strict subset of RFC 6902.
enum ValueOpKind {
  /// Sets an object key, inserts into a list at an index, or appends with
  /// the index `-`.
  add,

  /// Replaces a value that exists.
  replace,

  /// Removes a value that exists.
  remove,
}

/// One change to a JSON value, addressed by JSON Pointer. Apply a list of
/// them with [applyValueOps]; compute one with [diffJson].
///
/// ```dart
/// ValueOp.replace('/title', 'Weather')
/// ValueOp.add('/tags/-', 'new')
/// ValueOp.remove('/draft')
/// ```
final class ValueOp {
  /// Adds [value] at [path].
  ValueOp.add(String path, Object? value)
    : this._(ValueOpKind.add, path, value);

  /// Replaces the value at [path] with [value].
  ValueOp.replace(String path, Object? value)
    : this._(ValueOpKind.replace, path, value);

  /// Removes the value at [path].
  ValueOp.remove(String path) : this._(ValueOpKind.remove, path, null);

  ValueOp._(this.kind, String path, this.value)
    : path = JsonPointer.parse(path) {
    if (!isJson(value)) {
      throw ArgumentError.value(value, 'value', 'Must be plain JSON.');
    }
  }

  /// Decodes `{"op": "add", "path": "/a", "value": 1}` strictly.
  ///
  /// Throws [DecodeException] when the shape is wrong.
  factory ValueOp.fromJson(Object? json) {
    Never bad(String path) =>
        throw DecodeException('Invalid op.', path: path, source: json);
    if (json is! Map) bad('');
    final kind = ValueOpKind.values
        .where((k) => k.name == json['op'])
        .firstOrNull;
    if (kind == null) bad('/op');
    final hasValue = kind != ValueOpKind.remove;
    for (final key in json.keys) {
      if (key != 'op' && key != 'path' && !(hasValue && key == 'value')) {
        bad('/$key');
      }
    }
    final path = json['path'];
    if (path is! String || path.isNotEmpty && !path.startsWith('/')) {
      bad('/path');
    }
    if (hasValue && (!json.containsKey('value') || !isJson(json['value']))) {
      bad('/value');
    }
    return ValueOp._(kind, path, json['value']);
  }

  /// What the op does.
  final ValueOpKind kind;

  /// Where it applies.
  final JsonPointer path;

  /// The new value for [ValueOpKind.add] and [ValueOpKind.replace].
  final Object? value;

  /// The RFC 6902 JSON form.
  JsonMap toJson() => {
    'op': kind.name,
    'path': '$path',
    if (kind != ValueOpKind.remove) 'value': value,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueOp &&
      other.kind == kind &&
      other.path == path &&
      jsonEquals(other.value, value);

  @override
  int get hashCode => Object.hash(kind, path, jsonHash(value));

  @override
  String toString() =>
      'ValueOp.${kind.name}($path'
      '${kind == ValueOpKind.remove ? '' : ', $value'})';
}

/// Applies [ops] in order to the JSON [value], all or nothing.
///
/// Returns [Result.changed] with the new value, [Result.unchanged] when the
/// value ends up equal to [value], or [ResultCode.invalid] when a path does
/// not resolve or an op cannot apply there. [value] is never modified.
Result<Object?> applyValueOps(Object? value, Iterable<ValueOp> ops) {
  var current = value;
  for (final op in ops) {
    final next = _apply(current, op.path.tokens, op);
    if (next is _Failure) {
      return Result.rejected(ResultCode.invalid, '${next.why} at ${op.path}.');
    }
    current = next;
  }
  return jsonEquals(current, value)
      ? Result.unchanged(value)
      : Result.changed(current);
}

final class _Failure {
  const _Failure(this.why);
  final String why;
}

Object? _apply(Object? target, List<String> tokens, ValueOp op) {
  if (tokens.isEmpty) {
    return op.kind == ValueOpKind.remove
        ? const _Failure('Cannot remove the root')
        : op.value;
  }
  final token = tokens.first;
  final rest = tokens.sublist(1);
  final last = rest.isEmpty;
  switch (target) {
    case Map():
      final exists = target.containsKey(token);
      if (!last) {
        if (!exists) return const _Failure('No such key');
        final child = _apply(target[token], rest, op);
        return child is _Failure ? child : ({...target}..[token] = child);
      }
      if (op.kind != ValueOpKind.add && !exists) {
        return const _Failure('No such key');
      }
      final copy = {...target};
      if (op.kind == ValueOpKind.remove) {
        copy.remove(token);
      } else {
        copy[token] = op.value;
      }
      return copy;
    case List():
      final append = token == '-' && last && op.kind == ValueOpKind.add;
      final index = append ? target.length : _index(token);
      final limit = last && op.kind == ValueOpKind.add
          ? target.length
          : target.length - 1;
      if (index == null || index > limit) return const _Failure('Bad index');
      final copy = [...target];
      if (!last) {
        final child = _apply(target[index], rest, op);
        return child is _Failure ? child : (copy..[index] = child);
      }
      switch (op.kind) {
        case ValueOpKind.add:
          copy.insert(index, op.value);
        case ValueOpKind.replace:
          copy[index] = op.value;
        case ValueOpKind.remove:
          copy.removeAt(index);
      }
      return copy;
    default:
      return const _Failure('Not a container');
  }
}

final _indexPattern = RegExp(r'^(0|[1-9][0-9]*)$');

int? _index(String token) =>
    _indexPattern.hasMatch(token) ? int.parse(token) : null;

/// The ops that turn [previous] into [next], in apply order.
///
/// Maps diff key by key. Lists of equal length diff item by item; a list
/// that only grew at the end gets one `add` per new item; a list that only
/// shrank at the end gets one `remove` per dropped item, last first. Any
/// other list change replaces the whole list. Streamed structured output
/// uses this to send small patches as a value grows.
List<ValueOp> diffJson(Object? previous, Object? next) {
  final ops = <ValueOp>[];
  _diff(previous, next, JsonPointer.root, ops);
  return List.unmodifiable(ops);
}

void _diff(Object? a, Object? b, JsonPointer at, List<ValueOp> ops) {
  if (jsonEquals(a, b)) return;
  switch ((a, b)) {
    case (final Map<Object?, Object?> a, final Map<Object?, Object?> b):
      for (final key in a.keys.cast<String>()) {
        if (!b.containsKey(key)) ops.add(ValueOp.remove('${at / key}'));
      }
      for (final key in b.keys.cast<String>()) {
        if (a.containsKey(key)) {
          _diff(a[key], b[key], at / key, ops);
        } else {
          ops.add(ValueOp.add('${at / key}', b[key]));
        }
      }
    case (final List<Object?> a, final List<Object?> b)
        when a.length == b.length:
      for (var i = 0; i < a.length; i++) {
        _diff(a[i], b[i], at / i, ops);
      }
    case (final List<Object?> a, final List<Object?> b) when _startsWith(b, a):
      for (var i = a.length; i < b.length; i++) {
        ops.add(ValueOp.add('${at / i}', b[i]));
      }
    case (final List<Object?> a, final List<Object?> b) when _startsWith(a, b):
      for (var i = a.length - 1; i >= b.length; i--) {
        ops.add(ValueOp.remove('${at / i}'));
      }
    default:
      ops.add(ValueOp.replace('$at', b));
  }
}

bool _startsWith(List<Object?> list, List<Object?> prefix) {
  if (prefix.length > list.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (!jsonEquals(list[i], prefix[i])) return false;
  }
  return true;
}
