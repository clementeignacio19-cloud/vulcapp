-- El primer año lleva 2 meses extra: activar_plan acepta también 14 meses. Lo demás queda igual que en la migración 006.
create or replace function activar_plan(p_empresa uuid,p_meses int,p_monto int,p_suma boolean) returns timestamptz language plpgsql security definer set search_path=public as $$declare e empresas;h timestamptz;begin
  if rol_central() not in('admin','ventas') then raise exception 'Sin acceso';end if;
  if p_meses is null or p_meses not in(1,3,6,12,14,24) then raise exception 'Elige la duración del plan';end if;
  if p_monto is not null and p_monto not between 0 and 100000000 then raise exception 'Revisa el monto';end if;
  select * into e from empresas where id=p_empresa for update;if e.id is null then raise exception 'El cliente todavía no activa su cuenta';end if;
  if e.mp_id is not null then raise exception 'Este taller ya paga con Mercado Pago';end if;
  h:=case when p_suma then greatest(coalesce(e.pagado_hasta,now()),now()) else now() end+make_interval(months=>p_meses);
  update empresas set estado='activa',plan_meses=p_meses,pagado_hasta=h,prueba_hasta=least(prueba_hasta,now()) where id=e.id;
  if coalesce(p_monto,0)>0 then insert into pagos(mp_pago,empresa_id,monto,estado) values('manual-'||gen_random_uuid(),e.id,p_monto,'manual');end if;
  insert into central(col,id,data) values('empresas',e.id::text,'{"fase":"op","eo":"Ganada"}') on conflict(col,id) do update set data=central.data||'{"eo":"Ganada"}',actualizado=now();
  return h;end$$;
