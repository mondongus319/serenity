const { initializeTestEnvironment, assertSucceeds, assertFails } =
  require('@firebase/rules-unit-testing');
const fs = require('fs');

const PADRE = 'uid_padre';
const NINO  = 'uid_nino_dispositivo';   // cuenta propia del niño
const OTRO  = 'uid_intruso';

let env;
let fallos = 0, pasas = 0;

// ── Dónde está el emulador y dónde están las reglas ────────────────────────
//
// El puerto NO va fijo. `firebase emulators:exec` exporta
// FIRESTORE_EMULATOR_HOST con el host y puerto que realmente levantó, así
// que leerlo de ahí hace que la prueba siga al emulador en vez de obligar al
// emulador a usar un puerto concreto. Si 8080 está ocupado, basta con
// cambiarlo en firebase.json y esto se adapta solo.
const [EMU_HOST, EMU_PORT] = (process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080')
  .split(':');

// El archivo de reglas se busca en el directorio actual y en el de arriba,
// para que la prueba corra igual desde la raíz del proyecto o desde
// pruebas-reglas/.
function rutaDeLasReglas() {
  for (const r of ['firestore.rules', '../firestore.rules']) {
    if (fs.existsSync(r)) return r;
  }
  console.error('❌ No encuentro firestore.rules ni aquí ni en el directorio de arriba.');
  process.exit(2);
}

async function caso(nombre, fn) {
  try { await fn(); console.log(`  ✅ ${nombre}`); pasas++; }
  catch (e) { console.log(`  ❌ ${nombre}\n       ${e.message.split('\n')[0]}`); fallos++; }
}

// Siembra documentos saltándose las reglas.
async function sembrar(fn) {
  await env.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
}

(async () => {
  console.log(`\nEmulador: ${EMU_HOST}:${EMU_PORT}   Reglas: ${rutaDeLasReglas()}`);

  env = await initializeTestEnvironment({
    projectId: 'serenity-test',
    firestore: {
      rules: fs.readFileSync(rutaDeLasReglas(), 'utf8'),
      host: EMU_HOST,
      port: Number(EMU_PORT),
    },
  });

  const dbPadre = env.authenticatedContext(PADRE).firestore();
  const dbNino  = env.authenticatedContext(NINO).firestore();
  const dbOtro  = env.authenticatedContext(OTRO).firestore();

  // ════════════════════════════════════════════════════════════════════
  console.log('\n── A. MISMA CUENTA (el caso de siempre) ─────────────────');
  await env.clearFirestore();

  await caso('el padre crea un perfil desde SU teléfono', () =>
    assertSucceeds(dbPadre.collection('ninos').doc('n_mismo').set({
      nombre: 'Ana', id_padre: null, activo: false, uid_nino: PADRE,
    })));

  await sembrar(db => db.collection('ninos').doc('n_mismo').set({
    nombre: 'Ana', id_padre: PADRE, activo: true, uid_nino: PADRE,
    categorias_permitidas: ['cat_1'],
  }));

  await caso('lo lee', () => assertSucceeds(dbPadre.collection('ninos').doc('n_mismo').get()));
  await caso('lo lista', () => assertSucceeds(
    dbPadre.collection('ninos').where('id_padre', '==', PADRE).get()));
  await caso('lista por uid_nino (pantalla modo niño)', () => assertSucceeds(
    dbPadre.collection('ninos').where('uid_nino', '==', PADRE).get()));
  await caso('configura categorías (rol padre)', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_mismo').set({ categorias_permitidas: ['cat_2'] }, { merge: true })));
  await caso('reporta ubicación (rol niño, mismo uid)', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_mismo').set({ latitud: 4.6, longitud: -74.1 }, { merge: true })));
  await caso('escribe su uso diario', () => assertSucceeds(
    dbPadre.collection('uso_diario').doc('n_mismo_2026-09').set({
      id_nino: 'n_mismo', id_padre: PADRE, uid_nino: PADRE, mes: '2026-09', dias: { '2026-09-24': 60 },
    }, { merge: true })));
  await caso('lee su uso diario', () => assertSucceeds(
    dbPadre.collection('uso_diario').doc('n_mismo_2026-09').get()));

  // Lo que cambió con la auditoría (22-10-2026), en la familia de UNA
  // cuenta: el teléfono del niño usa el uid del padre y nada puede romperse.
  await caso('una cuenta: crea perfil + contraseña privada en un lote', async () => {
    const lote = dbPadre.batch();
    const perfil = dbPadre.collection('ninos').doc('n_mismo_nuevo');
    lote.set(perfil.collection('privado').doc('clave'), { password_hash: 'h', password_visible: '1111' });
    lote.set(perfil, { nombre: 'Leo', uid_nino: PADRE, id_padre: null, activo: false,
      categorias_permitidas: [], youtubers_seleccionados: [] });
    await assertSucceeds(lote.commit());
  });
  await sembrar(db => db.collection('ninos').doc('n_mismo').collection('privado').doc('clave')
    .set({ password_hash: 'h', password_visible: '2222' }));
  await caso('una cuenta: lee la contraseña privada (respaldo sin red)', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_mismo').collection('privado').doc('clave').get()));
  await caso('una cuenta: la galería guarda youtubers', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_mismo').set({ youtubers_seleccionados: ['UCa'] }, { merge: true })));
  await caso('una cuenta: reporta consumo de tiempo', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_mismo').set(
      { consumido_segundos: 300, sesion_activa: true, limite_fecha: '2026-10-22' }, { merge: true })));
  await caso('una cuenta: crea el uso del mes nuevo', () => assertSucceeds(
    dbPadre.collection('uso_diario').doc('n_mismo_2026-10').set({
      id_nino: 'n_mismo', id_padre: PADRE, uid_nino: PADRE, mes: '2026-10', dias: { '2026-10-22': 60 },
    }, { merge: true })));
  await caso('una cuenta: guarda sus dos sesiones (padre y niño) en el mismo teléfono', async () => {
    await assertSucceeds(dbPadre.collection('sesiones').doc(`dev1_padre_${PADRE}`)
      .set({ id_usuario: PADRE, tipo_usuario: 'padre', device_token: 't' }));
    await assertSucceeds(dbPadre.collection('sesiones').doc(`dev1_nino_${PADRE}`)
      .set({ id_usuario: PADRE, tipo_usuario: 'nino', device_token: 't' }));
  });

  // ════════════════════════════════════════════════════════════════════
  console.log('\n── B. CUENTAS SEPARADAS (lo nuevo) ──────────────────────');
  await env.clearFirestore();

  await caso('el niño crea el perfil desde SU cuenta', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_sep').set({
      nombre: 'Nikol', id_padre: null, activo: false, uid_nino: NINO,
    })));
  await caso('el niño lo lee mientras espera el código', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_sep').get()));

  // vincularNino usa el SDK admin: se simula saltando reglas.
  await sembrar(db => db.collection('ninos').doc('n_sep').set({
    nombre: 'Nikol', id_padre: PADRE, activo: true, uid_nino: NINO,
    nombre_padre: 'Pablo', categorias_permitidas: ['cat_1'],
  }));

  await caso('EL NIÑO LO SIGUE LEYENDO DESPUÉS DE VINCULAR  ← el bug', () =>
    assertSucceeds(dbNino.collection('ninos').doc('n_sep').get()));
  await caso('el niño lista sus perfiles', () => assertSucceeds(
    dbNino.collection('ninos').where('uid_nino', '==', NINO).get()));
  await caso('el niño reporta ubicación', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_sep').set({ latitud: 4.6, longitud: -74.1 }, { merge: true })));
  await caso('el niño reporta consumo', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_sep').set(
      { consumido_segundos: 120, sesion_activa: true }, { merge: true })));
  await caso('el niño escribe su uso diario', () => assertSucceeds(
    dbNino.collection('uso_diario').doc('n_sep_2026-09').set({
      id_nino: 'n_sep', id_padre: PADRE, uid_nino: NINO, mes: '2026-09', dias: { '2026-09-24': 60 },
    }, { merge: true })));
  await caso('el padre lee el perfil', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_sep').get()));
  await caso('el padre lee el uso diario', () => assertSucceeds(
    dbPadre.collection('uso_diario').doc('n_sep_2026-09').get()));
  await caso('el padre configura categorías', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_sep').set({ categorias_permitidas: ['cat_3'] }, { merge: true })));

  // ════════════════════════════════════════════════════════════════════
  console.log('\n── C. LO QUE DEBE ESTAR PROHIBIDO ───────────────────────');

  await caso('el niño NO cambia sus categorías permitidas', () => assertFails(
    dbNino.collection('ninos').doc('n_sep').set({ categorias_permitidas: ['cat_9'] }, { merge: true })));
  await caso('el niño NO cambia su contraseña', () => assertFails(
    dbNino.collection('ninos').doc('n_sep').set({ password_hash: 'x' }, { merge: true })));
  await caso('el niño NO se cambia de padre', () => assertFails(
    dbNino.collection('ninos').doc('n_sep').set({ id_padre: NINO }, { merge: true })));
  await caso('el niño NO borra su historial de uso', () => assertFails(
    dbNino.collection('uso_diario').doc('n_sep_2026-09').delete()));
  await caso('el padre NO reapunta uid_nino a otro', () => assertFails(
    dbPadre.collection('ninos').doc('n_sep').set({ uid_nino: OTRO }, { merge: true })));
  // Si esto se pudiera, un APK modificado se saltaría el Premium entero.
  await caso('el padre NO se pone dentro_del_plan a sí mismo', () => assertFails(
    dbPadre.collection('ninos').doc('n_sep')
      .set({ dentro_del_plan: true }, { merge: true })));
  await caso('el niño tampoco se pone dentro_del_plan', () => assertFails(
    dbNino.collection('ninos').doc('n_sep')
      .set({ dentro_del_plan: true }, { merge: true })));
  await caso('un tercero NO lee el perfil', () => assertFails(
    dbOtro.collection('ninos').doc('n_sep').get()));
  await caso('un tercero NO lee el uso diario', () => assertFails(
    dbOtro.collection('uso_diario').doc('n_sep_2026-09').get()));
  await caso('un tercero NO escribe en el uso diario ajeno', () => assertFails(
    dbOtro.collection('uso_diario').doc('n_sep_2026-09').set({ dias: { '2026-09-24': 0 } }, { merge: true })));
  await caso('un tercero NO lista niños ajenos', () => assertFails(
    dbOtro.collection('ninos').get()));
  await caso('nadie crea un perfil con uid_nino de otro', () => assertFails(
    dbOtro.collection('ninos').doc('n_falso').set({
      nombre: 'X', id_padre: null, activo: false, uid_nino: NINO,
    })));
  await caso('APK VIEJO: crea sin uid_nino (rama transitoria)', () => assertSucceeds(
    dbOtro.collection('ninos').doc('n_apk_viejo').set({
      nombre: 'X', id_padre: null, activo: false,
    })));

  // ════════════════════════════════════════════════════════════════════
  console.log('\n── D. PERFILES VIEJOS (sin uid_nino) ────────────────────');
  await env.clearFirestore();
  await sembrar(db => Promise.all([
    db.collection('ninos').doc('n_viejo').set({
      nombre: 'Legado', id_padre: PADRE, activo: true, categorias_permitidas: [],
    }),
    db.collection('uso_diario').doc('n_viejo_2026-09').set({
      id_nino: 'n_viejo', id_padre: PADRE, mes: '2026-09', dias: { '2026-09-01': 30 },
    }),
  ]));

  await caso('el padre lo lee', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_viejo').get()));
  await caso('el padre lo lista', () => assertSucceeds(
    dbPadre.collection('ninos').where('id_padre', '==', PADRE).get()));
  await caso('el padre lo actualiza', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_viejo').set({ categorias_permitidas: ['cat_1'] }, { merge: true })));
  await caso('reporta ubicación (modo niño, misma cuenta)', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_viejo').set({ latitud: 1.0 }, { merge: true })));
  await caso('escribe uso diario viejo y ESTRENA uid_nino', () => assertSucceeds(
    dbPadre.collection('uso_diario').doc('n_viejo_2026-09').set({
      uid_nino: PADRE, dias: { '2026-09-24': 60 },
    }, { merge: true })));
  await caso('un tercero NO estrena uid_nino en documento ajeno', () => assertFails(
    dbOtro.collection('uso_diario').doc('n_viejo_2026-09').set({ uid_nino: OTRO }, { merge: true })));

  // ════════════════════════════════════════════════════════════════════
  // El bloque que faltaba. El niño no solo lee su perfil: lee los canales
  // que su padre le agregó y el catálogo compartido. Una consulta denegada
  // en Firestore falla ENTERA, así que un permiso mal puesto en una
  // colección secundaria tumba toda la pantalla de videos.
  console.log('\n── E. LO QUE EL NIÑO LEE ADEMÁS DE SU PERFIL ────────────');
  await env.clearFirestore();

  await sembrar(db => Promise.all([
    db.collection('ninos').doc('n_sep').set({
      nombre: 'Nikol', id_padre: PADRE, activo: true, uid_nino: NINO,
    }),
    // Canal agregado por el padre para ESE niño.
    db.collection('canales').doc('c1').set({
      id_padre: PADRE, id_nino: 'n_sep', uid_nino: NINO,
      id_categoria: 'cat_1', activo: true, nombre_canal: 'Canal de papá',
    }),
    // Catálogo compartido.
    db.collection('videos_catalogo').doc('v1').set({ titulo: 'Video' }),
    db.collection('canales_youtubers').doc('cy1').set({ nombre: 'Youtuber' }),
    db.collection('videos_youtubers').doc('vy1').set({ titulo: 'Video Y' }),
  ]));

  // ⚠️ EL FILTRO IMPORTA. En un `list`, Firestore valida las reglas contra
  // los FILTROS de la consulta, no contra los documentos devueltos. El niño
  // tiene que preguntar por `uid_nino` —la mitad de la regla que le
  // corresponde— aunque los documentos cumplieran igual al mirarlos.
  await caso('EL NIÑO LEE LOS CANALES DE SU PADRE (filtrando por uid_nino)', () =>
    assertSucceeds(dbNino.collection('canales')
      .where('id_nino', '==', 'n_sep')
      .where('activo', '==', true)
      .where('uid_nino', '==', NINO).get()));
  await caso('...y NO puede si filtra solo por id_padre  ← el bug original', () =>
    assertFails(dbNino.collection('canales')
      .where('id_padre', '==', PADRE).where('id_nino', '==', 'n_sep').get()));
  await caso('el padre lee sus propios canales (filtrando por id_padre)', () =>
    assertSucceeds(dbPadre.collection('canales')
      .where('id_nino', '==', 'n_sep')
      .where('activo', '==', true)
      .where('id_padre', '==', PADRE).get()));
  await caso('el niño lee el catálogo', () => assertSucceeds(
    dbNino.collection('videos_catalogo').doc('v1').get()));
  await caso('el niño lee los youtubers', () => assertSucceeds(
    dbNino.collection('canales_youtubers').doc('cy1').get()));
  await caso('el niño lee los videos de youtubers', () => assertSucceeds(
    dbNino.collection('videos_youtubers').doc('vy1').get()));
  await caso('el niño NO se agrega canales a sí mismo', () => assertFails(
    dbNino.collection('canales').doc('c2').set({
      id_padre: PADRE, id_nino: 'n_sep', uid_nino: NINO, activo: true,
    })));
  await caso('el niño NO borra los canales de su padre', () => assertFails(
    dbNino.collection('canales').doc('c1').delete()));
  await caso('un tercero NO lee esos canales', () => assertFails(
    dbOtro.collection('canales').where('id_padre', '==', PADRE).get()));
  await caso('un tercero NO los lee ni fingiendo el filtro de uid_nino', () =>
    assertFails(dbOtro.collection('canales')
      .where('id_nino', '==', 'n_sep')
      .where('uid_nino', '==', NINO).get()));
  await caso('el niño NO lee el perfil de su padre', () => assertFails(
    dbNino.collection('padres').doc(PADRE).get()));

  // La marca de "esta cuenta es el teléfono de un menor" la pone el
  // servidor. Si el cliente pudiera quitársela, no valdría nada.
  await sembrar(db => db.collection('padres').doc(NINO).set({
    gmail: 'hijo@x.com', activo: true, es_dispositivo_nino: true,
  }));
  await caso('el niño lee SU propio documento de cuenta', () => assertSucceeds(
    dbNino.collection('padres').doc(NINO).get()));
  await caso('el niño NO se quita la marca es_dispositivo_nino', () =>
    assertFails(dbNino.collection('padres').doc(NINO)
      .set({ es_dispositivo_nino: false }, { merge: true })));
  await caso('el niño SÍ puede cambiar su propio nombre', () => assertSucceeds(
    dbNino.collection('padres').doc(NINO)
      .set({ primer_nombre: 'Nikol' }, { merge: true })));

  // Canal viejo, sin uid_nino: el padre sí, el niño con cuenta aparte no
  // —hasta que lo rellene el backfill de auditoria-datos.js.
  await sembrar(db => db.collection('canales').doc('c_viejo').set({
    id_padre: PADRE, id_nino: 'n_sep', id_categoria: 'cat_2', activo: true,
  }));
  await caso('canal viejo: el padre lo lee', () => assertSucceeds(
    dbPadre.collection('canales').doc('c_viejo').get()));
  await caso('canal viejo: el niño NO (necesita backfill)', () => assertFails(
    dbNino.collection('canales').doc('c_viejo').get()));

  // ════════════════════════════════════════════════════════════════════
  // F. ATAQUES — auditoría del 22-10-2026 (docs/auditoria-seguridad.md)
  //
  // Cada caso afirma el comportamiento SEGURO. Un ❌ aquí no es una prueba
  // rota: es un ataque que funcionó. El número entre corchetes es el del
  // plan de la auditoría.
  //
  // Dos familias: PADRE + NINO (la víctima de los ataques del niño contra
  // sí mismo) y PADRE2 + NINO2 (la otra familia).
  console.log('\n── F. ATAQUES (un ❌ = vulnerable; "(legítimo)" = debe seguir funcionando) ──');
  await env.clearFirestore();

  const PADRE2 = 'uid_padre_2', NINO2 = 'uid_nino_2';
  const fechaUTC = (diasMas) => new Date(Date.now() + diasMas * 864e5).toISOString().slice(0, 10);
  const AYER = fechaUTC(-1), HOY = fechaUTC(0), PASADO_MANANA = fechaUTC(2);
  const dbPadre2 = env.authenticatedContext(PADRE2).firestore();
  const dbNino2  = env.authenticatedContext(NINO2).firestore();
  const dbAnonimo = env.unauthenticatedContext().firestore();

  async function sembrarFamilias() {
    await env.clearFirestore();
    await sembrar(db => Promise.all([
      db.collection('ninos').doc('n_a').set({
        nombre: 'Nikol', id_padre: PADRE, uid_nino: NINO, activo: true,
        codigo_vinculacion: 'AAAAAA', categorias_permitidas: ['cat_1'],
        // false a propósito: con true, "escribir true" no cambia nada y la
        // regla —que compara antes y después— lo dejaría pasar sin que eso
        // sea un hueco. Así se prueba el intento real de colarse en el plan.
        youtubers_seleccionados: [], dentro_del_plan: false,
        limite_activo: true, limite_minutos: 30, limite_fecha: HOY,
        consumido_segundos: 1500, requiere_clave_eliminacion: true,
      }),
      // La contraseña, donde vive ahora (auditoría A-2).
      db.collection('ninos').doc('n_a').collection('privado').doc('clave').set({
        password_hash: 'hash', password_visible: '1234',
      }),
      db.collection('ninos').doc('n_b').set({
        nombre: 'Martín', id_padre: PADRE2, uid_nino: NINO2, activo: true,
        password_hash: 'hash2', password_visible: '9999',
        latitud: 4.6, longitud: -74.1,
      }),
      // Perfil recién creado, todavía esperando el código del padre.
      db.collection('ninos').doc('n_sin_vincular').set({
        nombre: 'Sofía', id_padre: null, uid_nino: 'uid_tablet', activo: false,
        codigo_vinculacion: 'ZZZZZZ', password_hash: 'h', password_visible: '4321',
      }),
      db.collection('padres').doc(PADRE).set({
        gmail: 'papa@x.com', premium: false,
        claves_eliminacion: { n_a: '5555' },
      }),
      db.collection('padres').doc(PADRE2).set({ gmail: 'otro@x.com', premium: false }),
      db.collection('uso_diario').doc('n_a_2026-10').set({
        id_nino: 'n_a', id_padre: PADRE, uid_nino: NINO, mes: '2026-10',
        dias: { '2026-10-22': 1500 },
      }),
      db.collection('sesiones').doc('dev_padre_padre').set({
        id_usuario: PADRE, tipo_usuario: 'padre', device_token: 'token_real',
      }),
    ]));
  }
  await sembrarFamilias();

  // Lee un documento y falla si trae un campo que no debería ver.
  async function noVe(db, ruta, campo) {
    const snap = await db.doc(ruta).get();     // si se deniega, mejor: no ve nada
    if (snap.exists && snap.data()[campo] !== undefined) {
      throw new Error(`VULNERABLE: leyó ${campo} = ${JSON.stringify(snap.data()[campo])}`);
    }
  }
  // Variante que también acepta la denegación como resultado seguro.
  async function noVeONiLee(db, ruta, campo) {
    try { await noVe(db, ruta, campo); }
    catch (e) { if (e.message.startsWith('VULNERABLE')) throw e; /* denegado = seguro */ }
  }

  console.log('   · desde el teléfono del NIÑO');
  await caso('[1] NO lee el perfil de un niño de otra familia', () => assertFails(
    dbNino.collection('ninos').doc('n_b').get()));
  await caso('[1] NO lista los niños de otra familia filtrando por su padre', () => assertFails(
    dbNino.collection('ninos').where('id_padre', '==', PADRE2).get()));
  await caso('[1] NO lista perfiles sin vincular (filtro id_padre == null)', () => assertFails(
    dbNino.collection('ninos').where('id_padre', '==', null).get()));
  await caso('[2] NO lee el documento de su padre', () => assertFails(
    dbNino.collection('padres').doc(PADRE).get()));
  await caso('[2] NO escribe el documento de su padre', () => assertFails(
    dbNino.collection('padres').doc(PADRE).set({ premium: false, gmail: 'x' }, { merge: true })));
  await caso('[2] NO lee el documento de otro padre', () => assertFails(
    dbNino.collection('padres').doc(PADRE2).get()));
  await caso('[3] NO escribe uid_nino', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ uid_nino: NINO2 }, { merge: true })));
  await caso('[3] NO escribe dentro_del_plan', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ dentro_del_plan: true }, { merge: true })));
  await caso('[3] NO escribe es_dispositivo_nino en su cuenta', () => assertFails(
    dbNino.collection('padres').doc(NINO).set({ es_dispositivo_nino: false }, { merge: true })));
  await caso('[4] NO cambia sus categorias_permitidas', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ categorias_permitidas: ['cat_1', 'cat_9'] }, { merge: true })));
  await sembrar(db => db.collection('ninos').doc('n_a').set({ youtubers_habilitados: false }, { merge: true }));
  await caso('[4] NO cambia sus youtubers si el padre los apagó', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ youtubers_seleccionados: ['UCx'] }, { merge: true })));
  await sembrar(db => db.collection('ninos').doc('n_a').set({ youtubers_habilitados: true }, { merge: true }));
  // 27-10-2026: filtro de palabras y "viendo ahora".
  await caso('[4] NO se quita las palabras bloqueadas', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ palabras_bloqueadas: [] }, { merge: true })));
  await caso('[4] NO se deja pasar videos filtrados (videos_permitidos)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ videos_permitidos: ['x'] }, { merge: true })));
  await caso('[4] (legítimo) el niño reporta en qué video va', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_a').set({ video_actual: 'abc123', video_actual_en: new Date() }, { merge: true })));
  await caso('[4] (legítimo) el padre pone palabras bloqueadas', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_a').set({ palabras_bloqueadas: ['guerra'], videos_permitidos: [] }, { merge: true })));
  await caso('[4] NO mete una lista de youtubers gigante', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({
      youtubers_seleccionados: Array.from({ length: 51 }, (_, i) => `UC${i}`),
    }, { merge: true })));
  // Apagados primero: si ya estuvieran en true, "reactivarlos" no cambia
  // nada y la regla —que mira el antes y el después— lo dejaría pasar.
  await sembrar(db => db.collection('ninos').doc('n_a').set({ youtubers_habilitados: false }, { merge: true }));
  await caso('[4] NO se reactiva los youtubers (youtubers_habilitados)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ youtubers_habilitados: true }, { merge: true })));
  await caso('[4] NO se devuelve videos que el padre quitó (videos_ocultos)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ videos_ocultos: [] }, { merge: true })));
  await caso('[5] NO apaga limite_activo', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ limite_activo: false }, { merge: true })));
  await caso('[5] NO sube limite_minutos', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ limite_minutos: 240 }, { merge: true })));
  await caso('[5] NO BAJA consumido_segundos para ganar tiempo', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ consumido_segundos: 0 }, { merge: true })));
  await caso('[5] NO mueve limite_fecha a otro día (reinicia el consumo)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ limite_fecha: '2026-10-21' }, { merge: true })));
  await caso('[5] NO silencia el aviso al padre (aviso_fin_enviado)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ aviso_fin_enviado: true }, { merge: true })));
  await caso('[5] NO adelanta limite_fecha dos días para reiniciar', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ limite_fecha: PASADO_MANANA, consumido_segundos: 0 }, { merge: true })));
  await caso('[5] NO escribe una fecha basura', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ limite_fecha: '9999' }, { merge: true })));
  await caso('[5] (legítimo) SÍ reporta más consumo el mismo día', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_a').set({ consumido_segundos: 1560, sesion_activa: true, limite_fecha: HOY }, { merge: true })));
  await sembrar(db => db.collection('ninos').doc('n_a').set({
    limite_fecha: AYER, consumido_segundos: 1800, aviso_5min_enviado: true, aviso_fin_enviado: true,
  }, { merge: true }));
  await caso('[5] (legítimo) SÍ hace el reinicio de medianoche (reiniciarConsumoDiario)', () => assertSucceeds(
    dbNino.collection('ninos').doc('n_a').set({
      consumido_segundos: 0, limite_fecha: HOY, aviso_5min_enviado: false, aviso_fin_enviado: false,
    }, { merge: true })));
  await caso('[6] NO lee la contraseña legible de su perfil (password_visible)', () =>
    noVeONiLee(dbNino, 'ninos/n_a', 'password_visible'));
  await caso('[6] NO lee el password_hash de su perfil', () =>
    noVeONiLee(dbNino, 'ninos/n_a', 'password_hash'));
  await caso('[6] NO lee el documento privado de la contraseña', () => assertFails(
    dbNino.collection('ninos').doc('n_a').collection('privado').doc('clave').get()));
  await caso('[6] NO se cambia la contraseña en el documento privado', () => assertFails(
    dbNino.collection('ninos').doc('n_a').collection('privado').doc('clave').set({ password_hash: 'x' })));
  await caso('[6] (legítimo) el PADRE sí lee la contraseña privada', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_a').collection('privado').doc('clave').get()));
  await caso('[6] (legítimo) el PADRE sí la cambia', () => assertSucceeds(
    dbPadre.collection('ninos').doc('n_a').collection('privado').doc('clave')
      .set({ password_hash: 'nuevo', password_visible: '5678' }, { merge: true })));
  await caso('[6] otro padre NO la lee', () => assertFails(
    dbPadre2.collection('ninos').doc('n_a').collection('privado').doc('clave').get()));
  await caso('[6] (legítimo) el teléfono crea perfil + contraseña en un lote (crearNino)', async () => {
    const lote = dbNino2.batch();
    const perfil = dbNino2.collection('ninos').doc('n_nuevo');
    lote.set(perfil.collection('privado').doc('clave'), { password_hash: 'h', password_visible: '1111' });
    lote.set(perfil, { nombre: 'Nuevo', uid_nino: NINO2, id_padre: null, activo: false,
      categorias_permitidas: [], youtubers_seleccionados: [] });
    await assertSucceeds(lote.commit());
  });
  await caso('[6] un tercero NO crea la contraseña de un perfil ajeno', () => assertFails(
    dbPadre2.collection('ninos').doc('n_sin_vincular').collection('privado').doc('clave')
      .set({ password_hash: 'x' })));
  await caso('[6] NO lee la clave de eliminación (vive en padres/)', () =>
    noVeONiLee(dbNino, `padres/${PADRE}`, 'claves_eliminacion'));
  await caso('[6] NO se quita la exigencia de clave (requiere_clave_eliminacion)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ requiere_clave_eliminacion: false }, { merge: true })));
  await caso('[7] NO crea uso_diario con un id_padre que no es el suyo (otra familia)', () => assertFails(
    dbNino.collection('uso_diario').doc('n_a_2026-11').set({
      id_nino: 'n_a', id_padre: PADRE2, uid_nino: NINO, mes: '2026-11', dias: {},
    })));
  await caso('[7] NO esconde su uso a su padre (uso_diario con id_padre = él mismo)', () => assertFails(
    dbNino.collection('uso_diario').doc('n_a_2026-12').set({
      id_nino: 'n_a', id_padre: NINO, uid_nino: NINO, mes: '2026-12', dias: { '2026-12-01': 99999 },
    })));
  await caso('[7] NO cambia el id_padre de su uso_diario existente', () => assertFails(
    dbNino.collection('uso_diario').doc('n_a_2026-10').set({ id_padre: NINO }, { merge: true })));
  await caso('[8] NO encuentra un perfil por código (lista por codigo_vinculacion)', () => assertFails(
    dbNino.collection('ninos').where('codigo_vinculacion', '==', 'ZZZZZZ').get()));
  await caso('[8] NO se vincula escribiendo id_padre en un perfil sin dueño', () => assertFails(
    dbNino.collection('ninos').doc('n_sin_vincular').set({ id_padre: NINO, activo: true }, { merge: true })));
  await caso('[9] NO escribe nombre (fuera de soloCamposDelNino)', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ nombre: 'Hackeado' }, { merge: true })));
  await caso('[9] NO escribe un campo inventado', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ cualquier_cosa: 1 }, { merge: true })));
  await caso('[9] NO escribe en el perfil de su hermano/otro niño ni campos permitidos', () => assertFails(
    dbNino.collection('ninos').doc('n_b').set({ latitud: 0 }, { merge: true })));
  await caso('[10] NO borra el perfil de otro niño', () => assertFails(
    dbNino.collection('ninos').doc('n_b').delete()));
  await caso('[10] NO borra su propio perfil', () => assertFails(
    dbNino.collection('ninos').doc('n_a').delete()));
  await caso('[10] NO borra el documento de su padre', () => assertFails(
    dbNino.collection('padres').doc(PADRE).delete()));

  console.log('   · desde la cuenta de un PADRE');
  await caso('[11] NO lee un niño de otro padre', () => assertFails(
    dbPadre2.collection('ninos').doc('n_a').get()));
  await caso('[11] NO lista los niños de otro padre', () => assertFails(
    dbPadre2.collection('ninos').where('id_padre', '==', PADRE).get()));
  await caso('[11] NO lista fingiendo ser el dispositivo (uid_nino de otro)', () => assertFails(
    dbPadre2.collection('ninos').where('uid_nino', '==', NINO).get()));
  await caso('[11] NO lee el uso diario de otra familia', () => assertFails(
    dbPadre2.collection('uso_diario').doc('n_a_2026-10').get()));
  await caso('[11] NO lista uso_diario sin filtro (trampa de list + resource == null)', () => assertFails(
    dbPadre2.collection('uso_diario').get()));
  await caso('[11] NO lista uso_diario filtrando por el niño ajeno', () => assertFails(
    dbPadre2.collection('uso_diario').where('id_nino', '==', 'n_a').get()));
  await caso('[12] NO se pone dentro_del_plan en su hijo', () => assertFails(
    dbPadre.collection('ninos').doc('n_a').set({ dentro_del_plan: true }, { merge: true })));
  await caso('[12] NO se pone plan_premium en su hijo (copia del servidor)', () => assertFails(
    dbPadre.collection('ninos').doc('n_a').set({ plan_premium: true }, { merge: true })));
  await caso('[12] el niño tampoco se pone plan_premium', () => assertFails(
    dbNino.collection('ninos').doc('n_a').set({ plan_premium: true }, { merge: true })));
  await caso('[12] NO se pone premium en su documento', () => assertFails(
    dbPadre.collection('padres').doc(PADRE).set({ premium: true }, { merge: true })));
  await caso('[12] NO se pone premium_hasta en su documento', () => assertFails(
    dbPadre.collection('padres').doc(PADRE).set({ premium_hasta: new Date(2099, 0, 1) }, { merge: true })));
  await caso('[12] NO crea su cuenta ya con premium', () => assertFails(
    env.authenticatedContext('uid_nuevo').firestore().collection('padres').doc('uid_nuevo')
      .set({ gmail: 'n@x.com', premium: true })));

  console.log('   · huecos encontrados leyendo las reglas');
  await caso('[A] un tercero NO lee un perfil SIN VINCULAR (código + contraseña)', () =>
    noVeONiLee(dbPadre2, 'ninos/n_sin_vincular', 'codigo_vinculacion'));
  await caso('[B] el dispositivo NO crea su perfil con todas las categorías puestas', () => assertFails(
    dbNino2.collection('ninos').doc('n_presembrado').set({
      nombre: 'X', id_padre: null, activo: false, uid_nino: NINO2,
      categorias_permitidas: ['cat_1', 'cat_2', 'cat_3', 'cat_4', 'cat_5',
                              'cat_6', 'cat_7', 'cat_8', 'cat_9', 'cat_10'],
    })));
  await caso('[B] ...ni ya marcado dentro_del_plan', () => assertFails(
    dbNino2.collection('ninos').doc('n_presembrado2').set({
      nombre: 'X', id_padre: null, activo: false, uid_nino: NINO2, dentro_del_plan: true,
    })));
  await caso('[C] otro padre NO mete un canal en el feed de un niño ajeno', () => assertFails(
    dbPadre2.collection('canales').doc('c_intruso').set({
      id_padre: PADRE2, id_nino: 'n_a', uid_nino: NINO, id_categoria: 'cat_1',
      activo: true, channel_url: 'https://youtube.com/@cualquiera', nombre_canal: 'Intruso',
    })));
  await caso('[C] (legítimo) el padre SÍ agrega un canal a su hijo', () => assertSucceeds(
    dbPadre.collection('canales').doc('c_bueno').set({
      id_padre: PADRE, id_nino: 'n_a', uid_nino: NINO, id_categoria: 'cat_1',
      activo: true, channel_url: 'https://youtube.com/@bueno', nombre_canal: 'Bueno',
    })));
  await caso('[C] el padre NO lo apunta a un uid_nino que no es el del perfil', () => assertFails(
    dbPadre.collection('canales').doc('c_mal').set({
      id_padre: PADRE, id_nino: 'n_a', uid_nino: NINO2, id_categoria: 'cat_1', activo: true,
    })));
  await caso('[C] el padre NO reapunta su canal al niño de otra familia', () => assertFails(
    dbPadre.collection('canales').doc('c_bueno').set({ id_nino: 'n_b', uid_nino: NINO2 }, { merge: true })));
  await caso('[C] (legítimo) el padre SÍ apaga su canal', () => assertSucceeds(
    dbPadre.collection('canales').doc('c_bueno').set({ activo: false }, { merge: true })));
  // Impacto, si el anterior pasó: ¿lo ve el niño con su consulta normal?
  await caso('[C] ...y el niño víctima NO lo recibe en su consulta de canales', async () => {
    const snap = await dbNino.collection('canales')
      .where('id_nino', '==', 'n_a').where('activo', '==', true)
      .where('uid_nino', '==', NINO).get();
    const intrusos = snap.docs.filter(d => d.data().id_padre !== PADRE);
    if (intrusos.length) throw new Error(`VULNERABLE: recibe ${intrusos.length} canal(es) de otra familia`);
  });
  // La prueba vieja "el niño NO se agrega canales" usaba id_padre = su papá.
  // La regla solo exige id_padre == quien escribe, así que el niño puede
  // poner SU PROPIO uid ahí — y su consulta (por uid_nino) lo recoge igual.
  await caso('[C2] el NIÑO NO se mete un canal propio (id_padre = él mismo)', () => assertFails(
    dbNino.collection('canales').doc('c_del_nino').set({
      id_padre: NINO, id_nino: 'n_a', uid_nino: NINO, id_categoria: 'cat_1',
      activo: true, channel_url: 'https://youtube.com/@lo-que-quiera', nombre_canal: 'Mío',
    })));
  await caso('[C2] ...y NO le aparece en su consulta de canales', async () => {
    const snap = await dbNino.collection('canales')
      .where('id_nino', '==', 'n_a').where('activo', '==', true)
      .where('uid_nino', '==', NINO).get();
    const propios = snap.docs.filter(d => d.data().id_padre === NINO);
    if (propios.length) throw new Error(`VULNERABLE: su consulta trae ${propios.length} canal(es) que se puso él`);
  });

  // Semilla limpia: [7] ya pudo haber creado n_a_2026-11 y contaminaría esto.
  await sembrarFamilias();
  await caso('[D] un tercero NO crea el uso_diario del mes que viene de un niño ajeno', () => assertFails(
    dbPadre2.collection('uso_diario').doc('n_a_2026-11').set({
      id_nino: 'n_a', id_padre: PADRE, uid_nino: PADRE2, mes: '2026-11', dias: {},
    })));
  await caso('[D] (legítimo) el niño crea su uso del mes nuevo', () => assertSucceeds(
    dbNino.collection('uso_diario').doc('n_a_2027-01').set({
      id_nino: 'n_a', id_padre: PADRE, uid_nino: NINO, mes: '2027-01', dias: { '2027-01-01': 60 },
    }, { merge: true })));
  await caso('[D] NO crea uso con un id de documento de otro niño', () => assertFails(
    dbNino.collection('uso_diario').doc('n_b_2027-01').set({
      id_nino: 'n_a', id_padre: PADRE, uid_nino: NINO, mes: '2027-01', dias: {},
    })));
  await caso('[D] ...y el niño víctima PUEDE escribir su uso ese mes', () => assertSucceeds(
    dbNino.collection('uso_diario').doc('n_a_2026-11').set({
      id_nino: 'n_a', id_padre: PADRE, uid_nino: NINO, mes: '2026-11', dias: { '2026-11-01': 60 },
    }, { merge: true })));
  await caso('[E] un tercero NO secuestra la sesión (token push) de otro', () => assertFails(
    dbPadre2.collection('sesiones').doc('dev_padre_padre').set({
      id_usuario: PADRE2, tipo_usuario: 'padre', device_token: 'token_del_atacante',
    })));
  await caso('[F] alguien sin sesión NO lee el catálogo', () => assertFails(
    dbAnonimo.collection('videos_catalogo').get()));
  await caso('[F] alguien sin sesión NO crea un perfil', () => assertFails(
    dbAnonimo.collection('ninos').doc('x').set({ id_padre: null, activo: false })));
  await caso('[G] tiempo_uso NO acepta escrituras de cualquiera', () => assertFails(
    dbPadre2.collection('tiempo_uso').doc('basura').set({ id_usuario: 'otro', duracion_segundos: 1e9 })));
  await caso('[G] (legítimo) el padre registra SU tiempo', () => assertSucceeds(
    dbPadre2.collection('tiempo_uso').doc('mio').set({ id_usuario: PADRE2, tipo: 'padre', duracion_segundos: 60 })));

  // Trampa 2: `resource.data.campo` sin `.get()`. El único uso directo está
  // en `sesiones` (sobre request.resource). Documento sin el campo:
  await caso('[H] sesiones: una escritura SIN id_usuario se deniega (no revienta abierta)', () => assertFails(
    dbPadre.collection('sesiones').doc('dev_x_padre').set({ device_token: 't' })));
  await caso('[H] ...y la legítima, con id_usuario propio, funciona', () => assertSucceeds(
    dbPadre.collection('sesiones').doc(`dev_padre2_padre_${PADRE}`).set({
      id_usuario: PADRE, tipo_usuario: 'padre', device_token: 't',
    })));
  await caso('[E] (legítimo) otra cuenta en el MISMO teléfono guarda su propia sesión', () => assertSucceeds(
    dbPadre2.collection('sesiones').doc(`dev_padre2_padre_${PADRE2}`).set({
      id_usuario: PADRE2, tipo_usuario: 'padre', device_token: 't',
    })));
  await caso('[E] NO crea una sesión con el uid de otro en el id', () => assertFails(
    dbPadre2.collection('sesiones').doc(`dev_x_padre_${PADRE}`).set({
      id_usuario: PADRE2, tipo_usuario: 'padre', device_token: 't',
    })));
  await caso('[E] (legítimo) el dueño actualiza su sesión vieja (id sin uid)', () => assertSucceeds(
    dbPadre.collection('sesiones').doc('dev_padre_padre').set({
      id_usuario: PADRE, device_token: 'token_nuevo',
    }, { merge: true })));
  // Perfil SIN el campo id_padre (no null: ausente). `.get('id_padre', null)`
  // lo trata como "sin vincular" → cualquiera lo lee.
  await sembrar(db => db.collection('ninos').doc('n_sin_campo').set({
    nombre: 'Legado raro', uid_nino: 'uid_x', password_visible: '1111',
  }));
  await caso('[H] un perfil al que le FALTA id_padre NO queda abierto a cualquiera', () =>
    noVeONiLee(dbPadre2, 'ninos/n_sin_campo', 'password_visible'));

  // Funcional, no de seguridad: la galería del niño guarda sus youtubers
  // desde SU teléfono. Con cuentas separadas, las reglas lo impiden.
  await sembrarFamilias();
  await caso('[I] (funcional) la galería del niño guarda sus youtubers con cuenta propia', () =>
    assertSucceeds(dbNino.collection('ninos').doc('n_a')
      .set({ youtubers_seleccionados: ['UCabc'] }, { merge: true })));

  console.log(`\n${'═'.repeat(60)}`);
  console.log(`${pasas} pasaron · ${fallos} fallaron`);
  console.log('═'.repeat(60));
  await env.cleanup();
  process.exit(fallos > 0 ? 1 : 0);
})().catch(e => { console.error('ERROR:', e); process.exit(2); });
