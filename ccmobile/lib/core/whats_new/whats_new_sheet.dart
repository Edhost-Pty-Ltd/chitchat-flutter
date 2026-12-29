import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/brand_config.dart';
import '../firebase/firebase_providers.dart';
import '../widgets/app_sheet.dart';
import 'whats_new_registry.dart';
import 'whats_new_store.dart';

bool _shownThisLaunch = false;

/// After sign-in, once per launch: show the features this person has not
/// seen yet. Returns true when the sheet is going to show, so the caller can
/// skip other prompts in the same launch.
bool maybeShowWhatsNew(BuildContext context, WidgetRef ref) {
  if (_shownThisLaunch) return false;
  // Not signed in yet (or a linked computer that follows the phone): wait.
  if (ref.read(currentUidProvider) == null) return false;
  final brand = ref.read(brandProvider);
  final store = ref.read(whatsNewStoreProvider);
  final unseen = store.unseen(isBusiness: brand.isBusiness);
  if (unseen.isEmpty) return false;
  _shownThisLaunch = true;
  final features = [for (final r in unseen) ...r.features];
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!context.mounted) return;
    final route = await showAppSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WhatsNewSheet(
        appName: brand.appName,
        releaseTitle: unseen.first.release.title,
        features: features,
      ),
    );
    // Closing the sheet any way counts as seen: it never comes back.
    await store.markSeen(features.map((f) => f.id));
    if (route != null && context.mounted) context.push(route);
  });
  return true;
}

/// Hero header plus swipeable feature cards. Pops with the feature's route
/// when "Try it" is tapped, or with null for "Got it".
class WhatsNewSheet extends StatefulWidget {
  const WhatsNewSheet({super.key, required this.appName, required this.releaseTitle, required this.features});

  final String appName;
  final String releaseTitle;
  final List<WhatsNewFeature> features;

  @override
  State<WhatsNewSheet> createState() => _WhatsNewSheetState();
}

class _WhatsNewSheetState extends State<WhatsNewSheet> {
  final _pages = PageController(viewportFraction: 0.9);
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final fs = widget.features;
    return LayoutBuilder(builder: (context, box) {
      final modal = usesModalSheets(context);
      final height = modal ? box.maxHeight : box.maxHeight * 0.92;
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF0F141D) : Colors.white,
          borderRadius: BorderRadius.vertical(top: const Radius.circular(28), bottom: Radius.circular(modal ? 28 : 0)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          _Hero(appName: widget.appName, title: widget.releaseTitle, count: fs.length),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: fs.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
                child: _FeatureCard(
                  feature: fs[i],
                  onTry: fs[i].route == null ? null : () => Navigator.pop(context, fs[i].route),
                ),
              ),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < fs.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _page ? fs[i].color : scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ]),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ),
          ),
        ]),
      );
    });
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.appName, required this.title, required this.count});
  final String appName;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0A2463), Color(0xFF3E92CC)],
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2)),
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
          child: Text(
            '$count NEW',
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          "What's new in $appName",
          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1.15),
        ),
        const SizedBox(height: 6),
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 15, height: 1.3)),
      ]),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.feature, required this.onTry});
  final WhatsNewFeature feature;
  final VoidCallback? onTry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final c = feature.color;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF161D2A) : const Color(0xFFF4F6FA),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c, Color.lerp(c, Colors.black, 0.35)!],
            ),
            boxShadow: [BoxShadow(color: c.withValues(alpha: 0.4), blurRadius: 24, offset: const Offset(0, 10))],
          ),
          child: Icon(feature.icon, color: Colors.white, size: 44),
        ),
        const SizedBox(height: 24),
        Text(
          feature.title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2),
        ),
        const SizedBox(height: 10),
        Flexible(
          child: SingleChildScrollView(
            child: Text(
              feature.description,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, height: 1.45, color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
        if (onTry != null) ...[
          const SizedBox(height: 18),
          FilledButton.tonal(
            onPressed: onTry,
            style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: const Text('Try it', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ]),
    );
  }
}

/// Settings > What's new: every release, newest first, as a timeline.
class WhatsNewScreen extends ConsumerWidget {
  const WhatsNewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(brandProvider).isBusiness;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final releases = [
      for (final r in whatsNewReleases)
        if (r.forBrand(isBusiness: business).isNotEmpty) (r, r.forBrand(isBusiness: business)),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text("What's new")),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          for (final (r, features) in releases) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 10),
              child: Row(children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [Color(0xFF0A2463), Color(0xFF3E92CC)]),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(r.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                Text(r.id, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12.5)),
              ]),
            ),
            for (final f in features)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF161D2A) : const Color(0xFFF4F6FA),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      gradient: LinearGradient(colors: [f.color, Color.lerp(f.color, Colors.black, 0.3)!]),
                    ),
                    child: Icon(f.icon, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(f.description, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
                      if (f.route != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: TextButton(
                            style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                            onPressed: () => context.push(f.route!),
                            child: const Text('Try it'),
                          ),
                        ),
                    ]),
                  ),
                ]),
              ),
          ],
        ],
      ),
    );
  }
}
