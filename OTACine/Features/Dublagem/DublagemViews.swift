import SwiftUI

// "Feito em casa": a lista (`#/dublagens`), a página de uma dublagem e as seções da Início e da
// página do filme (spec/recursos.md §14 e §15).

// MARK: - Fora da tela

/// Chama `acao` quando outra aba, o player ou o canal cobre a página: as abas ficam vivas, então o
/// `onDisappear` não vem.
private struct DublagemForaDaTela: ViewModifier {
    let acao: () -> Void

    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher
    @Environment(\.pageTab) private var tab

    func body(content: Content) -> some View {
        content
            .onChange(of: router.tab) { _, nova in
                if nova != tab { acao() }
            }
            .onChange(of: playback.request != nil) { _, aberto in
                if aberto { acao() }
            }
    }
}

extension View {
    func dublagemForaDaTela(_ acao: @escaping () -> Void) -> some View {
        modifier(DublagemForaDaTela(acao: acao))
    }
}

// MARK: - Página de uma dublagem

/// `#/dublagem/<id>[/falas|/gravar]`.
struct DublagemPagina: View {
    let id: String
    let tela: DublagemTela

    private enum Fase: Equatable {
        case carregando
        case sumiu
        case offline
        case pronta(DublagemCena)
    }

    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var fase: Fase = .carregando
    /// Muda quando a cena que veio do servidor é outra: a tela recomeça dela.
    @State private var versao = 0
    @State private var tentativa = 0
    @State private var confirmar = false

    var body: some View {
        ScrollViewReader { rolagem in
            OTAScrollView {
                VStack(spacing: 0) {
                    conteudo(rolagem)
                    Color.clear.frame(height: metrics.contentBottomPadding)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .task(id: tentativa) { await carregar() }
        .confirmationDialog("Apagar esta cena?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { apagar() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("As vozes gravadas vão junto. Não dá para desfazer.")
        }
    }

    @ViewBuilder
    private func conteudo(_ rolagem: ScrollViewProxy) -> some View {
        switch fase {
        case .carregando:
            LoadingSkeleton(kind: .grid)
        case .offline:
            OfflineCard(onRetry: {
                fase = .carregando
                tentativa += 1
            })
        case .sumiu:
            DublagemVazio(titulo: "Essa cena não existe mais.",
                          texto: "Quem criou apagou, ou ainda não chamou ninguém.") {
                DublagemBotao(titulo: "Ver as cenas da casa", estilo: .branco, margem: 24) {
                    router.replaceTop(with: .dublagens)
                }
            }
            .padding(.top, metrics.pageTopPadding)
        case .pronta(let d):
            VStack(spacing: 0) {
                telaDa(d, rolagem)
                    .id(versao)
                OTAFooter()
            }
            .padding(.top, metrics.pageTopPadding)
            .otaPageFadeIn()
        }
    }

    @ViewBuilder
    private func telaDa(_ d: DublagemCena, _ rolagem: ScrollViewProxy) -> some View {
        switch d.estado {
        case .preparando:
            preparando(d)
        case .erro:
            naoSeparou(d)
        case .roteiro:
            switch qual(d) {
            case .falas:
                DublagemFalasView(cena: d, store: dublagem) { confirmar = true }
            case .gravar:
                DublagemGravarView(cena: d, store: dublagem) {
                    withAnimation(reduceMotion ? nil : Animation.otaEase(0.4)) {
                        rolagem.scrollTo(DublagemGravarView.ancora, anchor: .center)
                    }
                }
            case .cena:
                DublagemCenaView(cena: d, store: dublagem) { confirmar = true }
            }
        }
    }

    /// A tela pedida, se esta pessoa pode; um rascunho meu abre no roteiro.
    private func qual(_ d: DublagemCena) -> DublagemTela {
        switch tela {
        case .falas:
            return d.minha ? .falas : .cena
        case .gravar:
            return DublagemConta.minhasFalas(d, dublagem.meuId).isEmpty ? .cena : .gravar
        case .cena:
            return d.minha && !d.chamada && d.mix == nil ? .falas : .cena
        }
    }

    private func preparando(_ d: DublagemCena) -> some View {
        VStack(spacing: 14) {
            PlayerSpinner(reduceMotion: reduceMotion)
                .frame(width: 44, height: 44)
                .padding(.bottom, 6)
            Text("Separando a cena")
                .font(.ui(33.6, .bold))
                .tracking(-1.18)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            Text("Recortando \(d.filme.isEmpty ? "o filme" : d.filme) e tirando as vozes. Pode sair daqui, ela fica guardada.")
                .font(.ui(16))
                .foregroundStyle(Color.cinza)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, minHeight: metrics.height * 0.6)
    }

    private func naoSeparou(_ d: DublagemCena) -> some View {
        DublagemVazio(titulo: "Não consegui separar esta cena.",
                      texto: "Abra o filme, pause no mesmo ponto e tente de novo.") {
            DublagemBotao(titulo: "Abrir o filme", estilo: .branco) { DublagemPagina.abrirFilme(d, router) }
            if d.minha {
                DublagemBotao(titulo: "Apagar") { confirmar = true }
            }
        }
    }

    @MainActor
    static func abrirFilme(_ d: DublagemCena, _ router: Router) {
        if let sid = d.serieId {
            router.openSeries(sid)
        } else {
            router.openMovie(d.itemId)
        }
    }

    // MARK: Carga

    /// Busca a cena (de novo a cada vez que a página volta) e espera o preparo.
    @MainActor
    private func carregar() async {
        while !Task.isCancelled {
            do {
                let d = try await dublagem.cena(id)
                if Task.isCancelled { return }
                if fase != .pronta(d) {
                    versao += 1
                    fase = .pronta(d)
                }
                guard d.estado == .preparando else { return }
            } catch {
                if Task.isCancelled { return }
                let e = error as? CasaAPIError
                if e == .login || e == .cancelado { return }
                if case .http(let n, _)? = e, n == 404 || n == 400 {
                    fase = .sumiu
                    return
                }
                // Já tem algo na tela: fica como está (e o preparo pergunta de novo).
                guard case .pronta(let d) = fase else {
                    fase = .offline
                    return
                }
                guard d.estado == .preparando else { return }
            }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
    }

    private func apagar() {
        Task {
            if await dublagem.apagar(id) { router.replaceTop(with: .dublagens) }
        }
    }
}

// MARK: - "Feito em casa" (lista)

/// "Feito em casa" (`#/dublagens`): dublagens e bolões.
struct FeitoEmCasaView: View {
    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var bolao: BolaoStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics

    @State private var chegou = false
    @State private var offline = false
    @State private var tentativa = 0

    var body: some View {
        OTAScrollView {
            VStack(spacing: 0) {
                if offline {
                    OfflineCard(onRetry: {
                        offline = false
                        tentativa += 1
                    })
                } else if !chegou {
                    LoadingSkeleton(kind: .grid)
                } else {
                    pagina
                        .padding(.top, metrics.pageTopPadding)
                        .otaPageFadeIn()
                }
                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            .frame(maxWidth: .infinity)
        }
        .task(id: tentativa) { await carregar() }
    }

    @MainActor
    private func carregar() async {
        await library.ensureLoaded()
        await dublagem.carregar(forcar: true)
        await bolao.carregar(forcar: true)
        if Task.isCancelled { return }
        chegou = dublagem.carregou || bolao.carregou
        offline = !chegou
    }

    @ViewBuilder
    private var pagina: some View {
        let cenas = DublagemConta.ordem(dublagem.cenas, dublagem.meuId)
        let boloes = bolao.lista
        VStack(alignment: .leading, spacing: 0) {
            ScreensPageHeader(title: DublagemTexto.feitoEmCasa, subtitle: nil)
            if cenas.isEmpty && boloes.isEmpty {
                DublagemVazio(titulo: "Nada por aqui ainda",
                              texto: "Pause um filme e toque em Esta cena para dublar o que acabou de passar ou fazer uma pergunta para a casa.") {
                    DublagemBotao(titulo: "Escolher um filme", estilo: .branco, margem: 24) { router.goHome() }
                }
            }
            if !cenas.isEmpty {
                bloco("Cenas dubladas") {
                    ForEach(cenas) { d in DublagemCartao(cena: d) }
                }
            }
            if !boloes.isEmpty {
                bloco("Bolões") {
                    ForEach(boloes) { b in BolaoCartao(resumo: b) }
                }
            }
            if !cenas.isEmpty || !boloes.isEmpty {
                Text("Para fazer mais: pause um filme e toque em Esta cena.")
                    .font(.ui(16))
                    .foregroundStyle(Color.cinza)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.top, 28)
            }
            OTAFooter()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bloco<C: View>(_ titulo: String, @ViewBuilder _ cartoes: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ShelfHeader(titulo)
            cartoes()
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, 32)
    }
}

// MARK: - Início e página do filme

/// Uma cena ou um bolão na mesma fileira.
private enum FeitoEmCasaItem: Identifiable {
    case cena(DublagemCena)
    case bolao(BolaoResumo)

    var id: String {
        switch self {
        case .cena(let d): return "d-" + d.id
        case .bolao(let b): return "b-" + b.chave
        }
    }
}

private struct FeitoEmCasaItemView: View {
    let item: FeitoEmCasaItem

    var body: some View {
        switch item {
        case .cena(let d): DublagemCartao(cena: d)
        case .bolao(let b): BolaoCartao(resumo: b)
        }
    }
}

/// Seção de dublagens e bolões da Início (`homeCenas`).
struct FeitoEmCasaInicio: View {
    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var bolao: BolaoStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    var body: some View {
        // A altura zero mantém a busca viva enquanto não há nada para mostrar.
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
            if casa.temAPI == true { secao }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: FeitoEmCasaCarga(api: casa.temAPI == true, revisao: library.revision, item: "")) {
            await FeitoEmCasaCarga.buscar(casa, dublagem, bolao)
        }
    }

    @ViewBuilder
    private var secao: some View {
        let grande = DublagemConta.estreia(dublagem.cenas)
        let itens = fileira(sem: grande)
        if grande != nil || !itens.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ShelfHeader(DublagemTexto.feitoEmCasa, onTap: { router.push(.dublagens) })
                    .padding(.horizontal, OTALayout.gutter)
                if let grande {
                    DublagemCartao(cena: grande, grande: true, altura: min(metrics.height * 0.56, 540))
                        .padding(.horizontal, OTALayout.gutter)
                }
                if !itens.isEmpty {
                    ShelfRow {
                        ForEach(itens) { i in
                            FeitoEmCasaItemView(item: i)
                                .frame(width: (metrics.width * 0.82).rounded())
                        }
                    }
                }
            }
            .padding(.top, 40)
            .otaPageFadeIn()
        }
    }

    private func fileira(sem grande: DublagemCena?) -> [FeitoEmCasaItem] {
        let cenas = DublagemConta.ordem(dublagem.cenas.filter { $0.id != grande?.id }, dublagem.meuId)
        var l: [FeitoEmCasaItem] = cenas.prefix(6).map { FeitoEmCasaItem.cena($0) }
        // Só os bolões em que ainda tem algo a acontecer.
        l += bolao.lista.filter { $0.faltam > 0 || ($0.palpites > 0 && $0.abertas == 0) }.map { FeitoEmCasaItem.bolao($0) }
        return Array(l.prefix(8))
    }
}

/// O que dispara a busca das seções.
private struct FeitoEmCasaCarga: Hashable {
    let api: Bool
    let revisao: Int
    let item: String

    @MainActor
    static func buscar(_ casa: CasaStore, _ dublagem: DublagemStore, _ bolao: BolaoStore) async {
        guard casa.temAPI == true else { return }
        await dublagem.carregar()
        await bolao.carregar()
    }
}

/// Dublagens e bolões de um filme ou série, na página dele (`#cenasFilme`).
struct FeitoEmCasaDetalhe: View {
    let item: BaseItem

    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var bolao: BolaoStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0)
            if casa.temAPI == true { secao }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: FeitoEmCasaCarga(api: casa.temAPI == true, revisao: library.revision, item: item.id)) {
            await FeitoEmCasaCarga.buscar(casa, dublagem, bolao)
        }
    }

    @ViewBuilder
    private var secao: some View {
        let itens = dublagem.doItem(item).map { FeitoEmCasaItem.cena($0) }
            + bolao.doItem(item).map { FeitoEmCasaItem.bolao($0) }
        if !itens.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ShelfHeader(DublagemTexto.feitoEmCasa)
                ForEach(itens) { i in FeitoEmCasaItemView(item: i) }
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 40)
            .otaPageFadeIn()
        }
    }
}
