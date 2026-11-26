import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:serenity_app/servicces/firestore_service.dart';

// La misma regla que `codigoVencido` en functions/index.js. Lo que importa
// cuidar: un perfil LIBERADO (uid_nino null) nunca vence, porque guarda la
// configuración de una familia.
void main() {
  final creado = DateTime(2026, 11, 6, 10, 0);
  final ts = Timestamp.fromDate(creado);

  test('perfil recién creado vence a los 10 minutos', () {
    final v = FirestoreService.vencimientoCodigo(
        {'uid_nino': 'B', 'id_padre': null, 'creado_en': ts});
    expect(v, creado.add(const Duration(minutes: 10)));
  });

  test('vinculado, liberado o sin fecha: no vence', () {
    expect(FirestoreService.vencimientoCodigo(
        {'uid_nino': 'B', 'id_padre': 'A', 'creado_en': ts}), isNull);
    expect(FirestoreService.vencimientoCodigo(
        {'uid_nino': null, 'id_padre': null, 'creado_en': ts}), isNull);
    expect(FirestoreService.vencimientoCodigo(
        {'uid_nino': 'B', 'id_padre': null}), isNull);
  });
}
