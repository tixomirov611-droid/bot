"""Loopback-only adapter for the existing FLEET frontend and TAXI order engine."""
import os
import json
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
<a href="/reminders" style="position:fixed;bottom:39px;right:10px;z-index:9999;background:#1B222B;color:#D4ED45;padding:8px;border-radius:8px;font:bold 12px system-ui">Нагадування про оренду</a>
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
source=source.replace("за останнім записом кожного водія", "за останнім записом кожного боргу")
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

# Only this read-only RPC is exposed. Never forward arbitrary function names.
def reminder_overview(filters):
    conn=HTTPConnection("rest",3000,timeout=4)
    try:
        conn.request("POST","/rpc/nikcar_debt_calls_overview_v1",
                     json.dumps(filters),{"Content-Type":"application/json"})
        response=conn.getresponse()
        if response.status!=200: abort(503)
        return json.loads(response.read())
    finally:
        conn.close()

@app.post("/rest/v1/rpc/nikcar_debt_calls_overview_v1")
def call_history():
    fields=request.get_json()
    if not isinstance(fields,dict) or set(fields)!={"p_days","p_outcome","p_limit"}: abort(400)
    if fields["p_days"] not in (None,7,30,90) or fields["p_limit"]!=60: abort(400)
    if fields["p_outcome"] not in ("all","promised","contacted","other","no_answer","disputed"): abort(400)
    return jsonify(reminder_overview(fields))

@app.get("/reminders")
def reminders():
    from datetime import datetime,timezone
    from decimal import Decimal
    from zoneinfo import ZoneInfo
    data=reminder_overview(dict(p_days=30,p_limit=60,p_outcome="all"))
    def uah(value):
        return format(Decimal(str(value)),",.2f").replace(","," ").replace(".",",")+" ₴"
    for row in data["followups"]:
        when=datetime.fromisoformat(row["follow_up_at"])
        row["date"]=when.astimezone(ZoneInfo("Europe/Kyiv")).strftime("%d.%m.%Y · %H:%M")
        row["due"]=when<=datetime.now(timezone.utc)
    return render_template_string("""<!doctype html><html lang="uk"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Оренда · FLEET STAGING</title>
<style>body{margin:5vh auto;padding:18px;max-width:720px;background:#101419;color:#F0F4F8;font:16px/1.5 system-ui}
a,strong{color:#D4ED45}header,article{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
article,section{padding:18px;border-radius:14px;background:#1B222B;margin:14px 0}
small,p{color:#B5C1CD}h1{font-size:clamp(22px,5vw,34px)}strong{font-size:22px}a{padding:8px 0}</style>
<header><a href="/">← FLEET</a><small>STAGING · Тестові дані</small></header>
<h1>Нагадування про оренду</h1>
<section><small>До сплати за нагадуваннями</small><br><strong>{{uah(stats.outstanding_sum)}}</strong>
<div>До дзвінка · {{stats.due}} &nbsp; Заплановано · {{stats.upcoming}}</div></section>
{% for item in rows %}<article><div><b>{{'Час зателефонувати' if item.due else 'Заплановано'}} · {{item.date}}</b>
<br><small>Договір …{{item.rental_id[-8:]}} · {{'Тиждень' if item.weekly_id else 'Вхідний залишок'}} · …{{item.debt_id[-8:]}}</small></div>
<strong>{{uah(item.outstanding)}}</strong></article>
{% else %}<p>Активних нагадувань немає.</p>{% endfor %}
<p>Час за Києвом. Показано до 100 записів. Спірні й погашені борги виключено. Повідомлення не надсилаються.</p>
<a href="/reminders">Оновити залишки</a></html>""",stats=data["followstats"],rows=data["followups"],uah=uah)
