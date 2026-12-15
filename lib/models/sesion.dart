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
