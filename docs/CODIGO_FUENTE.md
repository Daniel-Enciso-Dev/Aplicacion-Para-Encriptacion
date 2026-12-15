# Código fuente

Código completo de la app tal como está en la rama `main` del [repositorio](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion). Las carpetas `android/` y `windows/` las genera `flutter create` en GitHub Actions; `ci/debug.keystore` es la llave de firma del APK.

## lib/main.dart

Punto de entrada; abre la pantalla de acceso.

```dart
import 'package:flutter/material.dart';

import 'screens/login_screen.dart';

void main() => runApp(const ContactosSegurosApp());

class ContactosSegurosApp extends StatelessWidget {
  const ContactosSegurosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Contactos Seguros',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFE91E63),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}
```

## lib/config.dart

Client ID de Windows y client secret leído al compilar.

```dart
/// Credenciales OAuth de Google para Windows (cliente "App de escritorio").
///
/// Se pasan al compilar, sin guardarlas en el código:
///   flutter build windows --dart-define=WINDOWS_CLIENT_ID=... --dart-define=WINDOWS_CLIENT_SECRET=...
/// En GitHub Actions salen de los secretos del repositorio con esos mismos nombres.
/// Android no las usa (identifica la app por paquete + SHA-1).
class Config {
  // El Client ID no es secreto; solo el client secret va en GitHub Secrets.
  static const windowsClientId = String.fromEnvironment('WINDOWS_CLIENT_ID',
      defaultValue:
          '1064156391163-82lbb0t0acuuvir3t0iov8fgi5u6clbo.apps.googleusercontent.com');
  static const windowsClientSecret =
      String.fromEnvironment('WINDOWS_CLIENT_SECRET');
}
```

## lib/models/contacto.dart

Modelo de contacto, indicador de cifrado (Marcador) y análisis de las notas.

```dart
import '../services/aes_crypto.dart';

/// Prefijo que marca un valor ya cifrado dentro de las notas de Google.
/// Ejemplo en Gmail:  user**[AES:q8Zk0...==]
const prefijoCifrado = 'AES:';

/// Indicador que marca los datos a cifrar en las notas. Por defecto "**",
/// pero cada usuario puede cambiarlo (se guarda en su cuenta).
class Marcador {
  static const porDefecto = '**';
  static String _actual = porDefecto;
  static String get actual => _actual;

  static RegExp _conCorchetes = _crearCon(porDefecto);
  static RegExp _sinCorchetes = _crearSin(porDefecto);

  static RegExp _crearCon(String m) =>
      RegExp('^(.*${RegExp.escape(m)}[^\\[\\]]*)\\[(.*)\\]\\s*\$');
  static RegExp _crearSin(String m) =>
      RegExp('^(.*?${RegExp.escape(m)}\\s*)(\\S.*)\$');

  static void usar(String m) {
    _actual = m;
    _conCorchetes = _crearCon(m);
    _sinCorchetes = _crearSin(m);
  }

  /// null si es válido; si no, el motivo.
  static String? validar(String m) {
    if (m.isEmpty) return 'Escribe al menos un carácter';
    if (m.length > 5) return 'Usa máximo 5 caracteres';
    if (RegExp(r'[\s\[\]]').hasMatch(m)) {
      return 'No uses espacios ni corchetes';
    }
    if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(m)) {
      return 'Incluye al menos un símbolo (por ejemplo ## o @@)';
    }
    return null;
  }
}

/// Una línea de las notas que contiene "**". Formatos aceptados:
///   user**[Daniel]      -> prefijo "user**",  valor "Daniel"
///   **user[Daniel]      -> prefijo "**user",  valor "Daniel"
///   **Daniel            -> prefijo "**",      valor "Daniel" (sin corchetes)
/// Lo que se cifra es siempre el valor (lo que va entre corchetes).
class DatoProtegido {
  final String prefijo;
  final String valor; // tal como está guardado en Google (cifrado o no)
  final bool conCorchetes;

  DatoProtegido(this.prefijo, this.valor, this.conCorchetes);

  bool get estaCifrado => valor.startsWith(prefijoCifrado);

  String formatear(String v) => conCorchetes ? '$prefijo[$v]' : '$prefijo$v';

  /// Texto descifrado con la llave; null si la palabra clave no es correcta.
  String? descifrar(AesCrypto aes) {
    if (!estaCifrado) return valor;
    try {
      return aes.descifrar(valor.substring(prefijoCifrado.length));
    } catch (_) {
      return null;
    }
  }
}

/// Una línea de las notas: protegida ("**") o normal.
class LineaNota {
  final String? texto; // línea normal
  final DatoProtegido? dato; // línea protegida
  LineaNota.texto(this.texto) : dato = null;
  LineaNota.dato(this.dato) : texto = null;
}

class Contacto {
  final String resourceName;
  final String? etag;
  final String nombre;
  final String nombrePila; // givenName
  final String apellido; // familyName
  final String? fotoUrl;
  final List<String> correos;
  final List<String> telefonos;
  final List<String> grupos; // resourceName de las etiquetas de Google
  final String notas; // texto completo de las notas en Google
  final List<LineaNota> lineas;

  Contacto({
    required this.resourceName,
    required this.etag,
    required this.nombre,
    this.nombrePila = '',
    this.apellido = '',
    required this.fotoUrl,
    required this.correos,
    required this.telefonos,
    required this.grupos,
    required this.notas,
  }) : lineas = analizarNotas(notas);

  List<DatoProtegido> get datos =>
      [for (final l in lineas) if (l.dato != null) l.dato!];
  bool get tieneDatosProtegidos => datos.isNotEmpty;
  bool get todoCifrado => datos.every((d) => d.estaCifrado);

  // "algo**algo[valor]"  -> grupo 1 = todo hasta antes de "[", grupo 2 = valor
  static RegExp get _conCorchetes => Marcador._conCorchetes;
  // "algo**valor"        -> grupo 1 = hasta los "**", grupo 2 = valor
  static RegExp get _sinCorchetes => Marcador._sinCorchetes;

  /// Cambia el indicador en las líneas protegidas de unas notas
  /// (por ejemplo user**[x] -> user##[x]). Usa el indicador actual como viejo.
  static String cambiarMarcador(String notas, String viejo, String nuevo) {
    return notas.split('\n').map((linea) {
      final l = linea.endsWith('\r') ? linea.substring(0, linea.length - 1) : linea;
      if (_conCorchetes.hasMatch(l) || _sinCorchetes.hasMatch(l)) {
        return linea.replaceFirst(viejo, nuevo);
      }
      return linea;
    }).join('\n');
  }

  static List<LineaNota> analizarNotas(String notas) {
    final lineas = <LineaNota>[];
    for (final bruta in notas.split(RegExp(r'\r?\n'))) {
      final linea = bruta.trim();
      if (linea.isEmpty) continue;
      final m = _conCorchetes.firstMatch(linea);
      if (m != null) {
        lineas.add(LineaNota.dato(DatoProtegido(m.group(1)!, m.group(2)!, true)));
        continue;
      }
      final s = _sinCorchetes.firstMatch(linea);
      if (s != null) {
        lineas.add(LineaNota.dato(DatoProtegido(s.group(1)!, s.group(2)!.trim(), false)));
        continue;
      }
      lineas.add(LineaNota.texto(linea));
    }
    return lineas;
  }

  /// Devuelve las notas con cada valor "**" transformado por [f]
  /// (respeta el orden y las demás líneas).
  static String transformarNotas(String notas, String Function(String) f) {
    return notas.split('\n').map((linea) {
      final cr = linea.endsWith('\r') ? '\r' : '';
      final sinCr = cr.isEmpty ? linea : linea.substring(0, linea.length - 1);
      final m = _conCorchetes.firstMatch(sinCr);
      if (m != null) return '${m.group(1)}[${f(m.group(2)!)}]$cr';
      final s = _sinCorchetes.firstMatch(sinCr);
      if (s != null) return '${s.group(1)}${f(s.group(2)!.trim())}$cr';
      return linea;
    }).join('\n');
  }

  /// Cifra los valores "**" de un texto de notas (los ya cifrados no se tocan).
  static String cifrarTexto(String notas, AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado) ? v : '$prefijoCifrado${aes.cifrar(v)}');

  /// Descifra los valores "**" de un texto de notas; los que no se pueden
  /// descifrar con esta llave se dejan como están.
  static String descifrarTexto(String notas, AesCrypto aes) =>
      transformarNotas(notas, (v) {
        if (!v.startsWith(prefijoCifrado)) return v;
        try {
          return aes.descifrar(v.substring(prefijoCifrado.length));
        } catch (_) {
          return v;
        }
      });

  /// Notas con todos los valores "**" cifrados (los ya cifrados no se tocan).
  String notasCifradas(AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado) ? v : '$prefijoCifrado${aes.cifrar(v)}');

  /// Notas con todos los valores "**" en texto plano.
  /// Lanza excepción si la palabra clave no descifra algún valor.
  String notasDescifradas(AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado)
          ? aes.descifrar(v.substring(prefijoCifrado.length))
          : v);
}
```

## lib/models/sesion.dart

Datos de la sesión después de entrar.

```dart
import 'package:http/http.dart' as http;

import '../services/auth_service.dart';
import '../services/cuenta_nube.dart';

/// Lo que la app necesita después de entrar: el cliente de Google, la cuenta
/// de la app (guardada en Drive), la contraseña y la palabra clave.
class Sesion {
  final AuthService auth;
  final http.Client cliente;
  final CuentaNube nube;
  Map<String, dynamic> cuenta;
  final String password;
  String? palabra; // null hasta que se configura

  Sesion({
    required this.auth,
    required this.cliente,
    required this.nube,
    required this.cuenta,
    required this.password,
    this.palabra,
  });
}
```

## lib/services/aes_crypto.dart

AES-128-CBC, PKCS7 y PBKDF2.

```dart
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
```

## lib/services/auth_service.dart

Inicio de sesión con Google (Android y Windows).

```dart
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/people/v1.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import 'almacen_seguro.dart';

/// Inicia sesión con Google y devuelve un cliente HTTP autenticado.
/// - Android: Google Sign-In nativo (recuerda la cuenta).
/// - Windows: navegador + localhost; la sesión se guarda en el almacenamiento
///   seguro para no abrir el navegador cada vez.
/// Permisos: contactos (leer y escribir) y la carpeta oculta de la app en Drive.
class AuthService {
  static const _scopes = [
    PeopleServiceApi.contactsScope,
    drive.DriveApi.driveAppdataScope,
  ];

  static bool get _movil => Platform.isAndroid || Platform.isIOS;

  final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: _scopes);
  http.Client? _cliente;

  ClientId get _clientIdWindows =>
      ClientId(Config.windowsClientId, Config.windowsClientSecret);

  /// Intenta entrar sin pedir nada al usuario. Devuelve null si no se puede.
  Future<http.Client?> iniciarSilencioso() async {
    try {
      if (_movil) {
        final cuenta = await _googleSignIn.signInSilently();
        if (cuenta == null) return null;
        if (!await _googleSignIn.requestScopes(_scopes)) return null;
        return _cliente = await _googleSignIn.authenticatedClient();
      }
      final json = await AlmacenSeguro.credencialesWindows();
      if (json == null) return null;
      final cred = AccessCredentials.fromJson(
          jsonDecode(json) as Map<String, dynamic>);
      if (cred.refreshToken == null ||
          !_scopes.every((s) => cred.scopes.contains(s))) {
        return null;
      }
      final cliente =
          autoRefreshingClient(_clientIdWindows, cred, http.Client());
      _guardarAlRenovar(cliente);
      return _cliente = cliente;
    } catch (_) {
      return null;
    }
  }

  /// Inicio de sesión con la ventana de Google.
  Future<http.Client> iniciarSesion() async {
    if (_movil) {
      final cuenta = await _googleSignIn.signIn();
      if (cuenta == null) throw Exception('Inicio de sesión cancelado');
      final cliente = await _googleSignIn.authenticatedClient();
      if (cliente == null) {
        throw Exception('No se obtuvo permiso para los contactos');
      }
      return _cliente = cliente;
    }

    if (Config.windowsClientId.isEmpty || Config.windowsClientSecret.isEmpty) {
      throw Exception('Falta WINDOWS_CLIENT_ID / WINDOWS_CLIENT_SECRET al '
          'compilar (ver lib/config.dart)');
    }
    final cliente = await clientViaUserConsent(
      _clientIdWindows,
      _scopes,
      (url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
    );
    await AlmacenSeguro.guardarCredencialesWindows(
        jsonEncode(cliente.credentials.toJson()));
    _guardarAlRenovar(cliente);
    return _cliente = cliente;
  }

  void _guardarAlRenovar(AutoRefreshingAuthClient cliente) {
    cliente.credentialUpdates.listen((c) =>
        AlmacenSeguro.guardarCredencialesWindows(jsonEncode(c.toJson())));
  }

  Future<void> cerrarSesion() async {
    _cliente?.close();
    _cliente = null;
    if (_movil) {
      await _googleSignIn.signOut();
    } else {
      await AlmacenSeguro.borrarCredencialesWindows();
    }
  }
}
```

## lib/services/contacts_service.dart

People API: leer, crear y editar contactos.

```dart
import 'package:googleapis/people/v1.dart';
import 'package:http/http.dart' as http;

import '../models/contacto.dart';

/// Datos que se capturan en el formulario de contacto.
class DatosContacto {
  final String nombre;
  final String apellido;
  final List<String> telefonos;
  final List<String> correos;
  final String notas; // ya con los valores ** cifrados
  final Set<String> etiquetas; // resourceName de etiquetas del usuario

  DatosContacto({
    required this.nombre,
    required this.apellido,
    required this.telefonos,
    required this.correos,
    required this.notas,
    required this.etiquetas,
  });
}

class Etiqueta {
  final String resourceName;
  final String nombre;
  Etiqueta(this.resourceName, this.nombre);
}

/// Lee contactos y etiquetas desde Google People API.
class ContactsService {
  final PeopleServiceApi _api;
  static const _campos =
      'names,emailAddresses,phoneNumbers,biographies,memberships,photos';

  ContactsService(http.Client cliente) : _api = PeopleServiceApi(cliente);

  /// Etiquetas creadas por el usuario (las de "Etiquetas" en Google Contactos).
  Future<List<Etiqueta>> obtenerEtiquetas() async {
    final res = await _api.contactGroups.list(pageSize: 200);
    return (res.contactGroups ?? [])
        .where((g) => g.groupType == 'USER_CONTACT_GROUP')
        .map((g) => Etiqueta(g.resourceName!, g.formattedName ?? g.name ?? ''))
        .toList()
      ..sort((a, b) => a.nombre.compareTo(b.nombre));
  }

  /// Todos los contactos (con paginación).
  Future<List<Contacto>> obtenerContactos() async {
    final contactos = <Contacto>[];
    String? token;
    do {
      final res = await _api.people.connections.list(
        'people/me',
        personFields: _campos,
        pageSize: 1000,
        pageToken: token,
      );
      for (final p in res.connections ?? <Person>[]) {
        contactos.add(_convertir(p));
      }
      token = res.nextPageToken;
    } while (token != null && token.isNotEmpty);

    contactos.sort(
        (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
    return contactos;
  }

  /// Reemplaza las notas de un contacto en Google y devuelve el contacto actualizado.
  Future<Contacto> actualizarNotas(Contacto c, String nuevasNotas) async {
    final persona = Person(
      etag: c.etag,
      biographies: [Biography(value: nuevasNotas, contentType: 'TEXT_PLAIN')],
    );
    final actualizado = await _api.people.updateContact(
      persona,
      c.resourceName,
      updatePersonFields: 'biographies',
      personFields: _campos,
    );
    return _convertir(actualizado);
  }

  static Membership _grupo(String id) => Membership(
      contactGroupMembership:
          ContactGroupMembership(contactGroupResourceName: id));

  Person _persona(DatosContacto d, {String? etag, required List<String> grupos}) =>
      Person(
        etag: etag,
        names: (d.nombre.isEmpty && d.apellido.isEmpty)
            ? []
            : [Name(givenName: d.nombre, familyName: d.apellido)],
        phoneNumbers: [for (final t in d.telefonos) PhoneNumber(value: t)],
        emailAddresses: [for (final e in d.correos) EmailAddress(value: e)],
        biographies: d.notas.trim().isEmpty
            ? []
            : [Biography(value: d.notas, contentType: 'TEXT_PLAIN')],
        memberships: [for (final g in grupos) _grupo(g)],
      );

  /// Crea un contacto nuevo en Google Contactos.
  Future<void> crearContacto(DatosContacto d) async {
    await _api.people.createContact(
      _persona(d, grupos: ['contactGroups/myContacts', ...d.etiquetas]),
      personFields: _campos,
    );
  }

  /// Modifica un contacto. [idsEtiquetasUsuario] son todas las etiquetas del
  /// usuario: las del sistema (myContacts, starred…) se conservan tal cual.
  Future<void> editarContacto(
      Contacto c, DatosContacto d, Set<String> idsEtiquetasUsuario) async {
    final grupos = <String>{
      ...c.grupos.where((g) => !idsEtiquetasUsuario.contains(g)),
      ...d.etiquetas,
    };
    if (grupos.isEmpty) grupos.add('contactGroups/myContacts');
    await _api.people.updateContact(
      _persona(d, etag: c.etag, grupos: grupos.toList()),
      c.resourceName,
      updatePersonFields:
          'names,phoneNumbers,emailAddresses,biographies,memberships',
      personFields: _campos,
    );
  }

  Contacto _convertir(Person p) {
    final notas = (p.biographies != null && p.biographies!.isNotEmpty)
        ? (p.biographies!.first.value ?? '')
        : '';
    final foto = (p.photos != null && p.photos!.isNotEmpty && p.photos!.first.default_ != true)
        ? p.photos!.first.url
        : null;
    final nombre = (p.names != null && p.names!.isNotEmpty)
        ? p.names!.first.displayName
        : null;
    final correos = [
      for (final e in p.emailAddresses ?? <EmailAddress>[])
        if (e.value != null) e.value!
    ];
    final telefonos = [
      for (final t in p.phoneNumbers ?? <PhoneNumber>[])
        if (t.value != null) t.value!
    ];
    return Contacto(
      resourceName: p.resourceName!,
      etag: p.etag,
      notas: notas,
      nombre: nombre ??
          (correos.isNotEmpty
              ? correos.first
              : (telefonos.isNotEmpty ? telefonos.first : '(sin nombre)')),
      nombrePila: (p.names != null && p.names!.isNotEmpty)
          ? (p.names!.first.givenName ?? '')
          : '',
      apellido: (p.names != null && p.names!.isNotEmpty)
          ? (p.names!.first.familyName ?? '')
          : '',
      fotoUrl: foto,
      correos: correos,
      telefonos: telefonos,
      grupos: [
        for (final m in p.memberships ?? <Membership>[])
          if (m.contactGroupMembership?.contactGroupResourceName != null)
            m.contactGroupMembership!.contactGroupResourceName!
      ],
    );
  }
}
```

## lib/services/cuenta_nube.dart

Cuenta de la app en Google Drive (appDataFolder).

```dart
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
```

## lib/services/almacen_seguro.dart

Contraseña recordada, huella y sesión de Windows en el almacenamiento seguro.

```dart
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
```

## lib/screens/login_screen.dart

Pantalla de acceso: Google, crear cuenta, entrar, huella.

```dart
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';

import '../models/contacto.dart';
import '../models/sesion.dart';
import '../services/almacen_seguro.dart';
import '../services/auth_service.dart';
import '../services/cuenta_nube.dart';
import 'home_screen.dart';

enum _Fase { cargando, google, crear, entrar }

/// Pantalla de acceso.
/// 1. Inicia sesión con Google (en silencio si ya se hizo antes).
/// 2. Busca la cuenta de la app en Google Drive: si no existe la crea
///    (usuario, contraseña y palabra clave); si existe pide usuario y
///    contraseña, o la huella digital en Android.
/// Como la cuenta está en Drive, sirve igual en el teléfono y en Windows.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService();
  final _bio = LocalAuthentication();

  final _usuario = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();

  _Fase _fase = _Fase.cargando;
  String _mensajeCarga = 'Conectando con Google…';
  http.Client? _cliente;
  CuentaNube? _nube;
  Map<String, dynamic>? _cuenta;

  bool _recordar = false;
  bool _usarHuella = false;
  bool _huellaDisponible = false;
  bool _verPass = false;
  String? _error;

  bool get _android => Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _arrancar();
  }

  void _cargando(String texto) => setState(() {
        _fase = _Fase.cargando;
        _mensajeCarga = texto;
        _error = null;
      });

  Future<void> _arrancar() async {
    _cargando('Conectando con Google…');
    final c = await _auth.iniciarSilencioso();
    if (c == null) {
      setState(() => _fase = _Fase.google);
      return;
    }
    await _conCliente(c);
  }

  Future<void> _conGoogle() async {
    _cargando('Iniciando sesión con Google…');
    try {
      await _conCliente(await _auth.iniciarSesion());
    } catch (e) {
      setState(() {
        _fase = _Fase.google;
        _error = e.toString();
      });
    }
  }

  Future<void> _conCliente(http.Client c) async {
    _cargando('Buscando tu cuenta…');
    _cliente = c;
    _nube = CuentaNube(c);
    try {
      _cuenta = await _nube!.leer();
    } catch (e) {
      setState(() {
        _fase = _Fase.google;
        _error = 'No se pudo leer tu cuenta en Google Drive: $e';
      });
      return;
    }

    if (_cuenta == null) {
      setState(() => _fase = _Fase.crear);
      return;
    }

    _usuario.text = _cuenta!['usuario'] as String? ?? '';
    final recordada = await AlmacenSeguro.passwordRecordada();
    if (recordada != null) {
      _pass.text = recordada;
      _recordar = true;
    }
    if (_android) {
      final guardada = await AlmacenSeguro.passwordHuella();
      _usarHuella = guardada != null;
      try {
        _huellaDisponible = await _bio.isDeviceSupported() &&
            await _bio.canCheckBiometrics;
      } catch (_) {
        _huellaDisponible = false;
      }
    }
    setState(() => _fase = _Fase.entrar);
    if (_usarHuella && _huellaDisponible) _entrarConHuella();
  }

  // ------------------------------------------------------------ crear cuenta

  Future<void> _crear() async {
    final u = _usuario.text.trim(), p = _pass.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Escribe tu usuario y contraseña');
      return;
    }
    if (p.length < 4) {
      setState(() => _error = 'La contraseña debe tener al menos 4 caracteres');
      return;
    }
    if (p != _pass2.text) {
      setState(() => _error = 'Las contraseñas no coinciden');
      return;
    }
    _cargando('Creando tu cuenta…');
    try {
      final cuenta = CuentaApp.crear(u, p);
      await _nube!.guardar(cuenta);
      _cuenta = cuenta;
      await _terminar(p, null);
    } catch (e) {
      setState(() {
        _fase = _Fase.crear;
        _error = 'No se pudo crear la cuenta: $e';
      });
    }
  }

  // ------------------------------------------------------------------ entrar

  Future<void> _entrar() async {
    final u = _usuario.text.trim(), p = _pass.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Escribe tu usuario y contraseña');
      return;
    }
    _cargando('Entrando…');
    final r = CuentaApp.abrir(_cuenta!, u, p);
    if (r == null) {
      setState(() {
        _fase = _Fase.entrar;
        _error = 'Usuario o contraseña incorrectos';
      });
      return;
    }
    await _terminar(p, r.palabra);
  }

  /// Entra con la huella registrada en el teléfono. La contraseña que se usa
  /// detrás es la guardada al activar la huella; si todavía no se había
  /// activado, la que está escrita o recordada en esta pantalla.
  Future<void> _entrarConHuella() async {
    setState(() => _error = null);
    final candidatas = <String>[
      if (await AlmacenSeguro.passwordHuella() case final g?) g,
      if (_pass.text.isNotEmpty) _pass.text,
      if (await AlmacenSeguro.passwordRecordada() case final r?) r,
    ];
    if (candidatas.isEmpty) {
      setState(() => _error =
          'Escribe tu contraseña una vez y toca Entrar para activar la huella');
      return;
    }

    bool ok;
    try {
      ok = await _bio.authenticate(
        localizedReason: 'Entra a Contactos Seguros con tu huella',
        options: const AuthenticationOptions(
            biometricOnly: true, stickyAuth: true),
      );
    } catch (e) {
      setState(() => _error = 'No se pudo usar la huella: $e');
      return;
    }
    if (!ok) return;

    for (final p in candidatas) {
      final r = CuentaApp.abrir(_cuenta!, _usuario.text.trim(), p);
      if (r != null) {
        _usarHuella = true;
        await _terminar(p, r.palabra);
        return;
      }
    }
    setState(() => _error =
        'Tu contraseña cambió: escríbela una vez y toca Entrar para volver a '
        'activar la huella');
  }

  Future<void> _terminar(String password, String? palabra) async {
    Marcador.usar(CuentaApp.marcador(_cuenta!));
    await AlmacenSeguro.recordar(_recordar, password);
    if (_android) {
      await AlmacenSeguro.activarHuella(
          _usarHuella && _huellaDisponible, password);
    }
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          sesion: Sesion(
            auth: _auth,
            cliente: _cliente!,
            nube: _nube!,
            cuenta: _cuenta!,
            password: password,
            palabra: palabra,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- otros

  Future<void> _olvide() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Olvidaste tu contraseña?'),
        content: const Text(
            'Se borrará la cuenta de la app (en todos tus dispositivos) y podrás '
            'crear otra. Tus contactos no se tocan, pero para ver los datos ya '
            'cifrados tendrás que poner la MISMA llave de acceso en la cuenta nueva.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Borrar cuenta')),
        ],
      ),
    );
    if (ok != true) return;
    _cargando('Borrando cuenta…');
    await _nube!.borrar();
    await AlmacenSeguro.olvidarContrasenas();
    _pass.clear();
    _pass2.clear();
    _recordar = false;
    _usarHuella = false;
    _cuenta = null;
    setState(() => _fase = _Fase.crear);
  }

  Future<void> _otraCuentaGoogle() async {
    await _auth.cerrarSesion();
    setState(() {
      _fase = _Fase.google;
      _error = null;
    });
  }

  // ------------------------------------------------------------------ vista

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.lock_person, size: 72, color: tema.colorScheme.primary),
                const SizedBox(height: 12),
                Text('Contactos Seguros',
                    textAlign: TextAlign.center,
                    style: tema.textTheme.headlineSmall),
                const SizedBox(height: 24),
                ..._contenido(tema),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: tema.colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _contenido(ThemeData tema) {
    switch (_fase) {
      case _Fase.cargando:
        return [
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 16),
          Text(_mensajeCarga, textAlign: TextAlign.center),
        ];
      case _Fase.google:
        return [
          const Text(
            'Inicia sesión con tu cuenta de Google. Ahí se guardan tus '
            'contactos y tu cuenta de la app, para usarla en el teléfono y en '
            'Windows.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _conGoogle,
            icon: const Icon(Icons.login),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Iniciar sesión con Google'),
            ),
          ),
        ];
      case _Fase.crear:
        return [
          const Text(
            'Crea tu usuario y contraseña de la app. Servirán en todos tus '
            'dispositivos con esta cuenta de Google.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          _campoUsuario(),
          const SizedBox(height: 12),
          _campoPass(_pass, 'Contraseña'),
          const SizedBox(height: 12),
          _campoPass(_pass2, 'Confirmar contraseña'),
          const SizedBox(height: 12),
          ..._opciones(),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _crear,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Crear cuenta'),
            ),
          ),
          TextButton(
              onPressed: _otraCuentaGoogle,
              child: const Text('Usar otra cuenta de Google')),
        ];
      case _Fase.entrar:
        return [
          const Text('Inicia sesión para abrir la app',
              textAlign: TextAlign.center),
          const SizedBox(height: 20),
          _campoUsuario(),
          const SizedBox(height: 12),
          _campoPass(_pass, 'Contraseña', alEnviar: _entrar),
          ..._opciones(),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _entrar,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Entrar'),
            ),
          ),
          if (_android && _huellaDisponible && _usarHuella) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _entrarConHuella,
              icon: const Icon(Icons.fingerprint),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Entrar con huella'),
              ),
            ),
          ],
          TextButton(
              onPressed: _olvide,
              child: const Text('¿Olvidaste tu contraseña?')),
          TextButton(
              onPressed: _otraCuentaGoogle,
              child: const Text('Usar otra cuenta de Google')),
        ];
    }
  }

  List<Widget> _opciones() => [
        const SizedBox(height: 4),
        CheckboxListTile(
          value: _recordar,
          onChanged: (v) => setState(() => _recordar = v ?? false),
          title: const Text('Recordar contraseña'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        if (_android && _huellaDisponible)
          CheckboxListTile(
            value: _usarHuella,
            onChanged: (v) => setState(() => _usarHuella = v ?? false),
            title: const Text('Entrar con huella digital'),
            secondary: const Icon(Icons.fingerprint),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
      ];

  Widget _campoUsuario() => TextField(
        controller: _usuario,
        decoration: const InputDecoration(
          labelText: 'Usuario',
          prefixIcon: Icon(Icons.person),
          border: OutlineInputBorder(),
        ),
        textInputAction: TextInputAction.next,
      );

  Widget _campoPass(TextEditingController c, String etiqueta,
          {VoidCallback? alEnviar}) =>
      TextField(
        controller: c,
        obscureText: !_verPass,
        decoration: InputDecoration(
          labelText: etiqueta,
          prefixIcon: const Icon(Icons.password),
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            icon: Icon(_verPass ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _verPass = !_verPass),
          ),
        ),
        onSubmitted: alEnviar == null ? null : (_) => alEnviar(),
      );
}
```

## lib/screens/home_screen.dart

Lista de contactos, menú, cifrado en Gmail, llave de acceso e indicador.

```dart
import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../models/sesion.dart';
import '../services/aes_crypto.dart';
import '../services/contacts_service.dart';
import '../services/cuenta_nube.dart';
import 'contacto_form_screen.dart';
import 'detalle_screen.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  final Sesion sesion;
  const HomeScreen({super.key, required this.sesion});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ContactsService _servicio;
  AesCrypto? _aes; // llave derivada de la palabra clave (null = sin configurar)

  bool _cargando = true;
  String? _progreso;
  String? _error;

  List<Contacto> _contactos = []; // todos los contactos
  List<Etiqueta> _etiquetas = [];
  String? _etiquetaSeleccionada; // null = todas
  String _busqueda = '';

  Sesion get _s => widget.sesion;

  @override
  void initState() {
    super.initState();
    _servicio = ContactsService(_s.cliente);
    if (_s.palabra != null) _aes = AesCrypto.desdeFrase(_s.palabra!);
    _recargar();
  }

  Future<void> _recargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await Future.wait([
        _servicio.obtenerContactos(),
        _servicio.obtenerEtiquetas(),
      ]);
      setState(() {
        _contactos = r[0] as List<Contacto>;
        _etiquetas = r[1] as List<Etiqueta>;
      });
    } catch (e) {
      setState(() => _error = 'No se pudieron cargar los contactos: $e');
    } finally {
      setState(() => _cargando = false);
    }
  }

  void _irAlAcceso() {
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  Future<void> _cerrarSesionGoogle() async {
    await _s.auth.cerrarSesion();
    _irAlAcceso();
  }

  /// Contactos cuyos datos cifrados no abre la palabra clave actual.
  int get _conOtraPalabra => _aes == null
      ? 0
      : _contactos
          .where((c) =>
              c.datos.any((d) => d.estaCifrado && d.descifrar(_aes!) == null))
          .length;

  /// Devuelve la llave; si aún no hay palabra clave, la pide (como la primera
  /// vez), comprueba que abra lo ya cifrado y la guarda en la cuenta.
  Future<AesCrypto?> _obtenerLlave() async {
    if (_aes != null) return _aes;
    final palabra = (await _pedirTexto(
      'Llave de acceso',
      'Llave de acceso',
      'Con esta llave se cifran y descifran tus datos (AES de 128 bits). '
          'Se guarda en tu cuenta para todos tus dispositivos.',
    ))
        ?.trim();
    if (palabra == null || palabra.isEmpty) return null;
    final aes = AesCrypto.desdeFrase(palabra);
    final cifrados =
        _contactos.expand((c) => c.datos).where((d) => d.estaCifrado);
    if (cifrados.isNotEmpty && !cifrados.any((d) => d.descifrar(aes) != null)) {
      _mensaje('Esa llave de acceso no descifra los datos que ya están cifrados en '
          'Gmail. Escribe la que usaste antes.');
      return null;
    }
    try {
      final cuenta = CuentaApp.conPalabra(_s.cuenta, _s.password, palabra);
      await _s.nube.guardar(cuenta);
      _s.cuenta = cuenta;
    } catch (e) {
      _mensaje('No se pudo guardar la llave de acceso en tu cuenta: $e');
    }
    _s.palabra = palabra;
    setState(() => _aes = aes);
    return aes;
  }

  // ---------------------------------------------------------- palabra clave

  Future<void> _verPalabraClave() async {
    final aes = await _obtenerLlave();
    if (aes == null || !mounted) return;
    final tema = Theme.of(context);
    Widget campo(String titulo, String valor) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, style: tema.textTheme.labelMedium),
              const SizedBox(height: 4),
              SelectableText(valor,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
            ],
          ),
        );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Llave de acceso'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              campo('Llave de acceso', _s.palabra ?? ''),
              campo('Llave privada AES-128 (hex, 128 bits)', aes.llaveHex),
              Text(
                'La llave AES se genera a partir de tu llave de acceso con PBKDF2-HMAC-SHA256 '
                '(10 000 iteraciones). No está escrita en el código: la llave de acceso '
                'se guarda en la carpeta oculta de la app en tu Google Drive, '
                'cifrada con tu contraseña, y sirve en todos tus dispositivos.',
                style: tema.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      ),
    );
  }

  Future<String?> _pedirTexto(String titulo, String etiqueta, String ayuda) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(ayuda),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(labelText: etiqueta),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Aceptar')),
        ],
      ),
    );
  }

  /// Cambia la palabra clave: vuelve a cifrar en Gmail todo lo que estaba
  /// cifrado con la palabra anterior y guarda la nueva en la cuenta.
  Future<void> _cambiarPalabra() async {
    if (_aes == null) {
      await _obtenerLlave();
      return;
    }
    final nueva = (await _pedirTexto(
      'Cambiar llave de acceso',
      'Nueva llave de acceso',
      'Llave actual: ${_s.palabra}\n\nLos datos ya cifrados en Gmail se '
          'volverán a cifrar con la nueva llave.',
    ))
        ?.trim();
    if (nueva == null || nueva.isEmpty || nueva == _s.palabra) return;

    final viejo = _aes!;
    final nuevoAes = AesCrypto.desdeFrase(nueva);
    final cifrados =
        _contactos.where((c) => c.datos.any((d) => d.estaCifrado)).toList();

    var fallos = 0;
    if (cifrados.isNotEmpty) {
      fallos = await _procesar(
        cifrados,
        (c) => Contacto.transformarNotas(
          c.notas,
          (v) => v.startsWith(prefijoCifrado)
              ? '$prefijoCifrado${nuevoAes.cifrar(viejo.descifrar(v.substring(prefijoCifrado.length)))}'
              : v,
        ),
        'Volviendo a cifrar',
      );
    }

    try {
      final cuenta = CuentaApp.conPalabra(_s.cuenta, _s.password, nueva);
      await _s.nube.guardar(cuenta);
      _s.cuenta = cuenta;
      _s.palabra = nueva;
      setState(() => _aes = nuevoAes);
      _mensaje(fallos == 0
          ? 'Llave de acceso cambiada'
          : 'Llave cambiada; $fallos contacto(s) estaban cifrados con otra '
              'llave y no se pudieron volver a cifrar');
    } catch (e) {
      _mensaje('No se pudo guardar la llave nueva: $e');
    }
  }

  // ------------------------------------------------- indicador de cifrado

  /// Cambia el indicador que marca los datos a cifrar (por defecto "**").
  Future<void> _cambiarMarcador() async {
    final ctrl = TextEditingController(text: Marcador.actual);
    String? error;
    final nuevo = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Indicador de cifrado'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Las líneas de las notas que lleven este indicador se '
                  'cifran. Ahora es: ${Marcador.actual}\n\n'
                  'Ejemplo con "##": user##[Daniel]'),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 18),
                decoration: InputDecoration(
                  labelText: 'Nuevo indicador',
                  errorText: error,
                ),
                onChanged: (_) => setD(() => error = null),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => setD(() => ctrl.text = Marcador.porDefecto),
                child: const Text('Usar **')),
            FilledButton(
              onPressed: () {
                final v = ctrl.text.trim();
                final e = Marcador.validar(v);
                if (e != null) {
                  setD(() => error = e);
                } else {
                  Navigator.pop(ctx, v);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (nuevo == null || nuevo == Marcador.actual) return;

    final viejo = Marcador.actual;
    final conDatos = _contactos.where((c) => c.tieneDatosProtegidos).toList();
    var actualizarNotas = false;
    if (conDatos.isNotEmpty) {
      actualizarNotas = await _confirmar(
        'Actualizar tus contactos',
        '${conDatos.length} contacto(s) usan "$viejo" en sus notas. ¿Cambiarlo '
            'por "$nuevo" en Gmail? Si no, esos datos dejarán de reconocerse '
            'hasta que vuelvas a usar "$viejo".',
      );
    }

    var fallos = 0;
    if (actualizarNotas) {
      fallos = await _procesar(
        conDatos,
        (c) => Contacto.cambiarMarcador(c.notas, viejo, nuevo),
        'Cambiando indicador',
      );
    }

    try {
      final cuenta = CuentaApp.conMarcador(_s.cuenta, nuevo);
      await _s.nube.guardar(cuenta);
      _s.cuenta = cuenta;
    } catch (e) {
      _mensaje('No se pudo guardar el indicador en tu cuenta: $e');
      return;
    }
    Marcador.usar(nuevo);
    await _recargar();
    _mensaje(fallos == 0
        ? 'Indicador cambiado a "$nuevo"'
        : 'Indicador cambiado; $fallos contacto(s) no se pudieron actualizar');
  }

  // ------------------------------------------- cifrar / descifrar en Gmail

  Future<void> _cifrarEnGoogle() async {
    final pendientes =
        _contactos.where((c) => c.tieneDatosProtegidos && !c.todoCifrado).toList();
    if (pendientes.isEmpty) {
      _mensaje('Todos los contactos ya están cifrados en Gmail');
      return;
    }
    final aes = await _obtenerLlave();
    if (aes == null) return;
    if (!await _confirmar(
        'Cifrar en Gmail',
        'Se cifrarán los datos ${Marcador.actual} de ${pendientes.length} contacto(s) en tu '
            'cuenta de Google. En Gmail solo se verá el texto cifrado.')) {
      return;
    }
    final f = await _procesar(pendientes, (c) => c.notasCifradas(aes), 'Cifrando');
    _mensaje(f == 0 ? 'Datos cifrados en Gmail' : '$f contacto(s) fallaron');
  }

  Future<void> _descifrarEnGoogle() async {
    final cifrados =
        _contactos.where((c) => c.datos.any((d) => d.estaCifrado)).toList();
    if (cifrados.isEmpty) {
      _mensaje('No hay datos cifrados en Gmail');
      return;
    }
    final aes = await _obtenerLlave();
    if (aes == null) return;
    if (!await _confirmar(
        'Quitar cifrado en Gmail',
        'Los datos ${Marcador.actual} de ${cifrados.length} contacto(s) volverán a verse en '
            'texto plano en tu cuenta de Google.')) {
      return;
    }
    final f =
        await _procesar(cifrados, (c) => c.notasDescifradas(aes), 'Descifrando');
    _mensaje(f == 0 ? 'Cifrado quitado en Gmail' : '$f contacto(s) fallaron');
  }

  /// Actualiza las notas de cada contacto; devuelve cuántos fallaron.
  Future<int> _procesar(List<Contacto> lista,
      String Function(Contacto) nuevasNotas, String accion) async {
    var fallos = 0;
    setState(() => _cargando = true);
    for (var i = 0; i < lista.length; i++) {
      final c = lista[i];
      setState(() => _progreso = '$accion ${i + 1} de ${lista.length}: ${c.nombre}');
      try {
        final actualizado = await _servicio.actualizarNotas(c, nuevasNotas(c));
        final idx = _contactos.indexWhere((x) => x.resourceName == c.resourceName);
        if (idx >= 0) _contactos[idx] = actualizado;
      } catch (_) {
        fallos++;
      }
    }
    setState(() {
      _cargando = false;
      _progreso = null;
    });
    return fallos;
  }

  // --------------------------------------------------------------- contactos

  Future<void> _abrirFormulario([Contacto? c]) async {
    final aes = await _obtenerLlave();
    if (aes == null || !mounted) return;
    final guardado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ContactoFormScreen(
          contacto: c,
          etiquetas: _etiquetas,
          aes: aes,
          servicio: _servicio,
        ),
      ),
    );
    if (guardado == true) {
      _mensaje(c == null ? 'Contacto creado' : 'Contacto actualizado');
      await _recargar();
    }
  }

  Future<void> _abrirDetalle(Contacto c) async {
    final r = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => DetalleScreen(
          contacto: c,
          nombresEtiquetas: _etiquetas
              .where((e) => c.grupos.contains(e.resourceName))
              .map((e) => e.nombre)
              .toList(),
          obtenerLlave: _obtenerLlave,
        ),
      ),
    );
    if (r == 'editar') await _abrirFormulario(c);
  }

  // ------------------------------------------------------------------ utils

  Future<bool> _confirmar(String titulo, String texto) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continuar')),
        ],
      ),
    );
    return r ?? false;
  }

  void _mensaje(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  List<Contacto> get _filtrados {
    final q = _busqueda.toLowerCase();
    return _contactos.where((c) {
      if (_etiquetaSeleccionada != null &&
          !c.grupos.contains(_etiquetaSeleccionada)) {
        return false;
      }
      if (q.isNotEmpty && !c.nombre.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  // ------------------------------------------------------------------ vista

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contactos Seguros'),
        actions: [
          IconButton(
            tooltip: 'Recargar',
            icon: const Icon(Icons.refresh),
            onPressed: _cargando ? null : _recargar,
          ),
          PopupMenuButton<String>(
            enabled: !_cargando,
            onSelected: (v) {
              switch (v) {
                case 'cifrar':
                  _cifrarEnGoogle();
                case 'descifrar':
                  _descifrarEnGoogle();
                case 'ver':
                  _verPalabraClave();
                case 'llave':
                  _cambiarPalabra();
                case 'marcador':
                  _cambiarMarcador();
                case 'bloquear':
                  _irAlAcceso();
                case 'salir':
                  _cerrarSesionGoogle();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                  value: 'cifrar',
                  child: ListTile(
                      leading: Icon(Icons.enhanced_encryption),
                      title: Text('Cifrar en Gmail'))),
              PopupMenuItem(
                  value: 'descifrar',
                  child: ListTile(
                      leading: Icon(Icons.no_encryption),
                      title: Text('Quitar cifrado en Gmail'))),
              PopupMenuItem(
                  value: 'ver',
                  child: ListTile(
                      leading: Icon(Icons.visibility),
                      title: Text('Ver llave de acceso'))),
              PopupMenuItem(
                  value: 'llave',
                  child: ListTile(
                      leading: Icon(Icons.key),
                      title: Text('Cambiar llave de acceso'))),
              PopupMenuItem(
                  value: 'marcador',
                  child: ListTile(
                      leading: Icon(Icons.tag),
                      title: Text('Cambiar indicador de cifrado'))),
              PopupMenuItem(
                  value: 'bloquear',
                  child: ListTile(
                      leading: Icon(Icons.lock_person),
                      title: Text('Bloquear app'))),
              PopupMenuItem(
                  value: 'salir',
                  child: ListTile(
                      leading: Icon(Icons.logout),
                      title: Text('Cerrar sesión de Google'))),
            ],
          ),
        ],
      ),
      floatingActionButton: _cargando
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _abrirFormulario(),
              icon: const Icon(Icons.person_add),
              label: const Text('Nuevo contacto'),
            ),
      body: _cuerpo(),
    );
  }

  Widget _cuerpo() {
    final tema = Theme.of(context);
    if (_cargando && _progreso == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: tema.colorScheme.error)),
            const SizedBox(height: 12),
            FilledButton(onPressed: _recargar, child: const Text('Reintentar')),
          ]),
        ),
      );
    }

    final lista = _filtrados;
    final sinCifrar =
        _contactos.where((c) => c.tieneDatosProtegidos && !c.todoCifrado).length;
    final otraPalabra = _conOtraPalabra;
    return Column(
      children: [
        if (_progreso != null) ...[
          const LinearProgressIndicator(),
          Padding(padding: const EdgeInsets.all(8), child: Text(_progreso!)),
        ],
        if (sinCifrar > 0 && _progreso == null)
          MaterialBanner(
            content: Text(
                '$sinCifrar contacto(s) tienen datos ${Marcador.actual} sin cifrar en Gmail.'),
            leading: const Icon(Icons.warning_amber),
            actions: [
              TextButton(
                onPressed: _cargando ? null : _cifrarEnGoogle,
                child: const Text('Cifrar ahora'),
              ),
            ],
          ),
        if (otraPalabra > 0 && _progreso == null)
          MaterialBanner(
            content: Text('$otraPalabra contacto(s) están cifrados con otra '
                'llave de acceso y no se pueden descifrar con la actual.'),
            leading: Icon(Icons.key_off, color: tema.colorScheme.error),
            actions: [
              TextButton(
                onPressed: _verPalabraClave,
                child: const Text('Ver llave'),
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar contacto',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _busqueda = v),
                ),
              ),
              const SizedBox(width: 12),
              DropdownButton<String?>(
                value: _etiquetaSeleccionada,
                hint: const Text('Etiqueta'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Todos')),
                  for (final e in _etiquetas)
                    DropdownMenuItem(value: e.resourceName, child: Text(e.nombre)),
                ],
                onChanged: (v) => setState(() => _etiquetaSeleccionada = v),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Contactos (${lista.length})',
                style: tema.textTheme.labelLarge),
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(child: Text('No hay contactos'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: lista.length,
                  itemBuilder: (_, i) {
                    final c = lista[i];
                    final sub = c.correos.isNotEmpty
                        ? c.correos.first
                        : (c.telefonos.isNotEmpty ? c.telefonos.first : null);
                    return ListTile(
                      leading: avatarContacto(context, c, 22),
                      title: Text(c.nombre),
                      subtitle: sub == null ? null : Text(sub),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (c.tieneDatosProtegidos)
                            Icon(Icons.lock,
                                color: c.todoCifrado
                                    ? Colors.green
                                    : Colors.orange),
                          IconButton(
                            tooltip: 'Editar',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _abrirFormulario(c),
                          ),
                        ],
                      ),
                      onTap: () => _abrirDetalle(c),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
```

## lib/screens/detalle_screen.dart

Detalle del contacto con datos cifrados.

```dart
import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../services/aes_crypto.dart';

/// Detalle de un contacto. Las líneas con "**" se muestran cifradas y solo se
/// descifran (aquí, en la app) con la palabra clave.
class DetalleScreen extends StatefulWidget {
  final Contacto contacto;
  final List<String> nombresEtiquetas;
  final Future<AesCrypto?> Function() obtenerLlave;

  const DetalleScreen({
    super.key,
    required this.contacto,
    required this.nombresEtiquetas,
    required this.obtenerLlave,
  });

  @override
  State<DetalleScreen> createState() => _DetalleScreenState();
}

class _DetalleScreenState extends State<DetalleScreen> {
  AesCrypto? _aes;
  bool _descifrado = false;

  Future<void> _alternar() async {
    if (!_descifrado) {
      final aes = await widget.obtenerLlave();
      if (aes == null) return;
      _aes = aes;
    }
    setState(() => _descifrado = !_descifrado);
  }

  /// Texto a mostrar para un dato protegido.
  /// Vista cifrada: el texto cifrado guardado en Gmail; si aún no se ha
  /// cifrado en Gmail, se oculta igual con asteriscos.
  (String, Color?) _texto(DatoProtegido d, ThemeData tema) {
    if (_descifrado && _aes != null) {
      final plano = d.descifrar(_aes!);
      return plano == null
          ? (d.formatear('⚠ llave de acceso incorrecta'), tema.colorScheme.error)
          : (d.formatear(plano), null);
    }
    if (d.estaCifrado) return (d.formatear(d.valor), tema.colorScheme.tertiary);
    return (d.formatear('•' * 8), Colors.orange);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contacto;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Editar contacto',
            icon: const Icon(Icons.edit),
            onPressed: () => Navigator.pop(context, 'editar'),
          ),
        ],
      ),
      floatingActionButton: c.tieneDatosProtegidos
          ? FloatingActionButton.extended(
              onPressed: _alternar,
              icon: Icon(_descifrado ? Icons.lock : Icons.lock_open),
              label: Text(_descifrado ? 'Cifrar' : 'Descifrar'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
        children: [
          Row(
            children: [
              _Avatar(c, radio: 36),
              const SizedBox(width: 16),
              Expanded(
                  child: Text(c.nombre, style: tema.textTheme.headlineSmall)),
            ],
          ),
          if (widget.nombresEtiquetas.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              for (final n in widget.nombresEtiquetas)
                Chip(label: Text(n), visualDensity: VisualDensity.compact),
            ]),
          ],
          const SizedBox(height: 24),
          Text('Datos de contacto', style: tema.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final e in c.correos) _fila(Icons.mail_outline, e),
          for (final t in c.telefonos) _fila(Icons.phone_outlined, t),
          if (c.correos.isEmpty && c.telefonos.isEmpty)
            Text('Sin datos de contacto', style: tema.textTheme.bodySmall),
          const SizedBox(height: 24),
          Text('Información', style: tema.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (c.lineas.isEmpty)
            Text('Sin notas', style: tema.textTheme.bodySmall)
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.sticky_note_2_outlined, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final l in c.lineas)
                        if (l.dato != null)
                          Builder(builder: (_) {
                            final (t, color) = _texto(l.dato!, tema);
                            return SelectableText(t,
                                style: TextStyle(
                                    fontFamily: 'monospace', color: color));
                          })
                        else
                          SelectableText(l.texto!),
                    ],
                  ),
                ),
              ],
            ),
          if (c.tieneDatosProtegidos && !c.todoCifrado) ...[
            const SizedBox(height: 16),
            Text(
              'Aviso: en Gmail estos datos todavía están sin cifrar. '
              'Usa "Cifrar en Gmail" en la pantalla principal.',
              style: TextStyle(color: Colors.orange.shade300),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fila(IconData icono, String texto) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icono, size: 20),
          const SizedBox(width: 12),
          Expanded(child: SelectableText(texto)),
        ]),
      );
}

class _Avatar extends StatelessWidget {
  final Contacto c;
  final double radio;
  const _Avatar(this.c, {this.radio = 20});

  @override
  Widget build(BuildContext context) => avatarContacto(context, c, radio);
}

Widget avatarContacto(BuildContext context, Contacto c, double radio) {
  const colores = [
    Color(0xFFE91E63), Color(0xFF3F51B5), Color(0xFF009688),
    Color(0xFFFF5722), Color(0xFF2E7D32), Color(0xFF8E24AA),
  ];
  if (c.fotoUrl != null) {
    return CircleAvatar(radius: radio, backgroundImage: NetworkImage(c.fotoUrl!));
  }
  final letra = c.nombre.isNotEmpty ? c.nombre.characters.first.toUpperCase() : '?';
  return CircleAvatar(
    radius: radio,
    backgroundColor: colores[c.nombre.hashCode.abs() % colores.length],
    child: Text(letra,
        style: TextStyle(color: Colors.white, fontSize: radio * 0.9)),
  );
}
```

## lib/screens/contacto_form_screen.dart

Formulario para crear y editar contactos.

```dart
import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../services/aes_crypto.dart';
import '../services/contacts_service.dart';

/// Formulario para crear o modificar un contacto de Google.
/// Las notas se muestran descifradas; al guardar, todo lo que vaya con "**"
/// se cifra con AES-128 antes de mandarlo a Google.
class ContactoFormScreen extends StatefulWidget {
  final Contacto? contacto; // null = contacto nuevo
  final List<Etiqueta> etiquetas;
  final AesCrypto aes;
  final ContactsService servicio;

  const ContactoFormScreen({
    super.key,
    this.contacto,
    required this.etiquetas,
    required this.aes,
    required this.servicio,
  });

  @override
  State<ContactoFormScreen> createState() => _ContactoFormScreenState();
}

class _ContactoFormScreenState extends State<ContactoFormScreen> {
  final _nombre = TextEditingController();
  final _apellido = TextEditingController();
  final _notas = TextEditingController();
  final List<TextEditingController> _telefonos = [];
  final List<TextEditingController> _correos = [];
  final Set<String> _etiquetas = {};
  bool _guardando = false;

  bool get _nuevo => widget.contacto == null;

  @override
  void initState() {
    super.initState();
    final c = widget.contacto;
    if (c != null) {
      _nombre.text = c.nombrePila.isNotEmpty || c.apellido.isNotEmpty
          ? c.nombrePila
          : c.nombre;
      _apellido.text = c.apellido;
      _notas.text = Contacto.descifrarTexto(c.notas, widget.aes);
      for (final t in c.telefonos) {
        _telefonos.add(TextEditingController(text: t));
      }
      for (final e in c.correos) {
        _correos.add(TextEditingController(text: e));
      }
      final ids = widget.etiquetas.map((e) => e.resourceName).toSet();
      _etiquetas.addAll(c.grupos.where(ids.contains));
    }
    if (_telefonos.isEmpty) _telefonos.add(TextEditingController());
    if (_correos.isEmpty) _correos.add(TextEditingController());
  }

  Future<void> _guardar() async {
    final telefonos = [
      for (final t in _telefonos)
        if (t.text.trim().isNotEmpty) t.text.trim()
    ];
    final correos = [
      for (final e in _correos)
        if (e.text.trim().isNotEmpty) e.text.trim()
    ];
    final nombre = _nombre.text.trim(), apellido = _apellido.text.trim();
    if (nombre.isEmpty && apellido.isEmpty && telefonos.isEmpty && correos.isEmpty) {
      _mensaje('Escribe al menos un nombre, teléfono o correo');
      return;
    }

    final datos = DatosContacto(
      nombre: nombre,
      apellido: apellido,
      telefonos: telefonos,
      correos: correos,
      notas: Contacto.cifrarTexto(_notas.text, widget.aes),
      etiquetas: _etiquetas,
    );

    setState(() => _guardando = true);
    try {
      if (_nuevo) {
        await widget.servicio.crearContacto(datos);
      } else {
        await widget.servicio.editarContacto(widget.contacto!, datos,
            widget.etiquetas.map((e) => e.resourceName).toSet());
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _guardando = false);
      _mensaje('No se pudo guardar: $e');
    }
  }

  void _mensaje(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_nuevo ? 'Nuevo contacto' : 'Editar contacto'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _guardando ? null : _guardar,
              child: const Text('Guardar'),
            ),
          ),
        ],
      ),
      body: _guardando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _nombre,
                  decoration: const InputDecoration(
                      labelText: 'Nombre',
                      prefixIcon: Icon(Icons.person),
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _apellido,
                  decoration: const InputDecoration(
                      labelText: 'Apellido',
                      prefixIcon: Icon(Icons.person_outline),
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 20),
                _lista('Teléfonos', _telefonos, Icons.phone,
                    TextInputType.phone),
                const SizedBox(height: 12),
                _lista('Correos', _correos, Icons.mail,
                    TextInputType.emailAddress),
                if (widget.etiquetas.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Etiquetas', style: tema.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final e in widget.etiquetas)
                        FilterChip(
                          label: Text(e.nombre),
                          selected: _etiquetas.contains(e.resourceName),
                          onSelected: (s) => setState(() => s
                              ? _etiquetas.add(e.resourceName)
                              : _etiquetas.remove(e.resourceName)),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                TextField(
                  controller: _notas,
                  minLines: 4,
                  maxLines: 10,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    labelText: 'Notas',
                    alignLabelWithHint: true,
                    helperText: 'Lo que escribas así: '
                        'user${Marcador.actual}[Daniel] o '
                        'password${Marcador.actual}[12345] se guarda cifrado '
                        'en Gmail.',
                    helperMaxLines: 2,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _lista(String titulo, List<TextEditingController> ctrls,
      IconData icono, TextInputType tipo) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        for (var i = 0; i < ctrls.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ctrls[i],
                    keyboardType: tipo,
                    decoration: InputDecoration(
                        prefixIcon: Icon(icono),
                        isDense: true,
                        border: const OutlineInputBorder()),
                  ),
                ),
                IconButton(
                  tooltip: 'Quitar',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() {
                    if (ctrls.length > 1) {
                      ctrls.removeAt(i);
                    } else {
                      ctrls[i].clear();
                    }
                  }),
                ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () => setState(() => ctrls.add(TextEditingController())),
          icon: const Icon(Icons.add),
          label: Text('Agregar ${titulo.toLowerCase().substring(0, titulo.length - 1)}'),
        ),
      ],
    );
  }
}
```

## pubspec.yaml

Dependencias.

```yaml
name: contactos_seguros
description: Lee contactos de Google y cifra con AES-128 las notas que empiezan con "**".
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.3.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  # Inicio de sesión en Android (API v6, estable)
  google_sign_in: ^6.2.1
  extension_google_sign_in_as_googleapis_auth: ^2.0.12
  # Inicio de sesión en Windows (OAuth con navegador)
  googleapis_auth: ^1.6.0
  url_launcher: ^6.3.0
  # Google People API (contactos y etiquetas)
  googleapis: ^13.2.0
  http: ^1.2.0
  # AES-128 y PBKDF2
  pointycastle: ^3.9.1
  # Almacenamiento seguro (Android Keystore / Windows DPAPI)
  flutter_secure_storage: ^9.2.4
  # Huella digital en Android
  local_auth: ^2.3.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0

flutter:
  uses-material-design: true
```

## .github/workflows/build.yml

Compilación en GitHub Actions.

```yaml
name: Compilar Android y Windows

on:
  push:
    branches: [main]
  workflow_dispatch:

permissions:
  contents: write

jobs:
  android:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v5
        with:
          distribution: temurin
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true
      - name: Crear carpetas de plataforma
        run: flutter create --platforms=android --org com.danielenciso --project-name contactos_seguros .
      - name: Permiso de internet
        run: python3 ci/prepare.py
      - name: Llave de firma fija (SHA-1 registrado en Google Cloud)
        run: |
          mkdir -p ~/.android
          cp ci/debug.keystore ~/.android/debug.keystore
      - run: flutter pub get
      - name: Compilar APK
        shell: bash
        run: |
          set +e
          flutter build apk --release 2>&1 | tee build.log
          code=${PIPESTATUS[0]}
          if [ $code -ne 0 ]; then
            { grep -E "^(lib/|e: |ERROR|Error:|.*: Error:|.*error:)" build.log; grep -iE "failed to install|license|not found|could not|sdkmanager|ndk|platforms;|build-tools" build.log; grep -A4 "What went wrong" build.log; } | grep -v Unzipping | awk '!seen[$0]++' | head -n 9 | while IFS= read -r l; do echo "::error::${l//%/%25}"; done
          fi
          exit $code
      - run: cp build/app/outputs/flutter-apk/app-release.apk ContactosSeguros.apk
      - uses: actions/upload-artifact@v4
        with:
          name: ContactosSeguros-android
          path: ContactosSeguros.apk

  windows:
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true
      - name: Crear carpetas de plataforma
        run: flutter create --platforms=windows --org com.danielenciso --project-name contactos_seguros .
      - name: Ajustes de Windows
        run: python ci/prepare_windows.py
      - run: flutter pub get
      - name: Compilar
        env:
          WINDOWS_CLIENT_SECRET: ${{ secrets.WINDOWS_CLIENT_SECRET }}
        shell: pwsh
        run: |
          flutter build windows --release --dart-define=WINDOWS_CLIENT_SECRET="$env:WINDOWS_CLIENT_SECRET" *>&1 | Tee-Object -FilePath build.log
          $code = $LASTEXITCODE
          if ($code -ne 0) {
            Select-String -Path build.log -Pattern 'error|Error|failed' | Select-Object -First 9 | ForEach-Object { Write-Output ("::error::" + $_.Line.Replace('%','%25')) }
          }
          exit $code
      - run: Compress-Archive -Path build\windows\x64\runner\Release\* -DestinationPath ContactosSeguros-windows.zip
      - uses: actions/upload-artifact@v4
        with:
          name: ContactosSeguros-windows
          path: ContactosSeguros-windows.zip

  release:
    needs: [android, windows]
    runs-on: ubuntu-latest
    steps:
      - uses: actions/download-artifact@v4
        with:
          merge-multiple: true
      - uses: softprops/action-gh-release@v2
        with:
          tag_name: build-${{ github.run_number }}
          name: Compilación ${{ github.run_number }}
          files: |
            ContactosSeguros.apk
            ContactosSeguros-windows.zip
```

## ci/prepare.py

Ajustes de Android después de flutter create.

```python
"""Ajustes después de `flutter create` (se ejecuta en GitHub Actions)."""
import pathlib

manifest = pathlib.Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text(encoding="utf-8")
for perm in ('<uses-permission android:name="android.permission.INTERNET"/>',
             '<uses-permission android:name="android.permission.USE_BIOMETRIC"/>'):
    if perm not in text:
        i = text.index(">", text.index("<manifest")) + 1
        text = text[:i] + "\n    " + perm + text[i:]
text = text.replace('android:label="contactos_seguros"', 'android:label="Contactos Seguros"')
manifest.write_text(text, encoding="utf-8")
print("AndroidManifest listo")

# La huella digital (local_auth) necesita FlutterFragmentActivity.
for main in pathlib.Path("android/app/src/main").rglob("MainActivity.*"):
    t = main.read_text(encoding="utf-8")
    t = t.replace("io.flutter.embedding.android.FlutterActivity",
                  "io.flutter.embedding.android.FlutterFragmentActivity")
    t = t.replace(": FlutterActivity()", ": FlutterFragmentActivity()")
    t = t.replace("extends FlutterActivity", "extends FlutterFragmentActivity")
    main.write_text(t, encoding="utf-8")
    print("MainActivity listo:", main)

# El lint "vital" de Android se cae analizando google_sign_in_android
# (bug de lint, no del código). Se desactiva solo esa tarea.
kts = pathlib.Path("android/build.gradle.kts")
groovy = pathlib.Path("android/build.gradle")
if kts.exists():
    extra = '''
gradle.taskGraph.whenReady {
    allTasks.filter { it.name.startsWith("lintVital") }.forEach { it.enabled = false }
}
'''
    destino = kts
else:
    extra = '''
gradle.taskGraph.whenReady { graph ->
    graph.allTasks.findAll { it.name.startsWith("lintVital") }.each { it.enabled = false }
}
'''
    destino = groovy
t = destino.read_text(encoding="utf-8")
if "lintVital" not in t:
    destino.write_text(t + extra, encoding="utf-8")
print("lintVital desactivado en", destino)
```

## ci/prepare_windows.py

Ajustes de Windows después de flutter create.

```python
"""Ajustes de Windows después de `flutter create` (GitHub Actions).

El plugin local_auth_windows usa <experimental/coroutine>, que el Visual
Studio más reciente marca como error. Esta definición lo permite.
"""
import pathlib

cmake = pathlib.Path("windows/CMakeLists.txt")
t = cmake.read_text(encoding="utf-8")
linea = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
if linea not in t:
    i = t.index("\n", t.index("project(")) + 1
    t = t[:i] + linea + "\n" + t[i:]
    cmake.write_text(t, encoding="utf-8")
print("CMakeLists de Windows listo")
```
