import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ma_bibliotheque/cloud/covers.dart';

/// Une photo bruitée, donc difficile à compresser, comme une vraie photo d'appareil.
Uint8List photo(int width, int height, {int quality = 95}) {
  final r = Random(42);
  final image = img.Image(width: width, height: height);
  for (final px in image) {
    px
      ..r = r.nextInt(256)
      ..g = r.nextInt(256)
      ..b = r.nextInt(256);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: quality));
}

void main() {
  group('réduction des photos avant envoi', () {
    test('une photo de plus de 5 Mo (le cas qui bloquait l\'enregistrement) passe sous la limite', () {
      final big = photo(3000, 2000);
      expect(big.length, greaterThan(5 * 1024 * 1024), reason: 'la photo de test doit dépasser la limite du serveur');

      final small = shrinkImage(big);
      expect(small.length, lessThan(4500 * 1024));
      expect(small.length, lessThan(big.length ~/ 3));
      final decoded = img.decodeJpg(small)!;
      expect(decoded.width, maxCoverSide);
      expect(decoded.height, closeTo(933, 2)); // le format est conservé
    });

    test('une photo en portrait est limitée en hauteur', () {
      final decoded = img.decodeJpg(shrinkImage(photo(2000, 3000)))!;
      expect(decoded.height, maxCoverSide);
      expect(decoded.width, closeTo(933, 2));
    });

    test('une image légère est envoyée telle quelle', () {
      final light = photo(200, 150, quality: 60);
      expect(light.length, lessThan(700 * 1024));
      expect(identical(shrinkImage(light), light), isTrue);
    });

    test('des octets illisibles sont renvoyés sans planter', () {
      final junk = Uint8List.fromList(List.filled(800 * 1024, 7));
      expect(shrinkImage(junk), junk);
    });
  });

  group('adresses temporaires des images', () {
    test('réutilisées pendant 50 minutes, renouvelées ensuite (elles expirent après 1 h)', () async {
      var now = DateTime(2026, 12, 6, 12);
      var calls = 0;
      final cache = SignedUrlCache(now: () => now);
      Future<String?> fetch() async => 'url-${++calls}';

      expect(await cache.get('a.jpg', fetch), 'url-1');
      now = now.add(const Duration(minutes: 49));
      expect(await cache.get('a.jpg', fetch), 'url-1'); // encore valable
      now = now.add(const Duration(minutes: 2)); // 51 minutes au total
      expect(await cache.get('a.jpg', fetch), 'url-2'); // renouvelée
      expect(calls, 2);
    });

    test('un échec n\'est pas mémorisé', () async {
      var calls = 0;
      final cache = SignedUrlCache();
      expect(await cache.get('b.jpg', () async => calls++ == 0 ? null : 'ok'), isNull);
      expect(await cache.get('b.jpg', () async => calls++ == 0 ? null : 'ok'), 'ok');
      // Une exception non plus.
      expect(await cache.get('c.jpg', () async => throw StateError('réseau')), isNull);
      expect(await cache.get('c.jpg', () async => 'ok'), 'ok');
    });

    test('chaque image a sa propre adresse', () async {
      final cache = SignedUrlCache();
      expect(await cache.get('x', () async => '1'), '1');
      expect(await cache.get('y', () async => '2'), '2');
    });
  });
}
