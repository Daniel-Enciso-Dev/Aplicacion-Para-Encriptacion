import 'package:flutter/material.dart';

import '../models/contacto.dart';
import '../models/sesion.dart';
import '../services/aes_crypto.dart';
import '../services/contacts_service.dart';
import '../services/cuenta_nube.dart';
import 'contacto_form_screen.dart';
import 'detalle_screen.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  final Sesion sesion;
  const HomeScreen({super.key, required this.sesion});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ContactsService _servicio;
  AesCrypto? _aes; // llave derivada de la palabra clave (null = sin configurar)

  bool _cargando = true;
  String? _progreso;
  String? _error;

  List<Contacto> _contactos = []; // todos los contactos
  List<Etiqueta> _etiquetas = [];
  String? _etiquetaSeleccionada; // null = todas
  String _busqueda = '';

  Sesion get _s => widget.sesion;

  @override
  void initState() {
    super.initState();
    _servicio = ContactsService(_s.cliente);
    if (_s.palabra != null) _aes = AesCrypto.desdeFrase(_s.palabra!);
    _recargar();
  }

  Future<void> _recargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await Future.wait([
        _servicio.obtenerContactos(),
        _servicio.obtenerEtiquetas(),
      ]);
      setState(() {
        _contactos = r[0] as List<Contacto>;
        _etiquetas = r[1] as List<Etiqueta>;
      });
    } catch (e) {
      setState(() => _error = 'No se pudieron cargar los contactos: $e');
    } finally {
      setState(() => _cargando = false);
    }
  }

  void _irAlAcceso() {
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  Future<void> _cerrarSesionGoogle() async {
    await _s.auth.cerrarSesion();
    _irAlAcceso();
  }

  /// Contactos cuyos datos cifrados no abre la palabra clave actual.
  int get _conOtraPalabra => _aes == null
      ? 0
      : _contactos
          .where((c) =>
              c.datos.any((d) => d.estaCifrado && d.descifrar(_aes!) == null))
          .length;

  /// Devuelve la llave; si aún no hay palabra clave, la pide (como la primera
  /// vez), comprueba que abra lo ya cifrado y la guarda en la cuenta.
  Future<AesCrypto?> _obtenerLlave() async {
    if (_aes != null) return _aes;
    final palabra = (await _pedirTexto(
      'Llave de acceso',
      'Llave de acceso',
      'Con esta llave se cifran y descifran tus datos (AES de 128 bits). '
          'Se guarda en tu cuenta para todos tus dispositivos.',
    ))
        ?.trim();
    if (palabra == null || palabra.isEmpty) return null;
    final aes = AesCrypto.desdeFrase(palabra);
    final cifrados =
        _contactos.expand((c) => c.datos).where((d) => d.estaCifrado);
    if (cifrados.isNotEmpty && !cifrados.any((d) => d.descifrar(aes) != null)) {
      _mensaje('Esa llave de acceso no descifra los datos que ya están cifrados en '
          'Gmail. Escribe la que usaste antes.');
      return null;
    }
    try {
      final cuenta = CuentaApp.conPalabra(_s.cuenta, _s.password, palabra);
      await _s.nube.guardar(cuenta);
      _s.cuenta = cuenta;
    } catch (e) {
      _mensaje('No se pudo guardar la llave de acceso en tu cuenta: $e');
    }
    _s.palabra = palabra;
    setState(() => _aes = aes);
    return aes;
  }

  // ---------------------------------------------------------- palabra clave

  Future<void> _verPalabraClave() async {
    final aes = await _obtenerLlave();
    if (aes == null || !mounted) return;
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
        title: const Text('Llave de acceso'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              campo('Llave de acceso', _s.palabra ?? ''),
              campo('Llave privada AES-128 (hex, 128 bits)', aes.llaveHex),
              Text(
                'La llave AES se genera a partir de tu llave de acceso con PBKDF2-HMAC-SHA256 '
                '(10 000 iteraciones). No está escrita en el código: la llave de acceso '
                'se guarda en la carpeta oculta de la app en tu Google Drive, '
                'cifrada con tu contraseña, y sirve en todos tus dispositivos.',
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

  Future<String?> _pedirTexto(String titulo, String etiqueta, String ayuda) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(ayuda),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(labelText: etiqueta),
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

  /// Cambia la palabra clave: vuelve a cifrar en Gmail todo lo que estaba
  /// cifrado con la palabra anterior y guarda la nueva en la cuenta.
  Future<void> _cambiarPalabra() async {
    if (_aes == null) {
      await _obtenerLlave();
      return;
    }
    final nueva = (await _pedirTexto(
      'Cambiar llave de acceso',
      'Nueva llave de acceso',
      'Llave actual: ${_s.palabra}\n\nLos datos ya cifrados en Gmail se '
          'volverán a cifrar con la nueva llave.',
    ))
        ?.trim();
    if (nueva == null || nueva.isEmpty || nueva == _s.palabra) return;

    final viejo = _aes!;
    final nuevoAes = AesCrypto.desdeFrase(nueva);
    final cifrados =
        _contactos.where((c) => c.datos.any((d) => d.estaCifrado)).toList();

    var fallos = 0;
    if (cifrados.isNotEmpty) {
      fallos = await _procesar(
        cifrados,
        (c) => Contacto.transformarNotas(
          c.notas,
          (v) => v.startsWith(prefijoCifrado)
              ? '$prefijoCifrado${nuevoAes.cifrar(viejo.descifrar(v.substring(prefijoCifrado.length)))}'
              : v,
        ),
        'Volviendo a cifrar',
      );
    }

    try {
      final cuenta = CuentaApp.conPalabra(_s.cuenta, _s.password, nueva);
      await _s.nube.guardar(cuenta);
      _s.cuenta = cuenta;
      _s.palabra = nueva;
      setState(() => _aes = nuevoAes);
      _mensaje(fallos == 0
          ? 'Llave de acceso cambiada'
          : 'Llave cambiada; $fallos contacto(s) estaban cifrados con otra '
              'llave y no se pudieron volver a cifrar');
    } catch (e) {
      _mensaje('No se pudo guardar la llave nueva: $e');
    }
  }

  // ------------------------------------------------- indicador de cifrado

  /// Cambia el indicador que marca los datos a cifrar (por defecto "**").
  Future<void> _cambiarMarcador() async {
    final ctrl = TextEditingController(text: Marcador.actual);
    String? error;
    final nuevo = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Indicador de cifrado'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Las líneas de las notas que lleven este indicador se '
                  'cifran. Ahora es: ${Marcador.actual}\n\n'
                  'Ejemplo con "##": user##[Daniel]'),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 18),
                decoration: InputDecoration(
                  labelText: 'Nuevo indicador',
                  errorText: error,
                ),
                onChanged: (_) => setD(() => error = null),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => setD(() => ctrl.text = Marcador.porDefecto),
                child: const Text('Usar **')),
            FilledButton(
              onPressed: () {
                final v = ctrl.text.trim();
                final e = Marcador.validar(v);
                if (e != null) {
                  setD(() => error = e);
                } else {
                  Navigator.pop(ctx, v);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (nuevo == null || nuevo == Marcador.actual) return;

    final viejo = Marcador.actual;
    final conDatos = _contactos.where((c) => c.tieneDatosProtegidos).toList();
    var actualizarNotas = false;
    if (conDatos.isNotEmpty) {
      actualizarNotas = await _confirmar(
        'Actualizar tus contactos',
        '${conDatos.length} contacto(s) usan "$viejo" en sus notas. ¿Cambiarlo '
            'por "$nuevo" en Gmail? Si no, esos datos dejarán de reconocerse '
            'hasta que vuelvas a usar "$viejo".',
      );
    }

    var fallos = 0;
    if (actualizarNotas) {
      fallos = await _procesar(
        conDatos,
        (c) => Contacto.cambiarMarcador(c.notas, viejo, nuevo),
        'Cambiando indicador',
      );
    }

    try {
      final cuenta = CuentaApp.conMarcador(_s.cuenta, nuevo);
      await _s.nube.guardar(cuenta);
      _s.cuenta = cuenta;
    } catch (e) {
      _mensaje('No se pudo guardar el indicador en tu cuenta: $e');
      return;
    }
    Marcador.usar(nuevo);
    await _recargar();
    _mensaje(fallos == 0
        ? 'Indicador cambiado a "$nuevo"'
        : 'Indicador cambiado; $fallos contacto(s) no se pudieron actualizar');
  }

  // ------------------------------------------- cifrar / descifrar en Gmail

  Future<void> _cifrarEnGoogle() async {
    final pendientes =
        _contactos.where((c) => c.tieneDatosProtegidos && !c.todoCifrado).toList();
    if (pendientes.isEmpty) {
      _mensaje('Todos los contactos ya están cifrados en Gmail');
      return;
    }
    final aes = await _obtenerLlave();
    if (aes == null) return;
    if (!await _confirmar(
        'Cifrar en Gmail',
        'Se cifrarán los datos ${Marcador.actual} de ${pendientes.length} contacto(s) en tu '
            'cuenta de Google. En Gmail solo se verá el texto cifrado.')) {
      return;
    }
    final f = await _procesar(pendientes, (c) => c.notasCifradas(aes), 'Cifrando');
    _mensaje(f == 0 ? 'Datos cifrados en Gmail' : '$f contacto(s) fallaron');
  }

  Future<void> _descifrarEnGoogle() async {
    final cifrados =
        _contactos.where((c) => c.datos.any((d) => d.estaCifrado)).toList();
    if (cifrados.isEmpty) {
      _mensaje('No hay datos cifrados en Gmail');
      return;
    }
    final aes = await _obtenerLlave();
    if (aes == null) return;
    if (!await _confirmar(
        'Quitar cifrado en Gmail',
        'Los datos ${Marcador.actual} de ${cifrados.length} contacto(s) volverán a verse en '
            'texto plano en tu cuenta de Google.')) {
      return;
    }
    final f =
        await _procesar(cifrados, (c) => c.notasDescifradas(aes), 'Descifrando');
    _mensaje(f == 0 ? 'Cifrado quitado en Gmail' : '$f contacto(s) fallaron');
  }

  /// Actualiza las notas de cada contacto; devuelve cuántos fallaron.
  Future<int> _procesar(List<Contacto> lista,
      String Function(Contacto) nuevasNotas, String accion) async {
    var fallos = 0;
    setState(() => _cargando = true);
    for (var i = 0; i < lista.length; i++) {
      final c = lista[i];
      setState(() => _progreso = '$accion ${i + 1} de ${lista.length}: ${c.nombre}');
      try {
        final actualizado = await _servicio.actualizarNotas(c, nuevasNotas(c));
        final idx = _contactos.indexWhere((x) => x.resourceName == c.resourceName);
        if (idx >= 0) _contactos[idx] = actualizado;
      } catch (_) {
        fallos++;
      }
    }
    setState(() {
      _cargando = false;
      _progreso = null;
    });
    return fallos;
  }

  // --------------------------------------------------------------- contactos

  Future<void> _abrirFormulario([Contacto? c]) async {
    final aes = await _obtenerLlave();
    if (aes == null || !mounted) return;
    final guardado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ContactoFormScreen(
          contacto: c,
          etiquetas: _etiquetas,
          aes: aes,
          servicio: _servicio,
        ),
      ),
    );
    if (guardado == true) {
      _mensaje(c == null ? 'Contacto creado' : 'Contacto actualizado');
      await _recargar();
    }
  }

  Future<void> _abrirDetalle(Contacto c) async {
    final r = await Navigator.push<String>(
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
    if (r == 'editar') await _abrirFormulario(c);
  }

  // ------------------------------------------------------------------ utils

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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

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

  // ------------------------------------------------------------------ vista

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contactos Seguros'),
        actions: [
          IconButton(
            tooltip: 'Recargar',
            icon: const Icon(Icons.refresh),
            onPressed: _cargando ? null : _recargar,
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
                  _cambiarPalabra();
                case 'marcador':
                  _cambiarMarcador();
                case 'bloquear':
                  _irAlAcceso();
                case 'salir':
                  _cerrarSesionGoogle();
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
                      title: Text('Ver llave de acceso'))),
              PopupMenuItem(
                  value: 'llave',
                  child: ListTile(
                      leading: Icon(Icons.key),
                      title: Text('Cambiar llave de acceso'))),
              PopupMenuItem(
                  value: 'marcador',
                  child: ListTile(
                      leading: Icon(Icons.tag),
                      title: Text('Cambiar indicador de cifrado'))),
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
      ),
      floatingActionButton: _cargando
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _abrirFormulario(),
              icon: const Icon(Icons.person_add),
              label: const Text('Nuevo contacto'),
            ),
      body: _cuerpo(),
    );
  }

  Widget _cuerpo() {
    final tema = Theme.of(context);
    if (_cargando && _progreso == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: tema.colorScheme.error)),
            const SizedBox(height: 12),
            FilledButton(onPressed: _recargar, child: const Text('Reintentar')),
          ]),
        ),
      );
    }

    final lista = _filtrados;
    final sinCifrar =
        _contactos.where((c) => c.tieneDatosProtegidos && !c.todoCifrado).length;
    final otraPalabra = _conOtraPalabra;
    return Column(
      children: [
        if (_progreso != null) ...[
          const LinearProgressIndicator(),
          Padding(padding: const EdgeInsets.all(8), child: Text(_progreso!)),
        ],
        if (sinCifrar > 0 && _progreso == null)
          MaterialBanner(
            content: Text(
                '$sinCifrar contacto(s) tienen datos ${Marcador.actual} sin cifrar en Gmail.'),
            leading: const Icon(Icons.warning_amber),
            actions: [
              TextButton(
                onPressed: _cargando ? null : _cifrarEnGoogle,
                child: const Text('Cifrar ahora'),
              ),
            ],
          ),
        if (otraPalabra > 0 && _progreso == null)
          MaterialBanner(
            content: Text('$otraPalabra contacto(s) están cifrados con otra '
                'llave de acceso y no se pueden descifrar con la actual.'),
            leading: Icon(Icons.key_off, color: tema.colorScheme.error),
            actions: [
              TextButton(
                onPressed: _verPalabraClave,
                child: const Text('Ver llave'),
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
                  padding: const EdgeInsets.only(bottom: 88),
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
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (c.tieneDatosProtegidos)
                            Icon(Icons.lock,
                                color: c.todoCifrado
                                    ? Colors.green
                                    : Colors.orange),
                          IconButton(
                            tooltip: 'Editar',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _abrirFormulario(c),
                          ),
                        ],
                      ),
                      onTap: () => _abrirDetalle(c),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
