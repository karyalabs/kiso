# kiso

基礎 (*kiso*, "foundation"). The few types that kata, tagflow, seisei and
Canvas share, in one small pure-Dart package with no dependencies.

kiso holds JSON values, schemas, envelopes, revisions, result codes and
patches, and nothing else. If you use one of the packages above on its own,
you get kiso as a small transitive dependency and never need to learn it.

The rules behind each type are in
[docs/0001-conventions.md](docs/0001-conventions.md).

## At a glance

```dart
import 'package:kiso/kiso.dart';

// Ids: opaque, stable, sortable.
final id = newId();                          // 01JF...
final kind = TypeId.parse('canvas.github.repo@1');

// Schemas compose, report every failure, and export JSON Schema.
final tile = Schema.object(
  required: {'title': Schema.string(), 'span': Schema.integer(minimum: 1)},
  optional: {'note': Schema.string().nullable()},
);
tile.validate({'title': 'PRs', 'span': 0}); // [/span: integer.minimum]

// Versioned envelopes with strict decoding and forward migrations.
final notes = JsonFormat<String>(
  'demo.note',
  version: 2,
  migrations: {1: (body) => {'text': body}},
  decode: (body) => (body! as JsonMap)['text']! as String,
  encode: (text) => {'text': text},
);
notes.decode({'format': 'demo.note', 'version': 1, 'body': 'hi'}).body;

// Revisions: one accepted change advances once; anything else is a result.
final title = Revisioned('Inbox');
title.update(0, (_) => Result.changed('Today')); // changed, revision 1
title.update(0, (_) => Result.changed('Later')); // stale

// Value patches: JSON Pointer, add / replace / remove, all or nothing.
applyValueOps({'tags': ['a']}, [ValueOp.add('/tags/-', 'b')]);
diffJson({'n': 1}, {'n': 2}); // [ValueOp.replace('/n', 2)]

// Tree patches: id-addressed, over the host's own node type.
final blocks = TreeAccess<Block>(
  id: (b) => b.id,
  children: (b) => b.children,
  withChildren: (b, children) => b.withChildren(children),
);
blocks.apply(document, [TreeOp.move('weather', to: Place.after('prs'))]);
```

## Development

```bash
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
```
