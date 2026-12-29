import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mai_doctor_hub/data/app_database.dart';
import 'package:mai_doctor_hub/data/repositories/records_repository.dart';
import 'package:mai_doctor_hub/services/profiles/app_session.dart';
import 'package:mai_doctor_hub/services/profiles/profile_service.dart';

void main() {
  late Directory dir;
  late AppDatabase main;
  late ProfileService profiles;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('profiles');
    main = AppDatabase(NativeDatabase(File('${dir.path}/main.sqlite')));
    profiles = ProfileService(
      main,
      openFile: (n) => AppDatabase(NativeDatabase(File('${dir.path}/$n'))),
      baseDir: () async => dir,
    );
  });

  tearDown(() async {
    await main.close();
    await dir.delete(recursive: true);
  });

  test('self profile is created once and is the main database', () async {
    final a = await profiles.ensureSelf();
    final b = await profiles.ensureSelf();
    expect(a.id, b.id);
    expect(a.name, 'Ich');
    expect(identical(await profiles.open(a), main), isTrue);
    expect((await profiles.active()).id, a.id);
  });

  test('each profile keeps its own record; switching swaps it', () async {
    final self = await profiles.ensureSelf();
    final stops = <String>[];
    final session = AppSession(
      profiles,
      startRuntime: (db) async => ProfileRuntime(
        stop: () async => stops.add('stop'),
      ),
    );
    await session.open();
    await RecordsRepository(session.database).createNote(body: 'Ich');

    final mia = await profiles.create(name: 'mia', birthYear: 2019);
    expect(mia.short, 'M');
    await session.switchTo(mia.id);
    expect(session.profile.id, mia.id);
    expect(stops, ['stop']);
    // Neue Akte: leer, ohne Onboarding.
    final db = session.database;
    expect(await db.select(db.notes).get(), isEmpty);
    expect((await db.select(db.appSettings).getSingle()).onboardingCompleted,
        isTrue);
    await RecordsRepository(db).createNote(body: 'Mia');
    expect((await profiles.active()).id, mia.id);

    await session.switchTo(self.id);
    final notes = await main.select(main.notes).get();
    expect(notes.map((n) => n.body), ['Ich']);
    expect(File('${dir.path}/${ProfileService.fileNameFor(mia.id)}').existsSync(),
        isTrue);

    await profiles.remove(mia, keepProfile: false);
    expect(File('${dir.path}/${ProfileService.fileNameFor(mia.id)}').existsSync(),
        isFalse);
    expect((await profiles.list()).map((p) => p.id), [self.id]);
  });

  test('profiles of other adults stay hidden, managed ones show', () async {
    final self = await profiles.ensureSelf();
    final now = DateTime.now();
    Profile p(String id, {String? userId, String managedBy = '[]'}) => Profile(
      id: id,
      name: id,
      kind: 'adult',
      managedBy: managedBy,
      userId: userId,
      isSelf: false,
      deleted: false,
      createdAt: now,
      updatedAt: now,
    );
    expect(ProfileService.visibleFor(self, 'usr_me'), isTrue);
    expect(ProfileService.visibleFor(p('partner', userId: 'usr_p'), 'usr_me'),
        isFalse);
    expect(
      ProfileService.visibleFor(p('kid', managedBy: '["usr_p"]'), 'usr_me'),
      isFalse,
    );
    expect(
      ProfileService.visibleFor(
        p('kid2', managedBy: '["usr_p","usr_me"]'),
        'usr_me',
      ),
      isTrue,
    );
    expect(ProfileService.visibleFor(p('local'), null), isTrue);
  });
}
