import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:mai_hub_client/mai_hub_client.dart';
import 'package:path/path.dart' as p;

import '../../data/app_database.dart';
import '../../data/hub_schema.dart';
import '../file_vault.dart';

/// Transport für Dateien (Blobs, Protokoll § 10.8) – in Tests ersetzbar.
abstract interface class HubBlobTransport {
  Future<void> put(String spaceId, String blobId, Uint8List sealed);
  Future<Uint8List> get(String spaceId, String blobId);

  /// Höchstgröße einer Datei (Klartext) – größere bleiben auf dem Gerät.
  int get maxBytes;
}

/// [HubBlobTransport] über [HubApi].
class ApiBlobTransport implements HubBlobTransport {
  ApiBlobTransport(this.api, {this.maxBytes = 50 * 1024 * 1024});

  final HubApi api;
  @override
  final int maxBytes;

  @override
  Future<void> put(String spaceId, String blobId, Uint8List sealed) =>
      api.putBlob(spaceId, blobId, sealed);

  @override
  Future<Uint8List> get(String spaceId, String blobId) =>
      api.getBlob(spaceId, blobId);
}

/// Brücke zwischen [HubSync] und einer Akte-Datenbank (eine Datenbank je
/// Profil, ein Space je Akte).
///
/// Ausstehendes kommt aus `hub_outbox` (Trigger, siehe [HubSchema]); der Inhalt
/// eines Datensatzes ist die Tabellenzeile als JSON (Spaltennamen wie in
/// SQLite, Zeiten wie drift sie speichert). Gerätebezogene Dateipfade
/// (`local_path`) gehen nie hinaus – die Dateien reisen als verschlüsselte
/// Blobs mit eigenem Schlüssel im Datensatz (`_file`).
///
/// Der `hub`-Bereich (Profile, Familienname) nutzt dieselbe Klasse auf der
/// Hauptdatenbank mit [pushCollections] = `profile`/`family`.
class DriftHubAdapter implements HubSyncAdapter {
  DriftHubAdapter(
    this.db, {
    required this.node,
    required this.pushCollections,
    this.blobs,
    this.directoryFor,
    this.batch = 300,
    this.maxRecordChars = 180 * 1024,
  });

  final AppDatabase db;

  /// Gerät (`device_id`) für eigene Änderungen.
  final String node;

  /// Sammlungen, die dieses Gerät in den Space hochlädt.
  final Set<String> pushCollections;

  /// Ohne Transport werden Dateien nicht übertragen.
  final HubBlobTransport? blobs;

  /// Zielordner für geladene Dateien je Tabelle (`reports`, `symptom_media`).
  final Future<Directory> Function(String table)? directoryFor;

  /// Höchstens so viele Datensätze je Hochladen (Server: `limits.batch`).
  final int batch;

  /// Grenze für das JSON eines Datensatzes (Server: `limits.record_bytes`).
  final int maxRecordChars;

  /// Tabellen, die beim letzten Übernehmen geändert wurden.
  final changedTables = <String>{};

  /// Datensätze, die zu groß sind und lokal bleiben.
  final skipped = <String>{};

  static bool _isRecordTable(String c) => HubSchema.syncedTables.containsKey(c);

  // --- Abhol-Stand ---

  @override
  Future<int> cursor(String spaceId) async {
    final row = await db
        .customSelect(
          'SELECT cursor FROM hub_state WHERE space_id = ?',
          variables: [Variable.withString(spaceId)],
        )
        .getSingleOrNull();
    return row?.read<int>('cursor') ?? 0;
  }

  @override
  Future<void> saveCursor(String spaceId, int cursor) => db.customStatement(
    'INSERT INTO hub_state (space_id, cursor) VALUES (?, ?) '
    'ON CONFLICT (space_id) DO UPDATE SET cursor = excluded.cursor',
    [spaceId, cursor],
  );

  // --- Erstabgleich ---

  /// Alle vorhandenen Zeilen der [pushCollections] als ausstehend markieren
  /// (ts = 0: bei Gleichstand mit dem Server gewinnt der Server).
  Future<void> seed() async {
    for (final c in pushCollections) {
      if (c == 'family') continue;
      final table = c == HubSchema.profileCollection ? 'profiles' : c;
      final pk = c == HubSchema.profileCollection
          ? const ['id']
          : HubSchema.syncedTables[c];
      if (pk == null) continue;
      await db.customStatement(
        'INSERT OR IGNORE INTO hub_outbox (collection, key, ts, hlc) '
        "SELECT '$c', ${HubSchema.keyExpr('t', pk)}, 0, NULL FROM \"$table\" t",
      );
    }
  }

  /// Anzahl ausstehender Änderungen dieses Space.
  Future<int> pendingCount() async {
    if (pushCollections.isEmpty) return 0;
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM hub_outbox WHERE collection IN '
          '(${pushCollections.map((_) => '?').join(', ')})',
          variables: [for (final c in pushCollections) Variable.withString(c)],
        )
        .getSingle();
    return row.read<int>('n') - skipped.length;
  }

  // --- Hochladen ---

  Future<(int hlc, int rev)?> _known(String spaceId, String c, String k) async {
    final row = await db
        .customSelect(
          'SELECT hlc, rev FROM hub_rows WHERE space_id = ? AND collection = ? '
          'AND key = ?',
          variables: [
            Variable.withString(spaceId),
            Variable.withString(c),
            Variable.withString(k),
          ],
        )
        .getSingleOrNull();
    return row == null ? null : (row.read<int>('hlc'), row.read<int>('rev'));
  }

  /// hlc einer ausstehenden Änderung: Änderungszeit, aber immer neuer als der
  /// zuletzt bekannte Stand (sonst verlöre die eigene Änderung).
  Future<int> _hlcFor(String spaceId, String c, String k, int ts, int? hlc) async {
    if (hlc != null) return hlc;
    final known = await _known(spaceId, c, k);
    final next = math.max(ts << 16, (known?.$1 ?? 0) + 1);
    await db.customStatement(
      'UPDATE hub_outbox SET hlc = ? WHERE collection = ? AND key = ? '
      'AND hlc IS NULL',
      [next, c, k],
    );
    return next;
  }

  @override
  Future<List<LocalRecord>> pending(String spaceId) async {
    if (pushCollections.isEmpty) return const [];
    final rows = await db
        .customSelect(
          'SELECT collection, key, ts, hlc FROM hub_outbox WHERE collection IN '
          '(${pushCollections.map((_) => '?').join(', ')}) ORDER BY ts',
          variables: [for (final c in pushCollections) Variable.withString(c)],
        )
        .get();
    final out = <LocalRecord>[];
    for (final r in rows) {
      if (out.length >= batch) break;
      final c = r.read<String>('collection');
      final k = r.read<String>('key');
      if (skipped.contains('$c/$k')) continue;
      final hlc = await _hlcFor(
        spaceId,
        c,
        k,
        r.read<int>('ts'),
        r.read<int?>('hlc'),
      );
      final data = await _read(spaceId, c, k);
      final known = await _known(spaceId, c, k);
      if (data == null && known == null) {
        // Nie hochgeladen und schon wieder weg: nichts zu tun.
        await _dropOutbox(c, k, hlc);
        continue;
      }
      if (data != null && jsonEncode(data).length > maxRecordChars) {
        _shrink(c, data);
        if (jsonEncode(data).length > maxRecordChars) {
          debugPrint('Hub: Datensatz zu groß, bleibt lokal ($c)');
          skipped.add('$c/$k');
          continue;
        }
      }
      out.add(
        LocalRecord(
          collection: c,
          key: k,
          hlc: hlc,
          baseRev: known?.$2 ?? 0,
          deleted: data == null,
          data: data ?? const {},
        ),
      );
    }
    return out;
  }

  /// Große Freitexte kürzen (Berichtstext lässt sich aus der Datei neu
  /// erkennen, Suchtexte neu aufbauen).
  static void _shrink(String c, Map<String, dynamic> data) {
    if (c == 'reports') data['extracted_text'] = null;
    if (c == 'fts_src' && data['body'] is String) {
      final body = data['body'] as String;
      data['body'] = body.substring(0, math.min(body.length, 100 * 1024));
    }
  }

  Future<void> _dropOutbox(String c, String k, int hlc) => db.customStatement(
    'DELETE FROM hub_outbox WHERE collection = ? AND key = ? AND hlc = ?',
    [c, k, hlc],
  );

  /// Inhalt der lokalen Zeile; null = gelöscht.
  Future<Map<String, dynamic>?> _read(String spaceId, String c, String k) async {
    if (c == 'family') {
      final name = await _meta('family_name');
      return name == null ? null : {'name': name};
    }
    if (c == HubSchema.profileCollection) return _readProfile(k);
    final pk = HubSchema.syncedTables[c];
    if (pk == null) return null;
    final values = _keyValues(pk, k);
    final row = await db
        .customSelect(
          'SELECT * FROM "$c" WHERE ${pk.map((col) => '"$col" = ?').join(' AND ')}',
          variables: [for (final v in values) _variable(v)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final data = Map<String, dynamic>.of(row.data);
    if (HubSchema.fileTables.contains(c)) {
      final path = data.remove('local_path') as String? ?? '';
      final file = await _attachFile(spaceId, c, k, path);
      if (file != null) data['_file'] = file;
    }
    return data;
  }

  Future<Map<String, dynamic>?> _readProfile(String id) async {
    final p = await (db.select(
      db.profiles,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (p == null || p.deleted) return null;
    return {
      'name': p.name,
      'short': p.short,
      'color': p.color,
      'avatar_blob': null,
      'birth_year': p.birthYear,
      'user_id': p.userId,
      'managed_by': _jsonList(p.managedBy),
      'kind': p.kind,
    };
  }

  /// Datei hochladen (einmal je Pfad) und Verweis für den Datensatz liefern.
  Future<Map<String, dynamic>?> _attachFile(
    String spaceId,
    String c,
    String k,
    String path,
  ) async {
    final transport = blobs;
    if (transport == null || path.isEmpty) return null;
    final known = await db
        .customSelect(
          'SELECT blob_id, blob_key, local_path, ext FROM hub_blobs '
          'WHERE space_id = ? AND collection = ? AND key = ?',
          variables: [
            Variable.withString(spaceId),
            Variable.withString(c),
            Variable.withString(k),
          ],
        )
        .getSingleOrNull();
    if (known != null && known.read<String>('local_path') == path) {
      return {
        'blob': known.read<String>('blob_id'),
        'key': known.read<String>('blob_key'),
        'ext': known.read<String>('ext'),
      };
    }
    if (!await File(path).exists()) return null;
    final Uint8List plain;
    try {
      plain = await FileVault.current.readBytes(path);
    } catch (e) {
      debugPrint('Hub: Datei nicht lesbar: $e');
      return null;
    }
    if (plain.length > transport.maxBytes) return null;
    final blobId = b64u(HubCrypto.randomBytes(16));
    final key = HubCrypto.randomBytes(32);
    final sealed = await HubCrypto.sealSym(
      key,
      plain,
      HubCrypto.blobAad(spaceId, blobId),
    );
    await transport.put(spaceId, blobId, sealed);
    final ext = p.extension(path);
    await _saveBlob(spaceId, c, k, blobId, b64u(key), path, ext);
    return {'blob': blobId, 'key': b64u(key), 'ext': ext};
  }

  Future<void> _saveBlob(
    String spaceId,
    String c,
    String k,
    String blobId,
    String key,
    String path,
    String ext,
  ) => db.customStatement(
    'INSERT INTO hub_blobs (space_id, collection, key, blob_id, blob_key, '
    'local_path, ext) VALUES (?, ?, ?, ?, ?, ?, ?) '
    'ON CONFLICT (space_id, collection, key) DO UPDATE SET '
    'blob_id = excluded.blob_id, blob_key = excluded.blob_key, '
    'local_path = excluded.local_path, ext = excluded.ext',
    [spaceId, c, k, blobId, key, path, ext],
  );

  @override
  Future<LocalVersion?> localVersion(
    String spaceId,
    String collection,
    String key,
  ) async {
    final out = await db
        .customSelect(
          'SELECT ts, hlc FROM hub_outbox WHERE collection = ? AND key = ?',
          variables: [Variable.withString(collection), Variable.withString(key)],
        )
        .getSingleOrNull();
    if (out != null && pushCollections.contains(collection)) {
      final hlc = await _hlcFor(
        spaceId,
        collection,
        key,
        out.read<int>('ts'),
        out.read<int?>('hlc'),
      );
      return LocalVersion(hlc, node);
    }
    final row = await db
        .customSelect(
          'SELECT hlc, node FROM hub_rows WHERE space_id = ? AND collection = ? '
          'AND key = ?',
          variables: [
            Variable.withString(spaceId),
            Variable.withString(collection),
            Variable.withString(key),
          ],
        )
        .getSingleOrNull();
    return row == null
        ? null
        : LocalVersion(row.read<int>('hlc'), row.read<String>('node'));
  }

  Future<void> _remember(String spaceId, RemoteRecord r) => db.customStatement(
    'INSERT INTO hub_rows (space_id, collection, key, hlc, node, rev) '
    'VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (space_id, collection, key) '
    'DO UPDATE SET hlc = MAX(hlc, excluded.hlc), node = excluded.node, '
    'rev = excluded.rev',
    [spaceId, r.collection, r.key, r.hlc, r.node, r.rev],
  );

  // --- Übernehmen ---

  @override
  Future<void> applyRemote(
    String spaceId,
    RemoteRecord r, {
    required bool apply,
  }) async {
    if (!apply) {
      await _remember(spaceId, r);
      return;
    }
    final c = r.collection;
    final data = Map<String, dynamic>.of(r.data);
    // Dateien zuerst laden (Netz) – außerhalb der Transaktion.
    if (!r.deleted && HubSchema.fileTables.contains(c)) {
      data['local_path'] = await _fetchFile(spaceId, r, data.remove('_file'));
    }
    final oldPath = HubSchema.fileTables.contains(c)
        ? await _localPath(c, r.key)
        : null;
    await db.transaction(() async {
      await db.customStatement('INSERT INTO hub_apply (flag) VALUES (1)');
      try {
        if (c == 'family') {
          if (!r.deleted && data['name'] is String) {
            await _setMeta('family_name', data['name'] as String);
          }
        } else if (c == HubSchema.profileCollection) {
          await _applyProfile(r.key, r.deleted ? null : data);
          changedTables.add('profiles');
        } else if (_isRecordTable(c)) {
          await _applyRow(c, r.key, r.deleted ? null : data);
          changedTables.add(c);
        }
        await db.customStatement(
          'DELETE FROM hub_outbox WHERE collection = ? AND key = ?',
          [c, r.key],
        );
        await _remember(spaceId, r);
      } finally {
        await db.customStatement('DELETE FROM hub_apply');
      }
    });
    // Ersetzte oder gelöschte Datei wegräumen.
    if (oldPath != null &&
        oldPath.isNotEmpty &&
        (r.deleted || data['local_path'] != oldPath)) {
      await _deleteOwned(c, oldPath);
    }
  }

  Future<String?> _localPath(String table, String key) async {
    final row = await db
        .customSelect(
          'SELECT local_path FROM "$table" WHERE id = ?',
          variables: [Variable.withString(key)],
        )
        .getSingleOrNull();
    return row?.read<String>('local_path');
  }

  Future<void> _deleteOwned(String table, String path) async {
    final dirFor = directoryFor;
    if (dirFor == null) return;
    final dir = await dirFor(table);
    if (!p.isWithin(dir.path, path)) return;
    try {
      await File(path).delete();
    } on FileSystemException {
      // schon weg
    }
  }

  /// Datei eines fremden Datensatzes laden; liefert den lokalen Pfad ('' =
  /// Datei fehlt, wie bei einer Sicherung ohne Datei).
  Future<String> _fetchFile(
    String spaceId,
    RemoteRecord r,
    Object? ref,
  ) async {
    final transport = blobs;
    final dirFor = directoryFor;
    if (ref is! Map || transport == null || dirFor == null) {
      return await _localPath(r.collection, r.key) ?? '';
    }
    final blobId = ref['blob'] as String? ?? '';
    final key = ref['key'] as String? ?? '';
    final ext = ref['ext'] as String? ?? '';
    if (!RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(blobId) ||
        !RegExp(r'^(\.[A-Za-z0-9]{1,8})?$').hasMatch(ext)) {
      return '';
    }
    final known = await db
        .customSelect(
          'SELECT blob_id, local_path FROM hub_blobs WHERE space_id = ? '
          'AND collection = ? AND key = ?',
          variables: [
            Variable.withString(spaceId),
            Variable.withString(r.collection),
            Variable.withString(r.key),
          ],
        )
        .getSingleOrNull();
    if (known != null &&
        known.read<String>('blob_id') == blobId &&
        await File(known.read<String>('local_path')).exists()) {
      return known.read<String>('local_path');
    }
    try {
      final sealed = await transport.get(spaceId, blobId);
      final plain = await HubCrypto.openSym(
        unb64u(key),
        sealed,
        HubCrypto.blobAad(spaceId, blobId),
      );
      final dir = await dirFor(r.collection);
      await dir.create(recursive: true);
      final safeKey = r.key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final target = p.join(dir.path, 'hub_${safeKey}_$blobId$ext');
      await FileVault.current.writeBytes(target, plain);
      await _saveBlob(spaceId, r.collection, r.key, blobId, key, target, ext);
      return target;
    } catch (e) {
      debugPrint('Hub: Datei nicht geladen: $e');
      return '';
    }
  }

  Future<void> _applyRow(
    String table,
    String key,
    Map<String, dynamic>? data,
  ) async {
    final pk = HubSchema.syncedTables[table]!;
    final values = _keyValues(pk, key);
    final where = pk.map((col) => '"$col" = ?').join(' AND ');
    if (data == null) {
      await db.customStatement('DELETE FROM "$table" WHERE $where', values);
      if (table == 'fts_src') {
        await db.customStatement(
          'DELETE FROM records_fts WHERE entity_type = ? AND entity_id = ?',
          values,
        );
      }
      return;
    }
    // Nur bekannte Spalten (andere App-Versionen können mehr schicken).
    final columns = await _columns(table);
    final row = <String, Object?>{
      for (final e in data.entries)
        if (columns.contains(e.key) && !pk.contains(e.key))
          e.key: _sqlValue(e.value),
      for (var i = 0; i < pk.length; i++) pk[i]: values[i],
    };
    final names = row.keys.toList();
    final updates = [
      for (final n in names)
        if (!pk.contains(n)) '"$n" = excluded."$n"',
    ];
    await db.customStatement(
      'INSERT INTO "$table" (${names.map((n) => '"$n"').join(', ')}) '
      'VALUES (${names.map((_) => '?').join(', ')}) '
      'ON CONFLICT (${pk.map((c) => '"$c"').join(', ')}) DO '
      '${updates.isEmpty ? 'NOTHING' : 'UPDATE SET ${updates.join(', ')}'}',
      [for (final n in names) row[n]],
    );
    if (table == 'fts_src') {
      await db.customStatement(
        'DELETE FROM records_fts WHERE entity_type = ? AND entity_id = ?',
        values,
      );
      await db.customStatement(
        'INSERT INTO records_fts (entity_type, entity_id, title, body) '
        'VALUES (?, ?, ?, ?)',
        [values[0], values[1], '${data['title'] ?? ''}', '${data['body'] ?? ''}'],
      );
    }
  }

  Future<void> _applyProfile(String id, Map<String, dynamic>? data) async {
    final existing = await (db.select(
      db.profiles,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (data == null) {
      if (existing != null && !existing.isSelf) {
        await (db.update(db.profiles)..where((t) => t.id.equals(id))).write(
          ProfilesCompanion(
            deleted: const Value(true),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }
      return;
    }
    final now = DateTime.now();
    final kind = data['kind'];
    final companion = ProfilesCompanion(
      id: Value(id),
      name: Value('${data['name'] ?? ''}'),
      short: Value(data['short'] as String?),
      color: Value(data['color'] as String?),
      kind: Value(
        kind is String && const {'adult', 'child', 'pet'}.contains(kind)
            ? kind
            : 'adult',
      ),
      birthYear: Value(data['birth_year'] is int ? data['birth_year'] as int : null),
      userId: Value(data['user_id'] as String?),
      managedBy: Value(jsonEncode(_jsonList(data['managed_by']))),
      deleted: const Value(false),
      updatedAt: Value(now),
    );
    if (existing == null) {
      await db.into(db.profiles).insert(
        companion.copyWith(createdAt: Value(now)),
      );
    } else {
      await (db.update(db.profiles)..where((t) => t.id.equals(id))).write(
        companion,
      );
    }
  }

  @override
  Future<void> markPushed(
    String spaceId,
    String collection,
    String key,
    int rev,
    int hlc,
  ) async {
    await db.customStatement(
      'INSERT INTO hub_rows (space_id, collection, key, hlc, node, rev) '
      'VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (space_id, collection, key) '
      'DO UPDATE SET hlc = excluded.hlc, node = excluded.node, rev = excluded.rev',
      [spaceId, collection, key, hlc, node, rev],
    );
    await _dropOutbox(collection, key, hlc);
  }

  /// drift-Streams (Oberfläche, Erinnerungen, Widgets) über Übernommenes
  /// informieren.
  void notifyChanges() {
    if (changedTables.isEmpty) return;
    db.notifyUpdates({for (final t in changedTables) TableUpdate(t)});
    changedTables.clear();
  }

  // --- Hilfen ---

  final _columnCache = <String, Set<String>>{};

  Future<Set<String>> _columns(String table) async =>
      _columnCache[table] ??= {
        for (final r in await db
            .customSelect('PRAGMA table_info("$table")')
            .get())
          r.read<String>('name'),
      };

  Future<String?> _meta(String key) async => (await db
          .customSelect(
            'SELECT value FROM device_meta WHERE key = ?',
            variables: [Variable.withString(key)],
          )
          .getSingleOrNull())
      ?.read<String>('value');

  Future<void> _setMeta(String key, String value) => db.customStatement(
    'INSERT INTO device_meta (key, value) VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    [key, value],
  );

  static List<Object?> _keyValues(List<String> pk, String key) {
    if (pk.length == 1) return [key];
    final list = jsonDecode(key) as List;
    if (list.length != pk.length) {
      throw FormatException('Schlüssel passt nicht: $key');
    }
    return list;
  }

  static Variable<Object> _variable(Object? v) => switch (v) {
    final int i => Variable.withInt(i),
    final double d => Variable.withReal(d),
    final String s => Variable.withString(s),
    _ => Variable<Object>(v),
  };

  static Object? _sqlValue(Object? v) => switch (v) {
    final bool b => b ? 1 : 0,
    final Map<String, dynamic> m => jsonEncode(m),
    final List<dynamic> l => jsonEncode(l),
    _ => v,
  };

  static List<String> _jsonList(Object? raw) {
    Object? v = raw;
    if (v is String) {
      try {
        v = jsonDecode(v);
      } on FormatException {
        return const [];
      }
    }
    return v is List ? [for (final e in v) if (e is String) e] : const [];
  }
}
