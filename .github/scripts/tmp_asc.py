import json,sys,time,urllib.error,urllib.request,jwt
K,I,P=sys.argv[1:4]; now=int(time.time())
T=jwt.encode({"iss":I,"iat":now,"exp":now+900,"aud":"appstoreconnect-v1"},open(P).read(),algorithm="ES256",headers={"kid":K,"typ":"JWT"})
def call(m,p):
    r=urllib.request.Request("https://api.appstoreconnect.apple.com"+p,method=m,headers={"Authorization":"Bearer "+T})
    try:
        with urllib.request.urlopen(r) as x:
            b=x.read(); return json.loads(b) if b else {}
    except urllib.error.HTTPError as e:
        print("x",m,p.split("?")[0],e.code,e.read().decode()[:600]); return None
A=[a for a in call("GET","/v1/apps?filter[bundleId]=com.jmmorgado.starlight")["data"] if a["attributes"]["bundleId"]=="com.jmmorgado.starlight"][0]["id"]
def iaps(): return [(p["id"],p["attributes"]["productId"],p["attributes"]["state"]) for p in call("GET",f"/v1/apps/{A}/inAppPurchasesV2?limit=200")["data"]]
print("purchases before",iaps())
for i,pid,st in iaps():
    if pid=="com.jmmorgado.starlight.pro" and st in("MISSING_METADATA","READY_TO_SUBMIT"):
        print("delete",pid, "ok" if call("DELETE",f"/v2/inAppPurchases/{i}") is not None else "failed")
print("purchases after",iaps())
app=call("GET",f"/v1/apps/{A}")["data"]["attributes"]; print("contentRights",app.get("contentRightsDeclaration"))
av=call("GET",f"/v1/apps/{A}/appAvailabilityV2"); print("availability set",bool(av and av.get("data")))
for v in call("GET",f"/v1/apps/{A}/appStoreVersions?limit=10")["data"]:
    a=v["attributes"]; d=call("GET",f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail"); d=(d or {}).get("data"); d=d["attributes"] if d else {}
    print(a["platform"],a["versionString"],a.get("appVersionState"),"release",a.get("releaseType"),"review info filled:",{k:bool(x) for k,x in d.items()})
