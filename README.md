from __future__ import annotations
import json, os, threading, time, urllib.parse, urllib.request, urllib.error, webbrowser
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

BASE_DIR = Path(__file__).resolve().parent
STATIC_DIR = BASE_DIR / "static"
HOST, PORT = "127.0.0.1", 8777

CONFIG = {
    "google_maps_key": "",
    "openai_key": "",
    "amadeus_client_id": "",
    "amadeus_client_secret": "",
}
AMADEUS_TOKEN = {"access_token": "", "expires_at": 0.0}

def request_json(url: str, *, method="GET", headers=None, body=None, form=None, timeout=35):
    h = {"User-Agent": "WorldTripUltraReal/1.0"}
    if headers: h.update(headers)
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        h["Content-Type"] = "application/json"
    elif form is not None:
        data = urllib.parse.urlencode(form).encode("utf-8")
        h["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(url, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode("utf-8")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", "replace")
        raise RuntimeError(f"HTTP {e.code}: {raw[:1000]}")
    except urllib.error.URLError as e:
        raise RuntimeError(f"通信エラー: {e.reason}")

def amadeus_token():
    now=time.time()
    if AMADEUS_TOKEN["access_token"] and now < AMADEUS_TOKEN["expires_at"]-60:
        return AMADEUS_TOKEN["access_token"]
    cid, sec = CONFIG["amadeus_client_id"], CONFIG["amadeus_client_secret"]
    if not cid or not sec: raise RuntimeError("Amadeus Client ID / Secretが未設定です。")
    d=request_json("https://test.api.amadeus.com/v1/security/oauth2/token",method="POST",
                   form={"grant_type":"client_credentials","client_id":cid,"client_secret":sec})
    AMADEUS_TOKEN["access_token"]=d["access_token"]
    AMADEUS_TOKEN["expires_at"]=now+int(d.get("expires_in",1800))
    return d["access_token"]

class Handler(SimpleHTTPRequestHandler):
    def translate_path(self,path):
        p=urllib.parse.urlparse(path).path
        if p=="/": p="/index.html"
        return str((STATIC_DIR/p.lstrip("/")).resolve())

    def sendj(self,obj,status=200):
        b=json.dumps(obj,ensure_ascii=False).encode()
        self.send_response(status); self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Content-Length",str(len(b))); self.send_header("Cache-Control","no-store")
        self.end_headers(); self.wfile.write(b)

    def readj(self):
        n=int(self.headers.get("Content-Length","0"))
        return json.loads(self.rfile.read(n).decode() if n else "{}")

    def do_GET(self):
        p=urllib.parse.urlparse(self.path); q=urllib.parse.parse_qs(p.query)
        try:
            if p.path=="/api/status":
                self.sendj({"ok":True,"configured":{k:bool(v) for k,v in CONFIG.items()}}); return
            if p.path=="/api/google-key":
                self.sendj({"key":CONFIG["google_maps_key"]}); return

            # Free / keyless current weather + forecast
            if p.path=="/api/weather":
                lat=q.get("lat",["34.7"])[0]; lng=q.get("lng",["135.5"])[0]
                params={
                    "latitude":lat,"longitude":lng,
                    "current":"temperature_2m,apparent_temperature,precipitation,rain,showers,snowfall,weather_code,cloud_cover,wind_speed_10m,wind_gusts_10m",
                    "hourly":"temperature_2m,precipitation_probability,weather_code,cloud_cover,wind_speed_10m,visibility",
                    "daily":"sunrise,sunset,precipitation_probability_max,weather_code",
                    "timezone":"auto","forecast_days":"7"
                }
                self.sendj(request_json("https://api.open-meteo.com/v1/forecast?"+urllib.parse.urlencode(params))); return

            # Free OSM POIs using Overpass
            if p.path=="/api/osm-poi":
                lat=float(q.get("lat",["34.7"])[0]); lng=float(q.get("lng",["135.5"])[0])
                radius=min(15000,max(300,int(q.get("radius",["3000"])[0])))
                category=q.get("category",["fuel"])[0]
                filters={
                    "fuel":'["amenity"="fuel"]',
                    "parking":'["amenity"="parking"]',
                    "charging":'["amenity"="charging_station"]',
                    "toilets":'["amenity"="toilets"]',
                    "camp":'["tourism"="camp_site"]',
                    "viewpoint":'["tourism"="viewpoint"]',
                    "convenience":'["shop"="convenience"]'
                }
                filt=filters.get(category,filters["fuel"])
                query=f'[out:json][timeout:20];(node{filt}(around:{radius},{lat},{lng});way{filt}(around:{radius},{lat},{lng}););out center 40;'
                url="https://overpass-api.de/api/interpreter?"+urllib.parse.urlencode({"data":query})
                self.sendj(request_json(url,timeout=28)); return


            if p.path=="/api/air-quality":
                lat=q.get("lat",["34.7"])[0]; lng=q.get("lng",["135.5"])[0]
                params={
                    "latitude":lat,"longitude":lng,
                    "current":"pm10,pm2_5,carbon_monoxide,nitrogen_dioxide,ozone,uv_index",
                    "hourly":"pm10,pm2_5,uv_index",
                    "timezone":"auto"
                }
                self.sendj(request_json("https://air-quality-api.open-meteo.com/v1/air-quality?"+urllib.parse.urlencode(params))); return

            if p.path=="/api/history-weather":
                lat=q.get("lat",["34.7"])[0]; lng=q.get("lng",["135.5"])[0]
                date=q.get("date",["2020-01-01"])[0]
                params={
                    "latitude":lat,"longitude":lng,"start_date":date,"end_date":date,
                    "hourly":"temperature_2m,precipitation,weather_code,cloud_cover,wind_speed_10m",
                    "daily":"sunrise,sunset",
                    "timezone":"auto"
                }
                self.sendj(request_json("https://archive-api.open-meteo.com/v1/archive?"+urllib.parse.urlencode(params))); return

            if p.path=="/api/flights":
                tok=amadeus_token()
                params={
                    "originLocationCode":q.get("origin",["KIX"])[0].upper(),
                    "destinationLocationCode":q.get("destination",["BKK"])[0].upper(),
                    "departureDate":q.get("date",[""])[0],
                    "adults":q.get("adults",["1"])[0],"max":q.get("max",["8"])[0],"currencyCode":"JPY"
                }
                self.sendj(request_json("https://test.api.amadeus.com/v2/shopping/flight-offers?"+urllib.parse.urlencode(params),
                                        headers={"Authorization":f"Bearer {tok}"})); return

            if p.path=="/api/hotels":
                tok=amadeus_token(); city=q.get("city",["TYO"])[0].upper()
                self.sendj(request_json("https://test.api.amadeus.com/v1/reference-data/locations/hotels/by-city?"+
                                        urllib.parse.urlencode({"cityCode":city,"radius":"20","radiusUnit":"KM","hotelSource":"ALL"}),
                                        headers={"Authorization":f"Bearer {tok}"})); return

            super().do_GET()
        except Exception as e:
            self.sendj({"ok":False,"error":str(e)},400)

    def do_POST(self):
        p=urllib.parse.urlparse(self.path)
        try:
            d=self.readj()
            if p.path=="/api/config":
                for k in CONFIG:
                    if isinstance(d.get(k),str): CONFIG[k]=d[k].strip()
                AMADEUS_TOKEN.update({"access_token":"","expires_at":0})
                self.sendj({"ok":True,"configured":{k:bool(v) for k,v in CONFIG.items()}}); return

            if p.path=="/api/route":
                key=CONFIG["google_maps_key"]
                if not key: raise RuntimeError("Google Maps APIキーが未設定です。")
                mode=d.get("travelMode","DRIVE")
                body={
                    "origin":{"location":{"latLng":d["origin"]}},
                    "destination":{"location":{"latLng":d["destination"]}},
                    "travelMode":mode,
                    "computeAlternativeRoutes":True,
                    "languageCode":"ja","units":"METRIC"
                }
                if mode=="DRIVE":
                    body["routingPreference"]="TRAFFIC_AWARE_OPTIMAL"
                    body["departureTime"]=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time()+120))
                self.sendj(request_json("https://routes.googleapis.com/directions/v2:computeRoutes",method="POST",
                    headers={"X-Goog-Api-Key":key,"X-Goog-FieldMask":"routes.distanceMeters,routes.duration,routes.staticDuration,routes.polyline.encodedPolyline,routes.description,routes.travelAdvisory"},
                    body=body)); return

            if p.path=="/api/ai-itinerary":
                key=CONFIG["openai_key"]
                if not key: raise RuntimeError("OpenAI APIキーが未設定です。")
                prompt=str(d.get("prompt","")).strip()
                system=("あなたは旅行シミュレーター内のリアル旅行プランナー。日本語JSONのみ。"
                        "summary,days,budget_jpy,itinerary を返す。itinerary各要素は "
                        "day,start_time,end_time,city,country,activity,transport,estimated_cost_jpy,lat,lng,reservation_required,photo_tip を含む。")
                r=request_json("https://api.openai.com/v1/responses",method="POST",
                    headers={"Authorization":f"Bearer {key}"},
                    body={"model":"gpt-4.1-mini","instructions":system,"input":prompt,
                          "text":{"format":{"type":"json_object"}}},timeout=70)
                txt=""
                for item in r.get("output",[]):
                    for c in item.get("content",[]):
                        if c.get("type")=="output_text": txt+=c.get("text","")
                try: result=json.loads(txt)
                except: result={"raw":txt}
                self.sendj({"ok":True,"result":result}); return

            if p.path=="/api/npc-chat":
                key=CONFIG["openai_key"]
                if not key: raise RuntimeError("OpenAI APIキーが未設定です。")
                role=d.get("role","現地ガイド"); location=d.get("location","現在地"); message=d.get("message","")
                inst=(f"あなたは{location}にいる{role}です。旅行者に自然で短く返答してください。"
                      "必要なら現地文化や移動の注意を教えてください。日本語を基本に、現地語の一言も添えてください。")
                r=request_json("https://api.openai.com/v1/responses",method="POST",
                    headers={"Authorization":f"Bearer {key}"},
                    body={"model":"gpt-4.1-mini","instructions":inst,"input":message},timeout=45)
                txt=""
                for item in r.get("output",[]):
                    for c in item.get("content",[]):
                        if c.get("type")=="output_text": txt+=c.get("text","")
                self.sendj({"ok":True,"reply":txt}); return

            self.sendj({"ok":False,"error":"unknown endpoint"},404)
        except Exception as e:
            self.sendj({"ok":False,"error":str(e)},400)

def run():
    srv=ThreadingHTTPServer((HOST,PORT),Handler)
    url=f"http://{HOST}:{PORT}"
    print("="*70); print("WORLD TRIP SIMULATOR ULTRA REAL"); print("起動URL:",url); print("終了: Ctrl+C"); print("="*70)
    threading.Timer(1,lambda:webbrowser.open(url)).start()
    try: srv.serve_forever()
    except KeyboardInterrupt: pass
    finally: srv.server_close()

if __name__=="__main__": run()
