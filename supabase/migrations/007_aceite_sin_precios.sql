-- Cambios de aceite: al trabajador tampoco le llega el detalle de valores
create or replace function para_trabajador(p_col text,d jsonb) returns jsonb language sql immutable set search_path=public as $$
  select case p_col
   when 'config' then d-'f'
   when 'historial' then case when d->>'tipo'='vulca' then d else d-'monto'-'val' end
   when 'cotizaciones' then case when d->>'est'='Aprobada' then jsonb_strip_nulls(jsonb_build_object('est',d->'est','num',d->'num','ts',d->'ts','veh',d->'veh','job',d->'job','d',
      jsonb_build_object('cliente',d#>'{d,cliente}','patente',d#>'{d,patente}','nota',d#>'{d,nota}','marca',d#>'{d,marca}','modelo',d#>'{d,modelo}','anio',d#>'{d,anio}','lines',
      (select coalesce(jsonb_agg(jsonb_build_object('id',l->'id','n',l->'n')),'[]') from jsonb_array_elements(d#>'{d,lines}') l)))) end
   when 'mec_servicios' then null when 'vehiculos' then null else d end$$;
