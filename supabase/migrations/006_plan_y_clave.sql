-- Plan por meses que activa el equipo comercial, y clave de prueba para el primer ingreso
alter table empresas add column plan_meses int check(plan_meses between 1 and 24);
alter table altas add column clave text unique;

-- Activa o renueva el plan de un taller que pagó fuera de Mercado Pago. p_suma: agrega los meses a lo que le queda; si no, cuentan desde hoy.
create function activar_plan(p_empresa uuid,p_meses int,p_monto int,p_suma boolean) returns timestamptz language plpgsql security definer set search_path=public as $$declare e empresas;h timestamptz;begin
  if rol_central() not in('admin','ventas') then raise exception 'Sin acceso';end if;
  if p_meses is null or p_meses not in(1,3,6,12,24) then raise exception 'Elige la duración del plan';end if;
  if p_monto is not null and p_monto not between 0 and 100000000 then raise exception 'Revisa el monto';end if;
  select * into e from empresas where id=p_empresa for update;if e.id is null then raise exception 'El cliente todavía no activa su cuenta';end if;
  if e.mp_id is not null then raise exception 'Este taller ya paga con Mercado Pago';end if;
  h:=case when p_suma then greatest(coalesce(e.pagado_hasta,now()),now()) else now() end+make_interval(months=>p_meses);
  update empresas set estado='activa',plan_meses=p_meses,pagado_hasta=h,prueba_hasta=least(prueba_hasta,now()) where id=e.id;
  if coalesce(p_monto,0)>0 then insert into pagos(mp_pago,empresa_id,monto,estado) values('manual-'||gen_random_uuid(),e.id,p_monto,'manual');end if;
  insert into central(col,id,data) values('empresas',e.id::text,'{"fase":"op","eo":"Ganada"}') on conflict(col,id) do update set data=central.data||'{"eo":"Ganada"}',actualizado=now();
  return h;end$$;

create or replace function mi_cuenta() returns jsonb language sql stable security definer set search_path=public as $$
  select jsonb_build_object('empresa',(select jsonb_build_object('id',e.id,'nombre',e.nombre,'modulos',e.modulos,'estado',e.estado,'prueba_hasta',e.prueba_hasta,'pagado_hasta',e.pagado_hasta,'al_dia',al_dia(e),'monto',e.mp_monto,'suscrita',e.mp_id is not null,'plan',e.plan_meses) from empresas e where e.id=mi_empresa_id()),
    'rol',(select rol from miembros where user_id=auth.uid()),'nombre',(select nombre from miembros where user_id=auth.uid()),'admin',es_admin(),'central',rol_central(),
    'precios',(select jsonb_object_agg(id,precio) from precios))$$;

create or replace function central_leer(p_col text) returns jsonb language plpgsql stable security definer set search_path=public as $$declare r text:=rol_central();begin
  if r='' then raise exception 'Sin acceso';end if;
  if r='soporte' and p_col not in('empresas','mejoras') then return '[]';end if;
  if p_col='precios' then return (select jsonb_agg(jsonb_build_object('id',id,'data',jsonb_build_object('precio',precio))) from precios);end if;
  if p_col='empresas' then return (select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'data',case when r='soporte' then x.d-array['precio','nota','seg','eo','el','fase','enlace','horario','pagado'] else x.d end)),'[]') from(
    select id,data d from central where r<>'soporte' and col='empresas' and not exists(select 1 from empresas e where e.id::text=central.id)
    union all select e.id::text,coalesce(c.data,'{}')||jsonb_build_object('n',e.nombre,'correo',e.correo,'mods',e.modulos,'real',true,'ts',(extract(epoch from e.creada)*1000)::bigint,'prueba',to_char(e.prueba_hasta,'YYYY-MM-DD'),'pagado',to_char(e.pagado_hasta,'YYYY-MM-DD'),'precio',coalesce(e.mp_monto,0),'plan',e.plan_meses,'suscrita',e.mp_id is not null,
      'usuarios',(select count(*) from miembros m where m.empresa_id=e.id),'uso',(select to_char(max(actualizado),'YYYY-MM-DD') from docs where empresa_id=e.id),
      'est',case when e.estado='activa' and al_dia(e) then 'Activa' when al_dia(e) and e.estado='prueba' then 'En prueba' when e.estado='cancelada' then 'Perdida' else 'Vencida' end)
      from empresas e left join central c on c.col='empresas' and c.id=e.id::text) x);end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'data',data)),'[]') from central where col=p_col);end$$;

-- La clave de prueba sale del mismo código del enlace. Solo se guarda su huella, unida al correo.
create or replace function crear_prueba(p_lead text,p_taller text,p_persona text,p_correo text,p_modulos text[],p_dias int) returns text language plpgsql security definer set search_path=public as $$
declare c text;t text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');begin
  if rol_central() not in('admin','ventas') then raise exception 'Sin acceso';end if;c:=correo_ok(p_correo);
  if not exists(select 1 from central where col='empresas' and id=p_lead and data->>'fase'='op') then raise exception 'Primero convierte el lead en oportunidad';end if;
  if length(trim(coalesce(p_taller,'')))<2 then raise exception 'Escribe el nombre del taller';end if;
  if p_dias is null or p_dias not between 1 and 90 then raise exception 'La prueba debe durar entre 1 y 90 días';end if;
  if exists(select 1 from miembros where correo=c) then raise exception 'Ese correo ya pertenece a un taller';end if;
  delete from altas where rol='dueno' and (correo=c or lead=p_lead);
  insert into altas(hash,clave,correo,rol,persona,taller,modulos,dias,lead) values(huella(t),huella(c||':'||left(huella(t||':clave'),12)),c,'dueno',left(trim(p_persona),60),left(trim(p_taller),80),modulos_ok(p_modulos),p_dias,p_lead);
  update central set data=data||jsonb_build_object('enlace',(extract(epoch from now())*1000)::bigint)||case when coalesce(data->>'eo','En conversación')='En conversación' then '{"eo":"En prueba"}'::jsonb else '{}' end,actualizado=now() where col='empresas' and id=p_lead;
  return t;end$$;
create function alta_por_clave(p_clave text) returns text language sql stable security definer set search_path=public as $$select hash from altas where clave=p_clave and vence>now()$$;
create or replace function aceptar_alta(p_token text,p_persona text default null) returns void language plpgsql security definer set search_path=public as $$begin
  if auth.uid() is null then raise exception 'Inicia sesión';end if;
  perform usar_alta(coalesce((select hash from altas where clave=huella(lower(auth.jwt()->>'email')||':'||p_token)),huella(p_token)),auth.uid(),p_persona);end$$;

revoke all on function activar_plan(uuid,int,int,boolean),alta_por_clave(text) from public,anon,authenticated;
grant execute on function activar_plan(uuid,int,int,boolean) to authenticated;
grant execute on function alta_por_clave(text) to service_role;
