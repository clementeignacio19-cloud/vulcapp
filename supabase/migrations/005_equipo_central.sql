-- Equipo de la central con rol: admin (todo), ventas (comercial) y soporte (producto, sin precios ni pagos)
alter table admins add column rol text not null default 'admin' check(rol in('admin','ventas','soporte')),add column nombre text,add column creado timestamptz not null default now();
alter table altas drop constraint altas_rol_check,drop constraint altas_check;
alter table altas add constraint altas_rol_ok check(rol in('dueno','cotizador','trabajador','admin','ventas','soporte')),add constraint altas_empresa_ok check((empresa_id is not null)=(rol in('cotizador','trabajador')));

create function rol_central() returns text language sql stable security definer set search_path=public as $$select coalesce((select rol from admins where user_id=auth.uid()),'')$$;
create or replace function es_admin() returns boolean language sql stable security definer set search_path=public as $$select rol_central()='admin'$$;
create or replace function mi_cuenta() returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object('empresa',(select jsonb_build_object('id',e.id,'nombre',e.nombre,'modulos',e.modulos,'estado',e.estado,'prueba_hasta',e.prueba_hasta,'pagado_hasta',e.pagado_hasta,'al_dia',al_dia(e),'monto',e.mp_monto,'suscrita',e.mp_id is not null) from empresas e where e.id=mi_empresa_id()),
    'rol',(select rol from miembros where user_id=auth.uid()),'nombre',(select nombre from miembros where user_id=auth.uid()),'admin',es_admin(),'central',rol_central(),
    'precios',(select jsonb_object_agg(id,precio) from precios))$$;

create or replace function central_leer(p_col text) returns jsonb language plpgsql stable security definer set search_path=public as $$declare r text:=rol_central();begin
  if r='' then raise exception 'Sin acceso';end if;
  if r='soporte' and p_col not in('empresas','mejoras') then return '[]';end if;
  if p_col='precios' then return (select jsonb_agg(jsonb_build_object('id',id,'data',jsonb_build_object('precio',precio))) from precios);end if;
  if p_col='empresas' then return (select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'data',case when r='soporte' then x.d-array['precio','nota','seg','eo','el','fase','enlace','horario','pagado'] else x.d end)),'[]') from(
    select id,data d from central where r<>'soporte' and col='empresas' and not exists(select 1 from empresas e where e.id::text=central.id)
    union all select e.id::text,coalesce(c.data,'{}')||jsonb_build_object('n',e.nombre,'correo',e.correo,'mods',e.modulos,'real',true,'ts',(extract(epoch from e.creada)*1000)::bigint,'prueba',to_char(e.prueba_hasta,'YYYY-MM-DD'),'pagado',to_char(e.pagado_hasta,'YYYY-MM-DD'),'precio',coalesce(e.mp_monto,0),
      'usuarios',(select count(*) from miembros m where m.empresa_id=e.id),'uso',(select to_char(max(actualizado),'YYYY-MM-DD') from docs where empresa_id=e.id),
      'est',case when e.estado='activa' then 'Activa' when al_dia(e) and e.estado='prueba' then 'En prueba' when e.estado='cancelada' then 'Perdida' else 'Vencida' end)
      from empresas e left join central c on c.col='empresas' and c.id=e.id::text) x);end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'data',data)),'[]') from central where col=p_col);end$$;
create or replace function central_escribir(p_col text,p_id text,p_data jsonb) returns void language plpgsql security definer set search_path=public as $$declare r text:=rol_central();begin
  if r='' then raise exception 'Sin acceso';end if;
  if p_col not in('empresas','mejoras','precios','ajustes','cotizaciones') then raise exception 'Dato no válido';end if;
  if p_col in('precios','ajustes') and r<>'admin' or p_col in('empresas','cotizaciones') and r='soporte' then raise exception 'Tu rol no permite este cambio';end if;
  -- Ventas puede registrar un reclamo, no cambiar el trabajo de soporte
  if p_col='mejoras' and r='ventas' and (p_data is null or exists(select 1 from central where col='mejoras' and id=p_id)) then raise exception 'Tu rol no permite este cambio';end if;
  if p_col='precios' then update precios set precio=(p_data->>'precio')::int where id=p_id;return;end if;
  if p_data is null then delete from central where col=p_col and id=p_id;return;end if;
  insert into central values(p_col,p_id,p_data) on conflict(col,id) do update set data=excluded.data,actualizado=now();end$$;
create or replace function crear_prueba(p_lead text,p_taller text,p_persona text,p_correo text,p_modulos text[],p_dias int) returns text language plpgsql security definer set search_path=public as $$
declare c text;t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if rol_central() not in('admin','ventas') then raise exception 'Sin acceso';end if;c:=correo_ok(p_correo);
  if not exists(select 1 from central where col='empresas' and id=p_lead and data->>'fase'='op') then raise exception 'Primero convierte el lead en oportunidad';end if;
  if length(trim(coalesce(p_taller,'')))<2 then raise exception 'Escribe el nombre del taller';end if;
  if p_dias is null or p_dias not between 1 and 90 then raise exception 'La prueba debe durar entre 1 y 90 días';end if;
  if exists(select 1 from miembros where correo=c) then raise exception 'Ese correo ya pertenece a un taller';end if;
  delete from altas where rol='dueno' and (correo=c or lead=p_lead);
  insert into altas(hash,correo,rol,persona,taller,modulos,dias,lead) values(huella(t),c,'dueno',left(trim(p_persona),60),left(trim(p_taller),80),modulos_ok(p_modulos),p_dias,p_lead);
  update central set data=data||jsonb_build_object('enlace',(extract(epoch from now())*1000)::bigint)||case when coalesce(data->>'eo','En conversación')='En conversación' then '{"eo":"En prueba"}'::jsonb else '{}' end,actualizado=now() where col='empresas' and id=p_lead;
  return t;end$$;
create or replace function dar_dias(p_empresa uuid,p_dias int) returns void language plpgsql security definer set search_path=public as $$begin
  if rol_central() not in('admin','ventas') then raise exception 'Sin acceso';end if;if p_dias is null or p_dias not between 1 and 90 then raise exception 'Elige entre 1 y 90 días';end if;
  update empresas set prueba_hasta=greatest(prueba_hasta,now())+make_interval(days=>p_dias) where id=p_empresa;end$$;
create or replace function datos_link(p_user uuid,p_cot text) returns jsonb language plpgsql stable security definer set search_path=public as $$declare q jsonb;e empresas;t int;begin
  if not exists(select 1 from admins where user_id=p_user and rol in('admin','ventas')) then raise exception 'Sin acceso';end if;
  select data into q from central where col='cotizaciones' and id=p_cot;if q is null then raise exception 'No existe la cotización';end if;
  if q->>'est'='Rechazada' then raise exception 'La cotización está rechazada';end if;
  select * into e from empresas where id::text=q->>'emp';if e.id is null then raise exception 'El cliente todavía no activa su cuenta';end if;
  t:=(q->>'total')::int;if coalesce(t,0)<=0 then raise exception 'La cotización no tiene un total';end if;
  return jsonb_build_object('empresa',e.id,'nombre',e.nombre,'monto',t,'folio',q->>'folio','modulos',modulos_ok(array(select i->>'k' from jsonb_array_elements(q->'items') i)),'anterior',e.pendiente->>'mp_id');end$$;

-- Cuentas del equipo: solo las maneja un administrador, con el mismo enlace de un solo uso
create function central_equipo() returns jsonb language plpgsql stable security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;
  return jsonb_build_object('personas',(select jsonb_agg(jsonb_build_object('id',a.user_id,'nombre',a.nombre,'correo',u.email,'rol',a.rol,'yo',a.user_id=auth.uid()) order by a.creado) from admins a join auth.users u on u.id=a.user_id),
    'pendientes',(select coalesce(jsonb_agg(jsonb_build_object('nombre',persona,'correo',correo,'rol',rol) order by creada),'[]') from altas where rol in('admin','ventas','soporte') and vence>now()));end$$;
create function crear_acceso(p_nombre text,p_correo text,p_rol text) returns text language plpgsql security definer set search_path=public as $$declare c text;t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if not es_admin() then raise exception 'Sin acceso';end if;c:=correo_ok(p_correo);
  if p_rol is null or p_rol not in('admin','ventas','soporte') then raise exception 'Elige un área';end if;
  if length(trim(coalesce(p_nombre,'')))<2 then raise exception 'Escribe el nombre';end if;
  if exists(select 1 from admins a join auth.users u on u.id=a.user_id where lower(u.email)=c) then raise exception 'Ese correo ya tiene acceso a la central';end if;
  delete from altas where correo=c and rol in('admin','ventas','soporte');
  insert into altas(hash,correo,rol,persona) values(huella(t),c,p_rol,left(trim(p_nombre),60));return t;end$$;
create function cambiar_acceso(p_user uuid,p_rol text) returns void language plpgsql security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;if p_user=auth.uid() then raise exception 'No puedes cambiar tu propio acceso';end if;
  if p_rol is null or p_rol not in('admin','ventas','soporte') then raise exception 'Elige un área';end if;update admins set rol=p_rol where user_id=p_user;end$$;
create function quitar_central(p_correo text) returns void language plpgsql security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;
  delete from altas where correo=lower(p_correo) and rol in('admin','ventas','soporte');
  delete from admins a using auth.users u where u.id=a.user_id and lower(u.email)=lower(p_correo) and a.user_id<>auth.uid();end$$;
create or replace function usar_alta(p_hash text,p_user uuid,p_persona text) returns void language plpgsql security definer set search_path=public as $$declare a altas;e uuid;n text;begin
  delete from altas where hash=p_hash and vence>now() returning * into a;if not found then raise exception 'Este enlace ya se usó o venció';end if;
  if not exists(select 1 from auth.users where id=p_user and lower(email)=a.correo and email_confirmed_at is not null) then raise exception 'Este enlace es para otro correo';end if;
  n:=left(coalesce(nullif(trim(p_persona),''),a.persona,''),60);
  if a.rol in('admin','ventas','soporte') then insert into admins(user_id,rol,nombre) values(p_user,a.rol,n);return;end if;
  if exists(select 1 from miembros where user_id=p_user) then raise exception 'Tu cuenta ya pertenece a un taller';end if;e:=a.empresa_id;
  if e is null then
    insert into empresas(nombre,correo,modulos,prueba_hasta) values(a.taller,a.correo,a.modulos,now()+make_interval(days=>a.dias)) returning id into e;
    insert into docs(empresa_id,col,id,data,autor) values(e,'config','taller',jsonb_build_object('nombre',a.taller),p_user);
    insert into central(col,id,data) select 'empresas',e::text,data from central where col='empresas' and id=a.lead;delete from central where col='empresas' and id=a.lead;
    update central set data=data||jsonb_build_object('emp',e::text) where col='cotizaciones' and data->>'emp'=a.lead;
  end if;insert into miembros values(p_user,e,a.rol,n,a.correo);end$$;
do $$declare f record;begin for f in select oid::regprocedure s from pg_proc where pronamespace='public'::regnamespace and proname in('rol_central','central_equipo','crear_acceso','cambiar_acceso','quitar_central') loop
  execute format('revoke all on function %s from public,anon,authenticated',f.s);execute format('grant execute on function %s to authenticated',f.s);end loop;end$$;
