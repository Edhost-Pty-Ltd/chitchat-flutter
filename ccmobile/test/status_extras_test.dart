import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chitchat/features/status/data/status_drafts.dart';
import 'package:chitchat/features/status/domain/status_stickers.dart';
import 'package:chitchat/features/status/widgets/schedule_sheet.dart';
import 'package:chitchat/features/status/widgets/status_audio.dart';
import 'package:chitchat/features/status/widgets/status_insights_sheet.dart';
import 'package:chitchat/features/status/widgets/status_interactive_layer.dart';
import 'package:chitchat/features/status/widgets/status_sticker_views.dart';
import 'package:chitchat/features/status/domain/status_models.dart';

void main() {
  group('StatusSticker', () {
    test('round trips through the map stored on the status', () {
      const s = StatusSticker(
        id: 'p1',
        kind: StatusStickerKind.poll,
        text: 'Pizza or sushi?',
        options: ['Pizza', 'Sushi', 'Tacos'],
        x: 0.2,
        y: 0.4,
        w: 0.65,
        rotation: 0.1,
        aspect: 0.75,
      );
      final back = StatusSticker.tryParse(s.toMap())!;
      expect(back.kind, StatusStickerKind.poll);
      expect(back.options, ['Pizza', 'Sushi', 'Tacos']);
      expect(back.x, 0.2);
      expect(back.aspect, 0.75);
      expect(back.rotation, closeTo(0.1, 1e-9));
    });

    test('a location keeps its coordinates', () {
      const s = StatusSticker(id: 'l1', kind: StatusStickerKind.location, text: 'Sandton City', lat: -26.1, lng: 28.05);
      final back = StatusSticker.tryParse(s.toMap())!;
      expect(back.lat, -26.1);
      expect(back.lng, 28.05);
    });

    test('unusable maps are dropped and numbers are kept in range', () {
      expect(StatusSticker.tryParse(null), isNull);
      expect(StatusSticker.tryParse({'kind': 'poll'}), isNull);
      expect(StatusSticker.tryParse({'id': 'x', 'kind': 'nope'}), isNull);
      final wild = StatusSticker.tryParse({'id': 'x', 'kind': 'link', 'x': 99, 'w': 0, 'options': ['a', 'b', 'c', 'd', 'e', 'f']})!;
      expect(wild.x, 1.5);
      expect(wild.w, 0.2);
      expect(wild.options.length, StatusSticker.maxPollOptions);
      expect(StatusSticker.parseList([{'id': 'a', 'kind': 'link'}, 'junk', 3]).length, 1);
    });
  });

  group('PollTally', () {
    test('percentages always add up to 100', () {
      for (final counts in [
        [1, 1, 1],
        [3, 5],
        [7, 0, 0, 1],
        [1, 2, 4, 8],
      ]) {
        expect(PollTally(counts).percents().reduce((a, b) => a + b), 100, reason: '$counts');
      }
      expect(const PollTally([0, 0]).percents(), [0, 0]);
      expect(const PollTally([1, 3]).percents(), [25, 75]);
    });

    test('reads the counts the server keeps', () {
      final t = PollTally.fromField({'0': 2, '1': 6, '9': 100, 'x': 3}, 3);
      expect(t.counts, [2, 6, 0]);
      expect(t.total, 8);
      expect(t.share(1), 0.75);
      expect(t.withVote(2).counts, [2, 6, 1]);
      expect(t.withVote(7).counts, [2, 6, 0]);
    });
  });

  group('links and stats', () {
    test('only http(s) addresses are accepted', () {
      expect(normalizeStatusLink('example.com/offer'), 'https://example.com/offer');
      expect(normalizeStatusLink('  http://shop.co.za  '), 'http://shop.co.za');
      expect(normalizeStatusLink('javascript:alert(1)'), isNull);
      expect(normalizeStatusLink('ftp://example.com'), isNull);
      expect(normalizeStatusLink('two words.com'), isNull);
      expect(normalizeStatusLink('localhost'), isNull);
      expect(normalizeStatusLink(''), isNull);
      expect(statusLinkHost('https://www.shop.co.za/x'), 'shop.co.za');
    });

    test('stats add up and reach is a share of the audience', () {
      final a = StatusStats.fromMap({'views': 4, 'replies': 1, 'reactions': 2});
      final b = StatusStats.fromMap({'views': 6, 'linkTaps': 3, 'votes': 2, 'answers': 1, 'bad': 'x'});
      final sum = a + b;
      expect(sum.views, 10);
      expect(sum.interactions, 9);
      expect(StatusStats.fromMap('nope').views, 0);
      expect(StatusStats.reach(5, 20), 0.25);
      expect(StatusStats.reach(5, 0), 0);
      expect(StatusStats.reach(30, 20), 1);
    });

    test('reactions are counted by emoji, a like is a heart', () {
      final out = reactionBreakdown(const [
        StatusReaction(uid: 'a', emoji: '🔥'),
        StatusReaction(uid: 'b', emoji: '🔥'),
        StatusReaction(uid: 'c', liked: true),
        StatusReaction(uid: 'd'),
      ]);
      expect(out, {'🔥': 2, '❤️': 1});
      expect(out.keys.first, '🔥');
    });
  });

  group('placement', () {
    test('the picture rect is centred inside the screen', () {
      const screen = Size(400, 800);
      expect(statusPictureRect(screen, null), const Rect.fromLTWH(0, 0, 400, 800));
      final wide = statusPictureRect(screen, 2);
      expect(wide.width, 400);
      expect(wide.height, 200);
      expect(wide.top, 300);
      final tall = statusPictureRect(screen, 0.25);
      expect(tall.height, 800);
      expect(tall.width, 200);
      expect(tall.left, 100);
    });
  });

  group('schedule', () {
    final now = DateTime(2027, 3, 10, 9, 30);

    test('labels say today, tomorrow or the date', () {
      expect(scheduleLabel(DateTime(2027, 3, 10, 18, 5), now: now), 'Today, 18:05');
      expect(scheduleLabel(DateTime(2027, 3, 11, 8), now: now), 'Tomorrow, 08:00');
      expect(scheduleLabel(DateTime(2027, 3, 15, 8), now: now), 'Mon 15 Mar, 08:00');
    });

    test('the time must be 2 minutes to 30 days ahead', () {
      expect(scheduleProblem(now.add(const Duration(minutes: 1)), now: now), isNotNull);
      expect(scheduleProblem(now.add(const Duration(minutes: 3)), now: now), isNull);
      expect(scheduleProblem(now.add(const Duration(days: 29)), now: now), isNull);
      expect(scheduleProblem(now.add(const Duration(days: 31)), now: now), isNotNull);
    });

    test('quick picks are all in the future and valid', () {
      for (final n in [DateTime(2027, 3, 10, 9, 30), DateTime(2027, 3, 10, 17, 30), DateTime(2027, 3, 10, 23, 50)]) {
        final picks = quickScheduleTimes(now: n);
        expect(picks, isNotEmpty);
        for (final p in picks) {
          expect(scheduleProblem(p.at, now: n), isNull, reason: '${p.label} at $n');
        }
      }
      expect(quickScheduleTimes(now: DateTime(2027, 3, 10, 17, 30)).map((p) => p.label), isNot(contains('This evening')));
      expect(quickScheduleTimes(now: now).map((p) => p.label), contains('This evening'));
    });
  });

  group('audio clip', () {
    test('title comes from the file name', () {
      expect(audioTitleFromFile('/a/b/My_Song_v2.mp3'), 'My Song v2');
      expect(audioTitleFromFile(r'C:\music\track.m4a'), 'track');
      expect(audioTitleFromFile('/a/.mp3'), '.mp3');
    });

    test('the clip can start anywhere that leaves 15 seconds', () {
      expect(maxClipStartMs(const Duration(minutes: 3)), 165000);
      expect(maxClipStartMs(const Duration(seconds: 10)), 0);
      expect(maxClipStartMs(const Duration(seconds: 15)), 0);
    });
  });

  group('drafts', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('status_drafts_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('save, list, replace and delete', () async {
      final store = StatusDraftStore(root: dir, owner: 'u1');
      final photo = File('${dir.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
      final saved = await store.save(kind: 'media', files: [photo], data: {
        'items': [
          {'src': 0, 'isVideo': false},
        ],
      });
      expect(saved.files.single.readAsBytesSync(), [1, 2, 3]);
      expect(saved.preview, 'Photo');

      await store.save(id: 'text1', kind: 'text', data: {'text': 'Hello there'});
      var all = await store.list();
      expect(all.map((d) => d.id).toSet(), {saved.id, 'text1'});
      expect(all.firstWhere((d) => d.id == 'text1').preview, 'Hello there');

      // Saving again with the same id replaces it.
      await store.save(id: 'text1', kind: 'text', data: {'text': 'Changed'});
      all = await store.list();
      expect(all.length, 2);
      expect(all.firstWhere((d) => d.id == 'text1').data['text'], 'Changed');

      // Another account on the same phone has its own drafts.
      expect(await StatusDraftStore(root: dir, owner: 'u2').list(), isEmpty);

      await store.delete(saved.id);
      expect((await store.list()).map((d) => d.id), ['text1']);
    });

    test('a draft whose file went missing is skipped, not a crash', () async {
      final store = StatusDraftStore(root: dir, owner: 'u1');
      final f = File('${dir.path}/a.jpg')..writeAsBytesSync([9]);
      final d = await store.save(kind: 'media', files: [f], data: {'items': []});
      d.files.single.deleteSync();
      expect(await store.list(), isEmpty);
    });
  });

  group('sticker cards', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

    testWidgets('a poll shows percentages only once results are visible', (tester) async {
      const poll = StatusSticker(id: 'p', kind: StatusStickerKind.poll, text: 'Cats or dogs?', options: ['Cats', 'Dogs']);
      await tester.pumpWidget(host(const StatusStickerCard(sticker: poll, tally: PollTally([1, 3]))));
      expect(find.text('Cats or dogs?'), findsOneWidget);
      expect(find.text('75%'), findsNothing);

      await tester.pumpWidget(host(const StatusStickerCard(sticker: poll, tally: PollTally([1, 3]), showResults: true, myVote: 1)));
      await tester.pump();
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('4 votes'), findsOneWidget);
    });

    testWidgets('tapping an option votes for it', (tester) async {
      const poll = StatusSticker(id: 'p', kind: StatusStickerKind.poll, text: 'Q', options: ['A', 'B']);
      int? voted;
      await tester.pumpWidget(host(StatusStickerCard(sticker: poll, onVote: (i) => voted = i)));
      await tester.tap(find.text('B'));
      expect(voted, 1);
    });

    testWidgets('link and question stickers show their text', (tester) async {
      const link = StatusSticker(id: 'l', kind: StatusStickerKind.link, url: 'https://www.shop.co.za/x');
      await tester.pumpWidget(host(const StatusStickerCard(sticker: link)));
      expect(find.text('shop.co.za'), findsOneWidget);
      const ask = StatusSticker(id: 'q', kind: StatusStickerKind.question, text: 'Ask me anything');
      await tester.pumpWidget(host(const StatusStickerCard(sticker: ask)));
      expect(find.text('Ask me anything'), findsOneWidget);
      expect(find.text('Tap to answer'), findsOneWidget);
      await tester.pumpWidget(host(const StatusStickerCard(sticker: ask, answered: true)));
      expect(find.text('Answer sent'), findsOneWidget);
    });
  });
}
