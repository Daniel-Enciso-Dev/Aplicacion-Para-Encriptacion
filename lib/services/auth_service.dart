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
