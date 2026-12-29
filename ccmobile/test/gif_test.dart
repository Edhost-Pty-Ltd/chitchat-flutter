import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/gifs/data/gif_service.dart';
import 'package:chitchat/features/gifs/domain/gif.dart';
import 'package:chitchat/features/gifs/widgets/gif_picker.dart';

Map<String, dynamic> tenor({String id = '1', String mp4 = 'https://media.tenor.com/a/clip.mp4', String tiny = 'https://media.tenor.com/a/tiny.gif'}) => {
      'id': id,
      'content_description': 'a cat',
      'media_formats': {
        'mp4': {'url': mp4, 'dims': [320, 240]},
        'tinygif': {'url': tiny, 'dims': [220, 165]},
      },
    };

void main() {
  group('Gif', () {
    test('reads a Tenor result', () {
      final g = Gif.fromTenor(tenor())!;
      expect(g.id, '1');
      expect(g.url, endsWith('clip.mp4'));
      expect(g.previewUrl, endsWith('tiny.gif'));
      expect(g.width, 320);
      expect(g.height, 240);
      expect(g.description, 'a cat');
    });

    test('refuses results from other hosts, plain http, or without a clip', () {
      expect(Gif.fromTenor(tenor(mp4: 'https://evil.example.com/x.mp4')), isNull);
      expect(Gif.fromTenor(tenor(tiny: 'http://media.tenor.com/t.gif')), isNull);
      expect(Gif.fromTenor(tenor(mp4: 'https://media.tenor.com.evil.com/x.mp4')), isNull);
      expect(Gif.fromTenor({'id': '1', 'media_formats': <String, dynamic>{}}), isNull);
      expect(Gif.fromTenor('nope'), isNull);
    });

    test('the message map has exactly the keys the rules allow', () {
      final map = Gif.fromTenor(tenor())!.toMessageMap();
      expect(map.keys.toSet(), {'url', 'previewUrl', 'w', 'h', 'provider', 'id'});
      expect(map['provider'], 'tenor');
      expect(map['w'], isA<int>());
    });

    test('a message map round trips, and a foreign URL in a received message is not loaded', () {
      final map = Gif.fromTenor(tenor())!.toMessageMap();
      expect(Gif.fromMessageMap(map)!.url, map['url']);
      expect(Gif.fromMessageMap({...map, 'url': 'https://evil.example.com/x.mp4'}), isNull);
      expect(Gif.fromMessageMap(null), isNull);
      expect(Gif.fromMessageMap({...map, 'w': 0}), isNull);
    });

    test('a gif message is read from Firestore data', () {
      final m = ChatMessage.fromMap('c1', 'm1', {'senderId': 'u', 'type': 'gif', 'gif': Gif.fromTenor(tenor())!.toMessageMap()});
      expect(m.type, MessageType.gif);
      expect(Gif.fromMessageMap(m.gif), isNotNull);
    });
  });

  group('GifService', () {
    test('no key: not configured, and asking fails with a clear message', () async {
      final s = GifService(apiKey: '');
      expect(s.configured, isFalse);
      await expectLater(s.trending(), throwsA(predicate((e) => e.toString().contains('not set up') || (e as dynamic).message == 'GIFs are not set up yet.')));
    });

    test('trending and search call Tenor with the key, a client name and the next-page token', () async {
      final seen = <Uri>[];
      final client = MockClient((req) async {
        seen.add(req.url);
        return http.Response(
          jsonEncode({
            'results': [tenor(id: '1'), tenor(id: '2', mp4: 'https://evil.example.com/x.mp4'), tenor(id: '3')],
            'next': 'abc',
          }),
          200,
        );
      });
      final s = GifService(client: client, apiKey: 'K');
      final page = await s.trending();
      expect(page.items.map((g) => g.id), ['1', '3'], reason: 'the foreign host is dropped');
      expect(page.next, 'abc');
      expect(seen.single.path, '/v2/featured');
      expect(seen.single.queryParameters['key'], 'K');
      expect(seen.single.queryParameters['client_key'], isNotEmpty);
      await s.search('  cats ', next: 'abc');
      expect(seen.last.path, '/v2/search');
      expect(seen.last.queryParameters['q'], 'cats');
      expect(seen.last.queryParameters['pos'], 'abc');
    });

    test('a failed request becomes a friendly error', () async {
      final s = GifService(client: MockClient((_) async => http.Response('', 500)), apiKey: 'K');
      await expectLater(s.trending(), throwsA(isA<Object>()));
      final bad = GifService(client: MockClient((_) async => http.Response('', 403)), apiKey: 'K');
      await expectLater(bad.search('x'), throwsA(isA<Object>()));
    });
  });

  testWidgets('without a key the picker says GIFs are not set up yet', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [gifServiceProvider.overrideWithValue(GifService(apiKey: ''))],
        child: MaterialApp(home: Scaffold(body: GifPicker(onPick: (_) {}))),
      ),
    );
    await tester.pump();
    expect(find.text('GIFs are not set up yet'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
