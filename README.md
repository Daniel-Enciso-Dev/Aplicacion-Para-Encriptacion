# Contactos Seguros

📄 **Documentación completa:** [docs/DOCUMENTACION.md](docs/DOCUMENTACION.md) · Word: [docs/Documentacion Contactos Seguros.docx](docs/Documentacion%20Contactos%20Seguros.docx) · Código: [docs/CODIGO_FUENTE.md](docs/CODIGO_FUENTE.md)

App Flutter para **Windows y Android** que:

1. Inicia sesión con tu cuenta de Google y lee tus contactos (solo lectura, People API).
2. Muestra los contactos cuyas **notas** tienen líneas que empiezan con `**`, por ejemplo:
   ```
   **user[Daniel]
   **password[12345]
   ```
3. Permite filtrar por las **etiquetas** de Google Contactos y buscar por nombre.
4. Tiene un botón **Cifrar AES-128**: muestra esos valores cifrados (`**user[Base64...]`).
   Al tocarlo otra vez los **descifra** y vuelve a mostrar el texto original.

> La app no modifica nada en tu cuenta de Google: el cifrado es solo en pantalla.

## Cifrado

- Algoritmo: **AES-128-CBC**, relleno PKCS7 (`pointycastle`).
- Llave de 128 bits derivada de una frase secreta con **PBKDF2-HMAC-SHA256** (10 000 iteraciones).
- IV aleatorio de 16 bytes por valor; salida = `Base64(IV || texto cifrado)`.
- Código en `lib/services/aes_crypto.dart`.

## Estructura

```
lib/
  main.dart
  config.dart                    # Client ID de Windows
  models/contacto.dart           # Análisis de las líneas "**" de las notas
  services/aes_crypto.dart       # AES-128
  services/auth_service.dart     # Login Google (Android nativo / Windows navegador)
  services/contacts_service.dart # People API: contactos y etiquetas
  screens/home_screen.dart       # Interfaz
```

## Descargar la app ya compilada

Cada push a `main` compila la app en GitHub Actions y publica una **Release** con:
- `ContactosSeguros.apk` → instálalo en Android.
- `ContactosSeguros-windows.zip` → descomprime y ejecuta `contactos_seguros.exe`.

Configuración ya hecha en Google Cloud (proyecto *Contactos Seguros*): People API activada,
pantalla de consentimiento en modo prueba, cliente Android (paquete
`com.danielenciso.contactos_seguros` + SHA-1 de `ci/debug.keystore`) y cliente de escritorio
para Windows. El *client secret* de Windows está en el secreto `WINDOWS_CLIENT_SECRET` del repositorio.

## Puesta en marcha (compilar en tu PC)

### 1. Crear las carpetas de plataforma
En la carpeta del proyecto:
```bash
flutter create --platforms=android,windows --org com.danielenciso .
flutter pub get
```

### 2. Google Cloud Console
1. Crea un proyecto y **habilita "Google People API"**.
2. Configura la **pantalla de consentimiento OAuth** (tipo Externo) y agrega tu correo como **usuario de prueba**.
3. Crea las credenciales (*Credenciales → Crear ID de cliente OAuth*):
   - **Android**: paquete `com.danielenciso.contactos_seguros` y la huella **SHA-1** de tu llave de depuración:
     ```bash
     cd android && ./gradlew signingReport
     ```
   - **App de escritorio** (para Windows): copia el *Client ID* y *Client secret* en `lib/config.dart`.

### 3. Android
Agrega el permiso de internet en `android/app/src/main/AndroidManifest.xml`, antes de `<application>`:
```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

### 4. Ejecutar
```bash
flutter run -d windows
flutter run -d <id-de-tu-android>
flutter build apk --release
```

## Uso
1. **Iniciar sesión con Google** → acepta el permiso de ver contactos.
2. Elige una etiqueta (opcional) o busca por nombre.
3. Toca **Cifrar AES-128** → escribe una frase secreta → los datos `**` se ven cifrados.
4. Toca **Descifrar** → se muestran sin cifrar.
