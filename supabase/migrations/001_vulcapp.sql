-- Vulcapp: empresas separadas, roles, módulos contratados y suscripción.
-- Ninguna tabla se lee ni se escribe directo desde el navegador: todo pasa por
-- las funciones de abajo, que comprueban empresa, rol, módulo y suscripción.

create table precios(id text primary key, nombre text not null, precio int check(precio>=0));
insert into precios(id,nombre) values('base','Base por taller'),('vulca','Vulcanización'),('cot','Cotizador'),('trab','Trabajos aprobados'),('veh','Historial por patente');

create table empresas(
  id uuid primary key default gen_random_uuid(), nombre text not null, correo text, modulos text[] not null,
  estado text not null default 'prueba' check(estado in('prueba','activa','vencida','cancelada')),
  prueba_hasta timestamptz not null default now()+interval '14 days', pagado_hasta timestamptz,
  mp_id text, mp_monto int, pendiente jsonb, creada timestamptz not null default now());
create table miembros(user_id uuid primary key references auth.users on delete cascade, empresa_id uuid not null references empresas on delete cascade,
  rol text not null check(rol in('dueno','cotizador','trabajador')), nombre text, correo text, creado timestamptz not null default now());
create index on miembros(empresa_id);
create table invitaciones(empresa_id uuid not null references empresas on delete cascade, correo text not null, rol text not null check(rol in('cotizador','trabajador')), creada timestamptz not null default now(), primary key(empresa_id,correo));
create table docs(empresa_id uuid not null references empresas on delete cascade, col text not null, id text not null, data jsonb, autor uuid,
  actualizado timestamptz not null default clock_timestamp(), primary key(empresa_id,col,id));
create index on docs(empresa_id,col,actualizado);
create table pulso(empresa_id uuid not null references empresas on delete cascade, col text not null, n bigint not null default 1, primary key(empresa_id,col));
create table pagos(mp_pago text primary key, empresa_id uuid not null references empresas on delete cascade, monto int, estado text, fecha timestamptz not null default now());
create table admins(user_id uuid primary key references auth.users on delete cascade);
create table central(col text not null, id text not null, data jsonb not null, actualizado timestamptz not null default now(), primary key(col,id));

do $$declare t text;begin foreach t in array array['precios','empresas','miembros','invitaciones','docs','pulso','pagos','admins','central'] loop
  execute format('alter table %I enable row level security',t);execute format('revoke all on %I from anon,authenticated',t);end loop;end$$;

create function mi_empresa_id() returns uuid language sql stable security definer set search_path=public as $$select empresa_id from miembros where user_id=auth.uid()$$;
create function es_admin() returns boolean language sql stable security definer set search_path=public as $$select exists(select 1 from admins where user_id=auth.uid())$$;
-- Lo único visible directo: un contador sin datos del taller, para saber cuándo volver a leer
grant select on pulso to authenticated;
create policy pulso_propio on pulso for select to authenticated using(empresa_id=mi_empresa_id());

create function al_dia(e empresas) returns boolean language sql stable set search_path=public as $$
  select e.estado='activa' and coalesce(e.pagado_hasta,now())>=now() or e.prueba_hasta>now() or coalesce(e.pagado_hasta>now(),false)$$;
create function modulos_ok(m text[]) returns text[] language plpgsql immutable set search_path=public as $$
declare r text[];begin select array_agg(distinct x order by x) into r from unnest(m) x where x in('vulca','cot','trab','veh');
  if r is null then raise exception 'Elige al menos un servicio';end if;
  if 'trab'=any(r) and not 'cot'=any(r) then r:=array_remove(r,'trab');end if;
  if cardinality(r)=0 then raise exception 'Elige al menos un servicio';end if;return r;end$$;
create function precio_de(m text[]) returns int language sql stable security definer set search_path=public as $$
  select case when bool_or(precio is null) then null else sum(precio)::int end from precios where id='base' or id=any(m)$$;

create function mi_cuenta() returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object('empresa',(select jsonb_build_object('id',e.id,'nombre',e.nombre,'modulos',e.modulos,'estado',e.estado,'prueba_hasta',e.prueba_hasta,'pagado_hasta',e.pagado_hasta,'al_dia',al_dia(e),'monto',e.mp_monto,'suscrita',e.mp_id is not null) from empresas e where e.id=mi_empresa_id()),
    'rol',(select rol from miembros where user_id=auth.uid()),'nombre',(select nombre from miembros where user_id=auth.uid()),'admin',es_admin(),
    'precios',(select jsonb_object_agg(id,precio) from precios))$$;

create function crear_empresa(p_nombre text,p_persona text,p_modulos text[]) returns void language plpgsql security definer set search_path=public as $$
declare e uuid;m text[]:=modulos_ok(p_modulos);c text:=lower(auth.jwt()->>'email');begin
  if auth.uid() is null then raise exception 'Inicia sesión';end if;
  if mi_empresa_id() is not null then raise exception 'Tu cuenta ya pertenece a un taller';end if;
  if length(trim(coalesce(p_nombre,'')))<2 then raise exception 'Escribe el nombre del taller';end if;
  insert into empresas(nombre,correo,modulos) values(left(trim(p_nombre),80),c,m) returning id into e;
  insert into miembros values(auth.uid(),e,'dueno',left(trim(p_persona),60),c);
  insert into docs(empresa_id,col,id,data,autor) values(e,'config','taller',jsonb_build_object('nombre',left(trim(p_nombre),80)),auth.uid());end$$;

-- Quien fue invitado entra con su propio correo ya confirmado
create function aceptar_invitacion(p_persona text) returns boolean language plpgsql security definer set search_path=public as $$
declare i invitaciones;c text:=lower(auth.jwt()->>'email');begin
  if auth.uid() is null or mi_empresa_id() is not null then return false;end if;
  if not exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) then return false;end if;
  select * into i from invitaciones where correo=c order by creada desc limit 1;if not found then return false;end if;
  insert into miembros values(auth.uid(),i.empresa_id,i.rol,left(trim(p_persona),60),c);delete from invitaciones where correo=c;return true;end$$;

create function solo_dueno() returns uuid language plpgsql stable security definer set search_path=public as $$
declare e uuid;begin select empresa_id into e from miembros where user_id=auth.uid() and rol='dueno';if e is null then raise exception 'Solo el dueño puede hacer esto';end if;return e;end$$;
create function equipo() returns jsonb language plpgsql stable security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  return jsonb_build_object('miembros',(select coalesce(jsonb_agg(jsonb_build_object('id',user_id,'nombre',nombre,'correo',correo,'rol',rol) order by creado),'[]') from miembros where empresa_id=e),'invitaciones',(select coalesce(jsonb_agg(jsonb_build_object('correo',correo,'rol',rol) order by creada),'[]') from invitaciones where empresa_id=e));end$$;
create function invitar(p_correo text,p_rol text) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();c text:=lower(trim(p_correo));begin
  if c !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Revisa el correo';end if;
  if exists(select 1 from miembros where correo=c) then raise exception 'Ese correo ya pertenece a un taller';end if;
  if (select count(*) from invitaciones where empresa_id=e)>=50 then raise exception 'Hay demasiadas invitaciones pendientes';end if;
  insert into invitaciones values(e,c,p_rol) on conflict(empresa_id,correo) do update set rol=excluded.rol,creada=now();end$$;
create function quitar_acceso(p_correo text) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  delete from invitaciones where empresa_id=e and correo=lower(p_correo);delete from miembros where empresa_id=e and correo=lower(p_correo) and rol<>'dueno';end$$;
create function cambiar_rol(p_correo text,p_rol text) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  if p_rol not in('cotizador','trabajador') then raise exception 'Rol no válido';end if;update miembros set rol=p_rol where empresa_id=e and correo=lower(p_correo) and rol<>'dueno';end$$;

-- En la prueba se cambia al tiro. Con suscripción pagada, cambiar servicios cambia el precio y exige suscribirse de nuevo.
create function cambiar_modulos(p_modulos text[]) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();m text[]:=modulos_ok(p_modulos);x empresas;begin
  select * into x from empresas where id=e for update;if x.modulos=m then return;end if;
  if x.mp_id is not null then raise exception 'cambia_plan';end if;update empresas set modulos=m where id=e;end$$;

/* ---------- Datos del taller ---------- */
create function modulo_de(p_col text) returns text[] language sql immutable as $$select case p_col when 'vulca_dias' then array['vulca'] when 'vulca_servicios' then array['vulca'] when 'cotizaciones' then array['cot'] when 'mec_servicios' then array['cot'] when 'vehiculos' then array['cot'] when 'autos' then array['vulca','cot','trab','veh'] when 'historial' then array['vulca','cot','trab','veh'] when 'config' then array['vulca','cot','trab','veh'] end$$;

-- Al trabajador no le llegan precios de mecánica: ni rango, ni precio final, ni descuento
create function para_trabajador(p_col text,d jsonb) returns jsonb language sql immutable set search_path=public as $$
  select case p_col
   when 'config' then d-'f'
   when 'historial' then case when d->>'tipo'='vulca' then d else d-'monto' end
   when 'cotizaciones' then case when d->>'est'='Aprobada' then jsonb_strip_nulls(jsonb_build_object('est',d->'est','num',d->'num','ts',d->'ts','veh',d->'veh','job',d->'job','d',
      jsonb_build_object('cliente',d#>'{d,cliente}','patente',d#>'{d,patente}','nota',d#>'{d,nota}','marca',d#>'{d,marca}','modelo',d#>'{d,modelo}','anio',d#>'{d,anio}','lines',
      (select coalesce(jsonb_agg(jsonb_build_object('id',l->'id','n',l->'n')),'[]') from jsonb_array_elements(d#>'{d,lines}') l)))) end
   when 'mec_servicios' then null when 'vehiculos' then null else d end$$;

create function leer_docs(p_col text,p_desde timestamptz default null,p_min text default null,p_max text default null) returns jsonb language plpgsql stable security definer set search_path=public as $$
declare e empresas;r text;begin
  select rol into r from miembros where user_id=auth.uid();select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if modulo_de(p_col) is null then raise exception 'Colección no válida';end if;
  if not modulo_de(p_col)&&e.modulos then return jsonb_build_object('ahora',clock_timestamp(),'docs','[]'::jsonb);end if;
  return jsonb_build_object('ahora',clock_timestamp(),'docs',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'data',x.v)),'[]') from
    (select id,case when r='trabajador' then para_trabajador(p_col,data) else data end v from docs where empresa_id=e.id and col=p_col and (p_desde is null or actualizado>p_desde-interval '10 seconds') and (p_min is null or id>=p_min) and (p_max is null or id<=p_max)) x
    where p_desde is not null or x.v is not null));end$$;

create function mezclar(a jsonb,b jsonb) returns jsonb language plpgsql immutable set search_path=public as $$declare k text;v jsonb;r jsonb:=coalesce(a,'{}');begin
  if jsonb_typeof(b)<>'object' or jsonb_typeof(r)<>'object' then return b;end if;
  for k,v in select * from jsonb_each(b) loop r:=r||jsonb_build_object(k,case when jsonb_typeof(v)='object' and jsonb_typeof(r->k)='object' then mezclar(r->k,v) else v end);end loop;return r;end$$;

create function escribir_doc(p_col text,p_id text,p_data jsonb,p_modo text) returns void language plpgsql security definer set search_path=public as $$
declare e empresas;r text;a jsonb;n jsonb;begin
  select rol into r from miembros where user_id=auth.uid();select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if not al_dia(e) then raise exception 'suscripcion_vencida';end if;
  if modulo_de(p_col) is null or not modulo_de(p_col)&&e.modulos then raise exception 'Servicio no contratado';end if;
  if p_modo not in('guardar','mezclar','borrar') or p_id !~ '^[A-Za-z0-9_.:@+-]{1,120}$' then raise exception 'Dato no válido';end if;
  if p_modo<>'borrar' and (jsonb_typeof(p_data)<>'object' or length(p_data::text)>262144) then raise exception 'Dato no válido';end if;
  if p_col in('config') and r<>'dueno' or p_col='vulca_servicios' and r<>'dueno' or p_col in('mec_servicios','vehiculos') and r='trabajador' then raise exception 'Tu rol no permite este cambio';end if;
  perform pg_advisory_xact_lock(hashtextextended(e.id::text||p_col||p_id,0));
  select data into a from docs where empresa_id=e.id and col=p_col and id=p_id;
  if r='trabajador' then
    if p_col='cotizaciones' then
      if p_modo<>'mezclar' or a is null or a->>'est' is distinct from 'Aprobada' or (select count(*) from jsonb_object_keys(p_data) k where k<>'job')>0
        or p_data#>>'{job,est}'='Entregado' or a#>>'{job,est}'='Entregado' then raise exception 'Tu rol no permite este cambio';end if;
    elsif p_col='historial' and (coalesce(a->>'tipo','vulca')<>'vulca' or p_modo<>'borrar' and coalesce(p_data->>'tipo',a->>'tipo') is distinct from 'vulca') then raise exception 'Tu rol no permite este cambio';
    elsif p_col='autos' and p_modo='borrar' then raise exception 'Tu rol no permite este cambio';end if;
  end if;
  if p_modo='mezclar' and a is null then raise exception 'No existe';end if;
  n:=case p_modo when 'guardar' then p_data when 'mezclar' then mezclar(a,p_data) end;
  insert into docs values(e.id,p_col,p_id,n,auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,autor=excluded.autor,actualizado=excluded.actualizado;
  insert into pulso values(e.id,p_col) on conflict(empresa_id,col) do update set n=pulso.n+1;end$$;

create function enviar_sugerencia(p_texto text,p_tipo text) returns void language plpgsql security definer set search_path=public as $$declare e empresas;begin
  select * into e from empresas where id=mi_empresa_id();if e.id is null or length(trim(p_texto))<5 then raise exception 'Cuéntanos un poco más';end if;
  if (select count(*) from central where col='mejoras' and data->>'emp_id'=e.id::text and actualizado>now()-interval '1 day')>=20 then raise exception 'Ya recibimos varios mensajes tuyos hoy';end if;
  insert into central values('mejoras',gen_random_uuid()::text,jsonb_build_object('t',left(trim(p_texto),140),'d',left(trim(p_texto),2000),'tipo',case when p_tipo='Error' then 'Error' else 'Idea' end,'prio','Media','est','Por revisar','emp',e.nombre,'emp_id',e.id,'ts',(extract(epoch from now())*1000)::bigint));end$$;

/* ---------- Central: solo el equipo de Vulcapp ---------- */
create function central_leer(p_col text) returns jsonb language plpgsql stable security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;
  if p_col='precios' then return (select jsonb_agg(jsonb_build_object('id',id,'data',jsonb_build_object('precio',precio))) from precios);end if;
  if p_col='empresas' then return (select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'data',x.d)),'[]') from(
    select id,data d from central where col='empresas' and not exists(select 1 from empresas e where e.id::text=central.id)
    union all select e.id::text,coalesce(c.data,'{}')||jsonb_build_object('n',e.nombre,'correo',e.correo,'mods',e.modulos,'real',true,'ts',(extract(epoch from e.creada)*1000)::bigint,'prueba',to_char(e.prueba_hasta,'YYYY-MM-DD'),'pagado',to_char(e.pagado_hasta,'YYYY-MM-DD'),'precio',coalesce(e.mp_monto,0),
      'usuarios',(select count(*) from miembros m where m.empresa_id=e.id),'uso',(select to_char(max(actualizado),'YYYY-MM-DD') from docs where empresa_id=e.id),
      'est',case when e.estado='activa' then 'Activa' when al_dia(e) and e.estado='prueba' then 'En prueba' when e.estado='cancelada' then 'Perdida' else 'Vencida' end)
      from empresas e left join central c on c.col='empresas' and c.id=e.id::text) x);end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'data',data)),'[]') from central where col=p_col);end$$;
create function central_escribir(p_col text,p_id text,p_data jsonb) returns void language plpgsql security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;
  if p_col not in('empresas','mejoras','precios','ajustes') then raise exception 'Dato no válido';end if;
  if p_col='precios' then update precios set precio=(p_data->>'precio')::int where id=p_id;return;end if;
  if p_data is null then delete from central where col=p_col and id=p_id;return;end if;
  insert into central values(p_col,p_id,p_data) on conflict(col,id) do update set data=excluded.data,actualizado=now();end$$;

/* ---------- Pagos: solo el servidor (service_role) ---------- */
create function preparar_suscripcion(p_user uuid,p_modulos text[]) returns jsonb language plpgsql security definer set search_path=public as $$declare e empresas;m text[]:=modulos_ok(p_modulos);t int:=precio_de(m);begin
  select x.* into e from empresas x join miembros b on b.empresa_id=x.id where b.user_id=p_user and b.rol='dueno';
  if e.id is null then raise exception 'Solo el dueño puede suscribir el taller';end if;if coalesce(t,0)<=0 then raise exception 'El precio todavía no está definido';end if;
  return jsonb_build_object('empresa',e.id,'nombre',e.nombre,'modulos',m,'monto',t,'mp_id',e.mp_id);end$$;
create function guardar_pendiente(p_empresa uuid,p jsonb) returns void language sql security definer set search_path=public as $$update empresas set pendiente=p where id=p_empresa$$;
-- Devuelve la suscripción anterior que hay que cancelar, si se cambió de plan
create function aplicar_suscripcion(p_empresa uuid,p_mp text,p_estado text,p_monto int,p_proximo timestamptz) returns text language plpgsql security definer set search_path=public as $$declare e empresas;ant text;begin
  select * into e from empresas where id=p_empresa for update;if e.id is null then return null;end if;
  if p_estado='authorized' then
    if e.mp_id=p_mp then update empresas set estado='activa',mp_monto=p_monto,pagado_hasta=greatest(pagado_hasta,p_proximo+interval '3 days') where id=e.id;
    elsif e.pendiente->>'mp_id'=p_mp and (e.pendiente->>'monto')::int=p_monto then ant:=e.mp_id;
      update empresas set estado='activa',mp_id=p_mp,mp_monto=p_monto,modulos=(select array_agg(v) from jsonb_array_elements_text(e.pendiente->'modulos') v),pendiente=null,pagado_hasta=coalesce(p_proximo,now()+interval '1 month')+interval '3 days' where id=e.id;end if;
  elsif p_estado in('cancelled','paused') and e.mp_id=p_mp then update empresas set estado=case when p_estado='cancelled' then 'cancelada' else 'vencida' end,mp_id=case when p_estado='paused' then mp_id end where id=e.id;end if;
  return ant;end$$;
create function registrar_pago(p_empresa uuid,p_pago text,p_monto int,p_estado text) returns void language sql security definer set search_path=public as $$
  insert into pagos(mp_pago,empresa_id,monto,estado) select p_pago,id,p_monto,p_estado from empresas where id=p_empresa on conflict(mp_pago) do update set estado=excluded.estado,monto=excluded.monto$$;

/* ---------- Quién puede llamar qué ---------- */
do $$declare f record;begin for f in select p.oid::regprocedure s,p.proname n from pg_proc p where p.pronamespace='public'::regnamespace and p.prokind='f' and not exists(select 1 from pg_depend d where d.objid=p.oid and d.deptype='e') loop
  execute format('revoke all on function %s from public,anon,authenticated',f.s);
  if f.n in('mi_empresa_id','es_admin','mi_cuenta','crear_empresa','aceptar_invitacion','equipo','invitar','quitar_acceso','cambiar_rol','cambiar_modulos','leer_docs','escribir_doc','enviar_sugerencia','central_leer','central_escribir') then execute format('grant execute on function %s to authenticated',f.s);
  elsif f.n in('preparar_suscripcion','guardar_pendiente','aplicar_suscripcion','registrar_pago') then execute format('grant execute on function %s to service_role',f.s);end if;end loop;end$$;
do $$begin if exists(select 1 from pg_publication where pubname='supabase_realtime') then alter publication supabase_realtime add table pulso;end if;end$$;
