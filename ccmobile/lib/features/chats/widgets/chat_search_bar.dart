import 'dart:async';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

/// The chat header while searching: a text field, "3 of 12", and arrows to
/// jump between matches (up: older, down: newer).
class ChatSearchBar extends StatefulWidget implements PreferredSizeWidget {
  const ChatSearchBar({
    super.key,
    required this.onQuery,
    required this.onClose,
    required this.onOlder,
    required this.onNext,
    required this.position,
    required this.total,
  });

  /// The text, after a short pause in typing.
  final ValueChanged<String> onQuery;
  final VoidCallback onClose;
  final VoidCallback onOlder;
  final VoidCallback onNext;

  /// Which match is shown (1-based), 0 when there is none.
  final int position;
  final int total;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  State<ChatSearchBar> createState() => _ChatSearchBarState();
}

class _ChatSearchBarState extends State<ChatSearchBar> {
  final _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => widget.onQuery(v.trim()));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final typed = _controller.text.trim().isNotEmpty;
    final has = widget.total > 0;
    return Material(
      color: dark ? scheme.surface.withValues(alpha: 0.96) : const Color(0xFFF6F6F6).withValues(alpha: 0.97),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Close search',
                  icon: const Icon(Ionicons.chevronBack, size: 26),
                  onPressed: widget.onClose,
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _changed,
                    onSubmitted: (v) {
                      _debounce?.cancel();
                      widget.onQuery(v.trim());
                    },
                    decoration: InputDecoration(
                      hintText: 'Search in this chat',
                      filled: true,
                      fillColor: dark ? const Color(0xFF1F2633) : Colors.white,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                      suffixIcon: typed
                          ? IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Ionicons.closeCircle, size: 18),
                              onPressed: () {
                                _controller.clear();
                                _debounce?.cancel();
                                widget.onQuery('');
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                  ),
                ),
                if (typed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      has ? '${widget.position} of ${widget.total}' : 'No results',
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                    ),
                  ),
                IconButton(
                  tooltip: 'Older match',
                  icon: const Icon(Ionicons.chevronUp, size: 22),
                  onPressed: has && widget.position < widget.total ? widget.onOlder : null,
                ),
                IconButton(
                  tooltip: 'Newer match',
                  icon: const Icon(Ionicons.chevronDown, size: 22),
                  onPressed: has && widget.position > 1 ? widget.onNext : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
