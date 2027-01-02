import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data_saver/data_saver.dart';
import '../data_saver/usage_meter.dart';
import '../errors/app_exception.dart';
import '../media/video_edit.dart';
import '../firebase/firebase_providers.dart';
import '../platform/platform_info.dart';
import 'image_compress_dart.dart';
import 'local_db.dart';

/// Size limits mirror storage.rules (and RN presign.ts).
abstract final class MediaLimits {
  static const avatarBytes = 10 * 1024 * 1024;
  static const chatMediaBytes = 400 * 1024 * 1024;
  static const voiceBytes = 25 * 1024 * 1024;

  /// Status photos and videos: 1 GB, so long or high-quality videos post.
  static const statusBytes = 1024 * 1024 * 1024;
}

class UploadResult {
  const UploadResult({
    required this.path,
    required this.size,
    required this.mimeType,
    this.width,
    this.height,
  });
  final String path;
  final int size;
  final String mimeType;
  final int? width;
  final int? height;
}

class MediaService {
  MediaService(this._storage, {LocalDb? local})
    : _local = local ?? LocalDb.disabled();
  final FirebaseStorage _storage;
  final LocalDb _local;
  final _urlCache = <String, String>{};

  /// Download URLs carry a long-lived token, so they are kept on the device:
  /// photos open without a Storage round trip, and the image cache (keyed by
  /// URL) still hits offline after a restart.
  static const _urlMaxAge = Duration(days: 6);
  static const _uuid = Uuid();

  /// Resize + recompress photos before upload (long edge 1600 px, JPEG 80).
  Future<File> compressImage(
    File source, {
    int maxEdge = 1600,
    int quality = 80,
  }) async {
    final dir = await getTemporaryDirectory();
    final target = '${dir.path}/${_uuid.v4()}.jpg';
    // Windows / Linux: no native compressor, so resize in Dart off the UI thread.
    if (PlatformInfo.lacksApplePlugins) {
      return await compressInDart(
            source,
            target,
            maxEdge: maxEdge,
            quality: quality,
          ) ??
          source;
    }
    final result = await FlutterImageCompress.compressAndGetFile(
      source.absolute.path,
      target,
      minWidth: maxEdge,
      minHeight: maxEdge,
      quality: quality,
      format: CompressFormat.jpeg,
    );
    return result == null ? source : File(result.path);
  }

  /// A photo for sending, sized by the data saver choices (Standard 1600 px,
  /// HD 4096 px, master switch 1280 px). [hd] is the HD tap on one send.
  Future<File> compressPhoto(File source, {bool? hd}) {
    final p = imagePresetFor(
      quality: DataSaver.instance.settings.photoQuality,
      ultra: DataSaver.instance.ultra,
      hdForThisSend: hd,
    );
    return compressImage(source, maxEdge: p.maxEdge, quality: p.quality);
  }

  /// A smaller copy of a video for sending (720p, or 480p with the master
  /// switch; [hd] sends it as recorded). Any problem returns the original
  /// file: a send must never fail because compressing did.
  Future<File> compressVideo(File source, {bool? hd}) async {
    if (!VideoEdit.supported) return source;
    final ultra = DataSaver.instance.ultra;
    final preset = videoPresetFor(ultra: ultra, hdForThisSend: hd);
    if (preset == null) return source;
    try {
      final size = await source.length();
      if (size < videoCompressionFloorBytes(ultra: ultra)) return source;
      final out = await VideoEdit.compress(
        source.path,
        height: preset.height,
        bitrate: preset.bitrate,
      );
      if (out.path == source.path) return source;
      if (!compressionWorthKeeping(size, await out.length())) {
        try {
          await out.delete();
        } catch (_) {}
        return source;
      }
      return out;
    } catch (_) {
      return source;
    }
  }

  /// Upload a file to `folder/<uuid>.<ext>` and return its storage path.
  Future<UploadResult> upload(
    File file, {
    required String folder,
    required int maxBytes,
    String? fileName,
    void Function(double progress)? onProgress,
  }) async {
    debugPrint('[MediaService] Starting upload: ${file.path}');
    final size = await file.length();
    debugPrint('[MediaService] File size: $size bytes, max: $maxBytes bytes');
    if (size > maxBytes) {
      throw AppException(
        'This file is too large (max ${(maxBytes / 1024 / 1024).round()} MB).',
        code: 'too-large',
      );
    }
    final mime = lookupMimeType(file.path) ?? 'application/octet-stream';
    final ext = file.path.contains('.')
        ? file.path.split('.').last.toLowerCase()
        : 'bin';
    final path = '$folder/${_uuid.v4()}.$ext';
    debugPrint('[MediaService] Upload path: $path, mime: $mime');
    final ref = _storage.ref(path);
    try {
      debugPrint('[MediaService] Creating putFile task...');
      final task = ref.putFile(
        file,
        SettableMetadata(
          contentType: mime,
          customMetadata: {'fileName': ?fileName},
        ),
      );
      // Stall guard: no bytes sent for 90 s (dead network) cancels the
      // upload so the caller can show Retry.
      var lastMove = DateTime.now();
      var lastBytes = -1;
      debugPrint('[MediaService] Setting up listeners...');
      final sub = task.snapshotEvents.listen(
        (s) {
          if (s.bytesTransferred != lastBytes) {
            lastBytes = s.bytesTransferred;
            lastMove = DateTime.now();
            debugPrint(
              '[MediaService] Progress: ${s.bytesTransferred}/${s.totalBytes} bytes',
            );
          }
          if (onProgress != null && s.totalBytes > 0) {
            onProgress(s.bytesTransferred / s.totalBytes);
          }
        },
        onError: (e) {
          debugPrint('[MediaService] Upload error in listener: $e');
        },
      );
      final watchdog = Timer.periodic(const Duration(seconds: 10), (_) {
        final stalled = DateTime.now().difference(lastMove);
        if (stalled > const Duration(seconds: 90)) {
          debugPrint(
            '[MediaService] Upload stalled for ${stalled.inSeconds}s, cancelling...',
          );
          task.cancel();
        }
      });
      try {
        debugPrint('[MediaService] Awaiting task completion...');
        await task;
        debugPrint('[MediaService] Upload complete!');
      } finally {
        watchdog.cancel();
        await sub.cancel();
      }
      return UploadResult(path: path, size: size, mimeType: mime);
    } catch (e) {
      debugPrint('[MediaService] Upload failed: $e');
      if (e is FirebaseException && e.code == 'canceled') {
        throw AppException(
          'The upload stopped. Check your connection and try again.',
          code: 'stalled',
        );
      }
      throw AppException.from(e);
    }
  }

  /// The download URL already known for [path] (memory, then SQLite), or null.
  String? cachedUrl(String path) {
    final mem = _urlCache[path];
    if (mem != null) return mem;
    final row = _local.kvGet('url:$path');
    if (row == null ||
        DateTime.now().millisecondsSinceEpoch - row.savedAt >
            _urlMaxAge.inMilliseconds) {
      return null;
    }
    return _urlCache[path] = row.value;
  }

  /// Download URL for a storage path; asks Storage only the first time.
  Future<String> url(String path) async {
    final cached = cachedUrl(path);
    if (cached != null) return cached;
    final value = await _storage.ref(path).getDownloadURL();
    _urlCache[path] = value;
    _local.kvSet('url:$path', value);
    return value;
  }

  /// Forget a URL that stopped working (file replaced or token revoked).
  void forgetUrl(String path) {
    _urlCache.remove(path);
    _local.kvRemove('url:$path');
  }

  Future<void> delete(String path) async {
    forgetUrl(path);
    try {
      await _storage.ref(path).delete();
    } catch (_) {
      // Best effort: the retention job removes orphans.
    }
  }

  /// Where opened documents are kept (Settings > Storage can clear it).
  static Future<Directory> downloadsDir() async =>
      Directory('${(await getApplicationDocumentsDirectory()).path}/downloads');

  /// Download [path] once into the downloads folder and return the file.
  Future<File> download(String path, {String? fileName}) async {
    final dir = await downloadsDir();
    final name = fileName ?? path.split('/').last;
    final file = File('${dir.path}/${path.hashCode}_$name');
    if (await file.exists()) return file;
    await file.parent.create(recursive: true);
    final partial = File('${file.path}.part');
    final req = await HttpClient().getUrl(Uri.parse(await url(path)));
    final res = await req.close();
    if (res.statusCode != 200) {
      throw AppException(
        'The file could not be downloaded (HTTP ${res.statusCode}).',
        code: 'download-failed',
      );
    }
    await res.pipe(partial.openWrite());
    final done = await partial.rename(file.path);
    UsageMeter.instance.recordReceived(
      UsageKind.fromPath(path),
      await done.length(),
      chatId: chatIdOfStoragePath(path),
    );
    return done;
  }
}

final mediaServiceProvider = Provider<MediaService>(
  (ref) => MediaService(
    ref.watch(storageProvider),
    local: ref.watch(localDbProvider),
  ),
);

/// Resolve a storage path to a signed URL.
/// FutureProvider.autoDispose.family: Riverpod handles the async lifecycle,
/// result is cached per path while the provider is alive, re-fetched cleanly
/// when the widget subscribes again after a cold start.
final storageUrlProvider = FutureProvider.autoDispose.family<String?, String>((
  ref,
  path,
) async {
  // Keep alive for 10 minutes so avatars/stickers don't re-fetch on every
  // screen transition.
  final link = ref.keepAlive();
  Timer(const Duration(minutes: 10), link.close);
  final media = ref.read(mediaServiceProvider);
  try {
    return await media.url(path);
  } catch (_) {
    return null;
  }
});
