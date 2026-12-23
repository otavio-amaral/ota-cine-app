import SwiftUI

/// Seção "Na casa" da Início (`homeCasa` do site): até dois cartões de quem está assistindo agora
/// e as resenhas mais novas. Some quando não há nada (ou sem a Comunidade).
struct NaCasaInicio: View {
    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics
    @Environment(\.scenePhase) private var scenePhase

    init() {}

    /// Só lê com a Início à vista e o app na frente (a loja segura a 15 s entre leituras).
    private var aVista: Bool {
        router.tab == .inicio && router.homePath.isEmpty && scenePhase == .active && comunidade.disponivel
    }

    var body: some View {
        let store = comunidade
        VStack(alignment: .leading, spacing: 0) {
            // Sempre presente, para a leitura começar mesmo com a seção vazia.
            Color.clear
                .frame(height: 0)
                .accessibilityHidden(true)
                .task(id: aVista) {
                    guard aVista else { return }
                    await store.atualizarNaCasa()
                }
            if comunidade.disponivel {
                secao
            }
        }
    }

    @ViewBuilder
    private var secao: some View {
        let vivos = comunidade.naCasaVivos
        let resenhas = comunidade.naCasaCartoes
        if !vivos.isEmpty || !resenhas.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ShelfHeader(ComunidadeTexto.naCasa) {
                    router.showRoot(.comunidade)
                }
                .padding(.horizontal, OTALayout.gutter)
                fileira(vivos, resenhas)
            }
            .padding(.top, 40)
        }
    }

    private func fileira(_ vivos: [ComunidadeVivo], _ resenhas: [ComunidadeFeedItem]) -> some View {
        let largura = min(520, (metrics.width * 0.82).rounded())
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(vivos) { v in
                    ComunidadeVivoCartao(vivo: v, largura: largura, esticar: true)
                }
                ForEach(resenhas) { x in
                    ComunidadeResenhaGrande(item: x, largura: largura, linhas: 3, esticar: true)
                }
            }
            // Todos os cartões com a altura do maior.
            .fixedSize(horizontal: false, vertical: true)
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }
}
