import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_spacing.dart';
import '../data/gif_service.dart';
import '../domain/gif.dart';

/// Trending GIFs and a search box (Tenor). Shows a clear message when no API
/// key is configured, instead of an empty grid.
class GifPicker extends ConsumerStatefulWidget {
  const GifPicker({super.key, required this.onPick, this.autofocus = false});
  final ValueChanged<Gif> onPick;
  final bool autofocus;

  @override
  ConsumerState<GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends ConsumerState<GifPicker> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  final _items = <Gif>[];
  String? _next;
  String _query = '';
  bool _loading = false;
  bool _done = false;
  String? _error;

  /// Bumped on every new search so a slow, older answer is dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) unawaited(_load());
    });
    if (ref.read(gifServiceProvider).configured) unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (_loading || _done)) return;
    final service = ref.read(gifServiceProvider);
    if (!service.configured) return;
    final gen = reset ? ++_generation : _generation;
    final query = _query;
    setState(() {
      if (reset) {
        _items.clear();
        _next = null;
        _done = false;
      }
      _loading = true;
      _error = null;
    });
    try {
      final page = query.isEmpty ? await service.trending(next: reset ? null : _next) : await service.search(query, next: reset ? null : _next);
      if (!mounted || gen != _generation) return;
      setState(() {
        final seen = {for (final g in _items) g.id};
        _items.addAll(page.items.where((g) => seen.add(g.id)));
        _next = page.next;
        _done = page.next == null || page.items.isEmpty;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _error = AppException.from(e).message;
        _loading = false;
      });
    }
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      final q = value.trim();
      if (q == _query) return;
      _query = q;
      unawaited(_load(reset: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(gifServiceProvider);
    final scheme = Theme.of(context).colorScheme;
    if (!service.configured) return const GifNotSetUp();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.sm),
          child: TextField(
            controller: _search,
            autofocus: widget.autofocus,
            textInputAction: TextInputAction.search,
            onChanged: _onChanged,
            onSubmitted: (v) {
              _debounce?.cancel();
              _query = v.trim();
              unawaited(_load(reset: true));
            },
            decoration: InputDecoration(
              hintText: 'Search GIFs',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _query = '';
                        setState(() {});
                        unawaited(_load(reset: true));
                      },
                    ),
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.full), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(child: _grid(context)),
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.sm),
          child: Text('Powered by Tenor', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
        ),
      ],
    );
  }

  Widget _grid(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_items.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator.adaptive());
      if (_error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(Gap.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, textAlign: TextAlign.center),
                Gap.h12,
                OutlinedButton(onPressed: () => unawaited(_load(reset: true)), child: const Text('Try again')),
              ],
            ),
          ),
        );
      }
      return Center(
        child: Text(_query.isEmpty ? 'No GIFs right now' : 'No GIFs found for "$_query"', style: TextStyle(color: scheme.onSurfaceVariant)),
      );
    }
    // Two columns, each new GIF goes under the shorter one.
    final left = <Gif>[];
    final right = <Gif>[];
    var lh = 0.0;
    var rh = 0.0;
    for (final g in _items) {
      final h = 1 / g.aspectRatio;
      if (lh <= rh) {
        left.add(g);
        lh += h;
      } else {
        right.add(g);
        rh += h;
      }
    }
    Widget column(List<Gif> list) => Expanded(
          child: Column(children: [for (final g in list) _Tile(gif: g, onTap: () => widget.onPick(g))]),
        );
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
      child: Column(
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [column(left), column(right)]),
          if (_loading) const Padding(padding: EdgeInsets.all(Gap.lg), child: CircularProgressIndicator.adaptive()),
          if (_error != null && !_loading)
            Padding(
              padding: const EdgeInsets.all(Gap.md),
              child: TextButton(onPressed: () => unawaited(_load()), child: Text('$_error Tap to retry.')),
            ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.gif, required this.onTap});
  final Gif gif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Semantics(
        button: true,
        label: gif.description.isEmpty ? 'Send GIF' : 'Send GIF: ${gif.description}',
        child: GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.sm),
            child: AspectRatio(
              aspectRatio: gif.aspectRatio,
              child: CachedNetworkImage(
                imageUrl: gif.previewUrl,
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 120),
                placeholder: (_, _) => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                errorWidget: (_, _, _) => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown instead of the grid when the build has no Tenor API key.
class GifNotSetUp extends StatelessWidget {
  const GifNotSetUp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.gif_box_outlined, size: 44, color: theme.colorScheme.onSurfaceVariant),
            Gap.h12,
            Text('GIFs are not set up yet', style: theme.textTheme.titleMedium),
            Gap.h8,
            Text(
              'This version of the app has no GIF service key. Stickers and emoji still work.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
