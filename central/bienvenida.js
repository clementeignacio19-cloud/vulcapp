/* PDF de bienvenida: datos para el primer ingreso a la cuenta de prueba */
window.bienvenidaPdf=async(J,d,c)=>{
const o=new J({unit:'mm',format:'a4',compress:true}),L=18,R=192,F=window.FUENTE;let f='helvetica';if(F){for(const[k,s]of[['r','normal'],['b','bold']]){o.addFileToVFS('in-'+k+'.ttf',F[k]);o.addFont('in-'+k+'.ttf','in',s)}f='in'}
const AZ=[23,33,43],NA=[255,89,31],MUT=[86,100,115],LN=[221,227,233],BL=[255,255,255];
const t=(s,X,Y,{b=0,z=11,c=AZ,w}={})=>{o.setFont(f,b?'bold':'normal').setFontSize(z).setTextColor(...c);const v=w?o.splitTextToSize(String(s),w):[String(s)];v.forEach((l,i)=>o.text(l,X,Y+i*z*.5));return v.length*z*.5};
o.setFillColor(...AZ).rect(0,0,210,46,'F');
try{const im=new Image;im.src='data:image/svg+xml,'+encodeURIComponent(VLOGO.full.replace('<svg ','<svg xmlns="http://www.w3.org/2000/svg" width="1016" height="296" ').replace(/currentColor/g,'#FFFFFF'));await im.decode();const k=document.createElement('canvas');k.width=1016;k.height=296;k.getContext('2d').drawImage(im,0,0);o.addImage(k.toDataURL('image/png'),'PNG',L,14,62,18.1)}catch{t('VulcApp',L,28,{b:1,z:26,c:BL})}
let y=64;y+=t('Tu cuenta de prueba está lista',L,y,{b:1,z:23,w:R-L})+1;
y+=t(`Hola ${d.persona||''}, creamos la cuenta de ${d.taller} en VulcApp. Dura ${d.dias===1?'1 día':d.dias+' días'} desde tu primer ingreso.`.replace('Hola ,','Hola,'),L,y,{z:12,c:MUT,w:R-L})+7;
o.setFillColor(243,245,247).roundedRect(L,y,R-L,62,3,3,'F');const X=L+8;let k=y+11;
[['Página','vulcapp.cl'],['Correo',d.correo],['Clave de prueba',d.clave]].forEach(([a,v],i)=>{t(a,X,k,{z:10,c:MUT});let z=i===2?19:14;o.setFont(f,'bold');while(z>8&&o.setFontSize(z).getTextWidth(v)>R-X-8)z--;t(v,X,k+(i===2?8:6.5),{b:1,z,c:i===2?[201,61,10]:AZ});if(!i)o.link(X,k-3,60,11,{url:'https://vulcapp.cl/#entrar'});k+=17});
y+=75;t('Cómo entrar',L,y,{b:1,z:15});y+=9;
['Entra a vulcapp.cl y toca Ingresar.','Escribe tu correo y la clave de prueba, tal como aparecen arriba.','VulcApp te pedirá crear tu propia clave. Desde ahí, entras siempre con esa.'].forEach((s,i)=>{o.setFillColor(...NA).circle(L+3.6,y-1.4,3.6,'F');o.setFont(f,'bold').setFontSize(10).setTextColor(...AZ);o.text(String(i+1),L+3.6,y,{align:'center'});y+=t(s,L+12,y,{z:11.5,w:R-L-12})+5});
o.setFillColor(...NA).roundedRect(L,y,62,12,2.5,2.5,'F');o.setFont(f,'bold').setFontSize(12).setTextColor(...AZ);o.text('Ingresar a VulcApp',L+31,y+7.7,{align:'center'});o.link(L,y,62,12,{url:'https://vulcapp.cl/#entrar'});y+=26;
t('Ten en cuenta',L,y,{b:1,z:13});y+=7;y+=t(`La clave de prueba sirve una sola vez y vence el ${d.vence}. No compartas este documento. Si la clave vence o se pierde, pídenos una nueva.`,L,y,{z:10.5,c:MUT,w:R-L})+7;
if(d.servicios.length){t('Qué incluye tu prueba',L,y,{b:1,z:13});y+=7;t(d.servicios.join(', ')+'.',L,y,{z:10.5,c:MUT,w:R-L})}
o.setDrawColor(...LN).setLineWidth(.25).line(L,279,R,279);t(['¿Dudas? Escríbenos:',c.correo||'contacto@vulcapp.cl',c.fono].filter(Boolean).join('   '),L,285.5,{z:9.5,c:MUT});return o};
