/// Screenshot-Modus für die Store-Bilder (App Store Connect, Play Store).
///
/// Aktiv nur mit `--dart-define=VIA_SCREENSHOT=<bildschirm>`; ohne den Define verhält sich die
/// App unverändert. Beim Start wird das Demo-Event frisch angelegt, mit Beispielzahlen gefüllt
/// (240 Tickets, 187 eingelassen, Scan-Verlauf zweier Eingänge) und der gewünschte Bildschirm
/// geöffnet. Alle Namen sind erfundene Demo-Namen, es gibt keine Verbindung zu einem Shop.
///
/// Bildschirme (siehe [screenshotScreens]): start, scan, scan_ok, scan_used, scan_invalid,
/// history, hub, board. Der Ablauf auf Codemagic steht in `codemagic.yaml` (Workflow
/// `screenshots`) und in der README unter „Store-Screenshots".
///
/// Mit `--dart-define=VIA_SCREENSHOT=runtime` steht der Bildschirm nicht im Build, sondern in der
/// Datei [screenshotFileName] im Temp- oder Dokumentenordner der App (siehe [screenshotResolve]).
/// So genügt auf Codemagic EIN Simulator-Build für alle Bilder. In diesem Modus schreibt die App
/// außerdem ein kurzes Protokoll nach [screenshotStatusFileName]; die Zeile `ready <bildschirm>`
/// sagt dem Workflow, dass der Bildschirm steht und fotografiert werden kann.
library;
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import 'db.dart';
import 'demo.dart';
import 'models.dart';
import 'screens/history.dart';
import 'screens/hub.dart';
import 'screens/scan.dart';

/// Gewünschter Bildschirm aus dem Build (leer = normaler Betrieb).
const String screenshotScreen = String.fromEnvironment('VIA_SCREENSHOT');

/// Screenshot-Modus aktiv? Steuert Kamera-Platzhalter, eingefrorenes Ergebnis-Overlay und Debug-Banner.
bool get screenshotActive => screenshotScreen.isNotEmpty;

const List<String> screenshotScreens = ['start', 'scan', 'scan_ok', 'scan_used', 'scan_invalid', 'history', 'hub', 'board'];

/// Wert des Defines, bei dem der Bildschirm erst beim Start aus einer Datei gelesen wird.
const String screenshotRuntime = 'runtime';

/// Datei mit dem Bildschirmnamen (eine Zeile), die der Codemagic-Workflow vor dem Start in den
/// Datencontainer der App schreibt: `<container>/tmp/` und `<container>/Documents/`.
const String screenshotFileName = 'via_screenshot.txt';

/// Protokoll der App für den Workflow (eine Zeile je Schritt: resolved, seeded, ready, error).
const String screenshotStatusFileName = 'via_screenshot_status.txt';

/// Ordner, in denen Steuerdatei und Protokoll liegen. Bleibt außerhalb des Modus `runtime` leer –
/// dann schreibt [screenshotMark] nichts.
List<String> _screenshotDirs = const [];

/// Zeile an das Protokoll in [dirs] anhängen ([reset] = vorher leeren). Fehler werden verschluckt.
void screenshotMarkIn(List<String> dirs, String line, {bool reset = false}) {
  for (final d in dirs) {
    try {
      File('$d${Platform.pathSeparator}$screenshotStatusFileName')
          .writeAsStringSync('$line\n', mode: reset ? FileMode.write : FileMode.append, flush: true);
    } catch (_) {
      // Ordner nicht beschreibbar – das Protokoll ist nur eine Hilfe
    }
  }
}

/// Zeile ins Protokoll schreiben (nur im Modus `runtime`, sonst ohne Wirkung).
void screenshotMark(String line, {bool reset = false}) => screenshotMarkIn(_screenshotDirs, line, reset: reset);

/// Bildschirmname aus der ersten vorhandenen Datei [screenshotFileName] in [dirs] (leer = keine).
/// Umgebungsvariablen scheiden aus: `Platform.environment` ist auf iOS leer.
String screenshotScreenFromDirs(List<String> dirs) {
  for (final d in dirs) {
    try {
      final f = File('$d${Platform.pathSeparator}$screenshotFileName');
      if (!f.existsSync()) continue;
      final s = f.readAsStringSync().trim();
      if (s.isNotEmpty) return s;
    } catch (_) {
      // nicht lesbar – nächster Ordner
    }
  }
  return '';
}

/// Gewünschter Bildschirm: fest aus dem Define oder – bei `runtime` – aus der Datei im Container.
Future<String> screenshotResolve() async {
  if (screenshotScreen != screenshotRuntime) return screenshotScreen;
  final dirs = <String>[];
  try {
    dirs.add(Directory.systemTemp.path); // iOS: <container>/tmp
  } catch (_) {}
  try {
    dirs.add(await getDatabasesPath()); // iOS: <container>/Documents
  } catch (_) {}
  final s = screenshotScreenFromDirs(dirs);
  _screenshotDirs = dirs;
  screenshotMark('resolved datei=${s.isEmpty ? '-' : s} ordner=${dirs.join(' | ')}', reset: true);
  return s.isEmpty ? 'start' : s;
}

/// Index der Demo-Gäste in `demo.dart`: 0 Anna (gültig), 1 Jonas (bereits eingelöst),
/// 6 Sophie (storniert).
const int _ticketAnna = 0;
const int _ticketJonas = 1;
const int _ticketErika = 2;
const int _ticketMax = 3;
const int _ticketTim = 5;
const int _ticketSophie = 6;
const int _ticketPaul = 7;

const String _devSued = 'Eingang Süd';
const String _devNord = 'Eingang Nord';
const String _hubName = 'Hub Einlass';

/// Anzahl der zusätzlich erzeugten Tickets (zu den 8 Demo-Gästen).
const int screenshotExtraTickets = 232;
const int _extraCheckedIn = 183;
const int _extraCheckedOut = 5;

const List<String> _firstNames = [
  'Lea', 'Noah', 'Mila', 'Finn', 'Emma', 'Luis', 'Clara', 'Ben', 'Hanna', 'Paul',
  'Marie', 'Felix', 'Lina', 'Jonas', 'Sophie', 'Elias', 'Maja', 'Leon', 'Nele', 'Moritz',
];
const List<String> _lastNames = ['Beispiel', 'Muster', 'Musterfrau', 'Mustermann', 'Testgast', 'Probe'];
const List<String> _areas = ['Vorn Links', 'Vorn Rechts', 'Mitte', 'Hinten Links', 'Hinten Rechts'];

String _today(String time) {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')} $time';
}

String _hhmm(int minutesSinceMidnight) {
  final h = minutesSinceMidnight ~/ 60;
  final m = minutesSinceMidnight % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:00';
}

Map<String, Object?> _log(int localId, String key, String ticketUuid, String action, String result, String time, String device) => {
      'client_uuid': demoUuidFromKey(key),
      'local_event_id': localId,
      'ticket_uuid': ticketUuid,
      'action': action,
      'result': result,
      'scanned_at': _today(time),
      'device_name': device,
    };

/// Demo-Event anlegen und mit Screenshot-Daten füllen. Liefert die lokale Event-ID.
/// Unabhängig vom Define aufrufbar (Tests).
Future<int> seedScreenshotData(String screen) async {
  final localId = await createDemoEvent();
  await AppDb.clearJournal(localId);
  final hubScreen = screen == 'hub' || screen == 'board';
  await AppDb.setDeviceName(localId, hubScreen ? _hubName : _devSued);

  // Zusätzliche Tickets mit erfundenen Namen und Plätzen.
  final extra = <Ticket>[];
  for (var i = 0; i < screenshotExtraTickets; i++) {
    final status = i < _extraCheckedIn ? 'checked_in' : (i < _extraCheckedIn + _extraCheckedOut ? 'checked_out' : 'valid');
    final area = _areas[i % _areas.length];
    final row = 2 + (i ~/ 12) % 20;
    final seat = 1 + (i * 7) % 24;
    extra.add(Ticket(
      uuid: demoUuidFromKey('via-screenshot-$i'),
      no: 'DEMO-${(i + 9).toString().padLeft(3, '0')}',
      status: status,
      type: i % 3 == 0 ? 'Gästekarte Parkett hinten' : 'Gästekarte Parkett vorn',
      name: '${_firstNames[i % _firstNames.length]} ${_lastNames[(i ~/ _firstNames.length) % _lastNames.length]}',
      orderId: 1200 + i,
      age: 20 + (i * 13) % 55,
      ampel: 'green',
      table: area,
      seat: 'Reihe $row · Platz $seat',
    ));
  }
  await AppDb.upsertTickets(localId, extra);

  // Status der benannten Demo-Gäste.
  for (final i in const [_ticketJonas, _ticketErika, _ticketMax, _ticketPaul]) {
    await AppDb.setTicketStatus(localId, demoUuidFor(i), 'checked_in');
  }
  await AppDb.setTicketStatus(localId, demoUuidFor(_ticketTim), 'checked_out');

  // Scan-Verlauf: Einlass-Scans zweier Eingänge zwischen 09:12 und 09:57 Uhr …
  final rows = <Map<String, Object?>>[];
  for (var i = 0; i < _extraCheckedIn + _extraCheckedOut; i++) {
    final device = i.isEven ? _devSued : _devNord;
    if (i < _extraCheckedIn) {
      final t = 9 * 60 + 12 + (i * 45) ~/ _extraCheckedIn;
      rows.add(_log(localId, 'via-screenshot-log-$i', demoUuidFromKey('via-screenshot-$i'), 'in', 'ok', _hhmm(t), device));
    } else {
      // Frühe Gäste, die zwischendurch kurz raus waren (vor 10:00 Uhr, damit die benannten Gäste oben bleiben).
      final t = 9 * 60 + 13 + (i - _extraCheckedIn) * 3;
      rows.add(_log(localId, 'via-screenshot-log-$i', demoUuidFromKey('via-screenshot-$i'), 'in', 'ok', _hhmm(t), device));
      rows.add(_log(localId, 'via-screenshot-out-$i', demoUuidFromKey('via-screenshot-$i'), 'out', 'ok', _hhmm(t + 31), _devNord));
    }
  }
  // … und die benannten Gäste zuletzt, damit der Verlauf oben Vielfalt zeigt.
  rows.addAll([
    _log(localId, 'ss-tim-in', demoUuidFor(_ticketTim), 'in', 'ok', '09:40:00', _devNord),
    _log(localId, 'ss-jonas-in', demoUuidFor(_ticketJonas), 'in', 'ok', '09:48:00', _devNord),
    _log(localId, 'ss-max-in', demoUuidFor(_ticketMax), 'in', 'ok', '09:55:00', _devNord),
    _log(localId, 'ss-erika-in', demoUuidFor(_ticketErika), 'in', 'ok', '09:58:00', _devSued),
    _log(localId, 'ss-paul-in', demoUuidFor(_ticketPaul), 'manual_in', 'ok', '10:01:00', _devSued),
    _log(localId, 'ss-tim-out', demoUuidFor(_ticketTim), 'out', 'ok', '10:02:00', _devNord),
    _log(localId, 'ss-jonas-double', demoUuidFor(_ticketJonas), 'in', 'conflict', '10:04:00', _devSued),
    _log(localId, 'ss-sophie-cancelled', demoUuidFor(_ticketSophie), 'in', 'invalid', '10:05:00', _devSued),
  ]);
  await AppDb.logCheckinMany(rows);

  // Gekoppelte Scanner für den Hub-Bildschirm.
  final now = DateTime.now();
  final nowStr = _today('${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:00');
  final sued = await AppDb.addHubClient(localId, name: _devSued, token: 'screenshot-sued', pairedAt: _today('09:05:00'));
  await AppDb.updateHubClient(sued, scans: 96, lastSeen: nowStr);
  final nord = await AppDb.addHubClient(localId, name: _devNord, token: 'screenshot-nord', pairedAt: _today('09:06:00'));
  await AppDb.updateHubClient(nord, scans: 91, lastSeen: nowStr);
  return localId;
}

/// Ticket-UUID, die der Scan-Bildschirm beim Start auswertet (Ergebnis-Overlay).
String? screenshotScanTicket(String screen) => switch (screen) {
      'scan_ok' => demoUuidFor(_ticketAnna),
      'scan_used' => demoUuidFor(_ticketJonas),
      'scan_invalid' => demoUuidFor(_ticketSophie),
      _ => null,
    };

/// Bereitet die Daten vor und liefert den Bildschirm, der über der Eventliste geöffnet wird
/// (null = Eventliste selbst). Unbekannte Namen fallen auf die Eventliste zurück; scheitert die
/// Vorbereitung, startet die App trotzdem mit der Eventliste (Fehler steht im Protokoll).
Future<Widget?> screenshotTarget() async {
  try {
    final wanted = await screenshotResolve();
    final screen = screenshotScreens.contains(wanted) ? wanted : 'start';
    _screenshotShown = screen;
    final localId = await seedScreenshotData(screen);
    screenshotMark('seeded $screen');
    final event = await AppDb.eventById(localId);
    if (event == null || screen == 'start') {
      _screenshotShown = 'start';
      return null;
    }
    switch (screen) {
      case 'history':
        return HistoryScreen(event: event);
      case 'hub':
        try {
          await HubRegistry.start(event, _hubName, () {});
        } catch (_) {
          // Ohne Netz bleibt der Hub aus – der Bildschirm zeigt dann „Hub aus".
        }
        return HubScreen(event: event);
      case 'board':
        return CounterBoardScreen(event: event);
      default:
        return ScanScreen(event: event, screenshotTicketUuid: screenshotScanTicket(screen));
    }
  } catch (e) {
    screenshotMark('error $e');
    _screenshotShown = 'start';
    return null;
  }
}

/// Bildschirm, der tatsächlich gezeigt wird (für die Zeile `ready …` im Protokoll).
String _screenshotShown = 'start';
bool _screenshotOpened = false;

/// Öffnet den Ziel-Bildschirm einmalig nach dem ersten Frame über der Eventliste und meldet dem
/// Workflow mit `ready <bildschirm>`, dass er steht. Ohne Screenshot-Modus ohne Wirkung.
void screenshotOpen(GlobalKey<NavigatorState> navigator, Widget? target) {
  if (!screenshotActive || _screenshotOpened) return;
  _screenshotOpened = true;
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) {
    if (target == null) {
      screenshotMark('ready $_screenshotShown');
      return;
    }
    unawaited(navigator.currentState?.push(MaterialPageRoute<void>(builder: (_) => target)));
    // Der nächste Frame zeigt den Ziel-Bildschirm.
    binding.addPostFrameCallback((_) => screenshotMark('ready $_screenshotShown'));
    binding.ensureVisualUpdate();
  });
}
