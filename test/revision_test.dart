import 'package:kiso/kiso.dart';
import 'package:test/test.dart';

void main() {
  test('should advance once per accepted change and never otherwise', () {
    final count = Revisioned(0);
    expect(
      count.update(0, (n) => Result.changed(n + 1)).code,
      ResultCode.changed,
    );
    expect(
      count.update(0, (n) => Result.changed(n + 1)).code,
      ResultCode.stale,
    );
    expect(count.update(1, Result.unchanged).code, ResultCode.unchanged);
    expect(
      count.update(1, (_) => Result.rejected(ResultCode.denied)).code,
      ResultCode.denied,
    );
    expect((count.value, count.revision), (1, 1));
  });

  test('should throw on a nested update', () {
    final value = Revisioned(0);
    expect(
      () => value.update(0, (n) => value.update(0, Result.changed)),
      throwsStateError,
    );
  });
}
