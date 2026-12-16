import 'package:kiso/src/id.dart';
import 'package:kiso/src/json.dart';
import 'package:kiso/src/result.dart';

/// How tree patches read and rebuild a host's immutable nodes, and the
/// entry point that applies them.
///
/// The host owns the node type; kiso only needs three functions:
///
/// ```dart
/// final access = TreeAccess<Block>(
///   id: (block) => block.id,
///   children: (block) => block.children,
///   withChildren: (block, children) =>
///       block is Container ? block.copyWith(children: children) : null,
/// );
/// final result = access.apply(blocks, patch.ops);
/// ```
final class TreeAccess<N> {
  /// Creates tree access from three functions.
  const TreeAccess({
    required this.id,
    required this.children,
    required this.withChildren,
  });

  /// The node's stable id.
  final String Function(N node) id;

  /// The node's children in order; empty for a leaf.
  final List<N> Function(N node) children;

  /// A copy of the node with new [children], or `null` when the node cannot
  /// hold them (a leaf, or children of the wrong kind). A `null` rejects the
  /// patch as [ResultCode.invalid].
  final N? Function(N node, List<N> children) withChildren;

  /// Applies [ops] in order to the forest [roots], all or nothing.
  ///
  /// Returns [Result.changed] with the new roots, or [Result.unchanged] when
  /// [ops] is empty. Rejects with [ResultCode.unknown] when an op names an id
  /// that is not in the tree, and with [ResultCode.invalid] when the result
  /// would repeat an id, a node would move into itself, or [withChildren]
  /// refuses the new children. [roots] is never modified.
  Result<List<N>> apply(List<N> roots, Iterable<TreeOp<N>> ops) {
    final tree = _Tree(this);
    var current = roots;
    var applied = 0;
    try {
      for (final op in ops) {
        current = tree.apply(current, op);
        applied++;
      }
      tree.checkUnique(current);
    } on _Rejection catch (r) {
      return Result.rejected(r.code, r.message);
    }
    if (applied == 0) return Result.unchanged(roots);
    return Result.changed(List.unmodifiable(current));
  }
}

/// Where inserted or moved nodes go, named by ids rather than positions.
final class Place {
  /// Directly before the node [id], among its siblings.
  Place.before(String id) : this._(_PlaceKind.before, checkId(id));

  /// Directly after the node [id], among its siblings.
  Place.after(String id) : this._(_PlaceKind.after, checkId(id));

  /// First among the children of [of], or of the root when [of] is `null`.
  Place.start({String? of}) : this._(_PlaceKind.start, _parent(of));

  /// Last among the children of [of], or of the root when [of] is `null`.
  Place.end({String? of}) : this._(_PlaceKind.end, _parent(of));

  const Place._(this._kind, this.id);

  /// Decodes `{"before": id}`, `{"after": id}`, `{"start": parent}` or
  /// `{"end": parent}`, where `parent` is an id or `null` for the root.
  ///
  /// Throws [DecodeException] for anything else.
  factory Place.fromJson(Object? json) {
    if (json is Map && json.length == 1) {
      final MapEntry(:key, :value) = json.entries.single;
      final kind = _PlaceKind.values.where((k) => k.name == key).firstOrNull;
      final sibling = kind == _PlaceKind.before || kind == _PlaceKind.after;
      if (kind != null &&
          (value is String && value.trim().isNotEmpty ||
              value == null && !sibling)) {
        return Place._(kind, value as String?);
      }
    }
    throw DecodeException('Expected a place.', source: json);
  }

  static String? _parent(String? of) => of == null ? null : checkId(of, 'of');

  final _PlaceKind _kind;

  /// The sibling for before and after; the parent (or `null` for the root)
  /// for start and end.
  final String? id;

  /// The JSON form.
  JsonMap toJson() => {_kind.name: id};

  @override
  bool operator ==(Object other) =>
      other is Place && other._kind == _kind && other.id == id;

  @override
  int get hashCode => Object.hash(_kind, id);

  @override
  String toString() => 'Place.${_kind.name}($id)';
}

enum _PlaceKind { before, after, start, end }

/// One change to an id-addressed tree. Apply a list of them with
/// [TreeAccess.apply].
///
/// | Dart | JSON |
/// | --- | --- |
/// | `TreeOp.replace('a', node)` | `{"op": "replace", "id": "a", "node": …}` |
/// | `TreeOp.insert([n], at: Place.end(of: 'a'))` | `{"op": "insert", "nodes": […], "at": {"end": "a"}}` |
/// | `TreeOp.remove('a')` | `{"op": "remove", "id": "a"}` |
/// | `TreeOp.move('a', to: Place.after('b'))` | `{"op": "move", "id": "a", "to": {"after": "b"}}` |
sealed class TreeOp<N> {
  const TreeOp();

  /// Replaces the node [id], subtree and all, with [node].
  factory TreeOp.replace(String id, N node) = ReplaceOp<N>;

  /// Inserts [nodes] in order at [at].
  factory TreeOp.insert(List<N> nodes, {required Place at}) = InsertOp<N>;

  /// Removes the node [id] and its subtree.
  factory TreeOp.remove(String id) = RemoveOp<N>;

  /// Moves the node [id], with its subtree, to [to].
  factory TreeOp.move(String id, {required Place to}) = MoveOp<N>;

  /// Decodes one operation strictly, using [decodeNode] for node payloads.
  static TreeOp<N> fromJson<N>(Object? json, N Function(Object? json) node) {
    if (json is! Map) throw DecodeException('Expected an op.', source: json);
    Never bad(String path) =>
        throw DecodeException('Invalid op.', path: path, source: json);
    String id() {
      final id = json['id'];
      return id is String && id.trim().isNotEmpty ? id : bad('/id');
    }

    void only(Set<String> keys) {
      for (final key in json.keys) {
        if (!keys.contains(key)) bad('/$key');
      }
    }

    switch (json['op']) {
      case 'replace':
        only({'op', 'id', 'node'});
        return ReplaceOp(id(), node(json['node']));
      case 'insert':
        only({'op', 'nodes', 'at'});
        final nodes = json['nodes'];
        if (nodes is! List) bad('/nodes');
        return InsertOp([
          for (final n in nodes) node(n),
        ], at: _place(json, 'at'));
      case 'remove':
        only({'op', 'id'});
        return RemoveOp(id());
      case 'move':
        only({'op', 'id', 'to'});
        return MoveOp(id(), to: _place(json, 'to'));
    }
    bad('/op');
  }

  /// The JSON form, using [encodeNode] for node payloads.
  JsonMap toJson(Object? Function(N node) encodeNode);
}

Place _place(Map<Object?, Object?> json, String key) {
  try {
    return Place.fromJson(json[key]);
  } on DecodeException {
    throw DecodeException('Expected a place.', path: '/$key', source: json);
  }
}

/// See [TreeOp.replace].
final class ReplaceOp<N> extends TreeOp<N> {
  /// See [TreeOp.replace].
  ReplaceOp(String id, this.node) : id = checkId(id);

  /// The node to replace.
  final String id;

  /// Its replacement.
  final N node;

  @override
  JsonMap toJson(Object? Function(N node) encodeNode) => {
    'op': 'replace',
    'id': id,
    'node': encodeNode(node),
  };
}

/// See [TreeOp.insert].
final class InsertOp<N> extends TreeOp<N> {
  /// See [TreeOp.insert].
  InsertOp(List<N> nodes, {required this.at})
    : nodes = List.unmodifiable(nodes);

  /// The nodes to insert, in order.
  final List<N> nodes;

  /// Where they go.
  final Place at;

  @override
  JsonMap toJson(Object? Function(N node) encodeNode) => {
    'op': 'insert',
    'nodes': [for (final n in nodes) encodeNode(n)],
    'at': at.toJson(),
  };
}

/// See [TreeOp.remove].
final class RemoveOp<N> extends TreeOp<N> {
  /// See [TreeOp.remove].
  RemoveOp(String id) : id = checkId(id);

  /// The node to remove.
  final String id;

  @override
  JsonMap toJson(Object? Function(N node) encodeNode) => {
    'op': 'remove',
    'id': id,
  };
}

/// See [TreeOp.move].
final class MoveOp<N> extends TreeOp<N> {
  /// See [TreeOp.move].
  MoveOp(String id, {required this.to}) : id = checkId(id);

  /// The node to move.
  final String id;

  /// Where it goes.
  final Place to;

  @override
  JsonMap toJson(Object? Function(N node) encodeNode) => {
    'op': 'move',
    'id': id,
    'to': to.toJson(),
  };
}

final class _Rejection implements Exception {
  _Rejection(this.code, this.message);
  final ResultCode code;
  final String message;
}

Never _unknown(String id) => throw _Rejection(ResultCode.unknown, 'No "$id".');

final class _Tree<N> {
  _Tree(this.access);

  final TreeAccess<N> access;

  List<N> apply(List<N> roots, TreeOp<N> op) => switch (op) {
    ReplaceOp(:final id, :final node) => _editSiblings(
      roots,
      id,
      (list, i) => list[i] = node,
    ),
    RemoveOp(:final id) => _editSiblings(
      roots,
      id,
      (list, i) => list.removeAt(i),
    ),
    InsertOp(:final nodes, :final at) => _insert(roots, nodes, at),
    MoveOp(:final id, :final to) => _move(roots, id, to),
  };

  List<N> _move(List<N> roots, String id, Place to) {
    late final N moved;
    final without = _editSiblings(
      roots,
      id,
      (list, i) => moved = list.removeAt(i),
    );
    if (to.id != null && (to.id == id || _contains([moved], to.id!))) {
      throw _Rejection(ResultCode.invalid, 'Cannot move "$id" into itself.');
    }
    return _insert(without, [moved], to);
  }

  List<N> _insert(List<N> roots, List<N> nodes, Place at) {
    final target = at.id;
    switch (at._kind) {
      case _PlaceKind.before || _PlaceKind.after:
        final offset = at._kind == _PlaceKind.after ? 1 : 0;
        return _editSiblings(
          roots,
          target!,
          (list, i) => list.insertAll(i + offset, nodes),
        );
      case _PlaceKind.start || _PlaceKind.end:
        List<N> put(List<N> list) =>
            [...list]
              ..insertAll(at._kind == _PlaceKind.end ? list.length : 0, nodes);
        if (target == null) return put(roots);
        return _editSiblings(
          roots,
          target,
          (list, i) =>
              list[i] = _rebuild(list[i], put(access.children(list[i]))),
        );
    }
  }

  N _rebuild(N node, List<N> children) =>
      access.withChildren(node, List.unmodifiable(children)) ??
      (throw _Rejection(
        ResultCode.invalid,
        '"${access.id(node)}" cannot hold these children.',
      ));

  /// Copies the path to the sibling list holding [id] and runs [edit] on the
  /// copy with the node's index.
  List<N> _editSiblings(
    List<N> roots,
    String id,
    void Function(List<N> list, int index) edit,
  ) => _find(roots, id, edit) ?? _unknown(id);

  List<N>? _find(
    List<N> list,
    String id,
    void Function(List<N> list, int index) edit,
  ) {
    for (var i = 0; i < list.length; i++) {
      if (access.id(list[i]) == id) {
        final copy = [...list];
        edit(copy, i);
        return copy;
      }
    }
    for (var i = 0; i < list.length; i++) {
      final children = access.children(list[i]);
      if (children.isEmpty) continue;
      final edited = _find(children, id, edit);
      if (edited != null) {
        return [...list]..[i] = _rebuild(list[i], edited);
      }
    }
    return null;
  }

  bool _contains(List<N> list, String id) =>
      list.any((n) => access.id(n) == id || _contains(access.children(n), id));

  void checkUnique(List<N> roots) {
    final seen = <String>{};
    void visit(List<N> list) {
      for (final node in list) {
        final id = access.id(node);
        if (!seen.add(id)) {
          throw _Rejection(ResultCode.invalid, 'Duplicate id "$id".');
        }
        visit(access.children(node));
      }
    }

    visit(roots);
  }
}
