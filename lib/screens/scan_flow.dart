import 'package:material_ui/material_ui.dart';

import '../cloud/discogs.dart';
import '../cloud/lego_barcodes.dart';
import '../models/item.dart';
import '../services/barcode.dart';
import '../services/catalog_lookup.dart';
import '../services/duplicates.dart';
import '../services/lego_catalog.dart';
import '../services/online_search.dart';
import '../state/library.dart';
import '../widgets/cover.dart';
import 'item_detail_screen.dart';
import 'item_form_screen.dart';
import 'lego_search_screen.dart';
import 'online_search_screen.dart';
import 'scanner_screen.dart';

/// Résultat d'une recherche : la fiche (si trouvée), la couverture téléchargée, et un message.
class LookupOutcome {
  const LookupOutcome({this.result, this.coverPath, this.error});
  final LookupResult? result;
  final String? coverPath;
  final String? error;

  String message() {
    if (error != null) return 'Recherche impossible ($error). Complétez la fiche à la main.';
    if (result == null) return 'Aucune fiche trouvée pour ce code. Complétez-la à la main.';
    return 'Fiche trouvée sur ${result!.source}. Vérifiez-la avant d\'enregistrer.';
  }
}

/// Ouvre le lecteur de code-barres et renvoie le code lu, ou null.
Future<String?> scanCode(BuildContext context) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScannerScreen()));

Future<LookupOutcome> _fetch(String code) async {
  final lookup = CatalogLookup(discogs: searchDiscogs);
  LookupResult? result;
  // Boîte Lego déjà vue (par vous ou par un autre utilisateur) : reconnue sans rien chercher en ligne.
  final known = await LegoBarcodes.resolve(code);
  if (known != null) {
    result = known.toLookup(source: 'mémoire des codes-barres Lego');
  }
  try {
    result ??= await lookup.lookup(code);
  } on LookupException catch (e) {
    return LookupOutcome(error: e.message);
  } catch (_) {
    // Réponse inattendue d'un serveur : on ne bloque pas l'ajout pour autant.
    return const LookupOutcome(error: 'réponse illisible du serveur');
  }
  return LookupOutcome(result: result, coverPath: await downloadCover(lookup, result, code));
}

/// Télécharge la couverture de la fiche, ou celle d'Open Library pour un livre. Null si aucune n'est disponible.
Future<String?> downloadCover(CatalogLookup lookup, LookupResult? result, String code) async {
  final candidates = [
    if (result?.coverUrl != null) result!.coverUrl!,
    if (isIsbn(code)) 'https://covers.openlibrary.org/b/isbn/$code-L.jpg?default=false',
  ];
  for (final url in candidates) {
    final bytes = await lookup.downloadImage(url);
    if (bytes != null) {
      try {
        return await saveCoverBytes(bytes);
      } catch (_) {
        return null;
      }
    }
  }
  return null;
}

/// Cherche la fiche en affichant une fenêtre d'attente. Renvoie null si l'utilisateur annule.
Future<LookupOutcome?> lookupWithProgress(BuildContext context, String code) async {
  final nav = Navigator.of(context);
  var cancelled = false;
  var finished = false;
  final future = _fetch(code);
  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      content: Row(
        children: [
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 20),
          Expanded(child: Text('Recherche du code\n$code…')),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            cancelled = true;
            Navigator.pop(ctx);
          },
          child: const Text('Annuler'),
        ),
      ],
    ),
  );
  await Future.any([future.whenComplete(() => finished = true), dialog]);
  if (cancelled) {
    // La couverture éventuellement téléchargée ne servira pas.
    future.then((o) => deleteCoverFile(o.coverPath));
    return null;
  }
  if (finished) nav.pop();
  return future;
}

Item draftFromLookup(String code, LookupOutcome outcome, {bool wishlist = false}) {
  final r = outcome.result;
  return Item(
    type: r?.type ?? guessTypeFromCode(code),
    title: r?.title ?? '',
    creator: r?.creator ?? '',
    year: r?.year,
    publisher: r?.publisher ?? '',
    series: r?.series ?? '',
    volume: r?.volume ?? '',
    genre: r?.genre ?? '',
    format: r?.format ?? '',
    identifier: code,
    coverPath: outcome.coverPath,
    wishlist: wishlist,
    createdAt: DateTime.now(),
  );
}

/// Ajout par code-barres : lecture, détection des doublons, recherche, puis formulaire prérempli.
Future<void> scanAndAdd(BuildContext context, {bool wishlist = false}) async {
  final library = LibraryScope.read(context);
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);

  final code = await scanCode(context);
  if (code == null || !context.mounted) return;

  final existing = findByCode(library.items, code);
  if (existing != null) {
    final choice = await askDuplicate(context, DuplicateMatch(existing, exact: true));
    if (choice == null || !context.mounted) return;
    if (choice == DuplicateChoice.open) {
      nav.push(MaterialPageRoute<void>(builder: (_) => ItemDetailScreen(itemId: existing.id!)));
      return;
    }
  }

  var outcome = await lookupWithProgress(context, code);
  if (outcome == null || !context.mounted) return;

  // Boîte LEGO non reconnue : chercher le set par son numéro (imprimé sur la boîte).
  if (outcome.result == null && outcome.error == null && guessTypeFromCode(code) == ItemType.lego) {
    final wantSearch = await _askLegoSearch(context);
    if (wantSearch == true && context.mounted) {
      final picked = await nav.push<LegoSet>(MaterialPageRoute(builder: (_) => const LegoSearchScreen()));
      if (picked != null) {
        final bytes = await CatalogLookup().downloadImage(picked.imageUrl);
        final cover = bytes == null ? null : await saveCoverBytes(bytes);
        outcome = LookupOutcome(result: picked.toLookup(), coverPath: cover);
      }
    }
  }

  if (!context.mounted) return;

  // Code non reconnu : proposer une recherche par titre et auteur.
  if (outcome.result == null && outcome.error == null && guessTypeFromCode(code) != ItemType.lego) {
    final wantSearch = await _askTitleSearch(context);
    if (wantSearch == true && context.mounted) {
      final hit = await nav.push<SearchHit>(
        MaterialPageRoute(builder: (_) => OnlineSearchScreen(type: guessTypeFromCode(code))),
      );
      if (hit != null) {
        // Le code scanné est gardé : c'est celui de l'objet, et il sera reconnu au prochain scan.
        outcome = LookupOutcome(
          result: hit.result,
          coverPath: await downloadCover(CatalogLookup(), hit.result, hit.code),
        );
      }
    }
  }
  if (!context.mounted) return;

  nav.push(
    MaterialPageRoute<void>(
      builder: (_) => ItemFormScreen(
        draft: draftFromLookup(code, outcome!, wishlist: wishlist),
        acceptedDuplicateId: existing?.id,
      ),
    ),
  );
  messenger.showSnackBar(SnackBar(content: Text(outcome.message()), duration: const Duration(seconds: 5)));
}

Future<bool?> _askLegoSearch(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (ctx) => AlertDialog(
    icon: const Icon(Icons.extension_outlined),
    title: const Text('Boîte Lego reconnue'),
    content: const Text(
      'Ce code-barres est bien celui d\'une boîte Lego, mais aucune fiche n\'y est rattachée. '
      'Cherchez le set par son numéro, imprimé sur la boîte (par exemple 75257).',
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Saisir à la main')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Chercher le set')),
    ],
  ),
);

Future<bool?> _askTitleSearch(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (ctx) => AlertDialog(
    icon: const Icon(Icons.manage_search),
    title: const Text('Code non reconnu'),
    content: const Text('Aucune fiche n\'existe pour ce code. Voulez-vous la chercher par titre, auteur ou artiste ?'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Saisir à la main')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Chercher par titre')),
    ],
  ),
);

enum DuplicateChoice { open, addAnyway }

/// Prévient que l'objet existe déjà. Renvoie null si l'utilisateur ferme la fenêtre sans choisir.
Future<DuplicateChoice?> askDuplicate(BuildContext context, DuplicateMatch match) {
  final existing = match.item;
  final where = existing.wishlist ? 'dans votre liste d\'envies' : 'dans votre collection';
  final details = [
    existing.creator,
    existing.seriesLabel,
    if (existing.year != null) '${existing.year}',
  ].where((s) => s.isNotEmpty).join(' · ');
  return showDialog<DuplicateChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.info_outline),
      title: Text(
        !match.exact
            ? 'Déjà enregistré ?'
            : existing.wishlist
            ? 'Déjà dans vos envies'
            : 'Vous l\'avez déjà',
      ),
      content: Row(
        children: [
          Cover(item: existing, width: 48),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('« ${existing.title} » est déjà $where.'),
                if (details.isNotEmpty) Text(details, style: Theme.of(ctx).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, DuplicateChoice.addAnyway),
          child: Text(existing.wishlist ? 'Ajouter quand même' : 'Ajouter un exemplaire'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx, DuplicateChoice.open), child: const Text('Voir la fiche')),
      ],
    ),
  );
}
