import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chitchat/app/brand_config.dart';
import 'package:chitchat/core/storage/local_prefs.dart';
import 'package:chitchat/core/theme/accent_palettes.dart';
import 'package:chitchat/core/theme/app_theme.dart';
import 'package:chitchat/features/personalisation/domain/chat_background.dart';
import 'package:chitchat/features/personalisation/domain/chat_style.dart';
import 'package:chitchat/features/personalisation/domain/notification_sound.dart';
import 'package:chitchat/features/personalisation/domain/profile_look.dart';
import 'package:chitchat/features/personalisation/providers/personalisation_providers.dart';
import 'package:chitchat/features/personalisation/widgets/chat_background_view.dart';
import 'package:chitchat/features/personalisation/widgets/phone_preview.dart';
import 'package:chitchat/features/personalisation/widgets/profile_avatar_stage.dart';
import 'package:chitchat/features/profile/domain/user_profile.dart';
import 'package:chitchat/features/stickers/domain/sticker.dart';
import 'package:chitchat/features/stickers/domain/sticker_packs.dart';
import 'package:chitchat/features/stickers/widgets/pack_sticker_view.dart';

Future<ProviderContainer> _container([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
}

void main() {
  group('accent themes', () {
    test('there are eight curated palettes with unique ids', () {
      expect(AccentPalette.all.length, 8);
      expect({for (final p in AccentPalette.all) p.id}.length, 8);
      expect(AccentPalette.byId('gold'), AccentPalette.gold);
      expect(AccentPalette.byId('nope'), isNull);
    });

    test('readableOn picks white on dark and near-black on light', () {
      expect(readableOn(const Color(0xFF1E1B4B)), Colors.white);
      expect(readableOn(const Color(0xFFF5B82E)), isNot(Colors.white));
    });

    test('a palette changes the colour scheme and exposes BrandColors', () {
      final brand = BrandConfig.messenger;
      final plain = AppTheme.light(brand);
      final themed = AppTheme.light(brand, palette: AccentPalette.emerald);
      expect(plain.colorScheme.primary, brand.primary);
      expect(themed.colorScheme.primary, AccentPalette.emerald.primary);
      expect(themed.extension<BrandColors>()!.accent, AccentPalette.emerald.accent);
      expect(AppTheme.dark(brand, palette: AccentPalette.emerald).colorScheme.primary, AccentPalette.emerald.accent);
    });

    test('the choice is remembered', () async {
      final c = await _container();
      addTearDown(c.dispose);
      expect(c.read(accentPaletteProvider), isNull);
      await c.read(accentPaletteProvider.notifier).set(AccentPalette.rose);
      final again = await _container({'accent_palette': 'rose'});
      addTearDown(again.dispose);
      expect(again.read(accentPaletteProvider), AccentPalette.rose);
    });
  });

  group('chat style', () {
    test('round-trips through JSON and clamps text size', () {
      const s = ChatStyle(outgoingId: 'sunset', gradient: true, incoming: IncomingBubble.tinted, corners: BubbleCorners.sharp, textScale: 1.2);
      expect(ChatStyle.fromJson(s.toJson()), s);
      expect(ChatStyle.fromJson({'t': 9}).textScale, ChatStyle.maxScale);
      expect(ChatStyle.fromJson({'o': 'not-a-colour'}).outgoingId, isNull);
    });

    test('text colour stays readable on every bubble colour, light and dark', () {
      for (final c in BubbleColor.all) {
        for (final dark in [false, true]) {
          final style = ChatStyle(outgoingId: c.id, gradient: true);
          final bg = bubbleBase(style, dark, Colors.transparent);
          final fg = autoTextOn(bg);
          final ratio = (fg.computeLuminance() + 0.05) / (bg.computeLuminance() + 0.05);
          final contrast = ratio >= 1 ? ratio : 1 / ratio;
          expect(contrast, greaterThan(3.0), reason: '${c.id} dark=$dark');
        }
      }
    });

    test('corner styles change the radii', () {
      expect(const ChatStyle().radius(true).bottomRight.x, 5);
      expect(const ChatStyle(corners: BubbleCorners.soft).radius(true).bottomRight.x, 12);
      expect(const ChatStyle(corners: BubbleCorners.sharp).radius(false).topLeft.x, 4);
    });

    test('global style with a per-chat override', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final n = c.read(chatStyleProvider.notifier);
      await n.set(ChatStyleController.global, const ChatStyle(outgoingId: 'mint'));
      await n.set('chatA', const ChatStyle(outgoingId: 'rose'));
      expect(c.read(chatStyleForProvider('chatA')).outgoingId, 'rose');
      expect(c.read(chatStyleForProvider('chatB')).outgoingId, 'mint');
      await n.clearChat('chatA');
      expect(c.read(chatStyleForProvider('chatA')).outgoingId, 'mint');
      // Survives a restart.
      final again = await _container({for (final k in (await SharedPreferences.getInstance()).getKeys()) k: (await SharedPreferences.getInstance()).get(k)!});
      addTearDown(again.dispose);
      expect(again.read(chatStyleForProvider('zzz')).outgoingId, 'mint');
    });
  });

  group('backgrounds', () {
    test('presets have unique ids and 4 animated ones', () {
      expect({for (final p in BackgroundPreset.all) p.id}.length, BackgroundPreset.all.length);
      expect(BackgroundPreset.ofKind(BackgroundKind.animated).length, 4);
      expect(BackgroundPreset.byId('pat_dots')!.pattern, PatternKind.dots);
    });

    test('per-chat background beats the global one; dim is clamped', () async {
      final c = await _container();
      addTearDown(c.dispose);
      final n = c.read(chatBackgroundProvider.notifier);
      await n.set(ChatBackgroundController.global, 'grad_dawn');
      await n.set('c1', 'anim_aurora');
      await n.setDim(5);
      final s = c.read(chatBackgroundProvider);
      expect(s.forChat('c1'), 'anim_aurora');
      expect(s.forChat('c2'), 'grad_dawn');
      expect(s.dim, 0.7);
      await n.clear('c1');
      expect(c.read(chatBackgroundProvider).forChat('c1'), 'grad_dawn');
    });

    testWidgets('every preset paints, and animated ones stop when motion is reduced', (tester) async {
      final c = await _container();
      addTearDown(c.dispose);
      for (final p in BackgroundPreset.all) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(home: SizedBox(width: 200, height: 300, child: ChatBackgroundView(preset: p, dim: 0.3))),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: p.id);
      }
      // Reduce motion: nothing keeps scheduling frames.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(home: ChatBackgroundView(preset: BackgroundPreset.byId('anim_stars')!)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('the phone preview shows the chosen style', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(BrandConfig.messenger, palette: AccentPalette.violet),
          home: const Scaffold(body: PhonePreview(style: ChatStyle(outgoingId: 'mint', gradient: true))),
        ),
      );
      expect(find.text('Yes! See you at 12:30'), findsOneWidget);
    });
  });

  group('notification sounds', () {
    test('ids, file names and channels', () {
      expect(AppSound.messageIds, ['chime', 'pop', 'bell', 'droplet', 'glass', 'spark']);
      expect(AppSound.byId('chime')!.rawName, 'cc_chime');
      expect(AppSound.byId('ring_soft')!.iosFile, 'cc_ring_soft.wav');
      expect(AppSound.messageChannelId('bell'), 'messages_bell');
      expect(AppSound.messageChannelId(null), 'messages');
      expect(AppSound.messageChannelId('ring_soft'), 'messages');
      expect(AppSound.messageChannelId('hacker'), 'messages');
    });
  });

  group('profile look', () {
    test('parses safely and drops unknown values', () {
      final l = ProfileLook.fromMap({'effect': 'aurora', 'theme': 'gold', 'video': 'avatars/u1/a.mp4'});
      expect(l.effect, ProfileEffect.aurora);
      expect(l.theme!.id, 'gold');
      expect(l.avatarVideoPath, 'avatars/u1/a.mp4');
      final bad = ProfileLook.fromMap({'effect': 'lasers', 'theme': 'x', 'video': ''});
      expect(bad.isPlain, isTrue);
      expect(ProfileLook.fromMap(null).isPlain, isTrue);
    });

    test('UserProfile carries the look', () {
      final p = UserProfile.fromMap('u1', {'displayName': 'A', 'look': {'effect': 'pulse'}});
      expect(p.look.effect, ProfileEffect.pulse);
      expect(UserProfile.fromMap('u2', {'displayName': 'B'}).look.isPlain, isTrue);
    });

    testWidgets('effect rings draw for every style', (tester) async {
      final c = await _container();
      addTearDown(c.dispose);
      for (final e in ProfileEffect.values) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              home: Center(child: ProfileAvatarStage(look: ProfileLook(effect: e), size: 100, child: const SizedBox(width: 100, height: 100))),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull, reason: e.name);
      }
    });
  });

  group('sticker packs', () {
    test('a pack sticker is a {pack, id} message map and back', () {
      const s = Sticker.fromPack('faces', 'happy');
      expect(s.toMessageMap(), {'pack': 'faces', 'id': 'happy'});
      final back = Sticker.fromMessageMap({'pack': 'faces', 'id': 'happy'});
      expect(back!.pack, 'faces');
      expect(Sticker.fromMessageMap({'pack': 'faces', 'id': 'unknown'}), isNull);
      expect(Sticker.fromMessageMap({'pack': 'nope', 'id': 'happy'}), isNull);
    });

    test('file stickers are unchanged', () {
      final m = Sticker.fromMessageMap({'path': 'stickers/u/a.png', 'kind': 'image', 'w': 512, 'h': 512});
      expect(m!.pack, isNull);
      expect(m.toMessageMap()['path'], 'stickers/u/a.png');
    });

    test('ids fit the rules pattern', () {
      final re = RegExp(r'^[a-z0-9_]+$');
      for (final p in StickerPack.all) {
        expect(re.hasMatch(p.id), isTrue);
        for (final i in p.items) {
          expect(re.hasMatch(i.id), isTrue, reason: '${p.id}/${i.id}');
        }
      }
    });

    testWidgets('every built-in sticker draws', (tester) async {
      for (final p in StickerPack.all) {
        for (final i in p.items) {
          await tester.pumpWidget(MaterialApp(home: Center(child: PackStickerView(pack: p.id, id: i.id, size: 96))));
          expect(tester.takeException(), isNull, reason: '${p.id}/${i.id}');
        }
      }
    });
  });
}
