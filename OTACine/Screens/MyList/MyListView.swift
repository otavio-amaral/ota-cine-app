import SwiftUI

/// Minha lista (telas.md §5): os favoritos do Jellyfin na ordem da biblioteca.
/// Atualiza na hora quando um favorito é ligado/desligado (`library.myList`).
struct MyListView: View {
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
                MyListContent(items: library.myList)
                    .otaPageFadeIn()
                    .modifier(ScreensTabRefade(tab: .lista))
            }
        }
        .task { await library.ensureLoaded() }
    }
}

/// Cabeçalho "Minha lista" (+ "{n} filme(s) guardado(s)" se houver), grade ou estado vazio, rodapé.
struct MyListContent: View {
    let items: [BaseItem]

    @EnvironmentObject var router: Router
    @Environment(\.metrics) var metrics

    init(items: [BaseItem]) {
        self.items = items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScreensPageHeader(
                title: "Minha lista",
                subtitle: items.isEmpty ? nil : OTAFormat.plural(items.count, "filme guardado", "filmes guardados")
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
                ScreensPosterGrid(items: items)
            }

            OTAFooter()
            Color.clear.frame(height: metrics.contentBottomPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, metrics.pageTopPadding)
    }
}
