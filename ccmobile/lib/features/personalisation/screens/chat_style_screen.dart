import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/chat_background.dart';
import '../domain/chat_style.dart';
import '../providers/personalisation_providers.dart';
import '../widgets/phone_preview.dart';
import '../widgets/swatch.dart';

/// Bubble colours, corners and text size. With a [chatId] it is that chat's
/// "Chat theme"; without, it is the default for every chat.
class ChatStyleScreen extends ConsumerStatefulWidget {
  const ChatStyleScreen({super.key, this.chatId});
  final String? chatId;

  @override
  ConsumerState<ChatStyleScreen> createState() => _ChatStyleScreenState();
}

class _ChatStyleScreenState extends ConsumerState<ChatStyleScreen> {
  late ChatStyle _style = ref.read(chatStyleProvider).forChat(widget.chatId ?? ChatStyleController.global);

  String get _scope => widget.chatId ?? ChatStyleController.global;

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(chatStyleProvider);
    final bgs = ref.watch(chatBackgroundProvider);
    final bg = BackgroundPreset.byId(bgs.forChat(_scope));
    final hasOverride = widget.chatId != null && saved.perChat.containsKey(widget.chatId);
    final changed = _style != saved.forChat(_scope);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.chatId == null ? 'Chat style' : 'Chat theme')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.xl),
        children: [
          PhonePreview(style: _style, background: bg, dim: bgs.dim, height: 300),
          const SizedBox(height: Gap.md),
          const SectionHeader('Your bubbles'),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 12,
            children: [
              SwatchChoice(
                key: const ValueKey('bubble-default'),
                label: 'Theme',
                selected: _style.outgoingId == null,
                onTap: () => setState(() => _style = _style.copyWith(outgoingId: null)),
                colors: [theme.colorScheme.primary.withValues(alpha: 0.25)],
              ),
              for (final c in BubbleColor.all)
                SwatchChoice(
                  key: ValueKey('bubble-${c.id}'),
                  label: c.name,
                  selected: _style.outgoingId == c.id,
                  onTap: () => setState(() => _style = _style.copyWith(outgoingId: c.id)),
                  colors: [c.color],
                ),
            ],
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Gradient'),
            subtitle: const Text('Fade into a deeper shade'),
            value: _style.gradient,
            onChanged: _style.outgoingId == null ? null : (v) => setState(() => _style = _style.copyWith(gradient: v)),
          ),
          const SectionHeader('Their bubbles'),
          _Segments<IncomingBubble>(
            value: _style.incoming,
            options: const {IncomingBubble.classic: 'Classic', IncomingBubble.tinted: 'Tinted', IncomingBubble.outlined: 'Outlined'},
            onChanged: (v) => setState(() => _style = _style.copyWith(incoming: v)),
          ),
          const SectionHeader('Corners'),
          _Segments<BubbleCorners>(
            value: _style.corners,
            options: const {BubbleCorners.rounded: 'Rounded', BubbleCorners.soft: 'Soft', BubbleCorners.sharp: 'Sharp'},
            onChanged: (v) => setState(() => _style = _style.copyWith(corners: v)),
          ),
          const SectionHeader('Text size'),
          Row(
            children: [
              const Text('A', style: TextStyle(fontSize: 13)),
              Expanded(
                child: Slider(
                  value: _style.textScale,
                  min: ChatStyle.minScale,
                  max: ChatStyle.maxScale,
                  divisions: 10,
                  onChanged: (v) => setState(() => _style = _style.copyWith(textScale: v)),
                ),
              ),
              const Text('A', style: TextStyle(fontSize: 22)),
            ],
          ),
          const SizedBox(height: Gap.lg),
          FilledButton(
            onPressed: changed
                ? () async {
                    await ref.read(chatStyleProvider.notifier).set(_scope, _style);
                    if (context.mounted) Navigator.of(context).maybePop();
                  }
                : null,
            child: Text(widget.chatId == null ? 'Save' : 'Use for this chat'),
          ),
          if (hasOverride)
            TextButton(
              onPressed: () async {
                await ref.read(chatStyleProvider.notifier).clearChat(widget.chatId!);
                if (context.mounted) Navigator.of(context).maybePop();
              },
              child: const Text('Use my default style'),
            ),
          if (widget.chatId == null && _style != ChatStyle.standard)
            TextButton(onPressed: () => setState(() => _style = ChatStyle.standard), child: const Text('Reset to standard')),
        ],
      ),
    );
  }
}

class _Segments<T> extends StatelessWidget {
  const _Segments({required this.value, required this.options, required this.onChanged});
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [for (final e in options.entries) ButtonSegment(value: e.key, label: Text(e.value))],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}
