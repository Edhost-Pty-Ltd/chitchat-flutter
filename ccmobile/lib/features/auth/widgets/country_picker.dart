import 'package:material_ui/material_ui.dart';

import '../../../core/data/countries.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';

/// Searchable country list in a bottom sheet.
Future<Country?> pickCountry(BuildContext context, {Country? selected}) {
  return showAppSheet<Country>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CountrySheet(selected: selected),
  );
}

class _CountrySheet extends StatefulWidget {
  const _CountrySheet({this.selected});
  final Country? selected;
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase().replaceAll('+', '');
    final list = q.isEmpty
        ? kCountries
        : kCountries.where((c) => c.name.toLowerCase().contains(q) || c.dial.startsWith(q) || c.code.toLowerCase() == q).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search country or code'),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('No country matches your search'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final c = list[i];
                      return ListTile(
                        leading: Text(c.flag, style: const TextStyle(fontSize: 24)),
                        title: Text(c.name),
                        trailing: Text('+${c.dial}', style: Theme.of(ctx).textTheme.bodyMedium),
                        selected: c.code == widget.selected?.code,
                        onTap: () => Navigator.pop(ctx, c),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
