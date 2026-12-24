import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:material_ui/material_ui.dart';

/// Swipe a row left to reveal a red Delete (WhatsApp). Used instead of
/// delete buttons. [onDelete] should ask for confirmation when needed.
class SwipeToDelete extends StatelessWidget {
  const SwipeToDelete({super.key, required this.child, required this.onDelete, this.label = 'Delete', this.icon = Icons.delete_outline_rounded});

  final Widget child;
  final VoidCallback onDelete;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Slidable(
        groupTag: 'swipe-delete',
        endActionPane: ActionPane(
          motion: const DrawerMotion(),
          extentRatio: 0.24,
          children: [
            SlidableAction(
              onPressed: (_) => onDelete(),
              backgroundColor: const Color(0xFFE5253B),
              foregroundColor: Colors.white,
              icon: icon,
              label: label,
            ),
          ],
        ),
        child: child,
      );
}
