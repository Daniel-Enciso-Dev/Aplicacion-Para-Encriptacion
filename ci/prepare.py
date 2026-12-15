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
