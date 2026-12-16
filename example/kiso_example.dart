import 'package:kiso/kiso.dart';

void main() {
  final tile = Schema.object(
    required: {'title': Schema.string(), 'span': Schema.integer(minimum: 1)},
  );
  print(tile.validate({'title': 'PRs', 'span': 0})); // [/span: integer.minimum]

  final count = Revisioned(0);
  print(count.update(0, (n) => Result.changed(n + 1))); // Result(changed)
  print(count.update(0, (n) => Result.changed(n + 1))); // Result(stale: ...)

  print(diffJson({'n': 1}, {'n': 2})); // [ValueOp.replace(/n, 2)]
}
