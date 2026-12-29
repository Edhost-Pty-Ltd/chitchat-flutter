import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/data_saver/usage_meter.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/app_image_cache.dart';
import '../../../core/storage/chat_media_cache.dart';
import '../../../core/storage/local_db.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../chats/providers/chat_providers.dart';
import '../../chats/widgets/chat_tile.dart' show chatTitle;

const _kindColors = {
  UsageKind.message: Color(0xFF3B82F6),
  UsageKind.photo: Color(0xFF10B981),
  UsageKind.video: Color(0xFF8B5CF6),
  UsageKind.voice: Color(0xFFF59E0B),
  UsageKind.document: Color(0xFF64748B),
  UsageKind.call: Color(0xFFEC4899),
};

/// What is on this phone, by place (folders the app keeps).
class PhoneStorage {
  const PhoneStorage({
    required this.chatVideos,
    required this.photos,
    required this.voiceNotes,
    required this.statusMedia,
    required this.downloads,
    required this.database,
    required this.videosByChat,
    required this.historyByChat,
  });
  final int chatVideos;
  final int photos;
  final int voiceNotes;
  final int statusMedia;
  final int downloads;
  final int database;

  /// Bytes of kept videos and files per chat (exact, from file names).
  final Map<String, int> videosByChat;

  /// Bytes of messages kept on this phone per chat (Chat history).
  final Map<String, int> historyByChat;

  int get total => chatVideos + photos + voiceNotes + statusMedia + downloads + database;

  /// Chats by what they take on this phone, biggest first.
  List<MapEntry<String, int>> get chatsBySize {
    final ids = {...videosByChat.keys, ...historyByChat.keys};
    final list = [for (final id in ids) MapEntry(id, (videosByChat[id] ?? 0) + (historyByChat[id] ?? 0))]
      ..removeWhere((e) => e.value <= 0)
      ..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }
}

Future<int> _dirSize(Directory d) async {
  var total = 0;
  try {
    if (!await d.exists()) return 0;
    await for (final e in d.list(recursive: true, followLinks: false)) {
      if (e is File) {
        try {
          total += await e.length();
        } catch (_) {}
      }
    }
  } catch (_) {}
  return total;
}

final phoneStorageProvider = FutureProvider.autoDispose<PhoneStorage>((ref) async {
  if (kIsWeb) {
    return const PhoneStorage(
        chatVideos: 0, photos: 0, voiceNotes: 0, statusMedia: 0, downloads: 0, database: 0, videosByChat: {}, historyByChat: {});
  }
  final support = await getApplicationSupportDirectory();
  final uid = ref.read(currentUidProvider);
  final history = <String, int>{};
  if (uid != null) {
    final rows = ref.read(localDbProvider).sizeByColl(uid, 'keep:');
    for (final e in rows.entries) {
      history[e.key.substring('keep:'.length)] = e.value.bytes;
    }
  }
  var db = 0;
  for (final suffix in const ['', '-wal', '-shm']) {
    final f = File('${support.path}/chitchat_cache.db$suffix');
    try {
      if (await f.exists()) db += await f.length();
    } catch (_) {}
  }
  return PhoneStorage(
    chatVideos: await _dirSize(Directory('${support.path}/chat_media')),
    photos: await _dirSize(Directory('${support.path}/chitchat_images')),
    voiceNotes: await _dirSize(Directory('${support.path}/voice_cache')),
    statusMedia: await _dirSize(Directory('${support.path}/status_media')),
    downloads: await _dirSize(await MediaService.downloadsDir()),
    database: db,
    videosByChat: await ChatMediaCache.instance.sizeByChat(),
    historyByChat: history,
  );
});

/// Settings > My ChitChat usage: a personal data dashboard. Everything is
/// counted on this phone and never uploaded.
class MyUsageScreen extends ConsumerStatefulWidget {
  const MyUsageScreen({super.key});

  @override
  ConsumerState<MyUsageScreen> createState() => _MyUsageScreenState();
}

class _MyUsageScreenState extends ConsumerState<MyUsageScreen> {
  bool _lastMonth = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final at = _lastMonth ? DateTime(now.year, now.month - 1) : now;
    return Scaffold(
      appBar: AppBar(title: const Text('My ChitChat usage')),
      body: ListenableBuilder(
        listenable: UsageMeter.instance,
        builder: (context, _) {
          final m = UsageMeter.instance.month(at);
          return ReadableWidth(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
              children: [
                Row(children: [
                  Icon(Ionicons.phonePortraitOutline, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Measured on this phone. Nothing here is sent to us.',
                        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                  ),
                ]),
                const SizedBox(height: Gap.md),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, label: Text('This month (${_monthName(now)})')),
                    ButtonSegment(value: true, label: Text(_monthName(DateTime(now.year, now.month - 1)))),
                  ],
                  selected: {_lastMonth},
                  onSelectionChanged: (s) => setState(() => _lastMonth = s.first),
                ),
                const SizedBox(height: Gap.lg),
                _DataUsedCard(usage: m),
                const SizedBox(height: Gap.md),
                _SavedCard(usage: m),
                const SizedBox(height: Gap.md),
                _ActivityCard(usage: m),
                const SizedBox(height: Gap.md),
                _TopChatsCard(usage: m),
                const SizedBox(height: Gap.md),
                const _StorageCard(),
                const SizedBox(height: Gap.md),
                const _StorageByChatCard(),
                const SizedBox(height: Gap.md),
                TextButton.icon(
                  onPressed: () => context.push(Routes.storage),
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Storage and data settings'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
                  child: Text(
                    'Photos, videos, voice notes and documents are counted as they upload or download. '
                    'Message and call numbers are estimates. Data used by other apps, or by the phone itself, is not included.',
                    style: TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _monthName(DateTime d) => const [
      'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'
    ][d.month - 1];

// ── Cards ──

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing, this.icon});
  final String title;
  final Widget child;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Gap.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(Radii.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            if (icon != null) ...[Icon(icon, size: 18, color: scheme.onSurfaceVariant), const SizedBox(width: 8)],
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
            ?trailing,
          ]),
          const SizedBox(height: Gap.md),
          child,
        ],
      ),
    );
  }
}

class _DataUsedCard extends StatelessWidget {
  const _DataUsedCard({required this.usage});
  final MonthUsage usage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slices = [
      for (final k in UsageKind.values) (k.label, _kindColors[k]!, usage.used(k)),
    ];
    return _Card(
      title: 'Data used',
      icon: Ionicons.cellularOutline,
      child: Column(children: [
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth > 420;
          final donut = SizedBox(
            width: 150,
            height: 150,
            child: CustomPaint(
              painter: DonutPainter(
                values: [for (final s in slices) s.$3.toDouble()],
                colors: [for (final s in slices) s.$2],
                track: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(dataSizeLabel(usage.totalUsed), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  Text('this month', style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                ]),
              ),
            ),
          );
          final legend = Column(children: [
            for (final s in slices)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: s.$2, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.$1)),
                  Text(dataSizeLabel(s.$3), style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface)),
                ]),
              ),
          ]);
          return wide
              ? Row(children: [donut, const SizedBox(width: Gap.lg), Expanded(child: legend)])
              : Column(children: [donut, const SizedBox(height: Gap.md), legend]);
        }),
        const SizedBox(height: Gap.md),
        Row(children: [
          Expanded(child: _MiniStat(icon: Icons.arrow_upward_rounded, label: 'Sent', value: dataSizeLabel(usage.totalSent))),
          const SizedBox(width: Gap.sm),
          Expanded(child: _MiniStat(icon: Icons.arrow_downward_rounded, label: 'Received', value: dataSizeLabel(usage.totalReceived))),
        ]),
      ]),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: Gap.sm + 2),
      decoration: BoxDecoration(color: scheme.surface.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(children: [
        Icon(icon, size: 18, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        ),
      ]),
    );
  }
}

class _SavedCard extends StatelessWidget {
  const _SavedCard({required this.usage});
  final MonthUsage usage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget line(String label, int bytes, {bool estimate = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label)),
            Text('${estimate ? 'about ' : ''}${dataSizeLabel(bytes)}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        );
    return _Card(
      title: 'Data saved',
      icon: Ionicons.leafOutline,
      trailing: Text(dataSizeLabel(usage.totalSaved),
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: scheme.primary)),
      child: Column(children: [
        line('Smaller photos and videos', usage.savedByCompression),
        line('Downloads that waited for a tap', usage.savedBySkippedDownloads),
        line('Calls in data saver', usage.savedByCalls, estimate: true),
      ]),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.usage});
  final MonthUsage usage;

  static String _minutes(Duration d) {
    final m = d.inSeconds / 60;
    return m < 10 ? '${m.toStringAsFixed(1)} min' : '${m.round()} min';
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <(IconData, String, String)>[
      (Ionicons.chatbubbleOutline, 'Messages sent', '${usage.messagesSent}'),
      (Ionicons.chatbubbleEllipsesOutline, 'Messages received', '${usage.messagesReceived}'),
      (Ionicons.imageOutline, 'Media sent', '${usage.mediaSent}'),
      (Ionicons.cloudDownloadOutline, 'Media received', '${usage.mediaReceived}'),
      (Ionicons.micOutline, 'Voice notes sent', _minutes(usage.voiceNotes)),
      (Ionicons.callOutline, 'Calls', _minutes(usage.calls)),
      (Ionicons.videocamOutline, 'Video calls', _minutes(usage.videoCalls)),
    ];
    return _Card(
      title: 'Activity',
      icon: Ionicons.pulseOutline,
      child: LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 460 ? 3 : 2;
        final w = (c.maxWidth - (cols - 1) * Gap.sm) / cols;
        return Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
          for (final t in tiles) SizedBox(width: w, child: _MiniStat(icon: t.$1, label: t.$2, value: t.$3)),
        ]);
      }),
    );
  }
}

class _TopChatsCard extends ConsumerWidget {
  const _TopChatsCard({required this.usage});
  final MonthUsage usage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = usage.topChats();
    final max = top.isEmpty ? 1 : top.first.value.messages;
    return _Card(
      title: 'Most active chats',
      icon: Ionicons.flameOutline,
      child: top.isEmpty
          ? Text('Chats you message in will show up here.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))
          : Column(children: [
              for (final e in top) _ChatBarRow(chatId: e.key, label: '${e.value.messages}', fraction: e.value.messages / max),
            ]),
    );
  }
}

/// One chat: avatar, name, a bar and a value.
class _ChatBarRow extends ConsumerWidget {
  const _ChatBarRow({required this.chatId, required this.label, required this.fraction, this.trailing});
  final String chatId;
  final String label;
  final double fraction;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final entry = ref.watch(inboxEntryProvider(chatId)).value;
    final t = entry == null ? (title: 'Chat', photoPath: null as String?) : chatTitle(ref, entry);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Avatar(name: t.title, photoPath: t.photoPath, size: 36, isGroup: entry?.isGroup ?? false),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
              Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface)),
            ]),
            const SizedBox(height: 5),
            CustomPaint(
              size: const Size(double.infinity, 7),
              painter: BarPainter(fraction: fraction.clamp(0.0, 1.0), color: scheme.primary, track: scheme.outlineVariant.withValues(alpha: 0.4)),
            ),
          ]),
        ),
        ?trailing,
      ]),
    );
  }
}

class _StorageCard extends ConsumerWidget {
  const _StorageCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final storage = ref.watch(phoneStorageProvider);
    return _Card(
      title: 'Storage on this phone',
      icon: Ionicons.folderOpenOutline,
      trailing: storage.value == null
          ? null
          : Text(dataSizeLabel(storage.value!.total), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: scheme.primary)),
      child: storage.when(
        loading: () => const Padding(padding: EdgeInsets.all(Gap.md), child: Center(child: CircularProgressIndicator.adaptive())),
        error: (_, _) => const Text('Could not read the storage.'),
        data: (s) {
          Future<void> clear(String what, Future<void> Function() action) async {
            final ok = await confirm(context, title: 'Clear $what?', message: 'They are downloaded again when you open them. Your chats are not deleted.', confirmLabel: 'Clear');
            if (ok != true) return;
            await action();
            PaintingBinding.instance.imageCache.clear();
            ref.invalidate(phoneStorageProvider);
            if (context.mounted) showSnack(context, 'Cleared');
          }

          Future<void> wipe(String sub) async {
            final dir = Directory('${(await getApplicationSupportDirectory()).path}/$sub');
            if (await dir.exists()) await dir.delete(recursive: true);
          }

          final rows = <(String, int, Color, Future<void> Function()?, String)>[
            ('Chat videos', s.chatVideos, _kindColors[UsageKind.video]!, () => clear('chat videos', ChatMediaCache.instance.clear), 'chat videos'),
            (
              'Photos and previews',
              s.photos,
              _kindColors[UsageKind.photo]!,
              () => clear('photos', () async {
                    await DefaultCacheManager().emptyCache();
                    await appImageCache.emptyCache();
                  }),
              'photos'
            ),
            ('Voice notes', s.voiceNotes, _kindColors[UsageKind.voice]!, () => clear('voice notes', () => wipe('voice_cache')), 'voice notes'),
            ('Status media', s.statusMedia, _kindColors[UsageKind.message]!, () => clear('status media', () => wipe('status_media')), 'status media'),
            (
              'Documents',
              s.downloads,
              _kindColors[UsageKind.document]!,
              () => clear('documents', () async {
                    final d = await MediaService.downloadsDir();
                    if (await d.exists()) await d.delete(recursive: true);
                  }),
              'documents'
            ),
            ('Saved chats (database)', s.database, _kindColors[UsageKind.call]!, null, 'database'),
          ];
          final maxBytes = rows.fold<int>(1, (a, r) => math.max(a, r.$2));
          return Column(children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(r.$1)),
                        Text(dataSizeLabel(r.$2), style: const TextStyle(fontWeight: FontWeight.w600)),
                      ]),
                      const SizedBox(height: 5),
                      CustomPaint(
                        size: const Size(double.infinity, 7),
                        painter: BarPainter(fraction: r.$2 / maxBytes, color: r.$3, track: scheme.outlineVariant.withValues(alpha: 0.4)),
                      ),
                    ]),
                  ),
                  SizedBox(
                    width: 64,
                    child: r.$4 == null
                        ? null
                        : TextButton(onPressed: r.$2 == 0 ? null : r.$4, child: const Text('Clear')),
                  ),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}

class _StorageByChatCard extends ConsumerWidget {
  const _StorageByChatCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final storage = ref.watch(phoneStorageProvider).value;
    final chats = storage?.chatsBySize.take(8).toList() ?? const <MapEntry<String, int>>[];
    final max = chats.isEmpty ? 1 : chats.first.value;
    return _Card(
      title: 'Storage by chat',
      icon: Ionicons.chatbubblesOutline,
      child: storage == null
          ? const SizedBox.shrink()
          : chats.isEmpty
              ? Text('No chat takes noticeable space.', style: TextStyle(color: scheme.onSurfaceVariant))
              : Column(children: [
                  for (final e in chats)
                    _ChatBarRow(
                      chatId: e.key,
                      label: dataSizeLabel(e.value),
                      fraction: e.value / max,
                      trailing: (storage.videosByChat[e.key] ?? 0) == 0
                          ? const SizedBox(width: 0)
                          : IconButton(
                              tooltip: 'Clear videos of this chat',
                              icon: const Icon(Icons.delete_outline_rounded, size: 20),
                              onPressed: () async {
                                final ok = await confirm(
                                  context,
                                  title: 'Clear videos of this chat?',
                                  message: 'Frees ${dataSizeLabel(storage.videosByChat[e.key] ?? 0)}. Videos are downloaded again when you open them. Messages are not deleted.',
                                  confirmLabel: 'Clear',
                                );
                                if (ok != true) return;
                                await ChatMediaCache.instance.clearChat(e.key);
                                ref.invalidate(phoneStorageProvider);
                                if (context.mounted) showSnack(context, 'Cleared');
                              },
                            ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    'Videos kept from the chat plus messages saved with Chat history. '
                    'Photos and voice notes are kept for all chats together (above).',
                    style: TextStyle(fontSize: 12, height: 1.4, color: scheme.onSurfaceVariant),
                  ),
                ]),
    );
  }
}

// ── Charts ──

/// A ring split into slices by [values]; a thin track shows when all are 0.
class DonutPainter extends CustomPainter {
  DonutPainter({required this.values, required this.colors, required this.track, this.thickness = 18});
  final List<double> values;
  final List<Color> colors;
  final Color track;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(thickness / 2);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;
    final total = values.fold<double>(0, (a, b) => a + b);
    canvas.drawArc(r, 0, math.pi * 2, false, ring..color = track);
    if (total <= 0) return;
    // A small gap between slices, so neighbours read as separate.
    const gap = 0.03;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = values[i] / total * math.pi * 2;
      final drawn = math.max(0.0, sweep - (values.where((v) => v > 0).length > 1 ? gap : 0));
      canvas.drawArc(r, start + (sweep - drawn) / 2, drawn, false, ring..color = colors[i % colors.length]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant DonutPainter old) =>
      old.values.length != values.length || !_same(old.values, values) || old.track != track;

  static bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A rounded horizontal bar filled to [fraction].
class BarPainter extends CustomPainter {
  BarPainter({required this.fraction, required this.color, required this.track});
  final double fraction;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = track);
    final w = size.width * fraction.clamp(0.0, 1.0);
    if (w <= 0) return;
    // At least a dot, so a small value is still visible.
    final filled = math.max(w, size.height);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, filled, size.height), r), Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant BarPainter old) => old.fraction != fraction || old.color != color || old.track != track;
}
