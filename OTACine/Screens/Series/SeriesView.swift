import SwiftUI

/// Página da série (spec/telas.md T9, `#/serie/{id}`, `renderSeries` do web v34/v35): uma página
/// inteira que rola, como a do filme. Mostra o esqueleto do Detalhe, busca a série, as temporadas
/// e os episódios juntos; depois "Você também pode gostar" (`/Similar`, só séries e filmes).
/// Recarrega (sem esqueleto, mantendo o que está na tela) sempre que `library.revision` muda —
/// por exemplo depois de marcar um episódio como visto ou quando o player fecha.
/// Um Id que não é de série troca a página sem empilhar (filme → Detalhe; episódio/temporada →
/// a série dele).
struct SeriesView: View {
    let seriesId: String

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @Environment(\.pageTab) private var pageTab

    @State private var item: BaseItem?
    @State private var seasons: [BaseItem] = []
    @State private var episodes: [BaseItem] = []
    @State private var similar: [BaseItem] = []
    /// A resposta de Similar já chegou (antes disso, o esqueleto `.shelf`).
    @State private var similarLoaded = false
    @State private var failed = false
    @State private var retry = 0

    init(seriesId: String) {
        self.seriesId = seriesId
    }

    var body: some View {
        OTAScrollView {
            if let item {
                // `patched`: visto/posição aplicados aqui aparecem na hora, antes da recarga.
                SeriesPage(series: library.patched(item),
                           seasons: seasons,
                           episodes: episodes.map { library.patched($0) },
                           similar: similar,
                           similarLoaded: similarLoaded)
                    .otaPageFadeIn()
            } else if failed {
                OfflineCard(onRetry: {
                    failed = false
                    retry += 1
                })
            } else {
                LoadingSkeleton(kind: .detail)
            }
        }
        .task(id: SeriesLoadKey(seriesId: seriesId, revision: library.revision, retry: retry)) {
            await load()
        }
        .task(id: seriesId) {
            await loadSimilar()
        }
    }

    // MARK: Carga

    @MainActor
    private func load() async {
        guard let client = session.client else { return }
        let lib = library
        let sid = seriesId
        let fetched: BaseItem
        let eps: [BaseItem]
        let seasonList: [BaseItem]
        do {
            async let fetchedItem = client.item(id: sid)
            async let fetchedEpisodes = lib.episodes(seriesId: sid)
            async let fetchedSeasons = lib.seasons(seriesId: sid)
            fetched = try await fetchedItem
            eps = try await fetchedEpisodes
            // Sem temporadas os episódios ficam todos em "Outros episódios".
            seasonList = (try? await fetchedSeasons) ?? []
        } catch {
            if Task.isCancelled { return }
            let jf = error as? JellyfinError
            // 401: o core já desloga e mostra o toast; cancelado: outra carga assumiu.
            if jf == JellyfinError.unauthorized || jf == JellyfinError.cancelled { return }
            // Numa recarga com a página já na tela, mantém o que está lá.
            if item == nil { failed = true }
            return
        }
        if Task.isCancelled { return }
        if !fetched.isSeries {
            // `if (!isSeries(m)) location.replace(hrefOf(m))` do web.
            if let other = fetched.seriesPageId, other != sid {
                router.replaceSeriesRoute(seriesId: sid, with: .series(id: other), in: pageTab)
                return
            }
            if fetched.isMovie {
                router.replaceSeriesRoute(seriesId: sid, with: .movie(id: fetched.id), in: pageTab)
                return
            }
        }
        item = fetched
        seasons = seasonList
        episodes = eps
        failed = false
    }

    /// `/Items/{id}/Similar?limit=12` só com séries e filmes; vazio ou erro → sem a fileira
    /// (diferente do filme, não há plano B com a biblioteca).
    @MainActor
    private func loadSimilar() async {
        guard let client = session.client else { return }
        let list = (try? await client.similar(id: seriesId)) ?? []
        if Task.isCancelled { return }
        similar = list.filter { $0.isSeries || $0.isMovie }
        similarLoaded = true
    }
}

/// O que dispara uma (re)carga: a série, a revisão da biblioteca e "Tentar de novo".
private struct SeriesLoadKey: Hashable {
    let seriesId: String
    let revision: Int
    let retry: Int
}

/// Temporada escolhida por série enquanto o app está aberto (`seasonPick` do web).
enum SeriesSeasonMemory {
    static var picks: [String: String] = [:]
}

// MARK: - Temporadas

/// Uma temporada com episódios (a ordem do Jellyfin), ou o grupo "Outros episódios" com os
/// episódios sem temporada conhecida.
struct SeriesGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let indexNumber: Int?
    let isLoose: Bool
    let episodes: [BaseItem]

    static let looseId = "outros"

    /// `groups` do web: cada temporada com os episódios dela (`SeasonId`, ou sem `SeasonId` com o
    /// mesmo número de temporada); só as que têm episódio; o que sobrar vira "Outros episódios".
    static func make(seasons: [BaseItem], episodes: [BaseItem]) -> [SeriesGroup] {
        var out: [SeriesGroup] = []
        var used = Set<String>()
        for s in seasons {
            let eps = episodes.filter { e in
                e.seasonId == s.id || (e.seasonId == nil && e.parentIndexNumber == s.indexNumber)
            }
            guard !eps.isEmpty else { continue }
            for e in eps { used.insert(e.id) }
            out.append(SeriesGroup(id: s.id, title: s.seasonDisplayName, indexNumber: s.indexNumber,
                                   isLoose: false, episodes: eps))
        }
        let loose = episodes.filter { !used.contains($0.id) }
        if !loose.isEmpty {
            out.append(SeriesGroup(id: looseId, title: "Outros episódios", indexNumber: nil,
                                   isLoose: true, episodes: loose))
        }
        return out
    }

    /// "N temporadas" da linha de dados: sem contar Especiais (temporada 0) nem "Outros episódios".
    static func seasonCount(_ groups: [SeriesGroup]) -> Int {
        groups.filter { !$0.isLoose && $0.indexNumber != 0 }.count
    }
}

// MARK: - Página

/// A página carregada, na ordem do web v40 no celular: destaque, temporadas e episódios, "Da
/// comunidade", Feito em casa, elenco e equipe, "Você também pode gostar", informações e rodapé.
struct SeriesPage: View {
    let series: BaseItem
    let seasons: [BaseItem]
    let episodes: [BaseItem]
    let similar: [BaseItem]
    let similarLoaded: Bool

    @Environment(\.metrics) private var metrics

    init(series: BaseItem, seasons: [BaseItem], episodes: [BaseItem], similar: [BaseItem], similarLoaded: Bool) {
        self.series = series
        self.seasons = seasons
        self.episodes = episodes
        self.similar = similar
        self.similarLoaded = similarLoaded
    }

    /// Atores e convidados até 18, depois direção/roteiro/produção até 6.
    private var people: [Person] {
        let all = series.people ?? []
        let cast = all.filter { $0.type == "Actor" || $0.type == "GuestStar" }.prefix(18)
        let crew = all.filter { ["Director", "Writer", "Producer"].contains($0.type ?? "") }.prefix(6)
        return Array(cast) + Array(crew)
    }

    /// Linha de dados: até 2 gêneros · anos · "N temporadas" (ou "N episódios") · ★ nota.
    private func metaParts(seasonCount: Int) -> [String] {
        var parts = Array((series.genres ?? []).prefix(2))
        let years = series.seriesYears
        if !years.isEmpty { parts.append(years) }
        if seasonCount > 0 {
            parts.append(OTAFormat.plural(seasonCount, "temporada", "temporadas"))
        } else {
            parts.append(OTAFormat.plural(episodes.count, "episódio", "episódios"))
        }
        if let c = series.communityRating, c != 0 { parts.append(OTAFormat.score(c)) }
        return parts
    }

    var body: some View {
        let groups = SeriesGroup.make(seasons: seasons, episodes: episodes)
        let seasonCount = SeriesGroup.seasonCount(groups)
        let next = NextEpisode.pick(episodes)
        let crew = people
        let posterWidth = metrics.posterWidth
        VStack(alignment: .leading, spacing: 0) {
            SeriesHero(series: series, next: next, episodes: episodes, metaParts: metaParts(seasonCount: seasonCount))

            if episodes.isEmpty {
                Text("Os episódios ainda não chegaram. Peça para procurar filmes novos depois de copiar os arquivos.")
                    .font(.ui(16))
                    .foregroundStyle(Color.cinza)
                    .multilineTextAlignment(.leading)
                    .screensLineBox(1.45, 16)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.top, 40)
            } else {
                SeriesEpisodesBlock(seriesId: series.id, groups: groups, next: next)
            }

            // "Da comunidade" (resenhas, curtidas e listas com a chave `item:<Id>` da série, T12),
            // depois da lista de episódios (`detailAfterHero` do web). Sem a Comunidade, nada.
            SeriesComunidadeBloco(series: series)

            // Dublagens e bolões da série (`#cenasFilme` do web), só com a API da casa.
            FeitoEmCasaDetalhe(item: series)

            if !crew.isEmpty {
                DetailPeopleShelf(people: crew)
            }

            if !similarLoaded {
                LoadingSkeleton(kind: .shelf)
            } else if !similar.isEmpty {
                Shelf("Você também pode gostar", items: similar, itemWidth: posterWidth) { m in
                    PosterCard(item: m, width: posterWidth)
                }
                .otaPageFadeIn()
            }

            SeriesInfoBlock(series: series, episodeCount: episodes.count, seasonCount: seasonCount,
                            qualityItem: next?.episode)

            OTAFooter()
            Color.clear.frame(height: metrics.contentBottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Destaque (.dhero da série)

/// Igual ao topo do filme: fundo da série, logo ou título, linha de dados, "A seguir: T1:E3 ·
/// Nome", o botão do episódio da vez + Minha lista, a barra de "Continuar" e a sinopse.
struct SeriesHero: View {
    let series: BaseItem
    let next: NextEpisode?
    /// Os episódios da página (o "Tirar de Continue assistindo" do ⋯ usa sem buscar de novo).
    let episodes: [BaseItem]
    let metaParts: [String]

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var playback: PlaybackLauncher
    /// Nossa lista (recursos.md §8): o botão de dois corações só existe com a API da casa.
    @EnvironmentObject private var casa: CasaStore
    @Environment(\.metrics) private var metrics

    init(series: BaseItem, next: NextEpisode?, episodes: [BaseItem], metaParts: [String]) {
        self.series = series
        self.next = next
        self.episodes = episodes
        self.metaParts = metaParts
    }

    /// min(118vw, 64svh), como no Detalhe.
    private var mediaTop: CGFloat {
        min(metrics.width * 1.18, metrics.height * 0.64)
    }

    var body: some View {
        let top = mediaTop
        VStack(spacing: 14) {
            DetailTitle(item: series)
            SeriesMetaLine(parts: metaParts, ratingCode: series.ratingCode)
            if let next {
                Text(next.headline)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.gelo82)
                    .multilineTextAlignment(.center)
                    .statesLineHeight(1.45, size: 14, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            actions
                .padding(.top, 4)
            // Nota do curador (recursos.md §3, `detailNote` do web): embaixo dos botões, com a
            // chave da série (`item:<Id>`, T12).
            NotaCuradorBloco(item: series)
            if let overview = OTAText.nonEmpty(series.overview) {
                DetailOverview(text: overview)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, max(0, top - 120))
        .background(alignment: .top) {
            media(height: top + 120)
        }
    }

    // MARK: Imagem

    private func media(height: CGFloat) -> some View {
        ZStack {
            Color.breu2
            RemoteImage(url: session.client?.wideURL(series, maxWidth: 1920),
                        mode: .fill(UnitPoint(x: 0.5, y: 0.22)),
                        fade: 0.8,
                        curve: Animation.otaEase)
            // Como no filme: some por máscara no fundo, com o breu a 85% por cima até a metade.
            LinearGradient(stops: [
                .init(color: Color(rgba: 11, 9, 10, 0.85), location: 0),
                .init(color: Color(rgba: 11, 9, 10, 0), location: 0.5),
            ], startPoint: .bottom, endPoint: .top)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .ambientFadeMask(0.46)
        .otaHeroParallax(viewport: metrics.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Ações

    /// [ Continuar T1:E2 / Assistir T1:E3 (cresce) ] [ ＋/✓ ] [ Nossa lista ] [ Assistir com… ]
    /// [ ⋯ ] (T12, os `detailActions` do web v35). Sem episódio, nem o botão de tocar nem o
    /// "Assistir com…". Com a Nossa lista num celular de até 420 de largura a fileira aperta
    /// (círculos de 42, gap 8), como no Detalhe.
    private var actions: some View {
        let nossa = casa.temAPI == true
        let compacta = nossa && metrics.width <= 420
        return HStack(spacing: compacta ? 8 : 12) {
            if let next {
                // Pela metade: o botão de duas linhas do Detalhe ("Continuar T1:E2" + barra e
                // "Faltam …" dentro), como o `btn--resume` do web.
                Group {
                    if next.kind == .resume {
                        OTAPlayButton(item: next.episode, width: .infinity, compact: compacta, resumeTitle: next.buttonTitle) {
                            playback.play(itemId: next.episode.id, start: next.start, origin: ToastFocus.play(series.id))
                        }
                    } else {
                        OTAButton(next.buttonTitle, icon: .play, kind: .white, width: .infinity, compact: compacta) {
                            playback.play(itemId: next.episode.id, start: next.start, origin: ToastFocus.play(series.id))
                        }
                    }
                }
                .accessibilityLabel(SeriesHero.playLabel(next))
                .toastFocusTarget(ToastFocus.play(series.id))
            }
            FavoriteButton(item: series)
                .nossaListaCompacta(compacta)
            if nossa {
                NossaListaBotao(item: series)
                    .nossaListaCompacta(compacta)
            }
            // Sessão a dois: chama para o episódio da vez (o `PlayId` do web); convite, grupo e
            // sala com "Série · T1:E2 · Nome".
            if let next {
                SessaoAssistirComButton(item: next.episode)
                    .nossaListaCompacta(compacta)
            }
            SeriesMoreMenu(series: series, next: next, episodes: episodes)
                .nossaListaCompacta(compacta)
        }
        .frame(maxWidth: .infinity)
    }

    /// "Continuar T1:E2, Nome, faltam 26min" / "Assistir T1:E3, Nome" / "Assistir de novo T1:E1, Nome".
    static func playLabel(_ next: NextEpisode) -> String {
        let e = next.episode
        if next.kind == .resume {
            return "\(next.buttonTitle), \(e.name), faltam \(OTAFormat.runtime(e.leftSec))"
        }
        return "\(next.buttonTitle), \(e.name)"
    }

}

/// A linha de dados da série com as partes já prontas (o mesmo desenho da `MetaLine`):
/// 600 14pt, gelo 82%, "·" a 55%, selo de classificação no fim.
struct SeriesMetaLine: View {
    let parts: [String]
    let ratingCode: String?

    init(parts: [String], ratingCode: String?) {
        self.parts = parts
        self.ratingCode = ratingCode
    }

    var body: some View {
        let tokens = SeriesMetaToken.list(parts)
        FlowLayout(spacing: 7, lineSpacing: 4, alignment: .center) {
            ForEach(0..<tokens.count, id: \.self) { i in
                switch tokens[i] {
                case .text(let s):
                    Text(s)
                case .dot:
                    Text("·").opacity(0.55).accessibilityHidden(true)
                }
            }
            if let ratingCode {
                RatingBadge(code: ratingCode)
            }
        }
        .font(.ui(14, .semibold))
        .foregroundStyle(Color.gelo82)
    }
}

/// Partes de uma linha de dados com os "·" entre elas (um item do FlowLayout cada).
enum SeriesMetaToken {
    case text(String)
    case dot

    static func list(_ parts: [String]) -> [SeriesMetaToken] {
        var out: [SeriesMetaToken] = []
        for (i, p) in parts.enumerated() {
            if i > 0 { out.append(.dot) }
            out.append(.text(p))
        }
        return out
    }
}

// MARK: - Temporadas e episódios

/// Pílulas roláveis das temporadas (a escolhida preenchida em gelo) ou, com uma só, o título
/// "Temporada 1"; depois os episódios da temporada escolhida numa fileira de cartões grandes
/// (78% da tela, gap 14), que abre no episódio da vez.
/// Abre na temporada do episódio da vez; a escolha fica guardada enquanto o app está aberto.
struct SeriesEpisodesBlock: View {
    let seriesId: String
    let groups: [SeriesGroup]
    let next: NextEpisode?

    @Environment(\.metrics) private var metrics
    @State private var picked: String?

    init(seriesId: String, groups: [SeriesGroup], next: NextEpisode?) {
        self.seriesId = seriesId
        self.groups = groups
        self.next = next
    }

    private var current: SeriesGroup? {
        let chosen = picked ?? SeriesSeasonMemory.picks[seriesId]
        if let chosen, let g = groups.first(where: { $0.id == chosen }) { return g }
        if let nextId = next?.episode.id,
           let g = groups.first(where: { g in g.episodes.contains(where: { $0.id == nextId }) }) {
            return g
        }
        return groups.first
    }

    var body: some View {
        let cur = current
        VStack(alignment: .leading, spacing: 0) {
            if groups.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(groups) { g in
                            DetailPill(label: g.title, selected: g.id == cur?.id) {
                                picked = g.id
                                SeriesSeasonMemory.picks[seriesId] = g.id
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
                .padding(.bottom, 18)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Temporadas")
            } else {
                Text(groups.first?.title ?? "Episódios")
                    .font(.ui(22, .bold))
                    .tracking(-0.484)
                    .foregroundStyle(Color.gelo)
                    .screensLineBox(1.15, 22)
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.bottom, 16)
                    .accessibilityAddTraits(.isHeader)
            }

            if let cur {
                SeriesEpisodesRow(episodes: cur.episodes, nextId: next?.episode.id,
                                  cardWidth: (metrics.width * 0.78).rounded())
                    // Trocar de temporada refaz a fileira: ela abre de novo no episódio da vez.
                    .id(cur.id)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(cur.title)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 40)
    }
}

/// `.eps`: a fileira de episódios de uma temporada. Começa com o cartão do episódio da vez na
/// margem (ou no primeiro, se ele não é desta temporada); redesenhar mantém a rolagem.
/// HStack e não LazyHStack: a altura é a do cartão mais alto, já na abertura.
private struct SeriesEpisodesRow: View {
    let episodes: [BaseItem]
    let nextId: String?
    let cardWidth: CGFloat

    @State private var position: String?
    /// O episódio da vez em que a fileira já parou (voltar para a página mantém a rolagem).
    @State private var aligned: String?

    /// O episódio da vez, se é desta temporada e não é o primeiro (que já está na margem).
    private var start: String? {
        guard let i = episodes.firstIndex(where: { $0.id == nextId }), i > 0 else { return nil }
        return episodes[i].id
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(episodes) { e in
                    SeriesEpisodeRow(episode: e, isNext: nextId == e.id, width: cardWidth)
                        .id(e.id)
                }
            }
            .scrollTargetLayout()
            // Espaço para o anel do episódio da vez.
            .padding(.vertical, 4)
        }
        .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $position)
        // Depois do primeiro desenho: antes dele a posição pedida se perde.
        .task(id: start) {
            guard let start, start != aligned else { return }
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            aligned = start
            position = start
        }
    }
}

/// `.ep` (v40): cena 16:9 na largura do cartão (raio 14; o episódio da vez ganha um anel gelo) com
/// o ▶ redondo e a barra se começado; embaixo, número (cinza; gelo no episódio da vez) e nome em
/// até 2 linhas, linha cinza com "A SEGUIR" · duração · "Faltam …" · data de exibição, sinopse em
/// 3 linhas; à direita o botão redondo de visto (✓, preenchido em gelo quando visto; a cena fica
/// dessaturada). Tocar a cena toca o episódio (do ponto salvo).
struct SeriesEpisodeRow: View {
    let episode: BaseItem
    let isNext: Bool
    let width: CGFloat

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(episode: BaseItem, isNext: Bool, width: CGFloat) {
        self.episode = episode
        self.isNext = isNext
        self.width = width
    }

    private static let airedFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "d 'de' MMM 'de' yyyy"
        return f
    }()

    /// duração · "Faltam …" · data de exibição (o que existir).
    private func metaParts(hasPosition: Bool) -> [String] {
        var parts: [String] = []
        if let t = episode.runTimeTicks, t != 0 { parts.append(OTAFormat.runtime(episode.runtimeSec)) }
        if hasPosition { parts.append(OTAFormat.faltam(episode.leftSec)) }
        if let aired = episode.premiereValue { parts.append(SeriesEpisodeRow.airedFormatter.string(from: aired)) }
        return parts
    }

    var body: some View {
        let seen = library.isPlayed(episode)
        let hasPosition = episode.hasResume && !seen
        VStack(alignment: .leading, spacing: 12) {
            art(seen: seen, hasPosition: hasPosition)
            HStack(alignment: .top, spacing: 12) {
                info(hasPosition: hasPosition)
                SeriesEpisodeSeenButton(episode: episode, seen: seen)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    // MARK: Cena

    private func art(seen: Bool, hasPosition: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        var label = "\(hasPosition ? "Continuar" : "Assistir") \(episode.episodeLabel), \(episode.name)"
        if hasPosition { label += ", faltam \(OTAFormat.runtime(episode.leftSec))" }
        if seen { label += ", visto" }
        return Button {
            playback.play(itemId: episode.id, origin: ToastFocus.play(episode.id))
        } label: {
            ZStack {
                Color.breu3
                RemoteImage(url: session.client?.episodeStillURL(episode, maxWidth: 640),
                            mode: .fill(.center), fade: 0.5, curve: Animation.cssEase)
                    .saturation(seen ? 0.55 : 1)
                if seen {
                    // `filter: brightness(.8)`
                    Color.black.opacity(0.2)
                }
                playBadge
                if hasPosition {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        OTAProgressBar(pct: episode.pct, height: 3)
                            .padding(.horizontal, 6)
                            .padding(.bottom, 6)
                    }
                }
            }
            .frame(width: width, height: (width * 9 / 16).rounded())
            .clipShape(shape)
            .overlay {
                // `.ep--next`: 2 de breu e 2 de gelo por fora da cena.
                if isNext {
                    RoundedRectangle(cornerRadius: 18, style: .circular)
                        .strokeBorder(Color.gelo, lineWidth: 2)
                        .padding(-4)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.pressPoster)
        .accessibilityLabel(label)
        .toastFocusTarget(ToastFocus.play(episode.id))
    }

    /// `.ep__play`: círculo de 38, rgba(14,11,12,.55) com blur, ▶ de 16, opacidade .9.
    private var playBadge: some View {
        ZStack {
            if reduceTransparency {
                Circle().fill(Color(rgba: 14, 11, 12, 0.85))
            } else {
                BackdropBlur(radius: 10).clipShape(Circle())
                Circle().fill(Color(rgba: 14, 11, 12, 0.55))
            }
            OTAIcon(.play, size: 16)
                .foregroundStyle(Color.gelo)
                .offset(x: 1)
        }
        .frame(width: 38, height: 38)
        .opacity(0.9)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Texto

    private func info(hasPosition: Bool) -> some View {
        let parts = metaParts(hasPosition: hasPosition)
        let tokens = SeriesMetaToken.list(parts)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let n = episode.indexNumber {
                    Text(String(n))
                        .font(.ui(17, .bold))
                        .monospacedDigit()
                        .foregroundStyle(isNext ? Color.gelo : Color.cinza)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
                Text(episode.name)
                    .font(.ui(17, .semibold))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isNext || !parts.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 2, alignment: .leading) {
                    if isNext {
                        Text("A SEGUIR")
                            .font(.ui(11, .bold))
                            .tracking(0.44)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4, style: .circular).fill(Color.vermelho))
                    }
                    ForEach(0..<tokens.count, id: \.self) { i in
                        switch tokens[i] {
                        case .text(let s):
                            Text(s)
                        case .dot:
                            Text("·").accessibilityHidden(true)
                        }
                    }
                }
                .font(.ui(13))
                .foregroundStyle(Color.cinza)
            }
            if let overview = OTAText.nonEmpty(episode.overview) {
                Text(overview)
                    .font(.ui(13))
                    .foregroundStyle(Color(rgba: 238, 240, 248, 0.72))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 1)
        .accessibilityElement(children: .combine)
    }
}

/// `.ep__seen`: círculo de 36 com aro (linha), ✓ cinza; visto = preenchido em gelo com ✓ preto.
/// Tocar chama `library.setSeen(episode)` (otimista, toast com Desfazer; o "próximo episódio"
/// e o Continue assistindo das séries são buscados de novo).
struct SeriesEpisodeSeenButton: View {
    let episode: BaseItem
    let seen: Bool

    @EnvironmentObject private var library: LibraryStore

    init(episode: BaseItem, seen: Bool) {
        self.episode = episode
        self.seen = seen
    }

    var body: some View {
        Button {
            library.setSeen(episode)
        } label: {
            ZStack {
                Circle().fill(seen ? Color.gelo : Color.clear)
                Circle().strokeBorder(seen ? Color.gelo : Color.linha, lineWidth: 1.5)
                OTAIcon(.check, size: 15, strokeWidth: 2.4)
                    .foregroundStyle(seen ? Color.black : Color.cinza)
            }
            .frame(width: 36, height: 36)
            .animation(.cssEase(0.2), value: seen)
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressRound)
        .padding(-4)
        .accessibilityLabel("Visto: \(episode.episodeLabel), \(episode.name)")
        .accessibilityAddTraits(seen ? .isSelected : [])
        .accessibilityHint(seen ? "Marcar como não visto" : "Marcar como visto")
        .toastFocusTarget(ToastFocus.seen(episode.id))
    }
}

// MARK: - Informações

/// Estreia, Situação ("Em exibição"/"Encerrada"), Episódios ("N episódios em M temporadas"),
/// Classificação, Gêneros, Emissora (`Studios`) e Título original. Linhas sem valor ficam de fora.
struct SeriesInfoBlock: View {
    let series: BaseItem
    let episodeCount: Int
    let seasonCount: Int
    /// Os selos de qualidade vêm do episódio da vez (o `MediaSources` dele, T12).
    let qualityItem: BaseItem?

    init(series: BaseItem, episodeCount: Int, seasonCount: Int, qualityItem: BaseItem? = nil) {
        self.series = series
        self.episodeCount = episodeCount
        self.seasonCount = seasonCount
        self.qualityItem = qualityItem
    }

    private var facts: [DetailFact] {
        var out: [DetailFact] = []
        func add(_ term: String, _ text: String?) {
            if let text, !text.isEmpty { out.append(DetailFact(term: term, value: .text(text))) }
        }
        if let date = series.premiereValue {
            add("Estreia", OTAFormat.longDate(date))
        } else if let year = series.productionYear, year != 0 {
            add("Estreia", String(year))
        }
        add("Situação", series.seriesStatusLabel)
        if episodeCount > 0 {
            var text = OTAFormat.plural(episodeCount, "episódio", "episódios")
            if seasonCount > 1 { text += " em \(seasonCount) temporadas" }
            add("Episódios", text)
        }
        if let code = series.ratingCode {
            out.append(DetailFact(term: "Classificação", value: .rating(code)))
        }
        add("Gêneros", (series.genres ?? []).joined(separator: ", "))
        let studios = (series.studios ?? []).compactMap { $0.name }.prefix(3)
        add("Emissora", studios.joined(separator: ", "))
        if let original = OTAText.nonEmpty(series.originalTitle), original != series.name {
            add("Título original", original)
        }
        return out
    }

    var body: some View {
        let list = facts
        DetailBlock(title: "Informações") {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(list) { fact in
                        DetailFactRow(fact: fact)
                    }
                }
                // Selos da cópia do episódio da vez (recursos.md §4): 4K/1080p/720p, 5.1/7.1,
                // Dublado, Legenda pt-BR, embaixo dos dados. Sem episódio (ou sem selo), nada.
                if let qualityItem {
                    ChegouSelos(item: qualityItem)
                        .padding(.top, 22)
                        .padding(.bottom, -18)
                }
            }
        }
    }
}

// MARK: - Menu ⋯ (T12, `seriesMoreMenu` do web v35)

/// O mesmo círculo de 50 dos outros botões, com o menu do sistema: "Assistir T1:E2 do começo"
/// (só com episódio pela metade), "Marcar a série como vista"/"não vista", "Tirar de Continue
/// assistindo" (com episódio pela metade ou o próximo, e a série ainda à vista) e "Transmitir
/// T1:E2 na TV" (só com Chromecast por perto).
struct SeriesMoreMenu: View {
    let series: BaseItem
    let next: NextEpisode?
    let episodes: [BaseItem]

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var cast: CastController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(series: BaseItem, next: NextEpisode?, episodes: [BaseItem]) {
        self.series = series
        self.next = next
        self.episodes = episodes
    }

    var body: some View {
        let seen = library.isPlayed(series)
        let episode: BaseItem? = next?.episode
        let resume = next?.kind == .resume
        let inContinue = episode != nil && (resume || next?.kind == .next)
            && !library.isTVHidden(seriesId: series.id)
        Menu {
            if let episode, resume {
                Button {
                    playback.play(itemId: episode.id, start: 0, origin: ToastFocus.play(series.id))
                } label: {
                    Label("Assistir \(episode.episodeLabel) do começo", systemImage: "arrow.counterclockwise")
                }
            }
            Button {
                library.setSeen(series)
            } label: {
                Label(seen ? "Marcar a série como não vista" : "Marcar a série como vista",
                      systemImage: seen ? "eye.slash" : "eye")
            }
            if inContinue {
                Button {
                    library.unresumeSeries(series, episodes: episodes)
                } label: {
                    Label("Tirar de Continue assistindo", systemImage: "trash")
                }
            }
            if let episode, cast.showsButton {
                Button {
                    transmitir(episode)
                } label: {
                    Label("Transmitir \(episode.episodeLabel) na TV", systemImage: "tv")
                }
            }
        } label: {
            ZStack {
                if reduceTransparency {
                    Circle().fill(Color(rgba: 60, 52, 55, 0.9))
                } else {
                    BackdropBlur(radius: 16, saturation: 1.5).clipShape(Circle())
                    Circle().fill(Color(rgba: 238, 240, 248, 0.17))
                }
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Mais opções")
        .toastFocusTarget(ToastFocus.seen(series.id))
        .toastFocusTarget(ToastFocus.unresume(series.id))
        // Capturas (OTADemoMenu): o menu aberto, com os mesmos itens.
        .demoMenuReplica(Self.demoEntries(episodeLabel: episode?.episodeLabel, resume: resume, seen: seen,
                                          inContinue: inContinue, cast: cast.showsButton))
    }

    /// Os itens do menu, na ordem, para a captura com o ⋯ aberto.
    static func demoEntries(episodeLabel: String?, resume: Bool, seen: Bool, inContinue: Bool,
                            cast: Bool) -> [DemoMenuEntry] {
        var out: [DemoMenuEntry] = []
        if let episodeLabel, resume {
            out.append(DemoMenuEntry(title: "Assistir \(episodeLabel) do começo", systemImage: "arrow.counterclockwise"))
        }
        out.append(DemoMenuEntry(title: seen ? "Marcar a série como não vista" : "Marcar a série como vista",
                                 systemImage: seen ? "eye.slash" : "eye"))
        if inContinue {
            out.append(DemoMenuEntry(title: "Tirar de Continue assistindo", systemImage: "trash"))
        }
        if let episodeLabel, cast {
            out.append(DemoMenuEntry(title: "Transmitir \(episodeLabel) na TV", systemImage: "tv"))
        }
        return out
    }

    /// "Transmitir T1:E2 na TV": o episódio inteiro (com o arquivo) e a TV continua do ponto salvo.
    private func transmitir(_ episode: BaseItem) {
        guard let client = session.client else { return }
        let controller = cast
        let id = episode.id
        Task { @MainActor in
            let full = (try? await client.item(id: id)) ?? episode
            controller.play(item: full, start: nil)
        }
    }
}

// MARK: - Da comunidade (T12)

/// "Da comunidade" da série (recursos.md §11.4) com a chave `item:<Id>`, depois dos episódios.
/// Sem a Comunidade (servidor antigo, ou quem está oculto), nada; o "Na casa" é só de filmes.
struct SeriesComunidadeBloco: View {
    let series: BaseItem

    @EnvironmentObject private var comunidade: ComunidadeStore

    init(series: BaseItem) {
        self.series = series
    }

    var body: some View {
        if comunidade.disponivel {
            ComunidadeDaComunidade(item: series)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 40)
        }
    }
}
