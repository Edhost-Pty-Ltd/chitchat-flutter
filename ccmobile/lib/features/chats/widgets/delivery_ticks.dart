import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../domain/chat_models.dart';

/// Clock (sending), one tick (sent), two grey (delivered), two blue (read).
class DeliveryTicks extends StatelessWidget {
  const DeliveryTicks(this.state, {super.key, this.size = 16, this.onDark = false});
  final MessageDeliveryState state;
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final grey = onDark ? Colors.white70 : Theme.of(context).colorScheme.onSurfaceVariant;
    final (icon, colour, label) = switch (state) {
      MessageDeliveryState.sending => (Ionicons.timeOutline, grey, 'Sending'),
      MessageDeliveryState.sent => (Ionicons.checkmark, grey, 'Sent'),
      MessageDeliveryState.delivered => (Ionicons.checkmarkDone, grey, 'Delivered'),
      MessageDeliveryState.read => (Ionicons.checkmarkDone, onDark ? const Color(0xFF9ED8FF) : AppColors.read, 'Read'),
      MessageDeliveryState.failed => (Ionicons.alertCircleOutline, AppColors.danger, 'Not sent'),
    };
    return Semantics(label: label, child: Icon(icon, size: size, color: colour));
  }
}
