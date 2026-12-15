"""Ajustes después de `flutter create` (se ejecuta en GitHub Actions)."""
import pathlib

manifest = pathlib.Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text(encoding="utf-8")
perm = '<uses-permission android:name="android.permission.INTERNET"/>'
if perm not in text:
    i = text.index(">", text.index("<manifest")) + 1
    text = text[:i] + "\n    " + perm + text[i:]
    text = text.replace('android:label="contactos_seguros"', 'android:label="Contactos Seguros"')
    manifest.write_text(text, encoding="utf-8")
print("AndroidManifest listo")
