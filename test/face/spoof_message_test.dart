import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/face/view/face_check_screen.dart';

void main() {
  test('the spoof error carries the score so it can be tuned', () {
    expect(spoofMessage('looks like a photo', 0.423), 'looks like a photo (42%)');
  });

  test('no score, no number', () {
    expect(spoofMessage('looks like a photo', null), 'looks like a photo');
  });
}
