import 'package:supabase_flutter/supabase_flutter.dart';

/// Occupation du serveur (fonction `app_stats` de la base) : utilisateurs, base de données et stockage des couvertures.
class ServerStats {
  const ServerStats({
    required this.users,
    required this.dbBytes,
    required this.dbLimitBytes,
    required this.storageBytes,
    required this.storageLimitBytes,
  });

  final int users;
  final int dbBytes;
  final int dbLimitBytes;
  final int storageBytes;
  final int storageLimitBytes;

  /// Part de la base utilisée, en pourcentage (0 si la limite est inconnue).
  double get dbPercent => dbLimitBytes <= 0 ? 0 : dbBytes * 100 / dbLimitBytes;
  double get storagePercent => storageLimitBytes <= 0 ? 0 : storageBytes * 100 / storageLimitBytes;

  factory ServerStats.fromJson(Map<String, dynamic> json) {
    int n(String key) => (json[key] as num?)?.toInt() ?? 0;
    return ServerStats(
      users: n('users'),
      dbBytes: n('db_bytes'),
      dbLimitBytes: n('db_limit_bytes'),
      storageBytes: n('storage_bytes'),
      storageLimitBytes: n('storage_limit_bytes'),
    );
  }
}

Future<ServerStats> fetchServerStats() async {
  final res = await Supabase.instance.client.rpc('app_stats');
  return ServerStats.fromJson(Map<String, dynamic>.from(res as Map));
}

/// « 12,3 Mo », « 480 Ko », « 1,2 Go » : unités et virgule à la française.
String formatBytes(num bytes) {
  const units = ['o', 'Ko', 'Mo', 'Go', 'To'];
  var value = bytes.toDouble();
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  var text = i == 0 || value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  if (text.endsWith('.0')) text = text.substring(0, text.length - 2); // « 25,0 Mo » -> « 25 Mo »
  return '${text.replaceAll('.', ',')} ${units[i]}';
}

/// « 2,5 % » ; un usage non nul mais minuscule s'affiche « < 0,1 % ».
String formatPercent(double percent) {
  if (percent > 0 && percent < 0.1) return '< 0,1 %';
  return '${percent.toStringAsFixed(1).replaceAll('.', ',')} %';
}
