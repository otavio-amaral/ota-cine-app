#!/usr/bin/env python3
"""Mock do Jellyfin para o OTA Cine (so biblioteca padrao do Python).

Serve, na mesma porta:
  /jf/...        API do Jellyfin (o que o app web e o app nativo usam), dados de fixtures/library.json
  /jf/SyncPlay/* SyncPlay do Jellyfin 12.4 (spec/syncplay-notas.md), /jf/GetUtcTime, WebSocket em /jf/socket
  /api/config    {"lanBase": "<origem>/jf"}   (como o servidor do Cine Capsula)
  /api/log       POST -> 204                  (diario do player web)
  /api/...       API da casa (spec/recursos.md) em memoria: estado, historico, convites, sala, notas, diario,
                 nossa-lista, pedidos (sem TMDB: tmdb=false) e a Comunidade (11: feed, pessoas, perfil, filme,
                 listas, curtir, comentarios, avisos)
  /mock/state    GET  -> estado atual (favoritos, posicoes)   /mock/reset POST -> volta ao estado inicial
  /              arquivos do app web (referencia-web/), que conversa com /jf

Uso:
  python tools/mockjf/server.py --port 8099 --host 0.0.0.0
Login: qualquer usuario e senha (senha "errada" devolve 401, para ver a tela de erro).
Cada nome e um usuario (Id derivado do nome); demo/teste/convidado sao o usuario principal (Id fixo).
"""
import argparse
import base64
import copy
import hashlib
import json
import os
import re
import socket
import struct
import sys
import threading
import time
import unicodedata
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qsl, unquote, urlsplit

HERE = os.path.dirname(os.path.abspath(__file__))
FIX = os.path.join(HERE, 'fixtures')
IMG = os.path.join(FIX, 'images')
VID = os.path.join(FIX, 'video')
DEFAULT_WEB = os.path.normpath(os.path.join(HERE, '..', '..', 'referencia-web'))

TOKEN = 'm0ckt0ken0a7ac1e00000000000000001'  # fixo: o CI pode semear o login direto
VERSION = '10.10.7'
TICKS = 10_000_000
GUID_EMPTY = '0' * 32
WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'

# Usuarios. Estes nomes sao o usuario principal (Id fixo do library.json, admin). O login "demo" (o do CI)
# sempre recebe o TOKEN fixo; os outros logins recebem um token novo a cada vez.
PRIMARY_NAMES = {'demo', 'teste', 'convidado'}
FIXED_TOKEN_NAMES = {'demo'}
ADMIN_NAMES = {'ota'}            # alem do principal
SEED_USERS = ['ota', 'Vi', 'Zeca']  # existem desde o inicio (aparecem em /Users/Public e em "pessoas")

# ProviderIds.Tmdb (ids do TMDB dos filmes de verdade) e capitulos, pela chave curta do ids.json
TMDB_IDS = {'pedra': '671', 'camara': '672', 'azkaban': '673', 'calice': '674', 'ordem': '675', 'enigma': '767',
            'reliquias1': '12444', 'reliquias2': '12445', 'cantiga': '695721', 'esperanca': '131634',
            'aranhaverso': '324857', 'atraves': '569094', 'devoradores': '687163', 'lalaland': '313369',
            'incendios': '46738'}
CHAPTER_ITEMS = {'azkaban': 12, 'aranhaverso': 10}

IMAGE_VARIANTS = {  # tipo -> [(largura, extensao)]
    'Primary': [(300, 'jpg'), (600, 'jpg')],
    'Backdrop': [(640, 'jpg'), (1280, 'jpg')],
    'Thumb': [(640, 'jpg')],
    'Logo': [(800, 'png')],
}
ASPECT = {'Primary': 1.5, 'Backdrop': 0.5625, 'Thumb': 0.5625, 'Logo': 0.3}

# campos que o Jellyfin devolve em listas mesmo sem pedir em Fields
BASE_KEYS = ['Name', 'ServerId', 'Id', 'PremiereDate', 'CriticRating', 'OfficialRating', 'ChannelId', 'CommunityRating',
             'RunTimeTicks', 'ProductionYear', 'IsFolder', 'Type', 'PrimaryImageAspectRatio', 'VideoType', 'ImageTags',
             'BackdropImageTags', 'ImageBlurHashes', 'LocationType', 'MediaType', 'HasSubtitles', 'Container',
             # séries/episódios (o Jellyfin manda esses sempre)
             'SeriesName', 'SeriesId', 'SeasonId', 'SeasonName', 'IndexNumber', 'ParentIndexNumber', 'Status', 'EndDate',
             'ParentBackdropItemId', 'ParentBackdropImageTags', 'SeriesPrimaryImageTag', 'ChildCount']
FIELD_KEYS = {'genres': ['Genres', 'GenreItems'], 'studios': ['Studios'], 'people': ['People'],
              'mediasources': ['MediaSources'], 'mediastreams': ['MediaStreams'], 'overview': ['Overview'],
              'taglines': ['Taglines'], 'datecreated': ['DateCreated'], 'originaltitle': ['OriginalTitle'],
              'path': ['Path'], 'sortname': ['SortName'], 'providerids': ['ProviderIds'], 'etag': ['Etag'],
              'chapters': ['Chapters'], 'tags': ['Tags'], 'parentid': ['ParentId'], 'width': ['Width'],
              'height': ['Height'], 'candelete': ['CanDelete'], 'candownload': ['CanDownload'],
              'externalurls': ['ExternalUrls'], 'remotetrailers': ['RemoteTrailers'],
              'productionlocations': ['ProductionLocations'], 'genreitems': ['GenreItems']}

STATIC_TYPES = {'.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
                '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.svg': 'image/svg+xml',
                '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp',
                '.webmanifest': 'application/manifest+json', '.ico': 'image/x-icon', '.txt': 'text/plain; charset=utf-8',
                '.woff2': 'font/woff2', '.ttf': 'font/ttf'}


def now_iso():
    return datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.%f0Z')


def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFD', str(s or '')) if unicodedata.category(c) != 'Mn').lower()


# como o PESSOAS_OCULTAS do server.js (padrao: convidada): ficam fora da Comunidade e recebem 403 {"error":"oculta"}
PESSOAS_OCULTAS = {norm(n).strip() for n in os.environ.get('PESSOAS_OCULTAS', 'convidada').split(',') if n.strip()}


def iso_ticks(t):
    """epoch (s, float) -> ISO 8601 UTC com 7 casas, como o Jellyfin (.0000000Z)."""
    sec = int(t // 1)
    frac = int(round((t - sec) * 1e7))
    if frac >= 10 ** 7:
        sec, frac = sec + 1, frac - 10 ** 7
    return datetime.fromtimestamp(sec, timezone.utc).strftime('%Y-%m-%dT%H:%M:%S') + '.%07dZ' % frac


def iso_ms(t=None):
    """epoch -> ISO 8601 UTC com 3 casas, como o toISOString() do Node (datas da /api)."""
    ms = int(round((time.time() if t is None else t) * 1000))
    sec, ms = divmod(ms, 1000)
    return datetime.fromtimestamp(sec, timezone.utc).strftime('%Y-%m-%dT%H:%M:%S') + '.%03dZ' % ms


ISO_RE = re.compile(r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:[.,](\d+))?(Z|[+-]\d{2}:?\d{2})?$', re.I)


def parse_iso(s):
    """ISO 8601 (1 a 7+ casas, Z ou +hh:mm) -> epoch float, ou None."""
    m = ISO_RE.match(str(s or '').strip())
    if not m:
        return None
    try:
        t = datetime(*map(int, m.groups()[:6]), tzinfo=timezone.utc).timestamp()
    except ValueError:
        return None
    if m.group(7):
        t += int(m.group(7)[:7].ljust(7, '0')) / 1e7
    tz = (m.group(8) or 'Z').upper()
    if tz != 'Z':
        sign = 1 if tz[0] == '+' else -1
        t -= sign * (int(tz[1:3]) * 3600 + int(tz[-2:]) * 60)
    return t


def guid_n(s):
    return str(s or '').replace('-', '').replace('{', '').replace('}', '').lower()


class Library:
    def __init__(self, path):
        with open(path, encoding='utf-8') as fh:
            self.raw = json.load(fh)
        self.server_id = self.raw['ServerId']
        self.server_name = self.raw['ServerName']
        self.user_id = self.raw['UserId']
        self.items = {it['Id']: it for it in self.raw['Items']}
        self.order = [it['Id'] for it in self.raw['Items']]
        self.people = self.raw['People']
        self.lock = threading.Lock()
        self.user_name = 'Convidado'
        self._enrich()
        self._add_tv()
        self.reset()

    def _add_tv(self):
        """Uma série de teste (spec/telas.md §2.16): 2 temporadas, 5 episódios.
        Imagens emprestadas de filmes (img_alias); vídeo é o mesmo test.mp4 dos filmes."""
        mid = lambda s: hashlib.md5(('tv:' + s).encode()).hexdigest()
        movies = [self.items[i] for i in self.order]
        base = movies[0]
        poster = next((m for m in movies if 'Devoradores' in m['Name']), base)
        sid = mid('serie')
        self.img_alias = {sid: (poster['Id'], {})}
        self.tv_order, self.tv_seed = [sid], {}
        people = copy.deepcopy(poster.get('People', [])[:8])
        self.items[sid] = {
            'Name': 'Sinal Fraco', 'OriginalTitle': 'Sinal Fraco', 'SortName': 'sinal fraco', 'ServerId': self.server_id,
            'Id': sid, 'Type': 'Series', 'IsFolder': True, 'MediaType': 'Unknown', 'LocationType': 'FileSystem',
            'Overview': 'Numa cidade do interior, uma rádio comunitária começa a captar uma transmissão que '
                        'parece vir do futuro. Ninguém acredita na locutora, até as previsões darem certo.',
            'Genres': ['Drama', 'Mistério'], 'ProductionYear': 2024, 'PremiereDate': '2024-03-01T00:00:00.0000000Z',
            'EndDate': '2025-05-02T00:00:00.0000000Z', 'Status': 'Continuing', 'OfficialRating': '14',
            'CommunityRating': 7.9, 'ChildCount': 2, 'RecursiveItemCount': 5, 'DateCreated': '2026-12-08T22:00:00.0000000Z',
            'People': people, 'Studios': [{'Name': 'Rede Cápsula', 'Id': mid('studio')}],
            'ImageTags': {'Primary': 'tvposter'}, 'BackdropImageTags': ['tvbackdrop'], 'ProviderIds': {'Tmdb': '990001'},
            'Taglines': [],
        }
        plan = {1: ['A primeira transmissão', 'Estática', 'Quem está ouvindo?'], 2: ['Frequência nova', 'Fim do sinal']}
        ms0 = base['MediaSources'][0]
        k = 0
        for sn, names in plan.items():
            snid = mid(f'season{sn}')
            self.img_alias[snid] = (poster['Id'], {})
            self.items[snid] = {
                'Name': f'Temporada {sn}', 'ServerId': self.server_id, 'Id': snid, 'Type': 'Season', 'IsFolder': True,
                'IndexNumber': sn, 'SeriesId': sid, 'SeriesName': 'Sinal Fraco', 'ParentId': sid, 'ChildCount': len(names),
                'ProductionYear': 2023 + sn, 'ImageTags': {}, 'BackdropImageTags': [], 'SeriesPrimaryImageTag': 'tvposter',
                'LocationType': 'FileSystem', 'MediaType': 'Unknown',
            }
            for en, name in enumerate(names, 1):
                eid = mid(f's{sn}e{en}')
                still = movies[(k * 3 + 1) % len(movies)]
                self.img_alias[eid] = (still['Id'], {'Primary': 'Thumb'})
                ms = copy.deepcopy(ms0)
                ms['Id'] = eid
                ms['Name'] = f'Sinal Fraco S{sn:02d}E{en:02d}'
                ms['Path'] = f'/media/Series/Sinal Fraco (2024)/Season {sn:02d}/Sinal Fraco S{sn:02d}E{en:02d}.mp4'
                rt = (44 + en) * 60 * TICKS
                ms['RunTimeTicks'] = rt
                self.items[eid] = {
                    'Name': name, 'ServerId': self.server_id, 'Id': eid, 'Type': 'Episode', 'IsFolder': False,
                    'MediaType': 'Video', 'LocationType': 'FileSystem', 'Container': 'mp4',
                    'IndexNumber': en, 'ParentIndexNumber': sn, 'SeasonId': snid, 'SeasonName': f'Temporada {sn}',
                    'SeriesId': sid, 'SeriesName': 'Sinal Fraco', 'ParentId': snid,
                    'Overview': f'Episódio {en} da temporada {sn}. A rádio capta mais um aviso, e a locutora '
                                'precisa decidir em quem confiar antes que o sinal caia de novo.',
                    'RunTimeTicks': rt, 'ProductionYear': 2023 + sn,
                    'PremiereDate': f'{2023 + sn}-0{2 + sn}-{en * 7:02d}T00:00:00.0000000Z',
                    'DateCreated': '2026-12-08T22:00:00.0000000Z', 'CommunityRating': 7.5 + en / 10,
                    'ImageTags': {'Primary': f'still{k}'}, 'BackdropImageTags': [],
                    'ParentBackdropItemId': sid, 'ParentBackdropImageTags': ['tvbackdrop'], 'SeriesPrimaryImageTag': 'tvposter',
                    'MediaSources': [ms], 'MediaStreams': copy.deepcopy(ms0.get('MediaStreams', [])),
                    'People': people[:4], 'ProviderIds': {}, 'VideoType': 'VideoFile', 'HasSubtitles': base.get('HasSubtitles'),
                }
                self.tv_order.append(eid)
                k += 1
        s1 = [mid(f's1e{n}') for n in (1, 2, 3)]
        # S1E1 visto anteontem; S1E2 parado em 20 min ontem -> "Continuar T1:E2"
        self.tv_seed[s1[0]] = {'Played': True, 'PlayCount': 1, 'PlaybackPositionTicks': 0, 'IsFavorite': False,
                               'LastPlayedDate': iso_ticks(time.time() - 2 * 86400)}
        self.tv_seed[s1[1]] = {'Played': False, 'PlayCount': 0, 'PlaybackPositionTicks': 20 * 60 * TICKS, 'IsFavorite': False,
                               'LastPlayedDate': iso_ticks(time.time() - 86400)}

    def episodes_of(self, sid, season_id=None, season=None):
        out = [i for i in self.tv_order if self.items[i].get('Type') == 'Episode' and self.items[i].get('SeriesId') == sid]
        if season_id:
            out = [i for i in out if self.items[i].get('SeasonId') == season_id]
        if season is not None:
            out = [i for i in out if self.items[i].get('ParentIndexNumber') == season]
        return sorted(out, key=lambda i: (self.items[i].get('ParentIndexNumber') or 0, self.items[i].get('IndexNumber') or 0))

    def seasons_of(self, sid):
        return sorted([i for i, it in self.items.items() if it.get('Type') == 'Season' and it.get('SeriesId') == sid],
                      key=lambda i: self.items[i].get('IndexNumber') or 0)

    def _enrich(self):
        """ProviderIds.Tmdb e Chapters que o library.json ainda nao traz (nao muda o arquivo)."""
        for short, iid in (self.raw.get('Ids') or {}).items():
            it = self.items.get(iid)
            if not it:
                continue
            pids = it.get('ProviderIds')
            if not isinstance(pids, dict):
                pids = it['ProviderIds'] = {}
            if 'Tmdb' not in pids and short in TMDB_IDS:
                pids['Tmdb'] = TMDB_IDS[short]
            n = CHAPTER_ITEMS.get(short)
            if n and not it.get('Chapters') and it.get('RunTimeTicks'):
                step = it['RunTimeTicks'] // n // TICKS * TICKS
                it['Chapters'] = [{'StartPositionTicks': k * step, 'Name': f'Capítulo {k + 1:02d}',
                                   'ImageDateModified': '0001-01-01T00:00:00.0000000Z'} for k in range(n)]

    def chave(self, iid):
        """Chave do filme (spec/recursos.md 0.1)."""
        t = ((self.items.get(iid) or {}).get('ProviderIds') or {}).get('Tmdb')
        return f'tmdb:{t}' if t else f'item:{iid}'

    def short_id(self, short):
        return (self.raw.get('Ids') or {}).get(short)

    def reset(self):
        with self.lock:
            self.userdata = copy.deepcopy(self.raw['UserData'])
            self.userdata.update(copy.deepcopy(getattr(self, 'tv_seed', {})))

    def ud(self, iid):
        u = dict(self.userdata.get(iid) or {'PlaybackPositionTicks': 0, 'PlayCount': 0, 'IsFavorite': False, 'Played': False})
        u['Key'] = iid
        u['ItemId'] = iid
        it = self.items.get(iid, {})
        if it.get('Type') in ('Series', 'Season'):   # série/temporada: contagem dos episódios
            eps = self.episodes_of(it['SeriesId'] if it['Type'] == 'Season' else iid, it['Id'] if it['Type'] == 'Season' else None)
            unplayed = sum(1 for e in eps if not (self.userdata.get(e) or {}).get('Played'))
            u['UnplayedItemCount'] = unplayed
            u['Played'] = bool(eps) and unplayed == 0
            u['PlaybackPositionTicks'] = 0
        rt = self.items.get(iid, {}).get('RunTimeTicks')
        if u.get('PlaybackPositionTicks') and rt:
            u['PlayedPercentage'] = round(u['PlaybackPositionTicks'] / rt * 100, 4)
        return u

    def set_ud(self, iid, **kw):
        with self.lock:
            u = self.userdata.setdefault(iid, {'PlaybackPositionTicks': 0, 'PlayCount': 0, 'IsFavorite': False, 'Played': False})
            u.update(kw)
        return self.ud(iid)

    def dto(self, iid, fields=None, user_data=True):
        """fields=None -> item completo (GET de um item); senao so os campos base + os pedidos."""
        it = self.items[iid]
        if fields is None:
            out = copy.deepcopy(it)
        else:
            out = {k: copy.deepcopy(it[k]) for k in BASE_KEYS if k in it}
            for f in fields:
                for k in FIELD_KEYS.get(f.lower(), [f]):
                    if k in it:
                        out[k] = copy.deepcopy(it[k])
        if user_data:
            out['UserData'] = self.ud(iid)
        return out

    def public_user(self, u):
        """Como um item de GET /Users/Public."""
        return {'Name': u['name'], 'ServerId': self.server_id, 'Id': u['id'], 'HasPassword': True,
                'HasConfiguredPassword': True, 'HasConfiguredEasyPassword': False, 'EnableAutoLogin': False,
                'LastLoginDate': now_iso(), 'LastActivityDate': now_iso()}

    def user(self, u=None):
        """UserDto completo; u = conta (Accounts); sem conta = usuario principal."""
        u = u or {'id': self.user_id, 'name': self.user_name, 'admin': True, 'sync': 'CreateAndJoinGroups'}
        return {
            'Name': u['name'], 'ServerId': self.server_id, 'Id': u['id'], 'HasPassword': True,
            'HasConfiguredPassword': True, 'HasConfiguredEasyPassword': False, 'EnableAutoLogin': False,
            'LastLoginDate': now_iso(), 'LastActivityDate': now_iso(),
            'Configuration': {'AudioLanguagePreference': 'por', 'PlayDefaultAudioTrack': True, 'SubtitleLanguagePreference': 'por',
                              'DisplayMissingEpisodes': False, 'GroupedFolders': [], 'SubtitleMode': 'Default',
                              'DisplayCollectionsView': False, 'EnableLocalPassword': False, 'OrderedViews': [],
                              'LatestItemsExcludes': [], 'MyMediaExcludes': [], 'HidePlayedInLatest': True,
                              'RememberAudioSelections': True, 'RememberSubtitleSelections': True, 'EnableNextEpisodeAutoPlay': True},
            'Policy': {'IsAdministrator': bool(u['admin']), 'IsHidden': False, 'IsDisabled': False, 'EnableUserPreferenceAccess': True,
                       'EnableRemoteControlOfOtherUsers': False, 'EnableSharedDeviceControl': True, 'EnableRemoteAccess': True,
                       'EnableLiveTvManagement': True, 'EnableLiveTvAccess': True, 'EnableMediaPlayback': True,
                       'EnableAudioPlaybackTranscoding': True, 'EnableVideoPlaybackTranscoding': True,
                       'EnablePlaybackRemuxing': True, 'EnableContentDeletion': False, 'EnableContentDownloading': True,
                       'EnableAllDevices': True, 'EnableAllChannels': True, 'EnableAllFolders': True,
                       'EnablePublicSharing': True, 'AuthenticationProviderId': 'Jellyfin.Server.Implementations.Users.DefaultAuthenticationProvider',
                       'PasswordResetProviderId': 'Jellyfin.Server.Implementations.Users.DefaultPasswordResetProvider',
                       'SyncPlayAccess': u['sync']},
        }


# ================================================================ usuarios
def user_id_for(name):
    return hashlib.md5(('mockjf-user:' + norm(name).strip()).encode('utf-8')).hexdigest()


class Accounts:
    """Usuarios e tokens. Cada nome (sem acento/caixa) e um usuario; cada login gera um token novo,
    menos o "demo" (TOKEN fixo). O TOKEN fixo vale sempre, para o usuario principal."""

    def __init__(self, lib):
        self.lib = lib
        self.lock = threading.Lock()
        self.users = {}    # id -> {'id', 'name', 'admin', 'sync'}
        self.tokens = {}   # token -> {'uid', 'Client', 'Device', 'DeviceId', 'Version'}
        self.users[lib.user_id] = {'id': lib.user_id, 'name': lib.user_name, 'admin': True, 'sync': 'CreateAndJoinGroups'}
        self.tokens[TOKEN] = {'uid': lib.user_id, 'Client': '', 'Device': '', 'DeviceId': '', 'Version': ''}
        for n in SEED_USERS:
            self.register(n)

    @staticmethod
    def _sync_for(name):
        k = re.sub(r'[^a-z0-9]', '', norm(name))
        # "semsync..." / "nosync..." = SyncPlayAccess None (spec 2.6)
        return 'None' if k.startswith('semsync') or k.startswith('nosync') else 'CreateAndJoinGroups'

    def register(self, name):
        n = norm(name).strip()
        with self.lock:
            if n in PRIMARY_NAMES:
                u = self.users[self.lib.user_id]
                u['name'] = self.lib.user_name = name   # como antes: o nome digitado vira o User.Name
                return u
            uid = user_id_for(name)
            u = self.users.get(uid)
            if not u:   # como no Jellyfin, o nome guardado fica (o login nao muda a caixa)
                u = self.users[uid] = {'id': uid, 'name': name, 'admin': n in ADMIN_NAMES, 'sync': self._sync_for(name)}
            return u

    def login(self, name, meta):
        u = self.register(name)
        tok = TOKEN if norm(name).strip() in FIXED_TOKEN_NAMES else uuid.uuid4().hex
        with self.lock:
            self.tokens[tok] = {'uid': u['id'], 'Client': meta.get('Client', ''), 'Device': meta.get('Device', ''),
                                'DeviceId': meta.get('DeviceId', ''), 'Version': meta.get('Version', '')}
        return u, tok

    def for_token(self, tok, strict=False):
        """token -> conta. Token desconhecido: usuario principal (o mock sempre aceitou qualquer token),
        ou None com --strict-auth."""
        if not tok:
            return None
        with self.lock:
            t = self.tokens.get(tok)
            if t:
                return self.users.get(t['uid'])
            return None if strict else self.users[self.lib.user_id]

    def device(self, tok):
        with self.lock:
            return dict(self.tokens.get(tok) or {})

    def get(self, uid):
        with self.lock:
            return self.users.get(guid_n(uid))

    def all(self):
        with self.lock:
            return list(self.users.values())

    def ref(self, uid):
        u = self.get(uid)
        return {'id': uid, 'nome': u['name'] if u else '?'}


# ================================================================ API da casa (spec/recursos.md)
class ApiError(Exception):
    def __init__(self, status, code):
        super().__init__(code)
        self.status, self.code = status, code


CHAVE_RE = re.compile(r'^(tmdb:\d+|item:[0-9a-f]{32})$')


class Casa:
    STATUS = ('pedido', 'vou_buscar', 'chegou', 'nao_achei')
    SALA_TIPOS = ('pronto', 'contagem', 'pausa', 'carregando', 'saiu')
    CONVITE_VALIDADE = 3 * 3600
    SALA_VIDA = 6 * 3600

    def __init__(self, lib, accounts):
        self.lib, self.acc = lib, accounts
        self.lock = threading.RLock()
        self.last_n = 0
        self.reset()

    # ------------------------------------------------ estado inicial
    def reset(self):
        with self.lock:
            self.historico = []   # linhas do historico.jsonl
            self.convites = {}    # id -> convite
            self.salas = {}       # grupoId -> {'eventos': [], 'ultimo': epoch}
            self.notas = {}       # chave -> nota
            self.diario = {}      # (uid, chave) -> avaliacao
            self.nossa = {}       # 'uidA|uidB' (ordenado) -> {'itens': [], 'progresso': {}}
            self.pedidos = {}     # id -> pedido
            self.seed_sessoes = []  # 11.1 vistos "importados" de exemplo: {uid, iid, t}
            self.perfis = {}      # uid -> {bio, favoritos}
            self.listas = {}      # id -> lista
            self.curtidas = {}    # alvo -> {uid: t}
            self.comentarios = []  # [{id, alvo, de, texto, t}]
            self.lidos = {}       # uid -> lidoAte
            self._seed()
            self._seed_comunidade()

    def _seed(self):
        lib, acc = self.lib, self.acc
        ota, vi, eu = user_id_for('ota'), user_id_for('Vi'), lib.user_id
        ago = lambda d: iso_ms(time.time() - d * 86400)  # noqa: E731
        az, ara, dev, lll = (lib.short_id(k) for k in ('azkaban', 'aranhaverso', 'devoradores', 'lalaland'))
        if az in lib.items:
            self.notas[lib.chave(az)] = {
                'texto': 'O favorito da casa. Repare no relógio de Hogwarts: ele marca o tempo da história inteira.',
                'posCreditos': None, 'chegada': 'chegou a pedido da Vi', 'autor': acc.ref(ota), 'atualizado': ago(20),
                'itemId': az, 'titulo': lib.items[az]['Name']}
            for uid, est, frase, d in ((vi, 5, 'O Bicuço merecia um filme só dele.', 12), (ota, 4, 'A melhor trilha da saga.', 30)):
                self.diario[(uid, lib.chave(az))] = {'chave': lib.chave(az), 'itemId': az, 'titulo': lib.items[az]['Name'],
                                                     'estrelas': est, 'frase': frase, 'com': [], 'em': ago(d)}
        if ara in lib.items:
            rt = lib.items[ara].get('RunTimeTicks') or 0
            self.notas[lib.chave(ara)] = {
                'texto': 'Fica até o fim: depois dos créditos tem uma cena que vale o ingresso.',
                'posCreditos': round(max(0, rt / TICKS - 85), 1), 'chegada': None, 'autor': acc.ref(ota),
                'atualizado': ago(9), 'itemId': ara, 'titulo': lib.items[ara]['Name']}
        for k in [k for k, v in self.notas.items()]:
            self.notas[k] = {f: v for f, v in self.notas[k].items() if v is not None}
        pid = 'p' + hashlib.md5(b'seed-duna').hexdigest()[:15]
        self.pedidos[pid] = {'id': pid, 'de': acc.ref(vi), 'titulo': 'Duna', 'ano': 2021,
                             'recado': 'Vi o trailer e fiquei curiosa. Dá para ver no telão?', 'tmdbId': 438631,
                             'status': 'vou_buscar', 'resposta': 'Achei em 4K, chega no fim de semana.',
                             'criado': ago(3), 'atualizado': ago(1)}
        par = self._par(eu, vi)
        lista = self.nossa.setdefault(par, {'itens': [], 'progresso': {}})
        for iid, por, d in ((dev, vi, 6), (lll, eu, 15)):
            if iid in lib.items:
                lista['itens'].append({'chave': lib.chave(iid), 'itemId': iid, 'titulo': lib.items[iid]['Name'],
                                       'por': acc.ref(por), 'em': ago(d)})
        if dev in lib.items:
            lista['progresso'][lib.chave(dev)] = {'seg': 4320.0, 'em': ago(2)}

    def _seed_comunidade(self):
        """11.5: 3 pessoas (ota, Vi, Zeca) + o usuario principal, ~30 sessoes nos ultimos meses (com revistas),
        8 avaliacoes (com e sem texto, 1 com spoiler), 2 listas, curtidas, comentarios e 2 avisos nao lidos para
        ota, Vi e o principal."""
        lib = self.lib
        ota, vi, zeca, eu = user_id_for('ota'), user_id_for('Vi'), user_id_for('Zeca'), lib.user_id
        agora = time.time()
        t = lambda d: agora - d * 86400  # noqa: E731
        ids = {k: lib.short_id(k) for k in TMDB_IDS}
        ok = lambda k: ids.get(k) in lib.items  # noqa: E731
        h = lambda x: hashlib.md5(x.encode()).hexdigest()[:15]  # noqa: E731
        sess = {
            ota: [('pedra', 120), ('camara', 110), ('azkaban', 95), ('calice', 80), ('lalaland', 60), ('incendios', 45),
                  ('azkaban', 30), ('devoradores', 20), ('aranhaverso', 9), ('atraves', 2)],
            vi: [('pedra', 100), ('lalaland', 75), ('cantiga', 50), ('esperanca', 40), ('aranhaverso', 33), ('atraves', 25),
                 ('lalaland', 15), ('azkaban', 12), ('incendios', 3), ('ordem', 1)],
            zeca: [('pedra', 140), ('camara', 130), ('azkaban', 125), ('calice', 70), ('esperanca', 55), ('cantiga', 28),
                   ('aranhaverso', 18), ('lalaland', 8), ('aranhaverso', 4), ('enigma', 0.5)],
        }
        self.seed_sessoes = [{'uid': u, 'iid': ids[k], 't': t(d)} for u, lst in sess.items() for k, d in lst if ok(k)]

        def aval(uid, k, d, estrelas, frase=None, texto=None, curtiu=False, spoiler=False, revisto=False):
            if not ok(k):
                return
            iid = ids[k]
            ch = lib.chave(iid)
            cri = iso_ms(t(d) + 3600)
            self.diario[(uid, ch)] = {'chave': ch, 'itemId': iid, 'titulo': lib.items[iid]['Name'], 'estrelas': estrelas,
                                      'frase': frase, 'com': [], 'em': cri, 'texto': texto, 'spoiler': spoiler, 'curtiu': curtiu,
                                      'vistoEm': iso_ms(t(d)), 'revisto': revisto, 'criada': cri, 'atualizada': cri, '_feed': cri}
        aval(vi, 'azkaban', 12, 5, frase='O Bicuço merecia um filme só dele.', curtiu=True,
             texto='A virada do vira-tempo é a melhor meia hora da saga inteira.\n\nE o Bicuço merecia um filme só dele.')
        aval(ota, 'azkaban', 30, 4, frase='A melhor trilha da saga.', revisto=True)
        aval(ota, 'incendios', 45, 5, curtiu=True, spoiler=True,
             texto='Saí sem conseguir falar. A cena da piscina no fim muda tudo o que veio antes, e a carta da mãe fecha '
                   'a história de um jeito que eu não esperava.')
        aval(vi, 'lalaland', 15, 4, revisto=True, texto='Revi só pela cena do planetário e chorei no epílogo de novo.')
        aval(zeca, 'aranhaverso', 4, 5, curtiu=True, revisto=True, texto='Cada quadro parece uma página de gibi. Melhor animação que já vi.')
        aval(zeca, 'cantiga', 28, 3)
        aval(vi, 'incendios', 3, None, curtiu=True)
        aval(ota, 'atraves', 2, 4, frase='Quero a parte 3 ontem.')

        def lista(lid, uid, titulo, desc, numerada, ks, d, notas=None):
            filmes = [{'chave': lib.chave(ids[k]), 'itemId': ids[k], 'titulo': lib.items[ids[k]]['Name'],
                       'nota': (notas or {}).get(k)} for k in ks if ok(k)]
            self.listas[lid] = {'id': lid, 'de': uid, 'titulo': titulo, 'descricao': desc, 'numerada': numerada,
                                'filmes': filmes, 'criada': iso_ms(t(d)), 'atualizada': iso_ms(t(d))}
        l_vi, l_eu = 'l' + h('seed-lista-vi'), 'l' + h('seed-lista-principal')
        lista(l_vi, vi, 'Para chorar no sofá', 'Lenço do lado. Sem julgamentos.', False,
              ['lalaland', 'incendios', 'esperanca', 'atraves'], 7, {'lalaland': 'o epílogo!'})
        lista(l_eu, eu, 'Maratona Harry Potter', 'Um por sábado, na ordem.', True,
              ['pedra', 'camara', 'azkaban', 'calice', 'ordem', 'enigma', 'reliquias1', 'reliquias2'], 20)

        r = lambda uid, k: f'r:{lib.chave(ids[k])}:{uid}'  # noqa: E731

        def curtir(alvo, uid, d):
            self.curtidas.setdefault(alvo, {})[uid] = iso_ms(t(d))

        def comentar(alvo, uid, texto, d):
            self.comentarios.append({'id': 'c' + h(f'{alvo}|{uid}|{d}'), 'alvo': alvo, 'de': uid, 'texto': texto, 't': iso_ms(t(d))})
        if all(ok(k) for k in ('azkaban', 'lalaland', 'incendios')):
            curtir(r(vi, 'azkaban'), ota, 10)
            curtir(f'l:{l_vi}', ota, 6)
            comentar(r(vi, 'lalaland'), ota, 'Essa cena do planetário!', 3.0)
            comentar(r(vi, 'lalaland'), vi, 'Né? Chorei de novo.', 2.9)       # ota: "respondeu" (ja lido)
            curtir(r(vi, 'azkaban'), zeca, 1.0)                                  # Vi: 2 nao lidos
            curtir(r(vi, 'lalaland'), ota, 0.9)
            curtir(r(ota, 'incendios'), vi, 0.6)                                 # ota: 2 nao lidos
            comentar(r(ota, 'incendios'), zeca, 'Ainda não vi, não conta nada!', 0.5)
            curtir(f'l:{l_eu}', zeca, 0.4)                                       # principal: 2 nao lidos
            comentar(f'l:{l_eu}', vi, 'Topo! Sábado que vem?', 0.3)
        self.lidos = {vi: iso_ms(t(2.5)), ota: iso_ms(t(2.0))}

        def fav(k):
            return {'chave': lib.chave(ids[k]), 'itemId': ids[k], 'titulo': lib.items[ids[k]]['Name']}
        self.perfis = {
            vi: {'bio': 'Musical, choro fácil e Harry Potter no inverno.', 'favoritos': [fav(k) for k in ('lalaland', 'azkaban', 'incendios', 'atraves') if ok(k)]},
            ota: {'bio': 'Curador da Cápsula. Se não está aqui, peça.', 'favoritos': [fav(k) for k in ('azkaban', 'incendios', 'aranhaverso') if ok(k)]},
        }

    # ------------------------------------------------ util
    @staticmethod
    def _par(a, b):
        return '|'.join(sorted([a, b]))

    def _now_n(self):
        self.last_n = max(int(time.time() * 1000), self.last_n + 1)
        return self.last_n

    @staticmethod
    def _str(v, maxlen, code, required=False):
        if v is None or v == '':
            if required:
                raise ApiError(400, code)
            return None
        if not isinstance(v, (str, int, float)) or isinstance(v, bool):
            raise ApiError(400, code)
        v = str(v).strip()
        if len(v) > maxlen:
            raise ApiError(400, code)
        if not v and required:
            raise ApiError(400, code)
        return v or None

    @staticmethod
    def _num(v, code, lo=None, hi=None, integer=False):
        if v is None or v == '':
            return None
        if isinstance(v, bool) or not isinstance(v, (int, float, str)):
            raise ApiError(400, code)
        try:
            x = float(v)
        except (TypeError, ValueError):
            raise ApiError(400, code)
        if x != x or x in (float('inf'), float('-inf')):
            raise ApiError(400, code)
        if integer:
            if x != int(x):
                raise ApiError(400, code)
            x = int(x)
        if (lo is not None and x < lo) or (hi is not None and x > hi):
            raise ApiError(400, code)
        return x

    def _chave(self, v):
        v = str(v or '').strip()
        if not CHAVE_RE.match(v):
            raise ApiError(400, 'chave')
        return v

    def _other(self, me, uid):
        u = self.acc.get(uid) if uid else None
        if not u or u['id'] == me['id']:
            raise ApiError(400, 'com')
        return u

    # ------------------------------------------------ 1. historico
    def hist(self, user, ev, item, pos=None, dev=''):
        if not user:
            return
        line = {'t': iso_ms(), 'uid': user['id'], 'nome': user['name'], 'ev': ev, 'item': item}
        if pos is not None:
            line['pos'] = round(pos, 1)
        line['dev'] = dev or ''
        with self.lock:
            self.historico.append(line)
            del self.historico[:-20000]

    def historico_de(self, me):
        with self.lock:
            return [l for l in reversed(self.historico) if l['uid'] == me['id']][:2000]

    # ------------------------------------------------ 0.6 estado
    def eu(self, me):
        return {'id': me['id'], 'nome': me['name'], 'admin': bool(me['admin'])}

    def estado(self, me):
        with self.lock:
            fora = self.oculta(me)
            return {'eu': self.eu(me),
                    'pessoas': [] if fora else [{'id': u['id'], 'nome': u['name']} for u in self.acc.all()
                                                if u['id'] != me['id'] and not self.oculta(u)],
                    'notas': copy.deepcopy(self.notas),
                    'nossaLista': self.nossa_lista(me),
                    'pedidos': self.pedidos_de(me),
                    'convites': self.convites_de(me)['recebidos'],
                    'tmdb': False,
                    'avisos': 0 if fora else self.avisos_de(me)['naoLidos']}

    # ------------------------------------------------ 2.3 convites
    def _convites_validos(self):
        now = time.time()
        for cid in [c for c, v in self.convites.items() if now - v['_t'] > self.CONVITE_VALIDADE]:
            del self.convites[cid]
        return sorted(self.convites.values(), key=lambda c: c['_t'], reverse=True)

    @staticmethod
    def _pub(c):
        return {k: copy.deepcopy(v) for k, v in c.items() if not k.startswith('_')}

    def convite_novo(self, me, b):
        para = self._other(me, b.get('para'))
        grupo = self._str(b.get('grupoId'), 64, 'grupoId', True)
        item = self._str(b.get('itemId'), 64, 'itemId')
        chave = self._chave(b.get('chave')) if b.get('chave') else (self.lib.chave(item) if item in self.lib.items else None)
        cid = uuid.uuid4().hex
        with self.lock:
            self.convites[cid] = {'id': cid, 'de': self.acc.ref(me['id']), 'para': self.acc.ref(para['id']), 'itemId': item,
                                  'chave': chave, 'titulo': self._str(b.get('titulo'), 200, 'titulo'),
                                  'grupoId': guid_n(grupo), 'criado': iso_ms(), '_t': time.time()}
        return {'id': cid}

    def convites_de(self, me):
        with self.lock:
            vs = self._convites_validos()
            return {'recebidos': [self._pub(c) for c in vs if c['para']['id'] == me['id']],
                    'enviados': [self._pub(c) for c in vs if c['de']['id'] == me['id']]}

    def convite_apagar(self, me, cid):
        with self.lock:
            c = self.convites.get(cid)
            if not c:
                raise ApiError(404, 'convite')
            if me['id'] not in (c['de']['id'], c['para']['id']):
                raise ApiError(403, 'convite')
            del self.convites[cid]
        return {'ok': True}

    # ------------------------------------------------ 2.4 sala
    def _purge_salas(self):
        now = time.time()
        for g in [g for g, s in self.salas.items() if now - s['ultimo'] > self.SALA_VIDA]:
            del self.salas[g]

    def sala_aviso(self, me, grupo, b):
        tipo = b.get('tipo')
        if tipo not in self.SALA_TIPOS:
            raise ApiError(400, 'tipo')
        ev = {'n': 0, 'de': self.acc.ref(me['id']), 'tipo': tipo, 'motivo': self._str(b.get('motivo'), 40, 'motivo'),
              'quando': self._num(b.get('quando'), 'quando', lo=0), 't': iso_ms()}
        if isinstance(ev['quando'], float) and ev['quando'] == int(ev['quando']):
            ev['quando'] = int(ev['quando'])
        with self.lock:
            self._purge_salas()
            ev['n'] = self._now_n()
            s = self.salas.setdefault(guid_n(grupo), {'eventos': [], 'ultimo': 0})
            s['eventos'].append(ev)
            s['ultimo'] = time.time()
            del s['eventos'][:-500]
        return copy.deepcopy(ev)

    def sala(self, grupo, desde):
        try:
            desde = int(float(desde or 0))
        except ValueError:
            raise ApiError(400, 'desde')
        with self.lock:
            self._purge_salas()
            s = self.salas.get(guid_n(grupo)) or {'eventos': []}
            return {'agora': int(time.time() * 1000), 'eventos': [copy.deepcopy(e) for e in s['eventos'] if e['n'] > desde]}

    # ------------------------------------------------ 3. notas
    def nota_gravar(self, me, chave, b):
        if not me['admin']:
            raise ApiError(403, 'admin')
        chave = self._chave(chave)
        with self.lock:
            rec = dict(self.notas.get(chave) or {})
            for k, fn in (('texto', lambda v: self._str(v, 280, 'texto')),
                          ('posCreditos', lambda v: None if self._num(v, 'posCreditos', lo=0) is None
                           else round(self._num(v, 'posCreditos', lo=0), 1)),
                          ('chegada', lambda v: self._str(v, 120, 'chegada'))):
                if k in b:
                    v = fn(b[k])
                    if v is None:
                        rec.pop(k, None)
                    else:
                        rec[k] = v
            if not any(k in rec for k in ('texto', 'posCreditos', 'chegada')):
                self.notas.pop(chave, None)
                return None
            rec['autor'] = self.acc.ref(me['id'])
            rec['atualizado'] = iso_ms()
            for k in ('itemId', 'titulo'):
                if b.get(k):
                    rec[k] = self._str(b[k], 200, k)
            self.notas[chave] = rec
            return copy.deepcopy(rec)

    def notas_todas(self):
        with self.lock:
            return copy.deepcopy(self.notas)

    # ------------------------------------------------ 5.1 diario (+ 11.2 resenha)
    @staticmethod
    def _aval_minha(r):
        out = {k: copy.deepcopy(v) for k, v in r.items() if not k.startswith('_')}
        for k, v in (('texto', None), ('spoiler', False), ('curtiu', False), ('revisto', False)):
            out.setdefault(k, v)
        out.setdefault('vistoEm', r.get('em'))
        out.setdefault('criada', r.get('em'))
        out.setdefault('atualizada', r.get('em'))
        return out

    def diario_gravar(self, me, b):
        """Campo ausente mantem o valor anterior; null (ou "") apaga."""
        chave = self._chave(b.get('chave'))
        with self.lock:
            atual = self.diario.get((me['id'], chave)) or {}

            def manter(k, default=None):
                return atual.get(k, default)
            estrelas = self._num(b.get('estrelas'), 'estrelas', 1, 5, integer=True) if 'estrelas' in b else manter('estrelas')
            if 'com' in b:
                com = b.get('com') or []
                if not isinstance(com, list) or not all(isinstance(x, str) for x in com):
                    raise ApiError(400, 'com')
                com = [guid_n(x) for x in com if guid_n(x) != me['id']]
            else:
                com = manter('com', [])
            texto = self._longo(b.get('texto'), 4000, 'texto') if 'texto' in b else manter('texto')
            visto = manter('vistoEm') or manter('em')
            if b.get('vistoEm') not in (None, ''):
                v = parse_iso(b['vistoEm']) if isinstance(b['vistoEm'], str) else None
                if v is None or v > time.time() + 2 * 86400 or v < -2208988800:
                    raise ApiError(400, 'vistoEm')
                visto = iso_ms(v)
            agora = iso_ms()
            rec = {'chave': chave,
                   'itemId': self._str(b.get('itemId'), 64, 'itemId') if 'itemId' in b else manter('itemId'),
                   'titulo': self._str(b.get('titulo'), 200, 'titulo') if 'titulo' in b else manter('titulo'),
                   'estrelas': estrelas,
                   'frase': self._str(b.get('frase'), 140, 'frase') if 'frase' in b else manter('frase'),
                   'com': com, 'em': agora, 'texto': texto,
                   'spoiler': self._bool(b['spoiler'], 'spoiler') if 'spoiler' in b else bool(manter('spoiler')),
                   'curtiu': self._bool(b['curtiu'], 'curtiu') if 'curtiu' in b else bool(manter('curtiu')),
                   'vistoEm': visto or agora,
                   'revisto': self._bool(b['revisto'], 'revisto') if 'revisto' in b else bool(manter('revisto')),
                   'criada': manter('criada') or manter('em') or agora, 'atualizada': agora}
            # feed (11.3): entra de novo so quando a avaliacao nasce ou ganha texto novo
            novo = not atual or not self._conteudo(atual) or (texto and texto != atual.get('texto'))
            rec['_feed'] = agora if novo else (manter('_feed') or rec['criada'])
            self.diario[(me['id'], chave)] = rec
            return self._aval_minha(rec)

    def diario_filme(self, me, chave):
        """11.0: sem a revelacao as cegas, outras vem sempre."""
        chave = self._chave(chave)
        with self.lock:
            minha = self.diario.get((me['id'], chave))
            outras = [self._aval_pub(uid, k, r, me) for (uid, k), r in self.diario.items()
                      if k == chave and uid != me['id'] and self._visivel(uid)]
            outras.sort(key=lambda o: o['atualizada'] or '', reverse=True)
            return {'minha': self._aval_minha(minha) if minha else None, 'outras': outras, 'contagem': len(outras)}

    def diario_apagar(self, me, chave):
        chave = self._chave(chave)
        with self.lock:
            if (me['id'], chave) not in self.diario:
                raise ApiError(404, 'nao_encontrado')
            del self.diario[(me['id'], chave)]
            self._apagar_alvo(f"r:{chave}:{me['id']}")
        return {'ok': True}

    def diario_meu(self, me):
        with self.lock:
            return sorted((self._aval_minha(r) for (uid, _), r in self.diario.items() if uid == me['id']),
                          key=lambda r: r['em'], reverse=True)

    # ------------------------------------------------ 8. nossa lista
    def _lista_out(self, me, par):
        a, b = par.split('|')
        other = b if a == me['id'] else a
        lst = self.nossa.get(par) or {'itens': [], 'progresso': {}}
        return {'com': self.acc.ref(other), 'itens': copy.deepcopy(lst['itens']), 'progresso': copy.deepcopy(lst['progresso'])}

    def nossa_lista(self, me):
        with self.lock:
            return [self._lista_out(me, p) for p in self.nossa if me['id'] in p.split('|')]

    def nossa_add(self, me, b):
        other = self._other(me, b.get('com'))
        chave = self._chave(b.get('chave'))
        par = self._par(me['id'], other['id'])
        with self.lock:
            lst = self.nossa.setdefault(par, {'itens': [], 'progresso': {}})
            if not any(i['chave'] == chave for i in lst['itens']):
                lst['itens'].insert(0, {'chave': chave, 'itemId': self._str(b.get('itemId'), 64, 'itemId'),
                                        'titulo': self._str(b.get('titulo'), 200, 'titulo'),
                                        'por': self.acc.ref(me['id']), 'em': iso_ms()})
            return self._lista_out(me, par)

    def nossa_del(self, me, b):
        other = self._other(me, b.get('com'))
        chave = self._chave(b.get('chave'))
        par = self._par(me['id'], other['id'])
        with self.lock:
            lst = self.nossa.get(par)
            if lst:
                lst['itens'] = [i for i in lst['itens'] if i['chave'] != chave]
            return self._lista_out(me, par)

    def nossa_progresso(self, me, b):
        other = self._other(me, b.get('com'))
        chave = self._chave(b.get('chave'))
        seg = self._num(b.get('seg'), 'seg', lo=0)
        if seg is None:
            raise ApiError(400, 'seg')
        par = self._par(me['id'], other['id'])
        with self.lock:
            lst = self.nossa.setdefault(par, {'itens': [], 'progresso': {}})
            lst['progresso'][chave] = {'seg': round(seg, 1), 'em': iso_ms()}
            return self._lista_out(me, par)

    # ------------------------------------------------ 9.1 pedidos
    def pedidos_de(self, me):
        with self.lock:
            ps = [p for p in self.pedidos.values() if me['admin'] or p['de']['id'] == me['id']]
            return [copy.deepcopy(p) for p in sorted(ps, key=lambda p: p['criado'], reverse=True)]

    def pedido_novo(self, me, b):
        tmdb = b.get('tmdbId')
        rec = {'id': uuid.uuid4().hex[:16], 'de': self.acc.ref(me['id']),
               'titulo': self._str(b.get('titulo'), 200, 'titulo', True),
               'ano': self._num(b.get('ano'), 'ano', 1880, 2100, integer=True),
               'recado': self._str(b.get('recado'), 280, 'recado'),
               'tmdbId': self._num(tmdb, 'tmdbId', 1, integer=True) if tmdb not in (None, '') else None,
               'status': 'pedido', 'resposta': None, 'criado': iso_ms(), 'atualizado': iso_ms()}
        with self.lock:
            self.pedidos[rec['id']] = rec
        return {'id': rec['id']}

    def pedido_mudar(self, me, pid, b):
        if not me['admin']:
            raise ApiError(403, 'admin')
        st = b.get('status')
        if st not in self.STATUS:
            raise ApiError(400, 'status')
        with self.lock:
            p = self.pedidos.get(pid)
            if not p:
                raise ApiError(404, 'pedido')
            p['status'] = st
            if 'resposta' in b:
                p['resposta'] = self._str(b.get('resposta'), 280, 'resposta')
            p['atualizado'] = iso_ms()
            return copy.deepcopy(p)

    def pedido_apagar(self, me, pid):
        with self.lock:
            p = self.pedidos.get(pid)
            if not p:
                raise ApiError(404, 'pedido')
            if not (me['admin'] or (p['de']['id'] == me['id'] and p['status'] == 'pedido')):
                raise ApiError(403, 'pedido')
            del self.pedidos[pid]
        return {'ok': True}

    # ------------------------------------------------ 11. comunidade ("Letterboxd da casa")
    FUSO = 3 * 3600   # "mesmo dia" no fuso da casa (-03:00)
    ALVO_R = re.compile(r'^r:((?:tmdb|item):[A-Za-z0-9-]{1,64}):([A-Za-z0-9-]{1,64})$')
    ALVO_L = re.compile(r'^l:([A-Za-z0-9-]{1,64})$')

    @staticmethod
    def _dia(t):
        return datetime.fromtimestamp(t - Casa.FUSO, timezone.utc).strftime('%Y-%m-%d')

    @staticmethod
    def _ano_mes(t):
        d = datetime.fromtimestamp(t - Casa.FUSO, timezone.utc)
        return d.year, d.month - 1

    @staticmethod
    def oculta(u):
        return bool(u) and norm(u.get('name')).strip() in PESSOAS_OCULTAS

    def _visiveis(self):
        return [u['id'] for u in self.acc.all() if not self.oculta(u)]

    def _visivel(self, uid):
        u = self.acc.get(uid)
        return bool(u) and not self.oculta(u)

    @staticmethod
    def _conteudo(r):
        return bool(r) and (r.get('estrelas') is not None or bool(r.get('curtiu')) or bool(r.get('texto')) or bool(r.get('frase')))

    @staticmethod
    def _longo(v, maxlen, code):
        """texto de pessoa com as quebras de linha preservadas (11.0); None = ausente/apagar."""
        if v is None:
            return None
        if not isinstance(v, str):
            raise ApiError(400, code)
        t = re.sub(r'[\x00-\x08\x0b-\x1f\x7f]', '', v.replace('\r\n', '\n').replace('\r', '\n'))
        t = re.sub(r'\n{3,}', '\n\n', re.sub(r'[ \t]+\n', '\n', t)).strip()
        if len(t) > maxlen:
            raise ApiError(400, code)
        return t or None

    @staticmethod
    def _bool(v, code):
        if not isinstance(v, bool):
            raise ApiError(400, code)
        return v

    @staticmethod
    def _pagina(q):
        antes = None
        if q.get('antes'):
            antes = parse_iso(q['antes'])
            if antes is None:
                raise ApiError(400, 'antes')
        limite = 30
        if q.get('limite'):
            try:
                limite = int(q['limite'])
            except ValueError:
                raise ApiError(400, 'limite')
            if limite < 1:
                raise ApiError(400, 'limite')
            limite = min(limite, 100)
        return antes, limite

    @staticmethod
    def _paginar(lista, pg):
        antes, limite = pg
        f = lista if antes is None else [x for x in lista if x['_t'] < antes]
        return f[:limite], len(f) > limite

    def _item(self, iid):
        it = self.lib.items.get(iid) or {}
        rt = it.get('RunTimeTicks')
        return it.get('Name'), (round(rt / TICKS, 1) if rt else None)

    def _indice(self):
        """Sessoes (11.1): vistos "importados" (exemplo + UserData do usuario principal), historico e diario,
        juntas por pessoa, filme e dia (-03:00)."""
        lib = self.lib
        por_chave = {lib.chave(i): i for i in lib.order}
        dias, filmes, imp = {}, {}, {}

        def add(uid, chave, iid, titulo, t, fonte, revisto=False):
            filmes.setdefault(uid, set()).add(chave)
            k = (uid, chave, self._dia(t))
            s = dias.get(k)
            if not s:
                dias[k] = {'t': t, 'uid': uid, 'chave': chave, 'itemId': iid, 'titulo': titulo, 'fonte': fonte, 'marcado': bool(revisto)}
                return
            if fonte > s['fonte'] or (fonte == s['fonte'] and t > s['t']):
                s['t'], s['fonte'] = t, fonte
            s['itemId'] = s['itemId'] or iid
            s['titulo'] = s['titulo'] or titulo
            s['marcado'] = s['marcado'] or bool(revisto)

        for s in self.seed_sessoes:
            add(s['uid'], lib.chave(s['iid']), s['iid'], self._item(s['iid'])[0], s['t'], 2)
        with lib.lock:
            uds = list(lib.userdata.items())
        for iid, ud in uds:   # a "importacao" do usuario principal: os assistidos da biblioteca
            if not ud.get('Played') or iid not in lib.items:
                continue
            ch, t = lib.chave(iid), parse_iso(ud.get('LastPlayedDate'))
            filmes.setdefault(lib.user_id, set()).add(ch)
            imp[(lib.user_id, ch)] = {'vezes': ud.get('PlayCount') or 0, 'dia': self._dia(t) if t else None}
            if t:
                add(lib.user_id, ch, iid, self._item(iid)[0], t, 2)
        for l in self.historico:
            iid, t = l.get('item'), parse_iso(l.get('t'))
            if t is None or l.get('ev') not in ('visto', 'fim'):
                continue
            nome, dur = self._item(iid)
            if l['ev'] == 'fim' and (not dur or l.get('pos') is None or l['pos'] < 0.9 * dur):
                continue
            ch = lib.chave(iid) if iid in lib.items else f'item:{iid}'
            if CHAVE_RE.match(ch):
                add(l['uid'], ch, iid, nome, t, 3)
        for (uid, chave), r in self.diario.items():
            t = parse_iso(r.get('vistoEm') or r.get('em'))
            if t is not None:
                add(uid, chave, r.get('itemId'), r.get('titulo'), t, 1, r.get('revisto'))

        grupos = {}
        for s in dias.values():
            grupos.setdefault((s['uid'], s['chave']), []).append(s)
        sessoes, viram = [], {}
        for (uid, chave), lst in grupos.items():
            lst.sort(key=lambda s: s['t'])
            im = imp.get((uid, chave))
            iid = por_chave.get(chave)
            for i, s in enumerate(lst):
                sessoes.append({'_t': s['t'], 't': iso_ms(s['t']), 'uid': uid, 'chave': chave,
                                'itemId': s['itemId'] or iid, 'titulo': s['titulo'] or self._item(iid)[0],
                                'revisto': i > 0 or s['marcado'] or bool(im and im['dia'] == self._dia(s['t']) and im['vezes'] > 1),
                                '_dur': self._item(iid or s['itemId'])[1] or 0})
            viram.setdefault(chave, {})[uid] = {'vezes': max(len(lst), im['vezes'] if im else 0), 'ultimo': lst[-1]['t']}
        for (uid, chave), im in imp.items():
            if (uid, chave) not in grupos:
                viram.setdefault(chave, {})[uid] = {'vezes': max(1, im['vezes']), 'ultimo': None}
        sessoes.sort(key=lambda s: s['_t'], reverse=True)
        por_uid = {}
        for s in sessoes:
            por_uid.setdefault(s['uid'], []).append(s)
        return {'sessoes': sessoes, 'por_uid': por_uid, 'filmes': filmes, 'viram': viram}

    @staticmethod
    def _sessao(s):
        return {k: s[k] for k in ('t', 'uid', 'chave', 'itemId', 'titulo', 'revisto')}

    def _n_curtidas(self, alvo):
        return sum(1 for uid in (self.curtidas.get(alvo) or {}) if self._visivel(uid))

    def _n_coment(self, alvo):
        return sum(1 for c in self.comentarios if c['alvo'] == alvo and self._visivel(c['de']))

    def _eu_curti(self, alvo, me):
        return me['id'] in (self.curtidas.get(alvo) or {})

    def _aval_pub(self, uid, chave, r, me):
        alvo = f'r:{chave}:{uid}'
        return {'de': self.acc.ref(uid), 'chave': chave, 'itemId': r.get('itemId'), 'titulo': r.get('titulo'),
                'estrelas': r.get('estrelas'), 'curtiu': bool(r.get('curtiu')), 'frase': r.get('frase'), 'texto': r.get('texto'),
                'spoiler': bool(r.get('spoiler')), 'vistoEm': r.get('vistoEm') or r.get('em'), 'revisto': bool(r.get('revisto')),
                'criada': r.get('criada') or r.get('em'), 'atualizada': r.get('atualizada') or r.get('em'),
                'curtidas': self._n_curtidas(alvo), 'comentarios': self._n_coment(alvo), 'euCurti': self._eu_curti(alvo, me)}

    def _avals(self, vis):
        out = []
        for (uid, chave), r in self.diario.items():
            if uid in vis and self._conteudo(r):
                out.append({'uid': uid, 'chave': chave, 'r': r, '_t': parse_iso(r.get('atualizada') or r.get('em')) or 0})
        return out

    def _lista_resumo(self, l, me):
        alvo = f"l:{l['id']}"
        return {'id': l['id'], 'de': self.acc.ref(l['de']), 'titulo': l['titulo'], 'descricao': l.get('descricao'),
                'numerada': bool(l.get('numerada')), 'qtd': len(l['filmes']),
                'capas': [f['itemId'] for f in l['filmes'] if f.get('itemId')][:4],
                'curtidas': self._n_curtidas(alvo), 'comentarios': self._n_coment(alvo), 'euCurti': self._eu_curti(alvo, me),
                'criada': l['criada'], 'atualizada': l['atualizada']}

    def _lista_completa(self, l, me):
        out = self._lista_resumo(l, me)
        out['filmes'] = [{'chave': f['chave'], 'itemId': f.get('itemId'), 'titulo': f.get('titulo'), 'nota': f.get('nota')} for f in l['filmes']]
        return out

    def _listas_vis(self, vis):
        return sorted((l for l in self.listas.values() if l['de'] in vis), key=lambda l: l['criada'], reverse=True)

    def _filme(self, f, code):
        if not isinstance(f, dict) or not isinstance(f.get('chave'), str) or not CHAVE_RE.match(f['chave']):
            raise ApiError(400, code)
        iid = f.get('itemId')
        if iid not in (None, '') and (not isinstance(iid, str) or not re.match(r'^[A-Za-z0-9-]{1,64}$', iid)):
            raise ApiError(400, code)
        return {'chave': f['chave'], 'itemId': iid or None, 'titulo': self._str(f.get('titulo'), 200, code)}

    def _filmes(self, v):
        if not isinstance(v, list) or len(v) > 300:
            raise ApiError(400, 'filmes')
        out, vistos = [], set()
        for f in v:
            ok = self._filme(f, 'filmes')
            if ok['chave'] in vistos:
                continue
            vistos.add(ok['chave'])
            ok['nota'] = self._str(f.get('nota'), 140, 'nota')
            out.append(ok)
        return out

    def _alvo(self, v):
        """-> (alvo, dono, titulo); 400 formato ruim, 404 nao existe."""
        if not isinstance(v, str) or len(v) > 200:
            raise ApiError(400, 'alvo')
        m = self.ALVO_R.match(v)
        if m:
            r = self.diario.get((m.group(2), m.group(1)))
            if not self._conteudo(r) or not self._visivel(m.group(2)):
                raise ApiError(404, 'nao_encontrado')
            return v, m.group(2), r.get('titulo')
        m = self.ALVO_L.match(v)
        if m:
            l = self.listas.get(m.group(1))
            if not l or not self._visivel(l['de']):
                raise ApiError(404, 'nao_encontrado')
            return v, l['de'], l['titulo']
        raise ApiError(400, 'alvo')

    def _dono_titulo(self, alvo):
        m = self.ALVO_R.match(alvo)
        if m:
            r = self.diario.get((m.group(2), m.group(1)))
            return (m.group(2), r.get('titulo')) if r else (None, None)
        m = self.ALVO_L.match(alvo)
        l = self.listas.get(m.group(1)) if m else None
        return (l['de'], l['titulo']) if l else (None, None)

    def _apagar_alvo(self, alvo):
        self.curtidas.pop(alvo, None)
        self.comentarios = [c for c in self.comentarios if c['alvo'] != alvo]

    def _coment_pub(self, c):
        return {'id': c['id'], 'alvo': c['alvo'], 'de': self.acc.ref(c['de']), 'texto': c['texto'], 't': c['t']}

    def avisos_de(self, me):
        itens = []
        for alvo, quem in self.curtidas.items():
            dono, titulo = self._dono_titulo(alvo)
            if dono != me['id']:
                continue
            for uid, t in quem.items():
                if uid != me['id'] and self._visivel(uid):
                    itens.append({'tipo': 'curtiu', 't': t, 'de': self.acc.ref(uid), 'alvo': alvo, 'titulo': titulo, 'trecho': None})
        comentei = set()
        for c in sorted(self.comentarios, key=lambda c: c['t']):
            if c['de'] == me['id']:
                comentei.add(c['alvo'])
                continue
            if not self._visivel(c['de']):
                continue
            dono, titulo = self._dono_titulo(c['alvo'])
            if dono != me['id'] and c['alvo'] not in comentei:
                continue
            linha = ' '.join(c['texto'].split())
            itens.append({'tipo': 'comentou' if dono == me['id'] else 'respondeu', 't': c['t'], 'de': self.acc.ref(c['de']),
                          'alvo': c['alvo'], 'titulo': titulo, 'trecho': linha if len(linha) <= 100 else linha[:99] + '…'})
        itens.sort(key=lambda a: a['t'], reverse=True)
        itens = itens[:50]
        lido = self.lidos.get(me['id']) or ''
        return {'naoLidos': sum(1 for a in itens if a['t'] > lido), 'itens': itens}

    def _perfil(self, uid, me, vis, q):
        idx = self._indice()
        avals = [a for a in self._avals(vis) if a['uid'] == uid]
        por_chave = {a['chave']: a for a in avals}
        sess = idx['por_uid'].get(uid, [])
        ano = self._ano_mes(time.time())[0]
        por_mes, seg, no_ano = [0] * 12, 0, 0
        for s in sess:
            a, mes = self._ano_mes(s['_t'])
            if a == ano:
                no_ano += 1
                por_mes[mes] += 1
                seg += s['_dur']
        por_estrela = [0] * 5
        notas = [a['r']['estrelas'] for a in avals if a['r'].get('estrelas') is not None]
        for e in notas:
            por_estrela[e - 1] += 1
        pagina, mais = self._paginar(sess, self._pagina(q))
        p = self.perfis.get(uid) or {}
        return {'pessoa': self.acc.ref(uid), 'bio': p.get('bio'), 'favoritos': copy.deepcopy(p.get('favoritos') or []),
                'stats': {'vistos': len(idx['filmes'].get(uid, ())), 'noAno': no_ano, 'horasNoAno': int(round(seg / 3600)),
                          'media': round(sum(notas) / len(notas), 1) if notas else None, 'porEstrela': por_estrela, 'porMes': por_mes},
                'diario': [dict(self._sessao(s), avaliacao=self._aval_pub(uid, s['chave'], por_chave[s['chave']]['r'], me)
                                if s['chave'] in por_chave else None) for s in pagina],
                'mais': mais}

    def comunidade(self, me, rota, seg, m, body, q):
        """/api/comunidade/*, /api/listas*, /api/curtir, /api/comentarios*, /api/avisos* (spec 11.3)."""
        if self.oculta(me):
            raise ApiError(403, 'oculta')
        with self.lock:
            vis = set(self._visiveis())
            a1 = seg[0] if seg else ''
            a2 = seg[1] if len(seg) > 1 else ''
            a3 = seg[2] if len(seg) > 2 else ''
            if rota == 'comunidade':
                return self._rota_comunidade(me, vis, a1, a2, a3, seg, m, body, q)
            if rota == 'listas':
                return self._rota_listas(me, vis, a1, seg, m, body, q)
            if rota == 'curtir' and not seg and m == 'POST':
                alvo, dono, _ = self._alvo(body.get('alvo'))
                if dono == me['id']:
                    raise ApiError(400, 'proprio')
                quem = self.curtidas.setdefault(alvo, {})
                curtido = me['id'] not in quem
                if curtido:
                    quem[me['id']] = iso_ms()
                else:
                    del quem[me['id']]
                if not quem:
                    del self.curtidas[alvo]
                return {'curtido': curtido, 'total': self._n_curtidas(alvo)}
            if rota == 'comentarios':
                if not seg and m == 'GET':
                    alvo = self._alvo(q.get('alvo'))[0]
                    return [self._coment_pub(c) for c in self.comentarios if c['alvo'] == alvo and self._visivel(c['de'])]
                if not seg and m == 'POST':
                    alvo = self._alvo(body.get('alvo'))[0]
                    texto = self._longo(body.get('texto'), 1000, 'texto')
                    if not texto:
                        raise ApiError(400, 'texto')
                    c = {'id': uuid.uuid4().hex, 'alvo': alvo, 'de': me['id'], 'texto': texto, 't': iso_ms()}
                    self.comentarios.append(c)
                    return self._coment_pub(c)
                if len(seg) == 1 and m == 'DELETE':
                    c = next((x for x in self.comentarios if x['id'] == a1), None)
                    if not c:
                        raise ApiError(404, 'nao_encontrado')
                    if c['de'] != me['id'] and not me['admin'] and self._dono_titulo(c['alvo'])[0] != me['id']:
                        raise ApiError(403, 'proibido')
                    self.comentarios = [x for x in self.comentarios if x['id'] != a1]
                    return {'ok': True}
            if rota == 'avisos':
                if not seg and m == 'GET':
                    return self.avisos_de(me)
                if seg == ['lidos'] and m == 'POST':
                    self.lidos[me['id']] = iso_ms()
                    return {'ok': True}
            raise ApiError(404, 'nao_encontrado')

    def _rota_comunidade(self, me, vis, a1, a2, a3, seg, m, body, q):
        if a1 == 'feed' and len(seg) == 1 and m == 'GET':
            pg = self._pagina(q)
            idx = self._indice()
            itens, absorvidas = [], set()
            for a in self._avals(vis):
                r = a['r']
                itens.append({'_t': parse_iso(r.get('_feed') or r.get('criada') or r.get('em')) or 0, 'tipo': 'avaliou', 'a': a})
                v = parse_iso(r.get('vistoEm') or r.get('em'))
                if v is not None:
                    absorvidas.add((a['uid'], a['chave'], self._dia(v)))
            for s in idx['sessoes']:
                if s['uid'] in vis and (s['uid'], s['chave'], self._dia(s['_t'])) not in absorvidas:
                    itens.append({'_t': s['_t'], 'tipo': 'viu', 's': s})
            for l in self._listas_vis(vis):
                itens.append({'_t': parse_iso(l['criada']) or 0, 'tipo': 'lista', 'l': l})
            itens.sort(key=lambda x: x['_t'], reverse=True)
            pagina, mais = self._paginar(itens, pg)
            out = []
            for x in pagina:
                t = iso_ms(x['_t'])
                if x['tipo'] == 'viu':
                    s = x['s']
                    out.append({'tipo': 'viu', 't': t, 'de': self.acc.ref(s['uid']), 'chave': s['chave'], 'itemId': s['itemId'],
                                'titulo': s['titulo'], 'revisto': s['revisto']})
                elif x['tipo'] == 'avaliou':
                    a = x['a']
                    out.append({'tipo': 'avaliou', 't': t, 'de': self.acc.ref(a['uid']), 'avaliacao': self._aval_pub(a['uid'], a['chave'], a['r'], me)})
                else:
                    out.append({'tipo': 'lista', 't': t, 'de': self.acc.ref(x['l']['de']), 'lista': self._lista_resumo(x['l'], me)})
            return {'itens': out, 'mais': mais}
        if a1 == 'pessoas' and len(seg) == 1 and m == 'GET':
            idx = self._indice()
            avals = self._avals(vis)
            listas = self._listas_vis(vis)
            ano = self._ano_mes(time.time())[0]
            out = []
            for uid in vis:
                sess = idx['por_uid'].get(uid, [])
                minhas = [a for a in avals if a['uid'] == uid]
                ls = [l for l in listas if l['de'] == uid]
                ativ = max([sess[0]['_t'] if sess else 0] + [parse_iso(a['r'].get('feedT') or a['r'].get('criada') or a['r'].get('em')) or 0 for a in minhas]
                           + [parse_iso(l['criada']) or 0 for l in ls])
                ref = self.acc.ref(uid)
                out.append({'_a': ativ, 'id': uid, 'nome': ref['nome'], 'vistos': len(idx['filmes'].get(uid, ())),
                            'noAno': sum(1 for s in sess if self._ano_mes(s['_t'])[0] == ano), 'avaliacoes': len(minhas), 'listas': len(ls),
                            'ultimo': {k: sess[0][k] for k in ('t', 'chave', 'itemId', 'titulo')} if sess else None})
            out.sort(key=lambda p: (p['id'] != me['id'], -p['_a'], norm(p['nome'])))
            for p in out:
                del p['_a']
            return out
        if a1 == 'perfil' and len(seg) == 1 and m == 'PUT':
            p = dict(self.perfis.get(me['id']) or {})
            if 'bio' in body:
                p['bio'] = self._longo(body.get('bio'), 160, 'bio')
            if 'favoritos' in body:
                fav = body.get('favoritos')
                if fav is None:
                    fav = []
                if not isinstance(fav, list) or len(fav) > 4:
                    raise ApiError(400, 'favoritos')
                lst = []
                for f in fav:
                    ok = self._filme(f, 'favoritos')
                    if all(x['chave'] != ok['chave'] for x in lst):
                        lst.append(ok)
                p['favoritos'] = lst
            if p.get('bio') or p.get('favoritos'):
                self.perfis[me['id']] = p
            else:
                self.perfis.pop(me['id'], None)
            return self._perfil(me['id'], me, vis, q)
        if a1 == 'perfil' and a2 and m == 'GET' and len(seg) <= 3 and a3 in ('', 'avaliacoes'):
            uid = guid_n(a2)
            if uid not in vis:
                raise ApiError(404, 'nao_encontrado')
            if not a3:
                return self._perfil(uid, me, vis, q)
            avals = sorted((a for a in self._avals(vis) if a['uid'] == uid), key=lambda a: a['_t'], reverse=True)
            pagina, mais = self._paginar(avals, self._pagina(q))
            return {'itens': [self._aval_pub(a['uid'], a['chave'], a['r'], me) for a in pagina], 'mais': mais}
        if a1 == 'filme' and a2 and len(seg) == 2 and m == 'GET':
            chave = self._chave(a2)
            idx = self._indice()
            avals = [self._aval_pub(a['uid'], a['chave'], a['r'], me) for a in self._avals(vis) if a['chave'] == chave]
            avals.sort(key=lambda a: (a['curtidas'], a['atualizada'] or ''), reverse=True)
            notas = [a['estrelas'] for a in avals if a['estrelas'] is not None]
            por_estrela = [0] * 5
            for e in notas:
                por_estrela[e - 1] += 1
            viram = sorted(((uid, v) for uid, v in idx['viram'].get(chave, {}).items() if uid in vis),
                           key=lambda x: x[1]['ultimo'] or 0, reverse=True)
            return {'media': round(sum(notas) / len(notas), 1) if notas else None, 'total': len(notas), 'porEstrela': por_estrela,
                    'avaliacoes': avals,
                    'viram': [{'de': self.acc.ref(uid), 'vezes': v['vezes'], 'ultimo': iso_ms(v['ultimo']) if v['ultimo'] else None} for uid, v in viram],
                    'listas': [self._lista_resumo(l, me) for l in self._listas_vis(vis) if any(f['chave'] == chave for f in l['filmes'])]}
        raise ApiError(404, 'nao_encontrado')

    def _rota_listas(self, me, vis, a1, seg, m, body, q):
        if not seg and m == 'GET':
            de = q.get('de')
            return [self._lista_resumo(l, me) for l in self._listas_vis(vis) if not de or l['de'] == guid_n(de)]
        if not seg and m == 'POST':
            titulo = self._str(body.get('titulo'), 80, 'titulo', True)
            descricao = self._longo(body.get('descricao'), 500, 'descricao')
            numerada = self._bool(body['numerada'], 'numerada') if 'numerada' in body else False
            filmes = self._filmes(body['filmes']) if body.get('filmes') is not None else []
            t = iso_ms()
            l = {'id': uuid.uuid4().hex, 'de': me['id'], 'titulo': titulo, 'descricao': descricao, 'numerada': numerada,
                 'filmes': filmes, 'criada': t, 'atualizada': t}
            self.listas[l['id']] = l
            return self._lista_completa(l, me)
        if len(seg) == 1:
            l = self.listas.get(a1)
            if not l or l['de'] not in vis:
                raise ApiError(404, 'nao_encontrado')
            if m == 'GET':
                return self._lista_completa(l, me)
            if m == 'PUT':
                if l['de'] != me['id']:
                    raise ApiError(403, 'dono')
                novo = dict(l)
                if 'titulo' in body:
                    novo['titulo'] = self._str(body.get('titulo'), 80, 'titulo', True)
                if 'descricao' in body:
                    novo['descricao'] = self._longo(body.get('descricao'), 500, 'descricao')
                if 'numerada' in body:
                    novo['numerada'] = self._bool(body['numerada'], 'numerada')
                if 'filmes' in body:
                    novo['filmes'] = self._filmes(body['filmes']) if body['filmes'] is not None else []
                novo['atualizada'] = iso_ms()
                self.listas[l['id']] = novo
                return self._lista_completa(novo, me)
            if m == 'DELETE':
                if l['de'] != me['id'] and not me['admin']:
                    raise ApiError(403, 'dono')
                del self.listas[l['id']]
                self._apagar_alvo(f"l:{l['id']}")
                return {'ok': True}
        raise ApiError(404, 'nao_encontrado')


# ================================================================ WebSocket (RFC 6455, so o necessario)
class WSConn:
    def __init__(self, handler, token):
        self.sock = handler.connection
        self.rfile = handler.rfile
        self.token = token
        self.lock = threading.Lock()
        self.closed = False
        self.last_recv = time.time()
        self.forced = False      # ja mandou ForceKeepAlive desde a ultima mensagem recebida
        self.peer = handler.client_address[0]

    def send_frame(self, opcode, payload=b''):
        with self.lock:
            if self.closed:
                return False
            n = len(payload)
            hdr = bytearray([0x80 | opcode])
            if n < 126:
                hdr.append(n)
            elif n < 65536:
                hdr.append(126)
                hdr += struct.pack('!H', n)
            else:
                hdr.append(127)
                hdr += struct.pack('!Q', n)
            try:
                self.sock.sendall(bytes(hdr) + payload)
                return True
            except OSError:
                self.closed = True
                return False

    def send_json(self, obj):
        return self.send_frame(1, json.dumps(obj, ensure_ascii=False, separators=(',', ':')).encode('utf-8'))

    def close(self, code=1000):
        self.send_frame(8, struct.pack('!H', code))
        with self.lock:
            self.closed = True
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    def _read(self, n):
        buf = b''
        while len(buf) < n:
            chunk = self.rfile.read(n - len(buf))
            if not chunk:
                return None
            buf += chunk
        return buf

    def read_frame(self):
        h = self._read(2)
        if h is None:
            return None
        fin, op, masked, n = h[0] & 0x80, h[0] & 0x0F, h[1] & 0x80, h[1] & 0x7F
        if n == 126:
            x = self._read(2)
            if x is None:
                return None
            n = struct.unpack('!H', x)[0]
        elif n == 127:
            x = self._read(8)
            if x is None:
                return None
            n = struct.unpack('!Q', x)[0]
        if n > 16 * 1024 * 1024:
            return None
        mask = self._read(4) if masked else b''
        data = self._read(n) if n else b''
        if mask is None or data is None:
            return None
        if masked and n:
            k = (mask * (n // 4 + 1))[:n]
            data = (int.from_bytes(data, 'big') ^ int.from_bytes(k, 'big')).to_bytes(n, 'big')
        return bool(fin), op, data


def ws_message(mtype, data=None, with_data=True):
    m = {'MessageType': mtype, 'MessageId': uuid.uuid4().hex}
    if with_data:
        m['Data'] = data
    return m


# ================================================================ SyncPlay (spec/syncplay-notas.md, secao 4)
class SyncPlay:
    DEFAULT_PING = 500        # ms
    MAX_PING = 10000          # ms
    TIME_SYNC_OFFSET = 2.0    # s
    MAX_PLAYBACK_OFFSET = 0.5 # s
    MAX_CATCHUP = 60.0        # s
    GROUP_WAIT = 30.0         # s
    KEEPALIVE = 60            # s (ForceKeepAlive.Data; sem mensagem por esse tempo -> fecha)
    FORCE_AFTER = 45          # s de silencio -> manda ForceKeepAlive de novo

    def __init__(self, lib, accounts, log=True):
        self.lib, self.acc, self.log = lib, accounts, log
        self.lock = threading.RLock()
        self.groups = {}     # id -> grupo
        self.sessions = {}   # token -> {'token', 'uid', 'name', 'sockets', 'group', 'now_playing'}
        self._stop = False

    def start(self):
        threading.Thread(target=self._monitor, name='syncplay-monitor', daemon=True).start()

    def _p(self, msg):
        if self.log:
            print(f"{time.strftime('%H:%M:%S')} syncplay {msg}", flush=True)

    # ------------------------------------------------ sessoes e envio
    def session(self, tok, user):
        s = self.sessions.get(tok)
        if not s:
            s = self.sessions[tok] = {'token': tok, 'uid': user['id'], 'name': user['name'], 'sockets': [],
                                      'group': None, 'now_playing': None}
        s['uid'], s['name'] = user['id'], user['name']
        return s

    def _send(self, toks, msg):
        for t in toks:
            s = self.sessions.get(t)
            for ws in list(s['sockets'] if s else []):
                ws.send_json(msg)   # sessao sem socket: a mensagem se perde, como no Jellyfin

    def _targets(self, g, tok, kind):
        if kind == 'current':
            return [tok] if tok else []
        if kind == 'others':
            return [t for t in g['members'] if t != tok]
        if kind == 'ready':
            return [t for t, m in g['members'].items() if not m['buffering']]
        return list(g['members'])

    def _pid(self, g):
        return g['playlist'][g['index']]['PlaylistItemId'] if 0 <= g['index'] < len(g['playlist']) else GUID_EMPTY

    def _cmd(self, g, kind, tok, command, when=None):
        data = {'GroupId': g['id'], 'PlaylistItemId': self._pid(g),
                'When': iso_ticks(g['last_activity'] if when is None else when),
                'PositionTicks': int(g['position']), 'Command': command, 'EmittedAt': iso_ticks(time.time())}
        self._send(self._targets(g, tok, kind), ws_message('SyncPlayCommand', data))

    def _upd(self, g, kind, tok, type_, data):
        self._send(self._targets(g, tok, kind), ws_message('SyncPlayGroupUpdate', {'GroupId': g['id'], 'Type': type_, 'Data': data}))

    def _upd_to(self, tok, type_, data='', gid=GUID_EMPTY):
        self._send([tok], ws_message('SyncPlayGroupUpdate', {'GroupId': gid, 'Type': type_, 'Data': data}))

    def _state_update(self, g, tok, reason):
        self._upd(g, 'all', tok, 'StateUpdate', {'State': g['state'], 'Reason': reason})

    def info(self, g):
        names = []
        for t in g['members']:
            n = self.sessions[t]['name']
            if n not in names:
                names.append(n)
        return {'GroupId': g['id'], 'GroupName': g['name'], 'State': g['state'], 'Participants': names,
                'LastUpdatedAt': iso_ticks(time.time())}

    def _queue(self, g, reason):
        start = g['position']
        playing = g['state'] == 'Playing'
        if playing:
            start = self._clamp(g, start + (time.time() - g['last_activity']) * TICKS)
        return {'Reason': reason, 'LastUpdate': iso_ticks(g['last_update'] or 0), 'Playlist': copy.deepcopy(g['playlist']),
                'PlayingItemIndex': g['index'], 'StartPositionTicks': int(start), 'IsPlaying': playing,
                'ShuffleMode': 'Sorted', 'RepeatMode': 'RepeatNone'}

    @staticmethod
    def _clamp(g, ticks):
        try:
            ticks = int(ticks or 0)
        except (TypeError, ValueError):
            ticks = 0
        return max(0, min(ticks, g['runtime'] or 0))

    def _delay(self, g):
        """D = max(2 x maior ping, 500 ms), em segundos."""
        hp = max([m['ping'] for m in g['members'].values()] or [0])
        return max(2 * hp, self.DEFAULT_PING) / 1000.0

    @staticmethod
    def _buffering(g):
        return any(m['buffering'] and not m['ignore_wait'] for m in g['members'].values())

    def _set_all_buffering(self, g, value):
        for m in g['members'].values():
            m['buffering'] = value

    def _enter_waiting(self, g, resume):
        if g['state'] != 'Waiting':
            g['initial'] = g['state']
            g['wait_since'] = time.time()
        g['state'] = 'Waiting'
        g['resume'] = resume

    def user_in_group(self, uid):
        with self.lock:
            return any(s['uid'] == uid and s['group'] for s in self.sessions.values())

    def group_of(self, tok):
        s = self.sessions.get(tok)
        return self.groups.get(s['group']) if s and s['group'] else None

    # ------------------------------------------------ WebSocket
    def attach(self, tok, user, ws):
        with self.lock:
            s = self.session(tok, user)
            s['sockets'].append(ws)
        self._p(f"socket aberto: {user['name']} ({ws.peer}, {len(s['sockets'])} socket(s) na sessao)")
        ws.send_json(ws_message('ForceKeepAlive', self.KEEPALIVE))

    def detach(self, ws):
        with self.lock:
            s = self.sessions.get(ws.token)
            if not s or ws not in s['sockets']:
                return
            s['sockets'].remove(ws)
            self._p(f"socket fechado: {s['name']}")
            if not s['sockets']:
                # fechar o socket encerra a sessao: o servidor tira a sessao do grupo
                if s['group']:
                    self._leave(s)
                s['now_playing'] = None

    def on_message(self, ws, text):
        try:
            m = json.loads(text)
        except ValueError:
            return
        if isinstance(m, dict) and m.get('MessageType') == 'KeepAlive':
            ws.send_json(ws_message('KeepAlive', with_data=False))

    def _monitor(self):
        while not self._stop:
            time.sleep(1)
            now = time.time()
            with self.lock:
                socks = [ws for s in self.sessions.values() for ws in s['sockets']]
                for g in list(self.groups.values()):
                    if g['state'] == 'Waiting' and g.get('wait_since') and self._buffering(g) \
                            and now - g['wait_since'] > self.GROUP_WAIT:
                        self._p(f"grupo {g['name']!r}: espera de {self.GROUP_WAIT:.0f} s esgotada")
                        if g['resume']:
                            self._force_unpause(g, None)
                        else:
                            self._to_paused(g, None, 'Pause', from_playing=False)
            for ws in socks:
                idle = now - ws.last_recv
                if idle > self.KEEPALIVE:
                    ws.close(1001)
                elif idle > self.FORCE_AFTER and not ws.forced:
                    ws.forced = True
                    ws.send_json(ws_message('ForceKeepAlive', self.KEEPALIVE))

    # ------------------------------------------------ transicoes comuns
    def _to_paused(self, g, tok, reason, from_playing):
        now = time.time()
        if from_playing:
            g['position'] = self._clamp(g, g['position'] + max(0.0, now - g['last_activity']) * TICKS)
        g['last_activity'] = now
        g['state'] = 'Paused'
        g['wait_since'] = None
        self._cmd(g, 'all', tok, 'Pause')
        self._state_update(g, tok, reason)

    def _to_playing(self, g, tok, reason):
        g['last_activity'] = time.time() + self._delay(g)
        g['state'] = 'Playing'
        g['wait_since'] = None
        self._cmd(g, 'all', tok, 'Unpause')
        self._state_update(g, tok, reason)

    def _force_unpause(self, g, tok):
        self._set_all_buffering(g, False)
        g['resume'] = True
        self._to_playing(g, tok, 'Unpause')
        g['ignore_buffer_until'] = time.time() + self._delay(g) + 1.0

    def _joined_state(self, g, tok):
        """O que o estado do grupo faz com quem acabou de entrar (SessionJoined)."""
        st = g['state']
        if st == 'Idle':
            self._cmd(g, 'current', tok, 'Stop')
            return
        if st == 'Playing':
            now = time.time()
            g['position'] = self._clamp(g, g['position'] + max(0.0, now - g['last_activity']) * TICKS)
            g['last_activity'] = now
            self._enter_waiting(g, True)
        elif st == 'Paused':
            self._enter_waiting(g, False)
        self._upd(g, 'current', tok, 'PlayQueue', self._queue(g, 'NewPlaylist'))
        g['members'][tok]['buffering'] = True
        self._cmd(g, 'ready', tok, 'Pause')

    def _leave(self, s):
        tok = s['token']
        g = self.groups.get(s['group'])
        s['group'] = None
        if not g or tok not in g['members']:
            return
        if g['state'] == 'Waiting':   # SessionLeaving: quem sai deixa de travar a espera
            g['members'][tok]['buffering'] = False
            if not self._buffering(g):
                if g['resume']:
                    self._to_playing(g, tok, 'Unpause')
                else:
                    self._to_paused(g, tok, 'Pause', from_playing=False)
        del g['members'][tok]
        self._upd_to(tok, 'GroupLeft', g['id'], g['id'])
        self._upd(g, 'all', tok, 'UserLeft', s['name'])
        self._p(f"{s['name']} saiu de {g['name']!r}")
        if not g['members']:
            del self.groups[g['id']]
            self._p(f"grupo {g['name']!r} apagado (vazio)")

    def _add_member(self, g, tok):
        g['members'][tok] = {'ping': self.DEFAULT_PING, 'buffering': False, 'ignore_wait': False}
        self.sessions[tok]['group'] = g['id']

    # ------------------------------------------------ pedidos REST
    def set_now_playing(self, tok, user, item, ticks, paused, stopped):
        with self.lock:
            s = self.session(tok, user)
            s['now_playing'] = None if stopped else {'item': item, 'ticks': int(ticks or 0), 'paused': bool(paused)}

    def list(self):
        with self.lock:
            return [self.info(g) for g in self.groups.values()]

    def get(self, gid):
        with self.lock:
            g = self.groups.get(guid_n(gid))
            return self.info(g) if g else None

    def new(self, tok, user, name):
        with self.lock:
            s = self.session(tok, user)
            if s['group']:
                self._leave(s)
            now = time.time()
            g = {'id': uuid.uuid4().hex, 'name': str(name or f"{user['name']}'s group"), 'state': 'Idle', 'position': 0,
                 'last_activity': now, 'playlist': [], 'index': -1, 'last_update': None, 'runtime': 0, 'members': {},
                 'resume': False, 'initial': 'Idle', 'wait_since': None, 'ignore_buffer_until': 0}
            self.groups[g['id']] = g
            self._add_member(g, tok)
            np_ = s.get('now_playing')
            if np_ and np_['item'] in self.lib.items:
                # quem cria a sala estava tocando algo: o filme vira a fila (armadilha 3 das notas)
                g['playlist'] = [{'ItemId': np_['item'], 'PlaylistItemId': uuid.uuid4().hex}]
                g['index'], g['last_update'] = 0, now
                g['runtime'] = self.lib.items[np_['item']].get('RunTimeTicks') or 0
                g['position'] = self._clamp(g, np_['ticks'])
                g['state'] = 'Waiting'
                g['initial'], g['resume'], g['wait_since'] = ('Paused' if np_['paused'] else 'Playing'), not np_['paused'], now
            self._upd(g, 'current', tok, 'GroupJoined', self.info(g))
            if g['state'] == 'Idle':
                self._cmd(g, 'current', tok, 'Stop')
            else:
                self._upd(g, 'current', tok, 'PlayQueue', self._queue(g, 'NewPlaylist'))
                g['members'][tok]['buffering'] = True
                self._cmd(g, 'ready', tok, 'Pause')
            self._p(f"{user['name']} criou {g['name']!r} ({g['id']})")
            return self.info(g)

    def join(self, tok, user, gid):
        with self.lock:
            s = self.session(tok, user)
            g = self.groups.get(guid_n(gid))
            if not g:
                self._upd_to(tok, 'GroupDoesNotExist')
                return
            if s['group'] == g['id']:
                # ja estava: devolve o estado atual so para ele
                self._upd(g, 'current', tok, 'GroupJoined', self.info(g))
                self._joined_state(g, tok)
                return
            if s['group']:
                self._leave(s)
            self._add_member(g, tok)
            self._upd(g, 'current', tok, 'GroupJoined', self.info(g))
            self._upd(g, 'others', tok, 'UserJoined', user['name'])
            self._joined_state(g, tok)
            self._p(f"{user['name']} entrou em {g['name']!r} (estado {g['state']})")

    def leave(self, tok, user):
        with self.lock:
            s = self.session(tok, user)
            if not s['group']:
                self._upd_to(tok, 'NotInGroup')
                return
            self._leave(s)

    def _need_group(self, tok, user):
        s = self.session(tok, user)
        g = self.groups.get(s['group']) if s['group'] else None
        if not g:
            self._upd_to(tok, 'NotInGroup')
        return g

    def set_new_queue(self, tok, user, b):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            ids = [guid_n(i) for i in (b.get('playingqueue') or []) if i]
            try:
                pos = int(b.get('playingitemposition') or 0)
            except (TypeError, ValueError):
                pos = -1
            if not ids or not 0 <= pos < len(ids) or any(i not in self.lib.items for i in ids):
                self._p(f"SetNewQueue ignorado (fila invalida: {ids}, {pos})")
                return
            now = time.time()
            g['playlist'] = [{'ItemId': i, 'PlaylistItemId': uuid.uuid4().hex} for i in ids]
            g['index'], g['last_update'] = pos, now
            g['runtime'] = self.lib.items[ids[pos]].get('RunTimeTicks') or 0
            g['position'] = self._clamp(g, b.get('startpositionticks'))
            g['last_activity'] = now
            self._enter_waiting(g, True)
            g['wait_since'] = now
            self._upd(g, 'all', tok, 'PlayQueue', self._queue(g, 'NewPlaylist'))
            self._set_all_buffering(g, True)

    def _wrong_item(self, g, tok, pid):
        if guid_n(pid) != self._pid(g):
            self._upd(g, 'current', tok, 'PlayQueue', self._queue(g, 'SetCurrentItem'))
            g['members'][tok]['buffering'] = True
            return True
        return False

    def ready(self, tok, user, b):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            st = g['state']
            if st == 'Playing':
                return self._cmd(g, 'current', tok, 'Unpause')
            if st == 'Paused':
                return self._cmd(g, 'current', tok, 'Pause')
            if st == 'Idle':
                return self._cmd(g, 'current', tok, 'Stop')
            if self._wrong_item(g, tok, b.get('playlistitemid')):
                return
            now = time.time()
            is_playing = bool(b.get('isplaying'))
            when = parse_iso(b.get('when'))
            elapsed = (now - when) if when is not None else 0.0
            if abs(elapsed) > self.TIME_SYNC_OFFSET or not is_playing:
                elapsed = 0.0
            req = self._clamp(g, b.get('positionticks'))
            delay = g['position'] - (req + elapsed * TICKS)    # ticks
            me = g['members'][tok]
            if g['resume']:
                tol = (self.MAX_CATCHUP if is_playing else self.MAX_PLAYBACK_OFFSET) * TICKS
                if abs(delay) > tol:
                    me['buffering'] = True
                    self._cmd(g, 'current', tok, 'Seek')
                    return self._state_update(g, tok, 'Ready')
                me['buffering'] = False
                if self._buffering(g):
                    # os outros ainda carregam: este pausa quando chegar na posicao do grupo
                    return self._cmd(g, 'current', tok, 'Pause', when=now + delay / TICKS)
                hp = max(m['ping'] for m in g['members'].values())
                if delay > 2 * hp * 10_000:
                    g['last_activity'] = now + delay / TICKS
                    self._cmd(g, 'others' if is_playing else 'all', tok, 'Unpause')
                else:
                    g['last_activity'] = now + self._delay(g)
                    self._cmd(g, 'all', tok, 'Unpause')
                g['state'] = 'Playing'
                g['wait_since'] = None
                self._state_update(g, tok, 'Ready')
            else:
                if abs(g['position'] - req) > self.MAX_PLAYBACK_OFFSET * TICKS:
                    me['buffering'] = True
                    self._cmd(g, 'current', tok, 'Seek')
                    return self._state_update(g, tok, 'Ready')
                me['buffering'] = False
                if not self._buffering(g):
                    g['last_activity'] = now
                    g['state'] = 'Paused'
                    g['wait_since'] = None
                    self._cmd(g, 'all', tok, 'Pause')
                    self._state_update(g, tok, 'Pause' if g['initial'] == 'Playing' else 'Ready')

    def buffering(self, tok, user, b):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            st = g['state']
            if st == 'Idle':
                return self._cmd(g, 'current', tok, 'Stop')
            if st == 'Playing' and time.time() < g['ignore_buffer_until']:
                return
            if self._wrong_item(g, tok, b.get('playlistitemid')):
                return
            me = g['members'][tok]
            if st == 'Playing':
                now = time.time()
                g['position'] = self._clamp(g, g['position'] + max(0.0, now - g['last_activity']) * TICKS)
                g['last_activity'] = now
                self._enter_waiting(g, True)
                me['buffering'] = True
                self._cmd(g, 'ready', tok, 'Pause')
            elif st == 'Paused':
                self._enter_waiting(g, False)
                me['buffering'] = True
                self._cmd(g, 'current', tok, 'Pause')
            else:
                me['buffering'] = True
                if not g['resume']:
                    self._cmd(g, 'current', tok, 'Pause')
            self._state_update(g, tok, 'Buffer')

    def pause(self, tok, user):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            st = g['state']
            if st == 'Playing':
                self._to_paused(g, tok, 'Pause', from_playing=True)
            elif st == 'Paused':
                self._cmd(g, 'current', tok, 'Pause')
            elif st == 'Waiting':
                g['resume'] = False
                self._state_update(g, tok, 'Pause')
            else:
                self._cmd(g, 'current', tok, 'Stop')

    def unpause(self, tok, user):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            st = g['state']
            if st == 'Paused':
                self._to_playing(g, tok, 'Unpause')
            elif st == 'Playing':
                self._cmd(g, 'current', tok, 'Unpause')
            elif st == 'Waiting':
                self._force_unpause(g, tok)
            elif g['playlist']:
                # Idle com fila: recomeca o filme do zero (evite)
                now = time.time()
                g['position'], g['last_activity'], g['last_update'] = 0, now, now
                self._enter_waiting(g, True)
                self._upd(g, 'all', tok, 'PlayQueue', self._queue(g, 'NewPlaylist'))
                self._set_all_buffering(g, True)
            else:
                self._cmd(g, 'current', tok, 'Stop')

    def seek(self, tok, user, ticks):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            st = g['state']
            if st == 'Idle':
                return self._cmd(g, 'current', tok, 'Stop')
            resume = True if st == 'Playing' else (False if st == 'Paused' else g['resume'])
            self._enter_waiting(g, resume)
            g['wait_since'] = time.time()
            g['position'] = self._clamp(g, ticks)
            g['last_activity'] = time.time()
            self._cmd(g, 'all', tok, 'Seek')
            self._set_all_buffering(g, True)
            self._state_update(g, tok, 'Seek')

    def stop(self, tok, user):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            prev = g['state']
            g['state'], g['position'], g['last_activity'], g['wait_since'] = 'Idle', 0, time.time(), None
            self._set_all_buffering(g, False)
            if prev != 'Idle':
                self._cmd(g, 'all', tok, 'Stop')
                self._state_update(g, tok, 'Stop')
            else:
                self._cmd(g, 'current', tok, 'Stop')

    def ping(self, tok, user, ms):
        with self.lock:
            g = self._need_group(tok, user)
            if not g:
                return
            try:
                ms = int(float(ms))
            except (TypeError, ValueError):
                return
            g['members'][tok]['ping'] = max(0, min(ms, self.MAX_PING))

    def set_ignore_wait(self, tok, user, flag):
        with self.lock:
            g = self._need_group(tok, user)
            if g:
                g['members'][tok]['ignore_wait'] = bool(flag)

    def state(self):
        with self.lock:
            return [{'GroupId': g['id'], 'GroupName': g['name'], 'State': g['state'], 'PositionTicks': int(g['position']),
                     'Playlist': g['playlist'], 'Members': {self.sessions[t]['name'] + '#' + t[:6]: dict(m) for t, m in g['members'].items()}}
                    for g in self.groups.values()]


def collection_key(name):
    words = re.sub(r'[:\-–—].*$', '', name).strip().split()[:2]
    return norm(' '.join(words)) if len(words) == 2 else None


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    server_version = 'Kestrel'
    sys_version = ''
    lib: Library = None
    accounts: Accounts = None
    casa: Casa = None
    sp: SyncPlay = None
    web_root = DEFAULT_WEB
    all_fields = False
    quiet_static = False
    strict_auth = False   # como o Jellyfin 12.4 com EnableLegacyAuthorization=false (so /jf)

    # ------------------------------------------------------------ base
    def log_message(self, fmt, *args):
        pass

    def _log(self, status, size):
        if self.quiet_static and not (self.path.startswith('/jf') or self.path.startswith('/api') or self.path.startswith('/mock')):
            return
        path = re.sub(r'(?i)((?:api_?key|ApiKey)=)[^&]+', r'\1***', self.path)
        ms = (time.perf_counter() - self._t0) * 1000
        flag = '  <-- NAO IMPLEMENTADO' if getattr(self, '_unhandled', False) else ''
        rng = f" [{self.headers.get('Range')}]" if self.headers.get('Range') else ''
        print(f"{time.strftime('%H:%M:%S')} {self.command:6} {path}{rng} -> {status} ({ms:.0f} ms, {size} B){flag}", flush=True)

    def _cors(self):
        self.send_header('Access-Control-Allow-Origin', self.headers.get('Origin') or '*')
        self.send_header('Vary', 'Origin')
        self.send_header('Access-Control-Allow-Credentials', 'true')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, HEAD, OPTIONS, PATCH')
        self.send_header('Access-Control-Allow-Headers', self.headers.get('Access-Control-Request-Headers') or
                         'Authorization, X-Emby-Authorization, X-Emby-Token, X-MediaBrowser-Token, Content-Type, Range, Accept')
        self.send_header('Access-Control-Expose-Headers', 'Content-Range, Content-Length, Accept-Ranges, ETag')
        self.send_header('Access-Control-Max-Age', '600')

    def send(self, status, body=b'', ctype=None, headers=None):
        if isinstance(body, str):
            body = body.encode('utf-8')
        self.send_response(status)
        self._cors()
        if ctype:
            self.send_header('Content-Type', ctype)
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        if status != 304:
            self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if self.command != 'HEAD' and body and status not in (204, 304):
            self.wfile.write(body)
        self._log(status, len(body))

    def json(self, obj, status=200):
        self.send(status, json.dumps(obj, ensure_ascii=False, separators=(',', ':')), 'application/json; charset=utf-8')

    def empty(self, status=204):
        self.send(status)

    def not_found(self, unhandled=False):
        self._unhandled = unhandled
        self.send(404, b'', 'text/plain')

    def body_json(self):
        n = int(self.headers.get('Content-Length') or 0)
        raw = self.rfile.read(n) if n else b''
        if not raw:
            return {}
        try:
            return json.loads(raw.decode('utf-8'))
        except ValueError:
            return {}

    def drain(self):
        n = int(self.headers.get('Content-Length') or 0)
        return self.rfile.read(n) if n else b''

    def token(self, api=False):
        """api=True: regras da /api do site (spec/recursos.md 0.3). --strict-auth no /jf: so o cabecalho
        Authorization (Token="...") e ?ApiKey=, como o Jellyfin 12.4 sem a autorizacao antiga."""
        q = self.q
        strict = self.strict_auth and not api
        for k in (('apikey',) if strict else ('apikey', 'api_key')):
            if q.get(k):
                return q[k]
        if not strict:
            for h in ('X-Emby-Token', 'X-MediaBrowser-Token'):
                if self.headers.get(h):
                    return self.headers[h]
        for h in (('Authorization',) if strict else ('Authorization', 'X-Emby-Authorization')):
            m = re.search(r'Token="([^"]*)"', self.headers.get(h) or '')
            if m and m.group(1):
                return m.group(1)
        return None

    def me(self, api=False):
        """-> (token, conta) ou (token|None, None)."""
        tok = self.token(api)
        return tok, self.accounts.for_token(tok, self.strict_auth)

    def device_name(self, tok):
        meta = dict(re.findall(r'(\w+)="([^"]*)"', self.headers.get('Authorization') or self.headers.get('X-Emby-Authorization') or ''))
        return meta.get('Device') or self.accounts.device(tok).get('Device') or ''

    # ------------------------------------------------------------ arquivos
    def send_file(self, path, ctype, cache='no-cache', ranges=True):
        try:
            size = os.path.getsize(path)
        except OSError:
            return self.not_found()
        start, end, status = 0, size - 1, 200
        rng = self.headers.get('Range') if ranges else None
        if rng:
            m = re.match(r'bytes=(\d*)-(\d*)$', rng.strip())
            if m and (m.group(1) or m.group(2)):
                if m.group(1):
                    start = int(m.group(1))
                    end = min(int(m.group(2)), size - 1) if m.group(2) else size - 1
                else:
                    start = max(0, size - int(m.group(2)))
                if start >= size or start > end:
                    self.send_response(416)
                    self._cors()
                    self.send_header('Content-Range', f'bytes */{size}')
                    self.send_header('Content-Length', '0')
                    self.end_headers()
                    return self._log(416, 0)
                status = 206
        length = end - start + 1
        self.send_response(status)
        self._cors()
        self.send_header('Content-Type', ctype)
        self.send_header('Accept-Ranges', 'bytes' if ranges else 'none')
        self.send_header('Content-Length', str(length))
        self.send_header('Cache-Control', cache)
        self.send_header('Last-Modified', self.date_time_string(int(os.path.getmtime(path))))
        if status == 206:
            self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
        self.end_headers()
        if self.command != 'HEAD':
            with open(path, 'rb') as fh:
                fh.seek(start)
                left = length
                while left > 0:
                    chunk = fh.read(min(256 * 1024, left))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    left -= len(chunk)
        self._log(status, length)

    # ------------------------------------------------------------ despacho
    def do_OPTIONS(self):
        self._t0 = time.perf_counter()
        self.q = {}
        self.send(204)

    def do_GET(self):
        self._dispatch()

    def do_HEAD(self):
        self._dispatch()

    def do_POST(self):
        self._dispatch()

    def do_DELETE(self):
        self._dispatch()

    def do_PUT(self):
        self._dispatch()

    def do_PATCH(self):
        self._dispatch()

    def _dispatch(self):
        self._recv_wall = time.time()
        self._t0 = time.perf_counter()
        self._unhandled = False
        u = urlsplit(self.path)
        self.q = {k.lower(): v for k, v in parse_qsl(u.query, keep_blank_values=True)}
        path = unquote(u.path)
        try:
            if (path == '/jf' or path.startswith('/jf/')) and self.command == 'GET' \
                    and (self.headers.get('Upgrade') or '').lower() == 'websocket':
                self.websocket()
            elif path == '/jf' or path.startswith('/jf/'):
                self.api(path[3:] or '/')
            elif path.startswith('/api/'):
                self.custom_api(path)
            elif path.startswith('/mock/'):
                self.mock_api(path)
            else:
                self.static(path)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass
        except Exception as e:  # noqa: BLE001
            import traceback
            traceback.print_exc()
            try:
                self.json({'error': str(e)}, 500)
            except Exception:  # noqa: BLE001
                pass

    # ------------------------------------------------------------ fora do /jf
    def custom_api(self, path):
        if path == '/api/config':
            host = self.headers.get('Host') or f'localhost:{self.server.server_address[1]}'
            return self.json({'lanBase': f'http://{host}/jf'})
        if path == '/api/log':
            raw = self.drain()
            print('           /api/log', raw.decode('utf-8', 'replace')[:300], flush=True)
            return self.empty()
        tok, me = self.me(api=True)
        if not me:
            self.drain()
            return self.json({'error': 'login'}, 401)
        try:
            return self.casa_api(path, me)
        except ApiError as e:
            return self.json({'error': e.code}, e.status)

    # ------------------------------------------------ 12. painel do admin (dados de exemplo)
    def painel_titulos(self):
        its = list(self.lib.items.values())
        filmes = sorted((i for i in its if i.get('Type') == 'Movie'), key=lambda i: i['Name'])
        eps = sorted((i for i in its if i.get('Type') == 'Episode'), key=lambda i: (i.get('SeriesName') or '', i.get('ParentIndexNumber') or 0, i.get('IndexNumber') or 0))
        return filmes, eps

    def painel_item(self, it):
        ep = it.get('Type') == 'Episode'
        return {'itemId': it['Id'], 'chave': None, 'tipo': 'ep' if ep else 'filme', 'titulo': it['Name'], 'ano': it.get('ProductionYear'),
                'serieId': it.get('SeriesId') if ep else None, 'serie': it.get('SeriesName') if ep else None,
                'ep': f"T{it.get('ParentIndexNumber')}:E{it.get('IndexNumber')}" if ep else None,
                'dur': (it.get('RunTimeTicks') or 0) / TICKS or None}

    def painel_gente(self):
        return [{'id': u['id'], 'nome': u['name']} for u in list(self.casa.acc.users.values())]

    def painel_agora(self):
        filmes, eps = self.painel_titulos()
        g = self.painel_gente()
        t0 = time.time() % 1800
        tocam = [(eps or filmes)[0], filmes[3 % len(filmes)], filmes[5 % len(filmes)]]
        extra = [
            {'pos': 600 + t0, 'pausado': False, 'aparelho': 'iPhone \u00b7 Safari', 'rede': 'tailscale', 'video': {'convertendo': False, 'altura': 808, 'largura': 1920, 'mbps': None}},
            {'pos': 1500 + t0, 'pausado': False, 'aparelho': 'PC \u00b7 Chrome', 'rede': 'casa', 'video': {'convertendo': True, 'altura': 720, 'largura': 1280, 'mbps': 4.2}},
            {'pos': 2400, 'pausado': True, 'aparelho': 'iPad \u00b7 Safari', 'rede': 'casa', 'video': {'convertendo': False, 'altura': 1080, 'largura': 1920, 'mbps': None}}]
        viv = [{'id': f's{n}', 'de': g[(n + 1) % len(g)], 'semSinal': 0, 'inicio': None, **self.painel_item(it), **e} for n, (it, e) in enumerate(zip(tocam, extra))]
        return {'t': now_iso(), 'assistindo': viv, 'online': [{'de': g[0], 'aparelho': 'PC \u00b7 Chrome', 'rede': 'pc', 't': now_iso()}]}

    def painel_resumo(self):
        filmes, eps = self.painel_titulos()
        g = self.painel_gente()
        agora = time.time()
        iso = lambda s: time.strftime('%Y-%m-%dT%H:%M:%S.000Z', time.gmtime(s))
        horas = [1.6, 0, 2.2, 3.4, 0.7, 5.1, 2.8]
        rec = []
        for n in range(10):
            it = self.painel_item((eps if eps and n % 3 == 0 else filmes)[n % len(eps if eps and n % 3 == 0 else filmes)])
            d = it['dur'] or 5400
            f = [1, .42, .97, .15][n % 4]
            rec.append({**it, 't': iso(agora - 5400 - n * 14000), 'de': g[n % len(g)], 'seg': int(d * f), 'pos': d * f, 'terminou': f >= .9, 'aparelho': ['iPhone \u00b7 Safari', 'PC \u00b7 Chrome'][n % 2]})
        return {'dias': [{'dia': time.strftime('%Y-%m-%d', time.gmtime(agora - 10800 - (6 - i) * 86400)), 'seg': int(h * 3600)} for i, h in enumerate(horas)],
                'pessoas': [{**p, 'seg': s, 'titulos': 2} for p, s in zip(g, (25200, 18000, 9900, 3780))], 'recentes': rec, 'pedidos': 2,
                'servidor': {'jellyfin': '12.4', 'filmes': len(filmes), 'series': 1, 'episodios': len(eps), 'ligadoDesde': iso(agora - 3.2 * 86400),
                             'discos': [{'nome': 'Z:', 'livre': 412e9, 'total': 2e12}]}}

    def casa_api(self, path, me):
        """spec/recursos.md: 0.6, 1, 2.3, 2.4, 3, 5.1, 8, 9.1 (9.2 sem TMDB), 11 (Comunidade)."""
        c, m = self.casa, self.command
        seg = [s for s in path.split('/')[2:] if s]
        name = seg[0] if seg else ''
        arg = '/'.join(seg[1:])
        body = self.body_json() if m in ('POST', 'PUT', 'PATCH', 'DELETE') else {}
        if not isinstance(body, dict):
            raise ApiError(400, 'json')
        if name == 'eu' and not arg and m == 'GET':
            return self.json(c.eu(me))
        if name == 'estado' and not arg and m == 'GET':
            return self.json(c.estado(me))
        if name == 'admin' and arg in ('agora', 'resumo') and m == 'GET':
            if not me['admin']:
                raise ApiError(403, 'admin')
            return self.json(self.painel_agora() if arg == 'agora' else self.painel_resumo())
        if name == 'historico' and not arg and m == 'GET':
            return self.json(c.historico_de(me))
        if name == 'convites':
            if not arg and m == 'GET':
                return self.json(c.convites_de(me))
            if not arg and m == 'POST':
                return self.json(c.convite_novo(me, body))
            if arg and m == 'DELETE':
                return self.json(c.convite_apagar(me, arg))
        if name == 'sala' and arg and '/' not in arg:
            if m == 'GET':
                return self.json(c.sala(arg, self.q.get('desde')))
            if m == 'POST':
                return self.json(c.sala_aviso(me, arg, body))
        if name == 'notas':
            if not arg and m == 'GET':
                return self.json(c.notas_todas())
            if arg and m == 'PUT':
                return self.json(c.nota_gravar(me, arg, body))
        if name == 'diario':
            if not arg and m == 'GET':
                return self.json(c.diario_meu(me))
            if not arg and m == 'POST':
                return self.json(c.diario_gravar(me, body))
            if arg and m == 'GET':
                return self.json(c.diario_filme(me, arg))
            if arg and m == 'DELETE':
                return self.json(c.diario_apagar(me, arg))
        if name == 'comunidade' and arg == 'agora' and m == 'GET':
            return self.json({'assistindo': [{k: v for k, v in s.items() if k not in ('id', 'aparelho', 'rede', 'video', 'inicio', 'semSinal')}
                                             for s in self.painel_agora()['assistindo']]})
        if name in ('comunidade', 'listas', 'curtir', 'comentarios', 'avisos'):
            return self.json(c.comunidade(me, name, seg[1:], m, body, self.q))
        if name == 'nossa-lista':
            if not arg and m == 'GET':
                return self.json(c.nossa_lista(me))
            if not arg and m == 'POST':
                return self.json(c.nossa_add(me, body))
            if not arg and m == 'DELETE':
                return self.json(c.nossa_del(me, body))
            if arg == 'progresso' and m == 'POST':
                return self.json(c.nossa_progresso(me, body))
        if name == 'pedidos':
            if not arg and m == 'GET':
                return self.json(c.pedidos_de(me))
            if not arg and m == 'POST':
                return self.json(c.pedido_novo(me, body))
            if arg and m == 'PATCH':
                return self.json(c.pedido_mudar(me, arg, body))
            if arg and m == 'DELETE':
                return self.json(c.pedido_apagar(me, arg))
        if name in ('saga', 'tmdb-img'):
            return self.json({'error': 'tmdb'}, 404)   # sem TMDB_KEY no mock (tmdb: false)
        self._unhandled = True
        return self.json({'error': 'rota'}, 404)

    def mock_api(self, path):
        lib = self.lib
        if path == '/mock/reset' and self.command == 'POST':
            lib.reset()
            self.casa.reset()
            return self.json({'ok': True})
        if path == '/mock/state':
            return self.json({'UserName': lib.user_name, 'UserData': {lib.items[i]['Name']: lib.ud(i) for i in lib.order},
                              'Ids': lib.raw.get('Ids'), 'Token': TOKEN, 'UserId': lib.user_id,
                              'Users': [{'Id': u['id'], 'Name': u['name'], 'IsAdministrator': u['admin'],
                                         'SyncPlayAccess': u['sync']} for u in self.accounts.all()],
                              'SyncPlay': self.sp.state()})
        self.not_found(True)

    # ------------------------------------------------------------ WebSocket do Jellyfin
    def websocket(self):
        tok, user = self.me()
        if not user:
            return self.send(401, b'', 'text/plain')
        key = (self.headers.get('Sec-WebSocket-Key') or '').strip()
        if not key or 'upgrade' not in (self.headers.get('Connection') or '').lower():
            return self.send(400, b'', 'text/plain')
        accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode('ascii')).digest()).decode('ascii')
        self.send_response(101, 'Switching Protocols')
        self.send_header('Upgrade', 'websocket')
        self.send_header('Connection', 'Upgrade')
        self.send_header('Sec-WebSocket-Accept', accept)
        self.end_headers()
        self.wfile.flush()
        self._log(101, 0)
        self.close_connection = True
        ws = WSConn(self, tok)
        self.sp.attach(tok, user, ws)
        frag_op, buf = None, b''
        try:
            while True:
                f = ws.read_frame()
                if f is None:
                    break
                fin, op, data = f
                ws.last_recv, ws.forced = time.time(), False
                if op == 8:   # close: responde com o mesmo codigo
                    ws.send_frame(8, data[:2])
                    break
                if op == 9:
                    ws.send_frame(10, data)
                    continue
                if op == 10:
                    continue
                if op in (1, 2):
                    frag_op, buf = op, data
                elif op == 0 and frag_op is not None:
                    buf += data
                else:
                    break
                if fin:
                    if frag_op == 1:
                        self.sp.on_message(ws, buf.decode('utf-8', 'replace'))
                    frag_op, buf = None, b''
        except (OSError, ValueError):
            pass
        finally:
            with ws.lock:
                ws.closed = True
            self.sp.detach(ws)
            try:
                self.connection.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def static(self, path):
        if self.command not in ('GET', 'HEAD'):
            return self.not_found(True)
        rel = path.lstrip('/') or 'index.html'
        full = os.path.normpath(os.path.join(self.web_root, rel))
        if not full.startswith(os.path.normpath(self.web_root)):
            return self.not_found()
        if os.path.isdir(full):
            full = os.path.join(full, 'index.html')
        if not os.path.isfile(full):
            return self.not_found()
        ext = os.path.splitext(full)[1].lower()
        self.send_file(full, STATIC_TYPES.get(ext, 'application/octet-stream'), 'no-cache')

    # ------------------------------------------------------------ /jf
    def api(self, p):
        lib = self.lib
        lp = p.lower().rstrip('/') or '/'
        m_ = self.command
        seg = [s for s in p.split('/') if s]
        lseg = [s.lower() for s in seg]

        # ---- publicos
        if lp in ('/system/info/public', '/system/info'):
            return self.json({'LocalAddress': f"http://{self.headers.get('Host', 'localhost')}/jf", 'ServerName': lib.server_name,
                              'Version': VERSION, 'ProductName': 'Jellyfin Server', 'OperatingSystem': '',
                              'Id': lib.server_id, 'StartupWizardCompleted': True})
        if lp == '/system/ping':
            return self.send(200, '"Jellyfin Server"', 'application/json')
        if lp == '/users/public':
            return self.json([lib.public_user(u) for u in self.accounts.all()])
        if lp == '/getutctime' and m_ in ('GET', 'HEAD'):
            return self.json({'RequestReceptionTime': iso_ticks(self._recv_wall), 'ResponseTransmissionTime': iso_ticks(time.time())})
        if lp == '/branding/configuration':
            return self.json({'LoginDisclaimer': '', 'CustomCss': '', 'SplashscreenEnabled': False})
        if lp == '/users/authenticatebyname' and m_ == 'POST':
            return self.authenticate()
        if len(lseg) >= 4 and lseg[0] == 'items' and lseg[2] == 'images' and m_ in ('GET', 'HEAD'):
            return self.image(seg[1], seg[3], seg[4] if len(seg) > 4 else '0')
        if len(lseg) >= 5 and lseg[0] == 'videos' and 'subtitles' in lseg and m_ in ('GET', 'HEAD'):
            return self.subtitle(seg)

        # ---- daqui em diante precisa de token (qualquer um serve; com --strict-auth so os emitidos)
        tok, user = self.me()
        if not user:
            self.drain()
            return self.send(401, b'', 'text/plain')

        if lp == '/users/me':
            return self.json(lib.user(user))
        if len(lseg) == 2 and lseg[0] == 'users' and m_ == 'GET' and self.accounts.get(lseg[1]):
            return self.json(lib.user(self.accounts.get(lseg[1])))
        if lseg and lseg[0] == 'syncplay':
            return self.syncplay(lseg, tok, user)
        if lp == '/sessions/logout':
            self.drain()
            return self.empty()
        if lp in ('/sessions/playing', '/sessions/playing/progress', '/sessions/playing/stopped') and m_ == 'POST':
            return self.report(lp.rsplit('/', 1)[-1])
        if lp in ('/sessions/playing/ping', '/sessions/capabilities', '/sessions/capabilities/full', '/library/refresh'):
            self.drain()
            return self.empty()
        if lp == '/sessions':
            return self.json([])
        if lp == '/videos/activeencodings' and m_ == 'DELETE':
            return self.empty()
        if lp in ('/userviews',) or (len(lseg) == 3 and lseg[0] == 'users' and lseg[2] == 'views'):
            return self.json({'Items': [{'Name': 'Filmes', 'ServerId': lib.server_id, 'Id': 'f137a2dd21bbc1b99aa5c0f6bf02a805',
                                         'CollectionType': 'movies', 'Type': 'CollectionFolder', 'IsFolder': True,
                                         'ImageTags': {}, 'BackdropImageTags': []}], 'TotalRecordCount': 1, 'StartIndex': 0})
        if lp == '/genres':
            names = sorted({g for it in lib.items.values() for g in it.get('Genres', [])}, key=norm)
            return self.json({'Items': [{'Name': g, 'Id': hashlib.md5(('genre:' + g).encode()).hexdigest(), 'Type': 'Genre', 'ServerId': lib.server_id}
                                        for g in names], 'TotalRecordCount': len(names), 'StartIndex': 0})

        # /Users/{uid}/... -> forma nova equivalente
        if len(lseg) >= 3 and lseg[0] == 'users':
            rest = lseg[2:]
            rseg = seg[2:]
            if rest == ['items']:
                return self.items_query()
            if rest == ['items', 'resume']:
                return self.resume()
            if rest == ['items', 'latest']:
                return self.latest()
            if len(rest) == 2 and rest[0] == 'items':
                return self.item(rseg[1])
            if len(rest) == 3 and rest[0] == 'items' and rest[2] == 'userdata':
                return self.userdata(rseg[1])
            if len(rest) == 2 and rest[0] == 'favoriteitems':
                return self.favorite(rseg[1])
            if len(rest) == 2 and rest[0] == 'playeditems':
                return self.played(rseg[1])

        if lp == '/items':
            return self.items_query()
        if lp in ('/useritems/resume', '/items/resume'):
            return self.resume()
        if lp == '/items/latest':
            return self.latest()
        if len(lseg) == 2 and lseg[0] == 'items' and m_ in ('GET', 'HEAD'):
            return self.item(seg[1])
        if len(lseg) == 3 and lseg[0] in ('items', 'movies', 'shows') and lseg[2] == 'similar':
            return self.similar(seg[1])
        if lp == '/shows/nextup':
            return self.next_up()
        if len(lseg) == 3 and lseg[0] == 'shows' and lseg[2] in ('seasons', 'episodes'):
            return self.seasons(seg[1]) if lseg[2] == 'seasons' else self.episodes(seg[1])
        if len(lseg) == 3 and lseg[0] == 'items' and lseg[2] == 'playbackinfo':
            return self.playback_info(seg[1])
        if len(lseg) == 3 and lseg[0] == 'useritems' and lseg[2] == 'userdata':
            return self.userdata(seg[1])
        if len(lseg) == 2 and lseg[0] == 'userfavoriteitems':
            return self.favorite(seg[1])
        if len(lseg) == 2 and lseg[0] == 'userplayeditems':
            return self.played(seg[1])
        if len(lseg) == 2 and lseg[0] == 'displaypreferences':
            return self.json({'Id': seg[1], 'SortBy': 'SortName', 'SortOrder': 'Ascending', 'CustomPrefs': {}, 'Client': self.q.get('client', 'emby')})

        if len(lseg) >= 3 and lseg[0] == 'videos':
            iid = seg[1]
            if iid not in lib.items:
                return self.not_found()
            name = lseg[2]
            if name.startswith('stream') and len(lseg) == 3:
                return self.send_file(os.path.join(VID, 'test.mp4'), 'video/mp4', 'no-cache')
            if name in ('master.m3u8', 'main.m3u8') and len(lseg) == 3:
                return self.hls_master(iid)
            if name == 'hls' and len(lseg) == 5 and lseg[3] in ('por', 'eng'):
                return self.hls_file(lseg[3], seg[4])

        self.drain()
        self.not_found(True)

    # ------------------------------------------------------------ handlers
    def authenticate(self):
        b = self.body_json()
        user = str(b.get('Username') or b.get('username') or '').strip()
        pw = str(b.get('Pw') or b.get('pw') or b.get('Password') or '')
        if not user or pw == 'errada':
            return self.send(401, 'Error processing request.', 'text/plain')
        lib = self.lib
        auth = self.headers.get('Authorization') or self.headers.get('X-Emby-Authorization') or ''
        meta = dict(re.findall(r'(\w+)="([^"]*)"', auth))
        acc, token = self.accounts.login(user, meta)
        self.json({
            'User': lib.user(acc),
            'SessionInfo': {'PlayState': {'CanSeek': False, 'IsPaused': False, 'IsMuted': False, 'RepeatMode': 'RepeatNone'},
                            'AdditionalUsers': [], 'Capabilities': {'PlayableMediaTypes': [], 'SupportedCommands': [],
                                                                    'SupportsMediaControl': False, 'SupportsPersistentIdentifier': True},
                            'RemoteEndPoint': self.client_address[0], 'PlayableMediaTypes': [], 'Id': uuid.uuid4().hex,
                            'UserId': acc['id'], 'UserName': acc['name'], 'Client': meta.get('Client', ''),
                            'LastActivityDate': now_iso(), 'DeviceName': meta.get('Device', ''), 'DeviceId': meta.get('DeviceId', ''),
                            'ApplicationVersion': meta.get('Version', ''), 'IsActive': True, 'SupportsMediaControl': False,
                            'SupportsRemoteControl': False, 'HasCustomDeviceName': False, 'ServerId': lib.server_id,
                            'SupportedCommands': []},
            'AccessToken': token,
            'ServerId': lib.server_id,
        })

    def syncplay(self, lseg, tok, user):
        """/SyncPlay/* com as politicas do Jellyfin (spec/syncplay-notas.md 1 e 3). Erros de grupo vao pela WS."""
        sp, m_ = self.sp, self.command
        op = lseg[1] if len(lseg) > 1 else ''
        raw = self.body_json() if m_ == 'POST' else {}
        b = {str(k).lower(): v for k, v in raw.items()} if isinstance(raw, dict) else {}
        access = user['sync']
        in_group = sp.user_in_group(user['id'])
        can_join = access in ('CreateAndJoinGroups', 'JoinGroups')
        if not (can_join or in_group):
            return self.send(403, b'', 'text/plain')
        if m_ == 'GET' and len(lseg) == 2:
            if not can_join:
                return self.send(403, b'', 'text/plain')
            if op == 'list':
                return self.json(sp.list())
            info = sp.get(op)
            return self.json(info) if info else self.send(404, b'', 'text/plain')
        if m_ != 'POST' or len(lseg) != 2:
            return self.not_found(True)
        if op == 'new':
            if access != 'CreateAndJoinGroups':
                return self.send(403, b'', 'text/plain')
            return self.json(sp.new(tok, user, b.get('groupname')))
        if op == 'join':
            if not can_join:
                return self.send(403, b'', 'text/plain')
            sp.join(tok, user, b.get('groupid'))
            return self.empty()
        handlers = {
            'leave': lambda: sp.leave(tok, user),
            'setnewqueue': lambda: sp.set_new_queue(tok, user, b),
            'ready': lambda: sp.ready(tok, user, b),
            'buffering': lambda: sp.buffering(tok, user, b),
            'pause': lambda: sp.pause(tok, user),
            'unpause': lambda: sp.unpause(tok, user),
            'stop': lambda: sp.stop(tok, user),
            'seek': lambda: sp.seek(tok, user, b.get('positionticks')),
            'ping': lambda: sp.ping(tok, user, b.get('ping')),
            'setignorewait': lambda: sp.set_ignore_wait(tok, user, b.get('ignorewait')),
        }
        if op not in handlers:
            return self.not_found(True)
        if not in_group:   # SyncPlayIsInGroup: o usuario precisa ter alguma sessao num grupo
            return self.send(403, b'', 'text/plain')
        handlers[op]()
        self.empty()

    def fields(self):
        if self.all_fields:
            return None
        return [f.strip() for f in self.q.get('fields', '').split(',') if f.strip()]

    def want_userdata(self):
        return self.q.get('enableuserdata', 'true').lower() != 'false'

    def items_query(self):
        lib, q = self.lib, self.q
        ids = list(lib.order)
        types = [t.strip().lower() for t in (q.get('includeitemtypes') or '').split(',') if t.strip()]
        if types:   # Movie, Series, Season, Episode
            ids = [i for i in lib.order + lib.tv_order if lib.items[i].get('Type', 'Movie').lower() in types]
        if q.get('excludeitemtypes'):
            ex = [t.strip().lower() for t in q['excludeitemtypes'].split(',')]
            ids = [i for i in ids if lib.items[i].get('Type', 'Movie').lower() not in ex]
        if q.get('parentid'):
            ids = [i for i in ids if lib.items[i].get('ParentId') == q['parentid'] or lib.items[i].get('SeriesId') == q['parentid']]
        if q.get('ids'):
            want = [i.strip() for i in q['ids'].split(',')]
            ids = [i for i in want if i in lib.items]
        term = norm(q.get('searchterm', '').strip())
        if term:
            ids = [i for i in ids if term in norm(lib.items[i]['Name']) or term in norm(lib.items[i].get('OriginalTitle'))]
        if q.get('namestartswith'):
            ids = [i for i in ids if norm(lib.items[i]['Name']).startswith(norm(q['namestartswith']))]
        if q.get('genres'):
            gs = {norm(g) for g in q['genres'].split('|')}
            ids = [i for i in ids if gs & {norm(g) for g in lib.items[i].get('Genres', [])}]
        if q.get('years'):
            ys = {int(y) for y in q['years'].split(',') if y.strip().isdigit()}
            ids = [i for i in ids if lib.items[i].get('ProductionYear') in ys]
        if q.get('personids'):
            ps = set(q['personids'].split(','))
            ids = [i for i in ids if ps & {p['Id'] for p in lib.items[i].get('People', [])}]
        filters = {f.strip().lower() for f in q.get('filters', '').split(',') if f.strip()}
        if q.get('isfavorite', '').lower() == 'true':
            filters.add('isfavorite')
        if q.get('isplayed', '').lower() == 'true':
            filters.add('isplayed')
        if q.get('isplayed', '').lower() == 'false':
            filters.add('isunplayed')
        if 'isfavorite' in filters or 'isfavoriteorlikes' in filters:
            ids = [i for i in ids if lib.ud(i).get('IsFavorite')]
        if 'isplayed' in filters:
            ids = [i for i in ids if lib.ud(i).get('Played')]
        if 'isunplayed' in filters:
            ids = [i for i in ids if not lib.ud(i).get('Played')]
        if 'isresumable' in filters:
            ids = [i for i in ids if lib.ud(i).get('PlaybackPositionTicks') and not lib.ud(i).get('Played')]
        ids = self.sort(ids)
        total = len(ids)
        start = int(q.get('startindex') or 0)
        limit = int(q['limit']) if q.get('limit', '').isdigit() else None
        ids = ids[start:start + limit] if limit is not None else ids[start:]
        fields, ud = self.fields(), self.want_userdata()
        self.json({'Items': [lib.dto(i, fields, ud) for i in ids], 'TotalRecordCount': total, 'StartIndex': start})

    def sort(self, ids):
        lib, q = self.lib, self.q
        keys = [k.strip().lower() for k in q.get('sortby', '').split(',') if k.strip()]
        orders = [o.strip().lower() for o in q.get('sortorder', '').split(',') if o.strip()]
        for n, key in reversed(list(enumerate(keys))):
            desc = (orders[n] if n < len(orders) else (orders[-1] if orders else 'ascending')) == 'descending'
            def val(i, key=key):
                it, u = lib.items[i], lib.ud(i)
                return {
                    'sortname': norm(it.get('SortName') or it['Name']), 'name': norm(it['Name']),
                    'datecreated': it.get('DateCreated', ''), 'premieredate': it.get('PremiereDate', ''),
                    'productionyear': it.get('ProductionYear') or 0, 'communityrating': it.get('CommunityRating') or 0,
                    'criticrating': it.get('CriticRating') or 0, 'runtime': it.get('RunTimeTicks') or 0,
                    'dateplayed': u.get('LastPlayedDate') or '', 'datelastcontentadded': it.get('DateCreated', ''),
                    'playcount': u.get('PlayCount') or 0, 'isfavoriteorliked': 1 if u.get('IsFavorite') else 0,
                    'officialrating': it.get('OfficialRating') or '',
                }.get(key, 0)
            if key == 'random':
                import random
                ids = ids[:]
                random.shuffle(ids)
            else:
                ids = sorted(ids, key=val, reverse=desc)
        return ids

    def item(self, iid):
        lib = self.lib
        if iid in lib.items:
            return self.json(lib.dto(iid, None, True))
        if iid in lib.people:
            p = lib.people[iid]
            return self.json({'Name': p['Name'], 'ServerId': lib.server_id, 'Id': iid, 'Type': 'Person', 'IsFolder': False,
                              'ImageTags': {'Primary': p['PrimaryImageTag']} if p.get('PrimaryImageTag') else {},
                              'BackdropImageTags': [], 'LocationType': 'FileSystem', 'MediaType': 'Unknown'})
        self.not_found()

    def similar(self, iid):
        lib = self.lib
        if iid not in lib.items:
            return self.not_found()
        base = lib.items[iid]
        g0, c0 = set(base.get('Genres', [])), collection_key(base['Name'])
        scored = []
        for j in lib.order:
            if j == iid:
                continue
            it = lib.items[j]
            s = 2 * len(g0 & set(it.get('Genres', []))) + (3 if c0 and collection_key(it['Name']) == c0 else 0)
            if s > 0:
                scored.append((-s, -(it.get('CommunityRating') or 0), j))
        scored.sort()
        limit = int(self.q['limit']) if self.q.get('limit', '').isdigit() else 12
        ids = [j for *_, j in scored[:limit]]
        self.json({'Items': [lib.dto(j, self.fields(), self.want_userdata()) for j in ids], 'TotalRecordCount': len(ids), 'StartIndex': 0})

    def resume(self):
        lib = self.lib
        ids = [i for i in lib.order + lib.tv_order if lib.ud(i).get('PlaybackPositionTicks') and not lib.ud(i).get('Played')]
        types = [t.strip().lower() for t in (self.q.get('includeitemtypes') or '').split(',') if t.strip()]
        if types:
            ids = [i for i in ids if lib.items[i].get('Type', 'Movie').lower() in types]
        ids.sort(key=lambda i: lib.ud(i).get('LastPlayedDate') or '', reverse=True)
        limit = int(self.q['limit']) if self.q.get('limit', '').isdigit() else None
        ids = ids[:limit] if limit else ids
        self.json({'Items': [lib.dto(i, self.fields(), True) for i in ids], 'TotalRecordCount': len(ids), 'StartIndex': 0})

    # ---- séries (como o Jellyfin: /Shows/{id}/Seasons, /Shows/{id}/Episodes, /Shows/NextUp) ----
    def _list(self, ids, total=None):
        fields, ud = self.fields(), self.want_userdata()
        self.json({'Items': [self.lib.dto(i, fields, ud) for i in ids], 'TotalRecordCount': len(ids) if total is None else total,
                   'StartIndex': 0})

    def seasons(self, sid):
        lib = self.lib
        if (lib.items.get(sid) or {}).get('Type') != 'Series':
            return self.not_found()
        self._list(lib.seasons_of(sid))

    def episodes(self, sid):
        lib, q = self.lib, self.q
        if (lib.items.get(sid) or {}).get('Type') != 'Series':
            return self.not_found()
        season = int(q['season']) if q.get('season', '').isdigit() else None
        ids = lib.episodes_of(sid, q.get('seasonid') or None, season)
        if q.get('startitemid') in ids:
            ids = ids[ids.index(q['startitemid']):]
        limit = int(q['limit']) if q.get('limit', '').isdigit() else None
        self._list(ids[:limit] if limit else ids, len(ids))

    def next_up(self):
        """Como o Jellyfin: por série, o primeiro episódio não visto depois do último visto (Played,
        pela data). Se ele está pela metade, só entra com enableResumable (padrão true). Série sem
        episódio visto só entra sem disableFirstEpisode (o primeiro episódio)."""
        lib, q = self.lib, self.q
        only = q.get('seriesid')
        first_ok = q.get('disablefirstepisode', 'false').lower() != 'true'
        resumable_ok = q.get('enableresumable', 'true').lower() != 'false'
        out = []
        for sid in [i for i in lib.tv_order if lib.items[i]['Type'] == 'Series']:
            if only and sid != only:
                continue
            eps = lib.episodes_of(sid)
            played = [e for e in eps if lib.ud(e).get('Played')]
            if not played:
                if not (first_ok and eps):
                    continue
                cand, when = eps[0], ''
            else:
                last = max(played, key=lambda e: lib.ud(e).get('LastPlayedDate') or '')
                when = lib.ud(last).get('LastPlayedDate') or ''
                nxt = [e for e in eps[eps.index(last) + 1:] if not lib.ud(e).get('Played')]
                if not nxt:
                    continue
                cand = nxt[0]
            u = lib.ud(cand)
            if u.get('PlaybackPositionTicks') and not resumable_ok:
                continue
            out.append((cand, max(when, u.get('LastPlayedDate') or '')))
        out.sort(key=lambda t: t[1], reverse=True)
        limit = int(q['limit']) if q.get('limit', '').isdigit() else None
        ids = [e for e, _ in out][:limit] if limit else [e for e, _ in out]
        self._list(ids)

    def latest(self):
        lib = self.lib
        ids = sorted(lib.order, key=lambda i: lib.items[i].get('DateCreated', ''), reverse=True)
        limit = int(self.q['limit']) if self.q.get('limit', '').isdigit() else 20
        self.json([lib.dto(i, self.fields(), self.want_userdata()) for i in ids[:limit]])

    def favorite(self, iid):
        lib = self.lib
        if iid not in lib.items:
            return self.not_found()
        if self.command not in ('POST', 'DELETE'):
            return self.not_found(True)
        self.drain()
        self.json(lib.set_ud(iid, IsFavorite=self.command == 'POST'))

    def played(self, iid):
        lib = self.lib
        if iid not in lib.items:
            return self.not_found()
        self.drain()
        tok, user = self.me()
        it = lib.items[iid]
        if it.get('Type') in ('Series', 'Season') and self.command in ('POST', 'DELETE'):
            # como o Jellyfin: marcar a série (ou a temporada) marca todos os episódios dela
            eps = lib.episodes_of(it['SeriesId'], iid) if it['Type'] == 'Season' else lib.episodes_of(iid)
            for e in eps:
                if self.command == 'POST':
                    lib.set_ud(e, Played=True, PlayCount=(lib.ud(e).get('PlayCount') or 0) + 1,
                               PlaybackPositionTicks=0, LastPlayedDate=now_iso())
                else:
                    lib.set_ud(e, Played=False, PlaybackPositionTicks=0)
            return self.json(lib.ud(iid))
        if self.command == 'POST':
            u = lib.ud(iid)
            self.casa.hist(user, 'visto', iid, None, self.device_name(tok))
            return self.json(lib.set_ud(iid, Played=True, PlayCount=(u.get('PlayCount') or 0) + 1,
                                        PlaybackPositionTicks=0, LastPlayedDate=now_iso()))
        if self.command == 'DELETE':
            self.casa.hist(user, 'naoVisto', iid, None, self.device_name(tok))
            return self.json(lib.set_ud(iid, Played=False, PlaybackPositionTicks=0))
        self.not_found(True)

    def userdata(self, iid):
        lib = self.lib
        if iid not in lib.items:
            return self.not_found()
        if self.command == 'POST':
            b = self.body_json()
            allowed = {k: b[k] for k in ('PlaybackPositionTicks', 'PlayCount', 'IsFavorite', 'Played', 'LastPlayedDate') if k in b}
            return self.json(lib.set_ud(iid, **allowed))
        self.json(lib.ud(iid))

    def report(self, kind):
        lib = self.lib
        b = self.body_json()
        iid = b.get('ItemId')
        tok, user = self.me()
        if iid in lib.items:
            # historico (spec/recursos.md 1): inicio e fim; o progresso de 10 s nao entra
            ev = {'playing': 'inicio', 'stopped': 'fim'}.get(kind)
            pt = b.get('PositionTicks')
            if ev:
                self.casa.hist(user, ev, iid, int(pt) / TICKS if isinstance(pt, (int, float)) else None, self.device_name(tok))
            self.sp.set_now_playing(tok, user, iid, pt if isinstance(pt, (int, float)) else 0, b.get('IsPaused'), kind == 'stopped')
        if iid in lib.items and b.get('PositionTicks') is not None:
            pos = int(b['PositionTicks'])
            rt = lib.items[iid].get('RunTimeTicks') or 0
            if kind == 'stopped' and rt and pos >= rt * 0.9:
                u = lib.ud(iid)
                lib.set_ud(iid, Played=True, PlayCount=(u.get('PlayCount') or 0) + 1, PlaybackPositionTicks=0, LastPlayedDate=now_iso())
            else:
                lib.set_ud(iid, PlaybackPositionTicks=max(0, pos), LastPlayedDate=now_iso())
            print(f"           sessao {kind}: {lib.items[iid]['Name']} @ {pos / TICKS:.1f}s "
                  f"(audio {b.get('AudioStreamIndex')}, legenda {b.get('SubtitleStreamIndex')}, {b.get('PlayMethod')})", flush=True)
        self.empty()

    def playback_info(self, iid):
        lib = self.lib
        if iid not in lib.items:
            return self.not_found()
        self.drain()
        ms = copy.deepcopy(lib.items[iid]['MediaSources'][0])
        psid = uuid.uuid4().hex
        if ms.get('Container') not in ('mp4', 'm4v', 'mov'):
            ms['SupportsDirectPlay'] = False
            ms['TranscodingUrl'] = (f"/videos/{iid}/master.m3u8?DeviceId={self.q.get('deviceid', '')}&MediaSourceId={ms['Id']}"
                                    f"&PlaySessionId={psid}&api_key={self.token()}&VideoCodec=h264&AudioCodec=aac&SegmentContainer=ts")
            ms['TranscodingSubProtocol'] = 'hls'
            ms['TranscodingContainer'] = 'ts'
        self.json({'MediaSources': [ms], 'PlaySessionId': psid})

    def hls_master(self, iid):
        lib = self.lib
        streams = lib.items[iid]['MediaSources'][0]['MediaStreams']
        idx = self.q.get('audiostreamindex')
        lang = 'por'
        if idx not in (None, ''):
            s = next((s for s in streams if str(s.get('Index')) == str(idx) and s['Type'] == 'Audio'), None)
            if s and s.get('Language') in ('eng', 'en'):
                lang = 'eng'
        tok = self.token()
        body = ('#EXTM3U\n'
                '#EXT-X-STREAM-INF:BANDWIDTH=900000,AVERAGE-BANDWIDTH=600000,RESOLUTION=1280x720,FRAME-RATE=24.000,'
                'CODECS="avc1.640028,mp4a.40.2"\n'
                f'hls/{lang}/index.m3u8?ApiKey={tok}\n')
        self.send(200, body, 'application/vnd.apple.mpegurl', {'Cache-Control': 'no-cache'})

    def hls_file(self, lang, name):
        if not re.fullmatch(r'(index\.m3u8|seg\d{3}\.ts)', name):
            return self.not_found()
        path = os.path.join(VID, 'hls', lang, name)
        if name.endswith('.m3u8'):
            tok = self.token()
            try:
                with open(path, encoding='utf-8') as fh:
                    lines = fh.read().splitlines()
            except OSError:
                return self.not_found()
            out = [f'{l}?ApiKey={tok}' if l.endswith('.ts') else l for l in lines]
            return self.send(200, '\n'.join(out) + '\n', 'application/vnd.apple.mpegurl', {'Cache-Control': 'no-cache'})
        self.send_file(path, 'video/mp2t', 'public, max-age=3600')

    def image(self, iid, type_, index):
        lib = self.lib
        t = type_.capitalize() if type_.lower() != 'backdrop' else 'Backdrop'
        t = {'Primary': 'Primary', 'Backdrop': 'Backdrop', 'Thumb': 'Thumb', 'Logo': 'Logo'}.get(t)
        q = self.q
        cache = 'public, max-age=31536000' if q.get('tag') else 'no-cache'
        if iid in lib.people:
            if t != 'Primary' or not lib.people[iid].get('PrimaryImageTag'):
                return self.not_found()
            return self.send_file(os.path.join(IMG, f'person_{iid}.jpg'), 'image/jpeg', cache, ranges=False)
        if iid in getattr(lib, 'img_alias', {}):   # série de teste: imagens emprestadas de filmes
            src, tmap = lib.img_alias[iid]
            if t == 'Logo' or (t == 'Backdrop' and lib.items[iid].get('Type') != 'Series') \
                    or (t == 'Primary' and lib.items[iid].get('Type') == 'Season'):
                return self.not_found()
            iid, t = src, tmap.get(t, t)
        if iid not in lib.items or not t or index not in ('0', ''):
            return self.not_found()
        want = 0
        for k in ('maxwidth', 'width', 'fillwidth'):
            if q.get(k, '').isdigit():
                want = max(want, int(q[k]))
        for k in ('maxheight', 'height', 'fillheight'):
            if q.get(k, '').isdigit():
                want = max(want, int(int(q[k]) / ASPECT[t]))
        variants = IMAGE_VARIANTS[t]
        pick = next((v for v in variants if v[0] >= want), variants[-1]) if want else variants[-1]
        path = os.path.join(IMG, f'{iid}_{t}_{pick[0]}.{pick[1]}')
        self.send_file(path, 'image/png' if pick[1] == 'png' else 'image/jpeg', cache, ranges=False)

    def subtitle(self, seg):
        # /Videos/{id}/{msid}/Subtitles/{index}[/{startTicks}]/Stream.{fmt}
        lib = self.lib
        iid = seg[1]
        lseg = [s.lower() for s in seg]
        try:
            k = lseg.index('subtitles')
            idx = int(seg[k + 1])
        except (ValueError, IndexError):
            return self.not_found()
        if iid not in lib.items or not lseg[-1].startswith('stream.'):
            return self.not_found()
        fmt = lseg[-1].split('.', 1)[1]
        s = next((s for s in lib.items[iid]['MediaSources'][0]['MediaStreams'] if s['Index'] == idx and s['Type'] == 'Subtitle'), None)
        if not s or fmt != 'vtt':
            return self.not_found(unhandled=bool(s))
        path = os.path.join(VID, 'forced.vtt' if s.get('IsForced') else 'test.vtt')
        self.send_file(path, 'text/vtt; charset=utf-8', 'no-cache', ranges=False)


def main():
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
        sys.stderr.reconfigure(encoding='utf-8', errors='replace')
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--host', default='127.0.0.1', help='endereco: 127.0.0.1 (padrao), 0.0.0.0 (rede local) ou :: (IPv4+IPv6)')
    ap.add_argument('--port', type=int, default=8099)
    ap.add_argument('--web-root', default=DEFAULT_WEB, help='pasta do app web servido em / (padrao: referencia-web)')
    ap.add_argument('--library', default=os.path.join(FIX, 'library.json'))
    ap.add_argument('--all-fields', action='store_true', help='listas devolvem todos os campos, ignorando Fields=')
    ap.add_argument('--quiet-static', action='store_true', help='nao loga os arquivos do app web')
    ap.add_argument('--strict-auth', action='store_true',
                    help='como o Jellyfin 12.4 sem autorizacao antiga: no /jf so Authorization Token="..." e ?ApiKey=, '
                         'e so tokens emitidos pelo login (ou o fixo)')
    a = ap.parse_args()

    Handler.lib = Library(a.library)
    Handler.accounts = Accounts(Handler.lib)
    Handler.casa = Casa(Handler.lib, Handler.accounts)
    Handler.sp = SyncPlay(Handler.lib, Handler.accounts)
    Handler.sp.start()
    Handler.web_root = os.path.abspath(a.web_root)
    Handler.all_fields = a.all_fields
    Handler.quiet_static = a.quiet_static
    Handler.strict_auth = a.strict_auth
    srv_cls = ThreadingHTTPServer
    if ':' in a.host:  # IPv6; '::' atende IPv4 e IPv6 (evita o atraso de 2 s do "localhost" no Windows)
        class DualStack(ThreadingHTTPServer):
            address_family = socket.AF_INET6

            def server_bind(self):
                try:
                    self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
                except OSError:
                    pass
                super().server_bind()
        srv_cls = DualStack
    srv = srv_cls((a.host, a.port), Handler)
    srv.daemon_threads = True
    shown = '127.0.0.1' if a.host in ('0.0.0.0', '127.0.0.1', '::') else a.host
    print(f'mockjf: {len(Handler.lib.items)} filmes | app web: http://{shown}:{a.port}/ | API: http://{shown}:{a.port}/jf', flush=True)
    print(f'        usuario/senha: qualquer (senha "errada" -> 401) | token fixo: {TOKEN} | userId: {Handler.lib.user_id}', flush=True)
    print(f'        SyncPlay: WebSocket em ws://{shown}:{a.port}/jf/socket?ApiKey=<token> | API da casa: /api/estado'
          + (' | --strict-auth' if a.strict_auth else ''), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()


if __name__ == '__main__':
    main()
