export function crearManejador({ sb, token, app, fetch }) {
  const origen = new URL(app).origin;
  const cors = { "Access-Control-Allow-Origin": origen, "Access-Control-Allow-Headers": "authorization,apikey,content-type,x-client-info", "Access-Control-Allow-Methods": "POST,OPTIONS" };
  const res = (d, s = 200) => new Response(JSON.stringify(d), { status: s, headers: { ...cors, "Content-Type": "application/json" } });
  const mp = async (ruta, metodo, cuerpo) => {
    const r = await fetch("https://api.mercadopago.com" + ruta, { method: metodo, headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" }, body: JSON.stringify(cuerpo) });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) { console.error("mercadopago", r.status, d.message); throw new Error("Mercado Pago no aceptó la solicitud. Revisa el correo e inténtalo otra vez."); }
    return d;
  };
  return async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
    try {
      const { data: { user } } = await sb.auth.getUser((req.headers.get("Authorization") || "").replace(/^Bearer /, ""));
      if (!user) return res({ error: "Inicia sesión" }, 401);
      const b = await req.json();
      if (b.accion === "cancelar") {
        const { data: m } = await sb.from("miembros").select("rol,empresas(mp_id)").eq("user_id", user.id).single();
        if (m?.rol !== "dueno") return res({ error: "Solo el dueño puede cancelar" }, 403);
        if (m.empresas.mp_id) await mp("/preapproval/" + encodeURIComponent(m.empresas.mp_id), "PUT", { status: "cancelled" });
        return res({ ok: true });
      }
      const correo = String(b.correo || "").trim();
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(correo)) return res({ error: "Escribe el correo de tu cuenta de Mercado Pago" }, 400);
      // El monto sale siempre de la base de datos, nunca del navegador
      const { data: p, error } = await sb.rpc("preparar_suscripcion", { p_user: user.id, p_modulos: b.modulos || [] });
      if (error) return res({ error: error.message }, 400);
      const s = await mp("/preapproval", "POST", { reason: "Vulcapp, " + p.nombre, external_reference: p.empresa, payer_email: correo, back_url: app, status: "pending", auto_recurring: { frequency: 1, frequency_type: "months", transaction_amount: p.monto, currency_id: "CLP" } });
      const g = await sb.rpc("guardar_pendiente", { p_empresa: p.empresa, p: { mp_id: s.id, modulos: p.modulos, monto: p.monto } });
      if (g.error) throw new Error("No se pudo guardar la suscripción");
      return res({ url: s.init_point });
    } catch (e) { return res({ error: e.message || "Error" }, 400); }
  };
}
