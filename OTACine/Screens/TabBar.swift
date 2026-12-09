import SwiftUI

// Barra de abas flutuante de vidro (home.md §6, telas.md §1.2). O RootView já alinha
// embaixo, centraliza e aplica `.padding(.bottom, metrics.tabBarBottom)` (max(14, safe-bottom)).
//
// - Pílula de largura min(380, tela − 40), padding 5, gap 2, vidro rgba(34,27,29,.58).
// - Itens: ícone 24 (traço 1,9; ativo 2,3) + rótulo 600 11pt, cor gelo 78%.
// - Ativo: vermelho com fundo rgba(238,240,248,.14); fundo e cor trocam em .25s.
// - No Detalhe e na Grade nenhuma aba fica acesa (router.highlightedTab == nil).
// - Toque: escala .94 sem animação; tocar de novo na aba ativa volta à raiz ou rola ao topo
//   (Router.select + OTAScrollView).

struct TabBar: View {
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                TabBarItem(tab: tab,
                           active: router.highlightedTab == tab,
                           reduceMotion: reduceMotion) {
                    router.select(tab)
                }
            }
        }
        .padding(5)
        .frame(width: max(0, min(380, metrics.width - 40)))
        .otaGlass(Capsule())
    }
}

private struct TabBarItem: View {
    let tab: AppTab
    let active: Bool
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                OTAIcon(tab.glyph, size: 24, strokeWidth: CGFloat(active ? 2.3 : 1.9))
                Text(tab.title)
                    .font(.ui(11, .semibold))
                    .lineLimit(1)
                    // line-height 1.1 → 12,1 pt
                    .frame(height: 12.1)
            }
            .padding(.top, 7)
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .foregroundStyle(active ? Color.vermelho : Color(rgba: 238, 240, 248, 0.78))
            .background(Capsule().fill(active ? Color.otaFill : Color.clear))
            .contentShape(Capsule())
            .animation(reduceMotion ? nil : Animation.cssEase(0.25), value: active)
        }
        .buttonStyle(.pressTab)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
