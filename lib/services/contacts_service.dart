import 'package:googleapis/people/v1.dart';
import 'package:http/http.dart' as http;

import '../models/contacto.dart';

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
