// Recibe los avisos de Mercado Pago. Se despliega con --no-verify-jwt: la firma reemplaza al inicio de sesión
import { createClient } from "npm:@supabase/supabase-js@2";
import { crearManejador } from "./logica.js";
const env = (k: string) => Deno.env.get(k)!;
const sb = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
Deno.serve(crearManejador({ sb, token: env("MP_ACCESS_TOKEN"), secreto: env("MP_WEBHOOK_SECRET"), fetch }));
