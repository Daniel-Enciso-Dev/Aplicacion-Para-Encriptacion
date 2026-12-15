import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../services/aes_crypto.dart';

/// Detalle de un contacto. Las líneas con "**" se muestran cifradas y solo se
/// descifran (aquí, en la app) con la palabra clave.
class DetalleScreen extends StatefulWidget {
  final Contacto contacto;
  final List<String> nombresEtiquetas;
  final Future<AesCrypto?> Function() obtenerLlave;

  const DetalleScreen({
    super.key,
    required this.contacto,
    required this.nombresEtiquetas,
    required this.obtenerLlave,
  });

  @override
  State<DetalleScreen> createState() => _DetalleScreenState();
}

class _DetalleScreenState extends State<DetalleScreen> {
  AesCrypto? _aes;
  bool _descifrado = false;

  Future<void> _alternar() async {
    if (!_descifrado) {
      final aes = await widget.obtenerLlave();
      if (aes == null) return;
      _aes = aes;
    }
    setState(() => _descifrado = !_descifrado);
  }

  /// Texto a mostrar para un dato protegido.
  /// Vista cifrada: el texto cifrado guardado en Gmail; si aún no se ha
  /// cifrado en Gmail, se oculta igual con asteriscos.
  (String, Color?) _texto(DatoProtegido d, ThemeData tema) {
    if (_descifrado && _aes != null) {
      final plano = d.descifrar(_aes!);
      return plano == null
          ? (d.formatear('⚠ llave de acceso incorrecta'), tema.colorScheme.error)
          : (d.formatear(plano), null);
    }
    if (d.estaCifrado) return (d.formatear(d.valor), tema.colorScheme.tertiary);
    return (d.formatear('•' * 8), Colors.orange);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contacto;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Editar contacto',
            icon: const Icon(Icons.edit),
            onPressed: () => Navigator.pop(context, 'editar'),
          ),
        ],
      ),
      floatingActionButton: c.tieneDatosProtegidos
          ? FloatingActionButton.extended(
              onPressed: _alternar,
              icon: Icon(_descifrado ? Icons.lock : Icons.lock_open),
              label: Text(_descifrado ? 'Cifrar' : 'Descifrar'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
        children: [
          Row(
            children: [
              _Avatar(c, radio: 36),
              const SizedBox(width: 16),
              Expanded(
                  child: Text(c.nombre, style: tema.textTheme.headlineSmall)),
            ],
          ),
          if (widget.nombresEtiquetas.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              for (final n in widget.nombresEtiquetas)
                Chip(label: Text(n), visualDensity: VisualDensity.compact),
            ]),
          ],
          const SizedBox(height: 24),
          Text('Datos de contacto', style: tema.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final e in c.correos) _fila(Icons.mail_outline, e),
          for (final t in c.telefonos) _fila(Icons.phone_outlined, t),
          if (c.correos.isEmpty && c.telefonos.isEmpty)
            Text('Sin datos de contacto', style: tema.textTheme.bodySmall),
          const SizedBox(height: 24),
          Text('Información', style: tema.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (c.lineas.isEmpty)
            Text('Sin notas', style: tema.textTheme.bodySmall)
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.sticky_note_2_outlined, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final l in c.lineas)
                        if (l.dato != null)
                          Builder(builder: (_) {
                            final (t, color) = _texto(l.dato!, tema);
                            return SelectableText(t,
                                style: TextStyle(
                                    fontFamily: 'monospace', color: color));
                          })
                        else
                          SelectableText(l.texto!),
                    ],
                  ),
                ),
              ],
            ),
          if (c.tieneDatosProtegidos && !c.todoCifrado) ...[
            const SizedBox(height: 16),
            Text(
              'Aviso: en Gmail estos datos todavía están sin cifrar. '
              'Usa "Cifrar en Gmail" en la pantalla principal.',
              style: TextStyle(color: Colors.orange.shade300),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fila(IconData icono, String texto) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icono, size: 20),
          const SizedBox(width: 12),
          Expanded(child: SelectableText(texto)),
        ]),
      );
}

class _Avatar extends StatelessWidget {
  final Contacto c;
  final double radio;
  const _Avatar(this.c, {this.radio = 20});

  @override
  Widget build(BuildContext context) => avatarContacto(context, c, radio);
}

Widget avatarContacto(BuildContext context, Contacto c, double radio) {
  const colores = [
    Color(0xFFE91E63), Color(0xFF3F51B5), Color(0xFF009688),
    Color(0xFFFF5722), Color(0xFF2E7D32), Color(0xFF8E24AA),
  ];
  if (c.fotoUrl != null) {
    return CircleAvatar(radius: radio, backgroundImage: NetworkImage(c.fotoUrl!));
  }
  final letra = c.nombre.isNotEmpty ? c.nombre.characters.first.toUpperCase() : '?';
  return CircleAvatar(
    radius: radio,
    backgroundColor: colores[c.nombre.hashCode.abs() % colores.length],
    child: Text(letra,
        style: TextStyle(color: Colors.white, fontSize: radio * 0.9)),
  );
}
