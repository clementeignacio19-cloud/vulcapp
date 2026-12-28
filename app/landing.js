/* Página de inicio pública. Se ve solo sin sesión; #entrar y #demo abren el acceso. Va en el <head> para no parpadear. */
if(location.hostname==='www.vulcapp.cl')location.replace('https://vulcapp.cl'+location.pathname+location.search+location.hash);
{const R=document.documentElement,C=window.VULCAPP_CONFIG||{};
const sesion=()=>{try{return Object.keys(localStorage).some(k=>/^sb-.+-auth-token$/.test(k))}catch{return false}},
 instalada=()=>navigator.standalone===true||matchMedia('(display-mode: standalone)').matches,
 acceso=()=>/^#(entrar$|demo$|alta=|clave=|error|access_token)|type=recovery/.test(location.hash);
const ver=()=>{const antes='l' in R.dataset,si=!!C.url&&!window.VULCAPP&&!sesion()&&!instalada()&&!acceso();if(si)R.dataset.l='';else delete R.dataset.l;if(antes!==si&&(!si||/^#?(inicio)?$/.test(location.hash)))scrollTo(0,0)};
ver();addEventListener('hashchange',ver)}
