import 'package:chitchat/core/data_saver/data_saver.dart';
import 'package:chitchat/core/widgets/media_thumbnail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    DataSaver.instance.update(const DataSaverSettings());
    DataSaver.instance.network = NetworkKind.mobile;
  });

  Widget host(Widget child) => ProviderScope(child: MaterialApp(home: Scaffold(body: Center(child: child))));

  testWidgets('a received photo waits for a tap when photos are Wi-Fi only and this is mobile data', (tester) async {
    DataSaver.instance.update(const DataSaverSettings(photos: AutoDownload.wifi));
    DataSaver.instance.network = NetworkKind.mobile;
    await tester.pumpWidget(host(const MediaThumbnail(path: 'chats/c1/media/a.jpg', autoGate: true, sizeBytes: 2400000)));
    await tester.pump();
    expect(find.text('Tap to download · 2.3 MB'), findsOneWidget);
  });

  testWidgets('the master switch holds a photo on mobile data even if the choice allows it', (tester) async {
    DataSaver.instance.update(const DataSaverSettings(ultra: true));
    DataSaver.instance.network = NetworkKind.mobile;
    await tester.pumpWidget(host(const MediaThumbnail(path: 'chats/c1/media/b.jpg', autoGate: true, sizeBytes: 1000000)));
    await tester.pump();
    expect(find.textContaining('Tap to download'), findsOneWidget);
  });

  testWidgets('a video waits with "tap to play" under the master switch on mobile data', (tester) async {
    DataSaver.instance.update(const DataSaverSettings(ultra: true));
    DataSaver.instance.network = NetworkKind.mobile;
    await tester.pumpWidget(host(const MediaThumbnail(path: 'chats/c1/media/c.mp4', isVideo: true, autoGate: true, sizeBytes: 8000000)));
    await tester.pump();
    expect(find.textContaining('Tap to play'), findsOneWidget);
  });
}
