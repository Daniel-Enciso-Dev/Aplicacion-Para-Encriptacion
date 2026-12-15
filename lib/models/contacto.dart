import '../services/aes_crypto.dart';

/// Prefijo que marca un valor ya cifrado dentro de las notas de Google.
/// Ejemplo en Gmail:  **password[AES:q8Zk0...==]
const prefijoCifrado = 'AES:';

/// Una línea de las notas que empieza con "**", por ejemplo:
///   **user[Daniel]      -> etiqueta "user",     valor "Daniel"
///   **password[12345]   -> etiqueta "password", valor "12345"
/// Si la línea no tiene corchetes (p. ej. "**hola"), la etiqueta queda vacía.
class DatoProtegido {
  final String etiqueta;
  final String valor; // tal como está guardado en Google (cifrado o no)

  DatoProtegido(this.etiqueta, this.valor);

  bool get estaCifrado => valor.startsWith(prefijoCifrado);

  String formatear(String v) => etiqueta.isEmpty ? '**$v' : '**$etiqueta[$v]';

  /// Texto descifrado con la llave; null si la palabra clave no es correcta.
  String? descifrar(AesCrypto aes) {
    if (!estaCifrado) return valor;
    try {
      return aes.descifrar(valor.substring(prefijoCifrado.length));
    } catch (_) {
      return null;
    }
  }
}

class Contacto {
  final String resourceName;
  final String? etag;
  final String nombre;
  final List<String> correos;
  final List<String> telefonos;
  final List<String> grupos; // resourceName de las etiquetas de Google
  final String notas; // texto completo de las notas en Google
  final List<String> otrasLineasNotas; // líneas que no empiezan con **
  final List<DatoProtegido> datos;

  Contacto({
    required this.resourceName,
    required this.etag,
    required this.nombre,
    required this.correos,
    required this.telefonos,
    required this.grupos,
    required this.notas,
    required this.otrasLineasNotas,
    required this.datos,
  });

  bool get tieneDatosProtegidos => datos.isNotEmpty;
  bool get todoCifrado => datos.every((d) => d.estaCifrado);

  static final _conCorchetes = RegExp(r'^(\s*)\*\*\s*([^\[\]]+?)\s*\[(.*)\]\s*$');
  static final _sinCorchetes = RegExp(r'^(\s*)\*\*(.*)$');

  /// Separa las notas en líneas "**" (protegidas) y el resto.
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
        datos.add(DatoProtegido(m.group(2)!, m.group(3)!));
      } else {
        datos.add(DatoProtegido('', linea.substring(2).trim()));
      }
    }
    return (datos, otras);
  }

  /// Devuelve las notas con cada valor "**" transformado por [f]
  /// (respeta el orden y las demás líneas).
  static String transformarNotas(String notas, String Function(String) f) {
    return notas.split('\n').map((linea) {
      final sinCr = linea.endsWith('\r') ? linea.substring(0, linea.length - 1) : linea;
      final cr = sinCr.length != linea.length ? '\r' : '';
      final m = _conCorchetes.firstMatch(sinCr);
      if (m != null) {
        return '${m.group(1)}**${m.group(2)}[${f(m.group(3)!)}]$cr';
      }
      final s = _sinCorchetes.firstMatch(sinCr);
      if (s != null) {
        return '${s.group(1)}**${f(s.group(2)!.trim())}$cr';
      }
      return linea;
    }).join('\n');
  }

  /// Notas con todos los valores "**" cifrados (los ya cifrados no se tocan).
  String notasCifradas(AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado)
          ? v
          : '$prefijoCifrado${aes.cifrar(v)}');

  /// Notas con todos los valores "**" en texto plano.
  /// Lanza excepción si la palabra clave no descifra algún valor.
  String notasDescifradas(AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado)
          ? aes.descifrar(v.substring(prefijoCifrado.length))
          : v);
}
