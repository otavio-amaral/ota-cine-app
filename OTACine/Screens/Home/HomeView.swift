import SwiftUI

// Início (web v40): carrossel dos destaques do dia sob a barra do topo transparente, seções na
// ordem do site (séries e coleções em arte larga, "Todo o acervo" numa parede só), rodapé e
// espaço para a barra de abas.

struct HomeView: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        let lib = library
        Group {
            switch library.state {
            case .loading:
                OTAScrollView {
                    LoadingSkeleton(kind: .home)
                }
            case .failed:
                // Sem fade de página e sem rodapé (o cartão entra direto no <main>).
                OTAScrollView {
                    VStack(spacing: 0) {
                        OfflineCard(onRetry: {
                            Task { @MainActor in await lib.refresh() }
                        })
                        Color.clear.frame(height: metrics.contentBottomPadding)
                    }
                }
            case .empty:
                OTAScrollView {
                    VStack(spacing: 0) {
                        EmptyLibraryCard()
                        Color.clear.frame(height: metrics.contentBottomPadding)
                    }
                }
            case .ready:
                HomeContent()
            }
        }
        // Convite da Sessão a dois (recursos.md §2.5.2): faixa no alto, sob a barra do topo.
        // Logo abaixo, "Chegou o filme que você pediu: …" (recursos.md §9.1), uma vez por pedido.
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                SessaoConviteBanner()
                PedidoChegouFaixa()
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .task {
            await lib.ensureLoaded()
        }
    }
}

// MARK: - Conteúdo

private struct HomeContent: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var sessao: SessaoStore
    @EnvironmentObject private var casa: CasaStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        let casaStore = casa
        let lib = library
        OTAScrollView {
            VStack(spacing: 0) {
                // Biblioteca só com séries (T10): sem destaque, as prateleiras começam sob a barra.
                if library.featured.isEmpty {
                    Color.clear.frame(height: metrics.pageTopPadding)
                        // Sem destaque, sem cor ambiente: a Início fica no breu.
                        .background(AmbientTintReporter(url: nil, key: AmbientKey.home))
                } else {
                    HomeHero(items: library.featured)
                }

                VStack(alignment: .leading, spacing: 0) {
                    shelves
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Diário de canhotos (recursos.md §5.2): atalho logo antes do rodapé.
                DiarioAtalho()

                OTAFooter()

                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            .otaPageFadeIn()
        }
        // Puxar para atualizar: pacote da casa (recursos.md §0.6) e a lista de filmes.
        // (A ação é @Sendable e fora do MainActor: usa as lojas capturadas, com await.)
        .refreshable {
            await casaStore.atualizar()
            await lib.refresh()
        }
    }

    /// As seções na ordem do web v40 (`rHome`).
    /// (Em grupos: um ViewBuilder leva até 10 peças.)
    @ViewBuilder
    private var shelves: some View {
        nowSections
        artSections
        listSections
    }

    @ViewBuilder
    private var nowSections: some View {
        // Canal OTA: a faixa "No ar agora" (recursos.md §13), só com a API da casa.
        CanalInicioFaixa()

        // Sessões abertas (Sessão a dois sem a API, recursos.md §2.7).
        if !sessao.gruposAbertos.isEmpty {
            let ww = metrics.wideWidth
            Shelf(SessaoTexto.sessoesAbertas, items: sessao.gruposAbertos, itemWidth: ww) { g in
                SessaoGrupoCard(grupo: g, width: ww)
            }
        }

        continueShelf

        // Chegou desde a sua última visita (recursos.md §4), só com chegados.
        ChegouPrateleira()

        // Na casa agora (`#homeCasa`) e Feito em casa (`#homeCenas`), só com a API da casa.
        NaCasaInicio()
        FeitoEmCasaInicio()
    }

    @ViewBuilder
    private var artSections: some View {
        HomeSeriesSection()
        HomeSagasSection()
    }

    @ViewBuilder
    private var listSections: some View {
        myListShelf

        // Nossa lista · com Vi (recursos.md §8), uma por pessoa, só com a API da casa.
        NossaListaPrateleiras()

        HomeWall()
    }

    /// Continue assistindo (cartões largos, toque toca direto), com o "Próximo filme" das sagas
    /// (home.md H10) e um episódio por série (spec/telas.md T10), pelo LastPlayedDate mais recente.
    @ViewBuilder
    private var continueShelf: some View {
        let ww = metrics.wideWidth
        let upNext = library.continueEntriesWithSeries
        if !upNext.isEmpty {
            Shelf("Continue assistindo", items: upNext, itemWidth: ww) { e in
                HomeUpNextCard(entry: e, width: ww)
            }
        }
    }

    /// Minha lista › (aba Minha lista): filmes e depois séries (T10).
    @ViewBuilder
    private var myListShelf: some View {
        let pw = metrics.posterWidth
        if !library.myListWithSeries.isEmpty {
            Shelf("Minha lista", items: library.myListWithSeries, itemWidth: pw,
                  onTitleTap: { router.showRoot(.lista) }) { m in
                PosterCard(item: m, width: pw)
            }
        }
    }
}

// MARK: - Séries e Coleções

/// Séries em arte larga com a logo, na ordem de chegada; a pílula toca o episódio da vez.
private struct HomeSeriesSection: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        let w = HomeArtMath.tileWidth(screenWidth: metrics.width)
        if !library.series.isEmpty {
            HomeArtSection("Séries") {
                ForEach(library.series) { s in
                    HomeSeriesTile(series: s, width: w)
                }
            }
        }
    }
}

/// Coleções, das maiores para as menores, com a arte do próximo filme e as capinhas.
private struct HomeSagasSection: View {
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics

    private var sagas: [MovieCollection] {
        let sorted = library.collections.enumerated().sorted { a, b in
            let na = a.element.items.count, nb = b.element.items.count
            if na != nb { return na > nb }
            return a.offset < b.offset
        }
        return sorted.map { $0.element }
    }

    var body: some View {
        let list = sagas
        let w = HomeArtMath.tileWidth(screenWidth: metrics.width)
        if !list.isEmpty {
            HomeArtSection("Coleções") {
                ForEach(list) { c in
                    HomeSagaTile(collection: c, width: w)
                }
            }
        }
    }
}
