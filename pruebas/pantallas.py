"""Prueba las pantallas con cuentas de dueña, trabajador y CRM sobre un Postgres de prueba.
Uso: PGHOST=... PGPORT=... PGUSER=postgres python3 pruebas/pantallas.py (después de pruebas/base.sh)"""
import json,os,sys,threading,http.server,functools,psycopg2
from playwright.sync_api import sync_playwright
R=os.path.dirname(os.path.dirname(os.path.abspath(__file__)));os.environ['PGDATABASE']='vulcapp_prueba';FOTOS=os.environ.get('FOTOS')
db=psycopg2.connect('');db.autocommit=True;cu=db.cursor()
def sql(q,*a):
    cu.execute('reset role');cu.execute(q,a);return cu.fetchall() if cu.description else None
def rpc(f,a,uid,taller):
    a=json.loads(a);cu.execute('reset role');cu.execute("select set_config('t.uid',%s,false),set_config('request.headers',%s,false)",(uid,json.dumps({'x-taller':taller})))
    cu.execute("select p.proargnames,p.proargtypes::regtype[]::text[] from pg_proc p where proname=%s and pronamespace='public'::regnamespace",(f,));n,t=cu.fetchone();T=dict(zip(n or [],t));k=list(a)
    try:
        cu.execute('set role authenticated' if uid else 'set role anon');cu.execute(f"select to_jsonb({f}("+','.join(f'{x}=>%s::{T[x]}' for x in k)+'))',[json.dumps(a[x]) if T[x]=='jsonb' else a[x] for x in k]);return json.dumps({'data':cu.fetchone()[0],'error':None,'status':200})
    except psycopg2.Error as e: return json.dumps({'data':None,'error':{'message':e.diag.message_primary},'status':400})
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(s,*a):pass
S=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(H,directory=R));threading.Thread(target=S.serve_forever,daemon=True).start();B=f'http://127.0.0.1:{S.server_port}/'
U='00000000-0000-0000-0000-0000000000';A='00000000-0000-0000-0000-00000000000a';n=0
def ok(c,t):
    global n
    if not c:print('NO CUMPLE:',t);[print(p.url,p.evaluate("document.getElementById('toast')?.innerText+' | '+document.getElementById('dlg')?.innerText.slice(0,300)")) for p in PP];os._exit(1)
    n+=1;print('ok',t)
PP=[];ER=[]
with sync_playwright() as p:
    b=p.chromium.launch()
    def abre(uid,app='app',vp=(390,844)):
        c=b.new_context(viewport={'width':vp[0],'height':vp[1]},locale='es-CL',timezone_id='America/Santiago',accept_downloads=True);c.expose_function('__rpc',rpc);c.route('**/supabase-2.121.0.js',lambda r:r.fulfill(path=R+'/pruebas/falso.js',content_type='text/javascript'))
        c.add_init_script(f"if(!sessionStorage.pr){{sessionStorage.pr=1;localStorage.setItem('sb-prueba-auth-token','1');localStorage.setItem('prueba-uid','{uid}');localStorage.setItem('taller-guia',JSON.stringify(['Ana|dueno','Tito|trabajador']))}}")
        g=c.new_page();g.set_default_timeout(5000);PP.append(g);g.on('pageerror',lambda e:ER.append(str(e)[:300]));g.goto(B+app+'/index.html');g.wait_for_timeout(1500);return g
    def ir(g,v):g.evaluate('v=>{location.hash=v}',v);g.wait_for_timeout(500)
    def foto(g,x):
        if FOTOS:g.wait_for_timeout(300);g.screenshot(path=f'{FOTOS}/{x}.png')
    sql("delete from docs where empresa_id=%s",A);sql("delete from cambios");sql("update empresas set folio=0")
    # --- trabajador
    t=abre(U+'02');ok(t.locator('#tit').inner_text()=='Panel','entra el trabajador')
    ir(t,'vulcanizacion');t.locator('#tiles button',has_text='Pinchazo').first.click();t.wait_for_timeout(700)
    ok('Tus ventas' in t.locator('#dlbl').inner_text() and t.locator('#tot').inner_text()=='$5.000','registra una venta con un toque')
    ok(t.locator('#tu').inner_text()=='Anular','el aviso ofrece anular, no deshacer')
    t.locator('#tu').click();t.locator('#df .pri').click();ok('por qué' in t.locator('#d-e').inner_text(),'no deja anular sin motivo')
    foto(t,'anular');t.locator('#df .chips button',has_text='Monto equivocado').click();t.locator('#df .pri').click();t.wait_for_timeout(500)
    ok('Registrar de nuevo' in t.locator('#dt').inner_text(),'después de anular ofrece registrar de nuevo')
    t.fill('#d-p','7000');t.fill('#d-pt','abcd12');t.locator('#df .pri').click();t.wait_for_timeout(900)
    ok(t.locator('#tot').inner_text()=='$7.000' and t.locator('#log .anu').count()==1,'el total usa la venta nueva y la anulada queda a la vista')
    foto(t,'ventas');t.locator('#log .anu').click();ok('Monto equivocado' in t.locator('#di').inner_text() and t.locator('#di [data-a=vAnu]').count()==0,'la ficha anulada muestra el motivo');t.keyboard.press('Escape')
    r=sql("select data->'v' from docs where empresa_id=%s and col='vulca_dias'",A)[0][0];ok(sorted(1 if 'an' in x else 0 for x in r.values())==[0,1] and all(x['u']=='Tito' for x in r.values()),'en la base quedan las dos ventas con la cuenta')
    # sin conexión
    t.evaluate('window.CORTADO=true');t.locator('#tiles button',has_text='Cambio de válvula').first.click();t.wait_for_timeout(700);ok('Sin conexión' in t.locator('#aviso').inner_text() and t.locator('#tot').inner_text()=='$10.000','sin conexión la venta queda anotada')
    ir(t,'vehiculos');t.fill('#pat','ZZZZ11');t.locator('#patb button').first.click();t.wait_for_timeout(300);t.locator('[data-a=edA]').first.click();t.fill('#u-ma','Kia');t.locator('#df .pri').click();t.wait_for_timeout(300)
    t.reload();t.wait_for_timeout(1500)
    ok(sql("select count(*) from docs where empresa_id=%s and col='autos' and id='ZZZZ11'",A)[0][0]==1 and len(sql("select data->'v' from docs where empresa_id=%s and col='vulca_dias'",A)[0][0])==3,'al volver la conexión se envían la venta y la ficha')
    # --- dueña
    d=abre(U+'01');ok('Venta anulada' in d.locator('#p-r').inner_text(),'la dueña ve la anulación en el panel');foto(d,'panel')
    ir(d,'vehiculos');d.fill('#pat','abcd12');d.locator('#patb button').first.click();d.wait_for_timeout(800);ok('7.000' in d.locator('#ficha').inner_text(),'la venta aparece en la ficha del vehículo')
    d.locator('[data-a=nh]').first.click();d.fill('#h-t','Frenos');d.fill('#h-m','50000');d.locator('#df .pri').click();d.wait_for_timeout(700)
    d.locator('#ficha [data-a=nh][data-i]').click();ok(d.locator('#h-m').get_attribute('readonly') is not None,'el cobro de un trabajo no se edita');d.locator('#df summary').click();d.fill('#h-n','revisado');d.locator('#df .pri').click();d.wait_for_timeout(700)
    ok(sql("select data->>'nota' from docs where col='historial' and data->>'tipo'='mec' and empresa_id=%s",A)[0][0]=='revisado','sí se corrigen las observaciones')
    d.locator('#ficha [data-a=nh][data-i]').click();d.locator('[data-a=anH]').click();d.locator('#df .chips button').first.click();d.locator('#df .pri').click();d.wait_for_timeout(800)
    ok('Anulados (1)' in d.locator('#ficha').inner_text() and '$7.000' in d.locator('#ficha .kp').inner_text(),'el trabajo anulado deja de sumar')
    # cotizaciones de dos equipos a la vez
    k=abre(U+'01')
    for g in(d,k):ir(g,'cotizador');g.locator('#catd summary').click();g.fill('#bus','frenos');g.wait_for_timeout(300);g.locator('#catd [data-a=serv]').first.click()
    d.evaluate("document.getElementById('gcot').click()");k.evaluate("document.getElementById('gcot').click()");d.wait_for_timeout(1000);k.wait_for_timeout(500)
    ok(sorted(x[0] for x in sql("select data->>'num' from docs where empresa_id=%s and col='cotizaciones'",A))==['1','2'],'dos equipos a la vez no repiten el número de cotización')
    # cambio de aceite, fila y entrega
    ir(d,'aceite');d.locator('#oi-r').click();d.fill('#oi-p','ABCD12');d.fill('#oi-km','50000');d.fill('#oi-to','30000');d.wait_for_timeout(500);d.locator('#df .pri').click();d.wait_for_timeout(1200);ok('Etiqueta' in d.locator('#di').inner_text(),'registra un cambio de aceite con su etiqueta');d.keyboard.press('Escape')
    d.locator('#oi-u [data-a=acEd]').first.click();d.wait_for_timeout(300);ok(d.locator('#oi-to').is_disabled(),'el cobro del cambio de aceite no se edita');d.fill('#oi-x','5W-30');d.locator('#df .pri').click();d.wait_for_timeout(900);d.keyboard.press('Escape')
    ok(sql("select data#>>'{ac,visc}',data->>'monto' from docs where col='historial' and data->>'tipo'='aceite' and empresa_id=%s",A)[0]==('5W-30','30000'),'sí se corrige el detalle del aceite')
    ir(d,'cotizaciones');d.locator('#hist .tr').first.click();d.locator('#di [data-a=cAp]').click();d.fill('#a-p','ABCD12');d.locator('#df .pri').click();d.wait_for_timeout(700)
    ir(d,'trabajos');d.locator('#b-job select').first.select_option('Entregado');d.locator('#df .pri').click();d.wait_for_timeout(700);d.locator('#b-job select').first.select_option('Listo');d.wait_for_timeout(300);ok('Anular trabajo' in d.locator('#dt').inner_text(),'reabrir un trabajo entregado pide motivo')
    d.locator('#df .chips button').first.click();d.locator('#df .pri').click();d.wait_for_timeout(800);ok(sql("select data#>>'{job,est}' from docs where col='cotizaciones' and data->>'est'='Aprobada' and empresa_id=%s",A)[0][0]=='Listo','el trabajo vuelve a su etapa')
    for v in['informes','precios','academia','pipeline','fila','cotizaciones']:ir(d,v);d.wait_for_timeout(300);ok(d.evaluate('document.documentElement.scrollWidth-innerWidth')<=0,'sin desborde: '+v)
    ir(d,'informes');d.wait_for_timeout(700);ok('37.000' in d.locator('#in-k').inner_text().replace('$','') or '40.000' in d.locator('#in-k').inner_text(),'los informes no suman lo anulado: '+d.locator('#in-k b').first.inner_text())
    ir(d,'precios');d.locator('[data-a=cambios]').click();d.wait_for_timeout(600);x=d.locator('#di').inner_text();ok('Anuló la venta Pinchazo, $5.000' in x and 'Monto equivocado' in x and 'Tito' in x,'el registro de cambios explica quién anuló y por qué');foto(d,'registro');d.keyboard.press('Escape')
    ok('Tito' in d.locator('#eq').inner_text(),'la dueña ve a su equipo');d.locator('#eq-i').click();d.fill('#i-c','nuevo@x.cl');d.locator('#df .pri').click();d.wait_for_timeout(500);ok('#alta=' in d.locator('#en-t').input_value(),'invita a una persona con un enlace');d.locator('#df [data-a=cerrar]').click()
    d.locator('#eq [data-n]').first.click();d.locator('#df .pri').click();d.wait_for_timeout(500);ok('#clave=' in d.locator('#en-t').input_value(),'crea un enlace de contraseña para su equipo');d.locator('#df [data-a=cerrar]').click()
    ok(d.locator('#suc').count()==1,'la dueña tiene selector de local');foto(d,'local')
    with d.expect_navigation():d.locator('#suc').select_option(label='A Norte')
    d.wait_for_timeout(1500);ir(d,'vulcanizacion');ok('Norte' in d.locator('#suc').evaluate('e=>e.selectedOptions[0].text') and d.locator('#tot').inner_text()!='$10.000','la sucursal muestra solo sus ventas')
    # datos personales
    sql("update docs set data=jsonb_set(data,'{job,est}','\"Entregado\"') where empresa_id=%s and col='cotizaciones' and data->>'est'='Aprobada'",A)
    with d.expect_navigation():d.locator('#suc').select_option(index=0)
    d.wait_for_timeout(1500);ir(d,'vehiculos');d.fill('#pat','abcd12');d.locator('#patb button').first.click();d.wait_for_timeout(700);d.locator('[data-a=borraF]').click();d.wait_for_timeout(200)
    if d.locator('#x-p').count():d.fill('#x-p','ABCD12');d.locator('#df .pri').click();d.wait_for_timeout(900)
    ok(sql("select count(*) from docs where empresa_id=%s and data::text like '%%ABCD12%%'",A)[0][0]==0,'elimina los datos de un cliente en todas partes: '+d.locator('#toast').inner_text().replace('\n',' '))
    # vencido
    sql("update empresas set prueba_hasta=now()-interval '1 day',estado='prueba',pagado_hasta=null,plan_meses=null where id=%s",A);d.reload();d.wait_for_timeout(1500);x=d.locator('#acceso').inner_text();ok('$199.990' in x and 'mensual' not in x and 'Mercado' not in x,'con la prueba vencida ofrece el plan anual');foto(d,'vencido')
    d.locator('#ac-ver').click();d.wait_for_timeout(1500);ok('no registrar' in d.locator('.vence').first.inner_text() or 'no registrar' in d.locator('#main').inner_text(),'puede entrar solo a ver');m=sql('select count(*) from docs')[0][0]
    ir(d,'vulcanizacion');d.locator('#tiles button').first.click();d.wait_for_timeout(500);ok('venció' in d.locator('#toast').inner_text() and sql('select count(*) from docs')[0][0]==m,'pero no registrar')
    ir(d,'precios');d.locator('[data-a=datos]').click()
    with d.expect_download() as w:d.locator('#df .pri').click()
    ok('config' in json.load(open(w.value.path())),'y descargar todos sus datos')
    # --- CRM
    sql("delete from auth.mfa_factors");sql("insert into central values('empresas','p1',%s)",json.dumps({'n':'Prospecto','fase':'op','eo':'En conversación','ts':1,'contacto':'Leo','fono':'912345678'}))
    c=abre(U+'20','central',(1366,768));ok('Vendido en 12 meses' in c.locator('#r-k').inner_text(),'el CRM muestra lo vendido en el año');foto(c,'crm')
    ir(c,'cuentas');c.locator('#c-l button').first.click();c.wait_for_timeout(300);c.locator('[data-a=ncot]').click();ok(c.locator('#q-t').inner_text()=='$237.988','la cotización parte con el plan anual y su IVA');c.locator('#df .pri').click();c.wait_for_timeout(600);x=c.locator('#df').inner_text();ok('Total por el año' in x and 'al mes' not in x,'la cotización es anual');foto(c,'cotizacion')
    with c.expect_download() as w:c.locator('[data-a=pdf]').click()
    ok(os.path.getsize(w.value.path())>8000,'descarga el PDF de la cotización')
    c.locator('#df [data-a=ver]').click();c.wait_for_timeout(200);c.locator('[data-a=suc]').click();c.fill('#s-n','Tercero');c.locator('#df .pri').click();c.wait_for_timeout(700);ok(sql("select count(*) from empresas where nombre='Tercero'")[0][0]==1,'agrega una sucursal')
    ir(c,'cuentas');c.locator('#c-l button').first.click();c.locator('[data-a=clave]').click();c.locator('#df .pri').click();c.wait_for_timeout(500);ok('#clave=' in c.locator('#en-t').input_value(),'crea el enlace de contraseña del dueño')
    c.keyboard.press('Escape');sql("update empresas set estado='prueba',pagado_hasta=null,plan_meses=null,prueba_hasta=now()+interval '9 days' where nombre='B'");sql("delete from pagos");sql("insert into central values('empresas',(select id::text from empresas where nombre='B'),'{\"fase\":\"op\",\"eo\":\"Ganada\"}') on conflict(col,id) do update set data=excluded.data");c.reload();c.wait_for_timeout(1500)
    ir(c,'cuentas');c.locator('#c-l button',has_text='B').last.click();c.locator('[data-a=corte]').click();foto(c,'cortesia');c.locator('#df .pri').click();c.wait_for_timeout(900);ok('Cortesía' in c.locator('#c-l').inner_text() and sql("select cortesia and pagado_hasta>now()+interval '360 days' from empresas where nombre='B'")[0][0],'activa una cuenta de cortesía por 12 meses')
    ir(c,'resumen');ok('$0' in c.locator('#r-k').inner_text() and '1 de cortesía' in c.locator('#r-k').inner_text(),'la cortesía no suma en lo vendido')
    ir(c,'ajustes');c.wait_for_timeout(300);ok(c.locator('[data-a=dos]').count()==1,'ofrece verificación en dos pasos')
    ok(not ER,'sin errores de código '+str(ER[:3]));print(n,'pruebas de pantalla bien')
    b.close()
