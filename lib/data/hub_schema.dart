import 'app_database.dart';

/// v20: Tabellen und Trigger für den optionalen Sync über den Mai Hub
/// (app-hub, `docs/CLIENT-GUIDE.md` § 5).
///
/// Statt jede Schreibstelle der Repositories anzufassen, merken sich
/// SQLite-Trigger jede Änderung an einer geteilten Tabelle in `hub_outbox`
/// (Sammlung = Tabellenname, Schlüssel = Primärschlüssel). Der Sync liest
/// daraus, was hochzuladen ist; Löschen wird zum Grabstein. Beim Übernehmen
/// fremder Stände steht eine Zeile in `hub_apply` – dann schweigen die Trigger.
///
/// Rein lokal (nie synchronisiert): Einstellungen, Kalender-Verknüpfungen,
/// Vektorindex, Profile (die laufen über den gemeinsamen `hub`-Bereich) und
/// alle `hub_*`/`device_meta`-Tabellen.
class HubSchema {
  const HubSchema._();

  /// Geteilte Tabellen mit ihren Primärschlüsseln (Reihenfolge = Abhängigkeit,
  /// Eltern zuerst – hilft beim ersten Abgleich).
  static const syncedTables = <String, List<String>>{
    'doctors': ['id'],
    'pharmacies': ['id'],
    'diagnoses': ['id'],
    'symptoms': ['id'],
    'symptom_observations': ['id'],
    'symptom_media': ['id'],
    'appointments': ['id'],
    'appointment_diagnoses': ['appointment_id', 'diagnosis_id'],
    'appointment_symptoms': ['appointment_id', 'symptom_id'],
    'doctor_symptoms': ['doctor_id', 'symptom_id'],
    'reports': ['id'],
    'medications': ['id'],
    'medication_schedules': ['id'],
    'medication_intakes': ['id'],
    'vaccinations': ['id'],
    'notes': ['id'],
    'cycle_days': ['day'],
    'mrs_assessments': ['id'],
    'psych_assessments': ['id'],
    'pregnancies': ['id'],
    'reminders': ['id'],
    'reminder_symptoms': ['reminder_id', 'symptom_id'],
    'fts_src': ['entity_type', 'entity_id'],
  };

  /// Profile gehen als Sammlung `profile` in den `hub`-Bereich (§ 9).
  static const profileCollection = 'profile';

  /// Tabellen mit Datei (verschlüsselt auf dem Gerät, im Hub als Blob).
  static const fileTables = {'reports', 'symptom_media'};

  /// Tabellen anlegen (idempotent). Muss vor älteren Migrationsschritten
  /// laufen, weil `upsertFts` in `fts_src` spiegelt.
  static Future<void> createTables(AppDatabase db) async {
    for (final sql in _tables) {
      await db.customStatement(sql);
    }
  }

  static const _tables = [
    // Spiegel von records_fts (virtuelle Tabellen haben keine Trigger).
    'CREATE TABLE IF NOT EXISTS fts_src (entity_type TEXT NOT NULL, '
        'entity_id TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, '
        'PRIMARY KEY (entity_type, entity_id))',
    // Gerätebezogene Werte (Hub-Konto, aktives Profil, KI-Wahl) – nie in
    // Sicherungen, nie synchronisiert.
    'CREATE TABLE IF NOT EXISTS device_meta (key TEXT NOT NULL PRIMARY KEY, '
        'value TEXT NOT NULL)',
    // Ausstehende lokale Änderungen; hlc wird beim Sync vergeben.
    'CREATE TABLE IF NOT EXISTS hub_outbox (collection TEXT NOT NULL, '
        'key TEXT NOT NULL, ts INTEGER NOT NULL, hlc INTEGER, '
        'PRIMARY KEY (collection, key))',
    // Zuletzt bekannter Stand je Space und Datensatz.
    'CREATE TABLE IF NOT EXISTS hub_rows (space_id TEXT NOT NULL, '
        'collection TEXT NOT NULL, key TEXT NOT NULL, hlc INTEGER NOT NULL, '
        'node TEXT NOT NULL, rev INTEGER NOT NULL, '
        'PRIMARY KEY (space_id, collection, key))',
    'CREATE TABLE IF NOT EXISTS hub_state (space_id TEXT NOT NULL PRIMARY KEY, '
        'cursor INTEGER NOT NULL)',
    // Hochgeladene bzw. geladene Dateien (Blob-ID + Schlüssel je Zeile).
    'CREATE TABLE IF NOT EXISTS hub_blobs (space_id TEXT NOT NULL, '
        'collection TEXT NOT NULL, key TEXT NOT NULL, blob_id TEXT NOT NULL, '
        'blob_key TEXT NOT NULL, local_path TEXT NOT NULL, ext TEXT NOT NULL, '
        'PRIMARY KEY (space_id, collection, key))',
    // Gesetzt, solange fremde Stände übernommen werden (Trigger schweigen).
    'CREATE TABLE IF NOT EXISTS hub_apply (flag INTEGER NOT NULL)',
  ];

  /// Lokale Tabellen, die eine Sicherung nicht enthalten darf.
  static const deviceTables = [
    'device_meta',
    'hub_outbox',
    'hub_rows',
    'hub_state',
    'hub_blobs',
    'hub_apply',
  ];

  /// Zeitstempel in Millisekunden (SQLite).
  static const _nowMs =
      "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";

  /// Schlüssel-Ausdruck: Einzelschlüssel als Text, sonst JSON-Liste.
  static String keyExpr(String row, List<String> pk) => pk.length == 1
      ? 'CAST($row."${pk.single}" AS TEXT)'
      : 'json_array(${pk.map((c) => '$row."$c"').join(', ')})';

  /// Tabellen und Trigger sicherstellen (bei jedem Öffnen, idempotent).
  static Future<void> ensure(AppDatabase db) async {
    await createTables(db);
    final tables = {
      ...syncedTables,
      'profiles': ['id'],
    };
    for (final MapEntry(key: table, value: pk) in tables.entries) {
      final collection = table == 'profiles' ? profileCollection : table;
      for (final (event, row) in [
        ('INSERT', 'NEW'),
        ('UPDATE', 'NEW'),
        ('DELETE', 'OLD'),
      ]) {
        await db.customStatement(
          'CREATE TRIGGER IF NOT EXISTS hub_${event.toLowerCase()}_$table '
          'AFTER $event ON "$table" '
          'WHEN NOT EXISTS (SELECT 1 FROM hub_apply) BEGIN '
          'INSERT INTO hub_outbox (collection, key, ts, hlc) '
          "VALUES ('$collection', ${keyExpr(row, pk)}, $_nowMs, NULL) "
          'ON CONFLICT (collection, key) DO UPDATE SET ts = excluded.ts, '
          'hlc = NULL; END',
        );
      }
    }
  }

  /// v20: bestehenden Suchindex einmalig in den Spiegel übernehmen.
  static Future<void> mirrorFts(AppDatabase db) => db.customStatement(
    'INSERT OR REPLACE INTO fts_src (entity_type, entity_id, title, body) '
    'SELECT entity_type, entity_id, title, body FROM records_fts',
  );
}
