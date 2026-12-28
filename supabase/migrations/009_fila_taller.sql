-- Fila de autos del taller. Solo guarda los autos que están adentro: al cobrar, el trabajo pasa al historial y sale de la fila.
-- Nunca lleva precios. Todo cambio pasa por fila_mover, que bloquea el auto para que dos personas no se pisen.
create or replace function modulo_de(p_col text) returns text[] language sql immutable set search_path=public as $$select case p_col when 'vulca_dias' then array['vulca'] when 'vulca_servicios' then array['vulca'] when 'cotizaciones' then array['cot'] when 'mec_servicios' then array['cot'] when 'vehiculos' then array['cot'] when 'fila' then array['veh'] when 'autos' then array['vulca','cot','trab','veh'] when 'historial' then array['vulca','cot','trab','veh'] when 'config' then array['vulca','cot','trab','veh'] end$$;

-- Igual que antes, con una regla más: en la fila no se escribe directo; el dueño solo puede borrar (eliminar datos de una patente)
create or replace function escribir_doc(p_col text,p_id text,p_data jsonb,p_modo text) returns void language plpgsql security definer set search_path=public as $$
declare e empresas;r text;a jsonb;n jsonb;begin
  select rol into r from miembros where user_id=auth.uid();select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if not al_dia(e) then raise exception 'suscripcion_vencida';end if;
  if modulo_de(p_col) is null or not modulo_de(p_col)&&e.modulos then raise exception 'Servicio no contratado';end if;
  if p_modo not in('guardar','mezclar','borrar') or p_id !~ '^[A-Za-z0-9_.:@+-]{1,120}$' then raise exception 'Dato no válido';end if;
  if p_modo<>'borrar' and (jsonb_typeof(p_data)<>'object' or length(p_data::text)>262144) then raise exception 'Dato no válido';end if;
  if p_col='fila' and (r<>'dueno' or p_modo<>'borrar') then raise exception 'Tu rol no permite este cambio';end if;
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

create function fila_mover(p_id text,p_accion text,p_data jsonb default '{}') returns void language plpgsql security definer set search_path=public as $$
declare e empresas;r text;yo text;a jsonb;n jsonb;h jsonb;hid text;ya bigint:=(extract(epoch from clock_timestamp())*1000)::bigint;p text;k numeric;existe boolean;begin
  select rol,nombre into r,yo from miembros where user_id=auth.uid();select * into e from empresas where id=mi_empresa_id();
  if e.id is null then raise exception 'Sin taller';end if;
  if not al_dia(e) then raise exception 'suscripcion_vencida';end if;
  if not 'veh'=any(e.modulos) then raise exception 'Servicio no contratado';end if;
  p_data:=coalesce(p_data,'{}');
  if p_id is null or p_id !~ '^f-[a-z0-9]{6,40}$' or jsonb_typeof(p_data)<>'object' or length(p_data::text)>8000 then raise exception 'Dato no válido';end if;
  perform pg_advisory_xact_lock(hashtextextended(e.id::text||'fila',0));
  select data,true into a,existe from docs where empresa_id=e.id and col='fila' and id=p_id;

  if p_accion='recibir' then
    if existe then return;end if; -- reintento después de un corte
    p:=p_data->>'patente';k:=case when p_data->>'km' ~ '^\d{1,7}$' then (p_data->>'km')::numeric end;
    if p is null or p !~ '^[A-Z0-9]{5,8}$' then raise exception 'Revisa la patente: faltan caracteres.';end if;
    if coalesce(p_data->>'sv','') not in('aceite','otro') then raise exception 'Dato no válido';end if;
    if exists(select 1 from docs where empresa_id=e.id and col='fila' and data->>'patente'=p) then raise exception 'Ese auto ya está en la fila.';end if;
    if (select count(*) from docs where empresa_id=e.id and col='fila' and data is not null)>=300 then raise exception 'La fila está llena. Cobra o quita los autos que ya salieron.';end if;
    n:=jsonb_build_object('patente',p,'km',k,'sv',p_data->>'sv','nota',left(coalesce(p_data->>'nota',''),300),'est','Espera','ts',ya,'b',coalesce(nullif(left(trim(p_data->>'b'),60),''),yo,''));
  elsif p_accion='cobrar' and existe and a is null and exists(select 1 from docs where empresa_id=e.id and col='historial' and id in('a-'||p_id,'m-'||p_id) and data is not null) then return;
  elsif a is null then raise exception 'Ese auto ya salió de la fila.';
  elsif p_accion='tomar' then
    p:=left(trim(coalesce(p_data->>'mec','')),60);if p='' then raise exception 'Elige quién lo hace.';end if;
    if a->>'est'='En trabajo' and a->>'mec'=p then return;end if;
    if a->>'est'<>'Espera' then raise exception 'Ya lo tomó %.',a->>'mec';end if;
    n:=a||jsonb_build_object('est','En trabajo','mec',p,'t1',ya);
  elsif p_accion='soltar' then
    if a->>'est'='Espera' then return;end if;if a->>'est'<>'En trabajo' then raise exception 'Ese auto ya está listo.';end if;
    n:=(a-'mec'-'t1')||'{"est":"Espera"}';
  elsif p_accion='listo' then
    h:=jsonb_build_object('ac',case when jsonb_typeof(p_data->'ac')='object' then (p_data->'ac')-'monto'-'val' end,'ot',case when jsonb_typeof(p_data->'ot')='array' then p_data->'ot' else '[]'::jsonb end,'nota',left(coalesce(p_data->>'nota',a->>'nota',''),300));
    if a->>'est'='Por cobrar' and a@>h then return;end if;
    if a->>'est'<>'En trabajo' then raise exception '%',case when a->>'est'='Espera' then 'Primero alguien tiene que tomar el auto.' else 'Ese auto ya está listo.' end;end if;
    if p_data->>'mec' is distinct from a->>'mec' then raise exception 'Ahora lo tiene %.',a->>'mec';end if;
    if (h->'ac'='null'::jsonb) and jsonb_array_length(h->'ot')=0 then raise exception 'Marca qué se hizo.';end if;
    n:=a||h||jsonb_build_object('est','Por cobrar','t2',ya);
  elsif p_accion='volver' then
    if r='trabajador' then raise exception 'Tu rol no permite este cambio';end if;
    if a->>'est'<>'Por cobrar' then return;end if;n:=(a-'t2')||'{"est":"En trabajo"}';
  elsif p_accion='quitar' then
    if r='trabajador' and a->>'est'<>'Espera' then raise exception 'Pídele al encargado que lo quite.';end if;n:=null;
  elsif p_accion='cobrar' then
    if r='trabajador' then raise exception 'Tu rol no permite este cambio';end if;
    if a->>'est'<>'Por cobrar' then raise exception 'Falta que el mecánico lo marque listo.';end if;
    if coalesce(p_data->>'monto','') !~ '^\d{1,9}$' then raise exception 'Escribe el total cobrado.';end if;
    if coalesce(p_data->>'m','') not in('Efectivo','Transferencia','Tarjeta') then raise exception 'Elige cómo pagó.';end if;
    if coalesce(p_data->>'fecha','') !~ '^\d{4}-\d\d-\d\d$' or coalesce(p_data->>'prox','') !~ '^(\d{4}-\d\d-\d\d)?$' then raise exception 'Revisa la fecha.';end if;
    if coalesce(jsonb_typeof(p_data->'trabajos'),'')<>'array' or jsonb_array_length(p_data->'trabajos')=0 then raise exception 'Marca qué se hizo.';end if;
    hid:=case when coalesce(a->'ac','null')<>'null' then 'a-' else 'm-' end||p_id;
    h:=jsonb_build_object('patente',a->>'patente','fecha',p_data->>'fecha','km',case when p_data->>'km' ~ '^[1-9]\d{0,6}$' then to_jsonb((p_data->>'km')::numeric) else coalesce(a->'km','""') end,
      'tipo',case when left(hid,1)='a' then 'aceite' else 'mec' end,'trabajos',p_data->'trabajos','monto',(p_data->>'monto')::numeric,'m',p_data->>'m','mec',a->>'mec','nota',coalesce(a->>'nota',''),
      'prox',coalesce(p_data->>'prox',''),'ts',ya,'rec',a->>'b','cob',coalesce(nullif(left(trim(p_data->>'b'),60),''),yo,''),'min',greatest(0,round((coalesce((a->>'t2')::numeric,ya)-coalesce((a->>'t1')::numeric,ya))/60000)));
    if left(hid,1)='a' then h:=h||jsonb_build_object('ac',(a->'ac')||jsonb_build_object('mes',coalesce(p_data->'mes','0'),'pkm',coalesce(p_data->'pkm','0')));end if;
    if jsonb_typeof(h->'km')='null' then h:=h||'{"km":""}';end if;
    insert into docs values(e.id,'historial',hid,h,auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,autor=excluded.autor,actualizado=excluded.actualizado;
    insert into pulso values(e.id,'historial') on conflict(empresa_id,col) do update set n=pulso.n+1;
    n:=null;
  else raise exception 'Dato no válido';end if;

  insert into docs values(e.id,'fila',p_id,n,auth.uid(),clock_timestamp()) on conflict(empresa_id,col,id) do update set data=excluded.data,autor=excluded.autor,actualizado=excluded.actualizado;
  insert into pulso values(e.id,'fila') on conflict(empresa_id,col) do update set n=pulso.n+1;end$$;
revoke all on function fila_mover(text,text,jsonb) from public,anon,authenticated;
grant execute on function fila_mover(text,text,jsonb) to authenticated;
