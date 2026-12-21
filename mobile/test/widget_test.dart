// Flutter tests. Run:  flutter test
// (Step 5's CI pipeline runs these next to the backend tests on every push.)
import 'package:flutter_test/flutter_test.dart';
import 'package:linkup/core/format.dart';
import 'package:linkup/motion/motion.dart';

void main() {
  group('money formatting', () {
    test('Indian digit grouping', () {
      expect(rupees(12345600), '₹1,23,456');
      expect(rupees(25050), '₹250.50');
      expect(rupees(-34000), '-₹340');
    });
    test('parsing what people type', () {
      expect(parsePaise('250.5'), 25050);
      expect(parsePaise('₹1,200'), 120000);
      expect(parsePaise('abc'), isNull);
    });
  });

  group('motion tiers', () {
    test('slow phones get shorter animations, reduced motion gets none', () {
      const low = MotionSpec(MotionTier.low, 30);
      const ultra = MotionSpec(MotionTier.ultra, 120);
      const reduced = MotionSpec(MotionTier.ultra, 120, reduced: true);
      expect(low.d(1000).inMilliseconds, 600);
      expect(ultra.d(1000).inMilliseconds, 1000);
      expect(reduced.d(1000), Duration.zero);
      expect(low.confetti, isFalse);
      expect(ultra.blur, isTrue);
    });
  });
}
