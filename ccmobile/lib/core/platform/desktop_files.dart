import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'platform_info.dart';

/// Opening and saving files where the phone plugins are missing.
abstract final class DesktopFiles {
  /// Open a downloaded file in its default app. Windows / Linux: the shell
  /// (open_filex has no code there). True when something opened it.
  static Future<bool> open(String path) async {
    if (PlatformInfo.lacksApplePlugins) {
      return launchUrl(Uri.file(path), mode: LaunchMode.externalApplication);
    }
    final result = await OpenFilex.open(path);
    return result.type == ResultType.done;
  }

  /// Whether "Save" goes to the photo library (phones, macOS) or to the
  /// Downloads folder (Windows / Linux, no photo_manager there).
  static bool get savesToDownloads => PlatformInfo.lacksApplePlugins;

  /// Copy into Downloads/ChitChat and return the copy. Name clashes get
  /// " (1)", " (2)"… like a browser download.
  static Future<File> saveToDownloads(File file, {String? name}) async {
    final base = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}ChitChat');
    await dir.create(recursive: true);
    final own = file.uri.pathSegments.last;
    final ownExt = own.contains('.') ? own.substring(own.lastIndexOf('.')) : '';
    final fileName = name == null ? own : (name.contains('.') ? name : '$name$ownExt');
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    var target = File('${dir.path}${Platform.pathSeparator}$fileName');
    for (var i = 1; await target.exists(); i++) {
      target = File('${dir.path}${Platform.pathSeparator}$stem ($i)$ext');
    }
    return file.copy(target.path);
  }
}
