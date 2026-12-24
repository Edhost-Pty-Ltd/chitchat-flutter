import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../chats/data/chat_repository.dart';
import '../../chats/screens/chat_screen.dart';
import '../providers/call_controller.dart';
import '../screens/call_screen.dart';

/// Tells the call screen it is in the desktop call window: it then uses the
/// WhatsApp-for-Mac layout (centred caller, slim toolbar) and its chat button
/// opens the conversation beside the call.
class DesktopCallScope extends InheritedWidget {
  const DesktopCallScope({super.key, required this.chatOpen, required this.canChat, required this.onToggleChat, required super.child});
  final bool chatOpen;
  final bool canChat;
  final VoidCallback onToggleChat;

  static DesktopCallScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DesktopCallScope>();

  @override
  bool updateShouldNotify(DesktopCallScope old) => old.chatOpen != chatOpen || old.canChat != canChat;
}

/// The direct chat with the person on the call (opened beside the call).
final _callChatProvider = FutureProvider.autoDispose.family<String, String>(
  (ref, otherUid) => ref.read(chatRepositoryProvider).openDirectChat(otherUid),
);

/// Desktop and wide browser windows: the call as a floating window inside
/// the app (WhatsApp for Mac), with its own title bar to drag it around and
/// the three window buttons:
///   red     end the call
///   yellow  minimise to the call banner (keep using the app)
///   green   fill the app window / back to the floating size
/// Double-clicking the title bar does the same as green.
class DesktopCallPanel extends ConsumerStatefulWidget {
  const DesktopCallPanel({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<DesktopCallPanel> createState() => _DesktopCallPanelState();
}

class _DesktopCallPanelState extends ConsumerState<DesktopCallPanel> {
  static const _titleBar = 34.0;
  static const _margin = 12.0;
  static const _chatWidth = 360.0;
  Offset? _pos;
  bool _max = false;
  bool _chat = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(callControllerProvider);
    final video = (session?.isVideo ?? false) || (session?.cameraEnabled ?? false);
    final title = session?.otherName ?? 'Call';
    // The chat beside the call: 1:1 calls (a group call has no single chat).
    final canChat = session != null && session.participants.length <= 2 && session.otherUid.isNotEmpty;
    final chatOpen = _chat && canChat;
    final chatId = chatOpen ? ref.watch(_callChatProvider(session.otherUid)).value : null;
    return LayoutBuilder(builder: (context, box) {
      final area = Size(box.maxWidth, box.maxHeight);
      final callSize = video ? const Size(780, 520) : const Size(620, 460);
      final wanted = Size(callSize.width + (chatOpen ? _chatWidth : 0), callSize.height);
      final size = _max
          ? Size(area.width - 2 * _margin, area.height - 2 * _margin)
          : Size(
              wanted.width.clamp(300.0, area.width - 2 * _margin),
              wanted.height.clamp(360.0, area.height - 2 * _margin),
            );
      Offset clampPos(Offset p) => Offset(
            p.dx.clamp(_margin, (area.width - size.width - _margin).clamp(_margin, double.infinity)),
            p.dy.clamp(_margin, (area.height - size.height - _margin).clamp(_margin, double.infinity)),
          );
      final pos = _max
          ? const Offset(_margin, _margin)
          : clampPos(_pos ?? Offset((area.width - size.width) / 2, (area.height - size.height) / 2));
      final chatW = chatOpen ? _chatWidth.clamp(0.0, size.width * 0.5) : 0.0;
      final body = Size(size.width - chatW, size.height - _titleBar);
      final mq = MediaQuery.of(context);

      return Stack(children: [
        AnimatedPositioned(
          duration: _pos == null || _max ? const Duration(milliseconds: 180) : Duration.zero,
          curve: Curves.easeOutCubic,
          left: pos.dx,
          top: pos.dy,
          width: size.width,
          height: size.height,
          child: Material(
            color: Colors.black,
            elevation: 28,
            shadowColor: Colors.black,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xFF3A3A3A)),
            ),
            child: Column(children: [
              _TitleBar(
                height: _titleBar,
                title: title,
                maximised: _max,
                onDrag: (d) {
                  if (_max) return;
                  setState(() => _pos = clampPos(pos + d));
                },
                onClose: () => ref.read(callControllerProvider.notifier).hangUp(),
                onMinimise: () => minimizeCall(context, ref),
                onZoom: () => setState(() => _max = !_max),
              ),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    // The call screen lays out for its part of the window, not
                    // the whole app (its draggable self-view keeps inside it).
                    child: MediaQuery(
                      data: mq.copyWith(
                        size: body,
                        padding: EdgeInsets.zero,
                        viewPadding: EdgeInsets.zero,
                        viewInsets: EdgeInsets.zero,
                      ),
                      child: DesktopCallScope(
                        chatOpen: chatOpen,
                        canChat: canChat,
                        onToggleChat: () => setState(() => _chat = !_chat),
                        child: widget.child,
                      ),
                    ),
                  ),
                  if (chatOpen)
                    SizedBox(
                      width: chatW,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(border: Border(left: BorderSide(color: Color(0xFF2E2E2E)))),
                        child: chatId == null
                            ? const Center(child: CircularProgressIndicator.adaptive())
                            : MediaQuery(
                                data: mq.copyWith(
                                  size: Size(chatW, body.height),
                                  padding: EdgeInsets.zero,
                                  viewPadding: EdgeInsets.zero,
                                ),
                                child: ChatScreen(chatId: chatId, embedded: true),
                              ),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ]);
    });
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.height,
    required this.title,
    required this.maximised,
    required this.onDrag,
    required this.onClose,
    required this.onMinimise,
    required this.onZoom,
  });
  final double height;
  final String title;
  final bool maximised;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onClose;
  final VoidCallback onMinimise;
  final VoidCallback onZoom;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: maximised ? MouseCursor.defer : SystemMouseCursors.move,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => onDrag(d.delta),
        onDoubleTap: onZoom,
        child: Container(
          height: height,
          color: const Color(0xFF1E1E1E),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Stack(alignment: Alignment.center, children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFBDBDBD), fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: _WindowButtons(onClose: onClose, onMinimise: onMinimise, onZoom: onZoom, maximised: maximised),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The three macOS-style buttons; their symbols show on hover.
class _WindowButtons extends StatefulWidget {
  const _WindowButtons({required this.onClose, required this.onMinimise, required this.onZoom, required this.maximised});
  final VoidCallback onClose;
  final VoidCallback onMinimise;
  final VoidCallback onZoom;
  final bool maximised;

  @override
  State<_WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<_WindowButtons> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    Widget dot(Color c, IconData icon, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          waitDuration: const Duration(milliseconds: 500),
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: 13,
              height: 13,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              child: _hover ? Icon(icon, size: 9, color: Colors.black.withValues(alpha: 0.6)) : null,
            ),
          ),
        );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        dot(const Color(0xFFFF5F57), Icons.close_rounded, 'End call', widget.onClose),
        dot(const Color(0xFFFEBC2E), Icons.remove_rounded, 'Minimise', widget.onMinimise),
        dot(
          const Color(0xFF28C840),
          widget.maximised ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
          widget.maximised ? 'Restore' : 'Maximise',
          widget.onZoom,
        ),
      ]),
    );
  }
}
