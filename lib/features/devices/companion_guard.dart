import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/firebase/firebase_providers.dart';
import '../../core/widgets/dialogs.dart';

/// Owner-only actions on a linked companion show the RN notice and stop.
/// Returns true when the action must not continue.
Future<bool> blockIfCompanion(BuildContext context, String action) async {
  final companion = ProviderScope.containerOf(context, listen: false).read(isCompanionProvider);
  if (!companion) return false;
  await showAlert(
    context,
    title: 'Managed on your primary device',
    message: "You can't $action from a companion device. Open ChitChat on the phone you signed in with to do this.",
  );
  return true;
}
