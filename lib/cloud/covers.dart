import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Les couvertures sont stockées dans le bucket privé « covers ».
///   - Chemin distant (ex. `<owner>/123_456.jpg`) : déjà envoyé au serveur.
///   - Chemin local absolu (commence par « / ») : image choisie, pas encore envoyée.
const _bucket = 'covers';

bool isLocalCover(String? path) => path != null && path.startsWith('/');

String _randomName() {
  final r = Random.secure();
  return List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
}

String _contentType(String ext) => switch (ext.toLowerCase()) {
  '.png' => 'image/png',
  '.webp' => 'image/webp',
  '.gif' => 'image/gif',
  _ => 'image/jpeg',
};

/// Erreur d'envoi d'une couverture, avec un message destiné à l'utilisateur.
class CoverException implements Exception {
  const CoverException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Au-delà de cette taille, une image est recompressée avant l'envoi.
const _shrinkAbove = 700 * 1024;

/// Le stockage refuse les fichiers de plus de 5 Mo : on garde de la marge.
const _maxUpload = 4500 * 1024;

/// Plus grand côté d'une couverture, en pixels (largement assez pour un écran de téléphone).
const maxCoverSide = 1400;

/// Réduit une photo : 1400 px au plus, JPEG qualité 82, orientation appliquée.
/// Une image déjà légère, ou illisible, est renvoyée telle quelle.
Uint8List shrinkImage(Uint8List data) {
  if (data.length <= _shrinkAbove) return data;
  final decoded = img.decodeImage(data);
  if (decoded == null) return data;
  var image = img.bakeOrientation(decoded);
  if (image.width > maxCoverSide || image.height > maxCoverSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxCoverSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: maxCoverSide, interpolation: img.Interpolation.average);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 82));
}

/// Mémorise les adresses temporaires des images, en les renouvelant avant leur expiration
/// (elles ne durent qu'une heure : au-delà, le serveur répond 400).
class SignedUrlCache {
  SignedUrlCache({this.ttl = const Duration(minutes: 50), DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Duration ttl;
  final DateTime Function() _now;
  final Map<String, (DateTime, Future<String?>)> _entries = {};

  Future<String?> get(String path, Future<String?> Function() fetch) {
    final hit = _entries[path];
    if (hit != null && _now().isBefore(hit.$1)) return hit.$2;
    // Un échec n'est pas mémorisé : on réessaiera à l'affichage suivant.
    final future = fetch().then<String?>(
      (url) {
        if (url == null) _entries.remove(path);
        return url;
      },
      onError: (Object _) {
        _entries.remove(path);
        return null;
      },
    );
    _entries[path] = (_now().add(ttl), future);
    return future;
  }

  void remove(String path) => _entries.remove(path);
}

class CloudCovers {
  CloudCovers._();

  static SupabaseStorageClient get _storage => Supabase.instance.client.storage;

  static final SignedUrlCache _urls = SignedUrlCache();

  /// URL temporaire (1 h) pour afficher une couverture distante. Null si introuvable.
  static Future<String?> url(String path) => _urls.get(path, () async {
    try {
      return await _storage.from(_bucket).createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  });

  /// Envoie une image locale et renvoie son chemin distant. Le fichier local n'est pas supprimé ici.
  static Future<String> upload(String ownerId, String localPath) async {
    final ext = p.extension(localPath).isEmpty ? '.jpg' : p.extension(localPath);
    return uploadBytes(ownerId, await File(localPath).readAsBytes(), ext);
  }

  /// Envoie des octets bruts (photo, restauration) et renvoie le chemin distant.
  /// Les photos lourdes sont réduites avant l'envoi.
  static Future<String> uploadBytes(String ownerId, List<int> bytes, String ext) async {
    final original = Uint8List.fromList(bytes);
    final prepared = original.length > _shrinkAbove ? await compute(shrinkImage, original) : original;
    final shrunk = prepared.length != original.length;
    if (prepared.length > _maxUpload) {
      throw const CoverException('L\'image est trop lourde, même réduite. Choisissez-en une autre.');
    }
    final outExt = shrunk ? '.jpg' : ext;
    final remote = '$ownerId/${DateTime.now().millisecondsSinceEpoch}_${_randomName()}$outExt';
    try {
      await _storage
          .from(_bucket)
          .uploadBinary(remote, prepared, fileOptions: FileOptions(contentType: _contentType(outExt), upsert: false));
    } on StorageException catch (e) {
      throw CoverException('La couverture n\'a pas pu être envoyée (${e.message}).');
    }
    return remote;
  }

  /// Octets d'une couverture, qu'elle soit locale ou distante. Null si indisponible.
  static Future<List<int>?> read(String? path) async {
    if (path == null) return null;
    try {
      if (isLocalCover(path)) {
        final f = File(path);
        return await f.exists() ? await f.readAsBytes() : null;
      }
      return await _storage.from(_bucket).download(path);
    } catch (_) {
      return null;
    }
  }

  /// Supprime des couvertures distantes. Les erreurs sont ignorées : c'est un nettoyage.
  static Future<void> remove(Iterable<String?> paths) async {
    final remote = paths.where((p) => p != null && !isLocalCover(p)).cast<String>().toList();
    if (remote.isEmpty) return;
    try {
      await _storage.from(_bucket).remove(remote);
    } catch (_) {}
    for (final r in remote) {
      _urls.remove(r);
    }
  }
}
