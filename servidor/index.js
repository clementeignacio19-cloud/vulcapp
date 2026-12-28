// Servidor de la app. Solo atiende /api/demo: guarda la solicitud en la base y avisa por correo.
// Antes de guardar comprueba el captcha (Turnstile). Secretos del Worker: TURNSTILE_SECRETO y DEMO_CLAVE, la clave con que la base acepta solicitudes.
// El correo que recibe los avisos es el secreto DEMO_CORREO (debe estar verificado en Cloudflare Email Routing).
const R = (o, s = 200) => Response.json(o, { status: s, headers: { "cache-control": "no-store" } });
const linea = (v, n) => String(v ?? "").replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, n);
const SERV = { vulca: "Vulcanización", cot: "Cotizador", trab: "Trabajos aprobados", veh: "Historial por patente" };

export function correoDemo(p) {
  const d = String(p.fono || "").replace(/\D/g, ""), wa = d.length === 9 ? "56" + d : d;
  const f = [["Nombre", linea(p.persona, 60)], ["Taller", linea(p.taller, 80)], ["WhatsApp", linea(p.fono, 30)], ["Correo", linea(p.correo, 120)], ["Comuna", linea(p.ciudad, 60)],
    ["Servicios", (Array.isArray(p.modulos) ? p.modulos : []).map((m) => SERV[m]).filter(Boolean).join(", ")], ["Horario", linea(p.horario, 40)], ["Comentario", String(p.nota ?? "").trim().slice(0, 1000)]];
  return { asunto: `Nueva demo: ${linea(p.taller, 80)}`, texto: f.filter((x) => x[1]).map((x) => x.join(": ")).join("\n") + `\n\nEscribirle por WhatsApp: https://wa.me/${wa}\nVer en el CRM: https://crm.vulcapp.cl/#leads\n\nSi respondes este correo, le llega a ${linea(p.persona, 60)}.` };
}

async function persona(token, ip, env) {
  const r = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ secret: env.TURNSTILE_SECRETO, response: token, remoteip: ip || undefined }) });
  const d = await r.json();
  if (!d.success) console.warn("captcha", (d["error-codes"] || []).join(","));
  return d.success === true && d.action === "demo";
}

async function demo(req, env, ctx) {
  if (req.method !== "POST") return R({ error: "Método no válido" }, 405);
  if (req.headers.get("origin") !== new URL(req.url).origin) return R({ error: "Origen no válido" }, 403);
  const { success } = await env.LIMITE.limit({ key: req.headers.get("cf-connecting-ip") || "sin-ip" });
  if (!success) return R({ error: "Demasiados intentos. Espera un minuto." }, 429);
  const t = await req.text();
  if (t.length > 8000) return R({ error: "El mensaje es muy largo." }, 400);
  let p; try { p = JSON.parse(t); } catch { p = null; }
  if (!p || typeof p !== "object" || Array.isArray(p)) return R({ error: "Revisa los datos." }, 400);
  const { captcha, ...datos } = p;
  if (typeof captcha !== "string" || !captcha || captcha.length > 2048) return R({ error: "Recarga la página e inténtalo otra vez." }, 400);
  if (!(await persona(captcha, req.headers.get("cf-connecting-ip"), env))) return R({ error: "No pudimos comprobar que eres una persona. Inténtalo otra vez." }, 403);
  const r = await fetch(env.SUPABASE_URL + "/rest/v1/rpc/solicitar_demo_servidor", { method: "POST", headers: { apikey: env.SUPABASE_CLAVE_PUBLICA, "content-type": "application/json" }, body: JSON.stringify({ p: datos, p_clave: env.DEMO_CLAVE }) });
  if (!r.ok) { const e = await r.json().catch(() => ({})); return e.code === "P0001" ? R({ error: e.message }, 400) : R({ error: "No pudimos guardar la solicitud." }, 502); }
  // Si el correo falla, la solicitud igual quedó en el CRM
  if (!p.web && env.DEMO_CORREO) {
    const c = correoDemo(p);
    ctx.waitUntil(env.CORREO.send({ from: { name: "VulcApp", email: "avisos@vulcapp.cl" }, to: env.DEMO_CORREO, replyTo: linea(p.correo, 120), subject: c.asunto, text: c.texto }).catch((e) => console.error("correo demo", e.code, e.message)));
  } else if (!p.web) console.error("correo demo: falta DEMO_CORREO");
  return R({ ok: true });
}

// Cada hora comprueba que la base responda. Si falla dos veces seguidas, avisa por correo.
async function vigila(env) {
  const prueba = async () => {
    try {
      const r = await fetch(env.SUPABASE_URL + "/rest/v1/rpc/contacto", { method: "POST", headers: { apikey: env.SUPABASE_CLAVE_PUBLICA, "content-type": "application/json" }, body: "{}", signal: AbortSignal.timeout(15000) });
      await r.text();
      return r.ok ? "" : "La base respondió con el código " + r.status;
    } catch (e) { return "La base no respondió: " + e.message; }
  };
  if (!(await prueba())) return;
  await new Promise((r) => setTimeout(r, 20000));
  const f = await prueba();
  if (!f) return;
  console.error("vigila", f);
  if (env.DEMO_CORREO) await env.CORREO.send({ from: { name: "VulcApp", email: "avisos@vulcapp.cl" }, to: env.DEMO_CORREO, subject: "VulcApp: la base de datos no responde", text: f + ".\n\nLos talleres pueden seguir anotando ventas: quedan en su equipo y se envían cuando vuelva.\n\nRevisa https://status.supabase.com y https://supabase.com/dashboard. Este aviso se repite cada hora mientras siga la falla." });
}

async function noEsta(req, env) {
  const r = await env.ASSETS.fetch(new Request(new URL("/404", req.url)));
  return new Response(req.method === "HEAD" ? null : r.body, { status: 404, headers: r.headers });
}

export default {
  scheduled(evento, env, ctx) { ctx.waitUntil(vigila(env)); },
  async fetch(req, env, ctx) {
    if (new URL(req.url).pathname !== "/api/demo") return noEsta(req, env);
    try { return await demo(req, env, ctx); } catch (e) { console.error("demo", e.message); return R({ error: "No pudimos guardar la solicitud." }, 502); }
  },
};
