-- Embudo comercial en la central: lead, oportunidad, cuenta, cotización y link de pago
create or replace function central_escribir(p_col text,p_id text,p_data jsonb) returns void language plpgsql security definer set search_path=public as $$begin
  if not es_admin() then raise exception 'Sin acceso';end if;
  if p_col not in('empresas','mejoras','precios','ajustes','cotizaciones') then raise exception 'Dato no válido';end if;
  if p_col='precios' then update precios set precio=(p_data->>'precio')::int where id=p_id;return;end if;
  if p_data is null then delete from central where col=p_col and id=p_id;return;end if;
  insert into central values(p_col,p_id,p_data) on conflict(col,id) do update set data=excluded.data,actualizado=now();end$$;
create or replace function crear_prueba(p_lead text,p_taller text,p_persona text,p_correo text,p_modulos text[],p_dias int) returns text language plpgsql security definer set search_path=public as $$
declare c text;t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if not es_admin() then raise exception 'Sin acceso';end if;c:=correo_ok(p_correo);
  if not exists(select 1 from central where col='empresas' and id=p_lead and data->>'fase'='op') then raise exception 'Primero convierte el lead en oportunidad';end if;
  if length(trim(coalesce(p_taller,'')))<2 then raise exception 'Escribe el nombre del taller';end if;
  if p_dias is null or p_dias not between 1 and 90 then raise exception 'La prueba debe durar entre 1 y 90 días';end if;
  if exists(select 1 from miembros where correo=c) then raise exception 'Ese correo ya pertenece a un taller';end if;
  delete from altas where empresa_id is null and (correo=c or lead=p_lead);
  insert into altas(hash,correo,rol,persona,taller,modulos,dias,lead) values(huella(t),c,'dueno',left(trim(p_persona),60),left(trim(p_taller),80),modulos_ok(p_modulos),p_dias,p_lead);
  update central set data=data||jsonb_build_object('enlace',(extract(epoch from now())*1000)::bigint)||case when coalesce(data->>'eo','En conversación')='En conversación' then '{"eo":"En prueba"}'::jsonb else '{}' end,actualizado=now() where col='empresas' and id=p_lead;
  return t;end$$;
create or replace function usar_alta(p_hash text,p_user uuid,p_persona text) returns void language plpgsql security definer set search_path=public as $$declare a altas;e uuid;n text;begin
  delete from altas where hash=p_hash and vence>now() returning * into a;if not found then raise exception 'Este enlace ya se usó o venció';end if;
  if not exists(select 1 from auth.users where id=p_user and lower(email)=a.correo and email_confirmed_at is not null) then raise exception 'Este enlace es para otro correo';end if;
  if exists(select 1 from miembros where user_id=p_user) then raise exception 'Tu cuenta ya pertenece a un taller';end if;
  e:=a.empresa_id;n:=left(coalesce(nullif(trim(p_persona),''),a.persona,''),60);
  if e is null then
    insert into empresas(nombre,correo,modulos,prueba_hasta) values(a.taller,a.correo,a.modulos,now()+make_interval(days=>a.dias)) returning id into e;
    insert into docs(empresa_id,col,id,data,autor) values(e,'config','taller',jsonb_build_object('nombre',a.taller),p_user);
    -- La oportunidad y sus cotizaciones quedan unidas a la cuenta
    insert into central(col,id,data) select 'empresas',e::text,data from central where col='empresas' and id=a.lead;delete from central where col='empresas' and id=a.lead;
    update central set data=data||jsonb_build_object('emp',e::text) where col='cotizaciones' and data->>'emp'=a.lead;
  end if;insert into miembros values(p_user,e,a.rol,n,a.correo);end$$;

-- Link de pago: el monto y los servicios salen de la cotización guardada. Solo servidor.
create function datos_link(p_user uuid,p_cot text) returns jsonb language plpgsql stable security definer set search_path=public as $$declare q jsonb;e empresas;t int;begin
  if not exists(select 1 from admins where user_id=p_user) then raise exception 'Sin acceso';end if;
  select data into q from central where col='cotizaciones' and id=p_cot;if q is null then raise exception 'No existe la cotización';end if;
  if q->>'est'='Rechazada' then raise exception 'La cotización está rechazada';end if;
  select * into e from empresas where id::text=q->>'emp';if e.id is null then raise exception 'El cliente todavía no activa su cuenta';end if;
  t:=(q->>'total')::int;if coalesce(t,0)<=0 then raise exception 'La cotización no tiene un total';end if;
  return jsonb_build_object('empresa',e.id,'nombre',e.nombre,'monto',t,'folio',q->>'folio','modulos',modulos_ok(array(select i->>'k' from jsonb_array_elements(q->'items') i)),'anterior',e.pendiente->>'mp_id');end$$;
create function guardar_link(p_cot text,p_empresa uuid,p_mp text,p_url text,p_modulos text[],p_monto int) returns void language plpgsql security definer set search_path=public as $$begin
  update empresas set pendiente=jsonb_build_object('mp_id',p_mp,'modulos',to_jsonb(p_modulos),'monto',p_monto) where id=p_empresa;
  update central set data=data-'link'-'link_ts' where col='cotizaciones' and data->>'emp'=p_empresa::text and id<>p_cot;
  update central set data=data||jsonb_build_object('link',p_url,'link_ts',(extract(epoch from now())*1000)::bigint,'est','Aceptada'),actualizado=now() where col='cotizaciones' and id=p_cot;
  update central set data=data||'{"eo":"Por pagar"}',actualizado=now() where col='empresas' and id=p_empresa::text;end$$;
do $$declare f record;begin for f in select oid::regprocedure s from pg_proc where pronamespace='public'::regnamespace and proname in('datos_link','guardar_link') loop
  execute format('revoke all on function %s from public,anon,authenticated',f.s);execute format('grant execute on function %s to service_role',f.s);end loop;end$$;
