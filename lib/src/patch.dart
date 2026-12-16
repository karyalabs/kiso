import 'package:kiso/src/json.dart';
import 'package:kiso/src/result.dart';

/// An ordered list of [ops] made against [baseRevision]. It applies all or
/// nothing.
///
/// [Op] is [TreeOp] for id-addressed trees or [ValueOp] for JSON values.
/// Applied, a patch produces revision `baseRevision + 1`, so the revision
/// after is not carried separately.
final class Patch<Op> {
  /// Creates a patch.
  Patch({required this.baseRevision, required Iterable<Op> ops})
    : ops = List.unmodifiable(ops) {
    if (baseRevision < 0) {
      throw ArgumentError.value(baseRevision, 'baseRevision', 'Negative.');
    }
  }

  /// Decodes `{"baseRevision": 3, "ops": [...]}` strictly, using [decodeOp]
  /// for each operation.
  ///
  /// Throws [DecodeException] when the shape is wrong or [decodeOp] throws
  /// one.
  static Patch<Op> fromJson<Op>(
    Object? json,
    Op Function(Object? json) decodeOp,
  ) {
    if (json is! Map ||
        json.keys.any((k) => k != 'baseRevision' && k != 'ops')) {
      throw DecodeException('Expected {baseRevision, ops}.', source: json);
    }
    final base = json['baseRevision'];
    final ops = json['ops'];
    if (base is! int || base < 0) {
      throw DecodeException(
        'Expected a non-negative integer.',
        path: '/baseRevision',
        source: json,
      );
    }
    if (ops is! List) {
      throw DecodeException('Expected a list.', path: '/ops', source: json);
    }
    final decoded = <Op>[];
    for (var i = 0; i < ops.length; i++) {
      try {
        decoded.add(decodeOp(ops[i]));
      } on DecodeException catch (e) {
        throw DecodeException(
          e.message,
          code: e.code,
          path: '/ops/$i${e.path}',
          source: json,
        );
      }
    }
    return Patch(baseRevision: base, ops: decoded);
  }

  /// The revision the producer saw.
  final int baseRevision;

  /// Operations, applied in order.
  final List<Op> ops;

  /// The revision after this patch applies.
  int get revision => baseRevision + 1;

  /// The JSON form, using [encodeOp] for each operation.
  JsonMap toJson(Object? Function(Op op) encodeOp) => {
    'baseRevision': baseRevision,
    'ops': [for (final op in ops) encodeOp(op)],
  };
}
