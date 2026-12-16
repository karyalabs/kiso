# RFC 0001 · Shared conventions

**Accepted** · applies to kiso, kata, tagflow, seisei and Canvas

Four packages and one app share six conventions. kiso holds the few types
the conventions need, so each package uses them instead of writing its own
copy. kiso holds JSON values, schemas, envelopes, revisions, result codes
and patches, and nothing else. It has no dependencies and does not use
Flutter.

A package that adds a type to kiso has to show that at least two packages
need it. Everything else stays in the package that owns it.

## 1. Ids

- An id is a nonblank string. It is unique within its owner (a collection,
  a document, a board) and opaque to everyone else. Never read meaning out
  of an id.
- An id stays the same through reordering, edits and a round trip through
  JSON. A patch, a grant or a widget key that points at an id keeps pointing
  at the same thing.
- The owner creates new ids with `newId()`. It returns a 26-character ULID:
  48 bits of time and 80 random bits, so ids sort by creation time and two
  devices never collide. The time inside is not part of the contract.
- A blank id is a programmer error. `checkId` throws `ArgumentError`.
- A type id names a kind of thing. It has at least two lowercase segments,
  owner first, and can be pinned to a major version: `tagflow.paragraph`,
  `canvas.github.repo@1`. `TypeId` parses and compares them. A reader that
  does not know a type id treats the thing as unsupported. It never guesses
  from a similar name.

## 2. Versioned JSON

Everything that is saved or sent goes in one envelope:

```json
{ "format": "canvas.board", "version": 1, "revision": 42, "body": {} }
```

- `format` says what the body is. `version` is the format's major version,
  starting at 1. `revision` is present only on live state. No other fields
  are allowed.
- Values are plain JSON only: `null`, `bool`, finite numbers, strings, lists
  and maps with string keys (`isJson`). Maps compare by their keys, not by
  key order, and `1` equals `1.0` (`jsonEquals`).
- `JsonFormat<T>` is the codec for one format. It encodes at the current
  version. Decoding is strict: a wrong format or an unknown field fails with
  `invalid`, and a version outside the readable range fails with
  `unsupported_version`. Both throw a `DecodeException` with a JSON Pointer
  to the failing value.
- Stored formats are read by migrating forward, one version at a time.
  `migrations[n]` turns an `n` body into an `n + 1` body, and the chain must
  have no gaps. Each package tests its migrations against real saved files.
- `Schema` describes the shape of a body, an agent request or model output.
  It reports every failure, each with a stable dotted code and a pointer
  (`/author/name: string.pattern`). Objects reject unknown fields unless they
  allow them, so a boundary fails closed. `toJsonSchema()` exports the same
  schema for model providers.

## 3. Revisions and updates

- Every live object has an integer revision. One accepted change advances it
  exactly once. A rejected or no-op change leaves it alone.
- Every update request carries the revision it was based on. A mismatch
  returns `stale` and changes nothing. The caller reads again and decides.
- `Revisioned<T>` enforces both rules for any value. Calling `update` from
  inside an update throws `StateError`.
- There are two patch shapes. Both apply all or nothing and never modify
  their input.
  - **Tree patches** address nodes by id: `replace`, `insert`, `remove` and
    `move`. An insert or move names its place by id, too: `before` or
    `after` a sibling, or at the `start` or `end` of a parent's children
    (or of the root). This covers the design's `append` (`end`) and
    `insert before/after` with one op. kiso does not own the node type. The
    host passes three functions in `TreeAccess<N>`: an id, the children, and
    a copy with new children. The last one returns `null` to refuse children
    the node cannot hold. Tagflow documents and Canvas boards use tree
    patches.
  - **Value patches** address JSON by JSON Pointer: `add`, `replace` and
    `remove`, a strict subset of RFC 6902. `diffJson` produces them from two
    values. Streamed structured output and tile config edits use them.
- A `Patch` carries `baseRevision` and an ordered list of ops. The revision
  after it applies is always `baseRevision + 1`, so the patch does not carry
  it.

```dart
final result = board.update(
  patch.baseRevision,
  (tiles) => tileTree.apply(tiles, patch.ops),
);
```

## 4. Results and errors

- An expected outcome is a value. Anything a caller should handle comes
  back as a `Result` with a `ResultCode`, and every package uses the same
  codes:

| Code | Meaning |
| --- | --- |
| `changed` | Accepted. State changed once. |
| `unchanged` | Accepted. State already matched. |
| `denied` | The caller may not see or change the target. |
| `disabled` | The target is allowed but disabled right now. |
| `unknown` | No target has that id. |
| `stale` | Based on an older revision. Read again. |
| `expired` | The grant or session ran out of time. |
| `revoked` | The grant or session was closed. |
| `wrong_session` | The request belongs to another session. Discard it. |
| `invalid` | Wrong shape, type or value. |
| `unsupported_version` | A format version this reader does not know. |
| `unavailable` | The capability or resource is not available here. |

  `wrong_session` is not in the design doc's list. Kata's selection
  sessions need it: a request for another session is neither denied nor
  stale. Kata's `invalid_request` becomes `invalid`.
- Programmer errors throw. A blank id, a negative revision or an update from
  inside an update throws `ArgumentError` or `StateError`. They never come
  back as a result code.
- Decoding at a trust boundary throws a `DecodeException` whose `code` is
  `invalid` or `unsupported_version`. A host that answers a caller turns it
  into `Result.rejected(e.code, e.message)`.
- External failures are each package's own typed exceptions, with a code, a
  message and the source. Seisei's provider errors are the model.

## 5. Trust boundaries

Every API says which zone it serves.

| Zone | Who | What it may do |
| --- | --- | --- |
| App | Code the developer ships | Everything |
| Data | Documents, model output, network responses, saved boards | Nothing on its own. Decoded, validated, rendered. Never executed. |
| Caller | Agents, remote producers, automations | Only what a grant allows: ids to see, a subset to change, a lifetime |

- Data and caller payloads are decoded strictly with a `JsonFormat` or a
  `Schema` and fail closed.
- Credentials never enter a data or caller payload. The full event stream
  never leaves app code.
- Grants live in the package that owns the state (kata for interaction).
  kiso supplies only the result codes they return.

## 6. Lifecycle and naming

- Whoever creates a controller, document session or run disposes of it. A
  widget that takes one never disposes of it. There are no global singletons
  and no service locators.
- Flutter widgets carry the package prefix (`KataList`, `TagflowView`). Pure
  Dart types have no prefix unless the name collides with a Dart or Flutter
  SDK name.
- Each package has one main import. Advanced or diagnostic APIs go in a
  second library, so the main import stays small.
- Wire names are snake_case for codes (`unsupported_version`), camelCase for
  JSON fields (`baseRevision`), and dotted lowercase for type ids.

## Testing

Tests cover behavior and contracts, not lines. One test per rule above is
usually enough. A package proves it follows these conventions with its own
fixtures (saved files, recorded requests) rather than by repeating kiso's
tests.
