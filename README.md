# Ma Bibliothèque

Application Android (Flutter) pour gérer sa collection de vinyles, livres et bandes dessinées.
Chaque personne a son compte et sa bibliothèque, qu'elle peut partager en lecture seule ou en modification.

## Installer l'application

Téléchargez `apk/ma-bibliotheque-2.5.0.apk` sur votre téléphone Android et ouvrez-le
(autorisez l'installation depuis cette source si Android le demande).

## Fonctionnalités

- Collection, liste d'envies, prêts, statistiques
- Ajout par scan de code-barres (livres, BD, vinyles, DVD, Blu-ray), avec recherche automatique de la fiche
- Alerte de doublon à l'ajout, au scan comme à la saisie manuelle (même code, ou même titre et auteur)
- Liste des doublons déjà présents (menu ⋮, « Voir les doublons »)
- Vinyles : recherche dans MusicBrainz, puis dans Discogs
- Livres et BD : recherche dans le catalogue de la BnF, Google Books et Open Library
- Recherche en ligne à la main, par titre, auteur, artiste ou réalisateur (bouton « Chercher en ligne » à l'ajout, ou après un code non reconnu) :
  livres et BD dans la BnF et Open Library, vinyles dans MusicBrainz et Discogs, DVD et Blu-ray dans Wikidata
- Types : vinyles, livres, BD, DVD, Blu-ray, Lego (numéro de set, thème, nombre de pièces)
- Lego : mémoire partagée des codes-barres (un code relié une fois à un set est reconnu au scan suivant, par tous les utilisateurs)
- Statistiques : nombre d'utilisateurs et occupation de la base et du stockage du serveur
- Lego : recherche d'un set par son numéro (imprimé sur la boîte) ou par son nom, dans un catalogue de plus de 28 000 sets embarqué, utilisable sans connexion
- Sauvegarde et restauration dans un fichier `.zip`
- Comptes (e-mail et mot de passe), mot de passe oublié
- Partage : invitation par e-mail, droit de lecture seule ou de modification

## Développement

Pour signer l'APK de production, créez `android/key.properties` à partir de `android/key.properties.example` (non versionné).

```bash
flutter pub get
flutter test                 # tests unitaires et d'interface
flutter build apk --release  # génère l'APK
```

### Serveur (Supabase)

1. Créez un projet Supabase.
2. Dans l'éditeur SQL, exécutez `supabase/schema.sql` (tables, règles d'accès, couvertures, restauration).
3. Dans **Authentication → URL Configuration**, ajoutez `fr.mabibliotheque://reset-password` aux Redirect URLs.
4. Renseignez l'adresse et la clé publique dans `lib/cloud/config.dart`.

5. Pour la recherche des vinyles dans Discogs, créez une application sur [discogs.com/settings/developers](https://www.discogs.com/settings/developers),
   enregistrez ses « Consumer Key » et « Consumer Secret » dans **Edge Functions → Secrets**
   sous les noms `DISCOGS_KEY` et `DISCOGS_SECRET`, puis lancez `supabase functions deploy discogs`.
   Sans ces clés, l'application fonctionne mais ne cherche que dans MusicBrainz. Ne les mettez jamais dans le dépôt.

Les règles d'accès se testent sur PostgreSQL local, sans toucher au serveur réel : voir `supabase/tests/README.md`.

## Limites connues

- L'application nécessite une connexion internet pour afficher et modifier les bibliothèques.
- Les mises à jour ne sont pas en direct : la bibliothèque se rafraîchit à l'ouverture et en tirant vers le bas.
- La clé de signature de production n'est pas dans le dépôt. Sans elle, il est impossible de publier une mise à jour qui s'installe par-dessus l'application : conservez-la en lieu sûr (voir `android/key.properties.example`).
- Les versions 2.2.0 et antérieures étaient signées avec une autre clé : il faut les désinstaller avant d'installer la version actuelle (à partir de la 2.2.1, les mises à jour s'installent par-dessus). Les données sont dans le cloud et restent accessibles après reconnexion.

## Licence

Projet distribué sous licence MIT : voir le fichier `LICENSE`.

## Données de la BnF

Les fiches signalées « BnF » proviennent du catalogue général de la
[Bibliothèque nationale de France](https://catalogue.bnf.fr/), sous Licence Ouverte de l'État.

## Données Discogs

Cette application utilise l'API de Discogs, mais n'est ni affiliée à Discogs, ni parrainée ou approuvée par Discogs.
Les fiches signalées « Discogs » contiennent des données fournies par [Discogs](https://www.discogs.com/).

## Données des films

Les fiches signalées « Wikidata » proviennent de [Wikidata](https://www.wikidata.org/) (domaine public, CC0).
Les affiches sont celles de Wikipédia en anglais ; elles appartiennent à leurs auteurs et ne sont pas incluses dans l'application.

## Données Lego

Le catalogue des sets Lego (`assets/lego_sets.tsv`) provient de [Rebrickable](https://rebrickable.com/downloads/),
dont les données sont libres d'usage à condition d'en citer la source. Pour le mettre à jour :

```bash
python3 tool/build_lego_catalog.py
```

Rebrickable limite les téléchargements automatiques à un par jour. Les images des sets appartiennent à LEGO :
elles ne sont pas incluses dans l'application, seulement affichées depuis le site de Rebrickable.
