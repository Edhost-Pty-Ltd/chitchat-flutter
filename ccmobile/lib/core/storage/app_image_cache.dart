import 'package:file/file.dart' hide FileSystem;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import '../data_saver/usage_meter.dart';

/// Photos, video thumbnails and avatars kept on the phone: downloaded once,
/// shown from the file after that, also after the app is closed. Unlike the
/// package default (200 files in the temporary folder, which the system
/// empties when it needs space), this keeps up to [maxFiles] files for a year
/// in Application Support. Keys are storage paths (StorageImage, Avatar).
final appImageCache = CacheManager(
  Config(
    _key,
    stalePeriod: const Duration(days: 365),
    maxNrOfCacheObjects: maxFiles,
    fileSystem: _SupportFileSystem(_key),
    fileService: CountingFileService(),
  ),
);

const _key = 'chitchat_images';
const maxFiles = 6000;

class _SupportFileSystem implements FileSystem {
  _SupportFileSystem(this._name) : _dir = _create(_name);
  final String _name;
  final Future<Directory> _dir;

  static Future<Directory> _create(String name) async {
    final base = await getApplicationSupportDirectory();
    final dir = const LocalFileSystem().directory('${base.path}/$name');
    await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<File> createFile(String name) async {
    final dir = await _dir;
    if (!await dir.exists()) await _create(_name);
    return dir.childFile(name);
  }
}

/// The chat id inside a Firebase Storage download link (`.../o/chats%2F{id}%2F..`).
String? chatIdFromDownloadUrl(String url) {
  try {
    for (final seg in Uri.parse(url).pathSegments) {
      if (seg.startsWith('chats/')) {
        final parts = seg.split('/');
        if (parts.length > 2) return parts[1];
      }
    }
  } catch (_) {}
  return null;
}

/// Downloads photos like the default, and tells the usage meter how many
/// bytes came over the network (My ChitChat usage).
class CountingFileService extends HttpFileService {
  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    final res = await super.get(url, headers: headers);
    if (res.statusCode != 200) return res;
    return _CountingResponse(res, chatIdFromDownloadUrl(url));
  }
}

class _CountingResponse implements FileServiceResponse {
  _CountingResponse(this._inner, this._chatId);
  final FileServiceResponse _inner;
  final String? _chatId;

  @override
  Stream<List<int>> get content async* {
    var total = 0;
    try {
      await for (final chunk in _inner.content) {
        total += chunk.length;
        yield chunk;
      }
    } finally {
      UsageMeter.instance.recordReceived(UsageKind.photo, total, chatId: _chatId);
    }
  }

  @override
  int? get contentLength => _inner.contentLength;
  @override
  int get statusCode => _inner.statusCode;
  @override
  DateTime get validTill => _inner.validTill;
  @override
  String? get eTag => _inner.eTag;
  @override
  String get fileExtension => _inner.fileExtension;
}
