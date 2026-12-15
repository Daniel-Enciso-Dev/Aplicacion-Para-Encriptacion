import 'package:googleapis/people/v1.dart';
import 'package:http/http.dart' as http;

import '../models/contacto.dart';

/// Datos que se capturan en el formulario de contacto.
class DatosContacto {
  final String nombre;
  final String apellido;
  final List<String> telefonos;
  final List<String> correos;
  final String notas; // ya con los valores ** cifrados
  final Set<String> etiquetas; // resourceName de etiquetas del usuario

  DatosContacto({
    required this.nombre,
    required this.apellido,
    required this.telefonos,
    required this.correos,
    required this.notas,
    required this.etiquetas,
  });
}

class Etiqueta {
  final String resourceName;
  final String nombre;
  Etiqueta(this.resourceName, this.nombre);
}

/// Lee contactos y etiquetas desde Google People API.
class ContactsService {
  final PeopleServiceApi _api;
  static const _campos =
      'names,emailAddresses,phoneNumbers,biographies,memberships,photos';

  ContactsService(http.Client cliente) : _api = PeopleServiceApi(cliente);

  /// Etiquetas creadas por el usuario (las de "Etiquetas" en Google Contactos).
  Future<List<Etiqueta>> obtenerEtiquetas() async {
    final res = await _api.contactGroups.list(pageSize: 200);
    return (res.contactGroups ?? [])
        .where((g) => g.groupType == 'USER_CONTACT_GROUP')
        .map((g) => Etiqueta(g.resourceName!, g.formattedName ?? g.name ?? ''))
        .toList()
      ..sort((a, b) => a.nombre.compareTo(b.nombre));
  }

  /// Todos los contactos (con paginación).
  Future<List<Contacto>> obtenerContactos() async {
    final contactos = <Contacto>[];
    String? token;
    do {
      final res = await _api.people.connections.list(
        'people/me',
        personFields: _campos,
        pageSize: 1000,
        pageToken: token,
      );
      for (final p in res.connections ?? <Person>[]) {
        contactos.add(_convertir(p));
      }
      token = res.nextPageToken;
    } while (token != null && token.isNotEmpty);

    contactos.sort(
        (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
    return contactos;
  }

  /// Reemplaza las notas de un contacto en Google y devuelve el contacto actualizado.
  Future<Contacto> actualizarNotas(Contacto c, String nuevasNotas) async {
    final persona = Person(
      etag: c.etag,
      biographies: [Biography(value: nuevasNotas, contentType: 'TEXT_PLAIN')],
    );
    final actualizado = await _api.people.updateContact(
      persona,
      c.resourceName,
      updatePersonFields: 'biographies',
      personFields: _campos,
    );
    return _convertir(actualizado);
  }

  static Membership _grupo(String id) => Membership(
      contactGroupMembership:
          ContactGroupMembership(contactGroupResourceName: id));

  Person _persona(DatosContacto d, {String? etag, required List<String> grupos}) =>
      Person(
        etag: etag,
        names: (d.nombre.isEmpty && d.apellido.isEmpty)
            ? []
            : [Name(givenName: d.nombre, familyName: d.apellido)],
        phoneNumbers: [for (final t in d.telefonos) PhoneNumber(value: t)],
        emailAddresses: [for (final e in d.correos) EmailAddress(value: e)],
        biographies: d.notas.trim().isEmpty
            ? []
            : [Biography(value: d.notas, contentType: 'TEXT_PLAIN')],
        memberships: [for (final g in grupos) _grupo(g)],
      );

  /// Crea un contacto nuevo en Google Contactos.
  Future<void> crearContacto(DatosContacto d) async {
    await _api.people.createContact(
      _persona(d, grupos: ['contactGroups/myContacts', ...d.etiquetas]),
      personFields: _campos,
    );
  }

  /// Modifica un contacto. [idsEtiquetasUsuario] son todas las etiquetas del
  /// usuario: las del sistema (myContacts, starred…) se conservan tal cual.
  Future<void> editarContacto(
      Contacto c, DatosContacto d, Set<String> idsEtiquetasUsuario) async {
    final grupos = <String>{
      ...c.grupos.where((g) => !idsEtiquetasUsuario.contains(g)),
      ...d.etiquetas,
    };
    if (grupos.isEmpty) grupos.add('contactGroups/myContacts');
    await _api.people.updateContact(
      _persona(d, etag: c.etag, grupos: grupos.toList()),
      c.resourceName,
      updatePersonFields:
          'names,phoneNumbers,emailAddresses,biographies,memberships',
      personFields: _campos,
    );
  }

  Contacto _convertir(Person p) {
    final notas = (p.biographies != null && p.biographies!.isNotEmpty)
        ? (p.biographies!.first.value ?? '')
        : '';
    final foto = (p.photos != null && p.photos!.isNotEmpty && p.photos!.first.default_ != true)
        ? p.photos!.first.url
        : null;
    final nombre = (p.names != null && p.names!.isNotEmpty)
        ? p.names!.first.displayName
        : null;
    final correos = [
      for (final e in p.emailAddresses ?? <EmailAddress>[])
        if (e.value != null) e.value!
    ];
    final telefonos = [
      for (final t in p.phoneNumbers ?? <PhoneNumber>[])
        if (t.value != null) t.value!
    ];
    return Contacto(
      resourceName: p.resourceName!,
      etag: p.etag,
      notas: notas,
      nombre: nombre ??
          (correos.isNotEmpty
              ? correos.first
              : (telefonos.isNotEmpty ? telefonos.first : '(sin nombre)')),
      nombrePila: (p.names != null && p.names!.isNotEmpty)
          ? (p.names!.first.givenName ?? '')
          : '',
      apellido: (p.names != null && p.names!.isNotEmpty)
          ? (p.names!.first.familyName ?? '')
          : '',
      fotoUrl: foto,
      correos: correos,
      telefonos: telefonos,
      grupos: [
        for (final m in p.memberships ?? <Membership>[])
          if (m.contactGroupMembership?.contactGroupResourceName != null)
            m.contactGroupMembership!.contactGroupResourceName!
      ],
    );
  }
}
