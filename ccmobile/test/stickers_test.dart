import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/widgets/voice_note.dart';
import 'package:chitchat/features/stickers/domain/sticker.dart';

void main() {
  group('Sticker', () {
    test('message map round trip keeps the play window', () {
      const s = Sticker(id: 'a1', path: 'stickers/u1/a1.mp4', isVideo: true, width: 480, height: 480, startMs: 1000, endMs: 6000);
      final back = Sticker.fromMessageMap(s.toMessageMap())!;
      expect(back.path, 'stickers/u1/a1.mp4');
      expect(back.isVideo, isTrue);
      expect(back.windowStart, const Duration(seconds: 1));
      expect(back.windowEnd, const Duration(seconds: 6));
      expect(back.id, 'a1');
    });

    test('an image sticker has no window and the keys the rules allow', () {
      const s = Sticker(id: 'b2', path: 'stickers/u1/b2.png', isVideo: false);
      final m = s.toMessageMap();
      expect(m.keys.toSet(), {'path', 'kind', 'w', 'h'});
      expect(Sticker.fromMessageMap(m)!.windowStart, isNull);
    });

    test('a map without a path is not a sticker', () {
      expect(Sticker.fromMessageMap(null), isNull);
      expect(Sticker.fromMessageMap({'kind': 'image'}), isNull);
    });

    test('a sticker message is read from Firestore data', () {
      final m = ChatMessage.fromMap('c1', 'm1', {
        'senderId': 'u1',
        'type': 'sticker',
        'sticker': {'path': 'stickers/u1/a.png', 'kind': 'image', 'w': 512, 'h': 512},
      });
      expect(m.type, MessageType.sticker);
      expect(Sticker.fromMessageMap(m.sticker)!.path, 'stickers/u1/a.png');
    });
  });

  group('MediaInfo.isAudioFile', () {
    test('by mime type or by extension', () {
      expect(const MediaInfo(path: 'p/a.bin', mimeType: 'audio/mpeg').isAudioFile, isTrue);
      expect(const MediaInfo(path: 'p/x', fileName: 'Song.M4A').isAudioFile, isTrue);
      expect(const MediaInfo(path: 'p/x', fileName: 'cv.pdf', mimeType: 'application/pdf').isAudioFile, isFalse);
    });
  });

  testWidgets('AudioLinePainter paints without a waveform', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 200,
          height: 26,
          child: CustomPaint(painter: AudioLinePainter(0.4, Colors.blue, rest: Colors.grey)),
        ),
      ),
    );
    expect(find.byType(CustomPaint), findsWidgets);
    expect(AudioLinePainter(0.4, Colors.blue, rest: Colors.grey).shouldRepaint(AudioLinePainter(0.5, Colors.blue, rest: Colors.grey)), isTrue);
  });
}
