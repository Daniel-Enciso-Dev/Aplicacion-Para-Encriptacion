/// Credenciales OAuth de Google para Windows (cliente "App de escritorio").
///
/// Se pasan al compilar, sin guardarlas en el código:
///   flutter build windows --dart-define=WINDOWS_CLIENT_ID=... --dart-define=WINDOWS_CLIENT_SECRET=...
/// En GitHub Actions salen de los secretos del repositorio con esos mismos nombres.
/// Android no las usa (identifica la app por paquete + SHA-1).
class Config {
  static const windowsClientId = String.fromEnvironment('WINDOWS_CLIENT_ID');
  static const windowsClientSecret =
      String.fromEnvironment('WINDOWS_CLIENT_SECRET');
}
