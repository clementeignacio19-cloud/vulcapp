// El cobro mensual por Mercado Pago se retiró: VulcApp vende solo el plan anual, que se activa desde el CRM.
const H = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization,apikey,content-type,x-client-info", "Content-Type": "application/json" };
Deno.serve((r) => r.method === "OPTIONS" ? new Response("ok", { headers: H }) : new Response(JSON.stringify({ error: "El link mensual ya no existe. Activa el plan anual desde el CRM." }), { status: 410, headers: H }));
