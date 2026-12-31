import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/item.dart';
import '../services/duplicates.dart';
import '../state/library.dart';
import '../widgets/item_tile.dart';
import 'item_detail_screen.dart';

/// Les objets enregistrés plusieurs fois, regroupés. Toucher une fiche l'ouvre, pour la modifier ou la supprimer.
class DuplicatesScreen extends StatelessWidget {
  const DuplicatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final groups = duplicateGroups(LibraryScope.of(context).items);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(groups.isEmpty ? 'Doublons' : 'Doublons (${groups.length})')),
      body: groups.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle_outline, size: 64, color: theme.colorScheme.outline),
                    const SizedBox(height: 16),
                    Text('Aucun doublon', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(
                      'Rien n\'est enregistré deux fois dans la collection et les envies.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: groups.length,
              itemBuilder: (context, i) => _GroupCard(items: groups[i]),
            ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.items});

  final List<Item> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('${items.first.type.label} · ${items.length} fiches', style: theme.textTheme.labelLarge),
          ),
          for (final item in items) ...[
            ItemTile(
              item: item,
              onTap: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => ItemDetailScreen(itemId: item.id!))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(80, 0, 16, 8),
              child: Text(
                _details(item),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Ce qui aide à distinguer deux exemplaires.
  String _details(Item i) => [
    i.wishlist ? 'Envies' : 'Collection',
    if (i.format.isNotEmpty) i.format,
    if (i.condition != null) i.condition!.label,
    if (i.identifier.isNotEmpty) i.identifier,
    'ajouté le ${DateFormat.yMMMd('fr').format(i.createdAt)}',
  ].join(' · ');
}
