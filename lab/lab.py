import json, os, shutil, subprocess, sys, time, urllib.request

JAR = sys.argv[1]
CONFIGS = {  # label -> extra classpath entry in front of the Suwayomi jar
    "A-vanilla": None,
    "B-zstd-stub": "stubs-zstd.jar",
    "C-zstd+brotli-stubs": "stubs-both.jar",
}
PKGS = {
    "MangaDex": "eu.kanade.tachiyomi.extension.all.mangadex",
    "Azora": "eu.kanade.tachiyomi.extension.ar.azora",
    "Dilar": "eu.kanade.tachiyomi.extension.ar.dilar",
    "3asq": "eu.kanade.tachiyomi.extension.ar.manga3asq",
    "Goon Scans": "eu.kanade.tachiyomi.extension.ar.goonscans",
    "Manga Starz": "eu.kanade.tachiyomi.extension.ar.mangastarz",
    "ArabManhwa": "eu.kanade.tachiyomi.extension.ar.arabmanhwa",
    "Arabtaku": "eu.kanade.tachiyomi.extension.ar.arabtaku",
}
STORE = "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb"

def gql(q, timeout=300):
    req = urllib.request.Request("http://127.0.0.1:4567/api/graphql", data=json.dumps({"query": q}).encode(),
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except Exception as e:
        return {"errors": [{"message": "client: %s" % e}]}

def err(j):
    e = (j.get("errors") or [{}])[0].get("message")
    return e.replace("\n", " ")[:110] if e else None

def run(label, stub):
    root = "/tmp/lab-" + label
    shutil.rmtree(root, ignore_errors=True); os.makedirs(root)
    P = "-Dsuwayomi.tachidesk.config.server."
    cp = (stub + ":" if stub else "") + JAR
    cmd = ["java", "-Xmx1g", "-Djava.awt.headless=true", P + "rootDir=" + root, P + "systemTrayEnabled=false",
           P + "initialOpenInBrowserEnabled=false", P + "webUIEnabled=false", P + "kcefEnabled=false",
           P + "flareSolverrEnabled=false", P + "ip=127.0.0.1", P + "port=4567", P + "globalUpdateInterval=0",
           P + "backupInterval=0", P + "webUIUpdateCheckInterval=0", "-cp", cp, "suwayomi.tachidesk.MainKt"]
    log = open("/tmp/lab-%s.log" % label, "w")
    proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
    rows = []
    try:
        up = False
        for _ in range(60):
            time.sleep(3)
            try:
                urllib.request.urlopen("http://127.0.0.1:4567/api/v1/settings/about", timeout=3); up = True; break
            except Exception:
                pass
        if not up:
            return ["server did not start"]
        e = err(gql('mutation { addExtensionStore(input:{indexUrl:"%s"}) { extensionStore { name } } }' % STORE))
        if e: rows.append("addStore: " + e)
        e = err(gql("mutation { fetchExtensions(input:{}) { extensions { pkgName } } }"))
        if e: rows.append("fetchExtensions: " + e)
        status = {}
        for name, pkg in PKGS.items():
            e = err(gql('mutation { updateExtension(input:{id:"%s", patch:{install:true}}) { extension { pkgName } } }' % pkg))
            status[name] = e
        srcs = gql("{ sources { nodes { id name lang iconUrl } } }").get("data", {}).get("sources", {}).get("nodes", [])
        for name, pkg in PKGS.items():
            if status[name]:
                rows.append("| %s | install failed: %s |" % (name, status[name])); continue
            mine = [s for s in srcs if s["iconUrl"].endswith(pkg) and s["lang"] in ("ar", "all", "en")][:1]
            if not mine:
                rows.append("| %s | installed, no ar/en/all source |" % name); continue
            j = gql('mutation { fetchSourceManga(input:{source:"%s", type:POPULAR, page:1}) { mangas { title } } }' % mine[0]["id"])
            e = err(j)
            if e: rows.append("| %s | ERROR: %s |" % (name, e))
            else:
                ms = j["data"]["fetchSourceManga"]["mangas"]
                rows.append("| %s | %d results%s |" % (name, len(ms), (" e.g. " + ms[0]["title"][:40]) if ms else " (EMPTY)"))
    finally:
        proc.terminate()
        try: proc.wait(20)
        except Exception: proc.kill()
    return rows

out = ["# Suwayomi lab (Linux, desktop JVM, GitHub datacenter IP)", ""]
for label, stub in CONFIGS.items():
    out.append("## " + label)
    out.append("| source | popular page 1 |")
    out.append("|---|---|")
    out.extend(run(label, stub))
    out.append("")
open("body.txt", "w").write("\n".join(out))
print("\n".join(out))
