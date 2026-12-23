import SwiftUI

// Menu do avatar (home.md §3.5 e telas.md §7). Só existe enquanto
// `router.isAvatarMenuOpen`; o RootView entrega a tela inteira alinhada em .topTrailing
// (ignorando a área segura de cima). Toque fora fecha o menu sem engolir o toque
// (gesto simultâneo no conteúdo e na barra de abas; ver MainShell).
//
// Painel: 10 pt abaixo do avatar, encostado à direita (margem 20), min-width 230,
// rgba(30,23,25,.92) + blur + borda --linha + raio 16 + padding 6 + sombra 0 22 60.
// Entra com `pop .22s --ease` (opacidade 0, escala .96, 4 pt acima); some sem animação.

struct AvatarMenu: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var shown = false

    /// Avatar: topo da barra (10 + safe-top) + 1 (centrado na linha de 38) + 36 de altura;
    /// o painel fica 10 abaixo.
    private var panelTop: CGFloat { metrics.safeTop + 10 + 1 + 36 + 10 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        VStack(alignment: .leading, spacing: 0) {
            // min-width 230 (menos o padding de 6 dos dois lados)
            Color.clear.frame(width: 218, height: 0)

            Text("Conectado como " + session.userName)
                .font(.ui(13))
                .foregroundStyle(Color.cinza)
                .homeLineBox(1.45, fontSize: 13)
                .padding(.vertical, 8)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Diário de canhotos (recursos.md §5.2): primeiro item, como no site.
            AvatarMenuItem(title: CasaTexto.meuDiario) {
                app.router.push(.diario)
            }
            // Caderno de falas (recursos.md §6), logo depois, como no site.
            AvatarMenuItem(title: FalasTexto.titulo) {
                app.router.push(.falas)
            }
            // Comunidade (recursos.md §11.4): só com a API e para quem não está oculto.
            if comunidade.disponivel {
                AvatarMenuItem(title: ComunidadeTexto.titulo) {
                    app.router.push(.comunidade)
                }
            }
            // Feito em casa (recursos.md §14 e §15) e Painel do admin (§12).
            if casa.temAPI == true {
                AvatarMenuItem(title: "Feito em casa") {
                    app.router.push(.dublagens)
                }
            }
            if casa.souAdmin {
                AvatarMenuItem(title: "Painel") {
                    app.router.push(.painel)
                }
            }
            // Pedidos (recursos.md §9.1): "Pedir um filme"; o admin vê "Pedidos (3)". Só com a API.
            if casa.temAPI == true {
                AvatarMenuItem(title: PedidosTexto.menu(admin: casa.souAdmin,
                                                        abertos: PedidosStore.abertos(casa.pedidos))) {
                    app.router.push(.pedidos)
                }
            }
            // Só o administrador procura filmes novos: a convidada (isAdmin == false) não vê.
            if !session.isGuest {
                AvatarMenuItem(title: "Procurar filmes novos") {
                    app.refreshLibrary()
                }
            }
            AvatarMenuItem(title: "Sair") {
                app.logout()
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(6)
        .otaPanel(cornerRadius: 16)
        // toques dentro do painel não fecham o menu (o fundo do painel não recebe toques)
        .contentShape(shape)
        .onTapGesture {}
        .scaleEffect(shown ? 1 : 0.96)
        .offset(y: shown ? 0 : -4)
        .opacity(shown ? 1 : 0)
        .padding(.top, panelTop)
        .padding(.trailing, OTALayout.gutter)
        .onAppear {
            if reduceMotion {
                shown = true
            } else {
                withAnimation(.otaEase(0.22)) { shown = true }
            }
        }
    }
}

/// Botão do menu: largura toda, alinhado à esquerda, padding 11/14, raio 10, 15pt gelo;
/// fundo --fill enquanto pressionado.
private struct AvatarMenuItem: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.ui(15))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .homeLineBox(1.45, fontSize: 15)
                .padding(.vertical, 11)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
        }
        .buttonStyle(AvatarMenuItemStyle())
    }
}

private struct AvatarMenuItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 10, style: .circular)
                    .fill(configuration.isPressed ? Color.otaFill : Color.clear)
            )
    }
}
