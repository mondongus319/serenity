// clasificar-categorias.js
//
// ═══════════════════════════════════════════════════════════════════════════
// QUÉ CATEGORÍAS LE TOCAN A UN VIDEO DE UN CANAL CURADO
//
// `canales_admin` asigna categorías por CANAL, no por video. Un canal que está
// en varias pasaba TODAS sus categorías a TODOS sus videos. Medido el
// 16-10-2026: 49 de 185 canales están en varias categorías, y por eso en
// Deportes salían episodios de Caillou y "Latte o Cortado?", y en Música
// "Water cycle". El 26 % del catálogo estaba en más de una categoría.
//
// La regla:
//
//   · Canal en UNA sola categoría → todos sus videos van ahí, como siempre.
//     Se confía en la curaduría.
//   · Canal en VARIAS → cada video va solo a las categorías ESTRICTAS cuyo
//     título las nombre (una canción, un deporte, un experimento…), y a las
//     AMPLIAS sin condición, porque un video de un canal de divulgación
//     sí es "educación" o "cultura general" aunque su título no lo diga.
//   · Si no queda ninguna, el video no entra al catálogo. Mejor un video
//     menos que un niño que eligió Deportes viendo dibujos animados.
//
// Se mira SOLO el título. La descripción trae el texto fijo del canal
// ("suscríbete a nuestras canciones infantiles…") y haría que cualquier video
// pareciera de cualquier cosa.
//
// Está en su propio archivo para poder medirlo contra los datos reales sin
// desplegar (`node auditar-clasificacion.js`) y probarlo sin Firestore.
// ═══════════════════════════════════════════════════════════════════════════

/** Quita tildes y pasa a minúsculas: "Canción" y "cancion" son lo mismo. */
function normalizar(texto) {
  return (texto ?? "")
    .toString()
    .toLowerCase()
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "");
}

// Raíces sin tilde. Se buscan como inicio de palabra (\b), así "cancion"
// cubre "canciones" y "deport" cubre "deporte" y "deportivo".
const SENALES = {
  // Música
  cat_1: ["cancion", "song", "music", "musica", "cantar", "canta", "karaoke",
          "baile", "bailar", "bailemos", "ritmo", "guitarra", "piano", "bateria",
          "ukelele", "flauta", "melodia", "nursery", "ronda", "coro", "abc",
          "rap", "villancico", "himno"],
  // Deportes
  cat_2: ["futbol", "deport", "ejercicio", "yoga", "entrena", "gol", "goles",
          "baloncesto", "basquet", "voleibol", "tenis", "natacion", "nadar",
          "atletismo", "gimnasia", "workout", "estiramiento", "correr",
          "carrera", "bicicleta", "olimpi", "patin", "karate", "boxeo",
          "beisbol", "mundial", "jugador", "partido", "muevete", "moverse",
          "a moverse", "actividad fisica", "educacion fisica"],
  // Familia & Valores
  cat_6: ["cuento", "valor", "familia", "amist", "amigo", "emocion", "respeto",
          "compartir", "empatia", "honest", "bondad", "gratitud", "perdon",
          "moraleja", "fabula", "convivencia", "hermano", "mama", "papa",
          "abuel", "sentimiento", "ayudar", "pacien",
          // Series infantiles (Caillou, Daniel Tigre): sus títulos rara vez
          // dicen "valores", pero los episodios son justo eso. Sin estas
          // raíces, la simulación dejaba 58 episodios sin ninguna categoría.
          "episodio", "caricatura", "dibujos animados", "serie infantil"],
  // Motivación
  cat_7: ["motiva", "superacion", "persever", "sueno", "esfuerzo", "exito",
          "confianza", "autoestima", "inspira", "lograr", "meta", "puedo",
          "nunca te rindas", "valentia", "valiente", "liderazgo", "resilien",
          "habito"],
  // Experimentos
  cat_10: ["experiment", "diy", "manualidad", "casero", "hazlo", "haz tu",
           "como hacer", "como se hace", "slime", "truco", "invento",
           "reto cientifico", "ciencia en casa", "en casa"],
};

// Cualquier video de un canal de estas categorías encaja en ellas.
const AMPLIAS = new Set(["cat_3", "cat_4", "cat_5", "cat_8", "cat_9"]);

const _regex = Object.fromEntries(
  Object.entries(SENALES).map(([cat, raices]) => [
    cat,
    new RegExp(`\\b(${raices.map((r) => r.replace(/\s+/g, "\\s+")).join("|")})`),
  ]),
);

/** ¿El título nombra esta categoría? Las amplias siempre encajan. */
function encajaEn(categoriaId, titulo) {
  if (AMPLIAS.has(categoriaId)) return true;
  const re = _regex[categoriaId];
  // Una categoría nueva sin señales definidas no se filtra: se respeta la
  // curaduría hasta que alguien le escriba sus señales.
  if (!re) return true;
  return re.test(normalizar(titulo));
}

/**
 * Filtra las categorías del canal que le tocan a ESTE video.
 *
 * @param {Array<{categoriaId: string}>} catsDelCanal  filas de canales_admin
 * @param {string} titulo
 * @returns {Array} el subconjunto de `catsDelCanal` que encaja (puede ser [])
 */
function categoriasDelVideo(catsDelCanal, titulo) {
  const distintas = new Set(catsDelCanal.map((c) => c.categoriaId));
  if (distintas.size <= 1) return catsDelCanal;
  return catsDelCanal.filter((c) => encajaEn(c.categoriaId, titulo));
}

module.exports = { categoriasDelVideo, encajaEn, normalizar, AMPLIAS };

// Autoprueba: `node clasificar-categorias.js`. Los casos son títulos reales
// que estaban mal clasificados el 16-10-2026.
if (require.main === module) {
  const assert = require("assert");
  const caillou = [{ categoriaId: "cat_2" }, { categoriaId: "cat_6" }, { categoriaId: "cat_7" }];
  const ids = (cats, t) => categoriasDelVideo(cats, t).map((c) => c.categoriaId);

  assert.deepStrictEqual(ids(caillou, "Caillou, el jugador de fútbol | Caricaturas para niños"), ["cat_2", "cat_6"]);
  assert.deepStrictEqual(ids(caillou, "Caillou hornea un pastel | Caricaturas para niños"), ["cat_6"]);
  assert.deepStrictEqual(ids([{ categoriaId: "cat_2" }, { categoriaId: "cat_9" }], "Latte o Cortado?"), ["cat_9"]);
  assert.deepStrictEqual(ids([{ categoriaId: "cat_1" }, { categoriaId: "cat_4" }], "WATER for Kids: The Water Cycle"), ["cat_4"]);
  assert.deepStrictEqual(ids([{ categoriaId: "cat_1" }, { categoriaId: "cat_6" }], "Aprende español | First Words"), []);
  // Un canal de una sola categoría no se toca, diga lo que diga el título.
  assert.deepStrictEqual(ids([{ categoriaId: "cat_2" }, { categoriaId: "cat_2" }], "Latte o Cortado?"), ["cat_2", "cat_2"]);
  console.log("clasificar-categorias: autoprueba OK");
}
