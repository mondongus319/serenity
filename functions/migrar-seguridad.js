#!/usr/bin/env node
/**
 * ═══════════════════════════════════════════════════════════════════════════
 * MIGRACIÓN DE LA AUDITORÍA DE SEGURIDAD (22-10-2026)
 *
 * Las reglas y las funciones nuevas arreglan lo que se escriba de aquí en
 * adelante. Esto arregla lo que YA está escrito. Dos pasos independientes,
 * cada uno con su bandera, y sin bandera solo MIRA:
 *
 *   node migrar-seguridad.js                 ← cuenta qué haría, no toca nada
 *   node migrar-seguridad.js --plan          ← A-3: copia el plan a los hijos
 *   node migrar-seguridad.js --claves        ← A-2: mueve las contraseñas
 *
 * ── --plan (se puede correr en cuanto se desplieguen las funciones) ───────
 *
 * Escribe `plan_premium` y `plan_premium_hasta` en cada hijo, igual que hace
 * ya `recalcularAccesoHijos`. Sin esto, los hijos de familias que pagan
 * siguen recibiendo el plan gratis hasta que el plan del padre cambie.
 *
 * ── --claves (⚠️ SOLO CUANDO LA VERSIÓN MÍNIMA DE LA APP YA LA INCLUYA) ───
 *
 * Mueve `password_hash` y `password_visible` del perfil a
 * `ninos/{id}/privado/clave` y los BORRA del perfil, que es lo que deja al
 * niño sin poder leerlos.
 *
 * El APK viejo comprueba la contraseña leyendo `password_hash` del perfil.
 * Si se borra ese campo con teléfonos todavía en la versión vieja, esos
 * niños se quedan sin poder salir de su perfil. Por eso va aparte, y por
 * eso NO se corre con el despliegue: espera a que la versión mínima en
 * Play Console sea la nueva.
 *
 * Usa la misma clave de cuenta de servicio que `reparar-duenos.js`.
 * ═══════════════════════════════════════════════════════════════════════════
 */

const admin = require("firebase-admin");
const fs = require("fs");
const path = require("path");

const PROJECT_ID = "serenity-bfead";

function credenciales() {
  const porArgumento = process.argv
    .find((a) => a.startsWith("--clave="))
    ?.slice("--clave=".length);
  const candidatos = [
    porArgumento,
    process.env.GOOGLE_APPLICATION_CREDENTIALS,
    path.join(__dirname, "serviceAccountKey.json"),
  ].filter(Boolean);
  for (const ruta of candidatos) {
    if (fs.existsSync(ruta)) {
      console.log(`🔑 Usando la clave: ${ruta}\n`);
      return admin.credential.cert(JSON.parse(fs.readFileSync(ruta, "utf8")));
    }
  }
  console.error("❌ No encontré ninguna clave de cuenta de servicio.");
  process.exit(1);
}

admin.initializeApp({ credential: credenciales(), projectId: PROJECT_ID });
const db = admin.firestore();

const PLAN = process.argv.includes("--plan");
const CLAVES = process.argv.includes("--claves");
const LIMITE_BATCH = 400;

// Copia exacta de `planVigente` de index.js. No se importa index.js porque
// arrancaría las Cloud Functions; si cambia allí, cambia aquí.
function planVigente(d) {
  if (!d || d.premium !== true) return false;
  const hasta = d.premium_hasta;
  if (!hasta) return true;
  if (typeof hasta.toDate !== "function") return false;
  return hasta.toDate() > new Date();
}

async function enLotes(operaciones) {
  for (let i = 0; i < operaciones.length; i += LIMITE_BATCH) {
    const lote = db.batch();
    operaciones.slice(i, i + LIMITE_BATCH).forEach((op) => op(lote));
    await lote.commit();
  }
}

async function migrarPlan() {
  const ninos = await db.collection("ninos").where("activo", "==", true).get();
  const planDe = new Map();
  const ops = [];

  for (const doc of ninos.docs) {
    const n = doc.data();
    if (!n.id_padre || n.eliminado === true) continue;
    if (!planDe.has(n.id_padre)) {
      const p = await db.collection("padres").doc(n.id_padre).get();
      planDe.set(n.id_padre, p.exists ? p.data() : null);
    }
    const padre = planDe.get(n.id_padre);
    const esPremium = planVigente(padre);
    const hasta = esPremium ? (padre.premium_hasta ?? null) : null;
    if (n.plan_premium === esPremium) continue;
    ops.push((lote) => lote.update(doc.ref, {
      plan_premium: esPremium,
      plan_premium_hasta: hasta,
    }));
  }

  console.log(`── --plan: ${ops.length} perfil(es) por actualizar (de ${ninos.size} activos)`);
  if (PLAN && ops.length) {
    await enLotes(ops);
    console.log("   ✅ Escritos.");
  }
}

async function migrarClaves() {
  const ninos = await db.collection("ninos").get();
  const ops = [];

  for (const doc of ninos.docs) {
    const n = doc.data();
    const tieneHash = typeof n.password_hash === "string" && n.password_hash !== "";
    const tieneVisible = typeof n.password_visible === "string" && n.password_visible !== "";
    if (!tieneHash && !tieneVisible) continue;

    const privado = doc.ref.collection("privado").doc("clave");
    ops.push((lote) => {
      lote.set(privado, {
        ...(tieneHash ? { password_hash: n.password_hash } : {}),
        ...(tieneVisible ? { password_visible: n.password_visible } : {}),
        migrado_en: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      lote.update(doc.ref, {
        password_hash: admin.firestore.FieldValue.delete(),
        password_visible: admin.firestore.FieldValue.delete(),
      });
    });
  }

  console.log(`── --claves: ${ops.length} perfil(es) con la contraseña todavía a la vista`);
  if (CLAVES && ops.length) {
    await enLotes(ops);
    console.log("   ✅ Movidas.");
  }
}

(async () => {
  if (!PLAN && !CLAVES) console.log("Modo solo lectura. No se escribe nada.\n");
  await migrarPlan();
  await migrarClaves();
  process.exit(0);
})().catch((e) => {
  console.error("ERROR:", e);
  process.exit(1);
});
