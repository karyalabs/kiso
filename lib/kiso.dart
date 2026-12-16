/// Shared foundation types for the Canvas stack: ids, JSON values, schemas,
/// versioned envelopes, revisions, result codes and patches.
///
/// kiso has no dependencies and no Flutter. The conventions behind each type
/// are in `docs/0001-conventions.md`.
library;

export 'src/envelope.dart' show Envelope, JsonFormat, Migration;
export 'src/id.dart' show TypeId, checkId, newId;
export 'src/json.dart'
    show JsonList, JsonMap, JsonPointer, isJson, jsonEquals, jsonHash;
export 'src/patch.dart' show Patch;
export 'src/result.dart' show DecodeException, Result, ResultCode;
export 'src/revision.dart' show Revisioned;
export 'src/schema.dart';
export 'src/tree_patch.dart';
export 'src/value_patch.dart'
    show ValueOp, ValueOpKind, applyValueOps, diffJson;
