import SwiftUI

// "Esta cena" (`menuCena` do site): com o filme pausado, dublar o que acabou de passar, fazer uma
// pergunta para a casa ou guardar o quadro como imagem.

enum EstaCenaTexto {
    static let titulo = "Esta cena"
}

/// Folhas do botão "Esta cena" do player.
enum FolhaCena: String, Identifiable {
    case menu
    case criar

    var id: String { rawValue }
}

enum EstaCenaOpcao: String, CaseIterable, Identifiable {
    case dublar
    case bolao
    case guardar

    var id: String { rawValue }

    var titulo: String {
        switch self {
        case .dublar: return "Dublar com a casa"
        case .bolao: return "Fazer um bolão"
        case .guardar: return "Guardar como imagem"
        }
    }

    var texto: String {
        switch self {
        case .dublar: return "Os últimos 24 segundos, com as vozes de vocês."
        case .bolao: return "O filme para aqui e pergunta. Os palpites abrem no fim."
        case .guardar: return "O quadro da tela, com a fala se houver."
        }
    }
}

struct EstaCenaSheet: View {
    let opcoes: [EstaCenaOpcao]
    let escolher: (EstaCenaOpcao) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(EstaCenaTexto.titulo)
                    .font(.ui(22, .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 8)
                ForEach(opcoes) { o in
                    botao(o)
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 28)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(320), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
    }

    private func botao(_ o: EstaCenaOpcao) -> some View {
        Button {
            escolher(o)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(o.titulo)
                    .font(.ui(17, .bold))
                    .foregroundStyle(Color.gelo)
                Text(o.texto)
                    .font(.ui(14))
                    .foregroundStyle(Color(rgba: 238, 240, 248, 0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(Color.otaFill))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .circular))
        }
        .buttonStyle(.pressBtn)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - No player

/// Controles do player que somem enquanto a pergunta do bolão está na tela.
struct PlayerSomeNaPergunta: ViewModifier {
    let some: Bool

    func body(content: Content) -> some View {
        content
            .opacity(some ? 0 : 1)
            .allowsHitTesting(!some)
            .accessibilityHidden(some)
    }
}

/// As folhas "Esta cena" e "Criar uma pergunta" do player, e o que cada opção faz.
struct EstaCenaFolhas: ViewModifier {
    @ObservedObject var model: PlayerModel

    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var bolao: BolaoStore
    @EnvironmentObject private var toasts: ToastCenter
    @EnvironmentObject private var router: Router

    /// Escolhida no menu; roda quando a folha termina de descer.
    @State private var escolhida: EstaCenaOpcao?

    private var opcoes: [EstaCenaOpcao] {
        EstaCenaOpcao.allCases.filter { o in
            switch o {
            case .dublar: return dublagem.disponivel
            case .bolao: return bolao.disponivel
            case .guardar: return true
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.folhaCena, onDismiss: { seguir() }) { folha in
                switch folha {
                case .menu:
                    EstaCenaSheet(opcoes: opcoes) { o in
                        escolhida = o
                        model.folhaCena = nil
                    }
                case .criar:
                    criar
                }
            }
    }

    private var criar: some View {
        let player = model
        return BolaoCriarSheet(item: player.item, em: player.posicaoCena, quadro: {
            await player.quadroDaCena()
        })
        .environmentObject(bolao)
    }

    private func seguir() {
        guard let o = escolhida else { return }
        escolhida = nil
        switch o {
        case .guardar:
            model.guardarCena()
        case .bolao:
            guard model.posicaoCena >= 5 else {
                toasts.show("Pause mais para a frente: a pergunta aparece onde o filme parou.")
                return
            }
            model.folhaCena = .criar
        case .dublar:
            let rotas = router
            let player = model
            dublagem.separar(item: player.item, t: player.posicaoCena, audio: player.selection.audio) { [weak player] id in
                player?.close()
                rotas.push(.dublagem(id: id, tela: .falas))
            }
        }
    }
}
