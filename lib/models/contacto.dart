import '../services/aes_crypto.dart';

/// Prefijo que marca un valor ya cifrado dentro de las notas de Google.
/// Ejemplo en Gmail:  user**[AES:q8Zk0...==]
const prefijoCifrado = 'AES:';

/// Indicador que marca los datos a cifrar en las notas. Por defecto "**",
/// pero cada usuario puede cambiarlo (se guarda en su cuenta).
class Marcador {
  static const porDefecto = '**';
  static String _actual = porDefecto;
  static String get actual => _actual;

  static RegExp _conCorchetes = _crearCon(porDefecto);
  static RegExp _sinCorchetes = _crearSin(porDefecto);

  static RegExp _crearCon(String m) =>
      RegExp('^(.*${RegExp.escape(m)}[^\\[\\]]*)\\[(.*)\\]\\s*\$');
  static RegExp _crearSin(String m) =>
      RegExp('^(.*?${RegExp.escape(m)}\\s*)(\\S.*)\$');

  static void usar(String m) {
    _actual = m;
    _conCorchetes = _crearCon(m);
    _sinCorchetes = _crearSin(m);
  }

  /// null si es válido; si no, el motivo.
  static String? validar(String m) {
    if (m.isEmpty) return 'Escribe al menos un carácter';
    if (m.length > 5) return 'Usa máximo 5 caracteres';
    if (RegExp(r'[\s\[\]]').hasMatch(m)) {
      return 'No uses espacios ni corchetes';
    }
    if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(m)) {
      return 'Incluye al menos un símbolo (por ejemplo ## o @@)';
    }
    return null;
  }
}

/// Una línea de las notas que contiene "**". Formatos aceptados:
///   user**[Daniel]      -> prefijo "user**",  valor "Daniel"
///   **user[Daniel]      -> prefijo "**user",  valor "Daniel"
///   **Daniel            -> prefijo "**",      valor "Daniel" (sin corchetes)
/// Lo que se cifra es siempre el valor (lo que va entre corchetes).
class DatoProtegido {
  final String prefijo;
  final String valor; // tal como está guardado en Google (cifrado o no)
  final bool conCorchetes;

  DatoProtegido(this.prefijo, this.valor, this.conCorchetes);

  bool get estaCifrado => valor.startsWith(prefijoCifrado);

  String formatear(String v) => conCorchetes ? '$prefijo[$v]' : '$prefijo$v';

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

/// Una línea de las notas: protegida ("**") o normal.
class LineaNota {
  final String? texto; // línea normal
  final DatoProtegido? dato; // línea protegida
  LineaNota.texto(this.texto) : dato = null;
  LineaNota.dato(this.dato) : texto = null;
}

class Contacto {
  final String resourceName;
  final String? etag;
  final String nombre;
  final String nombrePila; // givenName
  final String apellido; // familyName
  final String? fotoUrl;
  final List<String> correos;
  final List<String> telefonos;
  final List<String> grupos; // resourceName de las etiquetas de Google
  final String notas; // texto completo de las notas en Google
  final List<LineaNota> lineas;

  Contacto({
    required this.resourceName,
    required this.etag,
    required this.nombre,
    this.nombrePila = '',
    this.apellido = '',
    required this.fotoUrl,
    required this.correos,
    required this.telefonos,
    required this.grupos,
    required this.notas,
  }) : lineas = analizarNotas(notas);

  List<DatoProtegido> get datos =>
      [for (final l in lineas) if (l.dato != null) l.dato!];
  bool get tieneDatosProtegidos => datos.isNotEmpty;
  bool get todoCifrado => datos.every((d) => d.estaCifrado);

  // "algo**algo[valor]"  -> grupo 1 = todo hasta antes de "[", grupo 2 = valor
  static RegExp get _conCorchetes => Marcador._conCorchetes;
  // "algo**valor"        -> grupo 1 = hasta los "**", grupo 2 = valor
  static RegExp get _sinCorchetes => Marcador._sinCorchetes;

  /// Cambia el indicador en las líneas protegidas de unas notas
  /// (por ejemplo user**[x] -> user##[x]). Usa el indicador actual como viejo.
  static String cambiarMarcador(String notas, String viejo, String nuevo) {
    return notas.split('\n').map((linea) {
      final l = linea.endsWith('\r') ? linea.substring(0, linea.length - 1) : linea;
      if (_conCorchetes.hasMatch(l) || _sinCorchetes.hasMatch(l)) {
        return linea.replaceFirst(viejo, nuevo);
      }
      return linea;
    }).join('\n');
  }

  static List<LineaNota> analizarNotas(String notas) {
    final lineas = <LineaNota>[];
    for (final bruta in notas.split(RegExp(r'\r?\n'))) {
      final linea = bruta.trim();
      if (linea.isEmpty) continue;
      final m = _conCorchetes.firstMatch(linea);
      if (m != null) {
        lineas.add(LineaNota.dato(DatoProtegido(m.group(1)!, m.group(2)!, true)));
        continue;
      }
      final s = _sinCorchetes.firstMatch(linea);
      if (s != null) {
        lineas.add(LineaNota.dato(DatoProtegido(s.group(1)!, s.group(2)!.trim(), false)));
        continue;
      }
      lineas.add(LineaNota.texto(linea));
    }
    return lineas;
  }

  /// Devuelve las notas con cada valor "**" transformado por [f]
  /// (respeta el orden y las demás líneas).
  static String transformarNotas(String notas, String Function(String) f) {
    return notas.split('\n').map((linea) {
      final cr = linea.endsWith('\r') ? '\r' : '';
      final sinCr = cr.isEmpty ? linea : linea.substring(0, linea.length - 1);
      final m = _conCorchetes.firstMatch(sinCr);
      if (m != null) return '${m.group(1)}[${f(m.group(2)!)}]$cr';
      final s = _sinCorchetes.firstMatch(sinCr);
      if (s != null) return '${s.group(1)}${f(s.group(2)!.trim())}$cr';
      return linea;
    }).join('\n');
  }

  /// Cifra los valores "**" de un texto de notas (los ya cifrados no se tocan).
  static String cifrarTexto(String notas, AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado) ? v : '$prefijoCifrado${aes.cifrar(v)}');

  /// Descifra los valores "**" de un texto de notas; los que no se pueden
  /// descifrar con esta llave se dejan como están.
  static String descifrarTexto(String notas, AesCrypto aes) =>
      transformarNotas(notas, (v) {
        if (!v.startsWith(prefijoCifrado)) return v;
        try {
          return aes.descifrar(v.substring(prefijoCifrado.length));
        } catch (_) {
          return v;
        }
      });

  /// Notas con todos los valores "**" cifrados (los ya cifrados no se tocan).
  String notasCifradas(AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado) ? v : '$prefijoCifrado${aes.cifrar(v)}');

  /// Notas con todos los valores "**" en texto plano.
  /// Lanza excepción si la palabra clave no descifra algún valor.
  String notasDescifradas(AesCrypto aes) => transformarNotas(
      notas,
      (v) => v.startsWith(prefijoCifrado)
          ? aes.descifrar(v.substring(prefijoCifrado.length))
          : v);
}
