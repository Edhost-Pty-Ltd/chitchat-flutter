import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import '../utils/formatters.dart';

/// What a photo or video shows while it is not downloaded: "Tap to download
/// · 2.3 MB" on a soft gradient (Settings > Storage and data decides what
/// downloads by itself). Used in chat bubbles and albums.
class DownloadPlaceholder extends StatelessWidget {
  const DownloadPlaceholder({
    super.key,
    required this.bytes,
    required this.width,
    required this.height,
    this.isVideo = false,
    this.onTap,
  });

  final int? bytes;
  final double width;
  final double height;
  final bool isVideo;

  /// Null: the tile itself is not tappable (the bubble opens the media).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final size = fileSizeLabel(bytes);
    final compact = width < 130 || height < 130;
    final label = isVideo ? 'Tap to play' : 'Tap to download';
    final body = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [scheme.surfaceContainerHigh, scheme.surfaceContainerHighest]
              : [scheme.surfaceContainerHighest, scheme.surfaceContainer],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 8,
            top: 8,
            child: Icon(isVideo ? Ionicons.videocamOutline : Ionicons.imageOutline, size: 16, color: scheme.onSurfaceVariant),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: compact ? 34 : 52,
                  height: compact ? 34 : 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.surface.withValues(alpha: dark ? 0.55 : 0.8),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Icon(
                    isVideo ? Icons.play_arrow_rounded : Icons.arrow_downward_rounded,
                    size: compact ? 20 : 28,
                    color: scheme.onSurface,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(height: 10),
                  Text(
                    size.isEmpty ? label : '$label · $size',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label: size.isEmpty ? label : '$label, $size',
      child: onTap == null ? body : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body),
    );
  }
}
