import SwiftUI

// Barra do topo (home.md §3 e telas.md §1.1). O RootView entrega a tela inteira,
// alinhada no topo e ignorando a área segura de cima.
//
// - Transparente (rolagem ≤ 40): só a sombra em degradê, que desce 40 pt abaixo da barra.
// - Sólida (rolagem > 40): breu 78% + desfoque + linha de 1 pt embaixo; a tinta, a linha e
//   a sombra trocam em .3s, o desfoque liga na hora (backdrop-filter não tem transição).
// - Esquerda: botão voltar (Detalhe e Grade) ou a marca OTA (raízes das abas).
// - Direita: avatar com a inicial, que abre/fecha o menu.

struct TopBar: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var chrome: ChromeState
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var cast: CastController
    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let solid = chrome.isSolid(router.tab)
        // Sólida na cor ambiente da página (tint 78%, telas.md §2.15); fora da Início e do
        // Detalhe, o breu de sempre.
        let tint = chrome.tint(for: router.tab, route: router.currentRoute) ?? AmbientRGB.breu
        let barHeight: CGFloat = 58 + metrics.safeTop
        let fade: Animation? = reduceMotion ? nil : Animation.cssEase(0.3)

        ZStack(alignment: .top) {
            // ::before: degradê preto 55% → 0, cobre a barra e mais 40 pt; não recebe toques.
            LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: barHeight + 40)
                .opacity(solid ? 0 : 1)
                .animation(fade, value: solid)
                .allowsHitTesting(false)

            // Fundo sólido.
            ZStack {
                if !reduceTransparency {
                    BackdropBlur(radius: 22, saturation: 1.8)
                        .opacity(solid ? 1 : 0)
                        .animation(nil, value: solid)
                }
                Rectangle()
                    .fill(tint.color(reduceTransparency ? 0.96 : 0.78))
                    .opacity(solid ? 1 : 0)
                    .animation(fade, value: solid)
                    .animation(reduceMotion ? nil : Animation.otaEase(1.1), value: tint)
            }
            .frame(height: barHeight)
            .overlay(alignment: .bottom) {
                // box-shadow: 0 1px 0 var(--linha) (logo abaixo da barra)
                Rectangle()
                    .fill(Color.linha)
                    .frame(height: 1)
                    .offset(y: 1)
                    .opacity(solid ? 1 : 0)
                    .animation(fade, value: solid)
            }
            .allowsHitTesting(false)

            // A própria barra recebe os toques na sua área (como o <header> fixo do site).
            Color.clear
                .frame(height: barHeight)
                .contentShape(Rectangle())
                .onTapGesture { router.isAvatarMenuOpen = false }
                .accessibilityHidden(true)

            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var content: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                if router.showsBackButton {
                    backButton
                } else {
                    brand
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                // `#castBtn`: só com Chromecast na rede (telas.md §9).
                if cast.showsButton {
                    CastTopButton()
                }
                // Comunidade (recursos.md §11.4): pessoas ao lado do avatar, na Início.
                if comunidade.disponivel && router.tab == .inicio && router.currentRoute != .comunidade {
                    ComunidadeTopoBotao()
                }
                avatar
            }
        }
        .frame(height: 38)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 10 + metrics.safeTop)
        .padding(.bottom, 10)
    }

    // MARK: Peças

    /// `.brand`: logo de 30 pt em vermelho com drop-shadow(0 2px 8px rgba(0,0,0,.35)),
    /// padding 4/2. Leva à Início; na própria Início não faz nada (o hash não muda).
    private var brand: some View {
        Button {
            router.isAvatarMenuOpen = false
            if router.tab != .inicio {
                router.goHome()
            }
        } label: {
            OTALogo(color: .vermelho, height: 30)
                .shadow(color: Color.black.opacity(0.35), radius: 4, x: 0, y: 2)
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressNone)
        .accessibilityLabel("OTA Cine, início")
    }

    /// `#topBack`: círculo de 40 com vidro (rgba(38,29,32,.55) + blur 16) e o chevron de 22.
    private var backButton: some View {
        Button {
            router.isAvatarMenuOpen = false
            router.back()
        } label: {
            ZStack {
                if reduceTransparency {
                    Circle().fill(Color(rgba: 38, 29, 32, 0.92))
                } else {
                    BackdropBlur(radius: 16).clipShape(Circle())
                    Circle().fill(Color(rgba: 38, 29, 32, 0.55))
                }
                OTAIcon(.back, size: 22)
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 40, height: 40)
            .contentShape(Circle())
        }
        .buttonStyle(.pressCirc)
        .accessibilityLabel("Voltar")
    }

    /// `.avatar`: círculo vermelho de 36 com a primeira letra do nome (700 16pt, maiúscula).
    /// Sem escala no toque (o 1.08 do site é só hover). Toque abre/fecha o menu.
    private var avatar: some View {
        let name = session.userName
        let initial = name.isEmpty ? "?" : String(name.prefix(1)).uppercased()
        return Button {
            router.isAvatarMenuOpen.toggle()
        } label: {
            Text(initial)
                .font(.ui(16, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.vermelho))
                .contentShape(Circle())
        }
        .buttonStyle(.pressNone)
        .accessibilityLabel("Conta de " + name)
    }
}
