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
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(abas, id: \.self) { tab in
                TabBarItem(tab: tab,
                           active: router.highlightedTab == tab,
                           ponto: tab == .comunidade && casa.avisos > 0,
                           pequena: abas.count > 3,
                           reduceMotion: reduceMotion) {
                    router.select(tab)
                }
            }
        }
        .padding(5)
        // Layout novo (styles v40): até 420 pt, 12 pt de cada lado.
        .frame(width: max(0, min(420, metrics.width - (abas.count > 3 ? 24 : 40))))
        .otaGlass(Capsule())
    }

    /// Canal só com a API da casa; Comunidade só para quem a vê (§11.0).
    private var abas: [AppTab] {
        AppTab.allCases.filter { t in
            switch t {
            case .canal: return canal.disponivel
            case .comunidade: return comunidade.disponivel
            default: return true
            }
        }
    }
}

private struct TabBarItem: View {
    let tab: AppTab
    let active: Bool
    var ponto = false
    var pequena = false
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                OTAIcon(tab.glyph, size: 24, strokeWidth: CGFloat(active ? 2.3 : 1.9))
                    // Ativa: ícone em vermelho claro e nome em gelo (styles v40).
                    .foregroundStyle(active ? Color(rgba: 255, 90, 98, 1) : Color(rgba: 238, 240, 248, 0.78))
                    .overlay(alignment: .topTrailing) {
                        if ponto {
                            Circle().fill(Color.vermelho).frame(width: 8, height: 8).offset(x: 4, y: -2)
                        }
                    }
                Text(tab.title)
                    .font(.ui(pequena ? 10 : 11, .semibold))
                    .lineLimit(1)
                    // line-height 1.1 → 12,1 pt
                    .frame(height: 12.1)
            }
            .padding(.top, 7)
            .padding(.horizontal, pequena ? 0 : 4)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .foregroundStyle(active ? Color.gelo : Color(rgba: 238, 240, 248, 0.78))
            .background(Capsule().fill(active ? Color.otaFill : Color.clear))
            .contentShape(Capsule())
            .animation(reduceMotion ? nil : Animation.cssEase(0.25), value: active)
        }
        .buttonStyle(.pressTab)
        .accessibilityLabel(ponto ? tab.title + ", avisos novos" : tab.title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
