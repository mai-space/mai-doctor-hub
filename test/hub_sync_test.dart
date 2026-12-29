import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mai_doctor_hub/data/app_database.dart';
import 'package:mai_doctor_hub/data/hub_schema.dart';
import 'package:mai_doctor_hub/data/repositories/records_repository.dart';
import 'package:mai_doctor_hub/services/hub/drift_hub_adapter.dart';
import 'package:mai_hub_client/mai_hub_client.dart';

/// Ersatz für den Server: hält Datensätze im Klartext und vergibt Revisionen.
class _Wire {
  int rev = 0;
  final records = <String, RemoteRecord>{};
  final blobs = <String, Uint8List>{};

  Future<int> push(DriftHubAdapter from, String node) async {
    var n = 0;
    for (final l in await from.pending('s')) {
      final rev = ++this.rev;
      records['${l.collection}/${l.key}'] = RemoteRecord(
        collection: l.collection,
        key: l.key,
        hlc: l.hlc,
        node: node,
        by: 'usr_x',
        deleted: l.deleted,
        data: (jsonDecode(jsonEncode(l.data)) as Map).cast<String, dynamic>(),
        rev: rev,
      );
      await from.markPushed('s', l.collection, l.key, rev, l.hlc);
      n++;
    }
    return n;
  }

  Future<void> pull(DriftHubAdapter to) async {
    final since = await to.cursor('s');
    final list = records.values.where((r) => r.rev > since).toList()
      ..sort((a, b) => a.rev.compareTo(b.rev));
    for (final r in list) {
      final wins = HubSync.remoteWins(
        r,
        await to.localVersion('s', r.collection, r.key),
      );
      await to.applyRemote('s', r, apply: wins);
    }
    await to.saveCursor('s', rev);
    to.notifyChanges();
  }
}

class _Blobs implements HubBlobTransport {
  _Blobs(this.wire);
  final _Wire wire;
  @override
  int get maxBytes => 1 << 20;
  @override
  Future<void> put(String spaceId, String blobId, Uint8List sealed) async =>
      wire.blobs[blobId] = sealed;
  @override
  Future<Uint8List> get(String spaceId, String blobId) async =>
      wire.blobs[blobId]!;
}

void main() {
  late AppDatabase a;
  late AppDatabase b;
  late DriftHubAdapter aa;
  late DriftHubAdapter bb;
  late _Wire wire;
  late Directory tmp;

  DriftHubAdapter adapter(AppDatabase db, String node, String dir) =>
      DriftHubAdapter(
        db,
        node: node,
        pushCollections: HubSchema.syncedTables.keys.toSet(),
        blobs: _Blobs(wire),
        directoryFor: (t) async => Directory('${tmp.path}/$dir/$t'),
      );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('hub_sync');
    wire = _Wire();
    a = AppDatabase(NativeDatabase.memory());
    b = AppDatabase(NativeDatabase.memory());
    aa = adapter(a, 'dev_a', 'a');
    bb = adapter(b, 'dev_b', 'b');
    // Erstabgleich wie beim Verbinden.
    await aa.seed();
    await bb.seed();
  });

  tearDown(() async {
    await a.close();
    await b.close();
    await tmp.delete(recursive: true);
  });

  test('app writes reach the other device, without echoing back', () async {
    final records = RecordsRepository(a);
    final noteId = await records.createNote(body: 'Blutdruck morgens messen');
    expect(await wire.push(aa, 'dev_a'), greaterThan(0));
    await wire.pull(bb);

    final note = await (b.select(
      b.notes,
    )..where((t) => t.id.equals(noteId))).getSingle();
    expect(note.body, 'Blutdruck morgens messen');
    // Suchindex kommt mit (Spiegel fts_src → records_fts).
    final hits = await b.searchFts('Blutdruck');
    expect(hits.map((r) => r.read<String>('entity_id')), contains(noteId));
    // Übernommenes erzeugt keine neuen Uploads (nur B's eigener Erstabgleich).
    await wire.push(bb, 'dev_b');
    final before = wire.rev;
    await wire.push(bb, 'dev_b');
    expect(wire.rev, before);
  });

  test('default reminders with fixed ids do not duplicate', () async {
    await wire.push(aa, 'dev_a');
    await wire.pull(bb);
    await wire.push(bb, 'dev_b');
    await wire.pull(aa);
    expect(await a.select(a.reminders).get(), hasLength(2));
    expect(await b.select(b.reminders).get(), hasLength(2));
  });

  test('deletes travel as tombstones; later edit wins', () async {
    final records = RecordsRepository(a);
    final id = await records.createNote(body: 'eins');
    await wire.push(aa, 'dev_a');
    await wire.pull(bb);

    // Beide ändern, B später → B gewinnt überall.
    await (a.update(a.notes)..where((t) => t.id.equals(id))).write(
      const NotesCompanion(body: Value('A')),
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await (b.update(b.notes)..where((t) => t.id.equals(id))).write(
      const NotesCompanion(body: Value('B')),
    );
    await wire.push(bb, 'dev_b');
    await wire.pull(aa); // B ist neuer → überschreibt A's offene Änderung
    await wire.push(aa, 'dev_a');
    await wire.pull(bb);
    for (final db in [a, b]) {
      final n = await (db.select(
        db.notes,
      )..where((t) => t.id.equals(id))).getSingle();
      expect(n.body, 'B');
    }

    await (b.delete(b.notes)..where((t) => t.id.equals(id))).go();
    await wire.push(bb, 'dev_b');
    await wire.pull(aa);
    expect(
      await (a.select(a.notes)..where((t) => t.id.equals(id))).get(),
      isEmpty,
    );
  });

  test('report files travel as encrypted blobs, never as local paths', () async {
    final file = File('${tmp.path}/a/reports/befund.pdf')
      ..createSync(recursive: true)
      ..writeAsBytesSync(utf8.encode('%PDF-1.4 Befund'));
    final now = DateTime.now();
    await a
        .into(a.reports)
        .insert(
          ReportsCompanion.insert(
            id: 'r1',
            title: 'Befund',
            mimeType: 'application/pdf',
            localPath: file.path,
            source: ReportSource.pdf,
            createdAt: now,
          ),
        );
    await wire.push(aa, 'dev_a');
    final record = wire.records['reports/r1']!;
    expect(record.data.containsKey('local_path'), isFalse);
    expect(record.data['_file'], isA<Map<String, dynamic>>());
    // Blob ist verschlüsselt (kein Klartext auf dem „Server“).
    final sealed = wire.blobs.values.single;
    expect(utf8.decode(sealed, allowMalformed: true), isNot(contains('Befund')));

    await wire.pull(bb);
    final report = await (b.select(
      b.reports,
    )..where((t) => t.id.equals('r1'))).getSingle();
    expect(report.localPath, startsWith('${tmp.path}/b/reports/'));
    expect(utf8.decode(File(report.localPath).readAsBytesSync()), '%PDF-1.4 Befund');

    // Unverändert erneut hochladen → kein neuer Blob.
    await (a.update(a.reports)..where((t) => t.id.equals('r1'))).write(
      const ReportsCompanion(title: Value('Befund (neu)')),
    );
    await wire.push(aa, 'dev_a');
    expect(wire.blobs, hasLength(1));
  });

  test('profiles map to the shared hub format', () async {
    final hub = DriftHubAdapter(
      a,
      node: 'dev_a',
      pushCollections: {HubSchema.profileCollection},
    );
    final now = DateTime.now();
    await a
        .into(a.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: 'p1',
            name: 'Mia',
            kind: const Value('child'),
            birthYear: const Value(2019),
            managedBy: const Value('["usr_a"]'),
            hubSpaceId: const Value('spc_local'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final pending = await hub.pending('h');
    final p = pending.singleWhere((r) => r.key == 'p1');
    expect(p.collection, 'profile');
    expect(p.data['name'], 'Mia');
    expect(p.data['kind'], 'child');
    expect(p.data['managed_by'], ['usr_a']);
    expect(p.data.containsKey('hub_space_id'), isFalse);

    // Fremdes Profil aus einer anderen Mai-App übernehmen.
    final other = DriftHubAdapter(
      b,
      node: 'dev_b',
      pushCollections: {HubSchema.profileCollection},
    );
    await other.applyRemote(
      'h',
      RemoteRecord(
        collection: 'profile',
        key: 'p2',
        hlc: 1 << 20,
        node: 'dev_x',
        by: 'usr_x',
        deleted: false,
        data: const {'name': 'Oma', 'kind': 'adult', 'extra': 1},
        rev: 7,
      ),
      apply: true,
    );
    final oma = await (b.select(
      b.profiles,
    )..where((t) => t.id.equals('p2'))).getSingle();
    expect(oma.name, 'Oma');
    expect(await other.pending('h'), isEmpty);
  });
}
