// Crea o cancela la suscripción mensual del taller en Mercado Pago
import { createClient } from "npm:@supabase/supabase-js@2";
import { crearManejador } from "./logica.js";
const env = (k: string) => Deno.env.get(k)!;
const sb = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
Deno.serve(crearManejador({ sb, token: env("MP_ACCESS_TOKEN"), app: env("APP_URL"), fetch }));
