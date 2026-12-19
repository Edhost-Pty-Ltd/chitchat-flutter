import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';

/// A place chosen from the location picker.
typedef PickedPlace = ({String name, double lat, double lng});

/// Location picker for the composer's "Location" attachment: search a place
/// by name (OpenStreetMap Nominatim) and return its coordinates, which are
/// sent as a map pin message.
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key});

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final _query = TextEditingController();
  final _dio = Dio(
    BaseOptions(
      baseUrl: 'https://nominatim.openstreetmap.org',
      headers: {'Accept-Language': 'en'},
      connectTimeout: const Duration(seconds: 12),
    ),
  );
  List<PickedPlace> _results = const [];
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    _dio.close();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _dio.get<List<dynamic>>(
        '/search',
        queryParameters: {
          'format': 'json',
          'limit': 12,
          'q': q,
        },
      );
      final rows = res.data ?? const [];
      final places = <PickedPlace>[
        for (final row in rows)
          if (row is Map &&
              row['lat'] is String &&
              row['lon'] is String &&
              row['display_name'] is String)
            (
              name: row['display_name'] as String,
              lat: double.tryParse(row['lat'] as String) ?? 0,
              lng: double.tryParse(row['lon'] as String) ?? 0,
            ),
      ];
      setState(() => _results = places);
      if (places.isEmpty && mounted) {
        showSnack(context, 'No places matched "$q".');
      }
    } catch (_) {
      setState(() => _error = 'The search could not be completed. Check your connection.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Share location'),
        actions: [
          TextButton(
            onPressed: _loading ? null : _search,
            child: const Text('Search'),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.sm),
          child: TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search a place or address',
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const LoadingView()
              : _error != null
                  ? ErrorView(error: _error!, onRetry: _search)
                  : _results.isEmpty
                      ? const EmptyState(
                          icon: Icons.location_on_outlined,
                          title: 'Find a place to share',
                          message: 'Search by name or address, then pick the pin to send.',
                        )
                      : ListView.builder(
                          itemCount: _results.length,
                          itemBuilder: (ctx, i) {
                            final p = _results[i];
                            return ListTile(
                              leading: Icon(
                                Icons.place_rounded,
                                color: scheme.primary,
                              ),
                              title: Text(
                                p.name.split(',').first.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, p),
                            );
                          },
                        ),
        ),
      ]),
    );
  }
}
