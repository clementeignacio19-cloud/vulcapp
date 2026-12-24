export async function firmar(secreto, texto) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(secreto), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return [...new Uint8Array(await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(texto)))].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const igual = (a, b) => { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; };
export function crearManejador({ sb, token, secreto, fetch }) {
  const mp = async (ruta, op = {}) => {
    const r = await fetch("https://api.mercadopago.com" + ruta, { ...op, headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" } });
    if (!r.ok) throw new Error("mercadopago " + r.status);
    return r.json();
  };
  const rpc = async (f, a) => { const { data, error } = await sb.rpc(f, a); if (error) throw new Error(f + ": " + error.message); return data; };
  // Nunca se confía en el contenido del aviso: se consulta el estado real a Mercado Pago
  const actualizar = async (id) => {
    const s = await mp("/preapproval/" + encodeURIComponent(id));
    const anterior = await rpc("aplicar_suscripcion", { p_empresa: s.external_reference, p_mp: s.id, p_estado: s.status, p_monto: Math.round(+s.auto_recurring?.transaction_amount || 0), p_proximo: s.next_payment_date || null });
    if (anterior) await mp("/preapproval/" + encodeURIComponent(anterior), { method: "PUT", body: JSON.stringify({ status: "cancelled" }) });
  };
  return async (req) => {
    const u = new URL(req.url), id = u.searchParams.get("data.id") || "", tipo = u.searchParams.get("type") || "";
    const f = Object.fromEntries((req.headers.get("x-signature") || "").split(",").map((p) => p.trim().split("=")));
    const rid = req.headers.get("x-request-id") || "";
    if (!id || !f.ts || !f.v1) return new Response("firma", { status: 401 });
    const texto = `id:${id.toLowerCase()};` + (rid ? `request-id:${rid};` : "") + `ts:${f.ts};`;
    if (!igual(await firmar(secreto, texto), f.v1)) return new Response("firma", { status: 401 });
    try {
      if (tipo === "subscription_preapproval") await actualizar(id);
      else if (tipo === "subscription_authorized_payment") {
        const p = await mp("/authorized_payments/" + encodeURIComponent(id));
        await rpc("registrar_pago", { p_empresa: p.external_reference, p_pago: String(p.id), p_monto: Math.round(+p.transaction_amount || 0), p_estado: p.payment?.status || p.status });
        if (p.preapproval_id) await actualizar(p.preapproval_id);
      }
      return new Response("ok");
    } catch (e) { console.error(e.message); return new Response("reintentar", { status: 500 }); }
  };
}
