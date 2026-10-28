import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  // La lista del día (23-10-2026): la llave decide si se vuelve a bajar el
  // catálogo (~850 lecturas) o se usa la guardada.
  group('lista del día', () {
    String clave({List<String> cats = const ['cat_1', 'cat_2'],
        List<String> yt = const [], DateTime? d}) =>
        VideosNinoService.claveDeCache(
          dia: d ?? dia, rangoEdad: '6-9', categorias: cats,
          youtubers: yt, canales: const [], maxVideosPorCanal: 100,
        );

    test('el mismo conjunto en otro orden es la misma llave', () {
      expect(clave(cats: ['cat_2', 'cat_1']), clave());
    });

    test('cambiar categorías, youtubers o el día cambia la llave', () {
      expect(clave(cats: ['cat_1']), isNot(clave()));
      expect(clave(yt: ['UCx']), isNot(clave()));
      expect(clave(d: dia.add(const Duration(days: 1))), isNot(clave()));
    });

    test('se guarda y se recupera solo con la misma llave', () async {
      SharedPreferences.setMockInitialValues({});
      final datos = VideosDelNino(
        catalogo: catalogo.take(3).toList(), youtubers: youtubers.take(1).toList(),
        canalesPadre: const [], rangoEdad: '6-9', categorias: const [], ninoId: 'nino1',
      );
      await CacheListaVideos.guardar('nino1', clave(), datos);
      final leida = await CacheListaVideos.leer('nino1', clave());
      expect(ids(leida!.catalogo), ids(datos.catalogo));
      expect(ids(leida.youtubers), ids(datos.youtubers));
      expect(await CacheListaVideos.leer('nino1', clave(cats: ['cat_9'])), isNull);
      expect(await CacheListaVideos.leer('otro_nino', clave()), isNull);
    });

    // Lo que más importa del orden: 1 del padre, 2 del catálogo, 1 youtuber.
    // La lista guardada no puede alterarlo: guarda los ingredientes, y el
    // orden se calcula después con la misma función.
    test('la lista guardada da EXACTAMENTE el mismo orden 1-2-1', () async {
      SharedPreferences.setMockInitialValues({});
      final padre = [for (var i = 0; i < 6; i++) v('p$i', 'canal_padre')];
      final original = VideosDelNino(
        catalogo: catalogo, youtubers: youtubers, canalesPadre: padre,
        rangoEdad: '6-9', categorias: const [], ninoId: 'nino1',
      );
      await CacheListaVideos.guardar('nino1', clave(), original);
      final g = (await CacheListaVideos.leer('nino1', clave()))!;
      final desdeCache = VideosDelNino(
        catalogo: g.catalogo, youtubers: g.youtubers, canalesPadre: g.canalesPadre,
        rangoEdad: '6-9', categorias: const [], ninoId: 'nino1',
      );

      final a = VideosNinoService.ordenDeReproduccion(original, dia: dia);
      final b = VideosNinoService.ordenDeReproduccion(desdeCache, dia: dia);
      expect(ids(b), ids(a));
      for (var vuelta = 0; vuelta < 6; vuelta++) {
        expect(
          [for (var k = 0; k < 4; k++) b[vuelta * 4 + k]['origen']],
          ['canal_padre', 'catalogo', 'catalogo', 'youtuber'],
        );
      }
    });
  });

  // Filtro de palabras del padre (27-10-2026).
  group('palabras bloqueadas', () {
    String? b(String titulo, List<String> p) =>
        VideosNinoService.palabraQueBloquea(titulo, p);

    test('atrapa la palabra y sus parecidas, sin tildes ni mayúsculas', () {
      expect(b('¿Por qué hubo GUERRAS en Europa?', ['guerra']), 'guerra');
      expect(b('El guerrero ninja', ['guerra']), 'guerra');
      expect(b('Mi viaje a Japón', ['viaje']), 'viaje');
      expect(b('Viajeros del tiempo', ['viaje']), 'viaje');
      expect(b('Canción del VIAJÉ', ['viaje']), 'viaje');
      expect(b('La segunda guerra mundial', ['segunda guerra']), 'segunda guerra');
    });

    test('no atrapa lo que no tiene que ver', () {
      expect(b('Aprende los colores', ['guerra']), isNull);
      expect(b('Un día en la playa', ['viaje']), isNull);
      expect(b('La guerra de agua', ['segunda guerra']), isNull);
      expect(b('Cualquier cosa', const []), isNull);
    });

    test('filtrar no desordena el resto, y lo permitido vuelve', () {
      final cat = [
        for (var i = 0; i < 20; i++)
          {...v('c$i', 'catalogo'), 'titulo': i % 5 == 0 ? 'video de guerra $i' : 'video $i'},
      ];
      List<String> orden({Set<String> permitidos = const {}}) =>
          ids(VideosNinoService.ordenarPorOrigen(
            ninoId: 'n', catalogo: cat, canalesPadre: const [], youtubers: const [],
            palabrasBloqueadas: const ['guerra'], permitidos: permitidos, dia: dia,
          ));
      final base = ids(VideosNinoService.ordenarPorOrigen(
          ninoId: 'n', catalogo: cat, canalesPadre: const [], youtubers: const [], dia: dia));
      final filtrada = orden();
      expect(filtrada, base.where((id) => !['c0', 'c5', 'c10', 'c15'].contains(id)));
      expect(orden(permitidos: {'c5'}).contains('c5'), isTrue);
    });
  });

  test('lo que el padre manda "de primero" sale justo después del actual', () {
    final actual = [for (final x in 'abcdef'.split('')) v(x, 'catalogo')];
    final nueva = [for (final x in 'fabcde'.split('')) v(x, 'catalogo')];
    // El niño va en "c"; el padre sube "a", que ya había visto.
    final r = VideosNinoService.fusionarEnCurso(
        actual: actual, indice: 2, nueva: nueva, subirTrasActual: ['a']);
    expect(ids(r.lista).sublist(r.indice, r.indice + 2), ['c', 'a']);
    expect(ids(r.lista).where((x) => x == 'a').length, 1);
  });
}
