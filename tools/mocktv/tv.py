#!/usr/bin/env python3
"""Chromecast de mentira para testar o cartão da tela de bloqueio (só no runner e no PC).

CASTV2 com TLS em 127.0.0.1:8009 (exige CONNECT antes de responder e manda PING) e um controle
em http://127.0.0.1:8010: /reset?item=ID, /cair, /estado, /comandos.
"""
import json, os, socket, ssl, struct, subprocess, sys, tempfile, threading, time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse

NS = "urn:x-cast:com.google.cast."
trava = threading.RLock()
tv = {}


def reset(item="x"):
    with trava:
        tv.update(item=item, estado="PLAYING", pos=600.0, quando=time.time(), vol=0.5, mudo=False, comandos=0, cai=False)


def posicao():
    return tv["pos"] + (time.time() - tv["quando"] if tv["estado"] == "PLAYING" else 0)


def varint(n):
    b = b""
    while n > 127:
        b += bytes([n & 127 | 128]); n >>= 7
    return b + bytes([n])


def ler_varint(b, i):
    v = s = 0
    while True:
        x = b[i]; i += 1
        v |= (x & 127) << s; s += 7
        if x < 128:
            return v, i


def abrir(b):
    i, c = 0, {}
    while i < len(b):
        k, i = ler_varint(b, i)
        if k & 7 == 0:
            c[k >> 3], i = ler_varint(b, i)
        else:
            n, i = ler_varint(b, i)
            c[k >> 3] = b[i:i + n].decode(); i += n
    return c


def fechar(de, para, ns, corpo):
    m = b"\x08\x00"
    for campo, t in ((2, de), (3, para), (4, ns)):
        t = t.encode(); m += bytes([campo << 3 | 2]) + varint(len(t)) + t
    j = json.dumps(corpo).encode()
    m += b"\x28\x00\x32" + varint(len(j)) + j
    return struct.pack(">I", len(m)) + m


def geral(rid):
    apps = [] if tv["estado"] == "FECHADO" else [{
        "appId": "CC1AD845", "sessionId": "s1", "transportId": "web-9",
        "namespaces": [{"name": NS + "media"}], "statusText": "x" * 300}]
    return {"type": "RECEIVER_STATUS", "requestId": rid, "status": {
        "applications": apps, "volume": {"controlType": "attenuation", "level": tv["vol"], "muted": tv["mudo"]}}}


def midia(rid, completo=True):
    if tv["estado"] == "IDLE":
        return {"type": "MEDIA_STATUS", "requestId": rid, "status": []}
    m = {"mediaSessionId": 7, "playerState": tv["estado"], "currentTime": posicao(), "playbackRate": 1}
    if completo:  # as respostas aos comandos vêm sem "media", como na TV de verdade
        m["media"] = {"contentId": f"http://10.0.0.2:8096/Videos/{tv['item']}/stream.mp4?static=true", "duration": 7672.0}
    return {"type": "MEDIA_STATUS", "requestId": rid, "status": [m]}


def atender(s):
    buf, ligados = b"", set()
    try:
        s.sendall(fechar("receiver-0", "Tr@n$p0rt-0", NS + "tp.heartbeat", {"type": "PING"}))
        while True:
            while len(buf) >= 4 and len(buf) >= 4 + struct.unpack(">I", buf[:4])[0]:
                n = struct.unpack(">I", buf[:4])[0]
                m = abrir(buf[4:4 + n]); buf = buf[4 + n:]
                ns, para, eu, c = m[4], m[3], m[2], json.loads(m[6])
                with trava:
                    if tv["cai"]:
                        return s.close()
                    t, rid = c.get("type"), c.get("requestId", 0)
                    if ns.endswith("connection"):
                        ligados.add(para) if t == "CONNECT" else ligados.discard(para); continue
                    if ns.endswith("heartbeat"):
                        continue
                    if para not in ligados:
                        print("ERRO: falou sem CONNECT", para, c, flush=True); return s.close()
                    if ns.endswith("receiver"):
                        if t == "SET_VOLUME":
                            tv["comandos"] += 1
                            tv["vol"] = round(c["volume"].get("level", tv["vol"]), 4)
                            tv["mudo"] = c["volume"].get("muted", tv["mudo"])
                        r = geral(rid)
                    else:
                        if t != "GET_STATUS":
                            tv["comandos"] += 1
                            if c.get("mediaSessionId") != 7:
                                r = {"type": "INVALID_REQUEST", "requestId": rid}
                            p = posicao()
                            if t == "SEEK": p = float(c["currentTime"])
                            if t == "PLAY": tv["estado"] = "PLAYING"
                            if t == "PAUSE": tv["estado"] = "PAUSED"
                            if t == "STOP": tv["estado"] = "IDLE"
                            tv.update(pos=p, quando=time.time())
                        r = midia(rid, t == "GET_STATUS")
                    print(t, "->", tv["estado"], round(posicao(), 1), tv["vol"], flush=True)
                # um aviso para todos no meio do caminho, como a TV faz
                s.sendall(fechar("receiver-0", "*", NS + "receiver", geral(0)) + fechar(para, eu, ns, r))
            d = s.recv(65536)
            if not d:
                return
            buf += d
    except (OSError, ssl.SSLError):
        pass
    finally:
        s.close()


class Controle(BaseHTTPRequestHandler):
    def do_GET(self):
        u = urlparse(self.path); q = parse_qs(u.query)
        with trava:
            if u.path == "/reset": reset(q.get("item", ["x"])[0])
            if u.path == "/cair": tv["cai"] = True
            r = str(tv["comandos"]) if u.path == "/comandos" else tv["estado"]
        self.send_response(200); self.end_headers(); self.wfile.write(r.encode())

    def log_message(self, *a):
        pass


def main():
    reset()
    d = tempfile.mkdtemp()
    crt, key = os.path.join(d, "c.pem"), os.path.join(d, "k.pem")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", crt,
                    "-days", "2", "-subj", "/CN=tv-de-mentira"], check=True, stderr=subprocess.DEVNULL,
                   env={**os.environ, "MSYS_NO_PATHCONV": "1"})
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(crt, key)
    threading.Thread(target=HTTPServer(("127.0.0.1", 8010), Controle).serve_forever, daemon=True).start()
    l = socket.socket(); l.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    l.bind(("127.0.0.1", 8009)); l.listen(8)
    print("TV de mentira em 127.0.0.1:8009", flush=True)

    def um(c):
        try:
            atender(ctx.wrap_socket(c, server_side=True))
        except (OSError, ssl.SSLError):
            c.close()
    while True:
        c, _ = l.accept()
        threading.Thread(target=um, args=(c,), daemon=True).start()


if __name__ == "__main__":
    main()
