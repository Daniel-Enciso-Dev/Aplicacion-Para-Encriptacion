import 'package:flutter/material.dart';

import 'screens/login_screen.dart';

void main() => runApp(const ContactosSegurosApp());

class ContactosSegurosApp extends StatelessWidget {
  const ContactosSegurosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Contactos Seguros',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFE91E63),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}
