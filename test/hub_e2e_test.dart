import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mai_doctor_hub/data/app_database.dart';
import 'package:mai_doctor_hub/data/repositories/records_repository.dart';
import 'package:mai_doctor_hub/services/hub/hub_service.dart';
import 'package:mai_doctor_hub/services/profiles/app_session.dart';
import 'package:mai_doctor_hub/services/profiles/profile_service.dart';
import 'package:mai_hub_client/mai_hub_client.dart' show HubApi;

import 'helpers/test_env.dart';

/// Gegen einen echten Mai Hub (app-hub), nur mit
/// `HUB_E2E_URL=http://localhost:8080 HUB_E2E_SETUP=<code>` (frischer Server):
/// zwei Eltern, ein Kind, die Akte des Kindes geteilt.
class _RealHttp extends HttpOverrides {}

class _Phone {
  _Phone(this.dir);

  final String dir;
  late AppDatabase main;
  late ProfileService profiles;
  late AppSession session;
  late HubService hub;

  Future<void> boot() async {
    Directory(dir).createSync(recursive: true);
    main = AppDatabase(NativeDatabase(File('$dir/main.sqlite')));
    profiles = ProfileService(
      main,
      openFile: (name) => AppDatabase(NativeDatabase(File('$dir/$name'))),
      baseDir: () async => Directory(dir),
    );
    await profiles.ensureSelf();
    session = AppSession(
      profiles,
      startRuntime: (_) async => ProfileRuntime(stop: () async {}),
    );
    await session.open();
    hub = HubService(session);
    await hub.load();
  }

  Future<void> sync() async {
    await hub.idle();
    await hub.syncNow();
    expect(hub.error, isNull);
  }
}

void main() {
  final url = Platform.environment['HUB_E2E_URL'];
  final setup = Platform.environment['HUB_E2E_SETUP'];

  test(
    'two parents share a child record end-to-end encrypted',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final tmp = await Directory.systemTemp.createTemp('hub_e2e');
      useFakePathProvider(tmp.path);
      final suffix = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
      final info = await HubApi.info(url!);

      final alex = _Phone('${tmp.path}/alex');
      await alex.boot();
      await alex.hub.register(
        server: url,
        handle: 'alex$suffix',
        setupCode: info['needs_setup'] == true ? setup : null,
      );
      await alex.sync();
      await alex.hub.createFamily('Familie Beispiel');
      final invite = await alex.hub.inviteText();

      // Akte von Alex selbst und ein Kind.
      await RecordsRepository(alex.main).createNote(body: 'Alex: Allergie');
      final mia = await alex.profiles.create(name: 'Mia', birthYear: 2019);
      await alex.session.switchTo(mia.id);
      await RecordsRepository(alex.session.database)
          .createNote(body: 'Mia: Impfung Masern');
      await alex.sync();

      final sam = _Phone('${tmp.path}/sam');
      await sam.boot();
      await sam.hub.register(server: url, handle: 'sam$suffix', invite: invite);
      await sam.sync();
      expect(sam.hub.waitingForKeys, isTrue);
      await alex.sync(); // verpackt die Schlüssel für Sam
      await sam.sync();
      expect(sam.hub.waitingForKeys, isFalse);
      expect(sam.hub.familyName, 'Familie Beispiel');

      // Alex teilt Mia mit Sam.
      await alex.sync();
      final samId = sam.hub.account!.userId;
      await alex.hub.setManagers((await alex.profiles.byId(mia.id))!, [samId]);
      await alex.sync();
      await sam.sync();
      await sam.sync();

      final samMia = (await sam.profiles.list(
        myUserId: samId,
      )).singleWhere((p) => p.id == mia.id);
      expect(samMia.name, 'Mia');
      final db = await sam.session.databaseFor(samMia);
      final notes = await db.select(db.notes).get();
      expect(notes.map((n) => n.body), ['Mia: Impfung Masern']);
      await sam.session.release(db);
      // Alex' eigene Akte bleibt privat.
      final samOwn = await sam.main.select(sam.main.notes).get();
      expect(samOwn, isEmpty);

      // Sam ergänzt, Alex sieht es.
      final samDb = await sam.session.databaseFor(samMia);
      await RecordsRepository(samDb).createNote(body: 'Sam: Fieber 38,5');
      await sam.session.release(samDb);
      await sam.sync();
      await alex.sync();
      final alexNotes = await alex.session.database
          .select(alex.session.database.notes)
          .get();
      expect(
        alexNotes.map((n) => n.body),
        containsAll(['Mia: Impfung Masern', 'Sam: Fieber 38,5']),
      );

      // Zweites Gerät von Alex per Kopplungslink: eigene Akte kommt mit.
      final link = await alex.hub.deviceLinkText();
      final tablet = _Phone('${tmp.path}/tablet');
      await tablet.boot();
      await tablet.hub.pair(link);
      await tablet.sync();
      await tablet.sync();
      final own = await tablet.main.select(tablet.main.notes).get();
      expect(own.map((n) => n.body), ['Alex: Allergie']);
      final self = await tablet.profiles.ensureSelf();
      final alexSelf = await alex.profiles.ensureSelf();
      expect(self.id, alexSelf.id, reason: 'gleiches Profil auf allen Geräten');
      expect(
        (await tablet.profiles.list(
          myUserId: tablet.hub.account!.userId,
        )).map((p) => p.name),
        contains('Mia'),
      );
    }, _RealHttp()),
    skip: url == null ? 'HUB_E2E_URL nicht gesetzt' : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
