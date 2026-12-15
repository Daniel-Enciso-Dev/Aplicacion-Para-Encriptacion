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
