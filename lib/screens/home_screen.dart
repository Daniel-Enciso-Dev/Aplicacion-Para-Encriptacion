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
  ContactsService? _servicio;

  bool _cargando = false;
  String? _progreso;
  String? _error;

  List<Contacto> _contactos = []; // solo los que tienen líneas "**"
  List<Etiqueta> _etiquetas = [];
  String? _etiquetaSeleccionada; // null = todas
  String _busqueda = '';

  AesCrypto? _aes; // llave derivada de la palabra clave (solo en memoria)
  bool _mostrarDescifrado = false;

  bool get _sesionIniciada => _servicio != null;

  // ---------------------------------------------------------------- sesión

  Future<void> _iniciarSesion() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final cliente = await _auth.iniciarSesion();
      _servicio = ContactsService(cliente);
      await _recargar();
    } catch (e) {
      _servicio = null;
      setState(() => _error = e.toString());
    } finally {
      setState(() => _cargando = false);
    }
  }

  Future<void> _recargar() async {
    final s = _servicio!;
    final resultados = await Future.wait([
      s.obtenerContactos(),
      s.obtenerEtiquetas(),
    ]);
    setState(() {
      _contactos = (resultados[0] as List<Contacto>)
          .where((c) => c.tieneDatosProtegidos)
          .toList();
      _etiquetas = resultados[1] as List<Etiqueta>;
    });
  }

  Future<void> _cerrarSesion() async {
    await _auth.cerrarSesion();
    setState(() {
      _servicio = null;
      _contactos = [];
      _etiquetas = [];
      _etiquetaSeleccionada = null;
      _aes = null;
      _mostrarDescifrado = false;
    });
  }

  // ---------------------------------------------------------- palabra clave

  /// Pide la palabra clave y comprueba que descifre los datos ya cifrados.
  Future<bool> _asegurarLlave({bool forzar = false}) async {
    if (_aes != null && !forzar) return true;
    final palabra = await _pedirPalabra();
    if (palabra == null || palabra.isEmpty) return false;
    final aes = AesCrypto.desdeFrase(palabra);

    // Si ya hay datos cifrados en Gmail, la palabra debe poder abrirlos.
    final cifrados = _contactos.expand((c) => c.datos).where((d) => d.estaCifrado);
    if (cifrados.isNotEmpty && cifrados.first.descifrar(aes) == null) {
      _mensaje('Palabra clave incorrecta');
      return false;
    }
    setState(() => _aes = aes);
    return true;
  }

  Future<String?> _pedirPalabra() {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Palabra clave'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Con esta palabra se cifran y descifran tus datos '
                '(AES de 128 bits). Si la olvidas no se pueden recuperar.'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Palabra clave'),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ],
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

  // ------------------------------------------------------ ver / ocultar

  Future<void> _alternarVista() async {
    if (!_mostrarDescifrado && !await _asegurarLlave()) return;
    setState(() => _mostrarDescifrado = !_mostrarDescifrado);
  }

  // ------------------------------------------- cifrar / descifrar en Gmail

  /// Cifra en Google TODOS los contactos que tengan valores "**" sin cifrar.
  Future<void> _cifrarEnGoogle() async {
    final pendientes = _contactos.where((c) => !c.todoCifrado).toList();
    if (pendientes.isEmpty) {
      _mensaje('Todos los contactos ya están cifrados en Gmail');
      return;
    }
    if (!await _asegurarLlave()) return;
    if (!await _confirmar(
        'Cifrar en Gmail',
        'Se cifrarán los datos ** de ${pendientes.length} contacto(s) en tu '
            'cuenta de Google. En Gmail solo se verá el texto cifrado.')) {
      return;
    }
    await _procesar(pendientes, (c) => c.notasCifradas(_aes!), 'Cifrando');
  }

  /// Vuelve a dejar en texto plano los datos en Google.
  Future<void> _descifrarEnGoogle() async {
    final cifrados = _contactos.where((c) => c.datos.any((d) => d.estaCifrado)).toList();
    if (cifrados.isEmpty) {
      _mensaje('No hay datos cifrados en Gmail');
      return;
    }
    if (!await _asegurarLlave()) return;
    if (!await _confirmar(
        'Quitar cifrado en Gmail',
        'Los datos ** de ${cifrados.length} contacto(s) volverán a verse en '
            'texto plano en tu cuenta de Google.')) {
      return;
    }
    await _procesar(cifrados, (c) => c.notasDescifradas(_aes!), 'Descifrando');
  }

  Future<void> _procesar(List<Contacto> lista,
      String Function(Contacto) nuevasNotas, String accion) async {
    var ok = 0;
    final fallos = <String>[];
    setState(() => _cargando = true);
    for (var i = 0; i < lista.length; i++) {
      final c = lista[i];
      setState(() => _progreso = '$accion ${i + 1} de ${lista.length}: ${c.nombre}');
      try {
        final actualizado = await _servicio!.actualizarNotas(c, nuevasNotas(c));
        final idx = _contactos.indexWhere((x) => x.resourceName == c.resourceName);
        if (idx >= 0) _contactos[idx] = actualizado;
        ok++;
      } catch (e) {
        fallos.add(c.nombre);
      }
    }
    setState(() {
      _cargando = false;
      _progreso = null;
    });
    _mensaje(fallos.isEmpty
        ? '$accion: $ok contacto(s) actualizados en Gmail'
        : '$ok actualizados; fallaron: ${fallos.join(', ')}');
  }

  Future<bool> _confirmar(String titulo, String texto) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continuar')),
        ],
      ),
    );
    return r ?? false;
  }

  void _mensaje(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  // ------------------------------------------------------------------ vista

  List<Contacto> get _filtrados {
    final q = _busqueda.toLowerCase();
    return _contactos.where((c) {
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
          if (_sesionIniciada) ...[
            IconButton(
              tooltip: 'Recargar',
              icon: const Icon(Icons.refresh),
              onPressed: _cargando ? null : () => _recargar(),
            ),
            PopupMenuButton<String>(
              enabled: !_cargando,
              onSelected: (v) {
                switch (v) {
                  case 'cifrar':
                    _cifrarEnGoogle();
                  case 'descifrar':
                    _descifrarEnGoogle();
                  case 'llave':
                    _asegurarLlave(forzar: true);
                  case 'salir':
                    _cerrarSesion();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: 'cifrar',
                    child: ListTile(
                        leading: Icon(Icons.enhanced_encryption),
                        title: Text('Cifrar en Gmail'))),
                PopupMenuItem(
                    value: 'descifrar',
                    child: ListTile(
                        leading: Icon(Icons.no_encryption),
                        title: Text('Quitar cifrado en Gmail'))),
                PopupMenuItem(
                    value: 'llave',
                    child: ListTile(
                        leading: Icon(Icons.key),
                        title: Text('Cambiar palabra clave'))),
                PopupMenuItem(
                    value: 'salir',
                    child: ListTile(
                        leading: Icon(Icons.logout),
                        title: Text('Cerrar sesión'))),
              ],
            ),
          ],
        ],
      ),
      body: _sesionIniciada ? _vistaContactos() : _vistaInicio(),
      floatingActionButton: _sesionIniciada && !_cargando
          ? FloatingActionButton.extended(
              onPressed: _alternarVista,
              icon: Icon(_mostrarDescifrado ? Icons.lock : Icons.lock_open),
              label: Text(_mostrarDescifrado ? 'Ver cifrado' : 'Descifrar'),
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
              'Cifra con AES-128 los datos de las notas de tus contactos de '
              'Google que empiezan con **. En Gmail se verán cifrados y solo '
              'aquí, con tu palabra clave, se ven descifrados.',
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
    final sinCifrar = _contactos.where((c) => !c.todoCifrado).length;
    final tema = Theme.of(context);
    return Column(
      children: [
        if (_progreso != null) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_progreso!),
          ),
        ],
        if (sinCifrar > 0 && _progreso == null)
          MaterialBanner(
            content: Text('$sinCifrar contacto(s) tienen datos ** sin cifrar en Gmail.'),
            leading: const Icon(Icons.warning_amber),
            actions: [
              TextButton(
                onPressed: _cargando ? null : _cifrarEnGoogle,
                child: const Text('Cifrar ahora'),
              ),
            ],
          ),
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
              '${_mostrarDescifrado ? 'DESCIFRADOS' : 'vista cifrada'}',
              style: tema.textTheme.labelMedium,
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
                Icon(
                  c.todoCifrado ? Icons.verified_user : Icons.gpp_maybe,
                  color: c.todoCifrado ? Colors.green : Colors.orange,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final correo in c.correos) _fila(Icons.mail_outline, correo),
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
            for (final d in c.datos) _lineaDato(d),
            for (final l in c.otrasLineasNotas)
              Text(l, style: tema.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _lineaDato(DatoProtegido d) {
    final tema = Theme.of(context);
    String texto;
    Color? color;
    if (_mostrarDescifrado && _aes != null) {
      final plano = d.descifrar(_aes!);
      texto = d.formatear(plano ?? '⚠ palabra clave incorrecta');
      color = plano == null ? tema.colorScheme.error : null;
    } else {
      texto = d.formatear(d.valor);
      color = d.estaCifrado ? tema.colorScheme.tertiary : Colors.orange;
    }
    return SelectableText(
      texto,
      style: TextStyle(fontFamily: 'monospace', color: color),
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
