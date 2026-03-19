import 'package:flutter_test/flutter_test.dart';
import 'package:offline_sync_demo/core/idempotency/idempotency_key_generator.dart';

void main() {
  group('IdempotencyKeyGenerator', () {
    test('generates RFC4122-looking v4 UUIDs', () {
      final gen = IdempotencyKeyGenerator();
      final key = gen.nextKey();

      // UUID v4 canonical string: 8-4-4-4-12 hex with version nibble = 4
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(key),
        isTrue,
      );
    });

    test('consecutive keys are unique (collision probability negligible)', () {
      final gen = IdempotencyKeyGenerator();
      final keys = {for (var i = 0; i < 200; i++) gen.nextKey()};
      expect(keys.length, 200);
    });
  });
}
