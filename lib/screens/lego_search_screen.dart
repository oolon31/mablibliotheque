import 'package:material_ui/material_ui.dart';

import '../services/lego_catalog.dart';

/// Recherche d'un set LEGO par son numéro (imprimé sur la boîte) ou par son nom.
/// Renvoie le set choisi, ou null.
class LegoSearchScreen extends StatefulWidget {
  const LegoSearchScreen({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<LegoSearchScreen> createState() => _LegoSearchScreenState();
}

class _LegoSearchScreenState extends State<LegoSearchScreen> {
  late final _query = TextEditingController(text: widget.initialQuery);
  LegoCatalogData? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    LegoCatalog.load()
        .then((d) {
          if (mounted) setState(() => _data = d);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _error = 'Le catalogue Lego n\'a pas pu être chargé.');
        });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _data;
    final results = data == null ? const <LegoSet>[] : searchLegoSets(data.sets, _query.text);
    final searching = _query.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Chercher un set Lego')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: 'Numéro du set ou nom',
                helperText: 'Le numéro est imprimé sur la boîte (ex. 75257). Les noms sont en anglais.',
                helperMaxLines: 2,
                suffixIcon: _query.text.isEmpty
                    ? const Icon(Icons.search)
                    : IconButton(
                        tooltip: 'Effacer',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(_query.clear),
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _error != null
                ? Center(child: Text(_error!))
                : data == null
                ? const Center(child: CircularProgressIndicator())
                : !searching
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '${data.sets.length} sets référencés, du plus ancien au plus récent.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                : results.isEmpty
                ? const Center(child: Text('Aucun set trouvé. Essayez le numéro de la boîte.'))
                : ListView.separated(
                    itemCount: results.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final s = results[i];
                      final details = [
                        if (s.theme.isNotEmpty) s.theme,
                        if (s.year != null) '${s.year}',
                        if (s.parts > 0) '${s.parts} pièces',
                      ].join(' · ');
                      return ListTile(
                        leading: SizedBox(
                          width: 56,
                          height: 56,
                          child: Image.network(
                            s.imageUrl,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                Icon(Icons.extension_outlined, color: theme.colorScheme.outline),
                          ),
                        ),
                        title: Text('${s.boxNumber} · ${s.name}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(details),
                        onTap: () => Navigator.pop(context, s),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              data != null && data.date.isNotEmpty
                  ? 'Données : Rebrickable (rebrickable.com), version du ${data.date}.'
                  : 'Données : Rebrickable (rebrickable.com).',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
