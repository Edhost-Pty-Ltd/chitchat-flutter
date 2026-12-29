import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/data_saver/data_saver.dart';
import '../../../core/media/video_edit.dart';
import '../../../core/storage/media_service.dart';
import '../domain/status_models.dart';
import 'status_repository.dart';
import '../../../core/storage/app_image_cache.dart';

/// Status videos and voice notes kept on the phone: downloaded once (ahead
/// of time by [StatusPrefetcher]), then played from the file. Photos and
/// thumbnails go through the image cache CachedNetworkImage reads
/// (StorageImage, same key: the storage path).
class StatusMediaCache {
  StatusMediaCache(this._media);
  final MediaService _media;

  /// Statuses live 24 h; files are dropped a while after that.
  static const keepFor = Duration(hours: 30);

  final _inFlight = <String, Future<File?>>{};
  Future<Directory>? _dir;

  Future<Directory> _folder() => _dir ??= () async {
        final base = await getApplicationSupportDirectory();
        return Directory('${base.path}/status_media').create(recursive: true);
      }();

  Future<File> _fileFor(String path) async =>
      File('${(await _folder()).path}/${path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');

  /// The downloaded file, if it is on the phone already.
  Future<File?> cached(String path) async {
    if (kIsWeb) return null;
    final f = await _fileFor(path);
    return await f.exists() ? f : null;
  }

  /// Download once; callers asking for the same file share the download.
  Future<File?> fetch(String path) {
    if (kIsWeb) return Future.value(null);
    return _inFlight[path] ??= _download(path).whenComplete(() => _inFlight.remove(path));
  }

  Future<File?> _download(String path) async {
    final file = await _fileFor(path);
    if (await file.exists()) return file;
    final partial = File('${file.path}.part');
    try {
      final req = await HttpClient().getUrl(Uri.parse(await _media.url(path)));
      final res = await req.close();
      if (res.statusCode != 200) return null;
      await res.pipe(partial.openWrite());
      return await partial.rename(file.path);
    } catch (e) {
      debugPrint('[status] download $path failed: $e');
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
      return null;
    }
  }

  final _thumbs = <String, Future<File?>>{};

  /// A frame of a downloaded video as a JPEG on the phone, for videos posted
  /// without a thumbnail (older app versions). Null until the video is here.
  Future<File?> videoThumb(String path) {
    if (kIsWeb) return Future.value(null);
    return _thumbs[path] ??= _makeThumb(path).whenComplete(() => _thumbs.remove(path));
  }

  Future<File?> _makeThumb(String path) async {
    final video = await _fileFor(path);
    final thumb = File('${video.path}.thumb.jpg');
    if (await thumb.exists()) return thumb;
    if (!await video.exists()) return null;
    try {
      final frames = await VideoEdit.thumbnails(video.path, count: 1, height: 480);
      if (frames.isEmpty) return null;
      await thumb.writeAsBytes(frames.first, flush: true);
      return thumb;
    } catch (_) {
      return null;
    }
  }

  /// Photo or thumbnail into the image cache StorageImage reads.
  Future<void> fetchImage(String path) async {
    try {
      final url = await _media.url(path);
      await appImageCache.getSingleFile(url, key: path);
    } catch (_) {}
  }

  /// Remove files of statuses that have expired.
  Future<void> purge() async {
    if (kIsWeb) return;
    try {
      final cutoff = DateTime.now().subtract(keepFor);
      await for (final e in (await _folder()).list()) {
        if (e is File && (await e.lastModified()).isBefore(cutoff)) await e.delete();
      }
    } catch (_) {}
  }
}

typedef StatusFeed = AsyncValue<({List<StatusGroup> recent, List<StatusGroup> viewed, List<StatusGroup> hidden})>;

/// The phone-made thumbnail of a video status (by its media path).
final statusVideoThumbProvider = FutureProvider.family<File?, String>(
  (ref, path) => ref.watch(statusMediaCacheProvider).videoThumb(path),
);

final statusMediaCacheProvider = Provider<StatusMediaCache>(
  (ref) => StatusMediaCache(ref.watch(mediaServiceProvider)),
);

/// Downloads statuses as soon as they are posted (the feed is live), so
/// opening one plays at once instead of starting a download. Thumbnails
/// first (the Updates list), then the media, newest people first, two at a
/// time. Each status is fetched once per app run.
class StatusPrefetcher {
  StatusPrefetcher(this._ref);
  final Ref _ref;

  final _done = <String>{};
  final _queue = <StatusItem>[];
  int _running = 0;
  Timer? _retry;
  static const _parallel = 2;
  ProviderSubscription<StatusFeed>? _sub;

  void start() {
    if (kIsWeb) return;
    unawaited(_ref.read(statusMediaCacheProvider).purge());
    _sub ??= _ref.listen<StatusFeed>(statusFeedProvider, (_, next) {
      final f = next.value;
      if (f == null) return;
      // Unviewed first, then viewed; hidden people are not fetched.
      for (final g in [...f.recent, ...f.viewed]) {
        for (final s in g.items.reversed) {
          if (_done.add(s.id)) _queue.add(s);
        }
      }
      _pump();
    }, fireImmediately: true);
  }

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      // "Use the least possible data": nothing is fetched ahead on mobile
      // data (statuses then load when opened). Checked again later for Wi-Fi.
      final saver = DataSaver.instance;
      final holdForWifi = saver.ultra && saver.network != NetworkKind.wifi;
      // In the background: try again shortly (the rest download on return).
      if (holdForWifi || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        _retry ??= Timer(const Duration(seconds: 20), () {
          _retry = null;
          _pump();
        });
        return;
      }
      final s = _queue.removeAt(0);
      _running++;
      unawaited(_fetch(s).whenComplete(() {
        _running--;
        _pump();
      }));
    }
  }

  Future<void> _fetch(StatusItem s) async {
    final cache = _ref.read(statusMediaCacheProvider);
    final thumb = s.thumbPath;
    if (thumb != null) await cache.fetchImage(thumb);
    final media = s.mediaPath;
    if (media == null || s.expired) return;
    switch (s.type) {
      case StatusType.image:
        await cache.fetchImage(media);
      case StatusType.voice:
        await cache.fetch(media);
      case StatusType.video:
        await cache.fetch(media);
        // No thumbnail from the poster: make one from the downloaded video.
        if (thumb == null && await cache.videoThumb(media) != null) {
          _ref.invalidate(statusVideoThumbProvider(media));
        }
      case StatusType.text:
        break;
    }
    final overlay = s.overlayPath;
    if (overlay != null) await cache.fetchImage(overlay);
  }

  void dispose() {
    _sub?.close();
    _retry?.cancel();
  }
}

final statusPrefetcherProvider = Provider<StatusPrefetcher>((ref) {
  final p = StatusPrefetcher(ref);
  ref.onDispose(p.dispose);
  return p;
});
