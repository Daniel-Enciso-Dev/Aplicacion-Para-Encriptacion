import 'package:flutter/material.dart';

import '../services/almacen_seguro.dart';
import 'home_screen.dart';

/// Pantalla de acceso: la primera vez crea la cuenta local (usuario y
/// contraseña); después solo deja entrar con esos datos.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usuario = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();

  bool _cargando = true;
  bool _hayCuenta = false;
  bool _recordar = false;
  bool _verPass = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    final hay = await AlmacenSeguro.hayCuenta();
    if (hay) {
      _usuario.text = await AlmacenSeguro.usuario() ?? '';
      final recordada = await AlmacenSeguro.passwordRecordada();
      if (recordada != null) {
        _pass.text = recordada;
        _recordar = true;
      }
    }
    setState(() {
      _hayCuenta = hay;
      _cargando = false;
    });
  }

  Future<void> _continuar() async {
    final u = _usuario.text.trim();
    final p = _pass.text;
    setState(() => _error = null);

    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Escribe tu usuario y contraseña');
      return;
    }

    setState(() => _cargando = true);
    if (!_hayCuenta) {
      if (p.length < 4) {
        setState(() {
          _cargando = false;
          _error = 'La contraseña debe tener al menos 4 caracteres';
        });
        return;
      }
      if (p != _pass2.text) {
        setState(() {
          _cargando = false;
          _error = 'Las contraseñas no coinciden';
        });
        return;
      }
      await AlmacenSeguro.crearCuenta(u, p);
    } else if (!await AlmacenSeguro.verificar(u, p)) {
      setState(() {
        _cargando = false;
        _error = 'Usuario o contraseña incorrectos';
      });
      return;
    }

    await AlmacenSeguro.recordar(_recordar, p);
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  Future<void> _olvide() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Olvidaste tu contraseña?'),
        content: const Text(
            'Se borrará la cuenta de esta app y la palabra clave guardada en '
            'este dispositivo. Tus contactos de Google no se tocan, pero si '
            'tienen datos cifrados necesitarás volver a escribir la misma '
            'palabra clave para verlos.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Borrar y crear otra')),
        ],
      ),
    );
    if (ok != true) return;
    await AlmacenSeguro.borrarTodo();
    _usuario.clear();
    _pass.clear();
    _pass2.clear();
    setState(() {
      _hayCuenta = false;
      _recordar = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: _cargando
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.lock_person,
                          size: 72, color: tema.colorScheme.primary),
                      const SizedBox(height: 12),
                      Text('Contactos Seguros',
                          textAlign: TextAlign.center,
                          style: tema.textTheme.headlineSmall),
                      const SizedBox(height: 4),
                      Text(
                        _hayCuenta
                            ? 'Inicia sesión para abrir la app'
                            : 'Crea tu usuario y contraseña para proteger la app',
                        textAlign: TextAlign.center,
                        style: tema.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        controller: _usuario,
                        decoration: const InputDecoration(
                          labelText: 'Usuario',
                          prefixIcon: Icon(Icons.person),
                          border: OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pass,
                        obscureText: !_verPass,
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          prefixIcon: const Icon(Icons.password),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: Icon(_verPass
                                ? Icons.visibility_off
                                : Icons.visibility),
                            onPressed: () =>
                                setState(() => _verPass = !_verPass),
                          ),
                        ),
                        onSubmitted: (_) => _hayCuenta ? _continuar() : null,
                      ),
                      if (!_hayCuenta) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _pass2,
                          obscureText: !_verPass,
                          decoration: const InputDecoration(
                            labelText: 'Confirmar contraseña',
                            prefixIcon: Icon(Icons.password),
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _continuar(),
                        ),
                      ],
                      const SizedBox(height: 4),
                      CheckboxListTile(
                        value: _recordar,
                        onChanged: (v) => setState(() => _recordar = v ?? false),
                        title: const Text('Recordar contraseña'),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(_error!,
                              style: TextStyle(color: tema.colorScheme.error)),
                        ),
                      FilledButton(
                        onPressed: _continuar,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(_hayCuenta ? 'Entrar' : 'Crear cuenta'),
                        ),
                      ),
                      if (_hayCuenta)
                        TextButton(
                          onPressed: _olvide,
                          child: const Text('¿Olvidaste tu contraseña?'),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
