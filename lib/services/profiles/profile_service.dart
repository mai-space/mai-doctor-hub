import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_database.dart';
import '../../l10n/l10n.dart';
import '../hub/device_meta.dart';

/// Profile: für wen die App eine Akte führt (Standard: nur „Ich“).
///
/// Jede Akte ist eine eigene verschlüsselte Datenbank (gleicher Schlüssel
/// wie die Hauptdatenbank): „Ich“ ist die Hauptdatenbank
/// `mai_doctor_hub.sqlite`, weitere Profile liegen in
/// `profile_<id>.sqlite`. Die Profilliste selbst steht in der
/// Hauptdatenbank (Tabelle `profiles`) und wird – mit Server – im
/// gemeinsamen `hub`-Bereich mit den anderen Mai-Apps geteilt.
class ProfileService {
  ProfileService(
    this.main, {
    AppDatabase Function(String fileName)? openFile,
    Future<Directory> Function()? baseDir,
  }) : _openFile = openFile ?? AppDatabase.file,
       _baseDir = baseDir ?? getApplicationDocumentsDirectory;

  /// Hauptdatenbank (Akte von „Ich“ und Profilliste).
  final AppDatabase main;
  final AppDatabase Function(String fileName) _openFile;
  final Future<Directory> Function() _baseDir;

  late final meta = DeviceMeta(main);

  static String fileNameFor(String profileId) => 'profile_$profileId.sqlite';

  /// Eigenes Profil anlegen, falls es noch keins gibt.
  Future<Profile> ensureSelf() async {
    final self = await (main.select(
      main.profiles,
    )..where((t) => t.isSelf.equals(true))).getSingleOrNull();
    if (self != null) return self;
    final now = DateTime.now();
    final profile = ProfilesCompanion.insert(
      id: const Uuid().v4(),
      name: AppLocale.strings.profilesSelfName,
      isSelf: const Value(true),
      createdAt: now,
      updatedAt: now,
    );
    await main.into(main.profiles).insert(profile);
    return (main.select(
      main.profiles,
    )..where((t) => t.isSelf.equals(true))).getSingle();
  }

  /// Profile, die dieses Gerät führt: das eigene, lokal angelegte und
  /// verwaltete (z. B. Kinder). Eigene Profile anderer Familienmitglieder
  /// bleiben ausgeblendet – deren Akte führen sie selbst.
  static bool visibleFor(Profile p, String? myUserId) {
    if (p.deleted) return false;
    if (p.isSelf) return true;
    if (p.userId != null) return false;
    final managers = managersOf(p);
    return managers.isEmpty || myUserId == null || managers.contains(myUserId);
  }

  static List<String> managersOf(Profile p) {
    try {
      final v = jsonDecode(p.managedBy);
      return v is List ? [for (final e in v) if (e is String) e] : const [];
    } on FormatException {
      return const [];
    }
  }

  static int _order(Profile a, Profile b) {
    if (a.isSelf != b.isSelf) return a.isSelf ? -1 : 1;
    return a.createdAt.compareTo(b.createdAt);
  }

  Stream<List<Profile>> watch({String? myUserId}) =>
      main.select(main.profiles).watch().map(
        (all) => all.where((p) => visibleFor(p, myUserId)).toList()
          ..sort(_order),
      );

  Future<List<Profile>> list({String? myUserId}) async =>
      (await main.select(main.profiles).get())
          .where((p) => visibleFor(p, myUserId))
          .toList()
        ..sort(_order);

  Future<Profile?> byId(String id) => (main.select(
    main.profiles,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Aktives Profil (Standard: „Ich“).
  Future<Profile> active() async {
    final id = await meta.get(DeviceMeta.activeProfile);
    final profile = id == null ? null : await byId(id);
    if (profile != null && !profile.deleted) return profile;
    return ensureSelf();
  }

  Future<void> setActive(String id) => meta.set(DeviceMeta.activeProfile, id);

  Future<Profile> create({
    required String name,
    String kind = 'child',
    int? birthYear,
    String? color,
    List<String> managedBy = const [],
  }) async {
    final now = DateTime.now();
    final id = const Uuid().v4();
    final trimmed = name.trim();
    await main
        .into(main.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: id,
            name: trimmed,
            short: Value(trimmed.isEmpty ? null : trimmed.characters1),
            kind: Value(kind),
            birthYear: Value(birthYear),
            color: Value(color),
            managedBy: Value(jsonEncode(managedBy)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (await byId(id))!;
  }

  Future<void> update(
    String id, {
    String? name,
    String? kind,
    Value<int?> birthYear = const Value.absent(),
    Value<String?> color = const Value.absent(),
    List<String>? managedBy,
  }) async {
    final trimmed = name?.trim();
    await (main.update(main.profiles)..where((t) => t.id.equals(id))).write(
      ProfilesCompanion(
        name: trimmed == null ? const Value.absent() : Value(trimmed),
        short: trimmed == null || trimmed.isEmpty
            ? const Value.absent()
            : Value(trimmed.characters1),
        kind: kind == null ? const Value.absent() : Value(kind),
        birthYear: birthYear,
        color: color,
        managedBy: managedBy == null
            ? const Value.absent()
            : Value(jsonEncode(managedBy)),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Datenbank der Akte öffnen. „Ich“ liefert die Hauptdatenbank.
  Future<AppDatabase> open(Profile profile) async {
    if (profile.isSelf) return main;
    final db = _openFile(fileNameFor(profile.id));
    await _initialize(db);
    return db;
  }

  /// Neue Akte: kein Onboarding, Einstellungen wie „Ich“ (ohne Kalender).
  Future<void> _initialize(AppDatabase db) async {
    final meta = DeviceMeta(db);
    if (await meta.get(DeviceMeta.profileInitialized) != null) return;
    final from = await (main.select(
      main.appSettings,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    await (db.update(db.appSettings)..where((t) => t.id.equals(1))).write(
      AppSettingsCompanion(
        onboardingCompleted: const Value(true),
        appLockEnabled: Value(from?.appLockEnabled ?? false),
        notificationTopics: Value(from?.notificationTopics ?? ''),
        temperatureUnit: Value(from?.temperatureUnit),
        glucoseUnit: Value(from?.glucoseUnit),
        weightUnit: Value(from?.weightUnit),
        calendarFirstWeekday: Value(from?.calendarFirstWeekday),
        widgetDiscreet: Value(from?.widgetDiscreet),
      ),
    );
    await meta.set(DeviceMeta.profileInitialized, '1');
  }

  /// Profil und seine Akte entfernen. Profile, die schon im Familienserver
  /// stehen, bleiben dort (andere Mai-Apps nutzen sie) – nur die Akte auf
  /// diesem Gerät wird gelöscht.
  Future<void> remove(Profile profile, {required bool keepProfile}) async {
    if (profile.isSelf) throw StateError('Eigenes Profil bleibt');
    await deleteRecordFile(profile.id);
    if (keepProfile) {
      await (main.update(main.profiles)..where((t) => t.id.equals(profile.id)))
          .write(const ProfilesCompanion(hubSpaceId: Value(null)));
      return;
    }
    await (main.delete(
      main.profiles,
    )..where((t) => t.id.equals(profile.id))).go();
    if (await meta.get(DeviceMeta.activeProfile) == profile.id) {
      await meta.set(DeviceMeta.activeProfile, null);
    }
  }

  /// Datenbankdatei samt Berichten/Belegen einer Akte löschen (die
  /// Datenbank darf dafür nicht offen sein).
  Future<void> deleteRecordFile(String profileId) async {
    final base = await _baseDir();
    final path = p.join(base.path, fileNameFor(profileId));
    if (!await File(path).exists()) return;
    // Dateien der Akte zuerst (Pfade stehen in der Datenbank).
    final db = _openFile(fileNameFor(profileId));
    try {
      final rows = await db
          .customSelect(
            'SELECT local_path FROM reports UNION ALL '
            'SELECT local_path FROM symptom_media',
          )
          .get();
      for (final r in rows) {
        final file = r.read<String>('local_path');
        if (file.isEmpty || !p.isWithin(base.path, file)) continue;
        try {
          await File(file).delete();
        } on FileSystemException {
          // schon weg
        }
      }
    } catch (e) {
      debugPrint('Akte: Dateien nicht gelöscht: $e');
    } finally {
      await db.close();
    }
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('$path$suffix');
      if (await f.exists()) await f.delete();
    }
  }
}

extension on String {
  /// Erstes Zeichen (ganze Unicode-Codepoints) in Großbuchstaben.
  String get characters1 =>
      String.fromCharCodes(runes.take(1)).toUpperCase();
}
