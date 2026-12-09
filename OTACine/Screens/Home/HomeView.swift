import SwiftUI

// Início (home.md §2, §5 e a ATUALIZAÇÃO de prateleiras): carrossel de destaques sob a
// barra do topo transparente, prateleiras na ordem do site, rodapé e espaço para a
// barra de abas.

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

    @State private var cache = HomeLayoutCache()

    var body: some View {
        let layout = cache.layout(movies: library.movies, revision: library.revision)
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

                // As prateleiras sobem 14 pt sobre o fim do destaque.
                VStack(alignment: .leading, spacing: 0) {
                    shelves(layout)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, library.featured.isEmpty ? 0 : -14)

                // Diário de canhotos (recursos.md §5.2): atalho logo antes do rodapé.
                DiarioAtalho()

                OTAFooter()

                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            // Cor ambiente (telas.md §2.15, home.md §c): o tom do slide do destaque à vista.
            .background(alignment: .top) {
                AmbientBackdrop(key: library.featured.isEmpty ? nil : AmbientKey.home)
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

    @ViewBuilder
    private func shelves(_ layout: HomeShelfLayout) -> some View {
        let pw = metrics.posterWidth
        let ww = metrics.wideWidth

        // 0. Sessões abertas (Sessão a dois sem a API, recursos.md §2.7).
        if !sessao.gruposAbertos.isEmpty {
            Shelf(SessaoTexto.sessoesAbertas, items: sessao.gruposAbertos, itemWidth: ww) { g in
                SessaoGrupoCard(grupo: g, width: ww)
            }
        }

        // 1. Continue assistindo (cartões largos, toque toca direto), com o "Próximo filme"
        //    das sagas (home.md H10) e um episódio por série (spec/telas.md T10), tudo pelo
        //    LastPlayedDate mais recente.
        let upNext = library.continueEntriesWithSeries
        if !upNext.isEmpty {
            Shelf("Continue assistindo", items: upNext, itemWidth: ww) { e in
                HomeUpNextCard(entry: e, width: ww)
            }
        }

        // 1b. Chegou desde a sua última visita (recursos.md §4), só com chegados.
        ChegouPrateleira()

        // 2. Minha lista › (aba Minha lista): filmes e depois séries (T10).
        if !library.myListWithSeries.isEmpty {
            Shelf("Minha lista", items: library.myListWithSeries, itemWidth: pw,
                  onTitleTap: { router.showRoot(.lista) }) { m in
                PosterCard(item: m, width: pw)
            }
        }

        // 2a. Séries (T10): pôsteres na ordem de chegada; o cartaz abre a página da série.
        if !library.series.isEmpty {
            Shelf("Séries", items: library.series, itemWidth: pw) { s in
                PosterCard(item: s, width: pw)
            }
        }

        // 2b. Nossa lista · com Vi (recursos.md §8), uma por pessoa, só com a API da casa.
        NossaListaPrateleiras()

        // 3. Coleções (blocos largos)
        if !layout.collections.isEmpty {
            Shelf("Coleções", items: layout.collections, itemWidth: ww) { c in
                HomeCollectionTile(collection: c, width: ww)
            }
        }

        // 4. Adicionados recentemente › (Todos os filmes)
        if !layout.recent.isEmpty {
            Shelf("Adicionados recentemente", items: layout.recent, itemWidth: pw,
                  onTitleTap: { router.openGrid(.todos) }) { m in
                PosterCard(item: m, width: pw)
            }
        }

        // 5. Saga {nome} › (coleções com 4 filmes ou mais)
        ForEach(layout.sagaRows) { c in
            Shelf("Saga " + c.name, items: c.items, itemWidth: pw,
                  onTitleTap: { router.openGrid(.colecao(c.key)) }) { m in
                PosterCard(item: m, width: pw)
            }
        }

        // 6. Gêneros › (até 5)
        ForEach(layout.genreRows) { g in
            Shelf(g.name, items: g.items, itemWidth: pw,
                  onTitleTap: { router.openGrid(.genero(g.name)) }) { m in
                PosterCard(item: m, width: pw)
            }
        }
    }
}
