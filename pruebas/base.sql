\set ON_ERROR_STOP 1
\set QUIET 1
create schema t;grant usage on schema t to public;
create function t.soy(p int,taller text default '') returns void language plpgsql as $$begin perform set_config('t.uid','00000000-0000-0000-0000-0000000000'||lpad(p::text,2,'0'),false);perform set_config('request.headers',json_build_object('x-taller',taller)::text,false);end$$;
create function t.falla(q text,esp text) returns void language plpgsql as $$declare m text;begin begin execute q;exception when others then m:=sqlerrm;end;
  if m is null then raise exception 'DEBIO FALLAR: %',q;elsif m not ilike '%'||esp||'%' then raise exception 'FALLO DISTINTO en %: % (esperado: %)',q,m,esp;end if;end$$;
create function t.ok(b boolean,n text) returns void language plpgsql as $$begin if b is not true then raise exception 'NO CUMPLE: %',n;end if;raise notice 'ok %',n;end$$;
grant execute on all functions in schema t to public;
-- 01 dueña A, 02 trabajador A, 03 cotizadora A, 04 otro trabajador A, 10 dueño B, 20 admin, 30 nadie
alter table auth.users disable trigger solo_invitados;
insert into auth.users(id,email) select ('00000000-0000-0000-0000-0000000000'||n)::uuid,'u'||n||'@x.cl' from unnest(array['01','02','03','04','10','20','30']) n;
alter table auth.users enable trigger solo_invitados;
insert into empresas(id,nombre,modulos) values('00000000-0000-0000-0000-00000000000a','A','{cot,trab,veh,vulca}'),('00000000-0000-0000-0000-00000000000b','B','{cot,trab,veh,vulca}');
insert into miembros(user_id,empresa_id,rol,nombre,correo) select ('00000000-0000-0000-0000-0000000000'||n)::uuid,('00000000-0000-0000-0000-00000000000'||e)::uuid,r,m,'u'||n||'@x.cl' from (values('01','a','dueno','Ana'),('02','a','trabajador','Tito'),('03','a','cotizador','Cora'),('04','a','trabajador','Otro'),('10','b','dueno','Beto')) v(n,e,r,m);
insert into admins(user_id,rol,nombre) values('00000000-0000-0000-0000-000000000020','admin','Adm');
select (now() at time zone 'America/Santiago')::date::text hoy,((now() at time zone 'America/Santiago')::date-1)::text ayer,((now() at time zone 'America/Santiago')::date-5)::text viejo,((now() at time zone 'America/Santiago')::date+1)::text manana \gset
\set V '{"n":"Pinchazo","t":"n","q":1,"p":5000,"x":0,"m":"Efectivo","b":"Tito","h":"10:00","o":"","pt":""}'
set role authenticated;
select t.soy(2);
select venta(:'hoy','venta001','registrar',:'V');select venta(:'hoy','venta001','registrar',:'V');
select t.falla(format('select venta(%L,%L,%L,%L)',:'viejo','venta002','registrar',:'V'),'ventas de hoy');
select t.falla(format('select venta(%L,%L,%L,%L)',:'manana','venta002','registrar',:'V'),'no ha llegado');
select t.falla(format('select venta(%L,%L,%L,%L)',:'hoy','venta002','registrar','{"n":"x","q":1,"p":"-5","x":0,"m":"Efectivo"}'),'monto');
select t.falla(format('select escribir_doc(%L,%L,null,%L)','vulca_dias',:'hoy','borrar'),'no se modifican');
select t.falla(format('select escribir_doc(%L,%L,%L,%L)','vulca_dias',:'hoy','{"v":{}}','guardar'),'no se modifican');
select t.falla(format('select venta(%L,%L,%L,%L)',:'hoy','venta001','anular','{"motivo":""}'),'por qué');
select t.soy(4);
select t.ok(leer_docs('vulca_dias')#>'{docs,0,data,v}'='{}','un trabajador no ve las ventas de otro');
select t.falla(format('select venta(%L,%L,%L,%L)',:'hoy','venta001','anular','{"motivo":"prueba"}'),'tuyas');
select t.soy(1);
select t.falla(format('select escribir_doc(%L,%L,null,%L)','vulca_dias',:'hoy','borrar'),'no se modifican');
select t.ok(leer_docs('vulca_dias')#>>'{docs,0,data,v,venta001,u}'='Tito','queda la cuenta que registró');
select t.soy(2);
select venta(:'hoy','venta001','anular','{"motivo":"Monto equivocado"}');
select venta(:'hoy','venta003','registrar',(:'V'::jsonb||'{"pt":"abcd12","ree":"venta001"}')::jsonb);
select t.falla(format('select venta(%L,%L,%L,%L)',:'hoy','venta003','patente','{"pt":"ZZZZ99"}'),'ya tiene patente');
select t.falla('select leer_cambios()','dueño');
select t.soy(1);
select t.ok(leer_docs('vulca_dias')#>>'{docs,0,data,v,venta001,an,motivo}'='Monto equivocado' and leer_docs('vulca_dias')#>>'{docs,0,data,v,venta001,p}'='5000','la venta anulada conserva monto y motivo');
select t.ok(leer_docs('vulca_dias')#>>'{docs,0,data,v,venta003,ree}'='venta001','la venta nueva apunta a la anulada');
select t.ok(jsonb_array_length(leer_docs('historial',p_patente=>'ABCD12')->'docs')=1 and jsonb_array_length(leer_docs('autos')->'docs')=1,'venta con patente llega al historial y a la ficha');
select t.ok(leer_cambios()#>>'{0,accion}'='anular' and leer_cambios()#>>'{0,quien}'='Tito','la anulación queda en el registro');
-- trabajador y clientes
select escribir_doc('autos','ABCD12','{"marca":"Kia","cliente":"Juan Perez","fono":"912345678","nota":"vip","ts":1}','guardar');
select t.soy(2);
select t.ok(not (leer_docs('autos')#>'{docs,0,data}')?|array['cliente','fono','nota'],'el trabajador no recibe datos del cliente');
select t.ok(not (leer_docs('historial')#>'{docs,0,data}')?'monto','el trabajador no recibe montos del historial');
select escribir_doc('autos','ABCD12','{"marca":"Kia","modelo":"Rio","cliente":"Falso","fono":"1"}','guardar');
select t.falla('select escribir_doc(''autos'',''ABCD12'',null,''borrar'')','Eliminar datos');
select t.falla('select escribir_doc(''historial'',''m-1'',''{"tipo":"mec","monto":1}'',''guardar'')','rol');
select t.soy(1);
select t.ok(leer_docs('autos')#>>'{docs,0,data,cliente}'='Juan Perez' and leer_docs('autos')#>>'{docs,0,data,modelo}'='Rio','el trabajador completa el auto sin pisar al cliente');
-- trabajos cobrados
select t.soy(3);
select escribir_doc('historial','m-1',json_build_object('patente','ABCD12','fecha',:'hoy','tipo','mec','monto',50000,'m','Efectivo','trabajos',json_build_array('Frenos'),'ts',1,'nota','')::jsonb,'guardar');
select t.falla('select escribir_doc(''historial'',''m-1'',null,''borrar'')','no se borra');
select t.falla('select escribir_doc(''historial'',''m-1'',''{"monto":1}'',''mezclar'')','no se modifica');
select escribir_doc('historial','m-1','{"nota":"ok"}','mezclar');
select t.falla('select anular_trabajo(''m-1'','''')','por qué');
select anular_trabajo('m-1','Se registró dos veces');
select t.falla('select escribir_doc(''historial'',''m-1'',''{"an":null}'',''mezclar'')','anulado');
-- folios
select escribir_doc('cotizaciones','c1','{"num":7,"est":"Realizada","ts":1,"d":{"patente":"ABCD12","cliente":"Juan Perez","fono":"9","nota":"x","lines":[]}}','guardar');
select escribir_doc('cotizaciones','c2','{"num":7,"est":"Realizada","ts":1,"d":{"lines":[]}}','guardar');
select escribir_doc('cotizaciones','c2',null,'borrar');
select escribir_doc('cotizaciones','c3','{"num":7,"est":"Realizada","ts":1,"d":{"lines":[]}}','guardar');
select t.ok((select array_agg(d#>>'{data,num}' order by d->>'id') from jsonb_array_elements(leer_docs('cotizaciones')->'docs') d)=array['1','3'],'los números de cotización no se repiten ni se reutilizan');
select t.falla('select leer_cambios()','dueño');
-- fila
select fila_mover('f-aaaaaa','recibir','{"patente":"FILA11","km":"1000","sv":"aceite"}');select fila_mover('f-aaaaaa','tomar','{"mec":"Tito"}');select fila_mover('f-aaaaaa','listo','{"mec":"Tito","ot":["Frenos"]}');
select fila_mover('f-aaaaaa','cobrar',json_build_object('monto','20000','m','Tarjeta','fecha',:'hoy','prox','','trabajos',json_build_array('Frenos'))::jsonb);
select t.ok(leer_docs('historial',p_patente=>'FILA11')#>>'{docs,0,data,u}'='Cora','el cobro de la fila guarda quién lo hizo');
-- borrar datos personales
select t.falla('select borrar_datos(''ABCD12'')','dueño');
select t.soy(1);
select borrar_datos('ABCD12');
select t.ok(leer_docs('vulca_dias')#>>'{docs,0,data,v,venta003,p}'='5000' and leer_docs('vulca_dias')#>>'{docs,0,data,v,venta003,pt}'='','al eliminar datos quedan los montos');
-- otro taller, sin taller, anónimo
select t.soy(10);
select t.ok(jsonb_array_length(leer_docs('historial')->'docs')=0 and jsonb_array_length(leer_docs('cotizaciones')->'docs')=0,'un taller no ve datos de otro');
select t.soy(10,'00000000-0000-0000-0000-00000000000a');
select t.ok(mi_cuenta()#>>'{empresa,nombre}'='B','pedir el local de otro no sirve');
select t.falla('select enlace_clave(''u02@x.cl'')','No puedes');select t.falla('select central_leer(''empresas'')','Sin acceso');select t.falla('select crear_sucursal(''00000000-0000-0000-0000-00000000000b'',''X2'')','Sin acceso');
select t.falla('select * from docs','permission denied');select t.falla('select * from cambios','permission denied');select t.falla('select * from claves','permission denied');
select t.soy(30);select t.falla('select leer_docs(''autos'')','Sin taller');
-- sucursal
select t.soy(20);
select crear_sucursal('00000000-0000-0000-0000-00000000000a','A Norte') suc \gset
select t.ok(jsonb_array_length(central_leer('empresas'))=2,'la sucursal no aparece como otra cuenta');
select t.soy(1,:'suc');
select t.ok(mi_cuenta()#>>'{empresa,nombre}'='A Norte' and jsonb_array_length(mi_cuenta()->'talleres')=2,'la dueña cambia de local');
select t.ok(jsonb_array_length(leer_docs('vulca_dias')->'docs')=0,'cada local tiene sus datos aparte');
select venta(:'hoy','venta009','registrar',:'V');
select invitar('u02@x.cl','trabajador') tk \gset
select t.falla('select invitar(''u10@x.cl'',''trabajador'')','otro taller');
select t.soy(2);select aceptar_alta(:'tk','Tito');select t.soy(2,:'suc');
select t.ok(mi_cuenta()#>>'{empresa,nombre}'='A Norte','una persona puede trabajar en dos locales');
select t.soy(2,'nada');select t.ok(mi_cuenta()#>>'{empresa,nombre}'='A','sin local elegido entra al principal');
-- contraseña
select t.soy(1);select enlace_clave('u02@x.cl') k \gset
select t.falla('select enlace_clave(''u01@x.cl'')','No puedes');
select t.soy(20);select central_enlace_clave('00000000-0000-0000-0000-00000000000a') k2 \gset
reset role;set role service_role;
select t.ok((ver_clave(encode(sha256(convert_to(:'k','UTF8')),'hex'))->>'correo')='u02@x.cl' and usar_clave(encode(sha256(convert_to(:'k','UTF8')),'hex')) is not null and usar_clave(encode(sha256(convert_to(:'k','UTF8')),'hex')) is null,'el enlace de contraseña sirve una vez');
reset role;
-- registro cerrado y vencimiento
select t.falla('insert into auth.users(email) values(''intruso@x.cl'')','Registro cerrado');
update empresas set prueba_hasta=now()-interval '1 day' where id='00000000-0000-0000-0000-00000000000a';
set role authenticated;select t.soy(1,:'suc');
select t.falla(format('select venta(%L,%L,%L,%L)',:'hoy','venta010','registrar',:'V'),'vencida');
select t.ok(jsonb_array_length(leer_docs('vulca_dias')->'docs')=1,'con el plan vencido se puede leer y descargar');
select t.falla('select anular_trabajo(''m-1'',''prueba'')','vencida');
select t.soy(20);select activar_plan('00000000-0000-0000-0000-00000000000a',14,237988,false) is not null;
select t.ok((select sum((x#>>'{data,cobrado}')::int) from jsonb_array_elements(central_leer('empresas')) x)=237988,'el CRM suma el plan pagado');
select t.soy(1,:'suc');select t.ok((mi_cuenta()#>>'{empresa,al_dia}')::boolean,'el plan de la matriz cubre la sucursal');
-- dos pasos
reset role;insert into auth.mfa_factors(user_id,status) values('00000000-0000-0000-0000-000000000020','verified');set role authenticated;select t.soy(20);
select t.falla('select central_leer(''empresas'')','Sin acceso');select set_config('t.aal','aal2',false);select t.ok(jsonb_array_length(central_leer('empresas'))>0,'con dos pasos la central pide el código');
select activar_cortesia('00000000-0000-0000-0000-00000000000b',12,'Primer taller') is not null;
select t.ok((select x#>>'{data,cortesia}'='true' and x#>>'{data,est}'='Activa' and x#>>'{data,cobrado}'='0' from jsonb_array_elements(central_leer('empresas')) x where x#>>'{data,n}'='B'),'la cortesía queda activa y no suma ventas');
select activar_plan('00000000-0000-0000-0000-00000000000b',12,237988,false) is not null;
select t.ok((select x#>>'{data,cortesia}'='false' from jsonb_array_elements(central_leer('empresas')) x where x#>>'{data,n}'='B'),'al pagar deja de ser cortesía');
select t.soy(1);select t.falla('select activar_cortesia(''00000000-0000-0000-0000-00000000000a'',12)','administrador');
reset role;set role anon;select t.falla('select leer_docs(''autos'')','permission denied');select t.falla('select venta('''','''','''')','permission denied');
