import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../services/aes_crypto.dart';
import '../services/auth_service.dart';
import '../services/contacts_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _auth = AuthService();

  bool _sesionIniciada = false;
  bool _cargando = false;
  String? _error;

  List<Contacto> _contactos = [];
  List<Etiqueta> _etiquetas = [];
  String? _etiquetaSeleccionada; // null = todas
  String _busqueda = '';

  AesCrypto? _aes;
  bool _cifrado = false; // ¿se muestran cifrados?

  // ---------------------------------------------------------------- sesión

  Future<void> _iniciarSesion() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final cliente = await _auth.iniciarSesion();
      final servicio = ContactsService(cliente);
      final resultados = await Future.wait([
        servicio.obtenerContactos(),
        servicio.obtenerEtiquetas(),
      ]);
      setState(() {
        _contactos = resultados[0] as List<Contacto>;
        _etiquetas = resultados[1] as List<Etiqueta>;
        _sesionIniciada = true;
        _cifrado = false;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _cargando = false);
    }
  }

  Future<void> _cerrarSesion() async {
    await _auth.cerrarSesion();
    setState(() {
      _sesionIniciada = false;
      _contactos = [];
      _etiquetas = [];
      _etiquetaSeleccionada = null;
      _aes = null;
      _cifrado = false;
    });
  }

  // --------------------------------------------------------------- cifrado

  Future<void> _alternarCifrado() async {
    if (_aes == null) {
      final frase = await _pedirFrase();
      if (frase == null || frase.isEmpty) return;
      _aes = AesCrypto.desdeFrase(frase);
    }
    final aes = _aes!;

    try {
      if (!_cifrado) {
        // Cifrar: cada valor "**" se cifra con AES-128 (IV nuevo cada vez).
        for (final c in _contactos) {
          for (final d in c.datos) {
            d.valorCifrado = aes.cifrar(d.valorOriginal);
          }
        }
      } else {
        // Descifrar: se descifra el texto cifrado para comprobar que regresa
        // exactamente al original.
        for (final c in _contactos) {
          for (final d in c.datos) {
            final cifrado = d.valorCifrado;
            if (cifrado != null) {
              d.valorDescifrado = aes.descifrar(cifrado);
            }
          }
        }
      }
      setState(() => _cifrado = !_cifrado);
    } catch (e) {
      _mostrarMensaje('Error al ${_cifrado ? 'descifrar' : 'cifrar'}: $e');
    }
  }

  Future<String?> _pedirFrase() {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Frase secreta'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'De esta frase se genera la llave AES de 128 bits',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Aceptar')),
        ],
      ),
    );
  }

  void _mostrarMensaje(String texto) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texto)));
  }

  // ------------------------------------------------------------------ vista

  List<Contacto> get _filtrados {
    final q = _busqueda.toLowerCase();
    return _contactos.where((c) {
      if (!c.tieneDatosProtegidos) return false;
      if (_etiquetaSeleccionada != null &&
          !c.grupos.contains(_etiquetaSeleccionada)) {
        return false;
      }
      if (q.isNotEmpty && !c.nombre.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contactos Seguros'),
        actions: [
          if (_sesionIniciada)
            IconButton(
              tooltip: 'Cerrar sesión',
              icon: const Icon(Icons.logout),
              onPressed: _cerrarSesion,
            ),
        ],
      ),
      body: _sesionIniciada ? _vistaContactos() : _vistaInicio(),
      floatingActionButton: _sesionIniciada
          ? FloatingActionButton.extended(
              onPressed: _alternarCifrado,
              icon: Icon(_cifrado ? Icons.lock_open : Icons.lock),
              label: Text(_cifrado ? 'Descifrar' : 'Cifrar AES-128'),
            )
          : null,
    );
  }

  Widget _vistaInicio() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.contacts, size: 72),
            const SizedBox(height: 16),
            const Text(
              'Lee tus contactos de Google y cifra con AES-128 las notas '
              'que empiezan con **',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (_cargando)
              const CircularProgressIndicator()
            else
              FilledButton.icon(
                onPressed: _iniciarSesion,
                icon: const Icon(Icons.login),
                label: const Text('Iniciar sesión con Google'),
              ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                  textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }

  Widget _vistaContactos() {
    final lista = _filtrados;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar contacto',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _busqueda = v),
                ),
              ),
              const SizedBox(width: 12),
              DropdownButton<String?>(
                value: _etiquetaSeleccionada,
                hint: const Text('Etiqueta'),
                items: [
                  const DropdownMenuItem(
                      value: null, child: Text('Todas las etiquetas')),
                  for (final e in _etiquetas)
                    DropdownMenuItem(value: e.resourceName, child: Text(e.nombre)),
                ],
                onChanged: (v) => setState(() => _etiquetaSeleccionada = v),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${lista.length} contacto(s) con datos ** · '
              '${_cifrado ? 'CIFRADOS' : 'sin cifrar'}',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(
                  child: Text('No hay contactos con notas que empiecen con **'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: lista.length,
                  itemBuilder: (_, i) => _tarjeta(lista[i]),
                ),
        ),
      ],
    );
  }

  Widget _tarjeta(Contacto c) {
    final tema = Theme.of(context);
    final nombresEtiquetas = _etiquetas
        .where((e) => c.grupos.contains(e.resourceName))
        .map((e) => e.nombre)
        .toList();

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: tema.colorScheme.primary,
                  child: Text(c.nombre.isNotEmpty ? c.nombre[0] : '?'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(c.nombre, style: tema.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final correo in c.correos)
              _fila(Icons.mail_outline, correo),
            for (final tel in c.telefonos) _fila(Icons.phone_outlined, tel),
            if (nombresEtiquetas.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final n in nombresEtiquetas)
                      Chip(label: Text(n), visualDensity: VisualDensity.compact),
                  ],
                ),
              ),
            const Divider(),
            Text('Notas', style: tema.textTheme.labelLarge),
            const SizedBox(height: 4),
            for (final d in c.datos)
              SelectableText(
                d.mostrar(_cifrado
                    ? (d.valorCifrado ?? '')
                    : (d.valorDescifrado ?? d.valorOriginal)),
                style: TextStyle(
                  fontFamily: 'monospace',
                  color: _cifrado ? tema.colorScheme.tertiary : null,
                ),
              ),
            for (final l in c.otrasLineasNotas)
              Text(l, style: tema.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _fila(IconData icono, String texto) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Icon(icono, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(texto)),
        ]),
      );
}
