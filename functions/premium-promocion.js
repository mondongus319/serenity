/**
 * PREMIUM PARA TODOS DURANTE LA PRUEBA CERRADA — Serenity
 *
 * Uso (desde la carpeta functions):
 *   node premium-promocion.js                     ← solo mira. No toca nada.
 *   node premium-promocion.js --activar           ← enciende, hasta el 31-01-2027
 *   node premium-promocion.js --activar --hasta=2027-02-15
 *   node premium-promocion.js --quitar            ← apaga y deshace la promoción
 *
 * Qué hace --activar:
 *   · `config/promocion_premium` = { activa: true, hasta }. Con eso, la
 *     función `promocionAlRegistrarse` da Premium a cada padre NUEVO.
 *   · A los padres que YA existen les pone premium + premium_hasta +
 *     premium_origen "promocion". Se salta a quien ya paga en Play, a las
 *     cuentas que son el teléfono de un niño y a las eliminadas.
 *
 * Qué hace --quitar:
 *   · Apaga el interruptor y le quita Premium SOLO a quien lo tiene por la
 *     promoción (`premium_origen == "promocion"`). Quien pagó no se toca.
 *
 * En los dos casos, los perfiles de los hijos se actualizan solos:
 * `recalcularPlanAlCambiar` se dispara al cambiar el plan del padre.
 *
 * ⚠️ Correr --quitar ANTES de pedir el acceso a producción.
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
    path.join(__dirname, "..", "importar", "serviceAccountKey.json"),
  ].filter(Boolean);

  for (const ruta of candidatos) {
    if (fs.existsSync(ruta)) {
      console.log(`🔑 Usando la clave: ${ruta}\n`);
      return admin.credential.cert(JSON.parse(fs.readFileSync(ruta, "utf8")));
    }
  }

  console.error("❌ No encontré ninguna clave de cuenta de servicio.\n");
  console.error(`   Esperaba: ${path.join(__dirname, "serviceAccountKey.json")}\n`);
  console.error("   O bien:  node premium-promocion.js --clave=C:\\ruta\\clave.json\n");
  process.exit(1);
}

admin.initializeApp({ credential: credenciales(), projectId: PROJECT_ID });
const db = admin.firestore();

const ACTIVAR = process.argv.includes("--activar");
const QUITAR = process.argv.includes("--quitar");
const HASTA = process.argv.find((a) => a.startsWith("--hasta="))?.slice(8) ?? "2027-01-31";

// Premium que NO puso la promoción: comprado en Play o puesto a mano. Misma
// regla que `planVigente` en index.js. Ni --activar ni --quitar lo tocan.
function pagaDeVerdad(d) {
  if (d.premium !== true || d.premium_origen === "promocion") return false;
  const hasta = d.premium_hasta;
  return !hasta || hasta.toDate() > new Date();
}

async function escribirEnLotes(cambios) {
  for (let i = 0; i < cambios.length; i += 400) {
    const lote = db.batch();
    for (const [ref, datos] of cambios.slice(i, i + 400)) lote.set(ref, datos, { merge: true });
    await lote.commit();
  }
}

(async () => {
  if (ACTIVAR && QUITAR) {
    console.error("❌ --activar o --quitar, no los dos.");
    process.exit(1);
  }

  const config = (await db.collection("config").doc("promocion_premium").get()).data();
  console.log(
    `Interruptor ahora: ${config?.activa ? "ENCENDIDO" : "apagado"}` +
      (config?.hasta ? ` (hasta ${config.hasta.toDate().toISOString().slice(0, 10)})` : "") + "\n",
  );

  const padres = await db.collection("padres").get();
  const aDar = [], aQuitar = [], pagan = [], ninos = [];
  for (const doc of padres.docs) {
    const d = doc.data();
    if (d.eliminado === true) continue;
    if (d.premium_origen === "promocion") aQuitar.push(doc);
    if (d.es_dispositivo_nino === true) { ninos.push(doc); continue; }
    if (pagaDeVerdad(d)) { pagan.push(doc); continue; }
    if (d.premium_origen !== "promocion") aDar.push(doc);
  }

  console.log(`Padres: ${padres.size}`);
  console.log(`  ya Premium, por Play o a mano (no se tocan): ${pagan.length}`);
  console.log(`  teléfonos de niño (no se tocan):      ${ninos.length}`);
  console.log(`  ya tienen la promoción:               ${aQuitar.length}`);
  console.log(`  recibirían la promoción (--activar):  ${aDar.length}\n`);

  if (ACTIVAR) {
    const fecha = new Date(`${HASTA}T23:59:59-05:00`);
    if (isNaN(fecha) || fecha <= new Date()) {
      console.error(`❌ Fecha inválida o pasada: ${HASTA}`);
      process.exit(1);
    }
    const hasta = admin.firestore.Timestamp.fromDate(fecha);
    await db.collection("config").doc("promocion_premium").set({
      activa: true, hasta, actualizado_en: admin.firestore.FieldValue.serverTimestamp(),
    });
    await escribirEnLotes(aDar.map((doc) => [doc.ref,
      { premium: true, premium_hasta: hasta, premium_origen: "promocion" }]));
    console.log(`✅ Promoción ENCENDIDA hasta ${HASTA}. ${aDar.length} padre(s) pasaron a Premium.`);
  } else if (QUITAR) {
    await db.collection("config").doc("promocion_premium").set({
      activa: false, actualizado_en: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    const borrar = admin.firestore.FieldValue.delete();
    await escribirEnLotes(aQuitar.map((doc) => [doc.ref,
      { premium: false, premium_hasta: borrar, premium_origen: borrar }]));
    console.log(`✅ Promoción APAGADA. ${aQuitar.length} padre(s) volvieron al plan gratis.`);
  } else {
    console.log("Solo se miró. Para aplicar: --activar  o  --quitar");
  }
})().catch((e) => { console.error("ERROR:", e.message); process.exit(1); });
