-- La solicitud de demo entra solo por el servidor, que antes comprueba el captcha.
-- El servidor se identifica con el secreto DEMO_CLAVE del Worker; aquí queda solo su huella.
-- Para cambiarlo: genera otra clave al azar, guárdala en el Worker y reemplaza la huella.
create function solicitar_demo_servidor(p jsonb,p_clave text) returns void language plpgsql security definer set search_path=public as $$begin
  if huella(coalesce(p_clave,'')) is distinct from 'a566dfc31abfc34eda505ce4889a8e9477b91e59aa4085c26bb6d1fa22ded4f6' then raise insufficient_privilege using message='Sin acceso';end if;
  perform solicitar_demo(p);end$$;
revoke all on function solicitar_demo_servidor(jsonb,text) from public,anon,authenticated;
grant execute on function solicitar_demo_servidor(jsonb,text) to anon;
revoke all on function solicitar_demo(jsonb) from public,anon,authenticated;
