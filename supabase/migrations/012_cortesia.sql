-- Cuentas de cortesía: plan activo sin cobro. Solo las da un administrador y no suman en las ventas.
alter table empresas add column cortesia boolean not null default false;
create function activar_cortesia(p_empresa uuid,p_meses int,p_motivo text default null) returns timestamptz language plpgsql security definer set search_path=public as $$declare h timestamptz;begin
  if not es_admin() then raise exception 'Solo un administrador puede dar una cuenta de cortesía';end if;
  h:=activar_plan(p_empresa,p_meses,null,false);update empresas set cortesia=true where id=p_empresa;
  perform anota(p_empresa,'plan','','cortesia',nullif(left(trim(coalesce(p_motivo,'')),200),''),null,jsonb_build_object('meses',p_meses));return h;end$$;
revoke all on function activar_cortesia(uuid,int,text) from public,anon,authenticated;grant execute on function activar_cortesia(uuid,int,text) to authenticated;
-- Un plan pagado deja de ser cortesía, y la central recibe la marca
do $$declare s text;begin
  s:=replace(pg_get_functiondef('activar_plan(uuid,int,int,boolean)'::regprocedure),'update empresas set estado=''activa'',','update empresas set cortesia=false,estado=''activa'',');if s not like '%cortesia=false%' then raise exception 'activar_plan no calza';end if;execute s;
  s:=replace(pg_get_functiondef('central_leer(text)'::regprocedure),'''plan'',e.plan_meses,','''plan'',e.plan_meses,''cortesia'',e.cortesia,');if s not like '%e.cortesia%' then raise exception 'central_leer no calza';end if;execute s;end$$;
