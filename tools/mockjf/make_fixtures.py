#!/usr/bin/env python3
"""Gera as fixtures do mock do Jellyfin (tools/mockjf/fixtures/).

Saidas:
  fixtures/library.json          filmes, pessoas e estado inicial do usuario
  fixtures/images/*.jpg|png      poster, backdrop, thumb, logo e fotos de elenco
  fixtures/video/test.mp4        video de teste (60 s, 1280x720, H.264, 2 faixas AAC)
  fixtures/video/test.vtt        legenda completa
  fixtures/video/forced.vtt      legenda "forcada" (so falas estrangeiras)
  fixtures/video/hls/{por,eng}/  HLS (TS) com cada faixa de audio, para o modo Transcode

Requer Pillow (imagens) e ffmpeg no PATH (video). Rode no Windows:
  python tools/mockjf/make_fixtures.py            # tudo
  python tools/mockjf/make_fixtures.py --no-video # so dados e imagens

Os ids dos filmes vem de tools/screenshots/ids.json (compartilhado com o CI).
"""
import argparse
import hashlib
import json
import math
import os
import random
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
OUT = os.path.join(HERE, 'fixtures')
IMG = os.path.join(OUT, 'images')
VID = os.path.join(OUT, 'video')
IDS_PATH = os.path.join(ROOT, 'tools', 'screenshots', 'ids.json')

SERVER_ID = 'c0ffee00c0ffee00c0ffee00c0ffee00'
USER_ID = '0a7ac1e0000040008000000000000001'
TICKS = 10_000_000


def hx(s):
    return hashlib.md5(s.encode('utf-8')).hexdigest()


def minutes(m):
    return int(m * 60 * TICKS)


# ---------------------------------------------------------------- pessoas
PEOPLE = {}  # nome -> id


def person(name, type_, role=''):
    pid = hx('person:' + name)
    PEOPLE[name] = pid
    return {'Name': name, 'Id': pid, 'Role': role, 'Type': type_}


def hp_cast(n):
    cast = [
        person('Lucas Andrade', 'Actor', 'Harry Potter'),
        person('Bianca Torres', 'Actor', 'Hermione Granger'),
        person('Rafael Cunha', 'Actor', 'Rony Weasley'),
    ]
    if n <= 6:
        cast.append(person('Henrique Valente', 'Actor', 'Alvo Dumbledore'))
    cast.append(person('Sérgio Lemos', 'Actor', 'Severo Snape'))
    cast.append(person('Marta Figueira', 'Actor', 'Minerva McGonagall'))
    cast.append(person('Caio Mendes', 'Actor', 'Rúbeo Hagrid'))
    if n >= 4:
        cast.append(person('Diego Sarmento', 'Actor', 'Lorde Voldemort'))
    if n == 3:
        cast.append(person('Vitor Albano', 'Actor', 'Sirius Black'))
    director = {1: 'Clara Monteiro', 2: 'Clara Monteiro', 3: 'Alonso Ferraz', 4: 'Miguel Arantes'}.get(n, 'Paulo Vidal')
    return cast + [person(director, 'Director'), person('Teresa Quintana', 'Writer'), person('Nelson Barros', 'Producer')]


# ---------------------------------------------------------------- filmes
# Paletas por franquia (poster: fundo, forma, texto)
PAL = {
    'hp': [('#2b0f3a', '#e0b84a', '#fff4d6'), ('#0e2a3a', '#4fb3a3', '#f2fff9'), ('#3a0d12', '#e3a13c', '#fff1dc'),
           ('#13203f', '#c8473b', '#fff0e8'), ('#0f2d1c', '#9bd36b', '#f4ffe9'), ('#26163d', '#8f7bd6', '#f5f0ff'),
           ('#1c1c1c', '#c9c2b0', '#ffffff'), ('#2a0b05', '#ff7a2f', '#fff3ea')],
    'jv': [('#3a1a05', '#f2a516', '#fff6e1'), ('#140a0a', '#d8261c', '#ffeaea')],
    'ar': [('#1a0b2e', '#ff2e63', '#ffffff'), ('#06141f', '#20c7ff', '#ffffff')],
    'de': [('#05121f', '#f5d76e', '#ffffff')],
    'll': [('#1a1446', '#ffcf3f', '#ffffff')],
    'in': [('#2b1a12', '#e06b2c', '#fff2e6')],
}

AUDIO_PT_51 = 'ac3'


def media_streams(kind):
    """Faixas como o Jellyfin descreve. kind: 'pt' (padrao), 'azkaban', 'incendios'."""
    v = {'Index': 0, 'Type': 'Video', 'Codec': 'h264', 'Profile': 'High', 'Level': 41, 'Width': 1920, 'Height': 1080,
         'AspectRatio': '16:9', 'BitRate': 6_000_000, 'RealFrameRate': 23.976, 'AverageFrameRate': 23.976,
         'VideoRange': 'SDR', 'VideoRangeType': 'SDR', 'PixelFormat': 'yuv420p', 'IsDefault': True, 'IsForced': False,
         'IsExternal': False, 'IsInterlaced': False, 'IsAVC': True, 'IsTextSubtitleStream': False,
         'SupportsExternalStream': False, 'DisplayTitle': '1080p H264 SDR', 'TimeBase': '1/24000'}

    def audio(i, lang, codec, ch, default, title=None):
        lname = {'por': 'Português', 'eng': 'English', 'fre': 'Français'}[lang]
        cname = {'aac': 'AAC', 'ac3': 'Dolby Digital', 'eac3': 'Dolby Digital+'}[codec]
        layout = 'stereo' if ch == 2 else '5.1'
        disp = f"{lname} - {cname} - {'Stereo' if ch == 2 else '5.1'}" + (' - Padrão' if default else '')
        d = {'Index': i, 'Type': 'Audio', 'Codec': codec, 'Language': lang, 'Channels': ch, 'ChannelLayout': layout,
             'SampleRate': 48000, 'BitRate': 192000 if ch == 2 else 448000, 'IsDefault': default, 'IsForced': False,
             'IsExternal': False, 'IsInterlaced': False, 'IsTextSubtitleStream': False, 'SupportsExternalStream': False,
             'DisplayTitle': disp, 'TimeBase': '1/48000'}
        if title:
            d['Title'] = title
        return d

    def sub(i, lang, forced, default=False):
        d = {'Index': i, 'Type': 'Subtitle', 'Codec': 'subrip', 'Language': lang, 'IsDefault': default,
             'IsForced': forced, 'IsHearingImpaired': False, 'IsExternal': False, 'IsInterlaced': False,
             'IsTextSubtitleStream': True, 'SupportsExternalStream': True, 'DeliveryMethod': 'External',
             'DisplayTitle': ('Português Forçada - SUBRIP' if forced else 'Português - SUBRIP'),
             'LocalizedForced': 'Forçada', 'LocalizedDefault': 'Padrão', 'TimeBase': '1/1000'}
        if forced:
            d['Title'] = 'Forçada'
        return d

    if kind == 'azkaban':
        return [v, audio(1, 'por', 'aac', 2, True, 'Português'), audio(2, 'eng', 'ac3', 6, False, 'English'),
                sub(3, 'por', False), sub(4, 'por', True)]
    if kind == 'incendios':
        return [v, audio(1, 'fre', 'aac', 2, True, 'Français'), sub(2, 'por', False)]
    return [v, audio(1, 'por', 'aac', 2, True), audio(2, 'por', AUDIO_PT_51, 6, False)]


MOVIES = [
    # key, Name, OriginalTitle, year, premiere, runtime min, rating, community, genres, franchise palette idx,
    # DateCreated, overview, tagline, studio, cast builder, streams kind, container
    dict(key='pedra', name='Harry Potter e a Pedra Filosofal', orig="Harry Potter and the Philosopher's Stone", year=2001,
         premiere='2001-11-16', mins=152, rating='L', score=7.6, genres=['Aventura', 'Fantasia', 'Família'], pal=('hp', 0),
         created='2026-09-13T21:04:11', studio='Warner Bros. Pictures', cast=lambda: hp_cast(1),
         overview='No aniversário de onze anos, um menino criado pelos tios descobre que é bruxo e é convidado a estudar em uma escola de magia, onde faz amigos inseparáveis e encontra pistas de um objeto muito cobiçado.',
         tagline='Uma carta muda tudo.'),
    dict(key='camara', name='Harry Potter e a Câmara Secreta', orig='Harry Potter and the Chamber of Secrets', year=2002,
         premiere='2002-11-15', mins=161, rating='BR-10', score=7.4, genres=['Aventura', 'Fantasia', 'Família'], pal=('hp', 1),
         created='2026-09-14T20:41:52', studio='Warner Bros. Pictures', cast=lambda: hp_cast(2),
         overview='No segundo ano na escola de magia, Harry ouve vozes misteriosas enquanto alunos aparecem petrificados pelos corredores. Com os amigos, ele investiga uma antiga lenda sobre uma câmara escondida.',
         tagline='Os corredores escondem um segredo.'),
    dict(key='azkaban', name='Harry Potter e o Prisioneiro de Azkaban', orig='Harry Potter and the Prisoner of Azkaban', year=2004,
         premiere='2004-06-04', mins=142, rating='10', score=8.0, genres=['Aventura', 'Fantasia'], pal=('hp', 2),
         created='2026-09-15T22:10:03', studio='Warner Bros. Pictures', cast=lambda: hp_cast(3), streams='azkaban',
         overview='Um perigoso prisioneiro foge da prisão dos bruxos e todos acreditam que ele está atrás de Harry. Enquanto guardas sombrios cercam a escola, o terceiro ano revela segredos sobre o passado da família Potter.',
         tagline='O passado não fica para trás.'),
    dict(key='calice', name='Harry Potter e o Cálice de Fogo', orig='Harry Potter and the Goblet of Fire', year=2005,
         premiere='2005-11-18', mins=157, rating='12', score=7.8, genres=['Aventura', 'Fantasia'], pal=('hp', 3),
         created='2026-09-16T19:55:40', studio='Warner Bros. Pictures', cast=lambda: hp_cast(4),
         overview='Harry é escolhido de forma inesperada para disputar um torneio entre escolas de magia, cheio de provas perigosas. A competição esconde uma armadilha maior do que qualquer desafio.',
         tagline='Quatro campeões, um troféu.'),
    dict(key='ordem', name='Harry Potter e a Ordem da Fênix', orig='Harry Potter and the Order of the Phoenix', year=2007,
         premiere='2007-07-11', mins=138, rating='BR-12', score=7.5, genres=['Aventura', 'Fantasia', 'Mistério'], pal=('hp', 4),
         created='2026-09-17T21:30:18', studio='Warner Bros. Pictures', cast=lambda: hp_cast(5),
         overview='Desacreditado por quase todos, Harry reúne colegas para treinar em segredo enquanto uma nova professora impõe regras cada vez mais rígidas na escola.',
         tagline='A resistência começa na sala de aula.'),
    dict(key='enigma', name='Harry Potter e o Enigma do Príncipe', orig='Harry Potter and the Half-Blood Prince', year=2009,
         premiere='2009-07-15', mins=153, rating='12', score=7.6, genres=['Aventura', 'Fantasia', 'Mistério'], pal=('hp', 5),
         created='2026-09-18T20:12:47', studio='Warner Bros. Pictures', cast=lambda: hp_cast(6),
         overview='Com a ameaça crescendo dentro e fora da escola, Harry encontra um velho livro de poções cheio de anotações e ajuda o diretor a desvendar memórias sobre o passado do inimigo.',
         tagline='Memórias guardam a resposta.'),
    dict(key='reliquias1', name='Harry Potter e as Relíquias da Morte - Parte 1', orig='Harry Potter and the Deathly Hallows: Part 1',
         year=2010, premiere='2010-11-19', mins=146, rating='12', score=7.7, genres=['Aventura', 'Fantasia'], pal=('hp', 6),
         created='2026-09-19T22:48:09', studio='Warner Bros. Pictures', cast=lambda: hp_cast(7),
         overview='Longe da escola, Harry, Rony e Hermione partem em uma jornada perigosa para encontrar e destruir os objetos que guardam o segredo da força do inimigo.',
         tagline='A busca começa longe de casa.'),
    dict(key='reliquias2', name='Harry Potter e as Relíquias da Morte - Parte 2', orig='Harry Potter and the Deathly Hallows: Part 2',
         year=2011, premiere='2011-07-15', mins=130, rating='BR-12', score=8.1, genres=['Aventura', 'Fantasia', 'Ação'], pal=('hp', 7),
         created='2026-09-20T21:02:33', studio='Warner Bros. Pictures', cast=lambda: hp_cast(8),
         overview='A busca chega ao fim e a batalha decisiva acontece nos corredores que Harry chamou de lar por sete anos.',
         tagline='O fim da jornada.'),
    dict(key='cantiga', name='Jogos Vorazes: A Cantiga dos Pássaros e das Serpentes', orig='The Hunger Games: The Ballad of Songbirds & Snakes',
         year=2023, premiere='2023-11-17', mins=157, rating='BR-14', score=7.1, genres=['Ação', 'Aventura', 'Drama'], pal=('jv', 0),
         created='2026-11-12T20:20:20', studio='Lionsgate',
         cast=lambda: [person('Gabriel Moura', 'Actor', 'Coriolano Snow'), person('Lívia Campos', 'Actor', 'Lucy Gray Baird'),
                       person('Helena Duarte', 'Actor', 'Dra. Volumnia Gaul'), person('Rodrigo Sales', 'Actor', 'Sejanus Plinth'),
                       person('Fernando Leal', 'Director'), person('Beatriz Moraes', 'Writer')],
         overview='Décadas antes de chegar ao poder em Panem, o jovem Coriolano Snow é designado mentor de uma tributo do Distrito 12 na décima edição dos Jogos Vorazes.',
         tagline='Toda canção tem um preço.'),
    dict(key='esperanca', name='Jogos Vorazes: A Esperança - O Final', orig='The Hunger Games: Mockingjay - Part 2',
         year=2015, premiere='2015-11-20', mins=137, rating='16', score=6.9, genres=['Ação', 'Aventura', 'Ficção científica'], pal=('jv', 1),
         created='2026-10-14T21:45:00', studio='Lionsgate',
         cast=lambda: [person('Júlia Prado', 'Actor', 'Katniss Everdeen'), person('Pedro Salles', 'Actor', 'Peeta Mellark'),
                       person('Tomás Ribeiro', 'Actor', 'Gale Hawthorne'), person('Augusto Lins', 'Actor', 'Presidente Snow'),
                       person('Fernando Leal', 'Director'), person('Beatriz Moraes', 'Writer')],
         overview='Katniss lidera uma missão até a Capital para enfrentar o presidente Snow, enquanto a guerra entre os distritos chega ao momento decisivo.',
         tagline='A última batalha pela liberdade.'),
    dict(key='aranhaverso', name='Homem-Aranha: No Aranhaverso', orig='Spider-Man: Into the Spider-Verse',
         year=2018, premiere='2018-12-14', mins=117, rating='10', score=8.4, genres=['Animação', 'Ação', 'Aventura'], pal=('ar', 0),
         created='2026-10-03T19:10:45', studio='Sony Pictures Animation',
         cast=lambda: [person('Mateus Oliveira', 'Actor', 'Miles Morales (voz)'), person('Sofia Albuquerque', 'Actor', 'Gwen Stacy (voz)'),
                       person('Ricardo Nunes', 'Actor', 'Peter B. Parker (voz)'), person('Ana Beatriz Reis', 'Actor', 'Rio Morales (voz)'),
                       person('Leonardo Pires', 'Director'), person('Camila Freitas', 'Director'), person('Eduardo Prates', 'Writer')],
         overview='Miles Morales ganha poderes depois de uma picada e descobre que outras versões do Homem-Aranha, vindas de realidades diferentes, foram parar em sua cidade.',
         tagline='Mais de um herói, a mesma teia.'),
    dict(key='atraves', name='Homem-Aranha: Através do Aranhaverso', orig='Spider-Man: Across the Spider-Verse',
         year=2023, premiere='2023-06-02', mins=140, rating='L', score=8.3, genres=['Animação', 'Ação', 'Aventura', 'Ficção científica'], pal=('ar', 1),
         created='2026-11-20T22:05:31', studio='Sony Pictures Animation',
         cast=lambda: [person('Mateus Oliveira', 'Actor', 'Miles Morales (voz)'), person('Sofia Albuquerque', 'Actor', 'Gwen Stacy (voz)'),
                       person('Bruno Castilho', 'Actor', "Miguel O'Hara (voz)"), person('Ricardo Nunes', 'Actor', 'Peter B. Parker (voz)'),
                       person('Leonardo Pires', 'Director'), person('Eduardo Prates', 'Writer')],
         overview='Miles reencontra Gwen e embarca em uma viagem pelo multiverso, onde uma sociedade de Aranhas tem regras rígidas sobre o destino de cada herói.',
         tagline='Cada universo, uma escolha.'),
    dict(key='devoradores', name='Devoradores de Estrelas', orig='Project Hail Mary',
         year=2026, premiere='2026-03-20', mins=156, rating='12', score=8.0, genres=['Ficção científica', 'Aventura', 'Drama'], pal=('de', 0),
         created='2026-11-28T23:12:09', studio='Amazon MGM Studios', container='mkv',
         cast=lambda: [person('André Siqueira', 'Actor', 'Ryland Grace'), person('Natália Borges', 'Actor', 'Eva Stratt'),
                       person('Vicente Aguiar', 'Director'), person('Eduardo Prates', 'Writer')],
         overview='Um professor de ciências acorda sozinho em uma nave distante, sem memória, e percebe que precisa salvar a Terra de algo que está apagando o Sol.',
         tagline='Uma missão sem volta.'),
    dict(key='lalaland', name='La La Land: Cantando Estações', orig='La La Land',
         year=2016, premiere='2016-12-09', mins=128, rating='L', score=7.9, genres=['Romance', 'Drama', 'Música'], pal=('ll', 0),
         created='2026-10-25T20:33:14', studio='Summit Entertainment',
         cast=lambda: [person('Carolina Matos', 'Actor', 'Mia'), person('Felipe Barreto', 'Actor', 'Sebastian'),
                       person('Renato Dias', 'Actor', 'Keith'), person('Igor Paiva', 'Director'), person('Igor Paiva', 'Writer'),
                       person('Lia Romano', 'Composer')],
         overview='Em Los Angeles, uma aspirante a atriz e um pianista de jazz se apaixonam enquanto tentam realizar seus sonhos, entre números musicais e escolhas difíceis.',
         tagline='Sonhos têm trilha sonora.'),
    dict(key='incendios', name='Incêndios', orig='Incendies',
         year=2010, premiere='2010-09-17', mins=131, rating='18', score=8.3, genres=['Drama', 'Mistério'], pal=('in', 0),
         created='2026-11-02T21:21:21', studio='micro_scope', streams='incendios',
         cast=lambda: [person('Laura Bastos', 'Actor', 'Nawal Marwan'), person('Simone Couto', 'Actor', 'Jeanne Marwan'),
                       person('Marcelo Teles', 'Actor', 'Simon Marwan'), person('Jorge Pacheco', 'Actor', 'Notário Lebel'),
                       person('Denise Valadares', 'Director'), person('Denise Valadares', 'Writer')],
         overview='Após a morte da mãe, dois irmãos gêmeos viajam ao Oriente Médio para cumprir o último pedido dela e descobrem uma história familiar marcada pela guerra.',
         tagline='Algumas verdades atravessam gerações.'),
]

# estado inicial do usuario
USERDATA = {
    'azkaban': dict(PlaybackPositionTicks=minutes(48.5), LastPlayedDate='2026-12-01T22:14:05.0000000Z'),
    'lalaland': dict(PlaybackPositionTicks=minutes(71.2), LastPlayedDate='2026-11-30T23:02:41.0000000Z'),
    'atraves': dict(PlaybackPositionTicks=minutes(25.0), LastPlayedDate='2026-11-29T21:40:12.0000000Z'),
    'camara': dict(Played=True, PlayCount=1, LastPlayedDate='2026-10-02T22:30:00.0000000Z'),
    'calice': dict(Played=True, PlayCount=2, LastPlayedDate='2026-10-20T21:10:00.0000000Z'),
    'esperanca': dict(Played=True, PlayCount=1, LastPlayedDate='2026-11-05T22:55:00.0000000Z'),
}
FAVORITES = {'pedra', 'devoradores', 'incendios', 'aranhaverso'}


# ---------------------------------------------------------------- arte
FONT_DIRS = [os.environ.get('WINDIR', 'C:\\Windows') + '\\Fonts', '/System/Library/Fonts/Supplemental', '/usr/share/fonts/truetype/msttcorefonts']


def font(names, size):
    for d in FONT_DIRS:
        for n in names:
            p = os.path.join(d, n)
            if os.path.exists(p):
                return ImageFont.truetype(p, size)
    return ImageFont.load_default(size=size)


HEAVY = ['ariblk.ttf', 'Arial Black.ttf', 'impact.ttf']
CONDENSED = ['impact.ttf', 'Impact.ttf', 'ariblk.ttf']


def rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def wrap(draw, text, fnt, max_w):
    """Quebra por largura; " - " sempre forca uma linha nova (como o bigType do app)."""
    lines = []
    for part in text.split(' - '):
        cur = ''
        for w in part.split():
            trial = (cur + ' ' + w).strip()
            if draw.textlength(trial, font=fnt) <= max_w or not cur:
                cur = trial
            else:
                lines.append(cur)
                cur = w
        if cur:
            lines.append(cur)
    return lines


def fit_title(draw, text, font_names, max_w, max_h, start, min_size=18, spacing=0.06):
    size = start
    while size >= min_size:
        f = font(font_names, size)
        lines = wrap(draw, text, f, max_w)
        widest = max(draw.textlength(l, font=f) for l in lines)
        lh = f.getbbox('ÁÇgy')[3] - f.getbbox('ÁÇgy')[1]
        total = len(lines) * lh + (len(lines) - 1) * int(size * spacing)
        if widest <= max_w and total <= max_h:
            return f, lines, lh
        size -= 4
    f = font(font_names, min_size)
    return f, wrap(draw, text, f, max_w), f.getbbox('ÁÇgy')[3]


def poster_title(m):
    # Franquia em cima pequena, titulo grande (como em cartazes)
    name = m['name']
    if ': ' in name:
        kick, body = name.split(': ', 1)
    elif name.startswith('Harry Potter e '):
        art = name.split()[3]  # a, o, as
        kick, body = f'Harry Potter e {art}', name.split(' ', 4)[4]
    else:
        kick, body = '', name
    return kick, body


def make_poster(m, w=600, h=900):
    rnd = random.Random('poster:' + m['key'])
    bg, accent, ink = (rgb(c) for c in PAL[m['pal'][0]][m['pal'][1]])
    im = Image.new('RGB', (w, h), bg)
    d = ImageDraw.Draw(im)
    # faixas e formas chapadas
    for i in range(3):
        col = mix(bg, accent, 0.25 + 0.2 * i)
        cx, cy, r = rnd.randint(-100, w + 100), rnd.randint(int(h * 0.1), int(h * 0.7)), rnd.randint(140, 360)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
    d.polygon([(0, h * 0.62), (w, h * 0.48), (w, h), (0, h)], fill=mix(bg, (0, 0, 0), 0.35))
    sun_r = rnd.randint(70, 120)
    sx, sy = rnd.randint(sun_r + 30, w - sun_r - 30), rnd.randint(110, 330)
    d.ellipse([sx - sun_r, sy - sun_r, sx + sun_r, sy + sun_r], fill=accent)
    for i in range(6):
        y = int(h * 0.55) + i * 22
        d.line([(0, y + rnd.randint(-8, 8)), (w, y - 40 + rnd.randint(-8, 8))], fill=mix(accent, bg, 0.6), width=3)
    # titulo
    kick, body = poster_title(m)
    pad = 38
    f, lines, lh = fit_title(d, body.upper(), HEAVY, w - 2 * pad, int(h * 0.36), 96)
    gap = int(lh * 0.12)
    block = len(lines) * lh + (len(lines) - 1) * gap
    y = h - pad - 34 - block
    if kick:
        kf = font(HEAVY, 30)
        d.text((pad, y - 46), kick.upper(), font=kf, fill=accent)
    for line in lines:
        bbox = f.getbbox(line)
        d.text((pad + 3, y - bbox[1] + 3), line, font=f, fill=mix(bg, (0, 0, 0), 0.6))
        d.text((pad, y - bbox[1]), line, font=f, fill=ink)
        y += lh + gap
    sf = font(HEAVY, 22)
    d.text((pad, h - pad - 22), str(m['year']), font=sf, fill=mix(ink, bg, 0.35))
    return im


def make_scene(m, w, h, variant):
    """Cena em degrade, sem texto (backdrop/thumb)."""
    rnd = random.Random(f'{variant}:' + m['key'])
    bg, accent, ink = (rgb(c) for c in PAL[m['pal'][0]][m['pal'][1]])
    top = mix(bg, (0, 0, 0), 0.25)
    bottom = mix(bg, accent, 0.55 if variant == 'backdrop' else 0.75)
    grad = Image.new('RGB', (1, 256))
    for y in range(256):
        grad.putpixel((0, y), mix(top, bottom, (y / 255) ** 1.6))
    im = grad.resize((w, h), Image.BILINEAR)
    d = ImageDraw.Draw(im)
    s = w / 1280
    # estrelas
    for _ in range(int(60 * s * s) + 20):
        x, y = rnd.randint(0, w), rnd.randint(0, int(h * 0.5))
        r = rnd.choice([1, 1, 2]) * max(1, int(s))
        d.ellipse([x - r, y - r, x + r, y + r], fill=mix(ink, top, rnd.random() * 0.6))
    # sol/lua com halo
    sr = int(rnd.randint(60, 110) * s)
    sx, sy = rnd.randint(int(w * 0.55), int(w * 0.85)), rnd.randint(int(h * 0.18), int(h * 0.42))
    halo = Image.new('L', (w, h), 0)
    ImageDraw.Draw(halo).ellipse([sx - sr * 2.4, sy - sr * 2.4, sx + sr * 2.4, sy + sr * 2.4], fill=110)
    halo = halo.filter(ImageFilter.GaussianBlur(int(40 * s) + 1))
    im.paste(Image.new('RGB', (w, h), accent), (0, 0), halo)
    d = ImageDraw.Draw(im)
    d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=mix(accent, (255, 255, 255), 0.35))
    # camadas de montanhas
    for layer in range(4):
        t = layer / 3
        col = mix(mix(bg, accent, 0.35), (8, 6, 8), 0.35 + 0.55 * t)
        base = h * (0.55 + 0.12 * layer)
        pts = [(0, h)]
        x = 0
        while x <= w:
            pts.append((x, base - rnd.randint(0, int(h * (0.22 - 0.04 * layer)))))
            x += int(rnd.randint(70, 180) * s)
        pts += [(w, base), (w, h)]
        d.polygon(pts, fill=col)
    if variant == 'thumb':
        # thumb: vinheta mais fechada para diferenciar do backdrop
        v = Image.new('L', (w, h), 0)
        ImageDraw.Draw(v).rectangle([0, int(h * 0.65), w, h], fill=150)
        v = v.filter(ImageFilter.GaussianBlur(int(60 * s)))
        im.paste(Image.new('RGB', (w, h), (0, 0, 0)), (0, 0), v)
    return im


def make_logo(m, w=800):
    kick, body = poster_title(m)
    probe = ImageDraw.Draw(Image.new('L', (10, 10)))
    max_w = w - 20
    f, lines, lh = fit_title(probe, body.upper(), CONDENSED, max_w, 260, 120, spacing=0.02)
    gap = int(lh * 0.05)
    kf = font(HEAVY, max(22, int(f.size * 0.32))) if kick else None
    kh = (kf.getbbox('ÁG')[3] - kf.getbbox('ÁG')[1] + 10) if kick else 0
    block = kh + len(lines) * lh + (len(lines) - 1) * gap
    h = block + 24
    im = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    shadow = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    ds = ImageDraw.Draw(shadow)
    y = 12
    if kick:
        tw = d.textlength(kick.upper(), font=kf)
        x = (w - tw) / 2
        bb = kf.getbbox(kick.upper())
        ds.text((x, y - bb[1] + 3), kick.upper(), font=kf, fill=(0, 0, 0, 160))
        d.text((x, y - bb[1]), kick.upper(), font=kf, fill=(255, 255, 255, 235))
        y += kh
    for line in lines:
        tw = d.textlength(line, font=f)
        x = (w - tw) / 2
        bb = f.getbbox(line)
        ds.text((x, y - bb[1] + 4), line, font=f, fill=(0, 0, 0, 170))
        d.text((x, y - bb[1]), line, font=f, fill=(255, 255, 255, 255))
        y += lh + gap
    shadow = shadow.filter(ImageFilter.GaussianBlur(4))
    out = Image.alpha_composite(shadow, im)
    return out.crop(out.getbbox())


def make_headshot(name, size=260):
    rnd = random.Random('face:' + name)
    hue = rnd.choice(['#5a3d4a', '#3d4a5a', '#4a5a3d', '#5a4a3d', '#3d5a55', '#553d5a'])
    bg = rgb(hue)
    im = Image.new('RGB', (size, size), mix(bg, (255, 255, 255), 0.15))
    d = ImageDraw.Draw(im)
    fg = mix(bg, (0, 0, 0), 0.45)
    hr = size * rnd.uniform(0.17, 0.21)
    cx, cy = size / 2, size * 0.40
    d.ellipse([cx - size * 0.36, size * 0.68, cx + size * 0.36, size * 1.25], fill=fg)
    d.rectangle([cx - hr * 0.45, cy + hr * 0.6, cx + hr * 0.45, size * 0.72], fill=fg)
    d.ellipse([cx - hr, cy - hr * 1.15, cx + hr, cy + hr * 1.15], fill=fg)
    return im


def save_jpeg(im, path, q=82):
    im.save(path, 'JPEG', quality=q, optimize=True, progressive=True)


def tag_of(path):
    with open(path, 'rb') as fh:
        return hashlib.md5(fh.read()).hexdigest()


# ---------------------------------------------------------------- video
VTT = """WEBVTT

00:00:01.000 --> 00:00:04.500
Bem-vindo ao OTA Cine.

00:00:06.000 --> 00:00:10.000
Esta é uma legenda de teste
em duas linhas.

00:00:13.000 --> 00:00:17.000
A faixa 1 é português (440 Hz).
A faixa 2 é inglês (660 Hz).

00:00:21.000 --> 00:00:25.000
Acentuação: ação, coração, pássaros, Fênix.

00:00:30.000 --> 00:00:34.000
Metade do vídeo: 30 segundos.

00:00:40.000 --> 00:00:44.000
— Você ouviu isso?
— Ouvi. Vem da câmara.

00:00:50.000 --> 00:00:54.000
Faltam dez segundos.

00:00:57.000 --> 00:00:59.500
Fim do vídeo de teste.
"""

VTT_FORCED = """WEBVTT

00:00:08.000 --> 00:00:11.000
[em inglês] Mischief managed.

00:00:36.000 --> 00:00:39.000
[em francês] Où est la bibliothèque ?
"""


def run(cmd):
    print('  $', ' '.join(cmd))
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)


def make_video():
    ffmpeg = shutil.which('ffmpeg')
    if not ffmpeg:
        sys.exit('ffmpeg nao encontrado no PATH (use --no-video para pular).')
    os.makedirs(VID, exist_ok=True)
    mp4 = os.path.join(VID, 'test.mp4')
    fontfile = None
    for d in FONT_DIRS:
        p = os.path.join(d, 'arialbd.ttf')
        if os.path.exists(p):
            fontfile = p.replace('\\', '/').replace(':', '\\:')
            break
    # degrade suave (comprime bem) + contador grande de segundos + relogio com milissegundos
    vf = ('gradients=size=1280x720:rate=24:duration=60:c0=0x2b0f3a:c1=0xe0121c:c2=0x0e2a3a:nb_colors=3:speed=0.004'
          ',drawbox=x=0:y=600:w=1280:h=120:color=black@0.55:t=fill')
    if fontfile:
        vf += (f",drawtext=fontfile='{fontfile}':text='OTA CINE  MOCK':fontsize=40:fontcolor=white:x=40:y=640"
               f",drawtext=fontfile='{fontfile}':text='%{{pts\\:hms}}':fontsize=56:fontcolor=white:x=w-tw-40:y=632"
               f",drawtext=fontfile='{fontfile}':text='%{{eif\\:t\\:d}}':fontsize=220:fontcolor=white@0.85:x=(w-tw)/2:y=170")
    run([ffmpeg, '-y', '-hide_banner', '-f', 'lavfi', '-i', vf,
         '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000:duration=60',
         '-f', 'lavfi', '-i', 'sine=frequency=660:sample_rate=48000:duration=60',
         '-map', '0:v', '-map', '1:a', '-map', '2:a',
         '-c:v', 'libx264', '-profile:v', 'high', '-level', '4.0', '-pix_fmt', 'yuv420p', '-preset', 'slow', '-crf', '28', '-t', '60',
         '-g', '48', '-keyint_min', '48', '-sc_threshold', '0',
         '-c:a', 'aac', '-b:a', '64k', '-ac', '2',
         '-metadata:s:a:0', 'language=por', '-metadata:s:a:0', 'title=Português', '-metadata:s:a:0', 'handler_name=Português',
         '-metadata:s:a:1', 'language=eng', '-metadata:s:a:1', 'title=English', '-metadata:s:a:1', 'handler_name=English',
         '-disposition:a:0', 'default', '-disposition:a:1', '0',
         '-metadata', 'title=OTA Cine mock', '-movflags', '+faststart', mp4])
    for lang, idx in (('por', 0), ('eng', 1)):
        d = os.path.join(VID, 'hls', lang)
        shutil.rmtree(d, ignore_errors=True)
        os.makedirs(d)
        run([ffmpeg, '-y', '-hide_banner', '-i', mp4, '-map', '0:v:0', '-map', f'0:a:{idx}', '-c', 'copy',
             '-f', 'hls', '-hls_time', '6', '-hls_playlist_type', 'vod', '-hls_flags', 'independent_segments',
             '-hls_segment_filename', os.path.join(d, 'seg%03d.ts'), os.path.join(d, 'index.m3u8')])
    with open(os.path.join(VID, 'test.vtt'), 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(VTT)
    with open(os.path.join(VID, 'forced.vtt'), 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(VTT_FORCED)


# ---------------------------------------------------------------- montagem
def load_ids():
    if os.path.exists(IDS_PATH):
        with open(IDS_PATH, encoding='utf-8') as fh:
            ids = json.load(fh)
    else:
        ids = {}
    changed = False
    for m in MOVIES:
        if m['key'] not in ids:
            ids[m['key']] = hx('otacine-mock-' + m['key'])
            changed = True
    if changed:
        os.makedirs(os.path.dirname(IDS_PATH), exist_ok=True)
        with open(IDS_PATH, 'w', encoding='utf-8') as fh:
            fh.write(json.dumps(ids, indent=2) + '\n')
    return ids


def build(images=True):
    ids = load_ids()
    os.makedirs(IMG, exist_ok=True)
    items, people_out = [], {}
    for m in MOVIES:
        iid = ids[m['key']]
        files = {}
        if images:
            big = make_poster(m)
            save_jpeg(big, os.path.join(IMG, f'{iid}_Primary_600.jpg'))
            save_jpeg(big.resize((300, 450), Image.LANCZOS), os.path.join(IMG, f'{iid}_Primary_300.jpg'))
            bd = make_scene(m, 1280, 720, 'backdrop')
            save_jpeg(bd, os.path.join(IMG, f'{iid}_Backdrop_1280.jpg'), 80)
            save_jpeg(bd.resize((640, 360), Image.LANCZOS), os.path.join(IMG, f'{iid}_Backdrop_640.jpg'))
            save_jpeg(make_scene(m, 640, 360, 'thumb'), os.path.join(IMG, f'{iid}_Thumb_640.jpg'))
            make_logo(m).save(os.path.join(IMG, f'{iid}_Logo_800.png'), optimize=True)
        for t, n in (('Primary', 600), ('Backdrop', 1280), ('Thumb', 640), ('Logo', 800)):
            ext = 'png' if t == 'Logo' else 'jpg'
            files[t] = tag_of(os.path.join(IMG, f'{iid}_{t}_{n}.{ext}'))

        people = m['cast']()
        for p in people:
            # cerca de 2/3 do elenco tem foto; equipe tecnica nao
            has_img = p['Type'] == 'Actor' and int(p['Id'][:2], 16) % 3 != 0
            if has_img:
                path = os.path.join(IMG, f"person_{p['Id']}.jpg")
                if images and not os.path.exists(path):
                    save_jpeg(make_headshot(p['Name']), path, 80)
                p['PrimaryImageTag'] = tag_of(path)
            people_out[p['Id']] = {'Name': p['Name'], 'Id': p['Id'], 'PrimaryImageTag': p.get('PrimaryImageTag')}

        container = m.get('container', 'mp4')
        streams = media_streams(m.get('streams', 'pt'))
        rt = minutes(m['mins'])
        size = int(rt / TICKS * 6_400_000 / 8)
        folder = f"{m['name']} ({m['year']})".replace(':', ' -')
        ms = {
            'Protocol': 'File', 'Id': iid, 'Path': f"/media/Filmes/{folder}/{folder}.{container}", 'Type': 'Default',
            'Container': container, 'Size': size, 'Name': folder, 'IsRemote': False, 'ETag': hx('etag:' + iid),
            'RunTimeTicks': rt, 'ReadAtNativeFramerate': False, 'IgnoreDts': False, 'IgnoreIndex': False, 'GenPtsInput': False,
            'SupportsTranscoding': True, 'SupportsDirectStream': True, 'SupportsDirectPlay': True, 'IsInfiniteStream': False,
            'RequiresOpening': False, 'RequiresClosing': False, 'RequiresLooping': False, 'SupportsProbing': True,
            'VideoType': 'VideoFile', 'MediaStreams': streams, 'MediaAttachments': [], 'Formats': [], 'Bitrate': 6_400_000,
            'RequiredHttpHeaders': {}, 'TranscodingSubProtocol': 'http', 'HasSegments': False,
            'DefaultAudioStreamIndex': next(s['Index'] for s in streams if s['Type'] == 'Audio'),
        }
        subs = [s for s in streams if s['Type'] == 'Subtitle']
        if subs:
            ms['DefaultSubtitleStreamIndex'] = -1
        item = {
            'Name': m['name'], 'OriginalTitle': m['orig'], 'ServerId': SERVER_ID, 'Id': iid, 'Etag': hx('e:' + iid),
            'DateCreated': m['created'] + '.0000000Z', 'CanDelete': True, 'CanDownload': True, 'HasSubtitles': bool(subs),
            'Container': container, 'SortName': m['name'].lower(), 'PremiereDate': m['premiere'] + 'T00:00:00.0000000Z',
            'ExternalUrls': [], 'MediaSources': [ms], 'CriticRating': int(m['score'] * 10 - 3),
            'ProductionLocations': [], 'Path': ms['Path'], 'EnableMediaSourceDisplay': True,
            'OfficialRating': m['rating'], 'ChannelId': None, 'Overview': m['overview'], 'Taglines': [m['tagline']],
            'Genres': m['genres'], 'CommunityRating': m['score'], 'RunTimeTicks': rt, 'PlayAccess': 'Full',
            'ProductionYear': m['year'], 'RemoteTrailers': [], 'ProviderIds': {}, 'IsHD': True, 'IsFolder': False,
            'ParentId': 'f137a2dd21bbc1b99aa5c0f6bf02a805', 'Type': 'Movie', 'People': people,
            'Studios': [{'Name': m['studio'], 'Id': hx('studio:' + m['studio'])}],
            'GenreItems': [{'Name': g, 'Id': hx('genre:' + g)} for g in m['genres']],
            'LocalTrailerCount': 0, 'SpecialFeatureCount': 0, 'DisplayPreferencesId': hx('dp:' + iid),
            'Tags': [], 'PrimaryImageAspectRatio': 0.6666666666666666, 'MediaStreams': streams,
            'VideoType': 'VideoFile', 'ImageTags': {'Primary': files['Primary'], 'Logo': files['Logo'], 'Thumb': files['Thumb']},
            'BackdropImageTags': [files['Backdrop']], 'ImageBlurHashes': {}, 'Chapters': [], 'LocationType': 'FileSystem',
            'MediaType': 'Video', 'LockedFields': [], 'LockData': False, 'Width': 1920, 'Height': 1080,
        }
        items.append(item)

    userdata = {}
    for m in MOVIES:
        iid = ids[m['key']]
        u = {'PlaybackPositionTicks': 0, 'PlayCount': 0, 'IsFavorite': m['key'] in FAVORITES, 'Played': False}
        u.update(USERDATA.get(m['key'], {}))
        if u['PlaybackPositionTicks'] and not u.get('PlayCount'):
            u['PlayCount'] = 0
        userdata[iid] = u

    lib = {
        '_comment': 'Gerado por tools/mockjf/make_fixtures.py. Nao edite a mao: rode o script de novo.',
        'ServerId': SERVER_ID, 'ServerName': 'Cine Cápsula (mock)', 'UserId': USER_ID,
        'Ids': ids, 'Items': items, 'People': people_out, 'UserData': userdata,
    }
    with open(os.path.join(OUT, 'library.json'), 'w', encoding='utf-8', newline='\n') as fh:
        json.dump(lib, fh, ensure_ascii=False, indent=1)
        fh.write('\n')
    print(f'library.json: {len(items)} filmes, {len(people_out)} pessoas')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--no-video', action='store_true', help='nao gera o video/HLS/VTT')
    ap.add_argument('--no-images', action='store_true', help='reaproveita as imagens existentes (so refaz o JSON)')
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    if not a.no_images:
        shutil.rmtree(IMG, ignore_errors=True)
    build(images=not a.no_images)
    if not a.no_video:
        make_video()
    total = 0
    for dp, _, fs in os.walk(OUT):
        total += sum(os.path.getsize(os.path.join(dp, f)) for f in fs)
    print(f'fixtures: {total / 1e6:.1f} MB em {OUT}')


if __name__ == '__main__':
    main()
