"""Loopback-only adapter for the existing FLEET frontend and TAXI order engine."""
import os
import re
from pathlib import Path
from http.client import HTTPConnection
from flask import Flask, request, abort, send_from_directory, Response, jsonify, render_template_string, redirect

if any(os.getenv(k) for k in ("BOT_TOKEN","SUPABASE_URL","DATABASE_URL","DISPATCH_CHAT_ID","WEBHOOK_SECRET","WEBHOOK_URL")):
    raise RuntimeError("Refusing inherited connections")
os.environ["DATABASE_URL"]="postgresql://taxi_local:fixture_only@taxi-db:5432/taxi_fixture"
import taxi

app=Flask(__name__,static_folder=None)
app.config["MAX_CONTENT_LENGTH"]=32768
origin="http://127.0.0.1:18761"
fleet=Path("/srv/fleet")
if (fleet/"config.js").exists():
    raise RuntimeError("Live configuration must not enter this image")
index=(fleet/"index.html").read_text()
index="\n".join(line for line in index.splitlines() if "https://" not in line and "manifest.webmanifest" not in line)
index=index.replace("./config.js?v=0.12.0","/sdk.js").replace("<body>", """<body>
<a href="/taxi" style="position:fixed;bottom:6px;right:10px;z-index:9999;background:#D4ED45;color:#101419;padding:8px;border-radius:8px;font:bold 12px system-ui">STAGING · Тестові дані · TAXI ↗</a>
<script>window.NIKCAR_SUPABASE={url:location.origin,redirectUrl:location.origin,publishableKey:'fixture'}</script>""")
source=(fleet/"app.js").read_text()
def replace_block(start,end,replacement):
    global source
    left=source.index(start)
    right=source.index(end,left)
    source=source[:left]+replacement+source[right:]

replace_block("const configured=", "\n", "const configured=location.origin==='"+origin+"';")
replace_block(" const mod=await import('https://cdn.jsdelivr.net/npm/@supabase/", " }catch(err){root.innerHTML=", """
 sb=window.supabase.createClient(location.origin,'fixture',{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
 user={id:'00000000-0000-4000-8000-000000000011',email:'owner@example.invalid'};
 currentAuthUserId=user.id;
 await load();
""")
source=source.replace("function startChatPresence(){","function startChatPresence(){return;")
source=re.sub(r'https://[a-zA-Z0-9.-]+',origin+'/disabled',source)
# Do not refresh charges, register workers or send birthday pushes in the fixture.
replace_block("try{if(isOwner()){const {error}=await sb.rpc('nikcar_refresh_weekly_rent_v087')","\n","try{")
replace_block("try{const {error}=await sb.functions.invoke('nikcar-birthday-push'","\n","return;")
replace_block("async function registerNikcarWorker(){","\n","async function registerNikcarWorker(){return null;}")
replace_block("const {data,error}=await sb.rpc('nikcar_lifetime_rental_income')","if(error)throw error;", """
 const {data:claims,error}=await sb.from('payment_claims').select('amount').eq('status','confirmed').like('driver_note','[rent]%');
 const data=(claims||[]).reduce((n,p)=>n+Math.round(p.amount*100),0)/100;
""")
assets={"style.css","icon.svg","fleet-hero.svg","styles/accessibility.css","modules/diagnostics.js","modules/upload-retry.js","guide.js","gps-demo.js"}

@app.before_request
def restrict():
    if request.host != "127.0.0.1:18761" or request.headers.get("Origin",origin)!=origin:
        abort(403)
    if request.method not in ("HEAD","GET") and request.headers.get("Origin")!=origin:
        abort(403)

@app.after_request
def secure(res):
    res.headers["Content-Security-Policy"]="default-src 'self'; connect-src 'self'; worker-src 'none'; frame-src 'none'; frame-ancestors 'none'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; form-action 'self'; base-uri 'none'; object-src 'none'"
    res.headers["Referrer-Policy"]="same-origin"
    res.headers["Cache-Control"]="no-store"
    return res

@app.get("/")
def home():
    return index

@app.get("/app.js")
def js():
    return Response(source,mimetype="text/javascript")

@app.get("/sdk.js")
def sdk():
    return send_from_directory("/srv","sdk.js")

@app.get("/<path:name>")
def asset(name):
    if name not in assets: abort(404)
    return send_from_directory(fleet,name)

@app.route("/rest/v1/<name>",methods=["GET","POST","PATCH"])
def api(name):
    if not re.fullmatch("[a-z_][a-z_0-9]*",name): abort(404)
    if request.method not in ("GET","HEAD") and name!="cars": abort(403)
    conn=HTTPConnection("rest",3000,timeout=4)
    try:
        headers={k:request.headers[k] for k in ("Accept","Content-Type","Prefer","Range") if k in request.headers}
        conn.request(request.method,"/"+name+"?"+request.query_string.decode("ascii"),request.get_data(),headers)
        res=conn.getresponse()
        return Response(res.read(),status=res.status,headers={k:v for k,v in res.getheaders() if k.lower() in ("content-type","content-range")})
    finally:
        conn.close()

@app.get("/health")
def health():
    with taxi.connect() as db:
        if db.execute("select current_database()").fetchone()[0]!="taxi_fixture": abort(503)
    conn=HTTPConnection("rest",3000,timeout=3)
    try:
        conn.request("GET","/cars?select=id&limit=1")
        if conn.getresponse().status!=200: abort(503)
    finally:
        conn.close()
    return jsonify(fleet="postgrest",taxi="postgres",environment="local-synthetic",telegram=False)

@app.route("/taxi",methods=["GET","POST"])
def orders():
    if request.method=="POST":
        taxi.make_order(1001,"fixture",dict(route_km=7,phone="TEST",lang="uk",passengers=1,
            origin={"address":"Точка А"},destination={"address":"Точка Б"}))
        return redirect("/taxi",303)
    with taxi.connect() as db:
        rows=db.execute("select id,km,base_price,status from nikcar_taxi.orders order by created_at desc limit 10").fetchall()
    return render_template_string("""<!doctype html><html lang="uk"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>TAXI · STAGING</title>
<style>body{background:#101419;color:#F0F4F8;font:16px system-ui;max-width:680px;margin:7vh auto;padding:20px}a{color:#D4ED45}button{padding:14px;border:none;border-radius:10px;background:#D4ED45;font-weight:bold;cursor:pointer}p{color:#B5C1CD;line-height:1.6}article{background:#1B222B;padding:16px;margin:12px 0;border-radius:10px}</style>
<a href="/">← FLEET</a><h1>TAXI · STAGING</h1><p>Тестовий маршрут А → Б · 7 км. Тарифи умовні. Telegram та оплати вимкнені. Після зупинки бази тестові записи зникнуть.</p>
<form method="post"><button>Створити тестове замовлення</button></form>
<h2>Останні замовлення</h2>{% for id,km,price,status in rows %}<article>{{id}} · {{km}} км · {{price}} грн · {{status}}</article>{% else %}<p>Замовлень ще немає.</p>{% endfor %}</html>""",rows=rows)
