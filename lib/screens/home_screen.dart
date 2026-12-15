import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../services/aes_crypto.dart';
import '../services/almacen_seguro.dart';
import '../services/auth_service.dart';
import '../services/contacts_service.dart';
import 'detalle_screen.dart';
import 'login_screen.dart';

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

  List<Contacto> _contactos = []; // todos los contactos
  List<Etiqueta> _etiquetas = [];
  String? _etiquetaSeleccionada; // null = todas
  String _busqueda = '';

  AesCrypto? _aes; // llave derivada de la palabra clave
  String? _palabra; // palabra clave (guardada en el almacenamiento seguro)

  bool get _sesionIniciada => _servicio != null;

  @override
  void initState() {
    super.initState();
    _cargarPalabraGuardada();
  }

  /// Carga la palabra clave guardada para no tener que escribirla otra vez.
  Future<void> _cargarPalabraGuardada() async {
    final guardada = await AlmacenSeguro.palabraClave();
    if (guardada != null && guardada.isNotEmpty && mounted) {
      setState(() {
        _palabra = guardada;
        _aes = AesCrypto.desdeFrase(guardada);
      });
    }
  }

  void _bloquear() {
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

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
      _contactos = resultados[0] as List<Contacto>;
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
    await AlmacenSeguro.guardarPalabraClave(palabra);
    setState(() {
      _aes = aes;
      _palabra = palabra;
    });
    if (forzar) _mensaje('Palabra clave guardada');
    return true;
  }

  /// Muestra la palabra clave en uso y la llave AES-128 que se deriva de ella.
  Future<void> _verPalabraClave() async {
    if (_aes == null && !await _asegurarLlave()) return;
    if (!mounted) return;
    final tema = Theme.of(context);
    Widget campo(String titulo, String valor) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, style: tema.textTheme.labelMedium),
              const SizedBox(height: 4),
              SelectableText(valor,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
            ],
          ),
        );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Palabra clave'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              campo('Palabra clave (la que escribiste)', _palabra ?? ''),
              campo('Llave privada AES-128 (hex, 128 bits)', _aes!.llaveHex),
              Text(
                'La llave se genera a partir de tu palabra con PBKDF2-HMAC-SHA256 '
                '(10 000 iteraciones). No está escrita en el código: la palabra '
                'se guarda cifrada en el almacenamiento seguro del dispositivo '
                '(Android Keystore / Windows).',
                style: tema.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      ),
    );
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

  Future<AesCrypto?> _obtenerLlave() async =>
      await _asegurarLlave() ? _aes : null;

  void _abrirDetalle(Contacto c) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DetalleScreen(
          contacto: c,
          nombresEtiquetas: _etiquetas
              .where((e) => c.grupos.contains(e.resourceName))
              .map((e) => e.nombre)
              .toList(),
          obtenerLlave: _obtenerLlave,
        ),
      ),
    );
  }

  // ------------------------------------------- cifrar / descifrar en Gmail

  /// Cifra en Google TODOS los contactos que tengan valores "**" sin cifrar.
  Future<void> _cifrarEnGoogle() async {
    final pendientes = _contactos.where((c) => c.tieneDatosProtegidos && !c.todoCifrado).toList();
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
                  case 'ver':
                    _verPalabraClave();
                  case 'llave':
                    _asegurarLlave(forzar: true);
                  case 'bloquear':
                    _bloquear();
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
                    value: 'ver',
                    child: ListTile(
                        leading: Icon(Icons.visibility),
                        title: Text('Ver palabra clave'))),
                PopupMenuItem(
                    value: 'llave',
                    child: ListTile(
                        leading: Icon(Icons.key),
                        title: Text('Cambiar palabra clave'))),
                PopupMenuItem(
                    value: 'bloquear',
                    child: ListTile(
                        leading: Icon(Icons.lock_person),
                        title: Text('Bloquear app'))),
                PopupMenuItem(
                    value: 'salir',
                    child: ListTile(
                        leading: Icon(Icons.logout),
                        title: Text('Cerrar sesión de Google'))),
              ],
            ),
          ],
        ],
      ),
      body: _sesionIniciada ? _vistaContactos() : _vistaInicio(),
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
    final sinCifrar =
        _contactos.where((c) => c.tieneDatosProtegidos && !c.todoCifrado).length;
    final tema = Theme.of(context);
    return Column(
      children: [
        if (_progreso != null) ...[
          const LinearProgressIndicator(),
          Padding(padding: const EdgeInsets.all(8), child: Text(_progreso!)),
        ],
        if (sinCifrar > 0 && _progreso == null)
          MaterialBanner(
            content: Text(
                '$sinCifrar contacto(s) tienen datos ** sin cifrar en Gmail.'),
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
                  const DropdownMenuItem(value: null, child: Text('Todos')),
                  for (final e in _etiquetas)
                    DropdownMenuItem(value: e.resourceName, child: Text(e.nombre)),
                ],
                onChanged: (v) => setState(() => _etiquetaSeleccionada = v),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Contactos (${lista.length})',
                style: tema.textTheme.labelLarge),
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(child: Text('No hay contactos'))
              : ListView.builder(
                  itemCount: lista.length,
                  itemBuilder: (_, i) {
                    final c = lista[i];
                    final sub = c.correos.isNotEmpty
                        ? c.correos.first
                        : (c.telefonos.isNotEmpty ? c.telefonos.first : null);
                    return ListTile(
                      leading: avatarContacto(context, c, 22),
                      title: Text(c.nombre),
                      subtitle: sub == null ? null : Text(sub),
                      trailing: c.tieneDatosProtegidos
                          ? Icon(Icons.lock,
                              color: c.todoCifrado ? Colors.green : Colors.orange)
                          : null,
                      onTap: () => _abrirDetalle(c),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
