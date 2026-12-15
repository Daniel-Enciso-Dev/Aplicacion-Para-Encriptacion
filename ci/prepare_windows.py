"""Ajustes de Windows después de `flutter create` (GitHub Actions).

El plugin local_auth_windows usa <experimental/coroutine>, que el Visual
Studio más reciente marca como error. Esta definición lo permite.
"""
import pathlib

cmake = pathlib.Path("windows/CMakeLists.txt")
t = cmake.read_text(encoding="utf-8")
linea = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
if linea not in t:
    i = t.index("\n", t.index("project(")) + 1
    t = t[:i] + linea + "\n" + t[i:]
    cmake.write_text(t, encoding="utf-8")
print("CMakeLists de Windows listo")
