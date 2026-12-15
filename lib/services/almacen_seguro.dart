import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Datos que se guardan SOLO en este dispositivo, en el almacenamiento seguro
/// del sistema (Android Keystore en el teléfono, cifrado de Windows en la PC):
/// - la contraseña recordada ("Recordar contraseña")
/// - la contraseña para entrar con huella digital (Android)
/// - la sesión de Google en Windows, para no abrir el navegador cada vez
/// La cuenta de la app y la palabra clave viven en Google Drive (CuentaNube).
class AlmacenSeguro {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _kRecordada = 'pass_recordada';
  static const _kHuella = 'pass_huella';
  static const _kGoogleWindows = 'google_credenciales_windows';

  static Future<void> recordar(bool si, String password) => si
      ? _storage.write(key: _kRecordada, value: password)
      : _storage.delete(key: _kRecordada);

  static Future<String?> passwordRecordada() => _storage.read(key: _kRecordada);

  static Future<void> activarHuella(bool si, String password) => si
      ? _storage.write(key: _kHuella, value: password)
      : _storage.delete(key: _kHuella);

  static Future<String?> passwordHuella() => _storage.read(key: _kHuella);

  static Future<String?> credencialesWindows() =>
      _storage.read(key: _kGoogleWindows);

  static Future<void> guardarCredencialesWindows(String json) =>
      _storage.write(key: _kGoogleWindows, value: json);

  static Future<void> borrarCredencialesWindows() =>
      _storage.delete(key: _kGoogleWindows);

  /// Olvida contraseñas guardadas en este dispositivo.
  static Future<void> olvidarContrasenas() async {
    await _storage.delete(key: _kRecordada);
    await _storage.delete(key: _kHuella);
  }
}
