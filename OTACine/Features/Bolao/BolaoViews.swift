import SwiftUI

// A página do bolão (`#/bolao/<chave>`) e os palpites que se abrem no fim do filme.

/// Bolão de um filme (`#/bolao/<chave>`).
struct BolaoView: View {
    let chave: String

    private enum Fase {
        case carregando
        case offline
        case pronta([BolaoPergunta])
    }

    @EnvironmentObject private var bolao: BolaoStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    @State private var fase: Fase = .carregando
    @State private var tentativa = 0
    @State private var abrindo = false
    /// Pergunta esperando o "Apagar" do diálogo.
    @State private var paraApagar: String?

    var body: some View {
        OTAScrollView {
            VStack(spacing: 0) {
                conteudo
                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            .frame(maxWidth: .infinity)
        }
        .task(id: tentativa) { await carregar() }
        .confirmationDialog("Apagar esta pergunta?", isPresented: confirmando, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { apagar() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Os palpites vão junto. Não dá para desfazer.")
        }
    }

    private var confirmando: Binding<Bool> {
        Binding(get: { paraApagar != nil }, set: { if !$0 { paraApagar = nil } })
    }

    @ViewBuilder
    private var conteudo: some View {
        switch fase {
        case .carregando:
            LoadingSkeleton(kind: .grid)
        case .offline:
            OfflineCard(onRetry: {
                fase = .carregando
                tentativa += 1
            })
        case .pronta(let qs):
            VStack(spacing: 0) {
                if let primeira = qs.first {
                    pagina(qs, primeira)
                } else {
                    vazio
                }
                OTAFooter()
            }
            .otaPageFadeIn()
        }
    }

    private var vazio: some View {
        ScreensNoResults(title: "Este filme não tem bolão.",
                         message: "Pause o filme e toque em Esta cena para fazer uma pergunta.",
                         buttonTitle: "Feito em casa",
                         action: { router.replaceTop(with: .dublagens) })
            .padding(.top, metrics.pageTopPadding)
    }

    private func pagina(_ qs: [BolaoPergunta], _ f: BolaoPergunta) -> some View {
        let fechadas = qs.filter { $0.palpites == nil }
        let abertas = qs.filter { $0.palpites != nil }
        return VStack(alignment: .leading, spacing: 34) {
            VStack(alignment: .leading, spacing: 0) {
                DublagemVolta(titulo: DublagemTexto.feitoEmCasa, destino: .dublagens)
                DublagemTitulo(titulo: "Bolão de " + f.titulo)
            }
            if !fechadas.isEmpty { fechado(fechadas, f) }
            ForEach(Array(abertas.enumerated()), id: \.element.id) { par in
                aberto(par.element, inicio: Double(par.offset) * 0.4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, metrics.pageTopPadding)
        .padding(.bottom, 34)
        .background(alignment: .top) {
            BolaoFundo(url: bolao.fundo(itemId: f.itemId, chave: f.chave, episodio: f.serieId != nil))
                .frame(height: metrics.height * 0.8)
        }
    }

    private func fechado(_ qs: [BolaoPergunta], _ f: BolaoPergunta) -> some View {
        let quem = BolaoConta.quemPalpitou(qs)
        return VStack(alignment: .leading, spacing: 0) {
            Text(BolaoConta.fechadas(qs.count))
                .font(.ui(27.2, .bold))
                .tracking(-0.8)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            Text((qs.count == 1 ? "Ela aparece" : "Elas aparecem")
                 + " no meio do filme. Os palpites abrem quando você chegar ao fim.")
                .font(.ui(16))
                .foregroundStyle(Color.gelo82)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .padding(.bottom, 20)
            if !quem.isEmpty {
                BolaoBilhetes {
                    ForEach(quem) { p in
                        BolaoBilhete(pessoa: p, nome: DublagemTexto.nome(p, eu: bolao.meuId), texto: nil,
                                     estado: .lacrado)
                    }
                }
                .padding(.bottom, 22)
            }
            FlowLayout(spacing: 12, lineSpacing: 12) {
                DublagemBotao(titulo: f.serieId != nil ? "Ir para a série" : "Ir para o filme", estilo: .branco) {
                    if let s = f.serieId {
                        router.openSeries(s)
                    } else {
                        router.openMovie(bolao.itemAtual(itemId: f.itemId, chave: f.chave))
                    }
                }
                DublagemBotao(titulo: "Já vi, quero abrir", desligado: abrindo) { abrir() }
            }
        }
    }

    private func aberto(_ q: BolaoPergunta, inicio: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BolaoResultadoView(q: q, eu: bolao.meuId, inicio: inicio)
            HStack(spacing: 16) {
                Text((q.minha ? "Pergunta sua" : "Pergunta de " + CasaTexto.nome(q.de?.nome))
                     + ", em " + OTAFormat.clock(q.em))
                    .font(.ui(14))
                    .foregroundStyle(Color.gelo82)
                if q.minha || bolao.souAdmin {
                    DublagemLink(titulo: "Apagar") { paraApagar = q.id }
                }
            }
            .frame(minHeight: 44)
            .padding(.top, 4)
        }
    }

    // MARK: Ações

    @MainActor
    private func carregar() async {
        await library.ensureLoaded()
        do {
            let qs = try await bolao.perguntas(chave)
            if Task.isCancelled { return }
            fase = .pronta(qs)
        } catch {
            if Task.isCancelled { return }
            if let e = error as? CasaAPIError {
                if e == .login || e == .cancelado { return }
                // Servidor sem o recurso: nada por aqui.
                if case .http(404, _) = e {
                    fase = .pronta([])
                    return
                }
            }
            if case .pronta = fase { return }
            fase = .offline
        }
    }

    private func abrir() {
        guard !abrindo, !bolao.emDemo else { return }
        abrindo = true
        Task {
            do {
                _ = try await bolao.abrir(chave)
                await carregar()
            } catch {
                bolao.avisarErro(error)
            }
            abrindo = false
        }
    }

    private func apagar() {
        guard let id = paraApagar else { return }
        paraApagar = nil
        Task {
            do {
                try await bolao.apagar(id)
                await carregar()
            } catch {
                bolao.avisarErro(error)
            }
        }
    }
}

// MARK: - Fim do filme

/// Palpites abertos no fim do filme. Abre numa tela cheia do RootView, que só passa o `bolao`.
struct BolaoFimView: View {
    let resultado: BolaoStore.Resultado

    @EnvironmentObject private var bolao: BolaoStore

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    ForEach(Array(bolao.itensDoFim.enumerated()), id: \.element.id) { par in
                        BolaoResultadoView(q: par.element, eu: bolao.meuId, inicio: Double(par.offset) * 0.4)
                    }
                    DublagemBotao(titulo: "Fechar", estilo: .branco, margem: 28) { bolao.resultado = nil }
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 60)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, minHeight: g.size.height, alignment: .bottomLeading)
            }
        }
        .background {
            ZStack {
                Color(hex: 0x0E0B0C)
                BolaoFundo(url: bolao.fundoDoFim)
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Resultado do bolão")
        .accessibilityAction(.escape) { bolao.resultado = nil }
    }
}
