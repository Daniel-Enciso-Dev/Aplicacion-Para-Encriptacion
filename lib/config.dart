/// Credenciales OAuth de Google Cloud.
///
/// Solo Windows las necesita aquí: crea un ID de cliente de tipo
/// "App de escritorio" en Google Cloud Console y pega sus valores.
/// En Android no se usan (Android identifica la app por paquete + SHA-1).
class Config {
  static const windowsClientId = 'TU_CLIENT_ID.apps.googleusercontent.com';
  static const windowsClientSecret = 'TU_CLIENT_SECRET';
}
