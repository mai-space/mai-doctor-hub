import 'dart:async';

import 'package:drift/drift.dart' show DriftWrappedException;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'data/app_database.dart';
import 'data/database_provider.dart';
import 'data/repositories/container_paths.dart';
import 'data/measure_units.dart';
import 'data/repositories/records_repository.dart' show reportsDirectory;
import 'data/repositories/settings_repository.dart';
import 'data/repositories/symptom_media_repository.dart' show mediaDirectory;
import 'features/check_in/check_in_sheet.dart';
import 'features/cycle/cycle_home_card.dart' show openCyclePage;
import 'features/cycle/mrs_page.dart';
import 'features/home/appointment_detail_page.dart';
import 'features/medications/intake_widgets.dart';
import 'features/onboarding/onboarding_page.dart';
import 'features/psych/psych_page.dart';
import 'features/records/detail_pages.dart';
import 'services/app_lock.dart';
import 'services/assistant/assistant_engine.dart';
import 'services/assistant/hub_assistant_engine.dart';
import 'services/hub/hub_service.dart';
import 'services/notifications/plan_sync.dart';
import 'services/profiles/app_session.dart';
import 'services/profiles/profile_service.dart';
import 'services/calendar/calendar_gateway.dart';
import 'services/calendar/calendar_sync_service.dart';
import 'services/device_platform.dart';
import 'services/notification_service.dart';
import 'services/notifications/appointment_reminders.dart';
import 'services/notifications/cycle_reminders.dart';
import 'services/notifications/medication_reminders.dart';
import 'services/notifications/notification_plan.dart';
import 'services/notifications/psych_reminders.dart';
import 'services/notifications/reminder_service.dart';
import 'services/notifications/vaccination_reminders.dart';
import 'services/file_vault.dart';
import 'services/home_widgets/home_widget_sync.dart';
import 'services/home_widgets/widget_actions.dart';
import 'services/temp_files.dart';
import 'services/time_change_observer.dart';
import 'data/connection/connection.dart';
import 'data/connection/database_key.dart';
import 'l10n/l10n.dart';
import 'shell/app_shell.dart';
import 'theme/app_theme.dart';
import 'widgets/app_lock_gate.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  await initializeDateFormatting();
  AppLocale.update(
    AppLocale.resolve(WidgetsBinding.instance.platformDispatcher.locales),
  );
  await _start();
}

Future<void> _start() async {
  final database = AppDatabase();
  // Schlüssel vorübergehend nicht lesbar (Keystore hakt): nichts verwerfen,
  // sondern erneut versuchen lassen.
  try {
    await database.customSelect('SELECT 1').get();
  } catch (e) {
    if (!_isKeyUnavailable(e)) rethrow;
    await database.close().catchError((Object _) {});
    runApp(_KeyUnavailableApp(onRetry: _start));
    return;
  }
  // Berichte/Medien verschlüsselt; Altdateien im Hintergrund nachziehen.
  FileVault.current = await FileVault.open();
  Future.wait([reportsDirectory(), mediaDirectory()])
      .then((dirs) async {
        var n = 0;
        for (final dir in dirs) {
          n += await FileVault.current.migrate(dir);
        }
        return n;
      })
      .then((n) {
        if (n > 0) debugPrint('$n Dateien verschlüsselt');
      })
      .catchError((Object e) => debugPrint('Verschlüsselung: $e'));

  final notifications = NotificationService.instance;
  await notifications.initialize();
  notifications.onNotificationTap = _openFromNotification;
  // Keine Berechtigungsabfrage beim Start — das passiert im Onboarding.

  // v20: Profile — jede Akte eine eigene Datenbank; „Ich“ ist die
  // Hauptdatenbank. Die Dienste unten hängen an der aktiven Akte.
  final profiles = ProfileService(database);
  await profiles.ensureSelf();
  final session = AppSession(
    profiles,
    startRuntime: (db) => _startRuntime(db, notifications),
  );
  await session.open();

  // v20: optionaler Familien-Sync (ohne eingetragenen Server kein Netz).
  final hub = HubService.instance = HubService(session);
  await hub.load();
  session.beforeSwitch = hub.idle;
  AssistantEngine.current = RoutedAssistantEngine(
    GemmaAssistantEngine(),
    HubAssistantEngine(() => hub),
    () => hub.aiSource == AiSource.hub,
  );
  hub.start();

  var lockEnabled = false;
  try {
    final settings = await SettingsRepository(database).get();
    lockEnabled = settings.appLockEnabled;
  } catch (_) {
    // Settings-Zeile fehlt ggf. in Tests mit leerer DB — ignorieren.
  }

  // Sperre steht vor dem ersten Frame fest → kein Aufblitzen von Daten.
  final appLock = AppLockController(
    authenticator: DeviceLockAuthenticator(),
    enabled: lockEnabled,
  )..attach();
  if (lockEnabled) await SecureWindow.setSecure(true);

  // Zurück im Vordergrund: Zeitzone geändert? → Erinnerungen neu planen,
  // Kalender abgleichen (Events tragen die Gerätezone).
  TimeChangeObserver(() async {
    await notifications.refreshTimeZone();
    await session.refresh();
  }).attach();

  // Sprache im System gewechselt: Texte in Benachrichtigungen und
  // Kalendereinträgen neu erzeugen.
  AppLocale.changes.addListener(() => session.refresh());

  runApp(
    ListenableBuilder(
      listenable: session,
      builder: (context, _) => MaiDoctorHubApp(
        database: session.database,
        appLock: appLock,
        session: session,
      ),
    ),
  );

  // Klartext-Reste früherer Scans, Auswahlen und Freigaben entfernen.
  TempFiles.purge().ignore();

  if (databaseOpenStatus.value?.unreadableCopy != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _showUnreadableData());
  }

  final launch = await notifications.launchPayload();
  if (launch != null) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openFromNotification(launch),
    );
  }
  final widgetLaunch = await _homeWidgets?.launchLink();
  if (widgetLaunch != null) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openFromWidget(widgetLaunch),
    );
  }
}

HomeWidgetSync? _homeWidgets;

/// Dienste der aktiven Akte: Erinnerungen, Kanäle, Einheiten, Kalender,
/// Startbildschirm-Widgets. Beim Profilwechsel gestoppt und neu gestartet.
Future<ProfileRuntime> _startRuntime(
  AppDatabase database,
  NotificationService notifications,
) async {
  // iOS: neuer Container-Pfad nach Update/Wiederherstellung → gespeicherte
  // Dateipfade umbiegen, bevor jemand sie liest.
  if (DevicePlatform.isIOS) {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final moved = await relocateContainerPaths(
        database,
        documentsDir: docs.path,
      );
      if (moved > 0) debugPrint('$moved Dateipfade umgestellt');
    } catch (e) {
      debugPrint('Dateipfade: $e');
    }
  }

  // Erinnerungen sind eigene Einträge; Änderungen planen automatisch neu.
  final plans = <PlanSync>[
    ReminderService(database, notifications),
    AppointmentReminderService(database, notifications),
    MedicationReminderService(database, notifications),
    VaccinationReminderService(database, notifications),
    CycleReminderService(database, notifications),
    PsychReminderService(database, notifications),
  ];
  for (final plan in plans) {
    plan.start();
  }
  // Neues Profil: Erinnerungen der vorigen Akte sofort ersetzen.
  for (final plan in plans) {
    plan.sync().catchError((Object e) => debugPrint('Planung: $e'));
  }

  final subscriptions = <StreamSubscription<Object?>>[];
  // Ein Android-Kanal je Thema in der gewählten Wichtigkeit.
  final topicSettings = SettingsRepository(
    database,
  ).watch().map((s) => s.notificationTopics).distinct();
  // v15: Einheiten auch außerhalb von Widgets (PDF, Assistent) aktuell.
  subscriptions.add(
    SettingsRepository(database).watch().listen(
      (s) => AppUnits.update(UnitPreferences.fromSettings(s)),
      onError: (Object e) => debugPrint('Einheiten: $e'),
    ),
  );
  subscriptions.add(
    topicSettings.listen((raw) {
      notifications
          .applyChannels(NotificationPreferences.parse(raw))
          .catchError((Object e) => debugPrint('Kanäle: $e'));
    }, onError: (Object e) => debugPrint('Kanäle: $e')),
  );

  // Einseitiger Kalender-Export: gleicht bei Änderungen automatisch ab.
  final calendar = AndroidCalendarGateway();
  final calendarSync = calendar.isSupported
      ? (CalendarAutoSync(database, CalendarSyncService(database, calendar))
          ..start())
      : null;

  // Startbildschirm-Widgets (Android) und Uhr-Apps (Wear OS, Apple Watch):
  // Snapshot aktuell halten, Eingaben vom Widget bzw. von der Uhr übernehmen,
  // Tipps aufs Widget öffnen das passende Ziel.
  final homeWidgets = _homeWidgets = HomeWidgetSync.isSupported
      ? (HomeWidgetSync(database)
          ..onOpen = _openFromWidget
          ..start())
      : null;

  return ProfileRuntime(
    stop: () async {
      for (final plan in plans) {
        await plan.dispose();
      }
      for (final s in subscriptions) {
        await s.cancel();
      }
      await calendarSync?.dispose();
      await homeWidgets?.stop();
    },
    refresh: () async {
      final settings = await SettingsRepository(database).get();
      await notifications.applyChannels(
        NotificationPreferences.parse(settings.notificationTopics),
      );
      for (final plan in plans) {
        await plan.sync();
      }
      calendarSync?.trigger();
    },
  );
}

bool _isKeyUnavailable(Object e) =>
    e is DatabaseKeyUnavailable ||
    (e is DriftWrappedException && e.cause is DatabaseKeyUnavailable);

class _KeyUnavailableApp extends StatelessWidget {
  const _KeyUnavailableApp({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      supportedLocales: AppLocale.supported,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_clock_outlined, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.settingsKeyUnavailableTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.settingsKeyUnavailableText,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: onRetry,
                    child: Text(context.l10n.commonRetry),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Die gespeicherte Datenbank ließ sich nicht entschlüsseln (z. B. Schlüssel
/// nach Zurücksetzen des Keystores verloren) und wurde beiseitegelegt.
void _showUnreadableData() {
  final context = appNavigatorKey.currentContext;
  if (context == null) return;
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.lock_reset),
      title: Text(context.l10n.settingsUnreadableTitle),
      content: Text(context.l10n.settingsUnreadableText),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.commonUnderstood),
        ),
      ],
    ),
  );
}

void _openFromNotification(String? payload) {
  final context = appNavigatorKey.currentContext;
  if (context == null) return;
  final symptomIds = CheckInPayload.decode(payload);
  if (symptomIds != null) showCheckInSheet(context, symptomIds: symptomIds);
  if (MedicationPayload.decode(payload) case (final id, final at)?) {
    showIntakeConfirmDialog(context, id, at);
  }
  final vaccinationId = VaccinationPayload.decode(payload);
  if (vaccinationId != null) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VaccinationDetailPage(vaccinationId: vaccinationId),
      ),
    );
  }
  switch (CyclePayload.decode(payload)) {
    case CyclePayload.mrs:
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const MrsPage()));
    case final String _:
      openCyclePage(context);
  }
  if (PsychPayload.decode(payload) != null) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PsychPage()));
  }
  final appointmentId = AppointmentPayload.decode(payload);
  if (appointmentId != null) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AppointmentDetailPage(appointmentId: appointmentId),
      ),
    );
  }
}

/// Tipp auf ein Startbildschirm-Widget. Die App-Sperre liegt darüber
/// ([AppLockGate]) — ohne Entsperren ist nichts zu sehen.
void _openFromWidget(WidgetLink link) {
  final context = appNavigatorKey.currentContext;
  if (context == null) return;
  // Ein Ziel nach dem anderen: offene Blätter/Seiten vom letzten Tipp weg.
  Navigator.of(context).popUntil((route) => route.isFirst);
  switch (link) {
    case AppointmentLink(:final id):
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AppointmentDetailPage(appointmentId: id),
        ),
      );
    case AppointmentsLink():
      break;
    case MedicationsLink():
      showTodayMedicationsSheet(context);
    case CheckInLink(:final symptomId):
      showCheckInSheet(
        context,
        symptomIds: [?symptomId],
      );
  }
}

class MaiDoctorHubApp extends StatefulWidget {
  const MaiDoctorHubApp({
    super.key,
    required this.database,
    this.appLock,
    this.session,
  });

  final AppDatabase database;

  /// v20: aktives Profil (fehlt in Tests: dann nur die eine Akte).
  final AppSession? session;

  /// Ohne Angabe: Sperre aus (z. B. in Tests).
  final AppLockController? appLock;

  @override
  State<MaiDoctorHubApp> createState() => _MaiDoctorHubAppState();
}

class _MaiDoctorHubAppState extends State<MaiDoctorHubApp> {
  late final AppLockController _lock =
      widget.appLock ??
      AppLockController(authenticator: DeviceLockAuthenticator());

  @override
  void dispose() {
    if (widget.appLock == null) _lock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final app = DatabaseScope(
      database: widget.database,
      child: AppLockScope(
        controller: _lock,
        child: MaterialApp(
          navigatorKey: appNavigatorKey,
          onGenerateTitle: (context) => context.l10n.appTitle,
          debugShowCheckedModeBanner: false,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          localeListResolutionCallback: (locales, _) {
            final locale = AppLocale.resolve(locales ?? const []);
            AppLocale.update(locale);
            return locale;
          },
          theme: AppTheme.light(),
          builder: (context, child) => AppLockGate(child: child!),
          // Neue Akte → alle Seiten frisch (Streams hängen an der Datenbank).
          home: _Home(key: ObjectKey(widget.database)),
        ),
      ),
    );
    return session == null
        ? app
        : AppSessionScope(session: session, child: app);
  }
}

/// Onboarding beim ersten Start, danach die App.
class _Home extends StatelessWidget {
  const _Home({super.key});

  @override
  Widget build(BuildContext context) {
    final db = DatabaseScope.of(context);
    return StreamBuilder<bool>(
      stream: SettingsRepository(db)
          .watch()
          .map((s) => s.onboardingCompleted)
          .distinct(),
      builder: (context, snapshot) => switch (snapshot.data) {
        null => const Scaffold(body: SizedBox.shrink()),
        false => const OnboardingPage(),
        true => const AppShell(),
      },
    );
  }
}
