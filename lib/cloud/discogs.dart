import 'package:supabase_flutter/supabase_flutter.dart';

/// Interroge Discogs par la fonction « discogs » du serveur, qui garde la clé d'accès.
/// Renvoie null si le service est indisponible : Discogs est un secours, il ne bloque jamais un ajout.
Future<Map<String, dynamic>?> searchDiscogs(String code) => _invoke({'code': code});

/// Recherche à la main, par titre et/ou artiste.
Future<Map<String, dynamic>?> searchDiscogsTitle(String title, String artist) =>
    _invoke({'title': title, 'artist': artist});

Future<Map<String, dynamic>?> _invoke(Map<String, String> body) async {
  try {
    final res = await Supabase.instance.client.functions
        .invoke('discogs', body: body)
        .timeout(const Duration(seconds: 20));
    final data = res.data;
    return data is Map<String, dynamic> ? data : null;
  } catch (_) {
    return null;
  }
}
