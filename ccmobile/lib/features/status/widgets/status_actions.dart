import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/platform/desktop_files.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/widgets/dialogs.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/domain/chat_models.dart';
import '../../chats/providers/chat_providers.dart';
import '../../chats/screens/forward_screen.dart';
import '../data/status_media_cache.dart';
import '../domain/status_models.dart';

/// Save and Forward for a status, offered only when its owner allows
/// resharing (or it is my own). The file comes from the status cache when
/// it was already played, else it is downloaded once.
abstract final class StatusActions {
  static Future<File?> _file(WidgetRef ref, StatusItem s) async {
    final path = s.mediaPath;
    if (path == null) return null;
    return await ref.read(statusMediaCacheProvider).cached(path) ?? await ref.read(mediaServiceProvider).download(path);
  }

  /// Into the phone's gallery (Photos on iPhone), photos and videos.
  static Future<void> save(BuildContext context, WidgetRef ref, StatusItem s) async {
    if (s.isText || s.isVoice || s.mediaPath == null) return;
    // Windows / Linux: no photo library plugin; save into Downloads/ChitChat.
    if (DesktopFiles.savesToDownloads) {
      final saved = await runWithProgress<bool>(context, () async {
        final f = await _file(ref, s);
        if (f == null) return false;
        await DesktopFiles.saveToDownloads(f, name: 'ChitChat_status_${s.id}');
        return true;
      }, label: 'Saving...');
      if (!context.mounted) return;
      if (saved == true) showSnack(context, 'Saved to Downloads › ChitChat');
      if (saved == false) showSnack(context, 'This status could not be saved.', error: true);
      return;
    }
    final perm = await PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(iosAccessLevel: IosAccessLevel.addOnly),
    );
    if (!perm.hasAccess && perm != PermissionState.limited) {
      if (context.mounted) showSnack(context, 'Allow ChitChat to add photos in Settings to save statuses.', error: true);
      return;
    }
    if (!context.mounted) return;
    final ok = await runWithProgress<bool>(context, () async {
      final f = await _file(ref, s);
      if (f == null) return false;
      final name = 'ChitChat_status_${s.id}';
      if (s.isVideo) {
        await PhotoManager.editor.saveVideo(f, title: name);
      } else {
        await PhotoManager.editor.saveImageWithPath(f.path, title: name);
      }
      return true;
    }, label: 'Saving...');
    if (!context.mounted) return;
    if (ok == true) {
      showSnack(context, s.isVideo ? 'Video saved to your gallery' : 'Saved to your gallery');
    } else if (ok == false) {
      showSnack(context, 'This status could not be saved.', error: true);
    }
  }

  /// To up to five chats, as a normal message (photo, video, voice or text).
  static Future<void> forward(BuildContext context, WidgetRef ref, StatusItem s) =>
      forwardAll(context, ref, [s]);

  /// Several statuses to the same chats (picked once), oldest first.
  static Future<void> forwardAll(BuildContext context, WidgetRef ref, List<StatusItem> items) async {
    if (items.isEmpty) return;
    final targets = await Navigator.of(context, rootNavigator: true).push<List<String>>(
      MaterialPageRoute(builder: (_) => const ForwardScreen()),
    );
    if (targets == null || targets.isEmpty || !context.mounted) return;
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    final sent = await runWithProgress<int>(context, () async {
      var any = false;
      for (final s in items) {
        if (s.isText) {
          final text = (s.text ?? '').trim();
          if (text.isEmpty) continue;
          await Future.wait(targets.map((c) => ref.read(chatRepositoryProvider).sendText(c, uid, text)));
          any = true;
          continue;
        }
        final f = await _file(ref, s);
        if (f == null) continue;
        final queue = ref.read(uploadQueueProvider.notifier);
        final type = s.isVideo ? MessageType.video : s.isVoice ? MessageType.voice : MessageType.image;
        for (final c in targets) {
          unawaited(queue.enqueue(chatId: c, file: f, type: type, caption: s.caption, durationMs: s.durationMs));
        }
        any = true;
      }
      return any ? targets.length : 0;
    }, label: 'Forwarding...');
    if (sent != null && sent > 0 && context.mounted) {
      showSnack(context, 'Forwarded to $sent ${sent == 1 ? 'chat' : 'chats'}');
    }
  }

  /// To other apps through the system share sheet (photos, videos, voice
  /// notes as files; text statuses as text).
  static Future<void> shareAll(BuildContext context, WidgetRef ref, List<StatusItem> items) async {
    if (items.isEmpty) return;
    final box = context.findRenderObject() as RenderBox?;
    final files = await runWithProgress<List<File>>(context, () async {
      final out = <File>[];
      for (final s in items) {
        if (s.mediaPath == null) continue;
        final f = await _file(ref, s);
        if (f != null) out.add(f);
      }
      return out;
    }, label: 'Preparing...');
    if (files == null || !context.mounted) return;
    final texts = [for (final s in items) if (s.isText && (s.text ?? '').trim().isNotEmpty) s.text!.trim()];
    if (files.isEmpty && texts.isEmpty) {
      showSnack(context, 'Nothing to share', error: true);
      return;
    }
    await SharePlus.instance.share(ShareParams(
      files: [for (final f in files) XFile(f.path)],
      text: texts.isEmpty ? null : texts.join('\n\n'),
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  }
}
