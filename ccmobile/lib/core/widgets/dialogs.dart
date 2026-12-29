import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../errors/app_exception.dart';
import '../theme/app_colors.dart';
import 'glass_menu.dart';

export 'glass_menu.dart' show GlassAnchor, GlassMenuButton, GlassMenuItem, anchorOf, showGlassMenu, showGlassSheet;

/// iOS and macOS get Cupertino dialogs, sheets and pickers; Android gets Material.
bool get isCupertino =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'OK',
  bool destructive = false,
}) async {
  if (destructive) HapticFeedback.mediumImpact();
  final result = await showAdaptiveDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog.adaptive(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        _action(ctx, 'Cancel', () => Navigator.pop(ctx, false)),
        _action(
          ctx,
          confirmLabel,
          () => Navigator.pop(ctx, true),
          destructive: destructive,
          isDefault: !destructive,
        ),
      ],
    ),
  );
  return result ?? false;
}

Widget _action(
  BuildContext context,
  String label,
  VoidCallback onPressed, {
  bool destructive = false,
  bool isDefault = false,
}) {
  if (isCupertino) {
    return CupertinoDialogAction(
      onPressed: onPressed,
      isDestructiveAction: destructive,
      isDefaultAction: isDefault,
      child: Text(label),
    );
  }
  return TextButton(
    onPressed: onPressed,
    style: destructive
        ? TextButton.styleFrom(foregroundColor: AppColors.danger)
        : null,
    child: Text(label),
  );
}

/// The app's ScaffoldMessenger, for toasts raised outside any screen
/// (background status uploads). Installed on MaterialApp in app.dart.
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showSnack(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  if (error) HapticFeedback.heavyImpact();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.danger : null,
      ),
    );
}

void showError(BuildContext context, Object error) {
  final e = AppException.from(error);
  // Privacy > Who can message me refused a new chat: say so plainly, not as a glitch.
  if (e.detailCode == 'MESSAGES_CONTACTS_ONLY' || e.detailCode == 'MESSAGES_NOBODY') {
    showAlert(
      context,
      title: "Can't start this chat",
      message: e.detailCode == 'MESSAGES_NOBODY'
          ? '${e.message}. Their privacy settings do not allow new chats right now.'
          : '${e.message}. Ask them to add your number to their contacts, then try again.',
    );
    return;
  }
  showSnack(context, e.message, error: true);
}

/// Run an async action with a blocking progress dialog; shows the error if it fails.
Future<T?> runWithProgress<T>(
  BuildContext context,
  Future<T> Function() action, {
  String label = 'Please wait...',
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  showAdaptiveDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: isCupertino
          ? CupertinoAlertDialog(
              content: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CupertinoActivityIndicator(radius: 14),
                    const SizedBox(height: 12),
                    Text(label),
                  ],
                ),
              ),
            )
          : AlertDialog(
              content: Row(
                children: [
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(width: 20),
                  Expanded(child: Text(label)),
                ],
              ),
            ),
    ),
  );
  try {
    final result = await action();
    navigator.pop();
    return result;
  } catch (e) {
    navigator.pop();
    if (context.mounted) showError(context, e);
    return null;
  }
}

/// Single-line text prompt.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? initial,
  String? hint,
  int maxLength = 100,
  String confirmLabel = 'Save',
}) {
  final controller = TextEditingController(text: initial);
  return showAdaptiveDialog<String>(
    context: context,
    builder: (ctx) => isCupertino
        ? CupertinoAlertDialog(
            title: Text(title),
            content: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: CupertinoTextField(
                controller: controller,
                autofocus: true,
                maxLength: maxLength,
                placeholder: hint,
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
              ),
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: () => Navigator.pop(ctx, controller.text.trim()),
                child: Text(confirmLabel),
              ),
            ],
          )
        : AlertDialog(
            title: Text(title),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLength: maxLength,
              decoration: InputDecoration(hintText: hint),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, controller.text.trim()),
                child: Text(confirmLabel),
              ),
            ],
          ),
  );
}

/// One option in [showChoiceSheet].
class Choice<T> {
  const Choice(this.value, this.label, {this.icon, this.destructive = false});
  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;
}

/// A list of actions, WhatsApp style on both platforms: a liquid-glass menu
/// that pops out next to the button that opened it ([anchor], or the round
/// button just tapped), otherwise the glass "More" sheet.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  Widget? leading,
  Rect? anchor,
  required List<Choice<T>> choices,
}) {
  final items = [
    for (var i = 0; i < choices.length; i++)
      GlassMenuItem<T>(
        choices[i].value,
        choices[i].label,
        icon: choices[i].icon,
        destructive: choices[i].destructive,
        // Destructive actions sit under a separator, like WhatsApp.
        groupStart: i > 0 && choices[i].destructive && !choices[i - 1].destructive,
      ),
  ];
  final at = anchor ?? GlassAnchor.take();
  if (at != null && title == null && message == null) {
    return showGlassMenu<T>(context, anchor: at, items: items);
  }
  return showGlassSheet<T>(context, title: title, message: message, leading: leading, items: items);
}

/// Date, time or both: CupertinoDatePicker wheels on iOS, Material pickers on Android.
Future<DateTime?> pickDateTime(
  BuildContext context, {
  required DateTime initial,
  DateTime? first,
  DateTime? last,
  bool date = true,
  bool time = true,
}) async {
  final firstDate = first ?? DateTime.now().subtract(const Duration(days: 1));
  final lastDate = last ?? DateTime.now().add(const Duration(days: 365 * 2));
  if (isCupertino) {
    var value = initial.isBefore(firstDate) ? firstDate : initial;
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Container(
        height: 300,
        color: CupertinoColors.systemBackground.resolveFrom(ctx),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CupertinoButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  CupertinoButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text(
                      'Done',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: CupertinoDatePicker(
                  initialDateTime: value,
                  minimumDate: date ? firstDate : null,
                  maximumDate: date ? lastDate : null,
                  mode: date && time
                      ? CupertinoDatePickerMode.dateAndTime
                      : date
                      ? CupertinoDatePickerMode.date
                      : CupertinoDatePickerMode.time,
                  onDateTimeChanged: (v) => value = v,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ok == true ? value : null;
  }
  var result = initial;
  if (date) {
    final d = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(firstDate) ? firstDate : initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (d == null) return null;
    result = DateTime(d.year, d.month, d.day, result.hour, result.minute);
  }
  if (time) {
    if (!context.mounted) return null;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (t == null) return null;
    result = DateTime(result.year, result.month, result.day, t.hour, t.minute);
  }
  return result;
}

/// The single "OK" button of an informational adaptive dialog.
Widget adaptiveOk(BuildContext context) =>
    _action(context, 'OK', () => Navigator.pop(context), isDefault: true);

/// One-button alert (RN Alert.alert(title, message)).
Future<void> showAlert(
  BuildContext context, {
  required String title,
  String? message,
}) => showAdaptiveDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog.adaptive(
    title: Text(title),
    content: message == null ? null : Text(message),
    actions: [adaptiveOk(ctx)],
  ),
);
