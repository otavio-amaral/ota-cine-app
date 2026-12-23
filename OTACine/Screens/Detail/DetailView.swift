import SwiftUI

/// Página do filme (telas.md §2), `#/filme/{id}`: uma página inteira que rola (não é modal).
/// Mostra o esqueleto, busca `GET /Items/{id}` (com o fallback do core), e depois
/// "Você também pode gostar" (`/Similar`, ou a biblioteca menos este filme).
/// Recarrega o item (sem esqueleto, mantendo o que está na tela) sempre que
/// `library.revision` muda — por exemplo quando o player fecha.
/// Sai pelo botão voltar da barra do topo ou por uma aba (não há fechar nem arrastar).
struct DetailView: View {
    let itemId: String

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @Environment(\.pageTab) private var pageTab

    @State private var item: BaseItem?
    /// `/Similar` (ou a biblioteca menos este filme), antes de tirar os filmes da saga.
    @State private var similar: [BaseItem] = []
    /// A primeira resposta de Similar já chegou (antes disso, o esqueleto `.shelf`).
    @State private var similarLoaded = false
    @State private var failed = false
    @State private var retry = 0

    init(itemId: String) {
        self.itemId = itemId
    }

    var body: some View {
        OTAScrollView {
            if let item = item {
                // `patched`: visto/posição aplicados aqui aparecem na hora, antes da recarga.
                // A saga sai da lista em memória (se já carregou, entra no primeiro quadro).
                DetailPage(item: library.patched(item),
                           saga: DetailSaga.find(item.id, in: library.collections),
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
        .task(id: DetailLoadKey(itemId: itemId, revision: library.revision, retry: retry)) {
            await load()
        }
    }

    // MARK: Carga

    @MainActor
    private func load() async {
        guard let client = session.client else { return }
        let fetched: BaseItem
        do {
            fetched = try await client.item(id: itemId)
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
        // Série ou episódio num link de filme (Parecidos, links antigos): vai para a página da
        // série sem empilhar (spec/telas.md T9).
        if let seriesId = fetched.seriesPageId {
            router.redirectMovieToSeries(movieId: itemId, seriesId: seriesId, in: pageTab)
            return
        }
        item = fetched
        failed = false
        await loadSimilar(client: client, for: fetched)
    }

    /// `/Items/{id}/Similar?limit=12`; vazio ou erro → a biblioteca inteira menos este filme.
    /// (Os filmes da saga saem na hora de desenhar, `DetailPage`.) O resultado é descartado se
    /// a carga foi cancelada (outro filme, ou outra recarga); até lá a fileira antiga fica.
    @MainActor
    private func loadSimilar(client: JellyfinClient, for movie: BaseItem) async {
        async let fetched: [BaseItem]? = try? await client.similar(id: movie.id)
        // A lista da biblioteca dá a linha e a fileira da saga (e o plano B de Similar).
        await library.ensureLoaded()
        var list: [BaseItem] = (await fetched) ?? []
        if Task.isCancelled { return }
        if list.isEmpty {
            list = library.movies.filter { $0.id != movie.id }
        }
        similar = list
        similarLoaded = true
    }
}

/// O filme dentro da saga (`collectionsOf(todos)`): a coleção e a posição (base 0).
struct DetailSaga: Equatable {
    let collection: MovieCollection
    let index: Int

    var ids: Set<String> { Set(collection.items.map { $0.id }) }

    static func find(_ id: String, in collections: [MovieCollection]) -> DetailSaga? {
        for c in collections {
            if let i = c.items.firstIndex(where: { $0.id == id }) {
                return DetailSaga(collection: c, index: i)
            }
        }
        return nil
    }
}

/// O que dispara uma (re)carga: o filme, a revisão da biblioteca e "Tentar de novo".
private struct DetailLoadKey: Hashable {
    let itemId: String
    let revision: Int
    let retry: Int
}

/// A página carregada, na ordem do web v40 no celular: topo, "Da comunidade", elenco, "Na saga
/// {nome}", "Você também pode gostar" (sem os filmes da saga; esqueleto `.shelf` até chegar),
/// Feito em casa, áudio e legendas, informações e rodapé.
struct DetailPage: View {
    let item: BaseItem
    let saga: DetailSaga?
    let similar: [BaseItem]
    let similarLoaded: Bool

    @Environment(\.metrics) var metrics

    init(item: BaseItem, saga: DetailSaga?, similar: [BaseItem], similarLoaded: Bool) {
        self.item = item
        self.saga = saga
        self.similar = similar
        self.similarLoaded = similarLoaded
    }

    var body: some View {
        let people = item.castAndCrew
        let posterWidth = metrics.posterWidth
        let sagaIds = saga?.ids ?? []
        let others = similar.filter { !sagaIds.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            DetailHero(item: item, saga: saga)

            DetailComunidadeBloco(item: item)

            if !people.isEmpty {
                DetailPeopleShelf(people: people)
            }

            if let saga {
                DetailSagaShelf(saga: saga, currentId: item.id,
                                posterWidth: posterWidth, screenWidth: metrics.width)
                    .id(saga.collection.key)
            }

            if !similarLoaded {
                LoadingSkeleton(kind: .shelf)
            } else if !others.isEmpty {
                Shelf("Você também pode gostar", items: others, itemWidth: posterWidth) { movie in
                    PosterCard(item: movie, width: posterWidth)
                }
                .otaPageFadeIn()
            }

            // Dublagens e bolões do filme (`#cenasFilme` do web), só com a API da casa.
            FeitoEmCasaDetalhe(item: item)

            DetailTracksBlock(item: item)
            DetailInfoBlock(item: item)

            OTAFooter()
            Color.clear.frame(height: metrics.contentBottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Da comunidade" (recursos.md §11.4) no lugar de "Na casa" (§5.3); sem a Comunidade (servidor
/// antigo), fica o "Na casa"; quem está oculto (§11.0) não vê nenhum dos dois. 40 acima (v40).
struct DetailComunidadeBloco: View {
    let item: BaseItem

    @EnvironmentObject private var comunidade: ComunidadeStore

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        if comunidade.disponivel {
            ComunidadeDaComunidade(item: item)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 40)
        } else if !comunidade.oculta {
            DiarioNaCasa(item: item)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 40)
        }
    }
}
