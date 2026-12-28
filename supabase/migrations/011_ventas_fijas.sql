-- Ventas y cobros que no se borran ni se editan: se anulan con un motivo. Registro de cambios, sucursales, folio único,
-- historial por partes, datos de clientes fuera del alcance del trabajador, enlace para nueva contraseña y registro cerrado.

/* ---------- Sucursales: una suscripción, varios locales con datos y equipo aparte ---------- */
alter table empresas add column matriz uuid references empresas on delete cascade,add column folio int not null default 0,add constraint matriz_no_propia check(matriz<>id);
create index on empresas(matriz);
alter table miembros drop constraint miembros_pkey,add primary key(user_id,empresa_id);
create index on pagos(empresa_id);
create index docs_borrados on docs(empresa_id,actualizado) where data is null;
create index docs_hist_patente on docs(empresa_id,(data->>'patente')) where col='historial';
create index docs_hist_fecha on docs(empresa_id,(data->>'fecha')) where col='historial';

-- El local activo viaja en el encabezado x-taller; si no viene o no es suyo, se usa el primero de la persona
create or replace function mi_empresa_id() returns uuid language sql stable security definer set search_path=public as $$
  select empresa_id from miembros where user_id=auth.uid() order by (empresa_id::text=coalesce(nullif(current_setting('request.headers',true),'')::json->>'x-taller','')) desc,creado,empresa_id limit 1$$;
create function mis_empresas() returns setof uuid language sql stable security definer set search_path=public as $$select empresa_id from miembros where user_id=auth.uid()$$;
create function mi_rol() returns text language sql stable security definer set search_path=public as $$select rol from miembros where user_id=auth.uid() and empresa_id=mi_empresa_id()$$;
create function mi_nombre() returns text language sql stable security definer set search_path=public as $$select coalesce(nullif(nombre,''),correo) from miembros where user_id=auth.uid() and empresa_id=mi_empresa_id()$$;
drop policy pulso_propio on pulso;
create policy pulso_propio on pulso for select to authenticated using(empresa_id in(select mis_empresas()));
-- La sucursal usa la suscripción de su casa matriz
create or replace function al_dia(e empresas) returns boolean language sql stable security definer set search_path=public as $$
  select x.estado='activa' and coalesce(x.pagado_hasta,now())>=now() or x.prueba_hasta>now() or coalesce(x.pagado_hasta>now(),false) from empresas x where x.id=coalesce(e.matriz,e.id)$$;
create or replace function solo_dueno() returns uuid language plpgsql stable security definer set search_path=public as $$begin
  if mi_rol() is distinct from 'dueno' then raise exception 'Solo el dueño puede hacer esto';end if;return mi_empresa_id();end$$;

/* ---------- Registro de cambios ---------- */
create table cambios(id bigint generated always as identity primary key,empresa_id uuid not null references empresas on delete cascade,ts timestamptz not null default now(),uid uuid,quien text,rol text,col text not null,doc text not null,accion text not null,motivo text,antes jsonb,despues jsonb);
create index on cambios(empresa_id,id desc);
alter table cambios enable row level security;revoke all on cambios from anon,authenticated;
create function anota(p_emp uuid,p_col text,p_doc text,p_accion text,p_motivo text,p_antes jsonb,p_despues jsonb) returns void language sql security definer set search_path=public as $$
  insert into cambios(empresa_id,uid,quien,rol,col,doc,accion,motivo,antes,despues) values(p_emp,auth.uid(),coalesce(mi_nombre(),'Equipo VulcApp'),mi_rol(),p_col,p_doc,p_accion,p_motivo,p_antes-'logo',p_despues-'logo')$$;
create function difiere(a jsonb,b jsonb) returns jsonb language sql immutable set search_path=public as $$
  select coalesce(jsonb_object_agg(k,a->k),'{}') from (select jsonb_object_keys(a||b) k) x where a->k is distinct from b->k$$;
create function leer_cambios(p_antes bigint default null) returns jsonb language plpgsql stable security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  return (select coalesce(jsonb_agg(to_jsonb(x)-'empresa_id'-'uid' order by x.id desc),'[]') from (select * from cambios where empresa_id=e and (p_antes is null or id<p_antes) order by id desc limit 50) x);end$$;

/* ---------- Lectura ---------- */
-- Al trabajador no le llegan precios de mecánica, ni el nombre, teléfono y notas de los clientes
create or replace function para_trabajador(p_col text,d jsonb) returns jsonb language sql immutable set search_path=public as $$
  select case p_col
   when 'config' then d-'f'
   when 'autos' then d-'cliente'-'fono'-'nota'
   when 'historial' then d-'monto'-'val'-'m'-'an'
   when 'cotizaciones' then case when d->>'est'='Aprobada' then jsonb_strip_nulls(jsonb_build_object('est',d->'est','num',d->'num','ts',d->'ts','veh',d->'veh','job',d->'job','d',
      jsonb_build_object('cliente',d#>'{d,cliente}','patente',d#>'{d,patente}','nota',d#>'{d,nota}','marca',d#>'{d,marca}','modelo',d#>'{d,modelo}','anio',d#>'{d,anio}','lines',
      (select coalesce(jsonb_agg(jsonb_build_object('id',l->'id','n',l->'n')),'[]') from jsonb_array_elements(d#>'{d,lines}') l)))) end
   when 'mec_servicios' then null when 'vehiculos' then null else d end$$;
-- El trabajador ve solo las ventas que registró con su cuenta
create function ventas_de(d jsonb,p_uid uuid) returns jsonb language sql immutable set search_path=public as $$
  select d||jsonb_build_object('v',(select coalesce(jsonb_object_agg(k,r),'{}') from jsonb_each(case when jsonb_typeof(d->'v')='object' then d->'v' else '{}' end) z(k,r) where r->>'uid'=p_uid::text))$$;
create function patente(t text) returns text language sql immutable set search_path=public as $$select left(regexp_replace(upper(coalesce(t,'')),'[^A-Z0-9]','','g'),8)$$;

drop function leer_docs(text,timestamptz,text,text);
-- p_patente: todo lo de un vehículo. p_fecha: lo reciente, más lo que sigue abierto y los recordatorios vigentes.
create function leer_docs(p_col text,p_desde timestamptz default null,p_min text default null,p_max text default null,p_patente text default null,p_fecha text default null) returns jsonb language plpgsql stable security definer set search_path=public as $$
declare e empresas;r text:=mi_rol();u uuid:=auth.uid();t timestamptz:=clock_timestamp();begin
  select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if modulo_de(p_col) is null then raise exception 'Colección no válida';end if;
  if not modulo_de(p_col)&&e.modulos then return jsonb_build_object('ahora',t,'docs','[]'::jsonb);end if;
  return jsonb_build_object('ahora',t,'docs',(with rec as materialized(
     select id from (select distinct on(data->>'patente',data->>'tipo'='aceite') id,data->>'prox' prox from docs
       where p_col='historial' and p_fecha is not null and p_desde is null and p_patente is null and empresa_id=e.id and col='historial' and data is not null and not data?'an' and coalesce(data->>'patente','')<>''
         and data->>'tipo'<>'vulca' and (data->>'tipo'='aceite' or coalesce(data->>'prox','')<>'') order by data->>'patente',data->>'tipo'='aceite',data->>'fecha' desc,(data->>'ts')::numeric desc nulls last) z
       where prox between (current_date-180)::text and (current_date+60)::text)
   select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'data',x.v)),'[]') from
    (select id,case when r='trabajador' then case when p_col='vulca_dias' then ventas_de(data,u) else para_trabajador(p_col,data) end else data end v from docs
      where empresa_id=e.id and col=p_col and (p_desde is null or actualizado>p_desde-interval '10 seconds') and (p_min is null or id>=p_min) and (p_max is null or id<=p_max)
       and (p_patente is null or case p_col when 'historial' then data->>'patente'=p_patente when 'cotizaciones' then patente(data#>>'{d,patente}')=p_patente else false end)
       and (p_fecha is null or p_desde is not null or case p_col when 'historial' then data->>'fecha'>=p_fecha or id in(select id from rec)
         when 'cotizaciones' then to_timestamp((data->>'ts')::numeric/1000)>=p_fecha::date or coalesce(data->>'est','') not in('Aprobada','Perdida','Rechazada') or data->>'est'='Aprobada' and coalesce(data#>>'{job,est}','')<>'Entregado' else true end)) x
    where p_desde is not null or x.v is not null));end$$;

/* ---------- Escritura ---------- */
create or replace function escribir_doc(p_col text,p_id text,p_data jsonb,p_modo text) returns void language plpgsql security definer set search_path=public as $$
declare e empresas;r text:=mi_rol();a jsonb;n jsonb;hay boolean:=false;df jsonb;begin
  select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if not al_dia(e) then raise exception 'suscripcion_vencida';end if;
  if modulo_de(p_col) is null or not modulo_de(p_col)&&e.modulos then raise exception 'Servicio no contratado';end if;
  if p_modo is null or p_modo not in('guardar','mezclar','borrar') or p_id is null or p_id !~ '^[A-Za-z0-9_.:@+-]{1,120}$' then raise exception 'Dato no válido';end if;
  if p_modo<>'borrar' and (p_data is null or jsonb_typeof(p_data)<>'object' or length(p_data::text)>262144) then raise exception 'Dato no válido';end if;
  if p_col='vulca_dias' then raise exception 'Las ventas no se modifican. Recarga la página para anularlas.';end if;
  if p_col='historial' and p_modo='borrar' then raise exception 'Un trabajo cobrado no se borra. Anúlalo con un motivo.';end if;
  if p_col='autos' and p_modo='borrar' then raise exception 'Usa Eliminar datos en la ficha del vehículo.';end if;
  if p_col='fila' and (r<>'dueno' or p_modo<>'borrar') then raise exception 'Tu rol no permite este cambio';end if;
  if p_col in('config','vulca_servicios') and r<>'dueno' or p_col in('mec_servicios','vehiculos','historial') and r='trabajador' then raise exception 'Tu rol no permite este cambio';end if;
  perform pg_advisory_xact_lock(hashtextextended(e.id::text||p_col||case when p_col='cotizaciones' then '' else p_id end,0));
  select data,true into a,hay from docs where empresa_id=e.id and col=p_col and id=p_id;hay:=coalesce(hay,false);
  if r='trabajador' and p_col='cotizaciones' and (p_modo<>'mezclar' or a is null or a->>'est' is distinct from 'Aprobada' or (select count(*) from jsonb_object_keys(p_data) k where k<>'job')>0
     or p_data#>>'{job,est}'='Entregado' or a#>>'{job,est}'='Entregado') then raise exception 'Tu rol no permite este cambio';end if;
  if p_modo='mezclar' and a is null then raise exception 'No existe';end if;
  n:=case p_modo when 'guardar' then p_data when 'mezclar' then mezclar(a,p_data) end;

  -- El trabajador no ve al dueño del vehículo: puede completarlo si falta, no cambiarlo
  if p_col='autos' and r='trabajador' and a is not null then
    n:=a||(n-'cliente'-'fono'-'nota')||case when coalesce(a->>'cliente','')='' and coalesce(n->>'cliente','')<>'' then jsonb_build_object('cliente',n->'cliente') else '{}' end||case when coalesce(a->>'fono','')='' and coalesce(n->>'fono','')<>'' then jsonb_build_object('fono',n->'fono') else '{}' end;end if;
  if p_col='historial' then
    if a?'an' then raise exception 'Este trabajo está anulado.';end if;
    n:=n-'an'-'uid'-'u';
    if a is null then n:=n||jsonb_build_object('uid',auth.uid(),'u',mi_nombre());
    else
      if a->>'tipo'='vulca' then raise exception 'Las ventas no se modifican. Anúlala y regístrala de nuevo.';end if;
      if a->'monto' is distinct from n->'monto' or a->'fecha' is distinct from n->'fecha' or a->'patente' is distinct from n->'patente' or a->'tipo' is distinct from n->'tipo' or coalesce(a->>'m','')<>'' and a->'m' is distinct from n->'m' then raise exception 'El cobro no se modifica. Anúlalo y regístralo de nuevo.';end if;
      n:=n||jsonb_strip_nulls(jsonb_build_object('uid',a->'uid','u',a->'u'));end if;
    if n->>'tipo'='vulca' then raise exception 'Dato no válido';end if;end if;
  -- El número de cotización lo pone la base: nunca se repite
  if p_col='cotizaciones' and n is not null then
    if a is not null then n:=n||jsonb_build_object('num',a->'num');
    elsif not hay then
      update empresas set folio=greatest(folio,(select coalesce(max(case when data->>'num' ~ '^\d{1,9}$' then (data->>'num')::int end),0) from docs where empresa_id=e.id and col='cotizaciones'))+1 where id=e.id returning folio into e.folio;
      n:=n||jsonb_build_object('num',e.folio);end if;end if;

  insert into docs values(e.id,p_col,p_id,n,auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,autor=excluded.autor,actualizado=excluded.actualizado;
  if a is not null then
    if n is null then perform anota(e.id,p_col,p_id,'borrar',null,a,null);
    else df:=difiere(a,n)-'ts'-'log'-'job'-'seg'-'av'-'logo';if p_col<>'fila' and df<>'{}' then perform anota(e.id,p_col,p_id,'cambiar',null,df,difiere(n,a)-'ts'-'log'-'job'-'seg'-'av');end if;end if;end if;
  delete from docs where empresa_id=e.id and data is null and actualizado<now()-interval '1 day';
  insert into pulso values(e.id,p_col) on conflict(empresa_id,col) do update set n=pulso.n+1;end$$;

/* ---------- Ventas de vulcanización: se registran o se anulan ---------- */
create function venta(p_fecha text,p_id text,p_accion text,p_data jsonb default '{}') returns void language plpgsql security definer set search_path=public as $$
declare e empresas;r text:=mi_rol();yo text:=mi_nombre();a jsonb;x jsonb;h date:=(now() at time zone 'America/Santiago')::date;f date;pt text;mo text;begin
  select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if not al_dia(e) then raise exception 'suscripcion_vencida';end if;
  if not 'vulca'=any(e.modulos) then raise exception 'Servicio no contratado';end if;
  p_data:=coalesce(p_data,'{}');
  if coalesce(p_fecha,'') !~ '^\d{4}-\d\d-\d\d$' or coalesce(p_id,'') !~ '^[a-z0-9]{6,40}$' or jsonb_typeof(p_data)<>'object' or length(p_data::text)>4000 then raise exception 'Dato no válido';end if;
  f:=p_fecha::date;perform pg_advisory_xact_lock(hashtextextended(e.id::text||'vulca_dias'||p_fecha,0));
  select data into a from docs where empresa_id=e.id and col='vulca_dias' and id=p_fecha;
  a:=coalesce(a,jsonb_build_object('fecha',p_fecha,'v','{}'::jsonb));x:=a->'v'->p_id;if jsonb_typeof(x)<>'object' then x:=null;end if;

  if p_accion='registrar' then
    if x is not null then return;end if; -- reintento después de un corte
    if f>h then raise exception 'No se pueden registrar ventas de un día que no ha llegado.';end if;
    if r='trabajador' and f<h-1 then raise exception 'Solo puedes registrar ventas de hoy. Pídeselo al dueño.';end if;
    if length(trim(coalesce(p_data->>'n','')))=0 then raise exception 'Escribe el servicio.';end if;
    if coalesce(p_data->>'q','') !~ '^\d{1,2}$' or (p_data->>'q')::int<1 or coalesce(p_data->>'p','') !~ '^\d{1,8}$' or coalesce(p_data->>'x','') !~ '^\d{1,8}$' or (p_data->>'p')::int+(p_data->>'x')::int<=0 then raise exception 'Revisa el monto.';end if;
    if coalesce(p_data->>'m','') not in('Efectivo','Transferencia','Tarjeta') then raise exception 'Elige cómo pagó.';end if;
    if (select count(*) from jsonb_object_keys(a->'v'))>=1500 then raise exception 'Este día llegó al máximo de ventas.';end if;
    pt:=patente(p_data->>'pt');if length(pt)<5 then pt:='';end if;
    x:=jsonb_build_object('n',left(trim(p_data->>'n'),80),'t',case when p_data->>'t'='p' then 'p' else 'n' end,'q',(p_data->>'q')::int,'p',(p_data->>'p')::int,'x',(p_data->>'x')::int,'m',p_data->>'m','o',left(trim(coalesce(p_data->>'o','')),200),
      'h',left(coalesce(p_data->>'h',''),5),'b',coalesce(nullif(left(trim(p_data->>'b'),60),''),yo),'pt',pt,'uid',auth.uid(),'u',yo,'ts',(extract(epoch from now())*1000)::bigint)||case when coalesce(p_data->>'ree','') ~ '^[a-z0-9]{6,40}$' then jsonb_build_object('ree',p_data->'ree') else '{}' end;
  elsif x is null then raise exception 'Esa venta no existe.';
  elsif p_accion='patente' then
    if x?'an' then raise exception 'Esa venta está anulada.';end if;
    if r='trabajador' and x->>'uid' is distinct from auth.uid()::text then raise exception 'Tu rol no permite este cambio';end if;
    pt:=patente(p_data->>'pt');if length(pt)<5 then raise exception 'Revisa la patente: faltan caracteres.';end if;
    if coalesce(x->>'pt','')=pt then return;end if;if coalesce(x->>'pt','')<>'' then raise exception 'Esta venta ya tiene patente. Anúlala y regístrala de nuevo.';end if;
    x:=x||jsonb_build_object('pt',pt);
  elsif p_accion='anular' then
    if x?'an' then return;end if;
    if r='trabajador' and (x->>'uid' is distinct from auth.uid()::text or f<h-1) then raise exception 'Solo puedes anular ventas tuyas de hoy. Pídeselo al dueño.';end if;
    mo:=left(trim(coalesce(p_data->>'motivo','')),200);if length(mo)<4 then raise exception 'Escribe por qué se anula.';end if;
    perform anota(e.id,'vulca_dias',p_fecha||'/'||p_id,'anular',mo,x-'uid',null);
    x:=x||jsonb_build_object('an',jsonb_build_object('por',yo,'motivo',mo,'ts',(extract(epoch from now())*1000)::bigint));
    update docs set data=data||jsonb_build_object('an',x->'an'),actualizado=clock_timestamp() where empresa_id=e.id and col='historial' and id='v-'||p_id and data is not null;
    if found then insert into pulso values(e.id,'historial') on conflict(empresa_id,col) do update set n=pulso.n+1;end if;
  else raise exception 'Dato no válido';end if;

  if p_accion<>'anular' and x->>'pt'<>'' then
    insert into docs values(e.id,'historial','v-'||p_id,jsonb_build_object('patente',x->'pt','fecha',p_fecha,'km','','tipo','vulca','trabajos',jsonb_build_array(case when (x->>'q')::int>1 then (x->>'q')||' × ' else '' end||(x->>'n')),
      'monto',case when x->>'t'='p' then (x->>'x')::int else (x->>'q')::int*(x->>'p')::int+(x->>'x')::int end,'m',x->'m','mec',x->'b','nota',x->'o','ts',x->'ts','uid',x->'uid'),auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,actualizado=excluded.actualizado;
    insert into docs values(e.id,'autos',x->>'pt',jsonb_build_object('marca','','modelo','','anio','','motor','','cliente','','fono','','nota','','ts',x->'ts'),auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,actualizado=excluded.actualizado where docs.data is null;
    insert into pulso values(e.id,'historial'),(e.id,'autos') on conflict(empresa_id,col) do update set n=pulso.n+1;end if;
  a:=jsonb_set(a,array['v',p_id],x);
  insert into docs values(e.id,'vulca_dias',p_fecha,a,auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,autor=excluded.autor,actualizado=excluded.actualizado;
  insert into pulso values(e.id,'vulca_dias') on conflict(empresa_id,col) do update set n=pulso.n+1;end$$;

-- Trabajos mecánicos y cambios de aceite cobrados: también se anulan, no se borran
create function anular_trabajo(p_id text,p_motivo text) returns void language plpgsql security definer set search_path=public as $$
declare e empresas;a jsonb;mo text:=left(trim(coalesce(p_motivo,'')),200);begin
  select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;if not al_dia(e) then raise exception 'suscripcion_vencida';end if;
  if mi_rol()='trabajador' then raise exception 'Tu rol no permite este cambio';end if;if length(mo)<4 then raise exception 'Escribe por qué se anula.';end if;
  perform pg_advisory_xact_lock(hashtextextended(e.id::text||'historial'||p_id,0));
  select data into a from docs where empresa_id=e.id and col='historial' and id=p_id;
  if a is null then raise exception 'Ese trabajo no existe.';end if;if a?'an' then return;end if;
  if a->>'tipo'='vulca' then raise exception 'Anula la venta en Vulcanización.';end if;
  perform anota(e.id,'historial',p_id,'anular',mo,a-'uid',null);
  update docs set data=a||jsonb_build_object('an',jsonb_build_object('por',mi_nombre(),'motivo',mo,'ts',(extract(epoch from now())*1000)::bigint)),autor=auth.uid(),actualizado=clock_timestamp() where empresa_id=e.id and col='historial' and id=p_id;
  insert into pulso values(e.id,'historial') on conflict(empresa_id,col) do update set n=pulso.n+1;end$$;

-- Eliminar los datos de un cliente: se quitan patente, nombre, teléfono y notas de todas partes, y quedan los montos
create function borrar_datos(p_patente text) returns void language plpgsql security definer set search_path=public as $$
declare e uuid:=solo_dueno();p text:=patente(p_patente);t timestamptz:=clock_timestamp();begin
  if length(p)<5 then raise exception 'Revisa la patente: faltan caracteres.';end if;
  if exists(select 1 from docs where empresa_id=e and col='fila' and data->>'patente'=p) then raise exception 'Ese auto está en el taller. Cóbralo o quítalo de la fila antes.';end if;
  if exists(select 1 from docs where empresa_id=e and col='cotizaciones' and patente(data#>>'{d,patente}')=p and data->>'est'='Aprobada' and coalesce(data#>>'{job,est}','')<>'Entregado') then raise exception 'Hay un trabajo en curso. Entrega el vehículo antes.';end if;
  update docs set actualizado=t,data=data||jsonb_build_object('v',(select jsonb_object_agg(k,case when jsonb_typeof(v)='object' and patente(v->>'pt')=p then v||'{"pt":"","o":""}' else v end) from jsonb_each(data->'v') z(k,v)))
    where empresa_id=e and col='vulca_dias' and exists(select 1 from jsonb_each(data->'v') z(k,v) where jsonb_typeof(v)='object' and patente(v->>'pt')=p);
  update docs set actualizado=t,data=mezclar(data,'{"d":{"cliente":"","fono":"","patente":"","nota":""},"seg":""}'::jsonb||case when data?'job' then '{"job":{"km":""}}'::jsonb else '{}' end) where empresa_id=e and col='cotizaciones' and patente(data#>>'{d,patente}')=p;
  update docs set actualizado=t,data=data||'{"patente":"","nota":"","km":"","prox":""}' where empresa_id=e and col='historial' and data->>'patente'=p;
  update docs set actualizado=t,data=null where empresa_id=e and col='autos' and id=p;
  update cambios set antes=null,despues=null,doc='' where empresa_id=e and (doc=p or antes::text ilike '%'||p||'%' or despues::text ilike '%'||p||'%');
  perform anota(e,'autos','','datos','El dueño eliminó los datos personales de un cliente',null,null);
  insert into pulso select e,c from unnest(array['vulca_dias','cotizaciones','historial','autos']) c on conflict(empresa_id,col) do update set n=pulso.n+1;end$$;

/* ---------- Fila: igual que antes, con el local activo y quién cobró ---------- */
do $$declare s text:=pg_get_functiondef('fila_mover(text,text,jsonb)'::regprocedure);z text:=s;begin
  s:=replace(s,'select rol,nombre into r,yo from miembros where user_id=auth.uid();','r:=mi_rol();yo:=mi_nombre();');
  s:=replace(s,'if jsonb_typeof(h->''km'')=''null''','h:=h||jsonb_build_object(''uid'',auth.uid(),''u'',yo);if jsonb_typeof(h->''km'')=''null''');
  if s not like '%yo:=mi_nombre();%' or s not like '%''uid'',auth.uid()%' then raise exception 'fila_mover no calza';end if;execute s;end$$;

/* ---------- Cuenta, equipo y sucursales ---------- */
create or replace function mi_cuenta() returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object('empresa',(select jsonb_build_object('id',e.id,'nombre',e.nombre,'modulos',e.modulos,'estado',s.estado,'prueba_hasta',s.prueba_hasta,'pagado_hasta',s.pagado_hasta,'al_dia',al_dia(e),'plan',s.plan_meses,'sucursal',e.matriz is not null) from empresas e join empresas s on s.id=coalesce(e.matriz,e.id) where e.id=mi_empresa_id()),
    'uid',auth.uid(),'rol',mi_rol(),'nombre',(select nombre from miembros where user_id=auth.uid() and empresa_id=mi_empresa_id()),'admin',es_admin(),'central',rol_central(),
    'talleres',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'nombre',e.nombre) order by e.matriz is not null,e.creada),'[]') from empresas e where e.id in(select mis_empresas())))$$;
create function grupo(p uuid) returns uuid language sql stable security definer set search_path=public as $$select coalesce(matriz,id) from empresas where id=p$$;
create function de_otro_grupo(p_user uuid,p_correo text,p_emp uuid) returns boolean language sql stable security definer set search_path=public as $$select exists(select 1 from miembros where (user_id=p_user or correo=p_correo) and grupo(empresa_id) is distinct from grupo(p_emp))$$;
create or replace function invitar(p_correo text,p_rol text) returns text language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();c text:=correo_ok(p_correo);t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if p_rol is null or p_rol not in('cotizador','trabajador') then raise exception 'Rol no válido';end if;
  if exists(select 1 from miembros where correo=c and empresa_id=e) then raise exception 'Esa persona ya está en tu equipo';end if;
  if de_otro_grupo(null,c,e) then raise exception 'Ese correo ya pertenece a otro taller';end if;
  delete from altas where empresa_id=e and (correo=c or vence<now());
  if (select count(*) from altas where empresa_id=e)>=50 then raise exception 'Hay demasiadas invitaciones pendientes';end if;
  insert into altas(hash,empresa_id,correo,rol) values(huella(t),e,c,p_rol);return t;end$$;
create or replace function quitar_acceso(p_correo text) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  delete from altas where empresa_id=e and correo=lower(p_correo);delete from miembros where empresa_id=e and correo=lower(p_correo) and rol<>'dueno';
  if found then perform anota(e,'equipo',lower(p_correo),'quitar',null,null,null);end if;end$$;
create or replace function cambiar_rol(p_correo text,p_rol text) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  if p_rol is null or p_rol not in('cotizador','trabajador') then raise exception 'Rol no válido';end if;update miembros set rol=p_rol where empresa_id=e and correo=lower(p_correo) and rol<>'dueno' and rol<>p_rol;
  if found then perform anota(e,'equipo',lower(p_correo),'rol',null,null,jsonb_build_object('rol',p_rol));end if;end$$;
create or replace function usar_alta(p_hash text,p_user uuid,p_persona text) returns void language plpgsql security definer set search_path=public as $$declare a altas;e uuid;n text;begin
  delete from altas where hash=p_hash and vence>now() returning * into a;if not found then raise exception 'Este enlace ya se usó o venció';end if;
  if not exists(select 1 from auth.users where id=p_user and lower(email)=a.correo and email_confirmed_at is not null) then raise exception 'Este enlace es para otro correo';end if;
  n:=left(coalesce(nullif(trim(p_persona),''),a.persona,''),60);
  if a.rol in('admin','ventas','soporte') then insert into admins(user_id,rol,nombre) values(p_user,a.rol,n);return;end if;
  e:=a.empresa_id;
  if e is null and exists(select 1 from miembros where user_id=p_user) or e is not null and de_otro_grupo(p_user,null,e) then raise exception 'Tu cuenta ya pertenece a otro taller';end if;
  if e is null then
    insert into empresas(nombre,correo,modulos,prueba_hasta) values(a.taller,a.correo,a.modulos,now()+make_interval(days=>a.dias)) returning id into e;
    insert into docs(empresa_id,col,id,data,autor) values(e,'config','taller',jsonb_build_object('nombre',a.taller),p_user);
    insert into central(col,id,data) select 'empresas',e::text,data from central where col='empresas' and id=a.lead;delete from central where col='empresas' and id=a.lead;
    update central set data=data||jsonb_build_object('emp',e::text) where col='cotizaciones' and data->>'emp'=a.lead;
  end if;insert into miembros(user_id,empresa_id,rol,nombre,correo) values(p_user,e,a.rol,n,a.correo) on conflict(user_id,empresa_id) do nothing;end$$;
create or replace function cambiar_modulos(p_modulos text[]) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  if not (select al_dia(x) from empresas x where id=e) then raise exception 'suscripcion_vencida';end if;update empresas set modulos=modulos_ok(p_modulos) where id=e;end$$;
create or replace function enviar_sugerencia(p_texto text,p_tipo text) returns void language plpgsql security definer set search_path=public as $$declare e empresas;begin
  select * into e from empresas where id=mi_empresa_id();if e.id is null or length(trim(coalesce(p_texto,'')))<5 then raise exception 'Cuéntanos un poco más';end if;
  if (select count(*) from central where col='mejoras' and data->>'emp_id'=e.id::text and not data?'auto' and actualizado>now()-interval '1 day')>=20 then raise exception 'Ya recibimos varios mensajes tuyos hoy';end if;
  insert into central values('mejoras',gen_random_uuid()::text,jsonb_build_object('t',left(trim(p_texto),140),'d',left(trim(p_texto),2000),'tipo',case when p_tipo='Error' then 'Error' else 'Idea' end,'prio','Media','est','Por revisar','emp',e.nombre,'emp_id',e.id,'ts',(extract(epoch from now())*1000)::bigint));end$$;
-- Fallas que detecta la app sola: una ficha por falla, con cuántas veces pasó
create function avisar_falla(p_texto text,p_pantalla text) returns void language plpgsql security definer set search_path=public as $$declare e empresas;t text:=left(regexp_replace(trim(coalesce(p_texto,'')),'\s+',' ','g'),300);k text;begin
  select * into e from empresas where id=mi_empresa_id();if e.id is null or t='' then return;end if;k:='falla-'||md5(t);
  if not exists(select 1 from central where col='mejoras' and id=k) and (select count(*) from central where col='mejoras' and data?'auto' and actualizado>now()-interval '1 day')>=40 then return;end if;
  insert into central values('mejoras',k,jsonb_build_object('t',left('Falla en la app: '||t,140),'d',t||E'\nPantalla: '||left(coalesce(p_pantalla,''),40),'tipo','Error','prio','Alta','est','Por revisar','emp',e.nombre,'emp_id',e.id,'auto',true,'veces',1,'ts',(extract(epoch from now())*1000)::bigint))
   on conflict(col,id) do update set data=central.data||jsonb_build_object('veces',coalesce((central.data->>'veces')::int,1)+1,'est',case when central.data->>'est'='Publicada' then 'Por revisar' else central.data->>'est' end),actualizado=now();end$$;

/* ---------- Nueva contraseña con un enlace de un solo uso ---------- */
create table claves(hash text primary key,user_id uuid not null references auth.users on delete cascade,creada timestamptz not null default now(),vence timestamptz not null default now()+interval '1 day');
create index on claves(user_id);alter table claves enable row level security;revoke all on claves from anon,authenticated;
create function crea_clave(p_user uuid) returns text language plpgsql security definer set search_path=public as $$declare t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if exists(select 1 from admins where user_id=p_user) then raise exception 'Esa cuenta es del equipo de VulcApp y se recupera por otra vía';end if;
  delete from claves where user_id=p_user or vence<now();insert into claves(hash,user_id) values(huella(t),p_user);return t;end$$;
create function enlace_clave(p_correo text) returns text language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();u uuid;begin
  select user_id into u from miembros where empresa_id=e and correo=lower(trim(p_correo)) and rol<>'dueno';
  if u is null or exists(select 1 from miembros where user_id=u and rol='dueno') then raise exception 'No puedes cambiar la contraseña de esa cuenta';end if;
  perform anota(e,'equipo',lower(trim(p_correo)),'clave',null,null,null);return crea_clave(u);end$$;
create function central_enlace_clave(p_empresa uuid) returns text language plpgsql security definer set search_path=public as $$declare u uuid;begin
  if not es_admin() then raise exception 'Sin acceso';end if;
  select user_id into u from miembros where empresa_id=p_empresa and rol='dueno' order by creado limit 1;if u is null then raise exception 'Este taller no tiene dueño activo';end if;
  perform anota(p_empresa,'equipo',(select correo from miembros where user_id=u and empresa_id=p_empresa),'clave','La pidió el dueño a VulcApp',null,null);return crea_clave(u);end$$;
create function ver_clave(p_hash text) returns jsonb language sql stable security definer set search_path=public as $$select jsonb_build_object('user',c.user_id,'correo',u.email) from claves c join auth.users u on u.id=c.user_id where c.hash=p_hash and c.vence>now()$$;
create function usar_clave(p_hash text) returns uuid language sql security definer set search_path=public as $$delete from claves where hash=p_hash and vence>now() returning user_id$$;

/* ---------- Registro cerrado: solo entra quien tiene una invitación vigente ---------- */
create function solo_invitados() returns trigger language plpgsql security definer set search_path=public as $$begin
  if not exists(select 1 from altas where correo=lower(new.email) and vence>now()) then raise exception 'Registro cerrado';end if;return new;end$$;
create trigger solo_invitados before insert on auth.users for each row execute function solo_invitados();

/* ---------- Central ---------- */
-- Quien activó la verificación en dos pasos entra a la central solo si la completó
create or replace function rol_central() returns text language sql stable security definer set search_path=public as $$
  select coalesce((select case when coalesce(auth.jwt()->>'aal','')<>'aal2' and exists(select 1 from auth.mfa_factors f where f.user_id=a.user_id and f.status='verified') then '' else rol end from admins a where user_id=auth.uid()),'')$$;
create function crear_sucursal(p_empresa uuid,p_nombre text) returns uuid language plpgsql security definer set search_path=public as $$declare m empresas;e uuid;n text:=left(trim(coalesce(p_nombre,'')),80);begin
  if rol_central() not in('admin','ventas') then raise exception 'Sin acceso';end if;if length(n)<2 then raise exception 'Escribe el nombre de la sucursal';end if;
  select * into m from empresas where id=p_empresa and matriz is null for update;if m.id is null then raise exception 'El cliente todavía no activa su cuenta';end if;
  if (select count(*) from empresas where matriz=m.id)>=10 then raise exception 'Este taller ya tiene 10 sucursales';end if;
  insert into empresas(nombre,correo,modulos,matriz) values(n,m.correo,m.modulos,m.id) returning id into e;
  insert into docs(empresa_id,col,id,data) values(e,'config','taller',jsonb_build_object('nombre',n));
  insert into miembros(user_id,empresa_id,rol,nombre,correo) select user_id,e,rol,nombre,correo from miembros where empresa_id=m.id and rol='dueno';return e;end$$;
create or replace function central_leer(p_col text) returns jsonb language plpgsql stable security definer set search_path=public as $$declare r text:=rol_central();begin
  if r='' then raise exception 'Sin acceso';end if;
  if r='soporte' and p_col not in('empresas','mejoras') then return '[]';end if;
  if p_col='empresas' then return (select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'data',case when r='soporte' then x.d-array['cobrado','nota','seg','eo','el','fase','enlace','horario','pagado'] else x.d end)),'[]') from(
    select id,data d from central where r<>'soporte' and col='empresas' and not exists(select 1 from empresas e where e.id::text=central.id)
    union all select e.id::text,coalesce(c.data,'{}')||jsonb_build_object('n',e.nombre,'correo',e.correo,'mods',e.modulos,'real',true,'ts',(extract(epoch from e.creada)*1000)::bigint,'prueba',to_char(e.prueba_hasta,'YYYY-MM-DD'),'pagado',to_char(e.pagado_hasta,'YYYY-MM-DD'),'plan',e.plan_meses,
      'cobrado',(select coalesce(sum(monto),0) from pagos p where p.empresa_id=e.id and p.fecha>now()-interval '1 year' and p.estado in('manual','approved')),
      'sucursales',(select coalesce(jsonb_agg(s.nombre order by s.creada),'[]') from empresas s where s.matriz=e.id),
      'usuarios',(select count(distinct m.user_id) from miembros m where grupo(m.empresa_id)=e.id),'uso',(select to_char(max(d.actualizado),'YYYY-MM-DD') from docs d where grupo(d.empresa_id)=e.id),
      'est',case when e.estado='activa' and al_dia(e) then 'Activa' when al_dia(e) and e.estado='prueba' then 'En prueba' when e.estado='cancelada' then 'Perdida' else 'Vencida' end)
      from empresas e left join central c on c.col='empresas' and c.id=e.id::text where e.matriz is null) x);end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'data',data)),'[]') from central where col=p_col);end$$;

/* ---------- Quién puede llamar qué ---------- */
do $$declare f record;begin for f in select oid::regprocedure s,proname n from pg_proc where pronamespace='public'::regnamespace and proname in('mis_empresas','mi_rol','mi_nombre','anota','difiere','leer_cambios','ventas_de','patente','leer_docs','venta','anular_trabajo','borrar_datos','grupo','de_otro_grupo','avisar_falla','crea_clave','enlace_clave','central_enlace_clave','ver_clave','usar_clave','solo_invitados','crear_sucursal') loop
  execute format('revoke all on function %s from public,anon,authenticated',f.s);
  if f.n in('mis_empresas','leer_cambios','leer_docs','venta','anular_trabajo','borrar_datos','avisar_falla','enlace_clave','central_enlace_clave','crear_sucursal') then execute format('grant execute on function %s to authenticated',f.s);
  elsif f.n in('ver_clave','usar_clave') then execute format('grant execute on function %s to service_role',f.s);end if;end loop;end$$;
