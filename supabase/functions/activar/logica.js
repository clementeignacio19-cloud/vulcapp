// Activa una cuenta con el enlace de un solo uso. El enlace es la autorización: no hay sesión previa.
const H={'access-control-allow-origin':'*','access-control-allow-headers':'authorization, x-client-info, apikey, content-type','content-type':'application/json'};
const R=(o,s=200)=>new Response(JSON.stringify(o),{status:s,headers:H});
export const huella=async t=>[...new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(t)))].map(b=>b.toString(16).padStart(2,'0')).join('');
export const crearManejador=({sb})=>async rq=>{
  if(rq.method==='OPTIONS')return new Response(null,{headers:H});if(rq.method!=='POST')return R({error:'Método no válido'},405);
  try{
    const b=await rq.json().catch(()=>({})),t=String(b?.token||''),malo=()=>R({error:'Este enlace ya se usó o venció. Pídenos uno nuevo.'},410);
    if(!/^[0-9a-f]{64}$/.test(t))return malo();
    const h=await huella(t),{data:a,error}=await sb.rpc('ver_alta',{p_hash:h});if(error)throw error;if(!a)return malo();
    if(b.clave==null)return R(a);
    const clave=String(b.clave),persona=String(b.persona||a.persona||'').slice(0,60);
    if(clave.length<8||clave.length>72)return R({error:'Usa una contraseña de 8 a 72 caracteres.'},400);
    const{data:u,error:e}=await sb.auth.admin.createUser({email:a.correo,password:clave,email_confirm:true,user_metadata:{persona}});
    if(e){if(e.code==='email_exists'||/already/i.test(e.message))return R({error:'existe',correo:a.correo},409);if(/weak|password/i.test((e.code||'')+e.message))return R({error:'Usa una contraseña más segura.'},400);throw e}
    const{error:x}=await sb.rpc('usar_alta',{p_hash:h,p_user:u.user.id,p_persona:persona});
    if(x){await sb.auth.admin.deleteUser(u.user.id);return malo()}
    return R({ok:true,correo:a.correo});
  }catch(e){console.error(e);return R({error:'No pudimos activar la cuenta. Inténtalo otra vez.'},500)}
};
