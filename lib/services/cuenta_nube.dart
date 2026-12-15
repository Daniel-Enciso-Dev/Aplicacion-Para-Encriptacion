import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';

import 'aes_crypto.dart';

/// Guarda la cuenta de la app en la carpeta oculta de la app en Google Drive
/// (appDataFolder). Así la misma cuenta sirve en el teléfono y en Windows,
/// siempre que se use la misma cuenta de Google.
class CuentaNube {
  static const _archivo = 'cuenta_contactos_seguros.json';
  final drive.DriveApi _api;

  CuentaNube(http.Client cliente) : _api = drive.DriveApi(cliente);

  Future<String?> _idArchivo() async {
    final r = await _api.files.list(
      spaces: 'appDataFolder',
      q: "name = '$_archivo'",
      $fields: 'files(id)',
    );
    final f = r.files;
    return (f == null || f.isEmpty) ? null : f.first.id;
  }

  Future<Map<String, dynamic>?> leer() async {
    final id = await _idArchivo();
    if (id == null) return null;
    final media = await _api.files
        .get(id, downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final bytes = <int>[];
    await for (final parte in media.stream) {
      bytes.addAll(parte);
    }
    return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  }

  Future<void> guardar(Map<String, dynamic> datos) async {
    final bytes = utf8.encode(jsonEncode(datos));
    final media = drive.Media(Stream.value(bytes), bytes.length,
        contentType: 'application/json');
    final id = await _idArchivo();
    if (id == null) {
      await _api.files.create(
        drive.File(name: _archivo, parents: ['appDataFolder']),
        uploadMedia: media,
      );
    } else {
      await _api.files.update(drive.File(), id, uploadMedia: media);
    }
  }

  Future<void> borrar() async {
    final id = await _idArchivo();
    if (id != null) await _api.files.delete(id);
  }
}

/// Contenido de la cuenta:
/// - usuario
/// - hash de la contraseña (PBKDF2-HMAC-SHA256, sal aleatoria, 50 000 iteraciones)
/// - palabra clave cifrada con AES-128 usando una llave derivada de la contraseña
/// Nada de esto se puede leer sin la contraseña.
class CuentaApp {
  /// Cuenta nueva: solo usuario y contraseña. La palabra clave se agrega
  /// después, la primera vez que la app la necesita ([conPalabra]).
  static Map<String, dynamic> crear(String usuario, String password) {
    final sal = _aleatorio(16);
    return {
      'version': 1,
      'usuario': usuario,
      'sal': base64.encode(sal),
      'hash': _hash(password, sal),
    };
  }

  /// null si el usuario o la contraseña no son correctos; si son correctos,
  /// devuelve la palabra clave guardada (que puede no existir todavía).
  static ({String? palabra})? abrir(
      Map<String, dynamic> d, String usuario, String password) {
    if (d['usuario'] != usuario) return null;
    if (_hash(password, base64.decode(d['sal'] as String)) != d['hash']) {
      return null;
    }
    if (d['palabra'] == null || d['salPalabra'] == null) {
      return (palabra: null);
    }
    try {
      final aes = AesCrypto.desdeFraseConSal(
          password, base64.decode(d['salPalabra'] as String));
      return (palabra: aes.descifrar(d['palabra'] as String));
    } catch (_) {
      return null;
    }
  }

  /// Indicador de cifrado elegido por el usuario (por defecto "**").
  static String marcador(Map<String, dynamic> d) =>
      (d['marcador'] as String?) ?? '**';

  static Map<String, dynamic> conMarcador(Map<String, dynamic> d, String m) =>
      {...d, 'marcador': m};

  /// Copia de la cuenta con otra palabra clave (cifrada con la contraseña).
  static Map<String, dynamic> conPalabra(
      Map<String, dynamic> d, String password, String palabra) {
    final salP = _aleatorio(16);
    return {
      ...d,
      'salPalabra': base64.encode(salP),
      'palabra': AesCrypto.desdeFraseConSal(password, salP).cifrar(palabra),
    };
  }

  static String _hash(String password, Uint8List sal) {
    final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(sal, 50000, 32));
    return base64
        .encode(pbkdf2.process(Uint8List.fromList(utf8.encode(password))));
  }

  static Uint8List _aleatorio(int n) {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(n, (_) => rnd.nextInt(256)));
  }
}
