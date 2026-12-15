import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

/// Guarda los datos locales de la app en el almacenamiento seguro del sistema:
/// Android Keystore en el teléfono y cifrado de Windows (DPAPI) en la PC.
///
/// - Cuenta local: usuario + hash de la contraseña (PBKDF2 con sal aleatoria).
///   La contraseña nunca se guarda en claro, salvo que el usuario marque
///   "Recordar contraseña".
/// - Palabra clave del cifrado AES-128, para no perderla.
class AlmacenSeguro {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _kUsuario = 'cuenta_usuario';
  static const _kHash = 'cuenta_hash';
  static const _kSal = 'cuenta_sal';
  static const _kRecordar = 'cuenta_recordar';
  static const _kPassRecordada = 'cuenta_pass_recordada';
  static const _kPalabra = 'palabra_clave';

  // ------------------------------------------------------------ cuenta local

  static Future<bool> hayCuenta() async =>
      (await _storage.read(key: _kHash)) != null;

  static Future<String?> usuario() => _storage.read(key: _kUsuario);

  static Future<void> crearCuenta(String usuario, String password) async {
    final sal = _aleatorio(16);
    await _storage.write(key: _kUsuario, value: usuario);
    await _storage.write(key: _kSal, value: base64.encode(sal));
    await _storage.write(key: _kHash, value: _hash(password, sal));
  }

  static Future<bool> verificar(String usuario, String password) async {
    final u = await _storage.read(key: _kUsuario);
    final sal = await _storage.read(key: _kSal);
    final hash = await _storage.read(key: _kHash);
    if (u == null || sal == null || hash == null) return false;
    return u == usuario && _hash(password, base64.decode(sal)) == hash;
  }

  /// Guarda o borra la contraseña recordada.
  static Future<void> recordar(bool si, String password) async {
    if (si) {
      await _storage.write(key: _kRecordar, value: '1');
      await _storage.write(key: _kPassRecordada, value: password);
    } else {
      await _storage.delete(key: _kRecordar);
      await _storage.delete(key: _kPassRecordada);
    }
  }

  static Future<String?> passwordRecordada() async =>
      (await _storage.read(key: _kRecordar)) == '1'
          ? _storage.read(key: _kPassRecordada)
          : null;

  /// Borra la cuenta local y la palabra clave guardada.
  static Future<void> borrarTodo() => _storage.deleteAll();

  // ----------------------------------------------------------- palabra clave

  static Future<String?> palabraClave() => _storage.read(key: _kPalabra);

  static Future<void> guardarPalabraClave(String palabra) =>
      _storage.write(key: _kPalabra, value: palabra);

  // --------------------------------------------------------------- internos

  static String _hash(String password, Uint8List sal) {
    final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(sal, 50000, 32));
    return base64.encode(pbkdf2.process(Uint8List.fromList(utf8.encode(password))));
  }

  static Uint8List _aleatorio(int n) {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => rnd.nextInt(256)));
  }
}
