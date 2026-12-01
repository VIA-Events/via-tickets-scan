# VIA Tickets Scan (K5)

Flutter-App (iOS + Android, eine Codebasis) für den Einlass. Offline-first:
Manifest in SQLite, Scans werden lokal gepuffert und idempotent nachgereicht.
Version `1.0.0+3` (siehe `pubspec.yaml`). Betrieb online gegen den Shop oder im WLAN gegen einen Hub
(ein iPad/iPhone mit dieser App, siehe `docs/hub-modus.md`).

## Baubarkeit

Seit 01.10.2026 liegen `android/` und `ios/` im Repo (Bundle-ID `de.via.tickets.scan`, Kamera- und
Lokalnetz-Berechtigungen gesetzt, iOS-Ziel 15.0). Flutter 3.47.5 ist lokal unter `C:\src\flutter` installiert;
`flutter analyze` und `flutter test` (28 Tests, darunter ein Hub-End-to-End-Test über echten HTTP-Server und SQLite)
laufen dort. iOS-Builds über Codemagic (`codemagic.yaml`), siehe `store/appstore-veroeffentlichung.md`.
Hub-Modus: `docs/hub-modus.md`.

Falls die Plattform-Ordner einmal neu erzeugt werden müssen:

```bash
cd app
flutter create . --project-name via_tickets_scan --org de.via.tickets --platforms android,ios
flutter pub get
flutter analyze
flutter test
flutter run
```

`--org de.via.tickets` ergibt die Bundle-ID / Application-ID `de.via.tickets.via_tickets_scan`.
Soll die ID exakt `de.via.tickets.scan` lauten, nach dem Erzeugen anpassen:

- Android: `applicationId "de.via.tickets.scan"` in `android/app/build.gradle`
  (bzw. `build.gradle.kts`) und `namespace` gleichlautend.
- iOS: `PRODUCT_BUNDLE_IDENTIFIER = de.via.tickets.scan;` in
  `ios/Runner.xcodeproj/project.pbxproj` (drei Vorkommen: Debug/Release/Profile).

### Mindestversionen

| Plattform | Wert | Wo |
|---|---|---|
| Android | `minSdk = flutter.minSdkVersion` (Flutter-Standard, in Flutter 3.47 = 24; mobile_scanner 7 braucht mindestens 23) | `android/app/build.gradle.kts` → `defaultConfig` |
| iOS | Deployment Target `15.0` (`IPHONEOS_DEPLOYMENT_TARGET`) | `ios/Runner.xcodeproj/project.pbxproj`; die `Podfile` erzeugt Flutter beim Build selbst |

### Berechtigungen (Kamera)

**iOS** – `ios/Runner/Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Die Kamera liest die QR-Codes der Tickets und den Pairing-Code aus dem Shop.</string>
```

**Android** – `android/app/src/main/AndroidManifest.xml` (oberhalb von `<application>`):

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.INTERNET" />
<uses-feature android:name="android.hardware.camera" android:required="true" />
```

`mobile_scanner` fordert die Laufzeit-Berechtigung selbst an. Seit 01.12.2026 läuft `mobile_scanner` 7.x: auf iOS
liest Apples Vision-Framework die QR-Codes (vorher Google MLKit), auf Android weiterhin MLKit. Grund für den
Wechsel: Die MLKit-Frameworks haben keinen arm64-Simulator-Slice, iOS-26-Simulatoren führen aber kein x86_64 mehr
aus – der Screenshot-Workflow scheiterte deshalb mit „Framework 'Pods_Runner' not found". Nach dem Wechsel ist der
Kamera-Scan auf einem echten iPhone neu zu prüfen (QR im Dunkeln, Licht-Knopf, Pairing-QR).

### flutter_secure_storage

Gerätetoken und Event-Secret liegen im Secure Storage (iOS Keychain,
Android EncryptedSharedPreferences), nicht in SQLite.

- **Android:** `minSdk 21` reicht; für EncryptedSharedPreferences ist kein
  weiterer Eintrag nötig. Wird Auto-Backup genutzt, den Secure-Storage-Speicher
  vom Backup ausschließen (`android:allowBackup="false"` oder eine
  `backup_rules.xml`), sonst landen die Token in Google-Backups.
- **iOS:** Keychain Sharing ist nicht nötig. Damit Einträge nicht in
  iCloud-Keychain synchronisiert werden, ist `IOSOptions` auf dem Standard
  (`accessibility: unlocked`, kein `synchronizable`) belassen.
- Beim ersten Start nach dem Update von 0.9.0 werden Klartext-Token aus SQLite
  in den Secure Storage überführt und in SQLite geleert (`AppDb.migrateCredentialsToSecureStorage`).

### Analyse und Tests

`analysis_options.yaml` aktiviert `flutter_lints` plus `strict-casts`,
`strict-inference`, `prefer_single_quotes`, `unawaited_futures`.
`test/exit_list_test.dart` prüft die Mitternachtslogik der Ausgangsliste
(Endzeit 22:00 vor/nach Mitternacht, 00:30, 24:00).

## Architektur

| Datei | Zweck |
|---|---|
| `lib/hub/hub_rules.dart` | Buchungsregeln des Hubs (Spiegel von `/scan/checkins`), reine Funktion |
| `lib/hub/hub_service.dart` | Hub: Pairing-Codes, Scanner, Manifest mit Delta-Cursor, Journal, Zähler, Queue an den Shop |
| `lib/hub/hub_server.dart` | HTTP-Server (dart:io) mit der Scan-API des Plugins auf Port 8787 |
| `lib/screens/hub.dart` | Hub-Bildschirm (Start/Stop, QR, Scanner, Einstellungen) + Vollbild-Zählertafel |
| `lib/demo.dart` | Demo-Event ohne Shop (lokales Secret, QR-Liste, Scan-Simulation) |
| `lib/screenshot.dart` | Screenshot-Modus für Store-Bilder (`--dart-define=VIA_SCREENSHOT=…`, Demo-Daten, Bildschirmauswahl) |
| `lib/sounds.dart` | Scan-Töne (assets/sounds, erzeugt mit tools) |
| `lib/main.dart` | Eventliste (mehrere Kopplungen, auch verschiedener Shops); Entfernen = `revoke-self` (best-effort) + Secure Storage + SQLite löschen; Hintergrund-Sync aller Events beim Start |
| `lib/screens/pair.dart` | Pairing-QR scannen → `POST /scan/pair`; Erfolg sofort nach dem Speichern, Manifest lädt danach mit Fortschritt |
| `lib/screens/scan.dart` | Scan grün/rot, Wiedereinlass nach Status, Overlay-Sperre, Sync-Alarme mit Quittierung, Jugendschutz-Badge, Hinweisleiste bei widerrufenem Token |
| `lib/screens/search.dart` | Suche nach Name, Ticket-Nr., Bestell-Nr. + manueller Check-in (`manual_in`) |
| `lib/screens/exit_list.dart` | „Ausgang"-Liste (Endzeit < 30 Min / überfällig), am Eventdatum verankert |
| `lib/qr_verify.dart` | Offline-HMAC-Prüfung der QR-Payload (VT1…), zeitkonstanter Vergleich |
| `lib/sync.dart` | 5-s-Delta-Polling, Checkin-Batches (200), `SyncState` online/offline/unauthorized, Alarme |
| `lib/db.dart` | SQLite (sqflite, Schema-Version 2): events, tickets, pending_checkins, sync_alerts |
| `lib/secure_store.dart` | Gerätetoken + Event-Secret im OS-Secure-Storage |
| `lib/models.dart` | Datenmodelle, defensive JSON-Helfer |
| `lib/api.dart` | REST-Client `via-tickets/v1` (nur Shop, nie Lizenzserver) |

**Abweichung vom Konzept:** `sqflite` statt `drift` (kein Codegen/build_runner
nötig, identische Offline-Fähigkeit). `riverpod` und `dio` wie vorgesehen.

## Server-Vertrag (Stand 10.09.2026)

- Manifest ohne `dob`/`mz_guardian`; Felder `age`, `ampel`, `curfew_end`,
  `muttizettel`, `order_id`, `table`, `seat`.
- `cursor`/`since` ist eine monoton steigende Versionsnummer (opaker Integer);
  ein alter Timestamp-Cursor (≥ 1 000 000 000) löst serverseitig einen
  Vollabgleich aus.
- `/scan/checkins`: `result` ∈ `ok | conflict | invalid | error`; `invalid`-Gründe
  `reentry_disabled`, `not_checked_in`, `cancelled`, `unknown_ticket`, `missing_fields`.
- Widerrufenes/abgelaufenes Token ⇒ 401 `viat_unauthorized`: Polling stoppt,
  rote Leiste „Gerät widerrufen oder abgelaufen – neu koppeln"; lokal
  weiterscannen bleibt möglich, Scans bleiben in der Queue.
- Pairing über http ⇒ 403 `viat_https_required`.

## Verteilung (Konzept 4.1)

- Woche 3: iOS via TestFlight (interne Tester), Android als direkte APK
  (`flutter build apk --release`).
- Woche 6: App Store + Play Store („VIA Tickets Scan").
- Konten (Apple Developer, Google Play, Wallet-Issuer) sofort auf
  VIA Events GmbH beantragen – Vorlaufzeiten!

## App Store / Play Store (Stand 01.10.2026)

Vorbereitung liegt in `store/`: `appstore-veroeffentlichung.md` (Schritt-für-Schritt, Review-Hinweise, Screenshots),
`beschreibung.md` (Store-Texte), `datenschutz.md` (Datenschutzerklärung + Apple-Fragebogen). Cloud-Build ohne Mac über
Codemagic: `codemagic.yaml` (Workflows `ios-appstore` → TestFlight, `android-release` → APK/AAB, `screenshots` → Store-Bilder, siehe unten). App-Icon in `assets/icon/`,
Erzeugung der Plattform-Icons mit `dart run flutter_launcher_icons`.

## Store-Screenshots (01.12.2026)

Apple verlangt Bilder für iPhone 6,3 Zoll (1206 × 2622; 6,1 Zoll mit 1179 × 2556 geht ebenfalls) und iPad 13 Zoll
(2064 × 2752). Bilder vom 6,9-Zoll-iPhone (1320 × 2868) lehnt App Store Connect seit Dezember 2026 mit „Die
Dateiabmessungen sind ungültig" ab. Beides entsteht ohne Mac
und ohne iPad im Codemagic-Workflow **`screenshots`** (`codemagic.yaml`), der die App auf iOS-Simulatoren
fotografiert. Grundlage ist der **Screenshot-Modus** der App (`lib/screenshot.dart`): Mit
`--dart-define=VIA_SCREENSHOT=<bildschirm>` legt die App beim Start das Demo-Event frisch an, füllt es mit
Beispielzahlen (240 Tickets, 187 eingelassen, Verlauf zweier Eingänge, zwei gekoppelte Scanner – nur erfundene
Namen) und öffnet den genannten Bildschirm. Ohne den Define verhält sich die App unverändert. Mit dem Wert
`runtime` steht der Bildschirm nicht im Build, sondern in der Datei `via_screenshot.txt` im Temp- oder
Dokumentenordner der App – so genügt dem Workflow ein einziger Build für alle Bilder.

| Bildschirm | Zeigt |
|---|---|
| `start` | Eventliste mit dem Demo-Event |
| `scan` | Scan-Bildschirm mit Zähler 187 / 239 und Scanrahmen (dunkler Platzhalter statt Kamera) |
| `scan_ok` | Grün „Gültig" mit Name, Platz groß, Kategorie, Ticket (bleibt stehen, kein Countdown) |
| `scan_used` | Gelb „Bereits eingelöst" mit Erstscan 09:48 Uhr am Eingang Nord und Knopf „Auslass buchen" |
| `scan_invalid` | Rot „Storniert" |
| `history` | Scan-Verlauf mit Zählern Gültig / Bereits eingelöst / Ungültig |
| `hub` | Hub-Bildschirm: Hub läuft, Pairing-QR, Zähler, zwei gekoppelte Scanner |
| `board` | Vollbild-Zählertafel (187 von 239, Prozent, Scans je Eingang) |

Lokal ausprobieren (Android-Emulator oder Gerät): `flutter run --dart-define=VIA_SCREENSHOT=scan_ok`.

**Ablauf auf Codemagic**

1. Codemagic → App „via-tickets-scan" → **Start new build** → Branch `main`, Workflow **„Store-Screenshots
   (iOS-Simulator)"** (`screenshots`). Immer **Start new build** nehmen, nicht „Rebuild" eines alten Laufs –
   nur so kommt der neueste Commit zum Zug. Kein Zertifikat, keine Integration nötig (Xcode signiert
   Simulator-Builds lokal; mit `--no-codesign` fehlt der App der Schlüsselbund – deshalb hält der Screenshot-Modus
   die Zugangsdaten des Demo-Events zusätzlich nur im Arbeitsspeicher). Dauer etwa 20–30 Minuten
   (ein Simulator-Build mit `VIA_SCREENSHOT=runtime`; der Erststart der Simulatoren läuft daneben und brauchte im
   ersten Lauf 18 Minuten). Voraussetzung ist `mobile_scanner` ab 7.0 (seit 01.12.2026, siehe „Berechtigungen
   (Kamera)"): Mit 5.x brach der erste Lauf im Linker mit „Framework 'Pods_Runner' not found" ab, weil die
   MLKit-Pods nicht für arm64-Simulatoren gebaut werden.
2. Der Workflow sucht die Simulatoren „iPad Pro 13-inch (M4)" und „iPhone 17 Pro" (6,3 Zoll); fehlen sie auf dem
   Image, nimmt er das nächste passende Gerät (Muster in `IPAD_PATTERNS` / `IPHONE_PATTERNS`) oder legt eines
   an. Statusleiste steht auf 9:41 Uhr und vollem Akku. Vor jedem Start schreibt der Workflow den
   Bildschirmnamen nach `via_screenshot.txt` im Datencontainer der App und wartet dann auf die Zeile
   `ready <bildschirm>` im Protokoll der App (`via_screenshot_status.txt`, höchstens 90 Sekunden); meldet die App
   etwas anderes oder nichts, steht das im Schritt „Fotografieren" und im Artefakt `screenshot-probleme.txt`. Der letzte Schritt prüft jede PNG-Größe
   mit `sips` und ob sich `start.png` und `scan_ok.png` unterscheiden; eine unzulässige Größe lässt den Build
   rot werden – dann im Build-Log die Geräteliste (`simulators.txt`) ansehen und die Muster anpassen. Scheitert
   der Build selbst, liegt das ausführliche Protokoll als Artefakt `flutter-build.log` bei.
3. Nach dem Lauf unter **Artifacts** die PNGs herunterladen:
   `build/screenshots/ipad-13/<bildschirm>.png` (2064 × 2752) und `build/screenshots/iphone-6_3/<bildschirm>.png`
   (1206 × 2622), dazu `simulators.txt`.
4. In App Store Connect → App → Version → **App-Vorschau und Screenshots**: die Bilder aus `iphone-6_3/` beim
   Reiter „iPhone mit Dynamic Island (mittleres Display)" ablegen, die aus `ipad-13/` beim „iPad 13"-Display".
   Reihenfolge für den Store: `scan_ok`, `scan_used`, `scan`, `board`, `history`, `hub`, `start`; `scan_invalid`
   nach Bedarf. Mindestens ein Bild je Display-Gruppe ist Pflicht, bis zu zehn sind erlaubt.

Für den Play Store dieselben Motive mit `flutter run --dart-define=…` auf einem Android-Gerät oder -Emulator
aufnehmen (Play akzeptiert beliebige Größen ab 320 px, Seitenverhältnis bis 2:1).

## Design (01.10.2026)

Die Oberfläche folgt dem Claude-Design „Ticketscanner" (Projekt `aa7a4995-6a32-458d-8bf6-52494831ee7c`,
Design-System „VIA Events Standard"): `lib/theme.dart` trägt die Tokens (Hellblau `#00b1eb`, Dunkelblau
`#00467a`, Ink `#1d2634`, Statusfarben nur funktional, strikt eckig). Überschriften in Alegreya Sans
(`assets/fonts`, SIL OFL), Fließtext in der Systemschrift (Calibri Light ist nicht frei verteilbar). Die
Kopfkachel ist das offizielle `baum-negativ.png` aus dem Design-System (`assets/images/logo-tile.png`).
Bewusste Abweichung wie im Design vermerkt: Statusfarben als Vollfläche im Ergebnis, weil am Einlass ein Blick genügen muss.

Repository: https://github.com/VIA-Events/via-tickets-scan (privat, Hauptzweig `main`, seit 01.10.2026). Push aus dem Ordner `app/` des Monorepos; der Ordner ist ein eigenständiges Git-Repository ohne den restlichen Monorepo-Inhalt.
