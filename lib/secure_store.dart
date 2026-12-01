/// Gerätetoken und Event-Secret liegen im Secure Storage des Betriebssystems
/// (iOS Keychain, Android EncryptedSharedPreferences), nicht in SQLite
/// (Konzept 9.3). Schlüssel: viat_<localEventId>_token / _secret.
///
/// Ausnahme Screenshot-Modus (`--dart-define=VIA_SCREENSHOT=…`, siehe screenshot.dart): Dort liegen
/// die Werte des Demo-Events nur im Arbeitsspeicher. Ein unsignierter Simulator-Build hat keinen
/// Zugriff auf den Schlüsselbund – der Schreibfehler ließ die App beim zweiten Codemagic-Lauf auf dem
/// weißen Startbild stehen. Das Demo-Event wird bei jedem Start neu angelegt, mehr braucht es nicht.
library;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStore {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  /// Screenshot-Modus: nur Arbeitsspeicher, kein Schlüsselbund.
  static const bool _memoryOnly = String.fromEnvironment('VIA_SCREENSHOT') != '';
  static final Map<String, String> _memory = <String, String>{};

  static String tokenKey(int localEventId) => 'viat_${localEventId}_token';
  static String secretKey(int localEventId) => 'viat_${localEventId}_secret';

  static Future<void> saveCredentials(
    int localEventId, {
    required String token,
    required String secret,
  }) async {
    if (_memoryOnly) {
      _memory[tokenKey(localEventId)] = token;
      _memory[secretKey(localEventId)] = secret;
      return;
    }
    await _storage.write(key: tokenKey(localEventId), value: token);
    await _storage.write(key: secretKey(localEventId), value: secret);
  }

  static Future<String?> token(int localEventId) async {
    if (_memoryOnly) return _memory[tokenKey(localEventId)];
    try {
      return await _storage.read(key: tokenKey(localEventId));
    } catch (_) {
      return null;
    }
  }

  static Future<String?> secret(int localEventId) async {
    if (_memoryOnly) return _memory[secretKey(localEventId)];
    try {
      return await _storage.read(key: secretKey(localEventId));
    } catch (_) {
      return null;
    }
  }

  static Future<void> delete(int localEventId) async {
    if (_memoryOnly) {
      _memory.remove(tokenKey(localEventId));
      _memory.remove(secretKey(localEventId));
      return;
    }
    try {
      await _storage.delete(key: tokenKey(localEventId));
      await _storage.delete(key: secretKey(localEventId));
    } catch (_) {
      // Best-effort: fehlender Eintrag ist kein Fehler.
    }
  }
}
