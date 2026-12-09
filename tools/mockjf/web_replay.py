#!/usr/bin/env python3
"""Refaz, contra o mock, a sequencia de chamadas que o app web (referencia-web/app.js) faz.

Nao abre navegador: le o que o app.js pediria em cada tela e confere formato, campos e status.
    python tools/mockjf/web_replay.py [--base http://127.0.0.1:8099]
Sai com 1 se algo falhar. No fim chama /mock/reset (o favorito e as posicoes voltam ao inicial).
"""
import argparse
import json
import os
import re
import sys
import unicodedata
import urllib.error
import urllib.request
from urllib.parse import quote

HERE = os.path.dirname(os.path.abspath(__file__))
IDS = json.load(open(os.path.join(HERE, '..', 'screenshots', 'ids.json'), encoding='utf-8'))
# so os filmes: as chaves tv_* sao da serie de teste (Sinal Fraco), usadas pelas capturas do iPhone
IDS = {k: v for k, v in IDS.items() if not k.startswith('_') and not k.startswith('tv_')}
# igual ao app.js
FIELDS = 'Overview,Genres,ProductionYear,OfficialRating,CommunityRating,RunTimeTicks,Taglines,People,MediaSources,DateCreated,OriginalTitle'
DEVICE = 'replaydevice0000000000000000000'
HDR = f'MediaBrowser Client="Cine Capsula", Device="Navegador", DeviceId="{DEVICE}", Version="1.0.0"'

ok_n, bad = 0, []


def check(cond, what):
    global ok_n
    if cond:
        ok_n += 1
    else:
        bad.append(what)
        print('  FALHOU:', what)
    return cond


class Resp:
    def __init__(self, status, headers, body):
        self.status, self.headers, self.body = status, headers, body

    def json(self):
        return json.loads(self.body.decode('utf-8')) if self.body else None


def req(base, path, method='GET', body=None, token=None, headers=None):
    h = {'Authorization': HDR + (f', Token="{token}"' if token else '')}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        h['Content-Type'] = 'application/json'
    h.update(headers or {})
    r = urllib.request.Request(base + path, data=data, headers=h, method=method)
    try:
        with urllib.request.urlopen(r, timeout=15) as f:
            return Resp(f.status, f.headers, f.read())
    except urllib.error.HTTPError as e:
        return Resp(e.code, e.headers, e.read())


def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFD', str(s if s is not None else '')) if unicodedata.category(c) != 'Mn').lower()


def img(item, type_, w):
    tags = item.get('ImageTags') or {}
    if type_ == 'Backdrop':
        bt = item.get('BackdropImageTags') or []
        return f"/jf/Items/{item['Id']}/Images/Backdrop/0?maxWidth={w}&quality=88&tag={bt[0]}" if bt else None
    return f"/jf/Items/{item['Id']}/Images/{type_}?maxWidth={w}&quality=88&tag={tags[type_]}" if tags.get(type_) else None


def wide(item, w):
    return img(item, 'Backdrop', w) or img(item, 'Thumb', w) or img(item, 'Primary', w)


def resume_sec(m):
    u = m.get('UserData') or {}
    return u['PlaybackPositionTicks'] / 1e7 if not u.get('Played') and (u.get('PlaybackPositionTicks') or 0) > 0 else 0


def collections_of(movies):
    groups = {}
    for m in movies:
        words = re.sub(r'[:\-–—].*$', '', str(m['Name']), flags=re.S).strip().split()[:2]
        if len(words) < 2:
            continue
        key = norm(' '.join(words))
        groups.setdefault(key, {'key': key, 'name': ' '.join(words), 'items': []})['items'].append(m)
    return [g for g in groups.values() if len(g['items']) > 1]


def genres_of(movies):
    mp = {}
    for m in movies:
        for g in m.get('Genres') or []:
            mp.setdefault(g, []).append(m)
    return sorted(({'name': k, 'items': v} for k, v in mp.items()), key=lambda g: (-len(g['items']), norm(g['name'])))


def audios_of(ms):
    return [s for s in (ms or {}).get('MediaStreams') or [] if s.get('Type') == 'Audio']


def subs_of(ms):
    return [s for s in (ms or {}).get('MediaStreams') or [] if s.get('Type') == 'Subtitle' and s.get('IsTextSubtitleStream') is not False]


def get_sel(m):
    ms = (m.get('MediaSources') or [None])[0]
    audios = audios_of(ms)
    is_pt = lambda a: re.fullmatch(r'(por|pt|pt-br)', a.get('Language') or '', re.I)
    pick = (next((a for a in audios if is_pt(a) and re.search('aac|mp3', a.get('Codec') or '')), None)
            or next((a for a in audios if is_pt(a)), None) or next((a for a in audios if a.get('IsDefault')), None)
            or (audios[0] if audios else None))
    audio = pick['Index'] if pick else (ms or {}).get('DefaultAudioStreamIndex')
    forced = next((s for s in subs_of(ms) if s.get('IsForced') and s.get('Language') == (pick or {}).get('Language')), None)
    return {'audio': audio, 'sub': forced['Index'] if forced else -1}


def can_direct(ms, audio):
    v = next((s for s in ms.get('MediaStreams') or [] if s.get('Type') == 'Video'), None)
    a = (audios_of(ms) or [None])[0]
    return bool(re.search('mp4|m4v|mov', ms.get('Container') or '') and v and v.get('Codec') == 'h264'
                and a and re.search('aac|mp3', a.get('Codec') or '') and audio == a['Index'])


def get_image(base, url, what):
    r = req(base, url)
    ct = r.headers.get('Content-Type', '') if r.headers else ''
    return check(r.status == 200 and ct.startswith('image/') and len(r.body) > 500, f'{what}: {url} -> {r.status} {ct} {len(r.body)} B')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', default='http://127.0.0.1:8099')
    a = ap.parse_args()
    base = a.base.rstrip('/')
    req(base, '/mock/reset', 'POST')

    print('== arquivos do app web')
    for p in ('/', '/app.js?v=20', '/styles.css?v=20', '/icon.svg?v=2', '/img/icone-192.png?v=2', '/img/apple-touch-icon.png?v=2',
              '/manifest.webmanifest?v=2', '/img/3d/camera.webp', '/img/3d/lua.webp', '/img/3d/play.webp'):
        r = req(base, p)
        check(r.status == 200 and r.body, f'GET {p} -> {r.status}')
    cfg = req(base, '/api/config').json()
    check(cfg and cfg.get('lanBase', '').endswith('/jf'), f'/api/config lanBase: {cfg}')
    check(req(base, '/api/log', 'POST', {'ev': 'replay'}).status == 204, 'POST /api/log -> 204')

    print('== login (#/entrar)')
    r = req(base, '/jf/Users/AuthenticateByName', 'POST', {'Username': 'demo', 'Pw': 'errada'})
    check(r.status in (400, 401), f'senha errada -> {r.status} (app mostra "Usuario ou senha incorretos." so com 400/401)')
    r = req(base, '/jf/Users/AuthenticateByName', 'POST', {'Username': 'demo', 'Pw': 'demo'})
    au = r.json() if r.status == 200 else {}
    check(r.status == 200 and au.get('AccessToken') and au.get('User', {}).get('Id') and au['User'].get('Name') == 'demo',
          f'login 200 com AccessToken/User.Id/User.Name=demo ({r.status})')
    check(isinstance((au.get('User') or {}).get('Policy'), dict), 'User.Policy presente (app le Policy.IsAdministrator)')
    tok, uid = au.get('AccessToken'), (au.get('User') or {}).get('Id')
    check(req(base, f'/jf/Items?userId={uid}').status == 401, 'sem token -> 401 (app faz logout(true))')

    print('== inicio (#/)')
    r = req(base, f'/jf/Items?userId={uid}&IncludeItemTypes=Movie&Recursive=true&SortBy=DateCreated&SortOrder=Descending&Fields={FIELDS}&EnableUserData=true', token=tok)
    movies = (r.json() or {}).get('Items') or []
    check(r.status == 200 and len(movies) == 15, f'/Items -> {r.status}, {len(movies)} filmes')
    check({m['Id'] for m in movies} == set(IDS.values()), 'ids de /Items == ids.json')
    need = ['Id', 'Name', 'Overview', 'Genres', 'ProductionYear', 'OfficialRating', 'CommunityRating', 'RunTimeTicks', 'Taglines',
            'People', 'MediaSources', 'DateCreated', 'ImageTags', 'BackdropImageTags', 'UserData']
    for m in movies:
        miss = [k for k in need if k not in m]
        check(not miss, f"{m['Name']}: faltam {miss}")
    dates = [m['DateCreated'] for m in movies]
    check(dates == sorted(dates, reverse=True), 'ordem DateCreated desc')
    resume = sorted([m for m in movies if resume_sec(m) > 0], key=lambda m: m['UserData'].get('LastPlayedDate') or '', reverse=True)
    unseen = [m for m in movies if not (m.get('UserData') or {}).get('Played')]
    featured = (unseen + [m for m in movies if m not in unseen])[:6]
    favs = [m for m in movies if (m.get('UserData') or {}).get('IsFavorite')]
    cols = collections_of(movies)
    seen, rows = set(), []
    for g in genres_of(movies):
        if len(g['items']) < 2 or (len(g['items']) == len(movies) and len(movies) > 2):
            continue
        sig = ','.join(sorted(m['Id'] for m in g['items']))
        if sig in seen:
            continue
        seen.add(sig)
        rows.append(g)
    rows = rows[:6]
    print(f"  continue assistindo: {[m['Name'] for m in resume]}")
    print(f"  carrossel: {[m['Name'] for m in featured]}")
    print(f"  minha lista: {len(favs)} | colecoes: {[(c['name'], len(c['items'])) for c in cols]} | generos: {[g['name'] for g in rows]}")
    check(len(resume) >= 1 and len(favs) >= 1 and len(cols) >= 1, 'estantes com conteudo')
    urls = set()
    for m in featured:
        urls.add((wide(m, 1920), 'carrossel fundo'))
        if img(m, 'Logo', 900):
            urls.add((img(m, 'Logo', 900), 'carrossel logo'))
    for m in resume:
        urls.add((img(m, 'Thumb', 720) or wide(m, 720), 'continuar'))
    for m in movies[:20]:
        urls.add((img(m, 'Primary', 420), 'poster'))
    for c in cols:
        urls.add((wide(sorted(c['items'], key=lambda x: x.get('ProductionYear') or 0)[-1], 760), 'colecao'))
    for u, w in sorted(urls, key=lambda x: x[0] or ''):
        check(u is not None, f'{w}: sem imagem') and get_image(base, u, w)

    print('== filme (#/filme/{azkaban})')
    az_id = IDS['azkaban']
    r = req(base, f'/jf/Items/{az_id}?userId={uid}', token=tok)
    az = r.json() if r.status == 200 else {}
    check(r.status == 200 and az.get('Id') == az_id, f'GET /Items/{{azkaban}} -> {r.status}')
    ms = (az.get('MediaSources') or [{}])[0]
    check(ms.get('Id') and ms.get('Container'), 'MediaSources[0].Id/Container')
    aud, subs = audios_of(ms), subs_of(ms)
    check(len(aud) >= 2 and len(subs) >= 1, f'azkaban: {len(aud)} audios, {len(subs)} legendas')
    for k in ('People', 'Studios', 'PremiereDate', 'Taglines', 'Overview', 'OfficialRating', 'Genres', 'RunTimeTicks'):
        check(az.get(k), f'detalhe tem {k}')
    if az.get('Id'):
        get_image(base, wide(az, 1920), 'detalhe fundo')
        if img(az, 'Logo', 820):
            get_image(base, img(az, 'Logo', 820), 'detalhe logo')
    people = [p for p in az.get('People') or [] if p.get('Type') == 'Actor'][:18]
    check(people and all(p.get('Id') and p.get('Name') for p in people), 'elenco com Id/Name')
    for p in people[:3]:
        if p.get('PrimaryImageTag'):
            get_image(base, f"/jf/Items/{p['Id']}/Images/Primary?maxWidth=260&quality=85&tag={p['PrimaryImageTag']}", 'foto do elenco')
    r = req(base, f'/jf/Items/{az_id}/Similar?userId={uid}&limit=12&Fields=Genres,RunTimeTicks', token=tok)
    sim = (r.json() or {}).get('Items') or []
    check(r.status == 200 and sim and az_id not in [s['Id'] for s in sim], f'Similar -> {r.status}, {len(sim)} itens')
    check(all(s.get('ImageTags', {}).get('Primary') for s in sim), 'Similar: todos com ImageTags.Primary')
    r = req(base, f'/jf/Users/{uid}/Items/{az_id}', token=tok)
    check(r.status == 200, f'GET /Users/{{uid}}/Items/{{azkaban}} (alternativa) -> {r.status}')

    print('== buscar "harry" (#/buscar)')
    t = 'harry'
    hits = [m for m in movies if t in norm(' | '.join(str(x) for x in [m['Name'], m.get('OriginalTitle') or '', m.get('ProductionYear') or '',
                                                                       *(m.get('Genres') or []), *[p['Name'] for p in m.get('People') or []]]))]
    print(f'  {len(hits)} resultados: {[m["Name"] for m in hits]}')
    check(len(hits) == 8, 'busca "harry" = 8 filmes (filtro no cliente)')
    check(len(genres_of(movies)) >= 4, 'navegar por genero tem tiles')

    print('== minha lista (#/lista) e favorito')
    fid = IDS['camara']
    was = next(m for m in movies if m['Id'] == fid)['UserData']['IsFavorite']
    r = req(base, f'/jf/UserFavoriteItems/{fid}?userId={uid}', 'POST', token=tok)
    check(r.status == 200 and (r.json() or {}).get('IsFavorite') is True, f'POST /UserFavoriteItems -> {r.status}')
    now = req(base, f'/jf/Items?userId={uid}&IncludeItemTypes=Movie&Recursive=true&Fields={FIELDS}&EnableUserData=true', token=tok).json()['Items']
    check(len([m for m in now if m['UserData'].get('IsFavorite')]) == len(favs) + (0 if was else 1), 'favorito aparece na lista')
    r = req(base, f'/jf/UserFavoriteItems/{fid}?userId={uid}', 'DELETE', token=tok)
    check(r.status == 200 and (r.json() or {}).get('IsFavorite') is False, f'DELETE /UserFavoriteItems -> {r.status}')
    r = req(base, f'/jf/Users/{uid}/FavoriteItems/{fid}', 'POST', token=tok)
    check(r.status == 200, f'POST /Users/{{uid}}/FavoriteItems (alternativa) -> {r.status}')
    req(base, f'/jf/Users/{uid}/FavoriteItems/{fid}', 'DELETE', token=tok)

    print('== player')
    for key, choose_eng in (('azkaban', False), ('azkaban', True), ('devoradores', False), ('incendios', False)):
        iid = IDS[key]
        m = req(base, f'/jf/Items/{iid}?userId={uid}', token=tok).json()
        ms = m['MediaSources'][0]
        sel = get_sel(m)
        if choose_eng:
            eng = next((s for s in audios_of(ms) if s.get('Language') == 'eng'), None)
            sel['audio'] = eng['Index']
            forced_pt = next((s for s in subs_of(ms) if s['Index'] == sel['sub']), None)
            if sel['sub'] == -1 or (forced_pt and forced_pt.get('IsForced')):
                f = next((s for s in subs_of(ms) if s.get('IsForced') and s.get('Language') == 'eng'), None)
                sel['sub'] = f['Index'] if f else -1
        direct = can_direct(ms, sel['audio'])
        psid = 'replay' + key
        tq = quote(tok)
        print(f"  {m['Name']}: audio={sel['audio']} legenda={sel['sub']} {'DirectPlay' if direct else 'Transcode'}")
        if direct:
            u = f"/jf/Videos/{iid}/stream.mp4?static=true&mediaSourceId={ms['Id']}&ApiKey={tq}"
            r = req(base, u, headers={'Range': 'bytes=0-'})
            check(r.status == 206 and r.headers.get('Content-Type', '').startswith('video/mp4') and r.headers.get('Content-Range'),
                  f'stream.mp4 Range bytes=0- -> {r.status} {r.headers.get("Content-Range")}')
            r = req(base, u, headers={'Range': 'bytes=2000000-'})
            check(r.status == 206, f'stream.mp4 Range no meio -> {r.status}')
        else:
            u = (f"/jf/Videos/{iid}/master.m3u8?mediaSourceId={ms['Id']}&ApiKey={tq}&DeviceId={DEVICE}&PlaySessionId={psid}"
                 f"&AudioStreamIndex={sel['audio']}&VideoCodec=h264&AudioCodec=aac&TranscodingMaxAudioChannels=2&SegmentContainer=ts&MinSegments=1&BreakOnNonKeyFrames=True")
            r = req(base, u)
            text = r.body.decode()
            check(r.status == 200 and text.startswith('#EXTM3U'), f'master.m3u8 -> {r.status}')
            var = next((l for l in text.splitlines() if l and not l.startswith('#')), '')
            check(('hls/eng/' in var) == choose_eng, f'variante certa para o audio: {var.split("?")[0]}')
            r2 = req(base, f'/jf/Videos/{iid}/' + var)
            media = r2.body.decode()
            check(r2.status == 200 and '#EXT-X-ENDLIST' in media, f'playlist de midia -> {r2.status}')
            seg = next((l for l in media.splitlines() if l and not l.startswith('#')), '')
            vdir = var.rsplit('/', 1)[0]
            r3 = req(base, f'/jf/Videos/{iid}/{vdir}/{seg}')
            check(r3.status == 200 and r3.headers.get('Content-Type') == 'video/mp2t', f'segmento {seg.split("?")[0]} -> {r3.status}')
        for s in subs_of(ms):
            r = req(base, f"/jf/Videos/{iid}/{ms['Id']}/Subtitles/{s['Index']}/0/Stream.vtt?ApiKey={tq}")
            check(r.status == 200 and r.body.startswith(b'WEBVTT'), f"legenda {s['Index']} vtt -> {r.status}")
        body = {'ItemId': iid, 'MediaSourceId': ms['Id'], 'PlaySessionId': psid, 'PositionTicks': 0, 'IsPaused': False, 'CanSeek': True,
                'PlayMethod': 'DirectPlay' if direct else 'Transcode', 'AudioStreamIndex': sel['audio'], 'SubtitleStreamIndex': sel['sub']}
        for path, pos in (('/Sessions/Playing', 0), ('/Sessions/Playing/Progress', 300), ('/Sessions/Playing/Stopped', 312)):
            body['PositionTicks'] = pos * 10_000_000
            r = req(base, '/jf' + path, 'POST', body, token=tok)
            check(r.status == 204 and not r.body, f'{path} -> {r.status}')
        u = req(base, f'/jf/Items/{iid}?userId={uid}', token=tok).json()['UserData']
        check(u.get('PlaybackPositionTicks') == 312 * 10_000_000, f"posicao salva: {u.get('PlaybackPositionTicks')}")
        if not direct:
            r = req(base, f'/jf/Videos/ActiveEncodings?deviceId={DEVICE}&playSessionId={psid}', 'DELETE', token=tok)
            check(r.status == 204, f'DELETE ActiveEncodings -> {r.status}')

    print('== conta')
    check(req(base, '/jf/Library/Refresh', 'POST', token=tok).status == 204, 'POST /Library/Refresh -> 204')
    check(req(base, '/jf/Sessions/Logout', 'POST', token=tok).status == 204, 'POST /Sessions/Logout -> 204')

    req(base, '/mock/reset', 'POST')
    print(f'\n{ok_n} ok, {len(bad)} falhas')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
