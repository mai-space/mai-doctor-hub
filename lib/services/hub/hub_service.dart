import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show TableUpdate, Value;
import 'package:flutter/widgets.dart';
import 'package:mai_hub_client/mai_hub_client.dart';

import '../../data/app_database.dart';
import '../../data/hub_schema.dart';
import '../../data/repositories/records_repository.dart' show reportsDirectory;
import '../../data/repositories/symptom_media_repository.dart'
    show mediaDirectory;
import '../../l10n/l10n.dart';
import '../profiles/app_session.dart';
import '../profiles/profile_service.dart';
import 'device_meta.dart';
import 'drift_hub_adapter.dart';

/// Fehler beim Einrichten, mit Text für die Oberfläche.
class HubSetupException implements Exception {
  const HubSetupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Woher Antworten des Assistenten kommen.
enum AiSource {
  /// Gemma auf dem Gerät (Standard, nichts verlässt das Gerät).
  device,

  /// KI-Gateway des Familienservers (Klartext an den eigenen Server).
  hub,
}

/// Optionaler Familien-Sync über den selbst gehosteten Mai Hub
/// (app-hub, `docs/CLIENT-GUIDE.md`).
///
/// - Ohne Server: keinerlei Netzverkehr, alles bleibt lokal.
/// - Jede Akte (Profil) liegt in einem eigenen Space: „Ich“ im persönlichen
///   `doctor`-Space (alle eigenen Geräte), verwaltete Profile (z. B. ein
///   Kind) in einem geteilten Space, auf Wunsch mit weiteren Eltern.
/// - Profile selbst stehen im gemeinsamen `hub`-Bereich, damit alle Mai-Apps
///   dieselben Personen kennen.
/// - Inhalte sind Ende-zu-Ende verschlüsselt; der Server sieht keine Daten.
class HubService extends ChangeNotifier with WidgetsBindingObserver {
  HubService(this.session);

  static HubService? instance;

  static const app = 'doctor';

  final AppSession session;

  ProfileService get profiles => session.profiles;
  AppDatabase get main => profiles.main;
  late final meta = DeviceMeta(main);

  HubAccount? _account;
  HubApi? _api;

  bool _syncing = false;
  String? _error;
  DateTime? _lastSync;
  List<Map<String, dynamic>> _families = const [];
  Map<String, dynamic>? _ai;
  AiSource _aiSource = AiSource.device;
  String? _familyName;
  bool _waiting = false;

  Timer? _periodic;
  Timer? _debounce;
  StreamSubscription<void>? _changes;
  AppDatabase? _watched;
  Future<void>? _running;
  bool _again = false;

  HubAccount? get account => _account;
  HubApi? get api => _api;
  bool get connected => _account != null && _account!.deviceId.isNotEmpty;
  bool get syncing => _syncing;
  String? get error => _error;
  DateTime? get lastSync => _lastSync;
  List<Map<String, dynamic>> get families => _families;
  String? get familyId =>
      _families.isEmpty ? null : _families.first['family_id'] as String?;
  bool get isFamilyAdmin =>
      _families.isNotEmpty && _families.first['role'] == 'admin';
  String? get familyName => _familyName;
  AiSource get aiSource => _aiSource;

  /// Beigetreten, aber noch ohne Schlüssel (Freigabe durch die Familie).
  bool get waitingForKeys => _waiting;

  /// Familienmitglieder außer mir (`user_id`, `handle`).
  List<Map<String, dynamic>> get otherMembers => [
    for (final m in (_families.firstOrNull?['members'] as List? ?? const []))
      if (m is Map && m['user_id'] != _account?.userId)
        m.cast<String, dynamic>(),
  ];

  /// KI des Familienservers: an und für diese App freigegeben?
  bool get aiAvailable =>
      connected && _ai?['enabled'] == true && _ai?['allowed'] == true;

  bool get aiEnabledOnServer => connected && _ai?['enabled'] == true;

  bool get aiAllowedForApp {
    final apps = (_families.firstOrNull?['settings'] as Map?)?['ai_apps'];
    return apps is List && (apps.contains(app) || apps.contains('*'));
  }

  // --- Laden / Speichern ---

  /// Gespeicherten Anmeldestand laden (beim Start, ohne Netz).
  Future<void> load() async {
    final raw = await meta.get(DeviceMeta.hubAccount);
    if (raw != null) {
      try {
        _account = await HubAccount.decode(raw);
        _api = HubApi(_account!);
      } catch (e) {
        debugPrint('Hub: Anmeldestand nicht lesbar: $e');
      }
    }
    final last = int.tryParse(await meta.get(DeviceMeta.lastSync) ?? '');
    _lastSync = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last);
    _familyName = await meta.get(DeviceMeta.familyName);
    _aiSource = switch (await meta.get(DeviceMeta.aiSource)) {
      'hub' => AiSource.hub,
      _ => AiSource.device,
    };
    final fam = await meta.get(DeviceMeta.hubFamily);
    if (fam != null) {
      try {
        _families = (jsonDecode(fam) as List).cast<Map<String, dynamic>>();
      } catch (_) {
        _families = const [];
      }
    }
    notifyListeners();
  }

  Future<void> _saveAccount() async {
    final acc = _account;
    await meta.set(DeviceMeta.hubAccount, acc?.encode());
  }

  // --- Einrichten ---

  /// Adresse prüfen (`/v1/info`, Protokoll 1, Kryptosuite `mai-hub-1`).
  static Future<Map<String, dynamic>> checkServer(String raw) async {
    final url = normalizeServer(raw);
    final Map<String, dynamic> info;
    try {
      info = await HubApi.info(url).timeout(const Duration(seconds: 15));
    } catch (e) {
      throw HubSetupException(AppLocale.strings.hubErrorUnreachable('$e'));
    }
    final crypto = info['crypto'];
    if (info['protocol'] != 1 ||
        !(crypto is List && crypto.contains(HubCrypto.suite))) {
      throw HubSetupException(AppLocale.strings.hubErrorIncompatible);
    }
    return {...info, 'url': url};
  }

  /// Adresse vereinheitlichen; ohne Schema `https://`. Klartext-HTTP nur
  /// für lokale Testserver (Emulator, eigener Rechner).
  static String normalizeServer(String raw) {
    var s = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (!s.contains('://')) s = 'https://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) {
      throw HubSetupException(AppLocale.strings.hubErrorAddress);
    }
    const local = {'localhost', '127.0.0.1', '10.0.2.2'};
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' && local.contains(uri.host))) {
      throw HubSetupException(AppLocale.strings.hubErrorHttps);
    }
    return s;
  }

  static String get _deviceName =>
      Platform.isIOS ? 'Ärzte (iOS)' : 'Ärzte (Android)';

  /// Neues Konto (erstes Gerät). [invite] = Einladungslink `maihub:1/invite…`
  /// oder nur der Code; [setupCode] für den ersten Nutzer des Servers.
  Future<void> register({
    required String server,
    required String handle,
    String? setupCode,
    String? invite,
  }) async {
    final link = invite == null ? null : HubLink.tryParse(invite);
    final inviteLink = link is InviteLink ? link : null;
    final url = normalizeServer(inviteLink?.server ?? server);
    final acc = await HubAccount.create(
      server: url,
      app: app,
      handle: handle.trim(),
      identity: await Identity.generate(),
    );
    final Map<String, dynamic> out;
    try {
      out = await HubApi.register(
        acc,
        setupCode: setupCode?.trim().isEmpty ?? true ? null : setupCode!.trim(),
        inviteCode:
            inviteLink?.code ??
            (invite?.trim().isEmpty ?? true ? null : invite!.trim()),
        deviceName: _deviceName,
      );
    } on HubApiException catch (e) {
      throw HubSetupException(AppLocale.strings.hubErrorServer(e.message));
    }
    // Sicherheitscode des Einladenden prüfen und Identität merken (§ 4.3).
    if (inviteLink != null && inviteLink.fingerprint.isNotEmpty) {
      var matched = false;
      for (final f in (out['families'] as List? ?? const [])) {
        for (final m in ((f as Map)['members'] as List? ?? const [])) {
          final id = PublicIdentity.fromJson(
            ((m as Map)['identity'] as Map).cast<String, dynamic>(),
          );
          final fp = (await id.fingerprint()).replaceAll(' ', '');
          if (fp == inviteLink.fingerprint) {
            acc.pin(m['user_id'] as String, id, verified: true);
            matched = true;
          }
        }
      }
      if (!matched) {
        throw HubSetupException(AppLocale.strings.hubErrorFingerprint);
      }
    }
    await _connected(acc);
  }

  /// Zweite Mai-App oder weiteres Gerät desselben Kontos (`maihub:1/link…`).
  Future<void> pair(String text) async {
    final link = HubLink.tryParse(text);
    if (link is! DeviceLink) {
      throw HubSetupException(AppLocale.strings.hubErrorLink);
    }
    normalizeServer(link.server);
    final Map<String, dynamic> secret;
    try {
      secret = await HubApi.fetchLink(link);
    } catch (e) {
      throw HubSetupException(AppLocale.strings.hubErrorServer('$e'));
    }
    await _enroll(link.server, secret);
  }

  /// Wiederherstellung mit dem Wiederherstellungsschlüssel.
  Future<void> recover({
    required String server,
    required String handle,
    required String recoveryKey,
  }) async {
    final url = normalizeServer(server);
    final Map<String, dynamic> secret;
    try {
      secret = await HubApi.recover(url, handle.trim(), recoveryKey.trim());
    } catch (e) {
      throw HubSetupException(AppLocale.strings.hubErrorRecovery('$e'));
    }
    await _enroll(url, secret);
  }

  Future<void> _enroll(String server, Map<String, dynamic> secret) async {
    final acc = await HubAccount.create(
      server: server,
      app: app,
      handle: secret['handle'] as String,
      identity: await Identity.fromSecret(secret),
    );
    acc.userId = secret['user_id'] as String;
    try {
      await HubApi.enroll(acc, deviceName: _deviceName);
    } on HubApiException catch (e) {
      throw HubSetupException(AppLocale.strings.hubErrorServer(e.message));
    }
    await _connected(acc);
  }

  Future<void> _connected(HubAccount acc) async {
    _account = acc;
    _api = HubApi(acc);
    _error = null;
    await _saveAccount();
    notifyListeners();
    _watchActive();
    unawaited(syncNow());
  }

  /// Verbindung auf diesem Gerät trennen. Lokale Daten bleiben, der
  /// Sync-Stand wird vergessen (beim erneuten Verbinden gleicht alles neu ab).
  Future<void> disconnect() async {
    await idle();
    _account = null;
    _api = null;
    _families = const [];
    _ai = null;
    _error = null;
    _lastSync = null;
    await _saveAccount();
    await meta.set(DeviceMeta.hubFamily, null);
    await meta.set(DeviceMeta.lastSync, null);
    await meta.set(DeviceMeta.aiSource, null);
    _aiSource = AiSource.device;
    for (final profile in await profiles.list()) {
      final db = await session.databaseFor(profile);
      try {
        await _forgetSyncState(db);
      } finally {
        await session.release(db);
      }
      if (profile.hubSpaceId != null) {
        await _localOnly(
          main,
          'UPDATE profiles SET hub_space_id = NULL WHERE id = ?',
          [profile.id],
        );
      }
    }
    await _forgetSyncState(main);
    notifyListeners();
  }

  static Future<void> _forgetSyncState(AppDatabase db) async {
    for (final t in ['hub_rows', 'hub_state', 'hub_blobs']) {
      await db.customStatement('DELETE FROM $t');
    }
    await db.customStatement(
      "DELETE FROM device_meta WHERE key LIKE 'hub_seeded:%'",
    );
  }

  // --- Konto / Familie ---

  Future<String> createRecoveryKey() => _api!.setupRecovery();

  Future<String> deviceLinkText() async =>
      (await _api!.createDeviceLink()).encode();

  Future<String> fingerprint() async =>
      _account!.identity.public.fingerprint();

  Future<void> createFamily(String name) async {
    await _api!.createFamily();
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) {
      await meta.set(DeviceMeta.familyName, trimmed);
      _familyName = trimmed;
      // Familienname als `family/main` in den Familien-hub-Space (§ 9).
      await main.customStatement(
        'INSERT INTO hub_outbox (collection, key, ts, hlc) '
        "VALUES ('family', 'main', ?, NULL) ON CONFLICT (collection, key) "
        'DO UPDATE SET ts = excluded.ts, hlc = NULL',
        [DateTime.now().millisecondsSinceEpoch],
      );
    }
    await syncNow();
  }

  Future<String> inviteText() async {
    final fid = familyId;
    if (fid == null) throw StateError('Keine Familie');
    return (await _api!.createInvite(
      fid,
      familyName: _familyName ?? '',
    )).encode();
  }

  /// Admin: KI für Doctor Hub in der Familie freigeben/sperren.
  Future<void> setAiAllowed(bool allowed) async {
    final fid = familyId;
    if (fid == null) return;
    final current = [
      for (final a
          in ((_families.first['settings'] as Map?)?['ai_apps'] as List? ??
              const []))
        '$a',
    ];
    final next = {...current}..remove(app);
    if (allowed) next.add(app);
    await _api!.setFamilySettings(fid, aiApps: next.toList());
    await _refreshFamilies();
    await refreshAi();
  }

  Future<void> setAiSource(AiSource source) async {
    _aiSource = source;
    await meta.set(DeviceMeta.aiSource, source.name);
    notifyListeners();
  }

  Future<void> refreshAi() async {
    if (!connected) return;
    try {
      _ai = await _api!.aiInfo();
    } catch (e) {
      _ai = null;
    }
    notifyListeners();
  }

  /// Anfrage an das KI-Gateway (nur auf ausdrückliche Aktion).
  Future<String> aiChat(List<Map<String, dynamic>> messages, {int? maxTokens}) {
    if (!aiAvailable) throw StateError('KI des Familienservers nicht verfügbar');
    return _api!.aiChat(
      messages,
      familyId: familyId,
      temperature: 0.3,
      maxTokens: maxTokens,
    );
  }

  Future<void> _refreshFamilies() async {
    _families = await _api!.families();
    await meta.set(DeviceMeta.hubFamily, jsonEncode(_families));
    final acc = _account!;
    for (final f in _families) {
      for (final m in (f['members'] as List? ?? const [])) {
        final uid = (m as Map)['user_id'] as String;
        final raw = m['identity'];
        if (uid == acc.userId || raw is! Map) continue;
        try {
          acc.pin(uid, PublicIdentity.fromJson(raw.cast<String, dynamic>()));
        } on IdentityChangedException {
          _error = AppLocale.strings.hubErrorIdentityChanged('${m['handle']}');
        }
      }
    }
  }

  /// Verwaltete Profile mit diesen Konten teilen (Eltern).
  Future<void> setManagers(Profile profile, List<String> userIds) async {
    final me = _account?.userId;
    final managers = {?me, ...userIds}.toList();
    await profiles.update(profile.id, managedBy: managers);
    await syncNow();
  }

  // --- Automatischer Abgleich ---

  /// Beim Start: Abgleich jetzt, bei Rückkehr in den Vordergrund, nach
  /// lokalen Änderungen (entprellt) und alle 15 Minuten im Vordergrund.
  void start() {
    WidgetsBinding.instance.addObserver(this);
    session.addListener(_watchActive);
    _periodic = Timer.periodic(const Duration(minutes: 15), (_) => _soon());
    _watchActive();
    if (connected) _soon(const Duration(seconds: 2));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_watchActive);
    _periodic?.cancel();
    _debounce?.cancel();
    _changes?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _soon(const Duration(seconds: 1));
  }

  void _watchActive() {
    final db = session.database;
    if (identical(db, _watched) || !connected) return;
    _changes?.cancel();
    _watched = db;
    final tables = {
      for (final t in db.allTables)
        if (HubSchema.syncedTables.containsKey(t.actualTableName) ||
            t.actualTableName == 'profiles')
          t,
    };
    _changes = db
        .watchTables(tables)
        .skip(1)
        .listen((_) => _soon(), onError: (Object _) {});
  }

  void _soon([Duration delay = const Duration(seconds: 4)]) {
    if (!connected) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () => syncNow().ignore());
  }

  /// Bis ein laufender Abgleich fertig ist.
  Future<void> idle() async {
    while (_running != null) {
      await _running!.catchError((Object _) {});
    }
  }

  /// Jetzt abgleichen (Profile und alle Akten). Läuft nie doppelt.
  Future<void> syncNow() async {
    if (!connected) return;
    if (_running != null) {
      _again = true;
      return _running;
    }
    final run = _syncAll();
    _running = run;
    _syncing = true;
    notifyListeners();
    try {
      await run;
      _error = null;
      _lastSync = DateTime.now();
      await meta.set(
        DeviceMeta.lastSync,
        '${_lastSync!.millisecondsSinceEpoch}',
      );
    } on IdentityChangedException catch (e) {
      _error = AppLocale.strings.hubErrorIdentityChanged(e.userId);
    } on HubApiException catch (e) {
      _error = AppLocale.strings.hubErrorServer(e.message);
    } catch (e) {
      _error = AppLocale.strings.hubErrorSync('$e');
      debugPrint('Hub: Abgleich fehlgeschlagen: $e');
    } finally {
      _running = null;
      _syncing = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      _soon(const Duration(seconds: 1));
    }
  }

  Future<void> _syncAll() async {
    final api = _api!;
    final acc = _account!;
    final clock = Hlc(int.tryParse(await meta.get(DeviceMeta.hubClock) ?? '') ?? 0);
    await _refreshFamilies();
    final fid = familyId;
    await refreshAi();

    // 1. Gemeinsamer Bereich `hub`: Profile (und Familienname).
    final probe = HubSync(api, _NoAdapter(), clock: clock);
    final target = fid != null
        ? await probe.ensureSpace(kind: 'family', familyId: fid, app: 'hub')
        : await probe.ensureSpace(kind: 'personal', app: 'hub');
    final targetId = target['space_id'] as String;
    final self = await profiles.ensureSelf();
    final firstContact = self.userId != acc.userId;
    for (var s in await api.spaces(app: 'hub')) {
      final sid = s['space_id'] as String;
      // Der Ziel-Space folgt unten mit Hochladen. Beim ersten Kontakt wird er
      // vorher nur abgeholt, um das eigene Profil mit einem schon
      // vorhandenen (aus einer anderen Mai-App) zusammenzuführen.
      if (sid == targetId && !firstContact) continue;
      final adapter = DriftHubAdapter(
        main,
        node: acc.deviceId,
        pushCollections: const {},
      );
      final hs = HubSync(api, adapter, clock: clock);
      try {
        s = await hs.maintain(s);
      } on StateError {
        continue; // noch kein Schlüssel für dieses Konto
      }
      await hs.syncSpace(sid);
      adapter.notifyChanges();
    }
    if (firstContact) await _mergeSelf(acc.userId);
    // Lokal angelegte Profile gehören dem eigenen Konto (managed_by, § 9).
    for (final p in await profiles.list(myUserId: acc.userId)) {
      if (!p.isSelf && ProfileService.managersOf(p).isEmpty) {
        await profiles.update(p.id, managedBy: [acc.userId]);
      }
    }
    final hubAdapter = DriftHubAdapter(
      main,
      node: acc.deviceId,
      pushCollections: {
        HubSchema.profileCollection,
        if (isFamilyAdmin) 'family',
      },
    );
    final hubSync = HubSync(api, hubAdapter, clock: clock);
    _waiting = false;
    try {
      await hubSync.maintain(await api.space(targetId));
      await _seedOnce(main, hubAdapter, targetId);
      await _drain(hubSync, hubAdapter, targetId);
      hubAdapter.notifyChanges();
    } on StateError {
      // Gerade beigetreten: ein Familienmitglied muss den Schlüssel noch
      // freigeben (geschieht bei dessen nächstem Abgleich automatisch).
      _waiting = true;
    }
    _familyName = await meta.get(DeviceMeta.familyName);

    // 2. Akten: ein Space je Profil.
    final doctorSpaces = await api.spaces(app: app);
    final members = {for (final m in otherMembers) m['user_id'] as String};
    for (final profile in await profiles.list(myUserId: acc.userId)) {
      final space = await _spaceFor(
        profile,
        doctorSpaces,
        fid,
        members,
        clock,
      );
      if (space == null) continue;
      final sid = space['space_id'] as String;
      final db = await session.databaseFor(profile);
      try {
        final adapter = DriftHubAdapter(
          db,
          node: acc.deviceId,
          pushCollections: HubSchema.syncedTables.keys.toSet(),
          blobs: ApiBlobTransport(api),
          directoryFor: (table) =>
              table == 'reports' ? reportsDirectory() : mediaDirectory(),
        );
        final hs = HubSync(api, adapter, clock: clock);
        try {
          await hs.maintain(space);
        } on StateError {
          _waiting = true; // Wrap fehlt noch (Freigabe durch ein Mitglied)
          continue;
        }
        await _seedOnce(db, adapter, sid);
        await _drain(hs, adapter, sid);
        adapter.notifyChanges();
      } finally {
        await session.release(db);
      }
    }
    await meta.set(DeviceMeta.hubClock, '${clock.last}');
    await _saveAccount();
    await session.reloadProfile();
  }

  /// Hochladen in Runden (Server-Grenze je Anfrage), bis nichts mehr aussteht.
  static Future<void> _drain(
    HubSync hs,
    DriftHubAdapter adapter,
    String sid,
  ) async {
    for (var round = 0; round < 50; round++) {
      final r = await hs.syncSpace(sid);
      if (r.pushed == 0 || await adapter.pendingCount() <= 0) break;
    }
  }

  static Future<void> _seedOnce(
    AppDatabase db,
    DriftHubAdapter adapter,
    String sid,
  ) async {
    final meta = DeviceMeta(db);
    final key = '${DeviceMeta.seeded}:$sid';
    if (await meta.get(key) != null) return;
    await adapter.seed();
    await meta.set(key, '1');
  }

  /// Eigenes Profil mit dem Profil desselben Kontos aus einer anderen
  /// Mai-App zusammenführen (gleiche Profil-ID überall) oder Konto eintragen.
  Future<void> _mergeSelf(String userId) async {
    final self = await profiles.ensureSelf();
    final all = await main.select(main.profiles).get();
    final existing = all
        .where((p) => !p.isSelf && p.userId == userId && !p.deleted)
        .firstOrNull;
    if (existing != null) {
      await main.transaction(() async {
        await main.customStatement('INSERT INTO hub_apply (flag) VALUES (1)');
        try {
          await (main.delete(
            main.profiles,
          )..where((t) => t.id.equals(existing.id))).go();
          await main.customStatement(
            "DELETE FROM hub_outbox WHERE collection = 'profile' AND key = ?",
            [self.id],
          );
          await (main.update(
            main.profiles,
          )..where((t) => t.id.equals(self.id))).write(
            ProfilesCompanion(
              id: Value(existing.id),
              name: Value(existing.name),
              short: Value(existing.short),
              color: Value(existing.color),
              birthYear: Value(existing.birthYear),
              kind: Value(existing.kind),
              userId: Value(userId),
            ),
          );
        } finally {
          await main.customStatement('DELETE FROM hub_apply');
        }
      });
      if (await meta.get(DeviceMeta.activeProfile) == self.id) {
        await meta.set(DeviceMeta.activeProfile, existing.id);
      }
      main.notifyUpdates({const TableUpdate('profiles')});
    } else {
      await (main.update(main.profiles)..where((t) => t.id.equals(self.id)))
          .write(
            ProfilesCompanion(
              userId: Value(userId),
              managedBy: Value(jsonEncode([userId])),
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
  }

  /// Space der Akte eines Profils finden oder anlegen.
  Future<Map<String, dynamic>?> _spaceFor(
    Profile profile,
    List<Map<String, dynamic>> spaces,
    String? fid,
    Set<String> familyMembers,
    Hlc clock,
  ) async {
    final api = _api!;
    final me = _account!.userId;
    final hs = HubSync(api, _NoAdapter(), clock: clock);
    Map<String, dynamic>? space;
    if (profile.hubSpaceId != null) {
      space = spaces
          .where((s) => s['space_id'] == profile.hubSpaceId)
          .firstOrNull;
    }
    if (space == null && profile.isSelf) {
      space = await hs.ensureSpace(kind: 'personal');
    }
    if (space == null) {
      // Von einem anderen Elternteil angelegt?
      for (final s in spaces.where((s) => s['kind'] == 'shared')) {
        try {
          final m = await hs.openMeta(s);
          if (m?['profile'] == profile.id) {
            space = s;
            break;
          }
        } catch (_) {
          // noch kein Schlüssel oder fremdes Format
        }
      }
    }
    final managers = ProfileService.managersOf(profile);
    final wanted = [
      for (final u in managers)
        if (u != me && familyMembers.contains(u)) u,
    ];
    if (space == null) {
      if (managers.isNotEmpty && !managers.contains(me)) return null;
      space = await hs.createSharedSpace(
        familyId: fid,
        members: wanted,
        meta: {'v': 1, 'profile': profile.id},
      );
    }
    final sid = space['space_id'] as String;
    if (profile.hubSpaceId != sid) {
      await _localOnly(
        main,
        'UPDATE profiles SET hub_space_id = ? WHERE id = ?',
        [sid, profile.id],
      );
    }
    // Mitglieder eines eigenen geteilten Space an die Verwalter anpassen.
    if (space['kind'] == 'shared' && space['owner_id'] == me) {
      final current = {
        for (final m in (space['members'] as List? ?? const []))
          (m as Map)['user_id'] as String,
      }..remove(me);
      var changed = false;
      for (final u in wanted.where((u) => !current.contains(u))) {
        await api.addSpaceMember(sid, u);
        changed = true;
      }
      for (final u in current.where((u) => !wanted.contains(u))) {
        await api.removeSpaceMember(sid, u);
        changed = true;
      }
      if (changed) space = await api.space(sid);
    }
    return space;
  }

  /// Lokale Spalten ändern, ohne dass der Trigger einen Upload auslöst.
  static Future<void> _localOnly(
    AppDatabase db,
    String sql,
    List<Object?> args,
  ) => db.transaction(() async {
    await db.customStatement('INSERT INTO hub_apply (flag) VALUES (1)');
    try {
      await db.customStatement(sql, args);
    } finally {
      await db.customStatement('DELETE FROM hub_apply');
    }
  });
}

/// Für Aufrufe von [HubSync], die keine Datensätze bewegen.
class _NoAdapter implements HubSyncAdapter {
  @override
  Future<int> cursor(String spaceId) async => 0;
  @override
  Future<void> saveCursor(String spaceId, int cursor) async {}
  @override
  Future<List<LocalRecord>> pending(String spaceId) async => const [];
  @override
  Future<LocalVersion?> localVersion(String s, String c, String k) async =>
      null;
  @override
  Future<void> applyRemote(String s, RemoteRecord r, {required bool apply}) async {}
  @override
  Future<void> markPushed(String s, String c, String k, int rev, int hlc) async {}
}
