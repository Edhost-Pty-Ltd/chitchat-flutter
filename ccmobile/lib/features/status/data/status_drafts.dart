import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/firebase/firebase_providers.dart';
import 'package:uuid/uuid.dart';

/// A status saved on this phone to finish later. Nothing is uploaded: the
/// text or the photo/video (with its edits and audio) stays in the app's
/// own folder until it is posted or deleted.
class StatusDraft {
  const StatusDraft({required this.id, required this.kind, required this.savedAt, required this.data, required this.files});

  final String id;

  /// 'text' or 'media'.
  final String kind;
  final DateTime savedAt;

  /// The editor's state as JSON (layers, caption, colours ...). File fields
  /// hold an index into [files].
  final Map<String, dynamic> data;
  final List<File> files;

  bool get isText => kind == 'text';

  /// Short line for the Drafts list.
  String get preview {
    if (isText) {
      final t = (data['text'] as String?)?.trim() ?? '';
      return t.isEmpty ? 'Text status' : t;
    }
    final n = (data['items'] as List?)?.length ?? 1;
    return n > 1 ? '$n photos and videos' : ((data['items'] as List?)?.firstOrNull as Map?)?['isVideo'] == true ? 'Video' : 'Photo';
  }
}

/// Drafts in `<app support>/status_drafts/<id>/` (draft.json and the files).
class StatusDraftStore {
  StatusDraftStore({this.root, this.owner});

  /// Where drafts live (the app support folder when null).
  final Directory? root;

  /// The signed-in account: each account on a phone has its own drafts.
  final String? owner;
  static const _uuid = Uuid();

  Future<Directory> _dir() async {
    final top = root ?? Directory('${(await getApplicationSupportDirectory()).path}/status_drafts');
    final base = owner == null ? top : Directory('${top.path}/$owner');
    if (!await base.exists()) await base.create(recursive: true);
    return base;
  }

  /// Save (or replace, with the same [id]) a draft. [files] are copied in;
  /// [data] refers to them by index.
  Future<StatusDraft> save({String? id, required String kind, required Map<String, dynamic> data, List<File> files = const []}) async {
    final draftId = id ?? _uuid.v4();
    final dir = Directory('${(await _dir()).path}/$draftId');
    // Copy first, so a failure leaves the older draft as it was.
    final tmp = Directory('${dir.path}.tmp');
    if (await tmp.exists()) await tmp.delete(recursive: true);
    await tmp.create(recursive: true);
    final names = <String>[];
    for (var i = 0; i < files.length; i++) {
      final ext = files[i].path.contains('.') ? files[i].path.split('.').last : 'bin';
      final name = 'f$i.$ext';
      await files[i].copy('${tmp.path}/$name');
      names.add(name);
    }
    final savedAt = DateTime.now();
    await File('${tmp.path}/draft.json').writeAsString(jsonEncode({'kind': kind, 'savedAt': savedAt.toIso8601String(), 'data': data, 'files': names}));
    if (await dir.exists()) await dir.delete(recursive: true);
    await tmp.rename(dir.path);
    return StatusDraft(id: draftId, kind: kind, savedAt: savedAt, data: data, files: [for (final n in names) File('${dir.path}/$n')]);
  }

  Future<List<StatusDraft>> list() async {
    final base = await _dir();
    final out = <StatusDraft>[];
    await for (final e in base.list()) {
      if (e is! Directory || e.path.endsWith('.tmp')) continue;
      final d = await _read(e);
      if (d != null) out.add(d);
    }
    out.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return out;
  }

  Future<StatusDraft?> _read(Directory dir) async {
    try {
      final json = jsonDecode(await File('${dir.path}/draft.json').readAsString()) as Map<String, dynamic>;
      final names = [for (final n in json['files'] as List? ?? const []) '$n'];
      final files = [for (final n in names) File('${dir.path}/$n')];
      if (!files.every((f) => f.existsSync())) return null;
      return StatusDraft(
        id: dir.path.split(RegExp(r'[\\/]')).last,
        kind: json['kind'] as String? ?? 'text',
        savedAt: DateTime.tryParse(json['savedAt'] as String? ?? '') ?? DateTime.now(),
        data: Map<String, dynamic>.from(json['data'] as Map? ?? const {}),
        files: files,
      );
    } catch (_) {
      return null;
    }
  }

  /// Working copies of a draft's files in the temp folder. The editor (and
  /// the upload after it) use these, so the draft itself can be deleted the
  /// moment the status is posted.
  Future<List<File>> copyToTemp(StatusDraft d) async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/draft_${d.id}_${DateTime.now().microsecondsSinceEpoch}');
    await dir.create(recursive: true);
    return [
      for (final f in d.files) await f.copy('${dir.path}/${f.path.split(RegExp(r'[\\/]')).last}'),
    ];
  }

  Future<void> delete(String id) async {
    final dir = Directory('${(await _dir()).path}/$id');
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

final statusDraftStoreProvider = Provider<StatusDraftStore>((ref) => StatusDraftStore(owner: ref.watch(currentUidProvider)));

/// The drafts on this phone, newest first. `ref.invalidate` after a change.
final statusDraftsProvider = FutureProvider.autoDispose<List<StatusDraft>>((ref) => ref.watch(statusDraftStoreProvider).list());
