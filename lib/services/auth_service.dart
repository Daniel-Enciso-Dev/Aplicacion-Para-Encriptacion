import 'dart:io' show Platform;

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/people/v1.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';

/// Inicia sesión con Google y devuelve un cliente HTTP autenticado.
/// - Android: Google Sign-In nativo.
/// - Windows: abre el navegador y recibe el código en localhost.
/// Pide permiso de lectura y escritura de contactos (para guardar las notas cifradas).
class AuthService {
  static const _scopes = [PeopleServiceApi.contactsScope];

  final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: _scopes);
  http.Client? _cliente;

  Future<http.Client> iniciarSesion() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final cuenta = await _googleSignIn.signIn();
      if (cuenta == null) {
        throw Exception('Inicio de sesión cancelado');
      }
      final cliente = await _googleSignIn.authenticatedClient();
      if (cliente == null) {
        throw Exception('No se obtuvo permiso para leer los contactos');
      }
      _cliente = cliente;
      return cliente;
    }

    // Windows / escritorio
    if (Config.windowsClientId.isEmpty || Config.windowsClientSecret.isEmpty) {
      throw Exception('Falta WINDOWS_CLIENT_ID / WINDOWS_CLIENT_SECRET al '
          'compilar (ver lib/config.dart)');
    }
    final cliente = await clientViaUserConsent(
      ClientId(Config.windowsClientId, Config.windowsClientSecret),
      _scopes,
      (url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
    );
    _cliente = cliente;
    return cliente;
  }

  Future<void> cerrarSesion() async {
    _cliente?.close();
    _cliente = null;
    if (Platform.isAndroid || Platform.isIOS) {
      await _googleSignIn.signOut();
    }
  }
}
