# Mai Doctor Hub

App-Name auf dem Gerät: **Ärzte**. Lokale Patientenakte — **Privacy first**, auf Deutsch und Englisch. Alle Daten bleiben auf dem Gerät. Kein Account, kein Server mit PHI; Kalender-Export und Assistent sind opt-in.

## Stack

- Flutter (Android + Web)
- Drift / SQLite3 Multiple Ciphers (verschlüsselt, + FTS5 für lokale Suche)
- Lokale Check-in-Notifications (`flutter_local_notifications`)
- Berichte: lokale Ablage unter `Documents/reports/`, PDF-Viewer + Text-Extraktion mit `pdfrx` (PDFium)
- Sicherung: AES-256-GCM / PBKDF2 (`packages/mai_backup_format`)

## Voraussetzungen

- Flutter SDK (getestet: 3.47.x)
- Android SDK für APK-Builds

```bash
flutter --version
flutter pub get
```

## Features

- **Home:** Quick Launch „Termin hinzufügen“, bidirektionale Timeline (Zukunft ↓ / Vergangenheit ↑), Status-Badges, „Bericht fehlt“, Check-in
- **Kalender:** Monat default, Toggle Tag/Woche/Jahr, Termin-Marker, Tagesliste
- **Meine Akte:** Filter, Sortierung, Volltextsuche (inkl. PDF-Text), Detailseiten mit Bearbeiten/Löschen für Ärzte, Diagnosen (mit Hub aller Verknüpfungen), Symptome (mit Verlaufsdiagramm), Medikamente, Notizen, Berichte, Termine
- **Berichte:** PDF/Bild anhängen, In-App-Viewer, Text-Erkennung (PDFium) → Suche
- **Eingaben:** Autovervollständigung aus allem, was schon einmal eingegeben wurde
- **Einstellungen:** Erinnerungen, Kalender-Export, App-Sperre, verschlüsselte Datensicherung
- **Startbildschirm-Widgets (Android):** „Nächster Termin“, „Check-in“ (Stärke 0–10 per Tipp) und „Medikamente heute“ (direkt abhaken) — frei in der Größe veränderbar, Layout passt sich an (1×1 bis groß), Material-You-Farben ab Android 12, Dark Mode; Eingaben am Widget übernimmt die App beim nächsten Öffnen
- **Uhr (Wear OS und Apple Watch):** dieselben Inhalte als Kacheln (Wear OS), Komplikationen auf dem Zifferblatt und kurze Übersicht in der Uhr-App „Ärzte“; Einnahmen abhaken und Check-in direkt an der Uhr — die App trägt sie beim nächsten Öffnen nach
- **Kalender-Export (opt-in):** Termine einseitig in einen Gerätekalender (z. B. Google) — nur „Arzttermin“, Arzt, Ort; `.ics` pro Termin
- **Assistent auf dem Handy (optional):** „Frag deine Akte“ (✨ in Meine Akte) — Gemma 4 E2B läuft per LiteRT-LM komplett auf dem Gerät; Modell (~2,6 GB) wird auf Wunsch geladen und lässt sich wieder löschen. Android 11+, arm64, empfohlen ≥ 6 GB RAM. Optional **semantische Suche**: EmbeddingGemma (~180 MB, einmalig mit Hugging-Face-Token wegen Gemma-Lizenz) — Antworten nutzen dann die besten Treffer per Stichwort (BM25) *und* per Bedeutung; Vektoren liegen in der verschlüsselten App-Datenbank. Ohne Zusatzmodell ergänzt Gemma 4 jede Frage um Suchbegriffe (Synonyme, Fachbegriffe, Abkürzungen); beide Suchen arbeiten auf ~600-Zeichen-Abschnitten, damit möglichst viele passende Stellen ins Kontextfenster passen
- **Profile (Standard):** „Für wen?“ oben auf Home – jede Person (ich, Kinder, Haustier) hat eine eigene verschlüsselte Akte (`profile_<id>.sqlite`, „Ich“ = Hauptdatenbank). Erinnerungen, Kalender-Export und Widgets gelten für das aktive Profil
- **Familienserver (optional, [Mai Hub](https://github.com/mai-space/app-hub)):** selbst gehosteter Sync, Ende-zu-Ende-verschlüsselt. „Ich“ gleicht über alle eigenen Geräte ab (persönlicher Space), Akten von Kindern lassen sich mit dem anderen Elternteil teilen (geteilter Space). Profile stehen im gemeinsamen `hub`-Bereich aller Mai-Apps. Berichte und Belege reisen als verschlüsselte Blobs. Einladung/Kopplung per QR oder Link, Wiederherstellungsschlüssel
- **KI über den Familienserver (optional):** statt Gemma auf dem Handy kann der Assistent das KI-Gateway des eigenen Servers nutzen (Gemma 4 per Ollama). Standard bleibt das Gerät; vor der ersten Nutzung erklärt die App, dass Frage und Akte-Auszug im Klartext an den eigenen Server gehen (dort nicht gespeichert)
- **Assistent am Rechner (optional):** [`tools/mai_mcp`](tools/mai_mcp/README.md) macht eine Sicherung read-only per MCP für Gemini oder lokales Gemma abfragbar

Review, Roadmap und Konzepte: [`project-docs/ROADMAP.md`](project-docs/ROADMAP.md)

## Entwicklung

```bash
# Web (schnelles UI-Debug; Notifications/PDF-Text eingeschränkt)
flutter run -d chrome

# Android
flutter run -d android

# Analyse & Tests
flutter analyze
flutter test
# PDF-Extraktionstests brauchen PDFium für den Host:
PDFIUM_PATH=/pfad/libpdfium.so flutter test

# Dart-Pakete
(cd packages/mai_backup_format && dart test)
(cd tools/mai_mcp && dart test)
```

Sprachen (Deutsch/Englisch nach Systemsprache, sonst Englisch): Texte liegen pro Bereich in `lib/l10n/parts/<bereich>.de.json` / `.en.json`. Nach Änderungen:

```bash
python3 tool/merge_arb.py && flutter gen-l10n
```

Neue Sprache: `*.<code>.json` je Bereich anlegen, `AppLocale.supported` in `lib/l10n/l10n.dart` und die Sprachliste in `tool/merge_arb.py` ergänzen.

Nach Schema-Änderungen an `lib/data/app_database.dart`:

```bash
dart run build_runner build --delete-conflicting-outputs
```

## Release-APK (lokal)

```bash
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

## CI (GitHub Actions)

Workflow: `.github/workflows/ci.yml` (Trigger: `push` auf alle Branches, `pull_request` auf `main`)

1. `flutter analyze` + `flutter test` (inkl. PDFium-Download für PDF-Tests); `dart analyze` + `dart test` für `packages/` und `tools/`
2. Release-APK → Artifact `mai-doctor-hub.apk` (Retention 14 Tage)
3. Signiertes App-Bundle auf `main`, sobald die Signatur-Secrets gesetzt sind (Artifact `mai-doctor-hub-signed-aab`, siehe [`project-docs/RELEASE.md`](project-docs/RELEASE.md)); ohne Secrets wird der Schritt übersprungen
4. `deploy-mock` auf `main`: loggt nur `would deploy` — **kein PHI, kein Datenupload**

## Privacy

- Patientendaten nur in der lokalen SQLite-Datei der App-Sandbox — **verschlüsselt** (SQLite3 Multiple Ciphers); der Schlüssel ist mit einem Android-Keystore-Schlüssel verpackt und verlässt das Gerät nie
- Kein Android-/Google-Backup und kein Gerätetransfer der App-Daten (`allowBackup=false`, `data_extraction_rules.xml`); Umzug nur per verschlüsselter `.maibackup`-Sicherung
- Daten verlassen das Gerät nur durch bewusste Aktionen: verschlüsselte Sicherung, Kalender-Export (minimal, opt-in), MCP-Server auf eigenem Rechner
- Internet-Berechtigung nur für den Download des KI-Modells (Hugging Face) und – falls eingetragen – den eigenen Familienserver; nur HTTPS (`network_security_config.xml`, Klartext nur im Debug-Build zu `localhost`/Emulator). Ohne eingetragenen Server kein weiterer Netzverkehr. Fragen und Akte-Daten verarbeitet das Modell lokal, der Chatverlauf wird nicht gespeichert
- Familienserver: Inhalte, Profile und Dateien sind Ende-zu-Ende verschlüsselt (Kryptosuite `mai-hub-1`); der Server sieht keine Gesundheitsdaten. Hub-Konto (private Schlüssel) und Sync-Stand liegen in der verschlüsselten Datenbank (`device_meta`, `hub_*`) und **nie** in Sicherungen
- App-Sperre (Biometrie/Geräte-PIN) blendet Inhalte in Screenshots und „Zuletzt verwendet“ aus
- Widgets lesen nur einen kleinen Auszug (nicht die verschlüsselte Datenbank); **diskret** (nur Zeiten und Anzahl, keine Namen) ist automatisch an, solange die App-Sperre aktiv ist — einstellbar unter Einstellungen → Startbildschirm-Widgets; gilt genauso für die Uhr. Den Auszug bekommen nur gekoppelte Uhren, auf denen die Uhr-App installiert ist (Wear OS: Nachricht über Google Play-Dienste, keine gespeicherten DataItems; Apple Watch: WatchConnectivity); die Uhr-App hat keine Internet-Berechtigung
- Berichte (PDF/Scan) unter `Documents/reports/`; extrahierter Text lokal indexiert
- Erinnerungen sind **lokal** (kein FCM/Server-Push)
- CI baut Artefakte; Mock-Deploy lädt **keine** Nutzerdaten hoch
