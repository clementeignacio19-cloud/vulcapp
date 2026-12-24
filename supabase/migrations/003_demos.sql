-- Sin registro abierto: la gente pide una demo y el equipo crea la prueba desde la central.
-- La cuenta se activa con un enlace de un solo uso que vence en 7 días.
drop function aceptar_invitacion(text);drop function crear_empresa(text,text,text[]);drop function invitar(text,text);drop table invitaciones;
create table altas(hash text primary key, empresa_id uuid references empresas on delete cascade, correo text not null, rol text not null check(rol in('dueno','cotizador','trabajador')),
  persona text, taller text, modulos text[], dias int check(dias between 1 and 90), lead text, creada timestamptz not null default now(), vence timestamptz not null default now()+interval '7 days',
  check((empresa_id is null)=(rol='dueno')));
create index on altas(empresa_id);
alter table altas enable row level security;revoke all on altas from anon,authenticated;

create function huella(t text) returns text language sql immutable set search_path=public as $$select encode(sha256(convert_to(t,'UTF8')),'hex')$$;
create function correo_ok(p text) returns text language plpgsql stable security definer set search_path=public as $$declare c text:=lower(trim(p));begin
  if c is null or length(c)>120 or c !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Revisa el correo';end if;return c;end$$;

-- Formulario público
create function solicitar_demo(p jsonb) returns void language plpgsql security definer set search_path=public as $$declare c text:=correo_ok(p->>'correo');f text:=regexp_replace(coalesce(p->>'fono',''),'[^0-9+]','','g');begin
  if coalesce(p->>'web','')<>'' then return;end if;
  if length(trim(coalesce(p->>'taller','')))<2 or length(trim(coalesce(p->>'persona','')))<2 then raise exception 'Escribe tu nombre y el de tu taller';end if;
  if length(f) not between 8 and 16 then raise exception 'Revisa el teléfono';end if;
  perform pg_advisory_xact_lock(73);
  if exists(select 1 from central where col='empresas' and data->>'correo'=c and data?'demo' and (data->>'demo')::bigint>(extract(epoch from now())-86400)*1000) then return;end if;
  if (select count(*) from central where col='empresas' and data?'demo' and (data->>'demo')::bigint>(extract(epoch from now())-3600)*1000)>=40 then raise exception 'Estamos recibiendo muchas solicitudes. Inténtalo más tarde.';end if;
  insert into central(col,id,data) values('empresas',gen_random_uuid()::text,jsonb_build_object('n',left(trim(p->>'taller'),80),'contacto',left(trim(p->>'persona'),60),'fono',f,'correo',c,'ciudad',left(trim(coalesce(p->>'ciudad','')),60),
    'mods',(select coalesce(jsonb_agg(x),'[]') from (select distinct x from jsonb_array_elements_text(case when jsonb_typeof(p->'modulos')='array' then p->'modulos' else '[]' end) x where x in('vulca','cot','trab','veh')) y),
    'horario',left(coalesce(p->>'horario',''),40),'nota',left(trim(coalesce(p->>'nota','')),1000),'est','Prospecto','demo',(extract(epoch from now())*1000)::bigint,'ts',(extract(epoch from now())*1000)::bigint));end$$;
create function contacto() returns jsonb language sql stable security definer set search_path=public as $$select coalesce((select jsonb_build_object('correo',data->>'correo','fono',data->>'fono') from central where col='ajustes' and id='contacto'),'{}')$$;

-- Central: crear la prueba y dar más días
create function crear_prueba(p_lead text,p_taller text,p_persona text,p_correo text,p_modulos text[],p_dias int) returns text language plpgsql security definer set search_path=public as $$
declare c text;t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if not es_admin() then raise exception 'Sin acceso';end if;c:=correo_ok(p_correo);
  if length(trim(coalesce(p_taller,'')))<2 then raise exception 'Escribe el nombre del taller';end if;
  if p_dias is null or p_dias not between 1 and 90 then raise exception 'La prueba debe durar entre 1 y 90 días';end if;
  if exists(select 1 from miembros where correo=c) then raise exception 'Ese correo ya pertenece a un taller';end if;
  delete from altas where correo=c and empresa_id is null;
  insert into altas(hash,correo,rol,persona,taller,modulos,dias,lead) values(huella(t),c,'dueno',left(trim(p_persona),60),left(trim(p_taller),80),modulos_ok(p_modulos),p_dias,p_lead);
  update central set data=data||jsonb_build_object('enlace',(extract(epoch from now())*1000)::bigint)||case when data->>'est'='Prospecto' then '{"est":"Demo"}'::jsonb else '{}' end,actualizado=now() where col='empresas' and id=p_lead;
  return t;end$$;
create function dar_dias(p_empresa uuid,p_dias int) returns void language plpgsql security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;if p_dias is null or p_dias not between 1 and 90 then raise exception 'Elige entre 1 y 90 días';end if;
  update empresas set prueba_hasta=greatest(prueba_hasta,now())+make_interval(days=>p_dias) where id=p_empresa;end$$;

-- El dueño invita a su equipo con el mismo tipo de enlace
create function invitar(p_correo text,p_rol text) returns text language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();c text:=correo_ok(p_correo);t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if p_rol is null or p_rol not in('cotizador','trabajador') then raise exception 'Rol no válido';end if;
  if exists(select 1 from miembros where correo=c) then raise exception 'Ese correo ya pertenece a un taller';end if;
  delete from altas where empresa_id=e and (correo=c or vence<now());
  if (select count(*) from altas where empresa_id=e)>=50 then raise exception 'Hay demasiadas invitaciones pendientes';end if;
  insert into altas(hash,empresa_id,correo,rol) values(huella(t),e,c,p_rol);return t;end$$;
create or replace function equipo() returns jsonb language plpgsql stable security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  return jsonb_build_object('miembros',(select coalesce(jsonb_agg(jsonb_build_object('id',user_id,'nombre',nombre,'correo',correo,'rol',rol) order by creado),'[]') from miembros where empresa_id=e),'invitaciones',(select coalesce(jsonb_agg(jsonb_build_object('correo',correo,'rol',rol) order by creada),'[]') from altas where empresa_id=e and vence>now()));end$$;
create or replace function quitar_acceso(p_correo text) returns void language plpgsql security definer set search_path=public as $$declare e uuid:=solo_dueno();begin
  delete from altas where empresa_id=e and correo=lower(p_correo);delete from miembros where empresa_id=e and correo=lower(p_correo) and rol<>'dueno';end$$;

-- Activación: la usa la función "activar" (servidor) o una cuenta que ya existe con ese mismo correo
create function ver_alta(p_hash text) returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object('correo',a.correo,'persona',a.persona,'rol',a.rol,'dias',a.dias,'taller',coalesce(a.taller,e.nombre)) from altas a left join empresas e on e.id=a.empresa_id where a.hash=p_hash and a.vence>now()$$;
create function usar_alta(p_hash text,p_user uuid,p_persona text) returns void language plpgsql security definer set search_path=public as $$declare a altas;e uuid;n text;begin
  delete from altas where hash=p_hash and vence>now() returning * into a;if not found then raise exception 'Este enlace ya se usó o venció';end if;
  if not exists(select 1 from auth.users where id=p_user and lower(email)=a.correo and email_confirmed_at is not null) then raise exception 'Este enlace es para otro correo';end if;
  if exists(select 1 from miembros where user_id=p_user) then raise exception 'Tu cuenta ya pertenece a un taller';end if;
  e:=a.empresa_id;n:=left(coalesce(nullif(trim(p_persona),''),a.persona,''),60);
  if e is null then
    insert into empresas(nombre,correo,modulos,prueba_hasta) values(a.taller,a.correo,a.modulos,now()+make_interval(days=>a.dias)) returning id into e;
    insert into docs(empresa_id,col,id,data,autor) values(e,'config','taller',jsonb_build_object('nombre',a.taller),p_user);
    -- La ficha del prospecto pasa a ser la del taller
    insert into central(col,id,data) select 'empresas',e::text,data from central where col='empresas' and id=a.lead;delete from central where col='empresas' and id=a.lead;
  end if;insert into miembros values(p_user,e,a.rol,n,a.correo);end$$;
create function aceptar_alta(p_token text,p_persona text default null) returns void language plpgsql security definer set search_path=public as $$begin
  if auth.uid() is null then raise exception 'Inicia sesión';end if;perform usar_alta(huella(p_token),auth.uid(),p_persona);end$$;

do $$declare f record;begin for f in select oid::regprocedure s,proname n from pg_proc where pronamespace='public'::regnamespace and proname in('huella','correo_ok','solicitar_demo','contacto','crear_prueba','dar_dias','invitar','ver_alta','usar_alta','aceptar_alta') loop
  execute format('revoke all on function %s from public,anon,authenticated',f.s);
  if f.n in('solicitar_demo','contacto') then execute format('grant execute on function %s to anon,authenticated',f.s);
  elsif f.n in('crear_prueba','dar_dias','invitar','aceptar_alta') then execute format('grant execute on function %s to authenticated',f.s);
  elsif f.n in('ver_alta','usar_alta') then execute format('grant execute on function %s to service_role',f.s);end if;end loop;end$$;
