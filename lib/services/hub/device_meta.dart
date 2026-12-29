import 'package:drift/drift.dart';

import '../../data/app_database.dart';

/// Gerätebezogene Werte in `device_meta` (Hub-Konto, aktives Profil,
/// KI-Wahl). Liegt in der verschlüsselten Datenbank, aber nie in Sicherungen
/// und nie im Sync (siehe `HubSchema.deviceTables`).
class DeviceMeta {
  DeviceMeta(this._db);

  final AppDatabase _db;

  static const activeProfile = 'active_profile';
  static const hubAccount = 'hub_account';
  static const hubClock = 'hub_clock';
  static const hubFamily = 'hub_family';
  static const familyName = 'family_name';
  static const aiSource = 'ai_source';
  static const lastSync = 'hub_last_sync';
  static const seeded = 'hub_seeded';
  static const profileInitialized = 'profile_initialized';

  Future<String?> get(String key) async => (await _db
          .customSelect(
            'SELECT value FROM device_meta WHERE key = ?',
            variables: [Variable.withString(key)],
          )
          .getSingleOrNull())
      ?.read<String>('value');

  Future<void> set(String key, String? value) => value == null
      ? _db.customStatement('DELETE FROM device_meta WHERE key = ?', [key])
      : _db.customStatement(
          'INSERT INTO device_meta (key, value) VALUES (?, ?) '
          'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
          [key, value],
        );
}
