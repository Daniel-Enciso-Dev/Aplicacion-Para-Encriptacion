import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';

import '../models/contacto.dart';
import '../models/sesion.dart';
import '../services/almacen_seguro.dart';
import '../services/auth_service.dart';
import '../services/cuenta_nube.dart';
import 'home_screen.dart';

enum _Fase { cargando, google, crear, entrar }

/// Pantalla de acceso.
/// 1. Inicia sesión con Google (en silencio si ya se hizo antes).
/// 2. Busca la cuenta de la app en Google Drive: si no existe la crea
///    (usuario, contraseña y palabra clave); si existe pide usuario y
///    contraseña, o la huella digital en Android.
/// Como la cuenta está en Drive, sirve igual en el teléfono y en Windows.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService();
  final _bio = LocalAuthentication();

  final _usuario = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();

  _Fase _fase = _Fase.cargando;
  String _mensajeCarga = 'Conectando con Google…';
  http.Client? _cliente;
  CuentaNube? _nube;
  Map<String, dynamic>? _cuenta;

  bool _recordar = false;
  bool _usarHuella = false;
  bool _huellaDisponible = false;
  bool _verPass = false;
  String? _error;

  bool get _android => Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _arrancar();
  }

  void _cargando(String texto) => setState(() {
        _fase = _Fase.cargando;
        _mensajeCarga = texto;
        _error = null;
      });

  Future<void> _arrancar() async {
    _cargando('Conectando con Google…');
    final c = await _auth.iniciarSilencioso();
    if (c == null) {
      setState(() => _fase = _Fase.google);
      return;
    }
    await _conCliente(c);
  }

  Future<void> _conGoogle() async {
    _cargando('Iniciando sesión con Google…');
    try {
      await _conCliente(await _auth.iniciarSesion());
    } catch (e) {
      setState(() {
        _fase = _Fase.google;
        _error = e.toString();
      });
    }
  }

  Future<void> _conCliente(http.Client c) async {
    _cargando('Buscando tu cuenta…');
    _cliente = c;
    _nube = CuentaNube(c);
    try {
      _cuenta = await _nube!.leer();
    } catch (e) {
      setState(() {
        _fase = _Fase.google;
        _error = 'No se pudo leer tu cuenta en Google Drive: $e';
      });
      return;
    }

    if (_cuenta == null) {
      setState(() => _fase = _Fase.crear);
      return;
    }

    _usuario.text = _cuenta!['usuario'] as String? ?? '';
    final recordada = await AlmacenSeguro.passwordRecordada();
    if (recordada != null) {
      _pass.text = recordada;
      _recordar = true;
    }
    if (_android) {
      final guardada = await AlmacenSeguro.passwordHuella();
      _usarHuella = guardada != null;
      try {
        _huellaDisponible = await _bio.isDeviceSupported() &&
            await _bio.canCheckBiometrics;
      } catch (_) {
        _huellaDisponible = false;
      }
    }
    setState(() => _fase = _Fase.entrar);
    if (_usarHuella && _huellaDisponible) _entrarConHuella();
  }

  // ------------------------------------------------------------ crear cuenta

  Future<void> _crear() async {
    final u = _usuario.text.trim(), p = _pass.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Escribe tu usuario y contraseña');
      return;
    }
    if (p.length < 4) {
      setState(() => _error = 'La contraseña debe tener al menos 4 caracteres');
      return;
    }
    if (p != _pass2.text) {
      setState(() => _error = 'Las contraseñas no coinciden');
      return;
    }
    _cargando('Creando tu cuenta…');
    try {
      final cuenta = CuentaApp.crear(u, p);
      await _nube!.guardar(cuenta);
      _cuenta = cuenta;
      await _terminar(p, null);
    } catch (e) {
      setState(() {
        _fase = _Fase.crear;
        _error = 'No se pudo crear la cuenta: $e';
      });
    }
  }

  // ------------------------------------------------------------------ entrar

  Future<void> _entrar() async {
    final u = _usuario.text.trim(), p = _pass.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Escribe tu usuario y contraseña');
      return;
    }
    _cargando('Entrando…');
    final r = CuentaApp.abrir(_cuenta!, u, p);
    if (r == null) {
      setState(() {
        _fase = _Fase.entrar;
        _error = 'Usuario o contraseña incorrectos';
      });
      return;
    }
    await _terminar(p, r.palabra);
  }

  /// Entra con la huella registrada en el teléfono. La contraseña que se usa
  /// detrás es la guardada al activar la huella; si todavía no se había
  /// activado, la que está escrita o recordada en esta pantalla.
  Future<void> _entrarConHuella() async {
    setState(() => _error = null);
    final candidatas = <String>[
      if (await AlmacenSeguro.passwordHuella() case final g?) g,
      if (_pass.text.isNotEmpty) _pass.text,
      if (await AlmacenSeguro.passwordRecordada() case final r?) r,
    ];
    if (candidatas.isEmpty) {
      setState(() => _error =
          'Escribe tu contraseña una vez y toca Entrar para activar la huella');
      return;
    }

    bool ok;
    try {
      ok = await _bio.authenticate(
        localizedReason: 'Entra a Contactos Seguros con tu huella',
        options: const AuthenticationOptions(
            biometricOnly: true, stickyAuth: true),
      );
    } catch (e) {
      setState(() => _error = 'No se pudo usar la huella: $e');
      return;
    }
    if (!ok) return;

    for (final p in candidatas) {
      final r = CuentaApp.abrir(_cuenta!, _usuario.text.trim(), p);
      if (r != null) {
        _usarHuella = true;
        await _terminar(p, r.palabra);
        return;
      }
    }
    setState(() => _error =
        'Tu contraseña cambió: escríbela una vez y toca Entrar para volver a '
        'activar la huella');
  }

  Future<void> _terminar(String password, String? palabra) async {
    Marcador.usar(CuentaApp.marcador(_cuenta!));
    await AlmacenSeguro.recordar(_recordar, password);
    if (_android) {
      await AlmacenSeguro.activarHuella(
          _usarHuella && _huellaDisponible, password);
    }
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          sesion: Sesion(
            auth: _auth,
            cliente: _cliente!,
            nube: _nube!,
            cuenta: _cuenta!,
            password: password,
            palabra: palabra,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- otros

  Future<void> _olvide() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Olvidaste tu contraseña?'),
        content: const Text(
            'Se borrará la cuenta de la app (en todos tus dispositivos) y podrás '
            'crear otra. Tus contactos no se tocan, pero para ver los datos ya '
            'cifrados tendrás que poner la MISMA llave de acceso en la cuenta nueva.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Borrar cuenta')),
        ],
      ),
    );
    if (ok != true) return;
    _cargando('Borrando cuenta…');
    await _nube!.borrar();
    await AlmacenSeguro.olvidarContrasenas();
    _pass.clear();
    _pass2.clear();
    _recordar = false;
    _usarHuella = false;
    _cuenta = null;
    setState(() => _fase = _Fase.crear);
  }

  Future<void> _otraCuentaGoogle() async {
    await _auth.cerrarSesion();
    setState(() {
      _fase = _Fase.google;
      _error = null;
    });
  }

  // ------------------------------------------------------------------ vista

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.lock_person, size: 72, color: tema.colorScheme.primary),
                const SizedBox(height: 12),
                Text('Contactos Seguros',
                    textAlign: TextAlign.center,
                    style: tema.textTheme.headlineSmall),
                const SizedBox(height: 24),
                ..._contenido(tema),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: tema.colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _contenido(ThemeData tema) {
    switch (_fase) {
      case _Fase.cargando:
        return [
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 16),
          Text(_mensajeCarga, textAlign: TextAlign.center),
        ];
      case _Fase.google:
        return [
          const Text(
            'Inicia sesión con tu cuenta de Google. Ahí se guardan tus '
            'contactos y tu cuenta de la app, para usarla en el teléfono y en '
            'Windows.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _conGoogle,
            icon: const Icon(Icons.login),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Iniciar sesión con Google'),
            ),
          ),
        ];
      case _Fase.crear:
        return [
          const Text(
            'Crea tu usuario y contraseña de la app. Servirán en todos tus '
            'dispositivos con esta cuenta de Google.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          _campoUsuario(),
          const SizedBox(height: 12),
          _campoPass(_pass, 'Contraseña'),
          const SizedBox(height: 12),
          _campoPass(_pass2, 'Confirmar contraseña'),
          const SizedBox(height: 12),
          ..._opciones(),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _crear,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Crear cuenta'),
            ),
          ),
          TextButton(
              onPressed: _otraCuentaGoogle,
              child: const Text('Usar otra cuenta de Google')),
        ];
      case _Fase.entrar:
        return [
          const Text('Inicia sesión para abrir la app',
              textAlign: TextAlign.center),
          const SizedBox(height: 20),
          _campoUsuario(),
          const SizedBox(height: 12),
          _campoPass(_pass, 'Contraseña', alEnviar: _entrar),
          ..._opciones(),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _entrar,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Entrar'),
            ),
          ),
          if (_android && _huellaDisponible && _usarHuella) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _entrarConHuella,
              icon: const Icon(Icons.fingerprint),
              label: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Entrar con huella'),
              ),
            ),
          ],
          TextButton(
              onPressed: _olvide,
              child: const Text('¿Olvidaste tu contraseña?')),
          TextButton(
              onPressed: _otraCuentaGoogle,
              child: const Text('Usar otra cuenta de Google')),
        ];
    }
  }

  List<Widget> _opciones() => [
        const SizedBox(height: 4),
        CheckboxListTile(
          value: _recordar,
          onChanged: (v) => setState(() => _recordar = v ?? false),
          title: const Text('Recordar contraseña'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        if (_android && _huellaDisponible)
          CheckboxListTile(
            value: _usarHuella,
            onChanged: (v) => setState(() => _usarHuella = v ?? false),
            title: const Text('Entrar con huella digital'),
            secondary: const Icon(Icons.fingerprint),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
      ];

  Widget _campoUsuario() => TextField(
        controller: _usuario,
        decoration: const InputDecoration(
          labelText: 'Usuario',
          prefixIcon: Icon(Icons.person),
          border: OutlineInputBorder(),
        ),
        textInputAction: TextInputAction.next,
      );

  Widget _campoPass(TextEditingController c, String etiqueta,
          {VoidCallback? alEnviar}) =>
      TextField(
        controller: c,
        obscureText: !_verPass,
        decoration: InputDecoration(
          labelText: etiqueta,
          prefixIcon: const Icon(Icons.password),
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            icon: Icon(_verPass ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _verPass = !_verPass),
          ),
        ),
        onSubmitted: alEnviar == null ? null : (_) => alEnviar(),
      );
}
