# Contactos Seguros: documentación de la app

Dec 15, 2026 · @Daniel

## Resumen

Contactos Seguros es una app para **Windows y Android** que lee y edita los contactos de una cuenta de Google y cifra con **AES de 128 bits** los datos de las notas marcados con un indicador (por defecto dos asteriscos), por ejemplo `user**[Daniel]` y `password**[12345]`.

- Se entra con la cuenta de Google y luego con el usuario y la contraseña de la app; en Android también con la huella digital. La misma cuenta sirve en el teléfono y en Windows.
- En Gmail los datos quedan guardados cifrados: `password**[AES:q8Zk0…==]`.
- Solo dentro de la app, con la **llave de acceso** del usuario, se ven descifrados.
- La app lista todos los contactos, permite crearlos y editarlos, y en el detalle muestra cifrada la parte marcada hasta tocar **Descifrar**.
- La llave de acceso y el indicador de cifrado se guardan en la cuenta del usuario (carpeta oculta de la app en Google Drive), cifrados con su contraseña.

## Plan de la solución

La solución usa un solo código en Flutter para las dos plataformas, la Google People API para leer y escribir los contactos, y GitHub Actions para compilar sin instalar nada en la PC.

### Requerimientos

- Funcionar en Windows y Android.
- Leer los contactos de la cuenta de Gmail, filtrarlos por etiqueta, crearlos y modificarlos.
- Detectar en las notas las líneas con el indicador (`**` por defecto, configurable) y cifrar lo que va entre corchetes con AES de 128 bits.
- Que en Gmail el dato se vea cifrado y solo en la app se vea descifrado.
- Una llave de acceso privada, elegida por el usuario, visible al escribirla, que no esté fija en el código y que no se pierda.
- Poder cambiar la llave de acceso sin perder los datos ya cifrados.
- Mostrar todos los contactos y, en el detalle, la parte marcada cifrada.
- Una pantalla de acceso con usuario y contraseña propios de la app, opción de recordar la contraseña y huella digital en el teléfono.
- Que la cuenta creada en un dispositivo sirva en el otro.

### Decisiones técnicas

| Necesidad | Decisión | Motivo |
| --- | --- | --- |
| Windows + Android | Flutter (Dart) | Un solo código para las dos plataformas |
| Contactos y etiquetas | Google People API | API oficial de Google Contactos: leer, crear y actualizar |
| Inicio de sesión con Google | Google Sign-In en Android; navegador + localhost en Windows, con la sesión guardada | Google Sign-In no existe para Windows |
| Cuenta compartida entre dispositivos | Archivo en la carpeta oculta de la app en Google Drive (appDataFolder) | Va ligada a la cuenta de Google; solo esta app la ve |
| Cifrado | AES-128-CBC + PKCS7, llave con PBKDF2-HMAC-SHA256 | AES-128 pedido; PBKDF2 convierte la llave de acceso en una llave de 128 bits |
| Contraseña de la app | Hash PBKDF2 con sal aleatoria; la llave de acceso, cifrada con la contraseña | Ni la contraseña ni la llave se guardan en claro en Drive |
| Recordar contraseña y huella | `flutter_secure_storage` + `local_auth` | Android Keystore / cifrado de Windows; huellas del teléfono |
| Compilación | GitHub Actions + Releases | La PC no tenía Flutter ni Android SDK |

### Pasos realizados

1. Programar la app en Flutter: modelo de contacto, servicio de People API, cifrado AES y pantallas.
2. Subir el proyecto al repositorio de GitHub.
3. Crear el proyecto "Contactos Seguros" en Google Cloud, activar la People API y configurar la pantalla de consentimiento en modo prueba con dos usuarios de prueba.
4. Crear los clientes OAuth: Android (paquete + SHA-1) y App de escritorio (Windows).
5. Configurar GitHub Actions para compilar el APK y el ejecutable de Windows y publicarlos en una Release.
6. Corregir la compilación de Android: la llave de firma no se subía por el `.gitignore` y el lint de Android fallaba con el plugin de Google Sign-In.
7. Agregar el guardado cifrado en Gmail, la lista de todos los contactos con pantalla de detalle, el formato `user**[valor]` y la opción de ver la llave.
8. Instalar la versión de Windows en `Documentos\ContactosSeguros`.
9. Agregar la pantalla de acceso con usuario y contraseña, "Recordar contraseña" y "Bloquear app".
10. Activar la API de Google Drive y mover la cuenta a la carpeta oculta de la app, para usarla en el teléfono y en Windows.
11. Agregar la huella digital en Android, crear y editar contactos, y cambiar la llave de acceso volviendo a cifrar los datos.
12. Corregir la compilación de Windows del plugin de huella (definición para el compilador nuevo de Visual Studio).
13. Renombrar "palabra clave" a "llave de acceso" y agregar el cambio del indicador de cifrado.

## Arquitectura

La app tiene tres capas (pantallas, modelo y servicios) y el cifrado ocurre siempre dentro de la app: Google solo recibe y guarda el texto ya cifrado.

![Arquitectura: el cifrado ocurre dentro de la app; Google solo guarda el texto cifrado](arquitectura.png)

La pantalla de acceso (login\_screen) inicia sesión con Google, lee la cuenta de la app desde Google Drive (CuentaNube) y solo abre la app con el usuario y la contraseña correctos o la huella. AuthService obtiene el permiso de Google; ContactsService lee, crea y modifica contactos con la People API; AesCrypto cifra y descifra con la llave derivada de la llave de acceso; AlmacenSeguro guarda en el dispositivo la contraseña recordada, la de la huella y la sesión de Google en Windows.

### Flujo de cifrado

1. El usuario inicia sesión con Google (en silencio si ya lo había hecho) y la app lee su cuenta de `cuenta_contactos_seguros.json` en la carpeta oculta de Drive.
2. Con usuario y contraseña correctos (o la huella), la app descifra la llave de acceso guardada en la cuenta y descarga todos los contactos con sus notas (`biographies`).
3. El modelo separa cada línea de las notas. Si contiene el indicador (`**` por defecto) y corchetes, el texto entre corchetes es el dato protegido.
4. La llave de acceso se convierte en una llave de 128 bits con PBKDF2-HMAC-SHA256 (10 000 iteraciones).
5. Cada valor se cifra con AES-128-CBC, con un IV aleatorio de 16 bytes, y se guarda como `AES:` + Base64(IV + texto cifrado) con `people.updateContact` (o `createContact` para un contacto nuevo); las demás líneas no cambian.
6. Al tocar **Descifrar** en el detalle, o al editar un contacto, la app separa el IV, descifra con la misma llave y muestra el texto original.
7. Al cambiar la llave de acceso, cada valor se descifra con la llave anterior y se vuelve a cifrar con la nueva; al cambiar el indicador, se reemplaza en las notas.

### Formato de los datos en Gmail

| Momento | Nota en Google Contactos |
| --- | --- |
| Antes de cifrar | `password**[12345]` |
| Después de cifrar | `password**[AES:q8Zk0…==]` |
| En la app, con la palabra clave | `password**[12345]` |

La llave de acceso no está escrita en el código ni se guarda en claro: en Drive va cifrada con AES usando una llave derivada de la contraseña de la app, y la contraseña se guarda solo como hash PBKDF2 con sal aleatoria (50 000 iteraciones). En el dispositivo, la contraseña recordada y la de la huella van en el almacenamiento seguro (Android Keystore o cifrado de Windows). Si se escribe una llave de acceso que no abre los datos ya cifrados, la app la rechaza.

## APIs y servicios

La app depende de dos servicios de Google (People API y OAuth 2.0) y de GitHub para compilar y distribuir.

| Servicio / API | Para qué se usa | Detalle |
| --- | --- | --- |
| [Google People API](https://developers.google.com/people) | Leer, crear y modificar contactos, etiquetas y notas | `people.connections.list`, `contactGroups.list`, `people.createContact`, `people.updateContact` |
| [Google Drive API](https://developers.google.com/drive/api/guides/appdata) | Guardar la cuenta de la app para todos los dispositivos | Carpeta oculta `appDataFolder`, archivo `cuenta_contactos_seguros.json` |
| [OAuth 2.0 / Google Auth Platform](https://developers.google.com/identity/protocols/oauth2) | Iniciar sesión con Google | Alcances `auth/contacts` y `auth/drive.appdata`; app en modo prueba |
| Google Cloud Console | Proyecto "Contactos Seguros" (`engaged-truth-517815-a8`) | People API y Drive API activadas; clientes OAuth Android y escritorio; usuarios de prueba |
| [GitHub](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion) | Repositorio del código fuente y de esta documentación | Rama `main` |
| GitHub Actions | Compilar APK (Ubuntu) y Windows (windows-latest) en cada push | Workflow `.github/workflows/build.yml` |
| GitHub Releases | Publicar los instaladores | Una Release por compilación (`build-N`) |
| GitHub Secrets | Guardar el client secret de Windows fuera del código | `WINDOWS_CLIENT_SECRET` |

### Paquetes de Dart / Flutter

| Paquete | Versión | Uso |
| --- | --- | --- |
| `google_sign_in` | ^6.2.1 | Inicio de sesión nativo en Android |
| `extension_google_sign_in_as_googleapis_auth` | ^2.0.12 | Convierte la sesión de Android en cliente HTTP autenticado |
| `googleapis_auth` | ^1.6.0 | Inicio de sesión OAuth por navegador en Windows y renovación de la sesión |
| `url_launcher` | ^6.3.0 | Abre el navegador para el inicio de sesión en Windows |
| `googleapis` | ^13.2.0 | Clientes de People API y Drive API |
| `http` | ^1.2.0 | Cliente HTTP |
| `pointycastle` | ^3.9.1 | AES-128-CBC, PKCS7 y PBKDF2-HMAC-SHA256 |
| `flutter_secure_storage` | ^9.2.4 | Contraseña recordada, de la huella y sesión de Google en Android Keystore / cifrado de Windows |
| `local_auth` | ^2.3.0 | Huella digital en Android |

## Código fuente

El código completo de cada archivo está en [CODIGO_FUENTE.md](CODIGO_FUENTE.md) y en el [repositorio de GitHub](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion). Las carpetas `android/` y `windows/` no se guardan en el repositorio: GitHub Actions las genera con `flutter create` en cada compilación.

| Archivo | Contenido |
| --- | --- |
| `lib/main.dart` | Punto de entrada; abre la pantalla de acceso |
| `lib/config.dart` | Client ID de Windows y client secret leído al compilar |
| `lib/models/contacto.dart` | Modelo de contacto, indicador de cifrado y análisis de las notas |
| `lib/models/sesion.dart` | Datos de la sesión después de entrar |
| `lib/services/aes_crypto.dart` | AES-128-CBC, PKCS7 y PBKDF2 |
| `lib/services/auth_service.dart` | Inicio de sesión con Google (Android y Windows) |
| `lib/services/contacts_service.dart` | People API: leer, crear y editar contactos |
| `lib/services/cuenta_nube.dart` | Cuenta de la app en Google Drive |
| `lib/services/almacen_seguro.dart` | Contraseña recordada, huella y sesión de Windows |
| `lib/screens/login_screen.dart` | Acceso: Google, crear cuenta, entrar, huella |
| `lib/screens/home_screen.dart` | Lista, menú, cifrado en Gmail, llave de acceso e indicador |
| `lib/screens/detalle_screen.dart` | Detalle del contacto con datos cifrados |
| `lib/screens/contacto_form_screen.dart` | Crear y editar contactos |
| `pubspec.yaml` | Dependencias |
| `.github/workflows/build.yml` | Compilación en GitHub Actions |
| `ci/prepare.py` / `ci/prepare_windows.py` | Ajustes de Android y Windows después de `flutter create` |
| `ci/debug.keystore` | Llave de firma del APK (SHA-1 registrado en Google Cloud) |

## Descargas e instalación

La versión más reciente es la compilación 15, publicada en las [Releases del repositorio](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion/releases/latest).

| Plataforma | Descarga | Instalación |
| --- | --- | --- |
| Android | [ContactosSeguros.apk](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion/releases/download/build-15/ContactosSeguros.apk) | Abrir el APK en el teléfono, permitir "Instalar apps desconocidas" y, si aparece Play Protect, tocar "Instalar de todas formas" |
| Windows | [ContactosSeguros-windows.zip](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion/releases/download/build-15/ContactosSeguros-windows.zip) | Descomprimir y abrir `contactos_seguros.exe`; si sale "Windows protegió su PC", elegir Más información → Ejecutar de todas formas |
| Código fuente | [Repositorio en GitHub](https://github.com/Daniel-Enciso-Dev/Aplicacion-Para-Encriptacion) | Compilar con Flutter o dejar que GitHub Actions compile en cada push |

### Uso

1. Iniciar sesión con Google y aceptar los permisos de contactos y de la carpeta de la app en Drive. Mientras la app esté en modo prueba aparece "Google no verificó esta app": tocar Continuar.
2. La primera vez, crear el usuario y la contraseña de la app. En el otro dispositivo, con la misma cuenta de Google, solo se inicia sesión.
3. Marcar "Recordar contraseña" y, en Android, "Entrar con huella digital": la siguiente vez la huella se pide sola.
4. En la lista, el candado naranja marca datos sin cifrar en Gmail y el verde datos ya cifrados. Tocar "Cifrar ahora" (o menú ⋮ → Cifrar en Gmail); la primera vez la app pide la llave de acceso y la guarda en la cuenta.
5. Tocar un contacto y luego Descifrar para ver los datos en claro; el lápiz o "Nuevo contacto" abren el formulario, donde lo marcado con el indicador se cifra al guardar.
6. Menú ⋮: Ver llave de acceso (muestra también la llave AES-128 en hexadecimal), Cambiar llave de acceso, Cambiar indicador de cifrado, Bloquear app y Cerrar sesión de Google.
7. Si se olvida la contraseña, "¿Olvidaste tu contraseña?" borra la cuenta de la app para crear otra; para abrir los datos ya cifrados hay que volver a usar la misma llave de acceso.

La cuenta de la app, la llave de acceso y el indicador se guardan en la cuenta de Google, así que valen en todos los dispositivos; lo que se queda en cada dispositivo es la contraseña recordada y la huella.

### Acceso para otras personas

Solo pueden iniciar sesión los usuarios de prueba agregados en [Google Auth Platform → Público](https://console.cloud.google.com/auth/audience?project=engaged-truth-517815-a8), hasta 100. Cada persona cifra sus propios contactos con su propia palabra clave.
