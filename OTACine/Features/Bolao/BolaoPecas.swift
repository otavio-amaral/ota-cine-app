import SwiftUI

// Peças do bolão: o bilhete com a tarja (`.bil`), o resultado de uma pergunta (`.bres`), o fundo
// das telas (`.bfim__bg`) e o cartão de "Feito em casa".

// MARK: - Bilhete

/// O palpite de uma pessoa. A tarja vermelha esconde a resposta; ao abrir, ela sai para a direita.
struct BolaoBilhete: View {
    enum Estado: Equatable {
        /// Fechado.
        case lacrado
        /// Acabou de fechar: a tarja entra pela esquerda.
        case lacrando
        /// Abre depois de `atraso` segundos.
        case abre(certo: Bool, atraso: Double)
    }

    let pessoa: CasaPessoa
    let nome: String
    /// A resposta (nil = lacrado).
    let texto: String?
    let estado: Estado

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// −1: a tarja ainda não chegou; 0: cobrindo; 1: já saiu.
    @State private var tarja: Double

    init(pessoa: CasaPessoa, nome: String, texto: String?, estado: Estado) {
        self.pessoa = pessoa
        self.nome = nome
        self.texto = texto
        self.estado = estado
        var comeco: Double = 0
        if case .abre = estado, DemoMode.isActive { comeco = 1 }
        if estado == .lacrando && !DemoMode.isActive { comeco = -1 }
        _tarja = State(initialValue: comeco)
    }

    private var certo: Bool {
        if case .abre(let ok, _) = estado { return ok }
        return false
    }

    private var tinta: Color { Color(hex: 0x120D0E) }

    var body: some View {
        HStack(spacing: 0) {
            quem
            picote
            resposta
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 460)
        .background(Color.gelo)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .circular))
        .overlay {
            if certo {
                RoundedRectangle(cornerRadius: 14, style: .circular)
                    .stroke(Color.vermelho, lineWidth: 4)
                    .padding(-2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nome + ". " + (texto ?? "Palpite lacrado"))
        .onAppear { animar() }
    }

    private var quem: some View {
        VStack(spacing: 6) {
            ComunidadeAvatar(pessoa: pessoa, size: 30)
            Text(nome)
                .font(.ui(14, .bold))
                .foregroundStyle(tinta)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minWidth: 84, minHeight: 82)
    }

    private var picote: some View {
        BolaoPicote()
            .stroke(Color(rgba: 18, 13, 14, 0.28), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .frame(width: 2)
    }

    private var resposta: some View {
        Text(texto ?? " ")
            .font(.ui(20, .bold))
            .foregroundStyle(texto != nil && !certo ? Color(hex: 0x83797C) : tinta)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay { faixa }
            .clipped()
    }

    private var faixa: some View {
        GeometryReader { g in
            ZStack {
                Color.vermelho
                OTALogo(color: .white, height: 47)
            }
            .rotationEffect(.degrees(!reduceMotion && tarja > 0 ? 5 : 0))
            .offset(x: reduceMotion ? 0 : CGFloat(tarja) * g.size.width * 1.1)
            .opacity(reduceMotion && tarja > 0 ? 0 : 1)
        }
    }

    private func animar() {
        guard !DemoMode.isActive else { return }
        switch estado {
        case .lacrado:
            break
        case .lacrando:
            if reduceMotion {
                tarja = 0
            } else {
                withAnimation(.otaEase(0.5)) { tarja = 0 }
            }
        case .abre(_, let atraso):
            guard tarja < 1 else { return }
            let anima: Animation = reduceMotion ? Animation.linear(duration: 0.01) : Animation.otaEase(0.8)
            withAnimation(anima.delay(atraso)) { tarja = 1 }
        }
    }
}

/// Linha tracejada entre o nome e a resposta.
private struct BolaoPicote: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// Os bilhetes, um embaixo do outro (lado a lado onde couber).
struct BolaoBilhetes<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 460), spacing: 12, alignment: .topLeading)],
                  alignment: .leading, spacing: 12) {
            content
        }
    }
}

// MARK: - Resultado de uma pergunta

struct BolaoResultadoView: View {
    let q: BolaoPergunta
    let eu: String?
    /// Segundos antes do primeiro bilhete abrir.
    var inicio: Double = 0

    var body: some View {
        let palpites = BolaoConta.palpitesEmOrdem(q, eu: eu)
        VStack(alignment: .leading, spacing: 0) {
            Text(q.pergunta)
                .font(.ui(17))
                .foregroundStyle(Color.gelo82)
                .fixedSize(horizontal: false, vertical: true)
            titulo
                .padding(.top, 6)
                .padding(.bottom, 20)
            BolaoBilhetes {
                ForEach(Array(palpites.enumerated()), id: \.offset) { par in
                    BolaoBilhete(pessoa: par.element.de,
                                 nome: DublagemTexto.nome(par.element.de, eu: eu),
                                 texto: q.opcao(par.element.o),
                                 estado: .abre(certo: par.element.o == q.certa,
                                               atraso: inicio + 0.5 + Double(par.offset) * 0.35))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titulo: some View {
        (Text(q.opcao(q.certa) + ". ").fontWeight(.bold)
            + Text(BolaoConta.frase(q, eu: eu)).fontWeight(.medium))
            .font(.ui(27.2))
            .tracking(-0.8)
            .foregroundStyle(Color.gelo)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Fundo

/// A imagem do filme a meia força, sumindo para baixo.
struct BolaoFundo: View {
    let url: URL?

    var body: some View {
        RemoteImage(url: url)
            .opacity(0.5)
            .mask {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .clear, location: 0.96),
                ], startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
    }
}

// MARK: - Cartão

struct BolaoCartao: View {
    let resumo: BolaoResumo

    @EnvironmentObject private var bolao: BolaoStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router

    var body: some View {
        FeitoEmCasaCartao(imagem: bolao.fundo(itemId: resumo.itemId, chave: resumo.chave,
                                              episodio: resumo.serieId != nil),
                          pessoas: Array(resumo.quem.prefix(5)),
                          titulo: resumo.titulo + " tem bolão",
                          texto: BolaoConta.resumo(resumo, visto: bolao.visto(resumo))) {
            router.push(.bolao(chave: resumo.chave))
        }
    }
}
