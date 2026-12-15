import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Cifrado AES de 128 bits (AES-128-CBC con relleno PKCS7).
///
/// La llave de 16 bytes (128 bits) se deriva de una frase secreta con
/// PBKDF2-HMAC-SHA256. Cada valor cifrado lleva un IV aleatorio de 16 bytes
/// al inicio, y el resultado se codifica en Base64: base64(IV || cifrado).
class AesCrypto {
  static const _salt = 'contactos_seguros_v1';
  static const _iteraciones = 10000;

  final Uint8List _llave;

  AesCrypto._(this._llave);

  /// La llave AES-128 derivada, en hexadecimal (32 caracteres = 128 bits).
  String get llaveHex =>
      _llave.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

  factory AesCrypto.desdeFrase(String frase) =>
      AesCrypto.desdeFraseConSal(frase, Uint8List.fromList(utf8.encode(_salt)));

  /// Igual que [AesCrypto.desdeFrase] pero con una sal propia (aleatoria).
  factory AesCrypto.desdeFraseConSal(String frase, Uint8List sal) {
    final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(sal, _iteraciones, 16)); // 16 bytes = 128 bits
    final llave = pbkdf2.process(Uint8List.fromList(utf8.encode(frase)));
    return AesCrypto._(llave);
  }

  String cifrar(String textoPlano) {
    final iv = _ivAleatorio();
    final cifrador = _cifrador(true, iv);
    final datos = cifrador.process(Uint8List.fromList(utf8.encode(textoPlano)));
    return base64.encode(Uint8List.fromList([...iv, ...datos]));
  }

  String descifrar(String textoCifrado) {
    final todo = base64.decode(textoCifrado);
    final iv = Uint8List.fromList(todo.sublist(0, 16));
    final datos = Uint8List.fromList(todo.sublist(16));
    final cifrador = _cifrador(false, iv);
    return utf8.decode(cifrador.process(datos));
  }

  PaddedBlockCipher _cifrador(bool cifrar, Uint8List iv) {
    return PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
      ..init(
        cifrar,
        PaddedBlockCipherParameters<CipherParameters, CipherParameters>(
          ParametersWithIV<KeyParameter>(KeyParameter(_llave), iv),
          null,
        ),
      );
  }

  static Uint8List _ivAleatorio() {
    final rnd = Random.secure();
    return Uint8List.fromList(List<int>.generate(16, (_) => rnd.nextInt(256)));
  }
}
