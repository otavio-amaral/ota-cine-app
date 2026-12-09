#!/usr/bin/env python3
"""Teste do SyncPlay do mock (stdlib). Uso: python tools/mockjf/syncplay_test.py [http://127.0.0.1:8099]
Dois (e as vezes tres) clientes falsos, cada um com o seu login, a sua WebSocket (/jf/socket) e os pedidos REST
(/jf/SyncPlay/*), passam por New/Join/SetNewQueue/Ready/Unpause/Pause/Seek/Buffering/Leave e conferem as mensagens
contra spec/syncplay-notas.md. Sai com codigo 1 se algo falhar."""
import base64
import hashlib
import json
import os
import re
import socket
import struct
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone
from urllib.parse import urlsplit

BASE = (sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8099').rstrip('/')
TICKS = 10_000_000
ZEROS = '0' * 32
WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
ISO7 = re.compile(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{7}Z$')
fails = []


def check(name, cond, info=''):
    print(('OK   ' if cond else 'FAIL ') + name + (f'  [{info}]' if info not in ('', None) else ''), flush=True)
    if not cond:
        fails.append(name)
    return cond


def parse_iso(s):
    m = re.match(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?Z$', s or '')
    if not m:
        return None
    t = datetime(*map(int, m.groups()[:6]), tzinfo=timezone.utc).timestamp()
    return t + (int(m.group(7)[:7].ljust(7, '0')) / 1e7 if m.group(7) else 0)


def server_now():
    return datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.%f') + '0Z'


class Client:
    def __init__(self, name, device):
        self.name, self.device = name, device
        self.auth = f'MediaBrowser Client="SyncTest", Device="{device}", DeviceId="{device}-id", Version="1.0.0"'
        s, b = self.http('POST', '/jf/Users/AuthenticateByName', {'Username': name, 'Pw': 'x'}, token=False)
        d = json.loads(b) if s == 200 else {}
        self.token = d.get('AccessToken')
        self.user = d.get('User') or {}
        self.uid = self.user.get('Id')
        self.ws = None

    def http(self, method, path, body=None, token=True):
        h = {'Authorization': self.auth + (f', Token="{self.token}"' if token else '')}
        data = None
        if body is not None:
            data = json.dumps(body).encode()
            h['Content-Type'] = 'application/json'
        r = urllib.request.Request(BASE + path, data=data, method=method, headers=h)
        try:
            with urllib.request.urlopen(r, timeout=10) as res:
                return res.status, res.read()
        except urllib.error.HTTPError as e:
            return e.code, e.read()

    def sp(self, op, body=None):
        return self.http('POST', '/jf/SyncPlay/' + op, body if body is not None else {})[0]


class WS:
    """Cliente WebSocket minimo (RFC 6455): handshake, frames mascarados, ping/close, fila de mensagens."""

    def __init__(self, path, headers=None):
        u = urlsplit(BASE)
        self.sock = socket.create_connection((u.hostname, u.port or 80), timeout=10)
        key = base64.b64encode(os.urandom(16)).decode()
        extra = ''.join(f'{k}: {v}\r\n' for k, v in (headers or {}).items())
        self.sock.sendall((f'GET {path} HTTP/1.1\r\nHost: {u.hostname}:{u.port}\r\nUpgrade: websocket\r\n'
                           f'Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n{extra}\r\n').encode())
        buf = b''
        while b'\r\n\r\n' not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                break
            buf += chunk
        head, _, self.buf = buf.partition(b'\r\n\r\n')
        lines = head.decode('latin-1').split('\r\n')
        self.status = int(lines[0].split()[1]) if lines and len(lines[0].split()) > 1 else 0
        hdrs = {l.split(':', 1)[0].strip().lower(): l.split(':', 1)[1].strip() for l in lines[1:] if ':' in l}
        want = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
        self.accept_ok = hdrs.get('sec-websocket-accept') == want
        self.msgs, self.cursor, self.closed, self.pongs = [], 0, False, []
        self.cv = threading.Condition()
        self.lock = threading.Lock()
        if self.status == 101:
            self.sock.settimeout(None)
            threading.Thread(target=self._reader, daemon=True).start()

    def _recv(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ConnectionError('fechado')
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def _reader(self):
        try:
            while True:
                h = self._recv(2)
                op, n = h[0] & 0x0F, h[1] & 0x7F
                if h[1] & 0x80:
                    raise ValueError('servidor nao pode mascarar')
                if n == 126:
                    n = struct.unpack('!H', self._recv(2))[0]
                elif n == 127:
                    n = struct.unpack('!Q', self._recv(8))[0]
                data = self._recv(n)
                if op == 1:
                    with self.cv:
                        self.msgs.append(json.loads(data.decode('utf-8')))
                        self.cv.notify_all()
                elif op == 10:
                    self.pongs.append(data)
                elif op == 8:
                    break
        except (OSError, ValueError, ConnectionError):
            pass
        with self.cv:
            self.closed = True
            self.cv.notify_all()

    def _frame(self, op, payload):
        mask = os.urandom(4)
        n = len(payload)
        hdr = bytearray([0x80 | op])
        if n < 126:
            hdr.append(0x80 | n)
        elif n < 65536:
            hdr.append(0x80 | 126)
            hdr += struct.pack('!H', n)
        else:
            hdr.append(0x80 | 127)
            hdr += struct.pack('!Q', n)
        body = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        with self.lock:
            self.sock.sendall(bytes(hdr) + mask + body)

    def send(self, obj):
        self._frame(1, json.dumps(obj).encode())

    def ping(self, data=b'oi'):
        self._frame(9, data)

    def close(self):
        try:
            self._frame(8, struct.pack('!H', 1000))
        except OSError:
            pass
        time.sleep(0.2)
        try:
            self.sock.close()
        except OSError:
            pass

    def expect(self, pred, timeout=4.0):
        """Primeira mensagem nova (a partir do cursor) que satisfaz pred; avanca o cursor ate ela."""
        end = time.time() + timeout
        with self.cv:
            while True:
                for i in range(self.cursor, len(self.msgs)):
                    if pred(self.msgs[i]):
                        self.cursor = i + 1
                        return self.msgs[i]
                left = end - time.time()
                if left <= 0 or self.closed:
                    return None
                self.cv.wait(left)

    def new(self, settle=0.4):
        """Todas as mensagens novas depois de esperar settle s (e avanca o cursor)."""
        time.sleep(settle)
        with self.cv:
            out = self.msgs[self.cursor:]
            self.cursor = len(self.msgs)
            return out


def cmd(c):
    return lambda m: m.get('MessageType') == 'SyncPlayCommand' and m['Data'].get('Command') == c


def upd(t):
    return lambda m: m.get('MessageType') == 'SyncPlayGroupUpdate' and m['Data'].get('Type') == t


def state(st, reason=None):
    return lambda m: upd('StateUpdate')(m) and m['Data']['Data'].get('State') == st and \
        (reason is None or m['Data']['Data'].get('Reason') == reason)


def kinds(msgs):
    out = []
    for m in msgs:
        if m.get('MessageType') == 'SyncPlayCommand':
            out.append('Cmd:' + m['Data']['Command'])
        elif m.get('MessageType') == 'SyncPlayGroupUpdate':
            d = m['Data']
            out.append(d['Type'] + (':' + d['Data']['State'] if d['Type'] == 'StateUpdate' else ''))
        else:
            out.append(m.get('MessageType'))
    return out


def cmd_ok(m, gid, pid):
    d = (m or {}).get('Data') or {}
    return (m is not None and set(d) == {'GroupId', 'PlaylistItemId', 'When', 'PositionTicks', 'Command', 'EmittedAt'}
            and d['GroupId'] == gid and d['PlaylistItemId'] == pid and ISO7.match(d['When'] or '')
            and ISO7.match(d['EmittedAt'] or '') and isinstance(d['PositionTicks'], int) and bool(m.get('MessageId')))


def same_cmd(a, b):
    return a and b and all(a['Data'][k] == b['Data'][k] for k in ('When', 'PositionTicks', 'Command', 'PlaylistItemId', 'GroupId'))


def main():
    print(f'SyncPlay do mock em {BASE}\n')
    # ------------------------------------------------ usuarios
    A, B = Client('ota', 'iPhone-ota'), Client('Vi', 'Safari-vi')
    check('logins: tokens e ids diferentes', A.token and B.token and A.token != B.token and A.uid != B.uid and
          re.fullmatch(r'[0-9a-f]{32}', A.uid or '') is not None, f'{A.uid} / {B.uid}')
    A2 = Client('ota', 'iPad-ota')
    check('mesmo nome de novo: token novo, mesmo User.Id', A2.token != A.token and A2.uid == A.uid)
    pa, pb = A.user.get('Policy', {}), B.user.get('Policy', {})
    check('Policy: ota admin, Vi nao; SyncPlayAccess CreateAndJoinGroups',
          pa.get('IsAdministrator') is True and pb.get('IsAdministrator') is False and
          pa.get('SyncPlayAccess') == pb.get('SyncPlayAccess') == 'CreateAndJoinGroups')
    s, b = A.http('GET', '/jf/Users/Me')
    me_a = json.loads(b) if s == 200 else {}
    s, b = B.http('GET', '/jf/Users/Me')
    me_b = json.loads(b) if s == 200 else {}
    check('/Users/Me por token', me_a.get('Id') == A.uid and me_a.get('Name') == 'ota' and me_b.get('Id') == B.uid and me_b.get('Name') == 'Vi')
    s, b = A.http('GET', '/jf/Users/Public', token=False)
    names = [u['Name'] for u in json.loads(b)] if s == 200 else []
    check('/Users/Public lista ota e Vi', 'ota' in names and 'Vi' in names, names)

    s, b = A.http('GET', '/jf/GetUtcTime', token=False)
    t = json.loads(b) if s == 200 else {}
    t1, t2 = parse_iso(t.get('RequestReceptionTime')), parse_iso(t.get('ResponseTransmissionTime'))
    check('GetUtcTime: 7 casas, Z, t1 <= t2, perto do relogio local',
          ISO7.match(t.get('RequestReceptionTime') or '') and ISO7.match(t.get('ResponseTransmissionTime') or '') and
          t1 is not None and t2 is not None and t1 <= t2 and abs(t2 - time.time()) < 2, t)

    s, b = A.http('GET', '/jf/Items?IncludeItemTypes=Movie&Fields=RunTimeTicks,ProviderIds,Chapters')
    items = json.loads(b)['Items'] if s == 200 else []
    az = next((i for i in items if 'Azkaban' in i['Name']), {})
    lll = next((i for i in items if 'La La Land' in i['Name']), {})
    check('fixtures: ProviderIds.Tmdb em todos e Chapters no Azkaban',
          items and all((i.get('ProviderIds') or {}).get('Tmdb') for i in items) and len(az.get('Chapters') or []) >= 5,
          f"Azkaban tmdb {az.get('ProviderIds')}, {len(az.get('Chapters') or [])} capitulos")
    rt = az.get('RunTimeTicks') or 0

    # ------------------------------------------------ WebSocket
    wa = WS(f'/jf/socket?ApiKey={A.token}&deviceId=iPhone-ota-id')
    wb = WS(f'/jf/socket?api_key={B.token}&deviceId=Safari-vi-id')
    check('WS: 101 + Sec-WebSocket-Accept certo (ApiKey e api_key)', wa.status == wb.status == 101 and wa.accept_ok and wb.accept_ok,
          f'{wa.status} {wb.status}')
    fk = wa.expect(lambda m: m.get('MessageType') == 'ForceKeepAlive')
    check('WS: ForceKeepAlive Data=60 com MessageId', fk is not None and fk.get('Data') == 60 and fk.get('MessageId'), fk)
    wb.expect(lambda m: m.get('MessageType') == 'ForceKeepAlive')
    wa.send({'MessageType': 'KeepAlive'})
    ka = wa.expect(lambda m: m.get('MessageType') == 'KeepAlive')
    check('WS: KeepAlive -> KeepAlive', ka is not None)
    wa.ping(b'abc')
    time.sleep(0.3)
    check('WS: ping -> pong com o mesmo conteudo', wa.pongs[:1] == [b'abc'], wa.pongs)
    bad = WS('/jf/socket')
    check('WS sem token -> 401', bad.status == 401, bad.status)
    try:
        bad.sock.close()
    except OSError:
        pass

    # ------------------------------------------------ New / Join
    s, b = A.http('GET', '/jf/SyncPlay/List')
    before = {g['GroupId'] for g in json.loads(b)} if s == 200 else set()
    s, b = A.http('POST', '/jf/SyncPlay/New', {'GroupName': 'ota e Vi · Azkaban'})
    info = json.loads(b) if s == 200 and b else {}
    gid = info.get('GroupId', '')
    check('New -> 200 GroupInfoDto', s == 200 and re.fullmatch(r'[0-9a-f]{32}', gid) and info.get('State') == 'Idle' and
          info.get('Participants') == ['ota'] and ISO7.match(info.get('LastUpdatedAt') or ''), info)
    gj = wa.expect(upd('GroupJoined'))
    check('A: GroupJoined', gj and gj['Data']['GroupId'] == gid and gj['Data']['Data']['GroupName'] == 'ota e Vi · Azkaban'
          and gj['Data']['Data']['Participants'] == ['ota'], gj)
    st = wa.expect(cmd('Stop'))
    check('A: Stop com PlaylistItemId zerado (Idle)', st and st['Data']['PlaylistItemId'] == ZEROS and st['Data']['GroupId'] == gid, st)

    s, b = B.http('GET', '/jf/SyncPlay/List')
    lst = json.loads(b) if s == 200 else []
    check('List mostra o grupo novo', any(g['GroupId'] == gid for g in lst) and not any(g['GroupId'] in before for g in lst if g['GroupId'] == gid))
    s, b = B.http('GET', f'/jf/SyncPlay/{gid}')
    check('GET /SyncPlay/{id}', s == 200 and json.loads(b)['GroupName'] == 'ota e Vi · Azkaban', s)
    check('Join -> 204', B.sp('Join', {'GroupId': gid}) == 204)
    gj = wb.expect(upd('GroupJoined'))
    check('B: GroupJoined com os dois', gj and sorted(gj['Data']['Data']['Participants']) == ['Vi', 'ota'], gj and gj['Data']['Data'])
    check('B: Stop (Idle)', wb.expect(cmd('Stop')) is not None)
    uj = wa.expect(upd('UserJoined'))
    check('A: UserJoined "Vi"', uj and uj['Data']['Data'] == 'Vi', uj)

    # ------------------------------------------------ SetNewQueue / Ready -> Unpause juntos
    for c in (A, B):
        c.sp('Ping', {'Ping': 20})
    check('SetNewQueue -> 204', A.sp('SetNewQueue', {'PlayingQueue': [az['Id']], 'PlayingItemPosition': 0, 'StartPositionTicks': 0}) == 204)
    qa, qb = wa.expect(upd('PlayQueue')), wb.expect(upd('PlayQueue'))
    qd = (qa or {}).get('Data', {}).get('Data', {})
    pid = (qd.get('Playlist') or [{}])[0].get('PlaylistItemId')
    check('PlayQueue NewPlaylist para os dois', qa and qb and qd.get('Reason') == 'NewPlaylist' and
          qd.get('Playlist') == qb['Data']['Data']['Playlist'] and qd['Playlist'][0]['ItemId'] == az['Id'] and
          re.fullmatch(r'[0-9a-f]{32}', pid or '') and pid != az['Id'] and qd.get('PlayingItemIndex') == 0 and
          qd.get('StartPositionTicks') == 0 and qd.get('IsPlaying') is False and qd.get('ShuffleMode') == 'Sorted' and
          qd.get('RepeatMode') == 'RepeatNone' and ISO7.match(qd.get('LastUpdate') or ''), qd)
    last_update = qd.get('LastUpdate')

    A.sp('Ready', {'When': server_now(), 'PositionTicks': 0, 'IsPlaying': False, 'PlaylistItemId': pid})
    pa_ = wa.expect(cmd('Pause'))
    check('A pronto, B carregando: Pause so para A', cmd_ok(pa_, gid, pid) and not any(cmd('Unpause')(m) for m in wb.new(0.3)), pa_)
    B.sp('Ready', {'When': server_now(), 'PositionTicks': 0, 'IsPlaying': False, 'PlaylistItemId': pid})
    ua, ub = wa.expect(cmd('Unpause')), wb.expect(cmd('Unpause'))
    check('os dois prontos: Unpause para os dois, mesmo When/PositionTicks', cmd_ok(ua, gid, pid) and same_cmd(ua, ub), ua and ua['Data'])
    if ua:
        lead = parse_iso(ua['Data']['When']) - parse_iso(ua['Data']['EmittedAt'])
        check('When = agora + D (D = max(2x ping, 500 ms) = 0,5 s)', 0.45 < lead < 0.6, f'{lead:.3f} s')
    sa, sb = wa.expect(state('Playing', 'Ready')), wb.expect(state('Playing', 'Ready'))
    check('StateUpdate Playing/Ready para os dois', sa is not None and sb is not None)

    # ------------------------------------------------ Pause / Unpause de qualquer lado
    time.sleep(1.0)
    B.sp('Pause')
    pa_, pb_ = wa.expect(cmd('Pause')), wb.expect(cmd('Pause'))
    check('Pause de B chega aos dois, igual', cmd_ok(pa_, gid, pid) and same_cmd(pa_, pb_), pa_ and pa_['Data'])
    pos = pa_['Data']['PositionTicks'] if pa_ else 0
    check('posicao do Pause = tempo tocado (~0,5 s)', 0.2 * TICKS < pos < 1.5 * TICKS, f'{pos / TICKS:.2f} s')
    check('StateUpdate Paused/Pause', wa.expect(state('Paused', 'Pause')) is not None and wb.expect(state('Paused', 'Pause')) is not None)
    A.sp('Unpause')
    ua, ub = wa.expect(cmd('Unpause')), wb.expect(cmd('Unpause'))
    check('Unpause de A chega aos dois (sem rodada de Ready)', cmd_ok(ua, gid, pid) and same_cmd(ua, ub) and ua['Data']['PositionTicks'] == pos)
    check('StateUpdate Playing/Unpause', wa.expect(state('Playing', 'Unpause')) is not None and wb.expect(state('Playing', 'Unpause')) is not None)

    # ------------------------------------------------ Seek -> Ready dos dois
    A.sp('Seek', {'PositionTicks': 600 * TICKS})
    ka, kb = wa.expect(cmd('Seek')), wb.expect(cmd('Seek'))
    check('Seek chega aos dois com 600 s', cmd_ok(ka, gid, pid) and same_cmd(ka, kb) and ka['Data']['PositionTicks'] == 600 * TICKS)
    check('StateUpdate Waiting/Seek', wa.expect(state('Waiting', 'Seek')) is not None and wb.expect(state('Waiting', 'Seek')) is not None)
    B.sp('Ready', {'When': server_now(), 'PositionTicks': 600 * TICKS, 'IsPlaying': False, 'PlaylistItemId': uuid.uuid4().hex})
    sc = wb.expect(upd('PlayQueue'))
    check('Ready com PlaylistItemId errado: PlayQueue SetCurrentItem so para ele',
          sc and sc['Data']['Data']['Reason'] == 'SetCurrentItem' and not any(upd('PlayQueue')(m) for m in wa.new(0.2)))
    A.sp('Ready', {'When': server_now(), 'PositionTicks': 600 * TICKS, 'IsPlaying': False, 'PlaylistItemId': pid})
    check('A pronto depois do Seek: Pause para A', wa.expect(cmd('Pause')) is not None)
    B.sp('Ready', {'When': server_now(), 'PositionTicks': 600 * TICKS, 'IsPlaying': False, 'PlaylistItemId': pid})
    ua, ub = wa.expect(cmd('Unpause')), wb.expect(cmd('Unpause'))
    check('depois do Seek os dois voltam juntos de 600 s', same_cmd(ua, ub) and ua['Data']['PositionTicks'] == 600 * TICKS)
    wa.expect(state('Playing'))
    wb.expect(state('Playing'))

    # ------------------------------------------------ Ready muito longe -> Seek corretivo
    time.sleep(0.6)
    A.sp('Buffering', {'When': server_now(), 'PositionTicks': 601 * TICKS, 'IsPlaying': True, 'PlaylistItemId': pid})
    pb_ = wb.expect(cmd('Pause'))
    check('Buffering de A: Pause para B (quem nao carrega), Waiting/Buffer', pb_ is not None and
          wa.expect(state('Waiting', 'Buffer')) is not None and wb.expect(state('Waiting', 'Buffer')) is not None)
    check('...e nao para A', not any(cmd('Pause')(m) for m in wa.new(0.2)))
    gpos = pb_['Data']['PositionTicks'] if pb_ else 0
    A.sp('Ready', {'When': server_now(), 'PositionTicks': gpos, 'IsPlaying': False, 'PlaylistItemId': pid})
    ua, ub = wa.expect(cmd('Unpause')), wb.expect(cmd('Unpause'))
    check('A voltou: Unpause para os dois da posicao do grupo', same_cmd(ua, ub) and ua['Data']['PositionTicks'] == gpos)
    wa.expect(state('Playing'))
    wb.expect(state('Playing'))

    # ------------------------------------------------ sair e entrar com o filme tocando
    check('Leave -> 204', B.sp('Leave') == 204)
    gl = wb.expect(upd('GroupLeft'))
    check('B: GroupLeft com o id do grupo', gl and gl['Data']['Data'] == gid and gl['Data']['GroupId'] == gid, gl)
    ul = wa.expect(upd('UserLeft'))
    check('A: UserLeft "Vi"', ul and ul['Data']['Data'] == 'Vi', ul)
    time.sleep(0.8)
    B.sp('Join', {'GroupId': gid})
    wb.expect(upd('GroupJoined'))
    q = wb.expect(upd('PlayQueue'))
    check('A: UserJoined de novo (antes do Pause)', wa.expect(upd('UserJoined')) is not None)
    pa_ = wa.expect(cmd('Pause'))
    qd = (q or {}).get('Data', {}).get('Data', {})
    check('entrar tocando: B recebe PlayQueue (IsPlaying false, mesma LastUpdate, posicao atual) e A pausa',
          q and qd.get('Reason') == 'NewPlaylist' and qd.get('IsPlaying') is False and qd.get('LastUpdate') == last_update and
          pa_ is not None and qd.get('StartPositionTicks') == pa_['Data']['PositionTicks'] > gpos,
          f"start {qd.get('StartPositionTicks')} pause {pa_ and pa_['Data']['PositionTicks']}")
    check('...e B nao recebe Pause (esta carregando)', not any(cmd('Pause')(m) for m in wb.new(0.2)))
    B.sp('Ready', {'When': server_now(), 'PositionTicks': qd.get('StartPositionTicks', 0), 'IsPlaying': False, 'PlaylistItemId': pid})
    ua, ub = wa.expect(cmd('Unpause')), wb.expect(cmd('Unpause'))
    check('B pronto: os dois voltam juntos', same_cmd(ua, ub) and ua['Data']['PositionTicks'] == qd.get('StartPositionTicks'))
    wa.expect(state('Playing'))
    wb.expect(state('Playing'))

    # ------------------------------------------------ outra sessao do mesmo usuario fora do grupo
    wa2 = WS(f'/jf/socket?ApiKey={A2.token}')
    wa2.expect(lambda m: m.get('MessageType') == 'ForceKeepAlive')
    check('sessao de ota fora do grupo (ota esta em um): Pause -> 204', A2.sp('Pause') == 204)
    nig = wa2.expect(upd('NotInGroup'))
    check('...e NotInGroup pela WS com GroupId zerado', nig and nig['Data']['GroupId'] == ZEROS and nig['Data']['Data'] == '', nig)
    check('...e o grupo nao pausou', not any(cmd('Pause')(m) for m in wa.new(0.2)))
    wa2.close()

    # ------------------------------------------------ politicas
    C = Client('semsync-teste', 'x')
    check('SyncPlayAccess None: /Users/Me diz None', C.user.get('Policy', {}).get('SyncPlayAccess') == 'None')
    check('SyncPlayAccess None: New -> 403', C.sp('New', {'GroupName': 'x'}) == 403)
    check('SyncPlayAccess None: List -> 403', C.http('GET', '/jf/SyncPlay/List')[0] == 403)
    D = Client('Lu', 'y')
    check('fora de grupo: Pause -> 403 (SyncPlayIsInGroup)', D.sp('Pause') == 403)
    check('sem token -> 401', D.http('POST', '/jf/SyncPlay/New', {'GroupName': 'x'}, token=False)[0] == 401)

    # ------------------------------------------------ Leave dos dois, grupo some
    A.sp('Leave')
    check('A sai: A recebe GroupLeft, B recebe UserLeft "ota"', wa.expect(upd('GroupLeft')) is not None and
          (wb.expect(upd('UserLeft')) or {}).get('Data', {}).get('Data') == 'ota')
    B.sp('Leave')
    check('B sai: GroupLeft', wb.expect(upd('GroupLeft')) is not None)
    s, b = A.http('GET', '/jf/SyncPlay/List')
    check('ultimo saiu: grupo apagado', s == 200 and not any(g['GroupId'] == gid for g in json.loads(b)))
    check('Leave sem nenhuma sessao em grupo -> 403 (SyncPlayIsInGroup)', A.sp('Leave') == 403)
    A.sp('Join', {'GroupId': gid})
    gd = wa.expect(upd('GroupDoesNotExist'))
    check('Join num grupo apagado -> GroupDoesNotExist', gd and gd['Data']['GroupId'] == ZEROS, gd)

    # ------------------------------------------------ fechar a WS tira do grupo
    s, b = A.http('POST', '/jf/SyncPlay/New', {'GroupName': 'teste de queda'})
    g2 = json.loads(b)['GroupId'] if s == 200 else ''
    wa.expect(upd('GroupJoined'))
    B.sp('Join', {'GroupId': g2})
    wb.expect(upd('GroupJoined'))
    wa.expect(upd('UserJoined'))
    wb.close()
    ul = wa.expect(upd('UserLeft'))
    check('B fechou a WebSocket: A recebe UserLeft "Vi"', ul and ul['Data']['Data'] == 'Vi', ul)
    s, b = A.http('GET', f'/jf/SyncPlay/{g2}')
    check('...e o grupo segue so com ota', s == 200 and json.loads(b)['Participants'] == ['ota'])
    # proximo episodio na Sessao (T12): fila nova com os episodios, do comeco
    s, b = A.http('GET', '/jf/Items?IncludeItemTypes=Series&Recursive=true')
    sid = (json.loads(b)['Items'] or [{}])[0].get('Id', 'x') if s == 200 else 'x'
    s, b = A.http('GET', f'/jf/Shows/{sid}/Episodes')
    eids = [e['Id'] for e in json.loads(b)['Items']][3:] if s == 200 else []
    check('SetNewQueue com dois episodios -> 204', len(eids) == 2 and
          A.sp('SetNewQueue', {'PlayingQueue': eids, 'PlayingItemPosition': 0, 'StartPositionTicks': 0}) == 204)
    q = wa.expect(upd('PlayQueue'))
    qd = (q or {}).get('Data', {}).get('Data', {})
    check('...PlayQueue NewPlaylist com os episodios, no primeiro', qd.get('Reason') == 'NewPlaylist' and
          [x.get('ItemId') for x in qd.get('Playlist') or []] == eids and qd.get('PlayingItemIndex') == 0, qd)
    A.sp('Leave')
    wa.expect(upd('GroupLeft'))
    s, b = A.http('GET', f'/jf/SyncPlay/{g2}')
    check('grupo vazio some (GET -> 404)', s == 404, s)

    # ------------------------------------------------ New com algo tocando herda o filme
    A.http('POST', '/jf/Sessions/Playing', {'ItemId': lll['Id'], 'PositionTicks': 300 * TICKS, 'IsPaused': True})
    s, b = A.http('POST', '/jf/SyncPlay/New', {'GroupName': 'herda'})
    st3 = json.loads(b).get('State') if s == 200 else ''
    q = wa.expect(upd('PlayQueue'))
    qd = (q or {}).get('Data', {}).get('Data', {})
    check('New tocando algo: fila = filme tocando, Waiting (armadilha 3)', st3 == 'Waiting' and
          (qd.get('Playlist') or [{}])[0].get('ItemId') == lll['Id'] and qd.get('StartPositionTicks') == 300 * TICKS, f'{st3} {qd}')
    A.sp('Leave')
    A.http('POST', '/jf/Sessions/Playing/Stopped', {'ItemId': lll['Id'], 'PositionTicks': 300 * TICKS})
    wa.close()

    req = urllib.request.Request(BASE + '/mock/reset', data=b'', method='POST')
    urllib.request.urlopen(req, timeout=10).read()
    print(f'\n{len(fails)} falha(s): ' + ', '.join(fails) if fails else '\nTudo certo.')
    return 1 if fails else 0


if __name__ == '__main__':
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    sys.exit(main())
