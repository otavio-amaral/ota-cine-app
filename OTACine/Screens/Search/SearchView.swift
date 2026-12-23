import SwiftUI

/// Buscar (telas.md §3). Como no web: sem busca no servidor e sem debounce. A cada letra
/// filtra a lista de filmes em memória (`library.search`), sem acentos, por nome, título
/// original, ano, gêneros e pessoas, na ordem da biblioteca.
/// O texto fica em `router.searchQuery`, então sobrevive à navegação (e o toque numa pessoa
/// do elenco no Detalhe o preenche).
struct SearchView: View {
    @EnvironmentObject private var library: LibraryStore

    init() {}

    var body: some View {
        OTAScrollView {
            switch library.state {
            case .loading:
                LoadingSkeleton(kind: .grid)
            case .failed:
                OfflineCard(onRetry: { Task { await library.refresh() } })
            case .empty, .ready:
                SearchPageContent()
                    .otaPageFadeIn()
                    .modifier(ScreensTabRefade(tab: .buscar))
            }
        }
        .task { await library.ensureLoaded() }
    }
}

/// Título, caixa de busca e o resultado (gêneros + sorteio, a grade ou "Nada encontrado").
struct SearchPageContent: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var router: Router
    @EnvironmentObject var session: SessionStore
    @Environment(\.metrics) var metrics
    @FocusState var focused: Bool

    init() {}

    /// `addRecent(s)` em `cine.recent.<userId>` (telas.md T4.2).
    private func addRecent(_ text: String) {
        LocalPrefs.addRecentSearch(text, userId: session.user?.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreensPageHeader(title: "Buscar", subtitle: nil)
            searchBar
                .padding(.bottom, 24)
            results
            OTAFooter()
            Color.clear.frame(height: metrics.contentBottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, metrics.pageTopPadding)
        // Tocar de novo em Buscar já no topo abre o teclado (home.md H5).
        .onChange(of: router.searchFocusTick) { _, _ in
            focused = true
        }
        // A atualização silenciosa espera enquanto o campo tem foco (home.md H4).
        .onChange(of: focused, initial: true) { _, isFocused in
            router.isSearchFocused = isFocused
        }
        .onDisappear {
            router.isSearchFocused = false
        }
    }

    // MARK: Caixa de busca (.searchbar / .searchbox)

    private var searchBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                OTAIcon(.search, size: 19, strokeWidth: 2.3)
                    .foregroundStyle(Color.cinza)
                    .contentShape(Rectangle())
                    .onTapGesture { focused = true }
                TextField(
                    "",
                    text: $router.searchQuery,
                    prompt: Text(library.series.isEmpty ? "Filmes, atores, diretores e gêneros" : "Filmes, séries, atores e gêneros")
                        .foregroundStyle(Color(rgba: 238, 240, 248, 0.45))
                )
                .font(.ui(17))
                .foregroundStyle(Color.gelo)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled(true)
                .onSubmit {
                    // Return/"Buscar": grava a busca se ela achou algo, e o teclado fecha.
                    if !library.searchWithSeries(router.searchQuery).isEmpty {
                        addRecent(router.searchQuery)
                    }
                    focused = false
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(library.series.isEmpty ? "Buscar filmes" : "Buscar filmes e séries")
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
                    .fill(focused ? Color.otaFill2 : Color.otaFill)
            )
            .overlay(
                // box-shadow: 0 0 0 2px vermelho (anel por fora da caixa)
                RoundedRectangle(cornerRadius: OTALayout.radius + 2, style: .circular)
                    .strokeBorder(Color.vermelho, lineWidth: 2)
                    .padding(-2)
                    .opacity(focused ? 1 : 0)
                    .allowsHitTesting(false)
            )
            .animation(.cssEase(0.2), value: focused)

            // "Limpar" aparece com qualquer texto (mesmo só espaços, como no web).
            if !router.searchQuery.isEmpty {
                OTALinkButton("Limpar") {
                    router.searchQuery = ""
                    focused = true
                }
            }
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    // MARK: Resultado

    @ViewBuilder
    private var results: some View {
        let query = router.searchQuery
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            SearchBrowse(onPickRecent: { text in
                router.searchQuery = text
                addRecent(text)
            })
        } else {
            let hits = library.searchWithSeries(query)
            if hits.isEmpty {
                // "Limpar busca" faz o mesmo que o "Limpar" do campo: esvazia e foca.
                ScreensNoResults(
                    title: "Nada encontrado para \u{201C}\(trimmed)\u{201D}",
                    message: "Tente o nome de um ator, de um diretor ou um gênero, como \u{201C}Aventura\u{201D}.",
                    icon: .search,
                    buttonTitle: "Limpar busca",
                    action: {
                        router.searchQuery = ""
                        focused = true
                    }
                )
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(OTAFormat.plural(hits.count, "resultado", "resultados"))
                        .font(.ui(16, .medium))
                        .foregroundStyle(Color.cinza)
                        .screensLineBox(1.45, 16)
                        .padding(.horizontal, OTALayout.gutter)
                        .padding(.bottom, 14)
                    ScreensPosterGrid(items: hits, onPosterTap: { _ in
                        addRecent(router.searchQuery)
                    })
                }
            }
        }
    }
}

// MARK: - Consulta vazia: "Buscas recentes" + "Navegar por gênero" + "Sem ideia do que ver?"

struct SearchBrowse: View {
    let onPickRecent: (String) -> Void

    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var router: Router
    @EnvironmentObject var session: SessionStore
    @Environment(\.metrics) var metrics
    /// Muda depois de "Limpar" (a lista vem do aparelho, `cine.recent.<userId>`).
    @State private var recentsVersion = 0
    /// Depois de "Limpar", o VoiceOver vai para "Navegar por gênero" (no toque).
    @AccessibilityFocusState private var genresHeadFocused: Bool

    init(onPickRecent: @escaping (String) -> Void) {
        self.onPickRecent = onPickRecent
    }

    var body: some View {
        let layout = ScreensGridMath.genreColumns(screenWidth: metrics.width)
        let columns = Array(repeating: GridItem(.fixed(layout.width), spacing: OTALayout.gap, alignment: .top),
                            count: layout.count)
        let covers = SearchGenreCovers.pick(library.allGenres)
        let _ = recentsVersion
        let recents = LocalPrefs.recentSearches(userId: session.user?.id)
        VStack(alignment: .leading, spacing: 0) {
            if !recents.isEmpty {
                recentSection(recents)
            }

            Text("Navegar por gênero")
                .font(.ui(20, .bold))
                .tracking(-0.24)
                .foregroundStyle(Color.gelo)
                .screensLineBox(1.25, 20)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($genresHeadFocused)

            LazyVGrid(columns: columns, alignment: .leading, spacing: OTALayout.gap) {
                ForEach(library.allGenres) { genre in
                    SearchGenreTile(genre: genre, cover: covers[genre.name], width: layout.width)
                }
            }
            .padding(.horizontal, OTALayout.gutter)

            SearchSurpriseCard()
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 34)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// `.recent__head` (margem 0 20 12: "Buscas recentes" e "Limpar" nas pontas) e as pílulas
    /// `.pills.recent` (padding 0 20, 28 embaixo; cada uma numa linha, com reticências).
    private func recentSection(_ recents: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Buscas recentes")
                    .font(.ui(20, .bold))
                    .tracking(-0.24)
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                    .screensLineBox(1.25, 20)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                OTALinkButton("Limpar") {
                    LocalPrefs.clearRecentSearches(userId: session.user?.id)
                    recentsVersion += 1
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        genresHeadFocused = true
                    }
                }
                .accessibilityLabel("Limpar buscas recentes")
            }
            // A linha tem a altura do `.linkbtn` do web (15 × 1,45 + 6 + 6), com o título no meio.
            .frame(minHeight: 33.75)
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 12)

            FlowLayout(spacing: 8, lineSpacing: 8, alignment: .leading) {
                ForEach(recents, id: \.self) { text in
                    SearchRecentPill(text: text) { onPickRecent(text) }
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 28)
        }
    }
}

/// `.pill` de uma busca recente: altura 40, padding 0 16, cápsula `--fill`, 600 15 gelo,
/// uma linha só com reticências (no máximo a largura da linha); toque .95.
struct SearchRecentPill: View {
    let text: String
    let action: () -> Void

    init(text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.ui(15, .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(Color.gelo)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(Color.otaFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
    }
}

/// A imagem de cada gênero sem repetir filme: o primeiro que nenhum bloco anterior usou (se todos
/// já foram usados, o primeiro do gênero).
enum SearchGenreCovers {
    static func pick(_ genres: [GenreGroup]) -> [String: BaseItem] {
        var used = Set<String>()
        var out: [String: BaseItem] = [:]
        for g in genres {
            guard let m = g.items.first(where: { !used.contains($0.id) }) ?? g.items.first else { continue }
            used.insert(m.id)
            out[g.name] = m
        }
        return out
    }
}

/// `.genretile` (v40): 16:9, raio 14, fundo breu-3, imagem larga @640, degradê de baixo e, embaixo
/// à esquerda, o nome (700 18) e "12 filmes". Toque .97 e abre a grade do gênero.
struct SearchGenreTile: View {
    let genre: GenreGroup
    let cover: BaseItem?
    let width: CGFloat

    @EnvironmentObject var session: SessionStore
    @EnvironmentObject var router: Router

    init(genre: GenreGroup, cover: BaseItem?, width: CGFloat) {
        self.genre = genre
        self.cover = cover
        self.width = width
    }

    private var imageURL: URL? {
        guard let cover else { return nil }
        return session.client?.wideURL(cover, maxWidth: 640)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        let count = OTAFormat.plural(genre.items.count, "filme", "filmes")
        Button {
            router.openGrid(.genero(genre.name))
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.breu3
                RemoteImage(url: imageURL, mode: .fill(.center), fade: 0.5, curve: Animation.cssEase)
                LinearGradient(stops: [
                    .init(color: Color(rgba: 11, 9, 10, 0.9), location: 0),
                    .init(color: Color(rgba: 11, 9, 10, 0.15), location: 0.7),
                ], startPoint: .bottom, endPoint: .top)
                .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(genre.name)
                        .font(.ui(18, .bold))
                        .tracking(-0.27)
                        .foregroundStyle(Color.gelo)
                        .multilineTextAlignment(.leading)
                        .screensLineBox(1.2, 18)
                    Text(count)
                        .font(.ui(13, .medium))
                        .foregroundStyle(Color(rgba: 238, 240, 248, 0.75))
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.pressTile)
        .accessibilityLabel(genre.name + ", " + count)
    }
}

/// `.surprise.board`: margem 34 em cima, padding 22, raio 22, título Anton 30.4/.95,
/// texto 600 e o botão escuro "Sortear um filme" na largura toda (no iPhone ele quebra a linha).
struct SearchSurpriseCard: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var router: Router

    init() {}

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Text("SEM IDEIA DO QUE VER?")
                    .font(.anton(30.4))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .screensAntonBox(0.95, 30.4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 6)
                    .accessibilityLabel("Sem ideia do que ver?")
                Text("Eu sorteio um filme que você ainda não viu.")
                    .font(.ui(16, .semibold))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .screensLineBox(1.45, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
            OTAButton("Sortear um filme", icon: .shuffle, kind: .dark, width: .infinity) {
                if let pick = library.randomPick() {
                    router.openMovie(pick.id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(BoardBackground())
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .circular))
    }
}
