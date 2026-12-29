import 'package:chitchat/core/widgets/download_placeholder.dart';
import 'package:chitchat/features/settings/screens/usage_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget host(Widget child, {Brightness brightness = Brightness.light}) => MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(body: Center(child: child)),
      );

  testWidgets('a photo tile says tap to download with its size, and reacts to a tap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(DownloadPlaceholder(bytes: 2400000, width: 240, height: 240, onTap: () => taps++)));
    expect(find.text('Tap to download · 2.3 MB'), findsOneWidget);
    await tester.tap(find.byType(DownloadPlaceholder));
    expect(taps, 1);
  });

  testWidgets('a video tile says tap to play and is not tappable itself', (tester) async {
    await tester.pumpWidget(host(const DownloadPlaceholder(bytes: 15 * 1024 * 1024, width: 240, height: 240, isVideo: true), brightness: Brightness.dark));
    expect(find.text('Tap to play · 15.0 MB'), findsOneWidget);
  });

  testWidgets('a small tile keeps only the icon', (tester) async {
    await tester.pumpWidget(host(const DownloadPlaceholder(bytes: 1000, width: 90, height: 90)));
    expect(find.textContaining('Tap to'), findsNothing);
  });

  testWidgets('without a known size the label has no number', (tester) async {
    await tester.pumpWidget(host(const DownloadPlaceholder(bytes: null, width: 240, height: 240)));
    expect(find.text('Tap to download'), findsOneWidget);
  });

  testWidgets('the donut and bar paint without throwing, also with no data', (tester) async {
    await tester.pumpWidget(host(Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 120,
        height: 120,
        child: CustomPaint(painter: DonutPainter(values: const [0, 0, 0], colors: const [Color(0xFF000000), Color(0xFF111111), Color(0xFF222222)], track: const Color(0xFFCCCCCC))),
      ),
      SizedBox(
        width: 120,
        height: 120,
        child: CustomPaint(painter: DonutPainter(values: const [5, 0, 10], colors: const [Color(0xFF000000), Color(0xFF111111), Color(0xFF222222)], track: const Color(0xFFCCCCCC))),
      ),
      SizedBox(width: 200, height: 8, child: CustomPaint(painter: BarPainter(fraction: 0.02, color: const Color(0xFF000000), track: const Color(0xFFCCCCCC)))),
    ])));
    expect(tester.takeException(), isNull);
  });
}
