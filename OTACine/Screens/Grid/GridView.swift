import SwiftUI

/// Páginas em grade (telas.md §4, T2 e T3): `#/todos`, `#/genero/{g}`, `#/colecao/{key}`.
/// Botão voltar na barra do topo (sem marca), cabeçalho simples ou banner da coleção,
/// as pílulas de "Todos os filmes", a grade de cartazes e o rodapé.
struct GridView: View {
    let kind: GridKind

    @EnvironmentObject private var library: LibraryStore

    init(kind: GridKind) {
        self.kind = kind
    }

    var body: some View {
        OTAScrollView {
            switch library.state {
            case .loading:
                LoadingSkeleton(kind: .grid)
            case .failed:
                OfflineCard(onRetry: { Task { await library.refresh() } })
            case .empty, .ready:
                // Trocar uma pílula muda `todosOptions` e redesenha só a grade e o subtítulo
                // (a view continua a mesma: sem fade de página e sem voltar ao topo).
                GridPageContent(kind: kind, content: library.grid(kind))
                    .otaPageFadeIn()
            }
        }
        .task { await library.ensureLoaded() }
    }
}

/// O conteúdo de uma grade já carregada.
struct GridPageContent: View {
    let kind: GridKind
    let content: GridContent

    @EnvironmentObject var router: Router
    @EnvironmentObject var library: LibraryStore
    @Environment(\.metrics) var metrics
    /// "Mostrar todos" leva o foco do VoiceOver para a pílula "Não vistos".
    @AccessibilityFocusState private var unseenPillFocused: Bool

    init(kind: GridKind, content: GridContent) {
        self.kind = kind
        self.content = content
    }

    private var isTodos: Bool {
        if case .todos = kind { return true }
        return false
    }

    /// Chave da coleção (as lombadas que faltam, recursos.md §9.2, só aparecem na saga).
    private var colecaoKey: String? {
        if case .colecao(let key) = kind { return key }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if content.showsBanner, let collection = content.collection {
                // .page--banner: sem padding no topo, o banner começa sob a status bar.
                GridCollectionBanner(collection: collection)
            } else {
                ScreensPageHeader(title: content.title, subtitle: content.countLabel)
                    .padding(.top, metrics.pageTopPadding)
            }

            if isTodos {
                GridSortBar(unseenFocus: $unseenPillFocused)
            }

            if content.items.isEmpty {
                if content.allSeen {
                    ScreensNoResults(title: "Você já viu todos os filmes",
                                     icon: .check,
                                     buttonTitle: "Mostrar todos",
                                     action: showAll)
                } else {
                    ScreensNoResults(title: "Nada por aqui",
                                     message: "Esta seção ficou vazia.",
                                     icon: .search,
                                     buttonTitle: "Voltar ao início",
                                     action: { router.goHome() })
                }
            } else if let key = colecaoKey {
                // Saga: as partes que faltam no acervo entram apagadas, com o selo "Falta".
                LombadasGrade(chave: key, items: content.items)
            } else {
                ScreensPosterGrid(items: content.items)
            }

            OTAFooter()
            Color.clear.frame(height: metrics.contentBottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Mostrar todos": desliga "Não vistos" e o foco vai para essa pílula.
    private func showAll() {
        var options = library.todosOptions
        options.unseen = false
        library.setTodosOptions(options)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            unseenPillFocused = true
        }
    }
}

// MARK: - Pílulas de "Todos os filmes" (.pills.sortbar)

/// `.pills.sortbar` (telas.md T3.1), margem 0 20 20: **A–Z** ("Ordem alfabética") e **Recentes**
/// se excluem (tocar na que já está ligada não faz nada); **Não vistos** liga e desliga. A escolha
/// fica em `cine.todos` (`library.setTodosOptions`).
struct GridSortBar: View {
    let unseenFocus: AccessibilityFocusState<Bool>.Binding

    @EnvironmentObject var library: LibraryStore

    init(unseenFocus: AccessibilityFocusState<Bool>.Binding) {
        self.unseenFocus = unseenFocus
    }

    var body: some View {
        let options = library.todosOptions
        FlowLayout(spacing: 8, lineSpacing: 8, alignment: .leading) {
            DetailPill(label: "A–Z", selected: options.sort == .az) {
                setSort(.az)
            }
            .accessibilityLabel("Ordem alfabética")
            DetailPill(label: "Recentes", selected: options.sort == .recent) {
                setSort(.recent)
            }
            DetailPill(label: "Não vistos", selected: options.unseen) {
                var next = library.todosOptions
                next.unseen.toggle()
                library.setTodosOptions(next)
            }
            .accessibilityFocused(unseenFocus)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ordenar e filtrar")
    }

    private func setSort(_ sort: TodosOptions.Sort) {
        var next = library.todosOptions
        guard next.sort != sort else { return }
        next.sort = sort
        library.setTodosOptions(next)
    }
}

// MARK: - Banner da coleção (.banner.banner--cta)

/// `.banner.banner--cta` no celular (telas.md T2): altura automática com no mínimo 340 e
/// `padding-top 76 + safe-top`, conteúdo encostado embaixo. Imagem larga do filme mais novo
/// @1920 (50% 25%, fade .7s) e dois degradês; "COLEÇÃO", o título em Anton, "{v} de {n} vistos"
/// (ou "{n} filmes") e o botão branco que leva ao filme da vez (regra do `collapseSagas`):
/// "Continuar o filme N", "Assistir o filme N" ou "Assistir de novo" (filme 1 do começo).
struct GridCollectionBanner: View {
    let collection: MovieCollection

    @EnvironmentObject var session: SessionStore
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var playback: PlaybackLauncher
    @Environment(\.metrics) var metrics

    init(collection: MovieCollection) {
        self.collection = collection
    }

    private var imageURL: URL? {
        guard let newest = collection.newest else { return nil }
        return session.client?.wideURL(newest, maxWidth: 1920)
    }

    /// `sagaCTA(items)`.
    private struct CTA {
        let subtitle: String
        let label: String
        let target: BaseItem
        let fromStart: Bool
    }

    private var cta: CTA? {
        let items = collection.items
        guard let first = items.first else { return nil }
        let seen = items.filter { library.isPlayed($0) }.count
        let subtitle = seen > 0 ? "\(seen) de \(items.count) vistos" : OTAFormat.plural(items.count, "filme", "filmes")
        let t = items.first(where: { $0.resumeSec > 0 }) ?? items.first(where: { !library.isPlayed($0) }) ?? first
        let again = seen == items.count
        let n = (items.firstIndex(where: { $0.id == t.id }) ?? 0) + 1
        let label: String
        if again {
            label = "Assistir de novo"
        } else if t.resumeSec > 0 {
            label = "Continuar o filme \(n)"
        } else {
            label = "Assistir o filme \(n)"
        }
        return CTA(subtitle: subtitle, label: label, target: again ? first : t, fromStart: again)
    }

    var body: some View {
        let action = cta
        VStack(alignment: .leading, spacing: 0) {
            Text("COLEÇÃO")
                .font(.ui(12, .bold))
                .tracking(12 * 0.18)
                .foregroundStyle(Color(rgba: 238, 240, 248, 0.85))
                .screensLineBox(1.45, 12)
                .padding(.bottom, 6)
            Text(collection.name.uppercased())
                .font(.anton(48))
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .screensAntonBox(0.9, 48)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(collection.name)
                .accessibilityAddTraits(.isHeader)
            Text(action?.subtitle ?? collection.countLabel)
                .font(.ui(16, .semibold))
                .foregroundStyle(Color(rgba: 238, 240, 248, 0.85))
                .screensLineBox(1.45, 16)
                .padding(.top, 8)
            if let action {
                OTAButton(action.label, icon: .play, kind: .white) {
                    playback.play(itemId: action.target.id, start: action.fromStart ? 0 : nil,
                                  origin: ToastFocus.collection(collection.key))
                }
                .accessibilityLabel("\(action.label) \u{2013} \(action.target.name)")
                .toastFocusTarget(ToastFocus.collection(collection.key))
                .padding(.top, 14)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, 6)
        .padding(.top, 76 + metrics.safeTop)
        .frame(maxWidth: .infinity, minHeight: 340, alignment: .bottomLeading)
        .background {
            ZStack {
                Color.breu
                RemoteImage(url: imageURL, mode: .fill(UnitPoint(x: 0.5, y: 0.25)), fade: 0.7, curve: Animation.otaEase)
                // As camadas do ::before: a segunda (28deg) fica embaixo da primeira (to top).
                CSSLinearGradient(angle: 28, stops: [
                    .init(color: Color(rgba: 110, 9, 18, 0.85), location: 0),
                    .init(color: Color(rgba: 224, 18, 28, 0.25), location: 0.45),
                    .init(color: Color(rgba: 224, 18, 28, 0), location: 0.70),
                ])
                LinearGradient(stops: [
                    .init(color: Color.breu, location: 0),
                    .init(color: Color(rgba: 14, 11, 12, 0.55), location: 0.40),
                    .init(color: Color(rgba: 14, 11, 12, 0.10), location: 0.75),
                ], startPoint: .bottom, endPoint: .top)
                .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
        }
        .clipped()
        .padding(.bottom, 26)
    }
}
