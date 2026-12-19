import 'package:material_ui/material_ui.dart';

import '../../media/widgets/storage_image.dart';
import '../domain/status_models.dart';

/// Square preview of one status (text card, photo, video or voice), used by
/// My status, the Updates rings and the Status archive grid. The parent
/// sizes and clips it.
class StatusThumb extends StatelessWidget {
  const StatusThumb({super.key, required this.item, this.textSize = 9});

  final StatusItem item;

  /// Font size for text statuses (small rings vs archive tiles).
  final double textSize;

  @override
  Widget build(BuildContext context) {
    switch (item.type) {
      case StatusType.text:
        return ColoredBox(
          color: Color(item.backgroundColor ?? kStatusColours.first.bg),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(textSize * 0.6),
              child: Text(
                item.text ?? '',
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(item.textColor ?? 0xFFFFFFFF),
                  fontSize: textSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        );
      case StatusType.voice:
        return ColoredBox(
          color: Color(item.backgroundColor ?? kStatusColours.first.bg),
          child: Icon(Icons.mic_rounded, color: Colors.white, size: textSize * 2.6),
        );
      case StatusType.image:
        return item.mediaPath == null
            ? const ColoredBox(color: Colors.black87)
            : StorageImage(item.mediaPath!, fit: BoxFit.cover);
      case StatusType.video:
        return Stack(fit: StackFit.expand, children: [
          if (item.thumbPath != null)
            StorageImage(item.thumbPath!, fit: BoxFit.cover)
          else
            const ColoredBox(color: Color(0xFF1C1C1E)),
          Center(
            child: Icon(
              Icons.play_circle_fill_rounded,
              color: Colors.white.withValues(alpha: 0.9),
              size: textSize * 2.6,
            ),
          ),
        ]);
    }
  }
}
