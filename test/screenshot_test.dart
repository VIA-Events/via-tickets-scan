// Screenshot-Modus: Demo-Daten für die Store-Bilder (lib/screenshot.dart) gegen echte SQLite.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:via_tickets_scan/db.dart';
import 'package:via_tickets_scan/demo.dart';
import 'package:via_tickets_scan/hub/hub_service.dart';
import 'package:via_tickets_scan/models.dart';
import 'package:via_tickets_scan/screenshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final store = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final key = args['key'] as String?;
        switch (call.method) {
          case 'write':
            store[key!] = args['value'] as String;
            return null;
          case 'read':
            return store[key];
          case 'delete':
            store.remove(key);
            return null;
          case 'containsKey':
            return store.containsKey(key);
          default:
            return null;
        }
      },
    );
    // Eigener Datenbankordner: hub_server_test.dart läuft parallel und nutzt den Standardordner –
    // dieselbe Datei wäre unter Windows gesperrt.
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync('via_ss_db').path);
    final path = '${await getDatabasesPath()}/via_tickets_scan.db';
    if (File(path).existsSync()) File(path).deleteSync();
  });

  test('Ohne Define ist der Screenshot-Modus aus', () {
    expect(screenshotActive, isFalse);
    expect(screenshotScreen, '');
    expect(screenshotScreens, contains('scan_ok'));
  });

  test('Bildschirmname aus Datei (Define runtime): erster Ordner mit Inhalt gewinnt', () async {
    final a = Directory.systemTemp.createTempSync('via_ss_a');
    final b = Directory.systemTemp.createTempSync('via_ss_b');
    try {
      expect(screenshotScreenFromDirs([a.path, b.path]), '');
      File('${b.path}/$screenshotFileName').writeAsStringSync('scan_used\n');
      expect(screenshotScreenFromDirs([a.path, b.path]), 'scan_used');
      File('${a.path}/$screenshotFileName').writeAsStringSync('  ');
      expect(screenshotScreenFromDirs([a.path, b.path]), 'scan_used');
      File('${a.path}/$screenshotFileName').writeAsStringSync('board');
      expect(screenshotScreenFromDirs([a.path, b.path]), 'board');
      expect(screenshotScreenFromDirs(['${a.path}/gibt-es-nicht']), '');
    } finally {
      a.deleteSync(recursive: true);
      b.deleteSync(recursive: true);
    }
    // Ohne Define bleibt es beim leeren Namen (keine Datei wird gelesen).
    expect(await screenshotResolve(), '');
  });

  test('Protokoll für den Workflow: anhängen, leeren, ohne Modus runtime keine Datei', () async {
    final a = Directory.systemTemp.createTempSync('via_ss_c');
    try {
      final f = File('${a.path}/$screenshotStatusFileName');
      screenshotMarkIn([a.path, '${a.path}/gibt-es-nicht'], 'resolved datei=hub', reset: true);
      screenshotMarkIn([a.path], 'ready hub');
      expect(f.readAsLinesSync(), ['resolved datei=hub', 'ready hub']);
      screenshotMarkIn([a.path], 'resolved datei=scan', reset: true);
      expect(f.readAsLinesSync(), ['resolved datei=scan']);
      // Ohne Define kennt screenshotMark keinen Ordner und schreibt nichts.
      f.deleteSync();
      screenshotMark('ready start');
      expect(f.existsSync(), isFalse);
    } finally {
      a.deleteSync(recursive: true);
    }
  });

  test('Seed: 240 Tickets, 187 eingelassen, Verlauf und Scanner', () async {
    final localId = await seedScreenshotData('scan');
    final event = (await AppDb.eventById(localId))!;
    expect(isDemoEvent(event), isTrue);
    expect(event.deviceName, 'Eingang Süd');

    final counts = await AppDb.counts(localId);
    expect(counts['total'], 8 + screenshotExtraTickets - 1); // eine Stornierung zählt nicht
    expect(counts['in'], 187);
    expect(counts['out'], 6);

    // Bildschirm-Tickets: Anna gültig, Jonas bereits drin, Sophie storniert.
    expect((await AppDb.ticketByUuid(localId, screenshotScanTicket('scan_ok')!))!.status, 'valid');
    expect((await AppDb.ticketByUuid(localId, screenshotScanTicket('scan_used')!))!.status, 'checked_in');
    expect((await AppDb.ticketByUuid(localId, screenshotScanTicket('scan_invalid')!))!.status, 'cancelled');
    expect(screenshotScanTicket('history'), isNull);

    // Konfliktinfo für „Bereits eingelöst": erster Einlass um 09:48 am Eingang Nord.
    final first = await AppDb.lastOkEntry(localId, screenshotScanTicket('scan_used')!);
    expect(asStr(first!['scanned_at'])!.substring(11, 16), '09:48');
    expect(first['device_name'], 'Eingang Nord');

    // Verlauf: neueste Einträge zuerst, oben Ablehnung und Doppelscan.
    final rows = await AppDb.historyRows(localId, 300);
    expect(rows.length, greaterThan(190));
    expect(rows.first['result'], 'invalid');
    expect(rows.first['name'], 'Sophie Beispiel');
    expect(rows[1]['result'], 'conflict');
    expect(rows.where((r) => r['result'] == 'ok').length, greaterThan(180));

    // Zählertafel und gekoppelte Scanner.
    final stats = await HubService(event, hubName: 'Hub Einlass').stats();
    expect(stats['in'], 187);
    expect(stats['open'], 46);
    final devices = (stats['devices'] as List).cast<Map<String, Object?>>();
    expect(devices.map((d) => d['device_name']), containsAll(['Eingang Süd', 'Eingang Nord']));
    final clients = await HubService(event, hubName: 'Hub Einlass').clients();
    expect(clients.map((c) => c.name), ['Eingang Süd', 'Eingang Nord']);
    expect(clients.first.scans, 96);
    expect(stats['pending_to_shop'], 0);
  });

  test('Seed ist wiederholbar und setzt den Hub-Namen', () async {
    final a = await seedScreenshotData('hub');
    final b = await seedScreenshotData('hub');
    expect(a, b);
    final event = (await AppDb.eventById(b))!;
    expect(event.deviceName, 'Hub Einlass');
    expect((await AppDb.counts(b))['in'], 187);
    expect((await HubService(event, hubName: 'Hub Einlass').clients()).length, 2);
  });
}
