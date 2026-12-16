/// The shared vocabulary for expected outcomes.
///
/// Every package reports an outcome a caller should handle with one of these
/// codes. [code] is the stable snake_case wire form.
enum ResultCode {
  /// The request was accepted and state changed once.
  changed('changed'),

  /// The request was accepted, but state already matched it.
  unchanged('unchanged'),

  /// The caller may not see or change the target.
  denied('denied'),

  /// The target exists and is allowed, but is disabled right now.
  disabled('disabled'),

  /// No target has the requested id.
  unknown('unknown'),

  /// The request was based on an older revision. Read again and decide.
  stale('stale'),

  /// The grant or session ran out of time.
  expired('expired'),

  /// The grant or session was closed.
  revoked('revoked'),

  /// The request belongs to another session. Discard it.
  wrongSession('wrong_session'),

  /// The payload has the wrong shape, type or value.
  invalid('invalid'),

  /// The payload names a format version this reader does not know.
  unsupportedVersion('unsupported_version'),

  /// The capability or resource is not available here.
  unavailable('unavailable');

  const ResultCode(this.code);

  /// The stable snake_case wire form.
  final String code;

  /// Whether the request was accepted ([changed] or [unchanged]).
  bool get isAccepted => this == changed || this == unchanged;

  /// The code whose wire form is [code], or `null` if there is none.
  static ResultCode? tryParse(String code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// The outcome of a request: a [code], and the [value] it produced when it
/// was accepted.
///
/// Expected failures are results, not exceptions. Switch on [code]:
///
/// ```dart
/// switch (result.code) {
///   case ResultCode.changed: save(result.value!);
///   case ResultCode.stale: reload();
///   default: show(result.message);
/// }
/// ```
final class Result<T> {
  /// An accepted request that changed state to [value].
  const Result.changed(T this.value)
    : code = ResultCode.changed,
      message = null;

  /// An accepted request that left state as [value].
  const Result.unchanged(T this.value)
    : code = ResultCode.unchanged,
      message = null;

  /// A rejected request.
  ///
  /// Throws [ArgumentError] when [code] is an accepted code.
  Result.rejected(this.code, [this.message]) : value = null {
    if (code.isAccepted) {
      throw ArgumentError.value(code, 'code', 'Use changed or unchanged.');
    }
  }

  /// What happened.
  final ResultCode code;

  /// The state after an accepted request; `null` when rejected.
  final T? value;

  /// A human-readable reason for a rejection, for logs and developers.
  final String? message;

  /// Whether the request was accepted.
  bool get isAccepted => code.isAccepted;

  /// Whether state changed.
  bool get isChanged => code == ResultCode.changed;

  /// The wire form: `{"code": ..., "message": ...}`.
  ///
  /// The value is left out; each package encodes its own state.
  Map<String, Object?> toJson() => {
    'code': code.code,
    if (message != null) 'message': message,
  };

  @override
  String toString() =>
      'Result(${code.code}${message == null ? '' : ': $message'})';
}

/// A payload that failed strict decoding at a trust boundary.
///
/// [code] is [ResultCode.invalid] or [ResultCode.unsupportedVersion], so a
/// host can turn it into a [Result] with `Result.rejected(e.code, e.message)`.
final class DecodeException implements Exception {
  /// Creates a decode failure.
  const DecodeException(
    this.message, {
    this.code = ResultCode.invalid,
    this.path = '',
    this.source,
  });

  /// [ResultCode.invalid] or [ResultCode.unsupportedVersion].
  final ResultCode code;

  /// This failure with [prefix] put in front of its [path], for a decoder
  /// that calls a nested decoder: `e.under('/items/3')`.
  DecodeException under(String prefix, {Object? source}) => DecodeException(
    message,
    code: code,
    path: '$prefix$path',
    source: source ?? this.source,
  );

  /// What was wrong.
  final String message;

  /// JSON Pointer to the offending value; `''` for the whole payload.
  final String path;

  /// The payload that failed, for diagnostics. Never shown to callers.
  final Object? source;

  @override
  String toString() =>
      'DecodeException(${code.code}${path.isEmpty ? '' : ' at $path'}): '
      '$message';
}
