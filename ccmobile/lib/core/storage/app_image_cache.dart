import 'package:file/file.dart' hide FileSystem;
import 'package:file/local.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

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
