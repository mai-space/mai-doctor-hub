import 'package:flutter/widgets.dart';

import '../../data/app_database.dart';
import 'profile_service.dart';

/// Dienste, die an der Akte eines Profils hängen (Erinnerungen, Kalender,
/// Widgets). Beim Profilwechsel werden sie gestoppt und neu gestartet.
class ProfileRuntime {
  ProfileRuntime({required this.stop, this.refresh});

  final Future<void> Function() stop;

  /// Zeitzone/Sprache geändert: neu planen.
  final Future<void> Function()? refresh;
}

/// Aktives Profil und seine Datenbank. Die Oberfläche hängt über
/// [AppSessionScope] daran; ein Wechsel baut sie mit der neuen Akte neu auf.
class AppSession extends ChangeNotifier {
  AppSession(this.profiles, {required this.startRuntime});

  final ProfileService profiles;
  final Future<ProfileRuntime> Function(AppDatabase db) startRuntime;

  /// Vor einem Wechsel abwarten (z. B. laufender Sync).
  Future<void> Function()? beforeSwitch;

  late Profile _profile;
  late AppDatabase _database;
  ProfileRuntime? _runtime;
  bool _switching = false;

  Profile get profile => _profile;
  AppDatabase get database => _database;
  bool get switching => _switching;

  /// Aktives Profil öffnen (beim Start).
  Future<void> open() async {
    _profile = await profiles.active();
    _database = await profiles.open(_profile);
    _runtime = await startRuntime(_database);
  }

  /// Zu einem anderen Profil wechseln.
  Future<void> switchTo(String profileId) async {
    if (_switching || profileId == _profile.id) return;
    final next = await profiles.byId(profileId);
    if (next == null || next.deleted) return;
    _switching = true;
    notifyListeners();
    final previous = _database;
    try {
      await beforeSwitch?.call();
      await _runtime?.stop();
      await profiles.setActive(next.id);
      _profile = next;
      _database = await profiles.open(next);
      _runtime = await startRuntime(_database);
    } finally {
      _switching = false;
      notifyListeners();
    }
    // Alte Akte erst schließen, wenn die Oberfläche die neue zeigt.
    if (!identical(previous, profiles.main) && !identical(previous, _database)) {
      final binding = WidgetsBinding.instance;
      if (binding.hasScheduledFrame) await binding.endOfFrame;
      await previous.close();
    }
  }

  /// Profil neu laden (z. B. nach Umbenennen oder Sync).
  Future<void> reloadProfile() async {
    final fresh = await profiles.byId(_profile.id);
    if (fresh == null) return;
    _profile = fresh;
    notifyListeners();
  }

  /// Datenbank eines Profils für einen Hintergrundabgleich: die aktive, wenn
  /// es das aktive Profil ist; sonst eine eigene Verbindung, die der
  /// Aufrufer mit [release] wieder schließt.
  Future<AppDatabase> databaseFor(Profile p) async {
    if (p.id == _profile.id) return _database;
    return profiles.open(p);
  }

  Future<void> release(AppDatabase db) async {
    if (identical(db, _database) || identical(db, profiles.main)) return;
    await db.close();
  }

  Future<void> refresh() async => _runtime?.refresh?.call();
}

/// Stellt die [AppSession] im Widget-Baum bereit (fehlt in Tests).
class AppSessionScope extends InheritedNotifier<AppSession> {
  const AppSessionScope({
    super.key,
    required AppSession session,
    required super.child,
  }) : super(notifier: session);

  static AppSession? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppSessionScope>()
      ?.notifier;
}
