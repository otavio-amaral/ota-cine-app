#!/usr/bin/env python3
"""Fotografa o app OTA Cine no simulador do iPhone (roda no runner macOS do GitHub).

    python3 tools/screenshots/shoot.py boot  [--device "iPhone 16 Pro"]
    python3 tools/screenshots/shoot.py shoot --udid UDID --app path/OTACine.app \
        --server http://127.0.0.1:8099/jf --out shots [--only 02-home,11-player]

`boot` escolhe (ou cria) um iPhone Pro, liga, fixa a barra de status em 9:41 e
imprime o UDID (também grava SIM_UDID em $GITHUB_ENV e udid em $GITHUB_OUTPUT).
`shoot` instala o app e, para cada tela de screens.json, abre o app com os
argumentos de CONTRACT.md, espera e tira a foto. Só usa a biblioteca padrão.
"""
import argparse
import json
import os
import re
import struct
import subprocess
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
BUNDLE = "br.ota.cine"
PROCESS = "OTACine"


def log(msg):
    print(msg, flush=True)


def run(cmd, check=True, quiet=False):
    if not quiet:
        log("+ " + " ".join(cmd))
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if check and p.returncode != 0:
        sys.stderr.write(p.stdout + p.stderr)
        raise SystemExit(f"falhou ({p.returncode}): {' '.join(cmd)}")
    return p


def simctl_json(*args):
    return json.loads(run(["xcrun", "simctl", "list", *args, "-j"], quiet=True).stdout)


def ver_tuple(s):
    """'com.apple.CoreSimulator.SimRuntime.iOS-18-2' ou '18.2' -> (18, 2, 0)."""
    m = re.search(r"(\d+)[-.](\d+)(?:[-.](\d+))?", s or "")
    return tuple(int(x or 0) for x in m.groups()) if m else (0, 0, 0)


def model_rank(name, wanted):
    """Quanto maior, melhor. -1 = não serve."""
    if wanted:
        return 1 if name == wanted else -1
    m = re.fullmatch(r"iPhone (\d+) Pro", name)  # Pro, não Pro Max
    return int(m.group(1)) if m else -1


# ---------------------------------------------------------------- boot
def pick_device(wanted):
    data = simctl_json("devices", "available")
    best = None
    for rt, devs in data.get("devices", {}).items():
        if ".iOS-" not in rt:
            continue
        for d in devs:
            rank = model_rank(d.get("name", ""), wanted)
            if rank < 0 or not d.get("isAvailable", True):
                continue
            key = (ver_tuple(rt), rank)
            if best is None or key > best[0]:
                best = (key, d["udid"], d["name"], rt)
    if best:
        log(f"simulador existente: {best[2]} ({best[3]}) {best[1]}")
        return best[1], best[2]

    # nenhum serve: cria um no runtime iOS mais novo
    runtimes = [r for r in simctl_json("runtimes", "available").get("runtimes", [])
                if r.get("platform", "iOS") == "iOS" and ".iOS-" in r.get("identifier", "")]
    if not runtimes:
        raise SystemExit("nenhum runtime iOS instalado no runner")
    rt = max(runtimes, key=lambda r: ver_tuple(r.get("version") or r["identifier"]))
    types = rt.get("supportedDeviceTypes") or simctl_json("devicetypes").get("devicetypes", [])
    cands = [(model_rank(t["name"], wanted), t) for t in types]
    cands = [c for c in cands if c[0] >= 0]
    if not cands:
        raise SystemExit(f"nenhum modelo '{wanted or 'iPhone N Pro'}' para {rt['identifier']}")
    dtype = max(cands, key=lambda c: c[0])[1]
    name = "OTA " + dtype["name"]
    udid = run(["xcrun", "simctl", "create", name, dtype["identifier"], rt["identifier"]]).stdout.strip()
    log(f"simulador criado: {name} ({rt['identifier']}) {udid}")
    return udid, dtype["name"]


def status_bar(udid):
    run(["xcrun", "simctl", "status_bar", udid, "override",
         "--time", "9:41",
         "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
         "--cellularMode", "active", "--cellularBars", "4", "--operatorName", "",
         "--batteryState", "charged", "--batteryLevel", "100"], check=False)


def cmd_boot(a):
    udid, name = pick_device(a.device)
    run(["xcrun", "simctl", "boot", udid], check=False)  # já ligado = erro inofensivo
    run(["xcrun", "simctl", "bootstatus", udid, "-b"])
    run(["xcrun", "simctl", "ui", udid, "appearance", "dark"], check=False)
    time.sleep(3)  # a barra de status ignora override logo após o boot
    status_bar(udid)
    for var, line in (("GITHUB_ENV", f"SIM_UDID={udid}\nSIM_NAME={name}\n"),
                      ("GITHUB_OUTPUT", f"udid={udid}\nname={name}\n")):
        if os.environ.get(var):
            with open(os.environ[var], "a", encoding="utf-8") as f:
                f.write(line)
    print(udid)


# ---------------------------------------------------------------- dados do mock
HDR = 'MediaBrowser Client="OTA Cine Shots", Device="CI", DeviceId="ota-shots", Version="1.0.0"'


def mock_login(server, user, password):
    """-> (cabeçalho Authorization com token, userId)."""
    req = urllib.request.Request(
        server + "/Users/AuthenticateByName",
        data=json.dumps({"Username": user, "Pw": password}).encode(),
        headers={"Authorization": HDR, "Content-Type": "application/json"}, method="POST")
    auth = json.load(urllib.request.urlopen(req, timeout=10))
    return HDR + f', Token="{auth["AccessToken"]}"', auth["User"]["Id"]


def mock_prepare(server, user, password, screen, ids):
    """Estado do mock antes de uma tela: "reset": true chama POST /mock/reset (fora de /jf);
    "seed": [[método, caminho], ...] chama a API do Jellyfin (com ?userId= e token), por
    exemplo ["POST", "/UserPlayedItems/{esperanca}"] = marcar como visto agora."""
    root = server[:-3] if server.endswith("/jf") else server
    try:
        if screen.get("reset"):
            urllib.request.urlopen(urllib.request.Request(root + "/mock/reset", data=b"", method="POST"), timeout=10)
            log("mock: reset")
        seed = screen.get("seed") or []
        if seed:
            auth, uid = mock_login(server, user, password)
            for method, path in seed:
                path = path.format(**ids)
                url = server + path + ("&" if "?" in path else "?") + "userId=" + uid
                req = urllib.request.Request(url, data=b"" if method != "GET" else None, method=method,
                                             headers={"Authorization": auth, "Content-Type": "application/json"})
                with urllib.request.urlopen(req, timeout=10) as r:
                    log(f"mock: {method} {path} -> {r.status}")
    except Exception as e:
        log(f"::warning::não consegui preparar o mock para {screen['name']}: {e}")


def resolve_ids(server, user, password):
    ids = json.load(open(os.path.join(HERE, "ids.json"), encoding="utf-8"))
    ids = {k: v for k, v in ids.items() if not k.startswith("_")}
    resume = None
    try:
        auth, uid = mock_login(server, user, password)
        # filmes, séries e episódios (os ids da série "Sinal Fraco" também estão em ids.json)
        q = (f"/Items?userId={uid}&IncludeItemTypes=Movie,Series,Season,Episode&Recursive=true&SortBy=DateCreated"
             "&SortOrder=Descending&Fields=RunTimeTicks,MediaSources&EnableUserData=true")
        req = urllib.request.Request(server + q, headers={"Authorization": auth})
        items = json.load(urllib.request.urlopen(req, timeout=10)).get("Items", [])
        have = {i["Id"] for i in items}
        for k, v in ids.items():
            if v not in have:
                log(f"::warning::id de '{k}' ({v}) não está em /Items do mock")
        # o Azkaban já tem tela própria (04-detail-azkaban) e também tem "continuar" no mock;
        # sem excluí-lo, 05-detail-resume sairia igual à 04
        res = [i for i in items if i.get("Type", "Movie") == "Movie"
               and (i.get("UserData") or {}).get("PlaybackPositionTicks", 0) > 0
               and not (i.get("UserData") or {}).get("Played") and i["Id"] != ids.get("azkaban")]
        res.sort(key=lambda i: (i.get("UserData") or {}).get("LastPlayedDate") or "", reverse=True)
        if res:
            resume = res[0]["Id"]
            log(f"filme com 'continuar': {res[0].get('Name')} ({resume})")
    except Exception as e:  # o mock pode não estar completo; segue com ids.json
        log(f"::warning::não consegui ler o catálogo do mock: {e}")
    ids["resume"] = resume or ids.get("camara", "")
    return ids


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def app_running(udid):
    p = run(["xcrun", "simctl", "spawn", udid, "launchctl", "list"], check=False, quiet=True)
    return f"UIKitApplication:{BUNDLE}" in p.stdout


# ---------------------------------------------------------------- shoot
def lock_screen(udid):
    """Bloqueia o simulador e acende a tela de novo (⌘L duas vezes no app Simulator). Se o
    runner não deixar mandar teclas, a foto sai do app mesmo."""
    run(["open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", udid], check=False)
    time.sleep(8)
    for _ in range(2):
        p = run(["osascript", "-e", 'tell application "Simulator" to activate', "-e", "delay 1", "-e",
                 'tell application "System Events" to keystroke "l" using command down'], check=False)
        if p.returncode != 0:
            log(f"não deu para bloquear: {(p.stderr or '').strip()}")
        time.sleep(3)


def cmd_shoot(a):
    os.makedirs(os.path.join(a.out, "logs"), exist_ok=True)
    screens = json.load(open(os.path.join(HERE, "screens.json"), encoding="utf-8"))["screens"]
    only = [s.strip() for s in (a.only or "").split(",") if s.strip()]
    if only:
        screens = [s for s in screens if any(o in s["name"] for o in only)]
    ids = resolve_ids(a.server, a.user, a.password)

    run(["xcrun", "simctl", "install", a.udid, a.app])
    status_bar(a.udid)

    base = ["-OTADemoServer", a.server, "-OTADemoUser", a.user, "-OTADemoPassword", a.password]

    def launch(extra, tag):
        run(["xcrun", "simctl", "terminate", a.udid, BUNDLE], check=False, quiet=True)
        return run(["xcrun", "simctl", "launch", "--terminate-running-process",
                    f"--stdout={os.path.abspath(os.path.join(a.out, 'logs', tag + '.out'))}",
                    f"--stderr={os.path.abspath(os.path.join(a.out, 'logs', tag + '.err'))}",
                    a.udid, BUNDLE, *base, *extra], check=False)

    # aquecimento: o primeiro arranque depois de instalar é bem mais lento
    launch(["-OTADemoRoute", "home"], "00-warmup")
    time.sleep(12 * a.delay_scale)

    # Chromecast de mentira para as telas do cartão da TV ("tv": true)
    tv = None
    if any(s.get("tv") for s in screens):
        tv = subprocess.Popen([sys.executable, "-u", os.path.join(HERE, "..", "mocktv", "tv.py")],
                              stdout=open(os.path.join(a.out, "logs", "tv.log"), "w"), stderr=subprocess.STDOUT)
        time.sleep(3)

    manifest, bad = [], 0
    for s in screens:
        route = s["route"].format(**ids)
        orient = s.get("orientation", "portrait")
        extra = ["-OTADemoRoute", route, "-OTADemoOrientation", orient, *s.get("args", [])]
        log(f"\n== {s['name']}  route={route}  {orient}")
        if s.get("reset") or s.get("seed"):
            mock_prepare(a.server, a.user, a.password, s, ids)
        p = launch(extra, s["name"])
        entry = {"name": s["name"], "route": route, "orientation": orient,
                 "args": base + extra, "file": None, "status": "ok"}
        if s.get("reset") or s.get("seed"):
            entry["mock"] = {"reset": bool(s.get("reset")),
                             "seed": [[m, q.format(**ids)] for m, q in s.get("seed") or []]}
        if p.returncode != 0:
            entry["status"] = "launch-failed"
            log(f"::error::não abriu {s['name']}: {p.stderr.strip()}")
        time.sleep(s.get("delay", 7) * a.delay_scale)
        if entry["status"] == "ok" and not app_running(a.udid):
            entry["status"] = "crashed"
            log(f"::error::o app fechou sozinho em {s['name']}")
        if s.get("lock"):
            lock_screen(a.udid)
        if s.get("expect"):
            out = open(os.path.join(a.out, "logs", s["name"] + ".out"), encoding="utf-8", errors="replace").read()
            for line in out.splitlines():
                if line.startswith("CARTAO"):
                    log(line)
            if s["expect"] not in out:
                entry["status"] = "unexpected"
                log(f"::error::{s['name']}: faltou \"{s['expect']}\" no log do app")
        png = os.path.join(a.out, s["name"] + ".png")
        shot = run(["xcrun", "simctl", "io", a.udid, "screenshot", "--type=png", png], check=False)
        if shot.returncode == 0 and os.path.exists(png):
            entry["file"] = os.path.basename(png)
            w, h = png_size(png)
            if orient == "landscape" and h > w:
                # o framebuffer veio em pé: guarda o cru e gira 90° anti-horário
                # (landscapeRight = botão de início à direita; ver CONTRACT.md)
                raw = os.path.join(a.out, s["name"] + ".raw.png")
                os.replace(png, raw)
                run(["sips", "-r", "270", raw, "--out", png], check=False)
                entry["raw"] = os.path.basename(raw)
                w, h = png_size(png) if os.path.exists(png) else (w, h)
            entry["size"] = [w, h]
        else:
            entry["status"] = "no-screenshot"
        if entry["status"] != "ok":
            bad += 1
        manifest.append(entry)

    if tv:
        tv.terminate()
    run(["xcrun", "simctl", "terminate", a.udid, BUNDLE], check=False, quiet=True)
    port = next((m["size"] for m in manifest if m.get("size") and m["orientation"] == "portrait"), None)
    device = {"udid": a.udid, "name": os.environ.get("SIM_NAME", ""),
              "pixels": port, "points": [round(port[0] / 3), round(port[1] / 3)] if port else None,
              "scale": 3, "ids": ids}
    json.dump({"device": device, "screens": manifest},
              open(os.path.join(a.out, "index.json"), "w", encoding="utf-8"), indent=2, ensure_ascii=False)

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"### Capturas ({device['name']}, {device['points']} pt)\n\n| tela | rota | status |\n|---|---|---|\n")
            for m in manifest:
                f.write(f"| {m['name']} | `{m['route']}` {m['orientation']} | {m['status']} |\n")
    log(f"\n{len(manifest) - bad}/{len(manifest)} telas ok")
    if bad:
        raise SystemExit(1)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("boot")
    b.add_argument("--device", default="", help='ex. "iPhone 16 Pro"; vazio = iPhone N Pro mais novo')
    s = sub.add_parser("shoot")
    s.add_argument("--udid", required=True)
    s.add_argument("--app", required=True)
    s.add_argument("--server", required=True, help="base com /jf, sem barra no fim")
    s.add_argument("--out", default="shots")
    s.add_argument("--only", default="")
    s.add_argument("--user", default="demo")
    s.add_argument("--password", default="demo")
    s.add_argument("--delay-scale", type=float, default=float(os.environ.get("DELAY_SCALE", "1")))
    a = ap.parse_args()
    a.server = getattr(a, "server", "").rstrip("/") if a.cmd == "shoot" else ""
    (cmd_boot if a.cmd == "boot" else cmd_shoot)(a)


if __name__ == "__main__":
    main()
