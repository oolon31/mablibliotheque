import 'package:material_ui/material_ui.dart';

import '../cloud/discogs.dart';
import '../models/item.dart';
import '../services/catalog_lookup.dart';
import '../services/online_search.dart';

/// Recherche à la main, par titre et/ou auteur, pour toutes les catégories sauf les Lego (voir LegoSearchScreen).
/// Renvoie le résultat choisi, ou null.
class OnlineSearchScreen extends StatefulWidget {
  const OnlineSearchScreen({
    super.key,
    required this.type,
    this.initialTitle = '',
    this.initialCreator = '',
    this.search,
  });

  final ItemType type;
  final String initialTitle;
  final String initialCreator;

  /// Remplacé dans les tests.
  final OnlineSearch? search;

  @override
  State<OnlineSearchScreen> createState() => _OnlineSearchScreenState();
}

class _OnlineSearchScreenState extends State<OnlineSearchScreen> {
  late final _title = TextEditingController(text: widget.initialTitle);
  late final _creator = TextEditingController(text: widget.initialCreator);
  late final _search = widget.search ?? OnlineSearch(discogs: searchDiscogsTitle);
  late ItemType _type = widget.type;
  List<SearchHit>? _results;
  bool _busy = false;
  String? _error;

  /// Numéro de la dernière recherche lancée : les réponses des précédentes sont ignorées.
  int _request = 0;

  bool get _hasQuery => _title.text.trim().isNotEmpty || _creator.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_hasQuery) _run();
  }

  @override
  void dispose() {
    _title.dispose();
    _creator.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (!_hasQuery) {
      setState(() => _error = 'Indiquez un titre ou un nom.');
      return;
    }
    final request = ++_request;
    setState(() {
      _busy = true;
      _error = null;
      _results = null;
    });
    List<SearchHit>? results;
    String? error;
    try {
      results = await _search.search(_type, title: _title.text, creator: _creator.text);
    } on LookupException catch (e) {
      error = 'Recherche impossible : ${e.message}.';
    } catch (_) {
      error = 'Recherche impossible pour le moment.';
    }
    if (!mounted || request != _request) return;
    setState(() {
      _busy = false;
      _results = results;
      _error = error;
    });
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    _run();
  }

  void _selectType(ItemType type) {
    if (type == _type) return;
    setState(() {
      _type = type;
      _results = null;
    });
    if (_hasQuery) _run();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final results = _results;
    return Scaffold(
      appBar: AppBar(title: const Text('Chercher en ligne')),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              spacing: 8,
              children: [
                for (final t in ItemType.values.where((t) => t != ItemType.lego))
                  ChoiceChip(
                    avatar: Icon(t.icon, size: 18),
                    label: Text(t.label),
                    selected: _type == t,
                    onSelected: (_) => _selectType(t),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              children: [
                TextField(
                  controller: _title,
                  autofocus: !_hasQuery,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(labelText: 'Titre'),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _creator,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(labelText: _type == ItemType.bd ? 'Auteur' : _type.creatorLabel),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.search),
                    label: const Text('Rechercher'),
                    onPressed: _busy ? null : _submit,
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ),
              ],
            ),
          ),
          const Divider(height: 24),
          Expanded(
            child: _busy
                ? const Center(child: CircularProgressIndicator())
                : results == null
                ? const SizedBox.shrink()
                : results.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Aucun résultat. Essayez avec moins de mots.', textAlign: TextAlign.center),
                    ),
                  )
                : ListView.separated(
                    itemCount: results.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, i) => _HitTile(hit: results[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _HitTile extends StatelessWidget {
  const _HitTile({required this.hit});

  final SearchHit hit;

  @override
  Widget build(BuildContext context) {
    final r = hit.result;
    final image = hit.thumbUrl ?? r.coverUrl;
    final placeholder = Icon(r.type.icon, color: Theme.of(context).colorScheme.outline);
    final series = r.series.isEmpty
        ? ''
        : r.volume.isEmpty
        ? r.series
        : '${r.series} · T. ${r.volume}';
    final edition = [if (r.year != null) '${r.year}', r.publisher, r.format].where((s) => s.isNotEmpty).join(' · ');
    return ListTile(
      leading: SizedBox(
        width: 48,
        height: 56,
        child: image == null
            ? placeholder
            : Image.network(image, fit: BoxFit.contain, errorBuilder: (context, error, stackTrace) => placeholder),
      ),
      title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [r.creator, series, edition, r.source].where((s) => s.isNotEmpty).join('\n'),
        maxLines: 5,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => Navigator.pop(context, hit),
    );
  }
}
