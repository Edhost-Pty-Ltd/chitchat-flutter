import 'dart:io';

import 'package:flutter/services.dart';
import '../../core/platform/platform_info.dart';

/// Video trimming for status: AVFoundation on iOS (AppDelegate.swift),
/// MediaExtractor + MediaMuxer on Android (MainActivity.kt). No re-encode.
abstract final class VideoEdit {
  static const _channel = MethodChannel('chitchat/video_edit');

  static bool get supported => PlatformInfo.isIOS || PlatformInfo.isAndroid;

  /// [count] evenly spaced JPEG frames for the trim strip.
  static Future<List<Uint8List>> thumbnails(String path, {int count = 10, double height = 120}) async {
    if (!supported) return const [];
    final list = await _channel.invokeListMethod<Uint8List>('thumbnails', {'path': path, 'count': count, 'height': height});
    return list ?? const [];
  }

  /// One .m4a from voice-note segments recorded with pauses (no re-encode).
  static Future<File> concatAudio(List<String> paths) async {
    final out = await _channel.invokeMethod<String>('concatAudio', {'path': paths.first, 'paths': paths});
    if (out == null) throw const FileSystemException('Could not join the recording');
    return File(out);
  }

  /// A new .mp4 with only [start]..[end] of the video (no re-encode).
  /// [mute] drops the audio track (stickers have no sound).
  static Future<File> trim(String path, Duration start, Duration end, {bool mute = false}) async {
    final out = await _channel.invokeMethod<String>('trim', {'path': path, 'startMs': start.inMilliseconds, 'endMs': end.inMilliseconds, 'mute': mute});
    if (out == null) throw const FileSystemException('Trim failed');
    return File(out);
  }

  /// A smaller copy of the video for uploading: short edge [height] px (480
  /// or 720) as H.264/AAC mp4. iOS (AVAssetExportSession) uses the nearest
  /// built-in size and ignores [bitrate]; Android (Media3 Transformer) uses
  /// both. A video already at or under [height] comes back as the same file.
  static Future<File> compress(String path, {required int height, required int bitrate}) async {
    final out = await _channel.invokeMethod<String>('compress', {'path': path, 'height': height, 'bitrate': bitrate});
    if (out == null) throw const FileSystemException('Compress failed');
    return File(out);
  }
}
