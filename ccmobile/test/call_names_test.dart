import 'package:chitchat/features/calls/screens/calls_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('group call titles: commas, & before the last person', () {
    expect(joinNames([]), 'Group call');
    expect(joinNames(['Mom']), 'Mom');
    expect(joinNames(['Mom', 'Mr E']), 'Mom & Mr E');
    expect(joinNames(['Mom', 'Mr E', '+27 82 000 0001']), 'Mom, Mr E & +27 82 000 0001');
    expect(joinNames(['A', 'B', 'C', 'D']), 'A, B, C & D');
  });
}
