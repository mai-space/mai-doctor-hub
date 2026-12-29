import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mai_doctor_hub/data/app_database.dart';
import 'package:mai_doctor_hub/data/repositories/records_repository.dart';
import 'package:mai_doctor_hub/features/hub/hub_page.dart';
import 'package:mai_doctor_hub/l10n/l10n.dart';
import 'package:mai_doctor_hub/main.dart';
import 'package:mai_doctor_hub/services/hub/hub_service.dart';
import 'package:mai_doctor_hub/services/profiles/app_session.dart';
import 'package:mai_doctor_hub/services/profiles/profile_service.dart';

import 'helpers/test_env.dart';

void main() {
  late AppDatabase main;
  late AppSession session;

  setUpAll(() => initializeDateFormatting('de'));
  setUp(() {
    main = AppDatabase(NativeDatabase.memory());
    session = AppSession(
      ProfileService(main, openFile: (_) => AppDatabase(NativeDatabase.memory())),
      startRuntime: (_) async => ProfileRuntime(stop: () async {}),
    );
  });
  tearDown(() {
    HubService.instance = null;
    return main.close();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('switch to a new child profile from the home header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    useFakePermissions();
    await tester.runAsync(() async {
      await markOnboarded(main);
      await session.profiles.ensureSelf();
      await session.open();
      await session.profiles.create(name: 'Mia');
      await RecordsRepository(main).createNote(body: 'nur Ich');
    });
    await tester.pumpWidget(
      ListenableBuilder(
        listenable: session,
        builder: (_, _) =>
            MaiDoctorHubApp(database: session.database, session: session),
      ),
    );
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('profile-button')));
    await settle(tester);
    expect(find.text('Für wen?'), findsOneWidget);
    expect(find.text('Ich'), findsOneWidget);
    await tester.tap(find.text('Mia'));
    await settle(tester);
    expect(session.profile.name, 'Mia');
    expect(identical(session.database, main), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('family server page offers to connect, nothing on the net', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await session.profiles.ensureSelf();
      await session.open();
    });
    final hub = HubService(session);
    await tester.runAsync(hub.load);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocale.supported,
        locale: const Locale('de'),
        home: HubPage(hub: hub),
      ),
    );
    await settle(tester);
    expect(hub.connected, isFalse);
    expect(find.text('Mit dem eigenen Familienserver abgleichen'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hub-connect')));
    await settle(tester);
    expect(find.byKey(const ValueKey('hub-server')), findsOneWidget);
  });

  test('server address: https only, localhost for testing', () {
    expect(HubService.normalizeServer('hub.example.org/'), 'https://hub.example.org');
    expect(HubService.normalizeServer('http://localhost:8080'), 'http://localhost:8080');
    expect(
      () => HubService.normalizeServer('http://192.168.1.5:8080'),
      throwsA(isA<HubSetupException>()),
    );
  });
}
