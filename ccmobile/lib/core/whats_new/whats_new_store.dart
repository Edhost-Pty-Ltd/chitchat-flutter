import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/local_prefs.dart';
import 'whats_new_registry.dart';

/// A release with only the features the user has not seen yet.
class UnseenRelease {
  const UnseenRelease(this.release, this.features);
  final WhatsNewRelease release;
  final List<WhatsNewFeature> features;
}

/// Which features this person has already been shown, by feature id.
class WhatsNewStore {
  WhatsNewStore(this._p);
  final SharedPreferences _p;

  static const _key = 'whats_new_seen_v1';

  Set<String> get seen => (_p.getStringList(_key) ?? const <String>[]).toSet();

  Future<void> markSeen(Iterable<String> ids) =>
      _p.setStringList(_key, {...seen, ...ids}.toList());

  /// Unseen features for this brand, newest release first. Releases with
  /// nothing left to show are left out.
  List<UnseenRelease> unseen({
    required bool isBusiness,
    List<WhatsNewRelease> releases = whatsNewReleases,
  }) {
    final done = seen;
    return [
      for (final r in releases)
        if (r.forBrand(isBusiness: isBusiness).any((f) => !done.contains(f.id)))
          UnseenRelease(r, [
            for (final f in r.forBrand(isBusiness: isBusiness))
              if (!done.contains(f.id)) f,
          ]),
    ];
  }
}

final whatsNewStoreProvider = Provider<WhatsNewStore>((ref) => WhatsNewStore(ref.watch(sharedPrefsProvider)));
