import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/width_selector_bar.dart';

/// The width menu's steps.
void main() {
  test('0.3 mm and the default widths are steps', () {
    for (final w in [0.3, 0.4, 1.2, 4.0]) {
      expect(strokeWidthSteps, contains(w));
    }
  });

  test('steps go up and a width snaps to the closest one', () {
    for (var i = 1; i < strokeWidthSteps.length; i++) {
      expect(strokeWidthSteps[i], greaterThan(strokeWidthSteps[i - 1]));
    }
    expect(strokeWidthSteps[nearestStrokeWidthStep(0.31)], 0.3);
    expect(strokeWidthSteps[nearestStrokeWidthStep(0.0)], strokeWidthSteps.first);
    expect(strokeWidthSteps[nearestStrokeWidthStep(99)], strokeWidthSteps.last);
  });

  test('widths are shown in mm without trailing zeros', () {
    expect(formatStrokeWidth(0.3), '0.3 mm');
    expect(formatStrokeWidth(0.15), '0.15 mm');
    expect(formatStrokeWidth(1.0), '1 mm');
    expect(formatStrokeWidth(10.0), '10 mm');
  });
}
