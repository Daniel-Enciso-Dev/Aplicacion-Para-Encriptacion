import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../services/aes_crypto.dart';
import '../services/contacts_service.dart';

/// Formulario para crear o modificar un contacto de Google.
/// Las notas se muestran descifradas; al guardar, todo lo que vaya con "**"
/// se cifra con AES-128 antes de mandarlo a Google.
class ContactoFormScreen extends StatefulWidget {
  final Contacto? contacto; // null = contacto nuevo
  final List<Etiqueta> etiquetas;
  final AesCrypto aes;
  final ContactsService servicio;

  const ContactoFormScreen({
    super.key,
    this.contacto,
    required this.etiquetas,
    required this.aes,
    required this.servicio,
  });

  @override
  State<ContactoFormScreen> createState() => _ContactoFormScreenState();
}

class _ContactoFormScreenState extends State<ContactoFormScreen> {
  final _nombre = TextEditingController();
  final _apellido = TextEditingController();
  final _notas = TextEditingController();
  final List<TextEditingController> _telefonos = [];
  final List<TextEditingController> _correos = [];
  final Set<String> _etiquetas = {};
  bool _guardando = false;

  bool get _nuevo => widget.contacto == null;

  @override
  void initState() {
    super.initState();
    final c = widget.contacto;
    if (c != null) {
      _nombre.text = c.nombrePila.isNotEmpty || c.apellido.isNotEmpty
          ? c.nombrePila
          : c.nombre;
      _apellido.text = c.apellido;
      _notas.text = Contacto.descifrarTexto(c.notas, widget.aes);
      for (final t in c.telefonos) {
        _telefonos.add(TextEditingController(text: t));
      }
      for (final e in c.correos) {
        _correos.add(TextEditingController(text: e));
      }
      final ids = widget.etiquetas.map((e) => e.resourceName).toSet();
      _etiquetas.addAll(c.grupos.where(ids.contains));
    }
    if (_telefonos.isEmpty) _telefonos.add(TextEditingController());
    if (_correos.isEmpty) _correos.add(TextEditingController());
  }

  Future<void> _guardar() async {
    final telefonos = [
      for (final t in _telefonos)
        if (t.text.trim().isNotEmpty) t.text.trim()
    ];
    final correos = [
      for (final e in _correos)
        if (e.text.trim().isNotEmpty) e.text.trim()
    ];
    final nombre = _nombre.text.trim(), apellido = _apellido.text.trim();
    if (nombre.isEmpty && apellido.isEmpty && telefonos.isEmpty && correos.isEmpty) {
      _mensaje('Escribe al menos un nombre, teléfono o correo');
      return;
    }

    final datos = DatosContacto(
      nombre: nombre,
      apellido: apellido,
      telefonos: telefonos,
      correos: correos,
      notas: Contacto.cifrarTexto(_notas.text, widget.aes),
      etiquetas: _etiquetas,
    );

    setState(() => _guardando = true);
    try {
      if (_nuevo) {
        await widget.servicio.crearContacto(datos);
      } else {
        await widget.servicio.editarContacto(widget.contacto!, datos,
            widget.etiquetas.map((e) => e.resourceName).toSet());
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _guardando = false);
      _mensaje('No se pudo guardar: $e');
    }
  }

  void _mensaje(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_nuevo ? 'Nuevo contacto' : 'Editar contacto'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _guardando ? null : _guardar,
              child: const Text('Guardar'),
            ),
          ),
        ],
      ),
      body: _guardando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _nombre,
                  decoration: const InputDecoration(
                      labelText: 'Nombre',
                      prefixIcon: Icon(Icons.person),
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _apellido,
                  decoration: const InputDecoration(
                      labelText: 'Apellido',
                      prefixIcon: Icon(Icons.person_outline),
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 20),
                _lista('Teléfonos', _telefonos, Icons.phone,
                    TextInputType.phone),
                const SizedBox(height: 12),
                _lista('Correos', _correos, Icons.mail,
                    TextInputType.emailAddress),
                if (widget.etiquetas.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Etiquetas', style: tema.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final e in widget.etiquetas)
                        FilterChip(
                          label: Text(e.nombre),
                          selected: _etiquetas.contains(e.resourceName),
                          onSelected: (s) => setState(() => s
                              ? _etiquetas.add(e.resourceName)
                              : _etiquetas.remove(e.resourceName)),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                TextField(
                  controller: _notas,
                  minLines: 4,
                  maxLines: 10,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    labelText: 'Notas',
                    alignLabelWithHint: true,
                    helperText: 'Lo que escribas así: '
                        'user${Marcador.actual}[Daniel] o '
                        'password${Marcador.actual}[12345] se guarda cifrado '
                        'en Gmail.',
                    helperMaxLines: 2,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _lista(String titulo, List<TextEditingController> ctrls,
      IconData icono, TextInputType tipo) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        for (var i = 0; i < ctrls.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ctrls[i],
                    keyboardType: tipo,
                    decoration: InputDecoration(
                        prefixIcon: Icon(icono),
                        isDense: true,
                        border: const OutlineInputBorder()),
                  ),
                ),
                IconButton(
                  tooltip: 'Quitar',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => setState(() {
                    if (ctrls.length > 1) {
                      ctrls.removeAt(i);
                    } else {
                      ctrls[i].clear();
                    }
                  }),
                ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () => setState(() => ctrls.add(TextEditingController())),
          icon: const Icon(Icons.add),
          label: Text('Agregar ${titulo.toLowerCase().substring(0, titulo.length - 1)}'),
        ),
      ],
    );
  }
}
