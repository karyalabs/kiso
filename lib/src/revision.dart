import 'package:kiso/src/result.dart';

/// A live value and its revision.
///
/// The rules every package follows: an accepted change advances [revision]
/// exactly once; a rejected or no-op change leaves it alone; a change based
/// on any other revision is [ResultCode.stale] and does nothing.
///
/// ```dart
/// final board = Revisioned(initialTiles);
/// final result = board.update(
///   patch.baseRevision,
///   (tiles) => access.apply(tiles, patch.ops),
/// );
/// ```
final class Revisioned<T> {
  /// Starts tracking [value] at [revision].
  Revisioned(T value, {int revision = 0})
    : _value = value,
      _revision = revision {
    if (revision < 0) {
      throw ArgumentError.value(revision, 'revision', 'Must not be negative.');
    }
  }

  T _value;
  int _revision;
  bool _updating = false;

  /// The current value.
  T get value => _value;

  /// The current revision.
  int get revision => _revision;

  /// Applies [change] when [base] is the current [revision].
  ///
  /// [change] gets the current value and returns its own result. A
  /// [Result.changed] stores the new value and advances [revision]; anything
  /// else leaves both alone. The returned result is [change]'s, or
  /// [ResultCode.stale] when [base] does not match.
  ///
  /// Throws [StateError] when called from inside [change].
  Result<T> update(int base, Result<T> Function(T current) change) {
    if (_updating) {
      throw StateError('Cannot update a Revisioned value during an update.');
    }
    if (base != _revision) {
      return Result.rejected(
        ResultCode.stale,
        'Based on revision $base; current is $_revision.',
      );
    }
    _updating = true;
    try {
      final result = change(_value);
      if (result.isChanged) {
        _value = result.value as T;
        _revision++;
      }
      return result;
    } finally {
      _updating = false;
    }
  }
}
