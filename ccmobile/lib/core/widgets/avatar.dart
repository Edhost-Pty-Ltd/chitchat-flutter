import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../storage/media_service.dart';
import '../theme/app_colors.dart';
import '../utils/formatters.dart';
import '../storage/app_image_cache.dart';

/// Circular avatar from a Storage path. Shows initials (or an icon) while
/// loading, when there is no photo, or when privacy hides it.
class Avatar extends ConsumerWidget {
  const Avatar({
    super.key,
    required this.name,
    this.photoPath,
    this.size = 48,
    this.isGroup = false,
    this.online = false,
    this.heroTag,
  });

  final String name;
  final String? photoPath;
  final double size;
  final bool isGroup;
  final bool online;
  final Object? heroTag;

  static const _palette = [
    Color(0xFF3E92CC), Color(0xFF0A2463), Color(0xFF2A9D8F), Color(0xFF8E5CD9),
    Color(0xFFE76F51), Color(0xFF1E88E5), Color(0xFF43A047), Color(0xFFD81B60),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colour = _palette[name.hashCode.abs() % _palette.length];
    final label = initials(name);
    // When the user has not uploaded a photo, always show the person / group
    // icon — never initials for the no-photo state. Initials only appear
    // while a real photo is loading (they are replaced as soon as the image
    // arrives). This matches WhatsApp's behaviour.
    Widget placeholder = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: colour.withValues(alpha: 0.14), shape: BoxShape.circle),
      child: photoPath == null
          ? Icon(isGroup ? Icons.groups_rounded : Icons.person_rounded, color: colour, size: size * 0.55)
          : (label.isEmpty || isGroup
              ? Icon(isGroup ? Icons.groups_rounded : Icons.person_rounded, color: colour, size: size * 0.55)
              : Text(label, style: TextStyle(color: colour, fontWeight: FontWeight.w700, fontSize: size * 0.36))),
    );

    Widget image = placeholder;
    if (photoPath != null) {
      final url = ref.watch(storageUrlProvider(photoPath!)).value;
      if (url != null) {
        image = ClipOval(
          child: CachedNetworkImage(
            imageUrl: url,
            cacheKey: photoPath,
            cacheManager: appImageCache,
            width: size,
            height: size,
            fit: BoxFit.cover,
            placeholder: (_, _) => placeholder,
            errorWidget: (_, _, _) => placeholder,
          ),
        );
      }
    }
    if (heroTag != null) image = Hero(tag: heroTag!, child: image);

    return Semantics(
      label: isGroup ? 'Group photo for $name' : 'Profile photo for $name',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            image,
            if (online)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: size * 0.28,
                  height: size * 0.28,
                  decoration: BoxDecoration(
                    color: AppColors.success,
                    shape: BoxShape.circle,
                    border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
