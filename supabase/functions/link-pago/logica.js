// Crea el link de pago mensual de una cotización. Solo el equipo de VulcApp. El monto sale de la base de datos.
export function crearManejador({ sb, token, app, fetch }) {
  const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization,apikey,content-type,x-client-info", "Access-Control-Allow-Methods": "POST,OPTIONS" };
  const res = (d, s = 200) => new Response(JSON.stringify(d), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
  const mp = (ruta, method, cuerpo) => fetch("https://api.mercadopago.com" + ruta, { method, headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" }, body: JSON.stringify(cuerpo) });
  return async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
    try {
      const { data: { user } } = await sb.auth.getUser((req.headers.get("Authorization") || "").replace(/^Bearer /, ""));
      if (!user) return res({ error: "Inicia sesión" }, 401);
      const b = await req.json().catch(() => ({})), correo = String(b.correo || "").trim();
      const { data: p, error } = await sb.rpc("datos_link", { p_user: user.id, p_cot: String(b.cot || "") });
      if (error) return res({ error: error.message }, 400);
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(correo)) return res({ error: "Escribe el correo con que el cliente usa Mercado Pago" }, 400);
      if (!token) return res({ error: "Falta conectar tu cuenta de Mercado Pago" }, 503);
      const r = await mp("/preapproval", "POST", { reason: "VulcApp, " + p.nombre + (p.folio ? ", cotización " + p.folio : ""), external_reference: p.empresa, payer_email: correo, back_url: app, status: "pending", auto_recurring: { frequency: 1, frequency_type: "months", transaction_amount: p.monto, currency_id: "CLP" } });
      const s = await r.json().catch(() => ({}));
      if (!r.ok || !s.init_point) { console.error("mercadopago", r.status, s.message); return res({ error: "Mercado Pago no aceptó la solicitud. Revisa el correo del cliente." }, 502); }
      const g = await sb.rpc("guardar_link", { p_cot: String(b.cot), p_empresa: p.empresa, p_mp: s.id, p_url: s.init_point, p_modulos: p.modulos, p_monto: p.monto });
      if (g.error) { await mp("/preapproval/" + encodeURIComponent(s.id), "PUT", { status: "cancelled" }); throw new Error(g.error.message); }
      // El link anterior deja de servir
      if (p.anterior) await mp("/preapproval/" + encodeURIComponent(p.anterior), "PUT", { status: "cancelled" }).catch(() => {});
      return res({ url: s.init_point });
    } catch (e) { console.error(e); return res({ error: "No se pudo crear el link. Inténtalo otra vez." }, 500); }
  };
}
