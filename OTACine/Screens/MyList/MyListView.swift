import SwiftUI

/// Minha lista (telas.md §5): os favoritos do Jellyfin na ordem da biblioteca.
/// Atualiza na hora quando um favorito é ligado/desligado (`library.myListWithSeries`: filmes e
/// depois séries, spec/telas.md T10).
struct MyListView: View {
    @EnvironmentObject private var library: LibraryStore

    init() {}

    var body: some View {
        OTAScrollView {
            switch library.state {
            case .loading:
                LoadingSkeleton(kind: .list)
            case .failed:
                OfflineCard(onRetry: { Task { await library.refresh() } })
            case .empty, .ready:
                MyListContent(items: library.myListWithSeries)
                    .otaPageFadeIn()
                    .modifier(ScreensTabRefade(tab: .lista))
            }
        }
        .task { await library.ensureLoaded() }
    }
}

/// Cabeçalho "Minha lista" (+ "{n} filme(s) guardado(s)" se houver), uma coluna de artes largas com
/// a logo do título e "ano · duração" (`.arts--lista` do v40) ou o estado vazio, rodapé.
struct MyListContent: View {
    let items: [BaseItem]

    @EnvironmentObject var router: Router
    @Environment(\.metrics) var metrics

    init(items: [BaseItem]) {
        self.items = items
    }

    /// "{n} filme(s) guardado(s)"; com alguma série, "{n} título(s) guardado(s)" (web v34).
    private var subtitle: String {
        if items.contains(where: { $0.isSeries }) {
            return OTAFormat.plural(items.count, "título guardado", "títulos guardados")
        }
        return OTAFormat.plural(items.count, "filme guardado", "filmes guardados")
    }

    private var arts: some View {
        let width = max(1, metrics.width - OTALayout.gutter * 2)
        return LazyVStack(alignment: .leading, spacing: HomeArtMath.spacing) {
            ForEach(items) { m in
                HomeArtTile(item: m, width: width, subtitle: m.yearRuntimeLine)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreensPageHeader(
                title: "Minha lista",
                subtitle: items.isEmpty ? nil : subtitle
            )

            if items.isEmpty {
                // .nores.nores--list: padding-top 12vh; o "＋" do texto é o U+FF0B.
                ScreensNoResults(
                    title: "Sua lista está vazia",
                    message: "Toque no \u{FF0B} de um filme para guardar aqui o que você quer ver depois.",
                    topPadding: (metrics.height * 0.12).rounded(),
                    icon: .plus,
                    buttonTitle: "Explorar filmes",
                    action: { router.goHome() }
                )
            } else {
                arts
            }

            OTAFooter()
            Color.clear.frame(height: metrics.contentBottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, metrics.pageTopPadding)
    }
}
