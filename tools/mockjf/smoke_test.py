#!/usr/bin/env python3
"""Teste rapido do mock (stdlib). Uso: python tools/mockjf/smoke_test.py [http://127.0.0.1:8099]
Faz as mesmas chamadas que o app web faz e confere status, tipos e formatos. Sai com codigo 1 se algo falhar.
Restaura o estado inicial no fim (POST /mock/reset)."""
import json
import sys
import urllib.error
import urllib.request

BASE = (sys.argv[1] if len(sys.argv) > 1 else 'http://127.0.0.1:8099').rstrip('/')
AUTH = 'MediaBrowser Client="Smoke", Device="Teste", DeviceId="smoke1", Version="1.0.0"'
fails = []


def req(method, path, body=None, token=None, headers=None):
    h = {'Authorization': AUTH + (f', Token="{token}"' if token else '')}
    h.update(headers or {})
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        h['Content-Type'] = 'application/json'
    r = urllib.request.Request(BASE + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(r, timeout=10) as res:
            return res.status, dict(res.headers), res.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()


def check(name, cond, info=''):
    print(('OK   ' if cond else 'FAIL ') + name + (f'  [{info}]' if info else ''))
    if not cond:
        fails.append(name)


s, h, b = req('POST', '/jf/Users/AuthenticateByName', {'Username': 'teste', 'Pw': 'x'})
auth = json.loads(b) if s == 200 else {}
check('login 200 + AccessToken + Admin', s == 200 and auth.get('AccessToken') and auth['User']['Policy']['IsAdministrator'], s)
tok, uid = auth.get('AccessToken'), auth.get('User', {}).get('Id')
s, _, _ = req('POST', '/jf/Users/AuthenticateByName', {'Username': 'teste', 'Pw': 'errada'})
check('login senha "errada" -> 401', s == 401, s)
s, _, _ = req('GET', f'/jf/Items?userId={uid}')
check('sem token -> 401', s == 401, s)

FIELDS = 'Overview,Genres,ProductionYear,OfficialRating,CommunityRating,RunTimeTicks,Taglines,People,MediaSources,DateCreated,OriginalTitle'
s, h, b = req('GET', f'/jf/Items?userId={uid}&IncludeItemTypes=Movie&Recursive=true&SortBy=DateCreated&SortOrder=Descending&Fields={FIELDS}&EnableUserData=true', token=tok)
items = json.loads(b)['Items'] if s == 200 else []
check('lista de filmes', s == 200 and len(items) == 15, f'{s}, {len(items)} itens')
dates = [i['DateCreated'] for i in items]
check('ordem DateCreated desc', dates == sorted(dates, reverse=True), items[0]['Name'] if items else '')
need = ['Overview', 'Genres', 'People', 'MediaSources', 'Taglines', 'ImageTags', 'BackdropImageTags', 'UserData', 'OfficialRating', 'OriginalTitle']
check('campos pedidos presentes', all(all(k in i for k in need) for i in items))
s, _, b = req('GET', f'/jf/Items?userId={uid}&IncludeItemTypes=Movie', token=tok)
check('sem Fields -> sem Overview/People (como o Jellyfin)', s == 200 and 'Overview' not in json.loads(b)['Items'][0])
resume = [i['Name'] for i in items if i['UserData']['PlaybackPositionTicks'] > 0 and not i['UserData']['Played']]
favs = [i['Name'] for i in items if i['UserData']['IsFavorite']]
check('3 retomadas, 4 favoritos', len(resume) == 3 and len(favs) == 4, f'{resume} | {favs}')
s, _, b = req('GET', f'/jf/Items?userId={uid}&searchTerm=azkaban&Limit=5', token=tok)
check('busca searchTerm', s == 200 and [i['Name'] for i in json.loads(b)['Items']] == ['Harry Potter e o Prisioneiro de Azkaban'])

az = next(i for i in items if 'Azkaban' in i['Name'])
s, _, b = req('GET', f"/jf/Items/{az['Id']}?userId={uid}", token=tok)
d = json.loads(b) if s == 200 else {}
streams = d.get('MediaSources', [{}])[0].get('MediaStreams', [])
check('detalhe /Items/{id}', s == 200 and d.get('Name') == az['Name'] and d.get('Studios'), s)
check('Azkaban: 2 audios (por/eng) + 2 legendas (1 forcada)',
      [x['Language'] for x in streams if x['Type'] == 'Audio'] == ['por', 'eng'] and
      sorted(x['IsForced'] for x in streams if x['Type'] == 'Subtitle') == [False, True])
s, _, b = req('GET', f"/jf/Users/{uid}/Items/{az['Id']}", token=tok)
check('detalhe legado /Users/{uid}/Items/{id}', s == 200 and json.loads(b)['Id'] == az['Id'], s)
s, _, b = req('GET', f"/jf/Items/{az['Id']}/Similar?userId={uid}&limit=12&Fields=Genres,RunTimeTicks", token=tok)
sim = json.loads(b)['Items'] if s == 200 else []
check('Similar', s == 200 and 0 < len(sim) <= 12 and az['Id'] not in [x['Id'] for x in sim], f'{len(sim)} itens, 1o: {sim[0]["Name"] if sim else ""}')

for t, w, ct in (('Primary', 420, 'image/jpeg'), ('Logo', 760, 'image/png'), ('Thumb', 720, 'image/jpeg')):
    s, h, b = req('GET', f"/jf/Items/{az['Id']}/Images/{t}?maxWidth={w}&quality=88&tag={az['ImageTags'][t]}")
    check(f'imagem {t}', s == 200 and h.get('Content-Type') == ct and len(b) > 1000, f'{s} {h.get("Content-Type")} {len(b)} B')
s, h, b = req('GET', f"/jf/Items/{az['Id']}/Images/Backdrop/0?maxWidth=1920&quality=88&tag={az['BackdropImageTags'][0]}")
check('imagem Backdrop/0', s == 200 and h.get('Content-Type') == 'image/jpeg' and b[:2] == b'\xff\xd8', f'{s} {len(b)} B')
s1, _, small = req('GET', f"/jf/Items/{az['Id']}/Images/Backdrop/0?maxWidth=400")
check('maxWidth pequeno -> variante menor', s1 == 200 and len(small) < len(b), f'{len(small)} < {len(b)}')
p = next(p for p in az['People'] if p.get('PrimaryImageTag'))
s, h, b = req('GET', f"/jf/Items/{p['Id']}/Images/Primary?maxWidth=260&quality=85&tag={p['PrimaryImageTag']}")
check('foto de pessoa', s == 200 and h.get('Content-Type') == 'image/jpeg', f"{p['Name']} {s}")
s, _, _ = req('GET', f"/jf/Items/{az['Id']}/Images/Banner")
check('imagem inexistente -> 404', s == 404, s)

ms = az['MediaSources'][0]['Id']
s, h, b = req('GET', f"/jf/Videos/{az['Id']}/stream.mp4?static=true&mediaSourceId={ms}&ApiKey={tok}", headers={'Range': 'bytes=0-1023'})
check('video Range 0-1023 -> 206', s == 206 and len(b) == 1024 and h.get('Content-Range', '').startswith('bytes 0-1023/'), f"{s} {h.get('Content-Range')}")
total = int(h.get('Content-Range', '/0').split('/')[1])
s, h, b = req('GET', f"/jf/Videos/{az['Id']}/stream.mp4?static=true&ApiKey={tok}", headers={'Range': f'bytes={total - 100}-'})
check('video Range aberto no fim', s == 206 and len(b) == 100 and h.get('Content-Range') == f'bytes {total - 100}-{total - 1}/{total}', h.get('Content-Range'))
s, h, b = req('GET', f"/jf/Videos/{az['Id']}/stream.mp4?static=true&ApiKey={tok}", headers={'Range': 'bytes=-500'})
check('video Range sufixo', s == 206 and len(b) == 500, h.get('Content-Range'))
s, h, b = req('HEAD', f"/jf/Videos/{az['Id']}/stream.mp4?ApiKey={tok}")
check('video HEAD 200 + Accept-Ranges', s == 200 and h.get('Accept-Ranges') == 'bytes' and int(h['Content-Length']) == total, f"{s} {h.get('Content-Length')}")
s, h, _ = req('GET', f"/jf/Videos/{az['Id']}/stream.mp4?ApiKey={tok}", headers={'Range': f'bytes={total + 10}-'})
check('Range fora -> 416', s == 416, s)
s, h, b = req('GET', f"/jf/Videos/{az['Id']}/master.m3u8?mediaSourceId={ms}&ApiKey={tok}&AudioStreamIndex=2")
check('HLS master (audio eng)', s == 200 and b'hls/eng/index.m3u8' in b and 'mpegurl' in h.get('Content-Type', ''), b.decode()[-60:].strip())
s, h, b = req('GET', f"/jf/Videos/{az['Id']}/hls/eng/index.m3u8?ApiKey={tok}")
seg = next(l for l in b.decode().splitlines() if l.startswith('seg'))
check('HLS media playlist', s == 200 and b'#EXT-X-ENDLIST' in b, seg)
s, h, b = req('GET', f"/jf/Videos/{az['Id']}/hls/eng/{seg}")
check('HLS segmento TS', s == 200 and h.get('Content-Type') == 'video/mp2t' and b[:1] == b'G', f'{len(b)} B')

for st in streams:
    if st['Type'] == 'Subtitle':
        s, h, b = req('GET', f"/jf/Videos/{az['Id']}/{ms}/Subtitles/{st['Index']}/0/Stream.vtt?ApiKey={tok}")
        check(f"legenda {st['Index']} ({'forcada' if st['IsForced'] else 'completa'})",
              s == 200 and b.startswith(b'WEBVTT') and h.get('Content-Type', '').startswith('text/vtt'), f'{s} {len(b)} B')

was = az['UserData']['IsFavorite']
s, _, b = req('POST', f"/jf/UserFavoriteItems/{az['Id']}?userId={uid}", token=tok)
check('favoritar POST', s == 200 and json.loads(b)['IsFavorite'] is True, s)
s, _, b = req('GET', f"/jf/Items/{az['Id']}?userId={uid}", token=tok)
check('favorito persistiu', json.loads(b)['UserData']['IsFavorite'] is True)
s, _, b = req('DELETE', f"/jf/Users/{uid}/FavoriteItems/{az['Id']}", token=tok)
check('desfavoritar DELETE (rota legada)', s == 200 and json.loads(b)['IsFavorite'] is False, s)

body = {'ItemId': az['Id'], 'MediaSourceId': ms, 'PlaySessionId': 'abc', 'PositionTicks': 1234 * 10**7, 'IsPaused': False,
        'CanSeek': True, 'PlayMethod': 'DirectPlay', 'AudioStreamIndex': 1, 'SubtitleStreamIndex': 4}
codes = [req('POST', p, body, tok)[0] for p in ('/jf/Sessions/Playing', '/jf/Sessions/Playing/Progress', '/jf/Sessions/Playing/Stopped')]
check('sessoes Playing/Progress/Stopped -> 204', codes == [204, 204, 204], codes)
s, _, b = req('GET', f"/jf/Items/{az['Id']}?userId={uid}", token=tok)
check('posicao salva (1234 s)', json.loads(b)['UserData']['PlaybackPositionTicks'] == 1234 * 10**7)
codes = [req('POST', '/jf/Sessions/Logout', None, tok)[0], req('POST', '/jf/Library/Refresh', None, tok)[0],
         req('DELETE', f'/jf/Videos/ActiveEncodings?deviceId=smoke1&playSessionId=abc', None, tok)[0]]
check('Logout / Library/Refresh / ActiveEncodings -> 204', codes == [204, 204, 204], codes)

s, h, b = req('GET', '/')
check('app web em /', s == 200 and b'app.js' in b and h.get('Content-Type', '').startswith('text/html'), s)
s, h, _ = req('GET', '/app.js')
check('app.js', s == 200 and 'javascript' in h.get('Content-Type', ''), s)
s, _, b = req('GET', '/api/config')
check('/api/config lanBase', s == 200 and json.loads(b)['lanBase'].endswith('/jf'))
s, _, _ = req('POST', '/api/log', {'ev': 'smoke'})
check('/api/log -> 204', s == 204, s)
s, h, _ = req('OPTIONS', '/jf/Items', headers={'Origin': 'http://x', 'Access-Control-Request-Method': 'GET'})
check('CORS preflight', s == 204 and h.get('Access-Control-Allow-Origin') == 'http://x', s)

# ---------------------------------------------------------------- usuarios e API da casa (spec/recursos.md)
def login(name):
    s, _, b = req('POST', '/jf/Users/AuthenticateByName', {'Username': name, 'Pw': 'x'})
    d = json.loads(b) if s == 200 else {}
    return d.get('AccessToken'), (d.get('User') or {}).get('Id')


def api(method, path, body=None, token=None):
    s, _, b = req(method, '/api' + path, body, token)
    try:
        return s, json.loads(b) if b else None
    except ValueError:
        return s, b


s, _, b = req('POST', '/jf/Users/AuthenticateByName', {'Username': 'demo', 'Pw': 'demo'})
d = json.loads(b)
check('login "demo" (CI) mantem token e userId fixos', d['AccessToken'] == 'm0ckt0ken0a7ac1e00000000000000001' and d['User']['Id'] == uid, d['AccessToken'])
s, _, b = req('GET', '/jf/Users/Me', token='m0ckt0ken0a7ac1e00000000000000001')
check('token fixo continua valendo (/Users/Me)', s == 200 and json.loads(b)['Id'] == uid and json.loads(b)['Policy']['IsAdministrator'])
vtok, vid = login('Vi')
otok, oid = login('ota')
ltok, lid = login('Lu')
check('cada nome = um usuario, cada login = um token', len({tok, vtok, otok, ltok}) == 4 and len({uid, vid, oid, lid}) == 4)
s, _, b = req('GET', '/jf/Users/Me', token=vtok)
me = json.loads(b) if s == 200 else {}
check('/Users/Me da Vi: nao admin, SyncPlay liberado', me.get('Name') == 'Vi' and me['Policy']['IsAdministrator'] is False and
      me['Policy']['SyncPlayAccess'] == 'CreateAndJoinGroups')
s, _, b = req('GET', f'/jf/Users/{vid}', token=tok)
check('/Users/{id} de outro usuario', s == 200 and json.loads(b)['Name'] == 'Vi', s)

s, j = api('GET', '/estado')
check('/api sem token -> 401 {"error":"login"}', s == 401 and j == {'error': 'login'}, s)
s, _, b = req('GET', '/api/eu', headers={'X-Emby-Token': vtok})
check('/api/eu com X-Emby-Token', s == 200 and json.loads(b) == {'id': vid, 'nome': 'Vi', 'admin': False}, b[:80])
s, _, b = req('GET', f'/api/eu?api_key={otok}')
check('/api/eu com ?api_key=', s == 200 and json.loads(b)['admin'] is True and json.loads(b)['nome'] == 'ota', b[:80])

s, e = api('GET', '/estado', token=tok)
AZK, ARA, LLL, PEDRA = 'tmdb:673', 'tmdb:324857', 'tmdb:313369', 'tmdb:671'
check('/api/estado: chaves', s == 200 and set(e) == {'eu', 'pessoas', 'notas', 'nossaLista', 'pedidos', 'convites', 'tmdb', 'avisos'} and e['tmdb'] is False, s)
check('estado.eu e pessoas (sem o proprio)', e['eu']['id'] == uid and e['eu']['admin'] is True and
      {'ota', 'Vi', 'Lu'} <= {p['nome'] for p in e['pessoas']} and uid not in [p['id'] for p in e['pessoas']])
n_az, n_ara = e['notas'].get(AZK, {}), e['notas'].get(ARA, {})
check('notas de exemplo: Azkaban (texto + chegada) e No Aranhaverso (posCreditos)',
      n_az.get('texto') and n_az.get('chegada') and n_az['autor']['nome'] == 'ota' and isinstance(n_ara.get('posCreditos'), float),
      f"posCreditos {n_ara.get('posCreditos')}")
nl = e['nossaLista']
check('nossaLista de exemplo com a Vi (com progresso)', len(nl) == 1 and nl[0]['com']['id'] == vid and len(nl[0]['itens']) == 2 and
      nl[0]['progresso'].get('tmdb:687163', {}).get('seg') == 4320.0)
check('pedidos: admin ve o da Vi (Duna)', any(p['titulo'] == 'Duna' and p['de']['id'] == vid and p['status'] == 'vou_buscar' for p in e['pedidos']))

# 1. historico (as chamadas Playing/Stopped do comeco geraram linhas)
req('POST', f"/jf/UserPlayedItems/{az['Id']}", token=tok)
req('DELETE', f"/jf/UserPlayedItems/{az['Id']}", token=tok)
s, h_ = api('GET', '/historico', token=tok)
evs = [l['ev'] for l in h_] if s == 200 else []
fim = next((l for l in h_ if l['ev'] == 'fim'), {}) if s == 200 else {}
check('historico: naoVisto, visto, fim, inicio (mais novo primeiro)', evs[:4] == ['naoVisto', 'visto', 'fim', 'inicio'], evs[:5])
check('linha do historico: uid, nome, item, pos em segundos, dev', fim.get('uid') == uid and fim.get('item') == az['Id'] and
      fim.get('pos') == 1234.0 and fim.get('dev') == 'Teste' and fim.get('t', '').endswith('Z'), fim)
s, h_ = api('GET', '/historico', token=vtok)
check('historico so do proprio usuario', s == 200 and h_ == [])

# 2.3 convites
s, j = api('POST', '/convites', {'para': vid, 'itemId': az['Id'], 'chave': AZK, 'titulo': az['Name'], 'grupoId': 'ab' * 16}, tok)
cid = (j or {}).get('id')
check('POST /api/convites -> {id}', s == 200 and cid, j)
s, j = api('GET', '/convites', token=vtok)
rec = (j or {}).get('recebidos', [])
check('Vi recebe o convite', s == 200 and len(rec) == 1 and rec[0]['de'] == {'id': uid, 'nome': 'demo'} and rec[0]['grupoId'] == 'ab' * 16 and
      rec[0]['chave'] == AZK and rec[0]['criado'].endswith('Z'), rec)
s, j = api('GET', '/convites', token=tok)
check('quem mandou ve em enviados', s == 200 and [c['id'] for c in j['enviados']] == [cid] and j['recebidos'] == [])
check('convite aparece em estado.convites da Vi', [c['id'] for c in api('GET', '/estado', token=vtok)[1]['convites']] == [cid])
check('terceiro nao pode apagar (403)', api('DELETE', f'/convites/{cid}', token=ltok)[0] == 403)
check('Vi recusa (DELETE)', api('DELETE', f'/convites/{cid}', token=vtok)[0] == 200 and api('GET', '/convites', token=vtok)[1]['recebidos'] == [])
check('convite para si mesmo -> 400', api('POST', '/convites', {'para': uid, 'grupoId': 'x'}, tok)[0] == 400)

# 2.4 sala
G = 'cd' * 16
s1, e1 = api('POST', f'/sala/{G}', {'tipo': 'pronto'}, tok)
s2, e2 = api('POST', f'/sala/{G}', {'tipo': 'pausa', 'motivo': 'pipoca'}, vtok)
s3, e3 = api('POST', f'/sala/{G}', {'tipo': 'contagem', 'quando': 1765000000000}, tok)
check('POST /api/sala -> evento com n crescente', s1 == s2 == s3 == 200 and e1['n'] < e2['n'] < e3['n'] and e2['de']['nome'] == 'Vi' and e3['quando'] == 1765000000000)
s, j = api('GET', f'/sala/{G}?desde=0', token=vtok)
check('GET /api/sala?desde=0 -> todos + agora', s == 200 and [x['tipo'] for x in j['eventos']] == ['pronto', 'pausa', 'contagem'] and
      isinstance(j['agora'], int) and j['eventos'][1]['motivo'] == 'pipoca')
s, j = api('GET', f"/sala/{G}?desde={e2['n']}", token=vtok)
check('GET /api/sala?desde=n -> so os depois', s == 200 and [x['n'] for x in j['eventos']] == [e3['n']])
check('tipo invalido -> 400', api('POST', f'/sala/{G}', {'tipo': 'dancar'}, tok)[0] == 400)

# 3. notas
check('PUT nota sem ser admin -> 403', api('PUT', f'/notas/{LLL}', {'texto': 'x'}, vtok)[0] == 403)
s, j = api('PUT', f'/notas/{LLL}', {'texto': 'Para ver no volume alto.', 'itemId': 'x' * 32, 'titulo': 'La La Land'}, otok)
check('PUT nota (admin)', s == 200 and j['texto'] == 'Para ver no volume alto.' and j['autor']['nome'] == 'ota', j)
s, j = api('PUT', f'/notas/{AZK}', {'posCreditos': 8400.04}, otok)
check('PUT so posCreditos mantem o texto', s == 200 and j['posCreditos'] == 8400.0 and j['texto'] == n_az['texto'])
s, j = api('PUT', f'/notas/{LLL}', {'texto': None}, otok)
check('campo vazio apaga; nota vazia some', s == 200 and j is None and LLL not in api('GET', '/notas', token=tok)[1])
check('chave invalida -> 400', api('PUT', '/notas/filme123', {'texto': 'x'}, otok)[0] == 400)

# 5.1 diario
s, j = api('GET', f'/diario/{AZK}', token=tok)
check('diario sem revelacao as cegas (11.0): sem avaliar, outras=2 e contagem=2', s == 200 and j['minha'] is None and j['contagem'] == 2 and
      {o['de']['nome'] for o in j['outras']} == {'Vi', 'ota'}, j)
s, j = api('POST', '/diario', {'chave': AZK, 'itemId': az['Id'], 'titulo': az['Name'], 'estrelas': 4, 'frase': 'Bom demais.', 'com': [vid]}, tok)
check('POST /api/diario', s == 200 and j['estrelas'] == 4 and j['com'] == [vid], j)
s, j = api('GET', f'/diario/{AZK}', token=tok)
check('depois de avaliar, ve as outras', s == 200 and j['minha']['frase'] == 'Bom demais.' and j['contagem'] == 2 and
      {o['de']['nome'] for o in j['outras']} == {'Vi', 'ota'} and all({'de', 'estrelas', 'frase', 'texto', 'curtidas', 'euCurti'} <= set(o) for o in j['outras']))
check('estrelas 7 -> 400, frase > 140 -> 400', api('POST', '/diario', {'chave': AZK, 'estrelas': 7}, tok)[0] == 400 and
      api('POST', '/diario', {'chave': AZK, 'estrelas': None, 'frase': 'x' * 141}, tok)[0] == 400)
s, j = api('GET', '/diario', token=tok)
check('GET /api/diario -> as minhas', s == 200 and [r['chave'] for r in j] == [AZK])

# 8. nossa lista
s, j = api('POST', '/nossa-lista', {'com': vid, 'chave': PEDRA, 'itemId': 'p' * 32, 'titulo': 'Pedra Filosofal'}, tok)
check('POST /api/nossa-lista', s == 200 and j['com']['id'] == vid and j['itens'][0]['chave'] == PEDRA and j['itens'][0]['por']['id'] == uid, j and j.get('itens', [])[:1])
s, j = api('GET', '/nossa-lista', token=vtok)
check('a Vi ve a mesma lista (com = demo)', s == 200 and j[0]['com']['id'] == uid and PEDRA in [i['chave'] for i in j[0]['itens']])
s, j = api('POST', '/nossa-lista/progresso', {'com': uid, 'chave': PEDRA, 'seg': 4321.06}, vtok)
check('progresso conjunto', s == 200 and j['progresso'][PEDRA]['seg'] == 4321.1)
s, j = api('DELETE', '/nossa-lista', {'com': vid, 'chave': PEDRA}, tok)
check('DELETE /api/nossa-lista', s == 200 and PEDRA not in [i['chave'] for i in j['itens']])
check('com = si mesmo -> 400', api('POST', '/nossa-lista', {'com': uid, 'chave': PEDRA}, tok)[0] == 400)
check('Lu nao tem lista', api('GET', '/nossa-lista', token=ltok)[1] == [])

# 9.1 pedidos
s, j = api('POST', '/pedidos', {'titulo': 'Oppenheimer', 'ano': 2023, 'recado': 'Em IMAX se der'}, vtok)
pid = (j or {}).get('id')
check('POST /api/pedidos -> {id}', s == 200 and pid, j)
s, j = api('GET', '/pedidos', token=vtok)
check('Vi ve os seus (2)', s == 200 and sorted(p['titulo'] for p in j) == ['Duna', 'Oppenheimer'] and
      all(set(p) == {'id', 'de', 'titulo', 'ano', 'recado', 'tmdbId', 'status', 'resposta', 'criado', 'atualizado'} for p in j))
check('Lu nao ve pedidos dos outros', api('GET', '/pedidos', token=ltok)[1] == [])
check('PATCH sem ser admin -> 403', api('PATCH', f'/pedidos/{pid}', {'status': 'chegou'}, vtok)[0] == 403)
s, j = api('PATCH', f'/pedidos/{pid}', {'status': 'chegou', 'resposta': 'Ja esta na Capsula'}, tok)
check('PATCH admin', s == 200 and j['status'] == 'chegou' and j['resposta'] == 'Ja esta na Capsula')
check('status invalido -> 400', api('PATCH', f'/pedidos/{pid}', {'status': 'talvez'}, tok)[0] == 400)
check('quem pediu nao apaga depois de andar (403)', api('DELETE', f'/pedidos/{pid}', token=vtok)[0] == 403)
s, j = api('POST', '/pedidos', {'titulo': 'Amelie'}, vtok)
check('quem pediu apaga enquanto "pedido"', api('DELETE', f"/pedidos/{j['id']}", token=vtok)[0] == 200)
check('titulo vazio -> 400', api('POST', '/pedidos', {'titulo': ''}, vtok)[0] == 400)
check('/api/saga sem TMDB -> 404', api('GET', '/saga?tmdb=671', token=tok)[0] == 404)
check('rota desconhecida -> 404', api('GET', '/xyz', token=tok)[0] == 404)

# 11. Comunidade (comeca do exemplo: /mock/reset)
req('POST', '/mock/reset')
ztok, zid = login('Zeca')
ctok, cid_ = login('convidada')
s, f = api('GET', '/comunidade/feed?limite=100', token=tok)
its = (f or {}).get('itens', []) if s == 200 else []
tipos = [i['tipo'] for i in its]
check('feed de exemplo: 8 avaliou, 2 lista, viu de varias pessoas', s == 200 and tipos.count('avaliou') == 8 and tipos.count('lista') == 2 and
      tipos.count('viu') >= 20 and f['mais'] is False and len({i['de']['id'] for i in its}) == 4, (tipos.count('avaliou'), tipos.count('lista'), tipos.count('viu')))
check('feed: mais novos primeiro', [i['t'] for i in its] == sorted([i['t'] for i in its], reverse=True))
avs = [i['avaliacao'] for i in its if i['tipo'] == 'avaliou']
check('avaliacoes: com e sem texto, 1 com spoiler, 1 so coracao', sum(1 for a in avs if a['texto']) >= 3 and sum(1 for a in avs if not a['texto']) >= 3 and
      sum(1 for a in avs if a['spoiler']) == 1 and any(a['estrelas'] is None and a['curtiu'] for a in avs))
check('forma publica da avaliacao (11.2)', all(set(a) == {'de', 'chave', 'itemId', 'titulo', 'estrelas', 'curtiu', 'frase', 'texto', 'spoiler', 'vistoEm',
                                                           'revisto', 'criada', 'atualizada', 'curtidas', 'comentarios', 'euCurti'} for a in avs))
vius = [i for i in its if i['tipo'] == 'viu']
check('viu: campos e revistas', all(set(i) == {'tipo', 't', 'de', 'chave', 'itemId', 'titulo', 'revisto'} for i in vius) and any(i['revisto'] for i in vius))
absorvida = any(i['tipo'] == 'viu' and i['de']['nome'] == 'Vi' and i['chave'] == AZK for i in its)
check('a avaliacao absorve a sessao do mesmo dia', not absorvida)
s, p1 = api('GET', '/comunidade/feed?limite=10', token=tok)
s2, p2 = api('GET', f"/comunidade/feed?limite=10&antes={p1['itens'][-1]['t']}", token=tok)
check('feed paginado (antes/limite/mais)', s == s2 == 200 and len(p1['itens']) == 10 and p1['mais'] is True and
      [i['t'] for i in p2['itens']] == [i['t'] for i in its[10:20]])
check('limite=0 -> 400 limite', api('GET', '/comunidade/feed?limite=0', token=tok) == (400, {'error': 'limite'}))

s, pes = api('GET', '/comunidade/pessoas', token=vtok)
byn = {p['nome']: p for p in pes} if s == 200 else {}
check('pessoas: eu primeiro, com contagens', s == 200 and pes[0]['id'] == vid and {'ota', 'Zeca'} <= set(byn) and byn['Vi']['vistos'] == 9 and
      byn['Vi']['avaliacoes'] == 3 and byn['Vi']['listas'] == 1 and byn['ota']['ultimo']['chave'] == 'tmdb:569094' and
      all(set(p) == {'id', 'nome', 'vistos', 'noAno', 'avaliacoes', 'listas', 'ultimo'} for p in pes), [(p['nome'], p['vistos']) for p in pes])
check('pessoas: convidada fica fora', 'convidada' not in byn)

s, pf = api('GET', f'/comunidade/perfil/{vid}?limite=5', token=tok)
check('perfil da Vi: bio, 4 favoritos, numeros', s == 200 and pf['bio'] and len(pf['favoritos']) == 4 and pf['stats']['vistos'] == 9 and
      pf['stats']['media'] == 4.5 and pf['stats']['porEstrela'] == [0, 0, 0, 1, 1] and len(pf['stats']['porMes']) == 12 and
      isinstance(pf['stats']['horasNoAno'], int) and len(pf['diario']) == 5 and pf['mais'] is True, pf.get('stats'))
check('perfil: diario com avaliacao quando existe', any(d['avaliacao'] for d in pf['diario']) and
      all(set(d) == {'t', 'uid', 'chave', 'itemId', 'titulo', 'revisto', 'avaliacao'} for d in pf['diario']))
s, ra = api('GET', f'/comunidade/perfil/{vid}/avaliacoes', token=tok)
check('perfil/avaliacoes: as 3 da Vi', s == 200 and len(ra['itens']) == 3 and ra['mais'] is False)
check('perfil de quem nao existe -> 404', api('GET', '/comunidade/perfil/' + 'f' * 32, token=tok)[0] == 404)
s, pp = api('PUT', '/comunidade/perfil', {'bio': 'Linha 1\nLinha 2', 'favoritos': [{'chave': AZK, 'itemId': az['Id'], 'titulo': az['Name']}]}, ztok)
check('PUT perfil -> o proprio perfil', s == 200 and pp['pessoa']['id'] == zid and pp['bio'] == 'Linha 1\nLinha 2' and pp['favoritos'][0]['chave'] == AZK)
check('PUT perfil: bio 161 -> 400, 5 favoritos -> 400', api('PUT', '/comunidade/perfil', {'bio': 'x' * 161}, ztok)[1] == {'error': 'bio'} and
      api('PUT', '/comunidade/perfil', {'favoritos': [{'chave': f'tmdb:{i}'} for i in range(1, 6)]}, ztok)[1] == {'error': 'favoritos'})

s, fm = api('GET', f'/comunidade/filme/{AZK}', token=ztok)
vir = {v['de']['nome']: v['vezes'] for v in fm['viram']} if s == 200 else {}
check('filme: media, barras, avaliacoes por curtidas, quem viu, listas', s == 200 and fm['media'] == 4.5 and fm['total'] == 2 and
      fm['porEstrela'] == [0, 0, 0, 1, 1] and [a['de']['nome'] for a in fm['avaliacoes']] == ['Vi', 'ota'] and
      fm['avaliacoes'][0]['curtidas'] == 2 and vir.get('ota') == 2 and vir.get('Vi') == 1 and
      [l['titulo'] for l in fm['listas']] == ['Maratona Harry Potter'], fm and {k: fm[k] for k in ('media', 'total', 'porEstrela')})

s, av = api('GET', '/avisos', token=tok)
check('avisos do principal: 2 nao lidos (curtiu e comentou a lista)', s == 200 and av['naoLidos'] == 2 and
      [a['tipo'] for a in av['itens']] == ['comentou', 'curtiu'] and av['itens'][0]['titulo'] == 'Maratona Harry Potter', av)
s, av = api('GET', '/avisos', token=vtok)
check('avisos da Vi: 2 nao lidos', s == 200 and av['naoLidos'] == 2 and api('GET', '/estado', token=vtok)[1]['avisos'] == 2, av and av['naoLidos'])
s, av = api('GET', '/avisos', token=otok)
check('avisos do ota: 2 nao lidos e um respondeu (ja lido)', s == 200 and av['naoLidos'] == 2 and 'respondeu' in [a['tipo'] for a in av['itens']] and
      all(set(a) == {'tipo', 't', 'de', 'alvo', 'titulo', 'trecho'} for a in av['itens']))
check('POST /avisos/lidos zera', api('POST', '/avisos/lidos', {}, otok) == (200, {'ok': True}) and api('GET', '/avisos', token=otok)[1]['naoLidos'] == 0)

# resenha (11.2), curtir, comentarios
s, rz = api('POST', '/diario', {'chave': AZK, 'itemId': az['Id'], 'titulo': az['Name'], 'estrelas': 3, 'curtiu': True, 'texto': 'Bom.\nMas longo.',
                                'spoiler': False, 'vistoEm': '2026-11-01T22:00:00.000Z', 'revisto': True}, ztok)
check('POST /api/diario com texto, curtiu, vistoEm, revisto', s == 200 and rz['texto'] == 'Bom.\nMas longo.' and rz['curtiu'] is True and
      rz['vistoEm'] == '2026-11-01T22:00:00.000Z' and rz['revisto'] is True and rz['criada'] == rz['atualizada'], rz)
s, rz2 = api('POST', '/diario', {'chave': AZK, 'estrelas': 4}, ztok)
check('mandar de novo: campo ausente fica, criada fica', s == 200 and rz2['texto'] == 'Bom.\nMas longo.' and rz2['estrelas'] == 4 and rz2['criada'] == rz['criada'])
check('texto 4001 / spoiler nao-bool / vistoEm ruim -> 400', api('POST', '/diario', {'chave': AZK, 'texto': 'x' * 4001}, ztok)[1] == {'error': 'texto'} and
      api('POST', '/diario', {'chave': AZK, 'spoiler': 'sim'}, ztok)[1] == {'error': 'spoiler'} and
      api('POST', '/diario', {'chave': AZK, 'vistoEm': 'ontem'}, ztok)[1] == {'error': 'vistoEm'})
RZ = f'r:{AZK}:{zid}'
check('curtir a propria -> 400 proprio', api('POST', '/curtir', {'alvo': RZ}, ztok) == (400, {'error': 'proprio'}))
check('curtir liga e desliga', api('POST', '/curtir', {'alvo': RZ}, vtok) == (200, {'curtido': True, 'total': 1}) and
      api('POST', '/curtir', {'alvo': RZ}, vtok) == (200, {'curtido': False, 'total': 0}) and
      api('POST', '/curtir', {'alvo': RZ}, vtok)[1]['curtido'] is True)
check('curtir alvo que nao existe -> 404, alvo ruim -> 400', api('POST', '/curtir', {'alvo': 'l:naoexiste'}, vtok)[0] == 404 and
      api('POST', '/curtir', {'alvo': 'qualquer'}, vtok) == (400, {'error': 'alvo'}))
s, c1 = api('POST', '/comentarios', {'alvo': RZ, 'texto': 'Discordo!'}, vtok)
s2, c2 = api('POST', '/comentarios', {'alvo': RZ, 'texto': 'Eu também.'}, otok)
check('POST /api/comentarios -> o comentario', s == s2 == 200 and set(c1) == {'id', 'alvo', 'de', 'texto', 't'} and c1['de']['id'] == vid)
s, cs = api('GET', f'/comentarios?alvo={RZ}', token=ltok)
check('GET /api/comentarios em ordem de data', s == 200 and [c['texto'] for c in cs] == ['Discordo!', 'Eu também.'])
s, av = api('GET', '/avisos', token=vtok)
check('Vi recebe "respondeu" onde comentou', s == 200 and any(a['tipo'] == 'respondeu' and a['de']['nome'] == 'ota' and a['alvo'] == RZ for a in av['itens']))
check('comentario vazio -> 400 texto', api('POST', '/comentarios', {'alvo': RZ, 'texto': ' '}, vtok) == (400, {'error': 'texto'}))
check('apagar comentario: terceiro 403, dono do alvo apaga', api('DELETE', f"/comentarios/{c1['id']}", token=ltok)[0] == 403 and
      api('DELETE', f"/comentarios/{c1['id']}", token=ztok) == (200, {'ok': True}))
s, dz = api('GET', f'/diario/{AZK}', token=ltok)
check('GET /api/diario/:chave sem revelacao as cegas', s == 200 and dz['minha'] is None and dz['contagem'] == 3)
check('DELETE /api/diario/:chave leva curtidas e comentarios', api('DELETE', f'/diario/{AZK}', token=ztok) == (200, {'ok': True}) and
      api('GET', f'/comentarios?alvo={RZ}', token=vtok)[0] == 404 and api('DELETE', f'/diario/{AZK}', token=ztok)[0] == 404)

# listas
s, nl = api('POST', '/listas', {'titulo': 'Terror de domingo', 'descricao': 'Luz apagada.', 'numerada': True,
                                'filmes': [{'chave': AZK, 'itemId': az['Id'], 'titulo': az['Name'], 'nota': 'o lobisomem'}]}, ztok)
check('POST /api/listas -> a lista', s == 200 and nl['de']['id'] == zid and nl['qtd'] == 1 and nl['capas'] == [az['Id']] and nl['numerada'] is True and
      nl['filmes'][0]['nota'] == 'o lobisomem' and set(nl) == {'id', 'de', 'titulo', 'descricao', 'numerada', 'qtd', 'capas', 'curtidas',
                                                               'comentarios', 'euCurti', 'criada', 'atualizada', 'filmes'}, nl)
lid_ = nl['id'] if s == 200 else 'x'
check('listas: titulo vazio / 81 / nota 141 -> 400', api('POST', '/listas', {'titulo': ''}, ztok)[1] == {'error': 'titulo'} and
      api('POST', '/listas', {'titulo': 't' * 81}, ztok)[1] == {'error': 'titulo'} and
      api('POST', '/listas', {'titulo': 'x', 'filmes': [{'chave': AZK, 'nota': 'n' * 141}]}, ztok)[1] == {'error': 'nota'})
s, ls = api('GET', '/listas', token=vtok)
check('GET /api/listas: resumos, mais novas primeiro', s == 200 and ls[0]['id'] == lid_ and len(ls) == 3 and 'filmes' not in ls[0])
check('PUT so o dono (admin tambem nao)', api('PUT', f'/listas/{lid_}', {'titulo': 'x'}, vtok)[0] == 403 and
      api('PUT', f'/listas/{lid_}', {'titulo': 'x'}, otok)[0] == 403)
s, up = api('PUT', f'/listas/{lid_}', {'filmes': nl['filmes'] + [{'chave': PEDRA, 'itemId': 'p' * 32, 'titulo': 'Pedra'}]}, ztok)
check('PUT do dono com filmes inteiro', s == 200 and up['qtd'] == 2 and up['titulo'] == 'Terror de domingo')
s, fd = api('GET', '/comunidade/feed?limite=1', token=vtok)
check('lista nova no feed', s == 200 and fd['itens'][0]['tipo'] == 'lista' and fd['itens'][0]['lista']['id'] == lid_)
api('POST', '/curtir', {'alvo': f'l:{lid_}'}, vtok)
check('DELETE lista: terceiro 403, admin apaga', api('DELETE', f'/listas/{lid_}', token=vtok)[0] == 403 and
      api('DELETE', f'/listas/{lid_}', token=otok) == (200, {'ok': True}) and api('GET', f'/listas/{lid_}', token=vtok)[0] == 404)

# PESSOAS_OCULTAS
fora = [api('GET', '/comunidade/feed', token=ctok), api('GET', '/listas', token=ctok), api('POST', '/curtir', {'alvo': RZ}, ctok),
        api('GET', f'/comentarios?alvo={RZ}', token=ctok), api('GET', '/avisos', token=ctok)]
check('convidada: 403 oculta em toda a Comunidade', all(x == (403, {'error': 'oculta'}) for x in fora), fora[0])
s, ec = api('GET', '/estado', token=ctok)
check('convidada: estado sem pessoas e sem avisos', s == 200 and ec['pessoas'] == [] and ec['avisos'] == 0)

# ---------------------------------------------------------------- series (o que o app do iPhone pede, spec/telas.md T9-T12)
SERIES_FIELDS = 'Overview,Genres,ProductionYear,OfficialRating,CommunityRating,People,Studios,DateCreated,OriginalTitle,ChildCount,RecursiveItemCount,Status,EndDate'
s, _, b = req('GET', f'/jf/Items?userId={uid}&IncludeItemTypes=Series&Recursive=true&SortBy=DateCreated&SortOrder=Descending&Fields={SERIES_FIELDS}&EnableUserData=true', token=tok)
shows = json.loads(b)['Items'] if s == 200 else []
sf = shows[0] if shows else {}
check('series: "Sinal Fraco" (Type Series, ChildCount 2, Status)', s == 200 and len(shows) == 1 and sf.get('Name') == 'Sinal Fraco' and
      sf.get('Type') == 'Series' and sf.get('ChildCount') == 2 and sf.get('Status') == 'Continuing' and 'UserData' in sf, s)
sid = sf.get('Id', 'x')
s, _, b = req('GET', f'/jf/Items?userId={uid}&IncludeItemTypes=Movie&Recursive=true', token=tok)
check('series: a lista de filmes continua so com filmes', s == 200 and all(i.get('Type', 'Movie') == 'Movie' for i in json.loads(b)['Items']))
s, _, b = req('GET', f'/jf/Shows/{sid}/Seasons?userId={uid}&EnableUserData=true', token=tok)
seas = json.loads(b)['Items'] if s == 200 else []
check('GET /Shows/{id}/Seasons: Temporada 1 e 2', [x.get('IndexNumber') for x in seas] == [1, 2] and all(x['Type'] == 'Season' for x in seas), s)
EP_FIELDS = 'Overview,MediaSources,People,DateCreated,PremiereDate,RunTimeTicks'
s, _, b = req('GET', f'/jf/Shows/{sid}/Episodes?userId={uid}&Fields={EP_FIELDS}&EnableUserData=true', token=tok)
eps = json.loads(b)['Items'] if s == 200 else []
check('GET /Shows/{id}/Episodes: 5 episodios em ordem, com SeriesId/SeasonId/MediaSources',
      [(e.get('ParentIndexNumber'), e.get('IndexNumber')) for e in eps] == [(1, 1), (1, 2), (1, 3), (2, 1), (2, 2)] and
      all(e['Type'] == 'Episode' and e['SeriesId'] == sid and e.get('SeasonId') and e.get('MediaSources') for e in eps), s)
s2 = seas[1]['Id'] if len(seas) > 1 else 'x'
s, _, b = req('GET', f'/jf/Shows/{sid}/Episodes?userId={uid}&seasonId={s2}&Fields={EP_FIELDS}&EnableUserData=true', token=tok)
check('Episodes com seasonId (temporada 2) -> 2', s == 200 and [e['Name'] for e in json.loads(b)['Items']] == ['Frequência nova', 'Fim do sinal'])
s, _, b = req('GET', f'/jf/Users/{uid}/Items/Resume?IncludeItemTypes=Episode&MediaTypes=Video&Limit=20&Fields={EP_FIELDS}&EnableUserData=true', token=tok)
res_ep = json.loads(b)['Items'] if s == 200 else []
check('Resume com IncludeItemTypes=Episode: so T1:E2 (20 min)', s == 200 and len(res_ep) == 1 and res_ep[0]['ParentIndexNumber'] == 1 and
      res_ep[0]['IndexNumber'] == 2 and res_ep[0]['UserData']['PlaybackPositionTicks'] == 20 * 60 * 10_000_000, [e.get('Name') for e in res_ep])
s, _, b = req('GET', f'/jf/Users/{uid}/Items/Resume?IncludeItemTypes=Movie&Limit=20', token=tok)
check('Resume de filmes nao traz episodio', s == 200 and all(i.get('Type', 'Movie') == 'Movie' for i in json.loads(b)['Items']))
s, _, b = req('GET', f'/jf/Shows/NextUp?Limit=20&disableFirstEpisode=true&enableResumable=false&userId={uid}&Fields={EP_FIELDS}&EnableUserData=true', token=tok)
check('GET /Shows/NextUp (enableResumable=false): vazio enquanto T1:E2 esta pela metade', s == 200 and json.loads(b)['Items'] == [], s)
ep = {(e['ParentIndexNumber'], e['IndexNumber']): e['Id'] for e in eps}
s, _, b = req('GET', f'/jf/Items/{ep.get((1, 2), "x")}?userId={uid}', token=tok)
one = json.loads(b) if s == 200 else {}
check('GET /Items/{episodio}: SeriesName, numeros e ParentBackdropItemId', one.get('SeriesName') == 'Sinal Fraco' and one.get('IndexNumber') == 2 and
      one.get('ParentIndexNumber') == 1 and one.get('ParentBackdropItemId') == sid, s)
s, h, _ = req('GET', f'/jf/Items/{ep.get((2, 1), "x")}/Images/Primary?maxWidth=640&quality=85', token=tok)
check('cena do episodio (Images/Primary) -> imagem', s == 200 and h.get('Content-Type', '').startswith('image/'), s)
s, h, _ = req('GET', f'/jf/Items/{sid}/Images/Backdrop/0?maxWidth=1280&tag=tvbackdrop', token=tok)
check('fundo da serie (Images/Backdrop/0) -> imagem', s == 200 and h.get('Content-Type', '').startswith('image/'), s)
s, h, _ = req('GET', f'/jf/Items/{sid}/Images/Primary?maxWidth=300', token=tok)
check('poster da serie -> imagem', s == 200 and h.get('Content-Type', '').startswith('image/'), s)
s, _, b = req('POST', f'/jf/UserItems/{ep.get((1, 2), "x")}/UserData?userId={uid}', {'PlaybackPositionTicks': 0}, token=tok)
check('"Tirar de Continue assistindo": UserData PlaybackPositionTicks 0', s == 200 and json.loads(b).get('PlaybackPositionTicks') == 0, s)
s, _, b = req('GET', f'/jf/Users/{uid}/Items/Resume?IncludeItemTypes=Episode&MediaTypes=Video&Limit=20', token=tok)
check('...e o episodio sai do Resume', s == 200 and json.loads(b)['Items'] == [])
s, _, b = req('GET', f'/jf/Shows/NextUp?Limit=20&disableFirstEpisode=true&enableResumable=false&userId={uid}', token=tok)
check('...e o NextUp passa a dar T1:E2 (depois do T1:E1 visto)', s == 200 and [i['Id'] for i in json.loads(b)['Items']] == [ep.get((1, 2))])
s, _, b = req('POST', f'/jf/UserPlayedItems/{sid}?userId={uid}', token=tok)
check('marcar a serie como vista (UserPlayedItems na serie) -> 200', s == 200, s)
s, _, b = req('GET', f'/jf/Items?userId={uid}&IncludeItemTypes=Series&Recursive=true&EnableUserData=true', token=tok)
check('...UserData da serie: Played', s == 200 and json.loads(b)['Items'][0]['UserData'].get('Played') is True, s)
req('POST', '/mock/reset')

req('POST', '/mock/reset')
s, e = api('GET', '/estado', token=tok)
check('/mock/reset volta a API ao exemplo', s == 200 and LLL not in e['notas'] and len(e['pedidos']) == 1 and
      api('GET', '/historico', token=tok)[1] == [])
print(f'\n{len(fails)} falha(s)' if fails else '\nTudo certo.')
sys.exit(1 if fails else 0)
