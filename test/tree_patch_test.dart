import 'package:kiso/kiso.dart';
import 'package:test/test.dart';

class Node {
  const Node(this.id, this.children);
  final String id;
  final List<Node> children;
}

Node n(String id, [List<Node> children = const []]) => Node(id, children);

final access = TreeAccess<Node>(
  id: (node) => node.id,
  children: (node) => node.children,
  withChildren: (node, children) =>
      node.id.startsWith('leaf') ? null : n(node.id, children),
);

String show(List<Node> nodes) => nodes
    .map((x) => x.children.isEmpty ? x.id : '${x.id}(${show(x.children)})')
    .join(' ');

void main() {
  final tree = [
    n('a', [n('a1'), n('a2')]),
    n('b'),
  ];

  test('should apply ops in order to nested nodes', () {
    final result = access.apply(tree, [
      TreeOp.insert([n('c')], at: Place.end()),
      TreeOp.insert([n('a0')], at: Place.start(of: 'a')),
      TreeOp.move('b', to: Place.after('a1')),
      TreeOp.replace('a2', n('a2', [n('x')])),
      TreeOp.remove('c'),
    ]);
    expect(result.code, ResultCode.changed);
    expect(show(result.value!), 'a(a0 a1 b a2(x))');
    expect(show(tree), 'a(a1 a2) b');
  });

  test(
    'should reject unknown ids, cycles, duplicates and refused children',
    () {
      ResultCode code(TreeOp<Node> op) => access.apply(tree, [op]).code;
      expect(code(TreeOp<Node>.remove('zz')), ResultCode.unknown);
      expect(
        code(TreeOp<Node>.move('a', to: Place.end(of: 'a1'))),
        ResultCode.invalid,
      );
      expect(
        code(TreeOp.insert([n('b')], at: Place.end())),
        ResultCode.invalid,
      );
      final leafy = [n('leaf')];
      expect(
        access.apply(leafy, [
          TreeOp.insert([n('x')], at: Place.end(of: 'leaf')),
        ]).code,
        ResultCode.invalid,
      );
    },
  );

  test('should round-trip a patch through JSON', () {
    final patch = Patch(
      baseRevision: 2,
      ops: [
        TreeOp<Node>.insert([n('c')], at: Place.end()),
        TreeOp<Node>.move('b', to: Place.before('a')),
      ],
    );
    Object? encode(TreeOp<Node> op) => op.toJson((node) => node.id);
    final json = patch.toJson(encode);
    final decoded = Patch.fromJson(
      json,
      (op) => TreeOp.fromJson(op, (id) => n(id! as String)),
    );
    expect(decoded.toJson(encode), json);
    expect(json['ops'], [
      {
        'op': 'insert',
        'nodes': ['c'],
        'at': {'end': null},
      },
      {
        'op': 'move',
        'id': 'b',
        'to': {'before': 'a'},
      },
    ]);
  });
}
