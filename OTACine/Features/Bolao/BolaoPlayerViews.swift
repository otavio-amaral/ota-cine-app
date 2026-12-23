import SwiftUI
import UIKit

// O bolão dentro do player: a pergunta que para o filme (`.bperg`) e a folha de criar (`.bcria`).

/// A pergunta por cima do vídeo parado. Se o filme seguir (Sessão a dois), ela vai para o canto.
struct BolaoPerguntaView: View {
    let pergunta: BolaoPergunta
    let layout: PlayerLayout

    @EnvironmentObject private var bolao: BolaoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entrou = DemoMode.isActive

    private var baixo: Bool { layout.height <= 460 }
    private var canto: Bool { bolao.noCanto }
    private var folga: CGFloat { min(56, max(20, layout.width * 0.04)) }
    private var vao: CGFloat { baixo || canto ? 12 : 20 }
    private var corpoTitulo: CGFloat {
        baixo || canto ? 22 : min(52.8, max(28.8, layout.width * 0.04))
    }

    var body: some View {
        ZStack {
            fundo
            GeometryReader { g in
                ScrollView(showsIndicators: false) {
                    miolo
                        .frame(maxWidth: 900, alignment: .leading)
                        .frame(maxWidth: .infinity, minHeight: g.size.height, alignment: .bottomLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.top, max(24, layout.safe.top))
            .padding(.leading, max(folga, layout.safe.leading))
            .padding(.trailing, max(folga, layout.safe.trailing))
            .padding(.bottom, max(max(22, folga), layout.safe.bottom))
            .offset(y: entrou || reduceMotion ? 0 : 26)
        }
        .opacity(entrou || reduceMotion ? 1 : 0)
        // Os toques não passam para o vídeo.
        .contentShape(Rectangle())
        .onTapGesture {}
        .onAppear {
            withAnimation(reduceMotion ? nil : Animation.otaEase(0.6)) { entrou = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bolão")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { bolao.voltarAoFilme() }
    }

    @ViewBuilder
    private var fundo: some View {
        if canto {
            LinearGradient(stops: [
                .init(color: Color(rgba: 14, 11, 12, 0.92), location: 0),
                .init(color: Color(rgba: 14, 11, 12, 0), location: 0.75),
            ], startPoint: .bottom, endPoint: .top)
        } else {
            Color(rgba: 14, 11, 12, 0.62)
        }
    }

    @ViewBuilder
    private var miolo: some View {
        if bolao.lacrado {
            lacrado
        } else {
            perguntando
        }
    }

    private func titulo(_ s: String) -> some View {
        Text(s)
            .font(.ui(corpoTitulo, .bold))
            .tracking(-corpoTitulo * (baixo || canto ? 0.02 : 0.035))
            .foregroundStyle(Color.gelo)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var perguntando: some View {
        VStack(alignment: .leading, spacing: vao) {
            HStack(spacing: 10) {
                if let de = pergunta.de { ComunidadeAvatar(pessoa: de, size: 30) }
                Text(CasaTexto.nome(pergunta.de?.nome) + " pergunta")
                    .font(.ui(16, .semibold))
                    .foregroundStyle(Color.gelo)
            }
            .accessibilityElement(children: .combine)
            titulo(pergunta.pergunta)
            opcoes
            DublagemBotao(titulo: "Agora não, só quero ver o filme", desligado: bolao.escolhida != nil) {
                bolao.pular()
            }
        }
    }

    private var opcoes: some View {
        let duas = layout.width >= 640 || baixo
        let coluna = GridItem(.flexible(), spacing: 10, alignment: .top)
        return LazyVGrid(columns: duas ? [coluna, coluna] : [coluna], spacing: 10) {
            ForEach(Array(pergunta.opcoes.enumerated()), id: \.offset) { par in
                BolaoOpcao(texto: par.element, altura: baixo ? 48 : 60,
                           escolhida: bolao.escolhida == par.offset) {
                    bolao.escolher(par.offset)
                }
                .disabled(bolao.escolhida != nil)
            }
        }
    }

    private var lacrado: some View {
        VStack(alignment: .leading, spacing: vao) {
            titulo("Lacrado")
            BolaoBilhete(pessoa: bolao.eu, nome: "Você", texto: nil, estado: .lacrando)
                .frame(maxWidth: 420, alignment: .leading)
            Text(BolaoConta.lacrado(pergunta, opcao: bolao.escolhida ?? pergunta.meu ?? 0, eu: bolao.meuId))
                .font(.ui(16))
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
            DublagemBotao(titulo: "Voltar ao filme", glifo: .ota(.play), estilo: .branco) {
                bolao.voltarAoFilme()
            }
        }
    }
}

private struct BolaoOpcao: View {
    let texto: String
    let altura: CGFloat
    let escolhida: Bool
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Text(texto)
                .font(.ui(18, .bold))
                .foregroundStyle(escolhida ? Color(hex: 0x120D0E) : Color.gelo)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: altura, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .circular)
                    .fill(escolhida ? Color.gelo : Color(rgba: 38, 29, 32, 0.92)))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .circular))
        }
        .buttonStyle(.pressBtn)
        .accessibilityAddTraits(escolhida ? .isSelected : [])
    }
}

// MARK: - Criar

/// "Criar uma pergunta": a pergunta, duas a quatro respostas e qual é a certa.
struct BolaoCriarSheet: View {
    let item: BaseItem
    /// Onde o filme parou.
    let em: Double
    /// O quadro na tela, para a prévia.
    let quadro: () async -> UIImage?

    @EnvironmentObject private var bolao: BolaoStore
    @Environment(\.dismiss) private var dismiss

    @State private var pergunta: String
    @State private var respostas: [String]
    @State private var certa = 0
    @State private var aviso = ""
    @State private var guardando = false
    @State private var foto: UIImage?

    init(item: BaseItem, em: Double, quadro: @escaping () async -> UIImage?) {
        self.item = item
        self.em = em
        self.quadro = quadro
        let demo = DemoMode.isActive
        _pergunta = State(initialValue: demo ? "Quem está mentindo?" : "")
        _respostas = State(initialValue: demo ? ["O professor", "O padrinho", "", ""] : ["", "", "", ""])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Criar uma pergunta")
                    .font(.ui(22, .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                Text("O filme para em \(OTAFormat.clock(em)) e pergunta uma vez para cada pessoa.")
                    .font(.ui(15))
                    .foregroundStyle(Color.cinza)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                BolaoPrevia(foto: foto, pergunta: pergunta, respostas: respostas)
                    .padding(.bottom, 18)
                campoPergunta
                campoRespostas
                Text(aviso)
                    .font(.ui(15))
                    .foregroundStyle(Color.cinza)
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .padding(.top, 12)
                botoes
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .interactiveDismissDisabled(guardando)
        .task { foto = await quadro() }
        .onChange(of: pergunta) { _, _ in aviso = "" }
        .onChange(of: respostas) { _, _ in aviso = "" }
    }

    private var campoPergunta: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Pergunta")
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.gelo)
                .accessibilityHidden(true)
            BolaoCampo(texto: $pergunta, dica: "Quem está mentindo?", limite: BolaoConta.maxPergunta, altura: 48)
                .accessibilityLabel("Pergunta")
        }
        .padding(.bottom, 14)
    }

    private var campoRespostas: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Respostas. Marque a certa.")
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.gelo)
            ForEach(0..<4, id: \.self) { i in
                HStack(spacing: 0) {
                    marca(i)
                    BolaoCampo(texto: $respostas[i], dica: i < 2 ? "Resposta \(i + 1)" : "Mais uma, se quiser",
                               limite: BolaoConta.maxOpcao, altura: 44)
                        .accessibilityLabel("Resposta \(i + 1)")
                }
            }
        }
    }

    private func marca(_ i: Int) -> some View {
        Button {
            certa = i
            aviso = ""
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(certa == i ? Color.vermelho : Color.cinza, lineWidth: 2)
                if certa == i {
                    Circle()
                        .fill(Color.vermelho)
                        .padding(5)
                }
            }
            .frame(width: 22, height: 22)
            .frame(width: 36, height: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressIcon)
        .accessibilityLabel("A resposta \(i + 1) é a certa")
        .accessibilityAddTraits(certa == i ? .isSelected : [])
    }

    private var botoes: some View {
        HStack(spacing: 12) {
            DublagemLink(titulo: "Cancelar") { dismiss() }
                .frame(maxWidth: .infinity)
            DublagemBotao(titulo: "Colocar no filme", estilo: .vermelho, cresce: true, desligado: guardando) {
                guardar()
            }
        }
        .padding(.top, 12)
    }

    private func guardar() {
        guard !guardando else { return }
        guardando = true
        Task {
            let erro = await bolao.criar(item: item, em: em, pergunta: pergunta, respostas: respostas, certa: certa)
            guardando = false
            if let erro {
                aviso = erro
                UIAccessibility.post(notification: .announcement, argument: erro)
            } else {
                dismiss()
            }
        }
    }
}

private struct BolaoCampo: View {
    @Binding var texto: String
    let dica: String
    let limite: Int
    let altura: CGFloat

    var body: some View {
        TextField("", text: $texto, prompt: Text(dica).foregroundColor(Color(hex: 0x94888C)))
            .font(.ui(16))
            .foregroundStyle(Color.gelo)
            .tint(Color.vermelho)
            .submitLabel(.done)
            .padding(.horizontal, 13)
            .frame(height: altura)
            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.otaFill))
            .onChange(of: texto) { _, novo in
                if novo.count > limite { texto = String(novo.prefix(limite)) }
            }
    }
}

/// Como a pergunta vai aparecer, por cima do quadro escurecido.
private struct BolaoPrevia: View {
    let foto: UIImage?
    let pergunta: String
    let respostas: [String]

    private var cheias: [String] {
        let l = respostas.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return l.isEmpty ? ["Resposta 1", "Resposta 2"] : l
    }

    var body: some View {
        let p = pergunta.trimmingCharacters(in: .whitespacesAndNewlines)
        let coluna = GridItem(.flexible(), spacing: 6, alignment: .top)
        VStack(alignment: .leading, spacing: 10) {
            Text(p.isEmpty ? "A sua pergunta" : p)
                .font(.ui(20, .bold))
                .tracking(-0.4)
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [coluna, coluna], spacing: 6) {
                ForEach(Array(cheias.enumerated()), id: \.offset) { par in
                    Text(par.element)
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.gelo)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 9, style: .circular)
                            .fill(Color(rgba: 38, 29, 32, 0.92)))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .bottomLeading)
        .background { imagem }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .circular))
        .accessibilityHidden(true)
    }

    private var imagem: some View {
        ZStack {
            Color.breu
            if let foto {
                // O quadro preenche o cartão sem empurrar o tamanho dele.
                Color.clear
                    .overlay {
                        Image(uiImage: foto)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                Color.black.opacity(0.58)
            }
        }
    }
}
