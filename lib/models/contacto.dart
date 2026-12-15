/// Una línea de las notas que empieza con "**", por ejemplo:
///   **user[Daniel]      -> etiqueta "user",     valor "Daniel"
///   **password[12345]   -> etiqueta "password", valor "12345"
/// Si la línea no tiene corchetes (p. ej. "**hola"), la etiqueta queda vacía
/// y el valor es todo lo que sigue a los dos asteriscos.
class DatoProtegido {
  final String etiqueta;
  final String valorOriginal;
  String? valorCifrado;
  String? valorDescifrado; // resultado de descifrar valorCifrado

  DatoProtegido(this.etiqueta, this.valorOriginal);

  String mostrar(String valor) =>
      etiqueta.isEmpty ? '**$valor' : '**$etiqueta[$valor]';
}

class Contacto {
  final String nombre;
  final List<String> correos;
  final List<String> telefonos;
  final List<String> grupos; // resourceName de las etiquetas de Google
  final List<String> otrasLineasNotas; // líneas que no empiezan con **
  final List<DatoProtegido> datos;

  Contacto({
    required this.nombre,
    required this.correos,
    required this.telefonos,
    required this.grupos,
    required this.otrasLineasNotas,
    required this.datos,
  });

  bool get tieneDatosProtegidos => datos.isNotEmpty;

  static final _conCorchetes = RegExp(r'^\*\*\s*([^\[\]]+?)\s*\[(.*)\]\s*$');

  /// Separa las notas en líneas "**" (a cifrar) y el resto.
  static (List<DatoProtegido>, List<String>) analizarNotas(String? notas) {
    final datos = <DatoProtegido>[];
    final otras = <String>[];
    if (notas == null) return (datos, otras);
    for (final bruta in notas.split(RegExp(r'\r?\n'))) {
      final linea = bruta.trim();
      if (linea.isEmpty) continue;
      if (!linea.startsWith('**')) {
        otras.add(linea);
        continue;
      }
      final m = _conCorchetes.firstMatch(linea);
      if (m != null) {
        datos.add(DatoProtegido(m.group(1)!, m.group(2)!));
      } else {
        datos.add(DatoProtegido('', linea.substring(2).trim()));
      }
    }
    return (datos, otras);
  }
}
