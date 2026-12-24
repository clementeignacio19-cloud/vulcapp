/* PDF de la cotización que VulcApp le entrega a un cliente */
window.cotizaPdf=async(J,q,c)=>{
const o=new J({unit:'mm',format:'a4',compress:true}),L=18,R=192,F=window.FUENTE;let f='helvetica';if(F){for(const[k,s]of[['r','normal'],['b','bold']]){o.addFileToVFS('in-'+k+'.ttf',F[k]);o.addFont('in-'+k+'.ttf','in',s)}f='in'}
const AZ=[23,33,43],NA=[255,89,31],MUT=[86,100,115],LN=[221,227,233],$$=n=>(n<0?'-$':'$')+Math.abs(Math.round(n)).toLocaleString('es-CL');
const t=(s,X,Y,{b=0,z=10,c=AZ,a='left',w}={})=>{o.setFont(f,b?'bold':'normal').setFontSize(z).setTextColor(...c);const v=w?o.splitTextToSize(String(s),w):[String(s)];v.forEach((l,i)=>o.text(l,X,Y+i*z*.47,{align:a}));return v.length*z*.47};
try{const im=new Image;im.src='data:image/svg+xml,'+encodeURIComponent(VLOGO.full.replace('<svg ','<svg xmlns="http://www.w3.org/2000/svg" width="1016" height="296" ').replace(/currentColor/g,'#17212B'));await im.decode();const k=document.createElement('canvas');k.width=1016;k.height=296;k.getContext('2d').drawImage(im,0,0);o.addImage(k.toDataURL('image/png'),'PNG',L,14,48,14)}catch{t('VulcApp',L,24,{b:1,z:22})}
o.setFillColor(...NA).rect(0,0,210,3,'F');t('Cotización',R,20,{b:1,z:20,a:'right'});t(q.folio,R,27,{b:1,z:11,a:'right',c:NA});t('Emitida el '+q.fecha,R,32.5,{z:9,c:MUT,a:'right'});t('Válida hasta el '+q.vence,R,37,{z:9,c:MUT,a:'right'});
let y=48;o.setFillColor(243,245,247).roundedRect(L,y,R-L,25,3,3,'F');t('Preparada para',L+6,y+8,{z:9,c:MUT});t(q.n,L+6,y+14.5,{b:1,z:13,w:96});t([q.contacto,q.correo].filter(Boolean).join('   '),L+6,y+20.5,{z:9.5,c:MUT});y+=37;
o.setFillColor(...AZ).roundedRect(L,y-6.2,R-L,10,2,2,'F');t('Servicio',L+6,y+.2,{b:1,z:9.5,c:[255,255,255]});t('Mensual',R-6,y+.2,{b:1,z:9.5,c:[255,255,255],a:'right'});y+=12;
q.items.forEach((i,n)=>{t(i.n,L+6,y,{b:1,z:11});if(i.d)t(i.d,L+6,y+5,{z:9,c:MUT,w:118});t($$(i.p),R-6,y,{b:1,z:11,a:'right'});y+=i.d?13:9;if(n<q.items.length-1)o.setDrawColor(...LN).setLineWidth(.25).line(L+6,y-5.4,R-6,y-5.4)});y+=2;
const X=114,fil=[];if(q.desc||q.ivaM)fil.push(['Subtotal',$$(q.sub)]);if(q.desc)fil.push([`Descuento ${q.pct}%`,$$(-q.desc)]);if(q.ivaM)fil.push(['Neto',$$(q.neto)],['IVA 19%',$$(q.ivaM)]);fil.forEach(([a,b])=>{t(a,X+6,y,{z:10,c:MUT});t(b,R-6,y,{z:10,a:'right'});y+=6.4});
o.setFillColor(...AZ).roundedRect(X,y-1,R-X,22,3,3,'F');t('Total al mes',X+6,y+8,{b:1,z:10,c:[255,255,255]});if(q.iva)t('IVA incluido',X+6,y+13.5,{z:8.5,c:[180,192,204]});t($$(q.total),R-6,y+12.4,{b:1,z:19,c:NA,a:'right'});y+=34;
if(q.nota){t('Condiciones',L+6,y,{b:1,z:10});y+=5.6;t(q.nota,L+6,y,{z:9.5,c:MUT,w:160})}
o.setDrawColor(...LN).setLineWidth(.25).line(L,281,R,281);t(['VulcApp',c.correo,c.fono].filter(Boolean).join('   '),L,286.5,{z:8.5,c:MUT});t(q.folio,R,286.5,{z:8.5,c:MUT,a:'right'});return o};
