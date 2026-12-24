/* PDF que recibe el cliente. Nunca lleva el rango interno: solo precios finales. */
window.crearPdf=(J,x)=>{
const o=new J({unit:'mm',format:'a4',compress:true}),L=18,R=192,W=R-L,F=window.FUENTE,H=o.internal.pageSize.getHeight();
let f='helvetica';if(F){for(const[k,s]of[['r','normal'],['b','bold']]){o.addFileToVFS('hk-'+k+'.ttf',F[k]);o.addFont('hk-'+k+'.ttf','hk',s)}f='hk'}
const rgb=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)),C=rgb(x.taller.color||'#1b3fae'),claro=C.map(v=>Math.round(v+(255-v)*.92)),INK=[24,24,27],MUT=[98,98,106],LN=[222,222,226];
const $$=n=>(n<0?'-$':'$')+Math.abs(Math.round(n)).toLocaleString('es-CL');
const t=(s,X,Y,{b=0,z=10,c=INK,a='left',w}={})=>{o.setFont(f,b?'bold':'normal').setFontSize(z).setTextColor(...c);const v=w?o.splitTextToSize(String(s),w):[String(s)];v.forEach((l,i)=>o.text(l,X,Y+i*z*.47,{align:a}));return v.length*z*.47};
const ancho=(s,z,b)=>{o.setFont(f,b?'bold':'normal').setFontSize(z);return o.getTextWidth(String(s))};
let y=0;const salto=h=>{if(y+h>H-26){o.addPage();y=22;return true}};

/* Encabezado */
o.setFillColor(...C).rect(0,0,210,4,'F');
let tx=L;const T=x.taller;
if(T.logo){try{const p=o.getImageProperties(T.logo),k=Math.min(46/p.width,20/p.height),w=p.width*k,h=p.height*k;o.addImage(T.logo,L,14+(20-h)/2,w,h);tx=L+w+6}catch{}}
if(tx===L){o.setFillColor(...C).roundedRect(L,14,20,20,4,4,'F');t((T.nombre||'T').split(/\s+/).slice(0,2).map(s=>s[0]).join('').toUpperCase(),L+10,27,{b:1,z:20,c:[255,255,255],a:'center'});tx=L+26}
const anchoN=128-tx,hn=t(T.nombre||'Taller',tx,20,{b:1,z:15,w:anchoN});
let ty=20+hn-1.2;[T.rut&&'RUT '+T.rut,T.dir,[T.fono,T.correo].filter(Boolean).join('   ')].filter(Boolean).forEach(s=>ty+=t(s,tx,ty,{z:9,c:MUT,w:anchoN})+.4);
t('Cotización',R,20,{b:1,z:20,a:'right',c:C});t(x.folio||'Borrador',R,27.5,{b:1,z:11,a:'right'});
t('Emitida el '+x.fecha,R,33,{z:9,c:MUT,a:'right'});if(x.vence)t('Válida hasta el '+x.vence,R,37.6,{z:9,c:MUT,a:'right'});
y=Math.max(46,ty+4);

/* Cliente y vehículo */
o.setFillColor(...claro).roundedRect(L,y,W,29,3,3,'F');
t('Cliente',L+6,y+8,{z:9,c:MUT});let cy=y+14.5;cy+=t(x.cliente||'Sin nombre',L+6,cy,{b:1,z:12,w:72});if(x.fono)t(x.fono,L+6,cy+.6,{z:9.5,c:MUT});
t('Vehículo',L+86,y+8,{z:9,c:MUT});cy=y+14.5;cy+=t(x.vehiculo||'Sin indicar',L+86,cy,{b:1,z:12,w:x.patente?46:80});if(x.motor)t('Motor '+x.motor,L+86,cy+.6,{z:9.5,c:MUT});
if(x.patente){const p=x.patente.length===6?x.patente.replace(/(..)(..)(..)/,'$1·$2·$3'):x.patente;o.setFillColor(255,255,255).setDrawColor(...INK).setLineWidth(.7).roundedRect(R-41,y+7.5,35,14,1.8,1.8,'FD');t(p,R-23.5,y+15.3,{b:1,z:15,a:'center'});t('CHILE',R-23.5,y+19.6,{z:7,a:'center'})}
y+=40;

/* Trabajos */
const cab=()=>{o.setFillColor(...INK).roundedRect(L,y-6.2,W,10,2,2,'F');t('Trabajo',L+6,y+.2,{b:1,z:9.5,c:[255,255,255]});if(x.detalle)t('Precio',R-6,y+.2,{b:1,z:9.5,c:[255,255,255],a:'right'});y+=11};cab();
x.lineas.forEach((l,i)=>{o.setFont(f,'bold').setFontSize(11);const n=o.splitTextToSize(l.n,118),h=n.length*5.2+8;if(salto(h)){y+=4;cab()}
 n.forEach((s,j)=>t(s,L+6,y+j*5.2,{b:1,z:11}));if(l.cat)t(l.cat,L+6,y+n.length*5.2-.4,{z:9,c:MUT});if(x.detalle)t($$(l.p),R-6,y,{b:1,z:11,a:'right'});
 y+=h;if(i<x.lineas.length-1)o.setDrawColor(...LN).setLineWidth(.25).line(L+6,y-5.4,R-6,y-5.4)});

/* Totales a la derecha, lo que incluye a la izquierda */
const fil=[];if(x.detalle&&(x.desc||x.ajuste))fil.push(['Subtotal',$$(x.sub)]);if(x.desc)fil.push([`Descuento ${x.pct}%`,$$(-x.desc)]);if(x.ajuste)fil.push(['Ajuste acordado',$$(x.ajuste)]);
if(x.iva){fil.push(['Neto',$$(x.neto)],['IVA 19%',$$(x.ivaM)])}
const notas=[x.rep?`Repuestos de calidad ${x.cal.toLowerCase()}`:'',x.rep?'Mano de obra':'Solo mano de obra. No incluye repuestos'].filter(Boolean);
const obsH=x.nota?(()=>{o.setFont(f,'normal').setFontSize(9.5);return o.splitTextToSize(x.nota,78).length*4.5+9})():0;
salto(Math.max(fil.length*6.4+26,notas.length*6+10+obsH));y+=2;
const X=L+96;let a=y,b=y;
t('Qué incluye',L+6,a,{b:1,z:10});a+=6.4;notas.forEach(s=>{o.setDrawColor(...C).setLineWidth(.6).lines([[1.1,1.2],[2.1,-2.6]],L+6,a-1.2);t(s,L+11.5,a,{z:9.5,c:MUT,w:74});a+=5.8});
if(x.nota){a+=3;t('Observaciones',L+6,a,{b:1,z:10});a+=5.6;a+=t(x.nota,L+6,a,{z:9.5,c:MUT,w:78})}
fil.forEach(([n,v])=>{t(n,X+6,b,{z:10,c:MUT});t(v,R-6,b,{z:10,a:'right'});b+=6.4});b+=fil.length?-1:-5;
o.setFillColor(...C).roundedRect(X,b,R-X,20,3,3,'F');t(x.iva==='mas'||x.iva==='inc'?'Total con IVA':'Total',X+6,b+12,{b:1,z:11,c:[255,255,255]});
let z=21;while(ancho($$(x.total),z,1)>R-X-44&&z>12)z--;t($$(x.total),R-6,b+13,{b:1,z,c:[255,255,255],a:'right'});b+=20;
y=Math.max(a,b)+12;

/* Condiciones y aceptación */
if(T.cond){o.setFont(f,'normal').setFontSize(9);const s=o.splitTextToSize(T.cond,W-12);if(salto(s.length*4.3+12));t('Condiciones',L+6,y,{b:1,z:10});y+=5.6;s.forEach(l=>{if(salto(5));t(l,L+6,y,{z:9,c:MUT});y+=4.3});y+=8}
salto(28);y=Math.max(y,H-54);o.setDrawColor(...MUT).setLineWidth(.3);[['Nombre y firma del cliente',L+6,L+82],['Fecha',L+96,L+130]].forEach(([n,p,q])=>{o.line(p,y+12,q,y+12);t(n,p,y+17,{z:9,c:MUT})});t('Acepto esta cotización',L+6,y,{b:1,z:10});

/* Pie */
const n=o.getNumberOfPages();for(let i=1;i<=n;i++){o.setPage(i);o.setDrawColor(...LN).setLineWidth(.25).line(L,H-16,R,H-16);t([T.nombre,T.fono].filter(Boolean).join('   '),L,H-10.5,{z:8.5,c:MUT});t(n>1?`Página ${i} de ${n}`:x.folio||'',R,H-10.5,{z:8.5,c:MUT,a:'right'})}
return o};
