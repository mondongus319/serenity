import 'package:flutter_test/flutter_test.dart';
import 'package:serenity_app/servicces/videos_nino_service.dart';

// La edición del padre (fijar y quitar) se aplica DESPUÉS de barajar. Estas
// pruebas cuidan justo eso: si alguien la moviera antes, quitar un video
// rebarajaría la lista entera y el padre vería saltar todo de sitio.
void main() {
  Map<String, dynamic> v(String id, String origen) =>
      {'video_id': id, 'origen': origen, '_cat_id': 'cat_${id.hashCode % 3}'};

  final catalogo = [for (var i = 0; i < 30; i++) v('c$i', 'catalogo')];
  final youtubers = [for (var i = 0; i < 8; i++) v('y$i', 'youtuber')];
  final dia = DateTime(2026, 10, 14);

  List<String> ids(List<Map<String, dynamic>> l) =>
      l.map((e) => e['video_id'] as String).toList();

  List<String> ordenar({List<String> fijados = const [], Set<String> ocultos = const {}}) =>
      ids(VideosNinoService.ordenarPorOrigen(
        ninoId: 'nino1',
        catalogo: catalogo,
        canalesPadre: const [],
        youtubers: youtubers,
        fijados: fijados,
        ocultos: ocultos,
        dia: dia,
      ));

  test('quitar un video no mueve a los demás', () {
    final base = ordenar();
    final quitado = base[5];
    expect(ordenar(ocultos: {quitado}), [...base]..remove(quitado));
  });

  test('los fijados salen primero, en el orden del padre', () {
    final base = ordenar();
    final fijados = [base[20], base[3]];
    final r = ordenar(fijados: fijados);
    expect(r.take(2), fijados);
    expect(r.skip(2), base.where((e) => !fijados.contains(e)));
  });

  group('fusionarEnCurso', () {
    final actual = [for (final x in 'abcdef'.split('')) v(x, 'catalogo')];

    test('el video en pantalla y lo ya visto no se mueven', () {
      final nueva = [for (final x in 'xfbyac'.split('')) v(x, 'catalogo')];
      final r = VideosNinoService.fusionarEnCurso(
          actual: actual, indice: 2, nueva: nueva);
      // a y b ya vistos, c en pantalla; después lo nuevo sin repetir.
      expect(ids(r.lista), ['a', 'b', 'c', 'x', 'f', 'y']);
      expect(r.indice, 2);
    });

    test('un video quitado en pantalla termina, y sale de lo visto', () {
      final nueva = [for (final x in 'bdef'.split('')) v(x, 'catalogo')];
      final r = VideosNinoService.fusionarEnCurso(
          actual: actual, indice: 2, nueva: nueva);
      expect(ids(r.lista), ['b', 'c', 'd', 'e', 'f']);
      expect(r.indice, 1);
    });
  });

  test('un fijado que ya no existe o está quitado se ignora', () {
    final base = ordenar();
    final r = ordenar(fijados: ['no_existe', base[7]], ocultos: {base[7]});
    expect(r, [...base]..remove(base[7]));
  });

  // Auditoría 22-10-2026: el ciclo 1-2-1 y que padre e hijo vean lo mismo.
  group('orden de reproducción', () {
    final padre = [for (var i = 0; i < 6; i++) v('p$i', 'canal_padre')];

    test('ciclo 1-2-1: 1 canal del padre, 2 catálogo, 1 youtuber', () {
      final r = VideosNinoService.ordenarPorOrigen(
        ninoId: 'nino1',
        catalogo: catalogo,
        canalesPadre: padre,
        youtubers: youtubers,
        dia: dia,
      );
      // Mientras ningún origen se agote (6 del padre, 8 youtubers → 6 vueltas).
      for (var vuelta = 0; vuelta < 6; vuelta++) {
        final b = vuelta * 4;
        expect(
          [for (var k = 0; k < 4; k++) r[b + k]['origen']],
          ['canal_padre', 'catalogo', 'catalogo', 'youtuber'],
          reason: 'vuelta $vuelta',
        );
      }
    });

    test('padre e hijo llegan al mismo orden aunque las listas lleguen distinto', () {
      final datos = VideosDelNino(
        catalogo: catalogo, youtubers: youtubers, canalesPadre: padre,
        rangoEdad: '6-9', categorias: const [], ninoId: 'nino1',
      );
      // El hijo rearma desde un mapa: mismas listas, otro orden de entrada.
      final datosHijo = VideosDelNino(
        catalogo: catalogo.reversed.toList(),
        youtubers: youtubers.reversed.toList(),
        canalesPadre: padre.reversed.toList(),
        rangoEdad: '6-9', categorias: const [], ninoId: 'nino1',
      );
      expect(
        ids(VideosNinoService.ordenDeReproduccion(datos, dia: dia)),
        ids(VideosNinoService.ordenDeReproduccion(datosHijo, dia: dia)),
      );
    });

    test('otro día, otro orden (se rebaraja a diario)', () {
      final datos = VideosDelNino(
        catalogo: catalogo, youtubers: youtubers, canalesPadre: padre,
        rangoEdad: '6-9', categorias: const [], ninoId: 'nino1',
      );
      expect(
        ids(VideosNinoService.ordenDeReproduccion(datos, dia: dia)),
        isNot(ids(VideosNinoService.ordenDeReproduccion(
            datos, dia: dia.add(const Duration(days: 1))))),
      );
    });
  });
}
