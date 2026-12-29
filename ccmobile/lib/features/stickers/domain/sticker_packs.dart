import 'package:material_ui/material_ui.dart';

/// One built-in sticker. Drawn at runtime from vectors (no files), so a
/// message only carries `{pack, id}` and every phone renders it the same.
class PackSticker {
  const PackSticker(this.id, this.name);
  final String id;
  final String name;
}

class StickerPack {
  const StickerPack(this.id, this.name, this.icon, this.items);
  final String id;
  final String name;
  final IconData icon;
  final List<PackSticker> items;

  static const faces = StickerPack('faces', 'Faces', Icons.emoji_emotions_outlined, [
    PackSticker('happy', 'Happy'),
    PackSticker('laugh', 'Laughing'),
    PackSticker('love', 'In love'),
    PackSticker('cool', 'Cool'),
    PackSticker('wow', 'Surprised'),
    PackSticker('sad', 'Sad'),
    PackSticker('angry', 'Angry'),
    PackSticker('sleepy', 'Sleepy'),
  ]);

  static const shapes = StickerPack('shapes', 'Symbols', Icons.auto_awesome_outlined, [
    PackSticker('heart', 'Heart'),
    PackSticker('star', 'Star'),
    PackSticker('bolt', 'Lightning'),
    PackSticker('sparkle', 'Sparkle'),
    PackSticker('check', 'Done'),
    PackSticker('crown', 'Crown'),
  ]);

  static const words = StickerPack('words', 'Words', Icons.chat_bubble_outline_rounded, [
    PackSticker('thanks', 'Thanks'),
    PackSticker('ok', 'OK'),
    PackSticker('yes', 'Yes'),
    PackSticker('no', 'No'),
    PackSticker('lol', 'LOL'),
    PackSticker('hi', 'Hi'),
    PackSticker('bye', 'Bye'),
    PackSticker('wow', 'Wow'),
  ]);

  static const all = [faces, shapes, words];

  static StickerPack? byId(String? id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The sticker, or null when this app does not know it.
  static PackSticker? find(String? pack, String? id) {
    final p = byId(pack);
    if (p == null) return null;
    for (final s in p.items) {
      if (s.id == id) return s;
    }
    return null;
  }
}
