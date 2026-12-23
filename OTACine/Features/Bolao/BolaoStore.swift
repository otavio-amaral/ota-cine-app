import SwiftUI
import Combine
import UIKit

// Bolão do filme (spec/recursos.md §15): a lista dos filmes com bolão, a pergunta que aparece no
// meio do filme e os palpites que se abrem no fim. A resposta certa nunca chega antes da hora:
// quem guarda é o servidor.

/// O que o bolão pede ao player.
struct BolaoControle {
    /// Pausa o filme (na Sessão a dois, para os dois) e sai da Imagem em imagem.
    let parar: () -> Void
    /// Volta a tocar, se estiver pausado.
    let seguir: () -> Void
    /// Fecha o player e abre a página do bolão desta chave.
    let abrirPagina: (String) -> Void
}

@MainActor
final class BolaoStore: ObservableObject {
    private let session: SessionStore
    private let casa: CasaStore
    private let library: LibraryStore
    private let toasts: ToastCenter
    private let isDemo = DemoMode.isActive

    /// Palpites que se abrem no fim do filme.
    struct Resultado: Identifiable {
        let id = UUID()
        let chave: String
        let titulo: String
    }
    @Published var resultado: Resultado?

    /// `GET /api/bolao`.
    @Published private(set) var lista: [BolaoResumo] = []
    @Published private(set) var carregou = false
    /// Servidor sem este recurso (404): some sem erro.
    @Published private(set) var semRota = false

    // Pergunta na tela do player.
    @Published private(set) var aberta: BolaoPergunta?
    /// Opção tocada (esperando o servidor ou já lacrada).
    @Published private(set) var escolhida: Int?
    /// O palpite foi guardado: mostra o bilhete lacrado.
    @Published private(set) var lacrado = false
    /// O filme seguiu com a pergunta aberta (Sessão a dois): ela vai para o canto.
    @Published private(set) var noCanto = false

    /// Perguntas do resultado na tela, e a imagem de fundo dele.
    private(set) var itensDoFim: [BolaoPergunta] = []
    private(set) var fundoDoFim: URL?

    /// O filme no player.
    private struct Filme {
        let item: BaseItem
        let chave: String
        var qs: [BolaoPergunta] = []
        var t: Double?
        var dur: Double = 0
        var vistas = Set<String>()
    }
    private var filme: Filme?
    private var controle: BolaoControle?
    /// O "E aí?" que espera o resultado fechar.
    private var depoisDoFim: (() -> Void)?
    private var carregadoEm: Date?
    private var carga: Task<Void, Never>?
    /// Perguntas inventadas das capturas.
    private var demo: [BolaoPergunta] = []

    init(session: SessionStore, casa: CasaStore, library: LibraryStore, toasts: ToastCenter) {
        self.session = session
        self.casa = casa
        self.library = library
        self.toasts = toasts
    }

    func entrouConta() { limpar() }
    func saiuConta() { limpar() }

    private func limpar() {
        carga?.cancel()
        carga = nil
        carregadoEm = nil
        lista = []
        carregou = false
        semRota = false
        filme = nil
        controle = nil
        depoisDoFim = nil
        resultado = nil
        itensDoFim = []
        limparPergunta()
    }

    // MARK: Atalhos

    var emDemo: Bool { isDemo }
    var meuId: String? { isDemo ? casa.eu?.id : session.client?.userId }
    var souAdmin: Bool { casa.souAdmin }
    /// O recurso existe neste servidor.
    var disponivel: Bool { casa.temAPI == true && !semRota }

    /// Eu, para o bilhete lacrado.
    var eu: CasaPessoa {
        CasaPessoa(id: meuId ?? "", nome: casa.eu?.nome ?? session.userName)
    }

    /// O filme (ou null) deste bolão no acervo.
    private func doApp(itemId: String, chave: String) -> BaseItem? {
        library.movie(id: itemId) ?? library.movies.first { $0.movieKey == chave }
    }

    func visto(_ x: BolaoResumo) -> Bool {
        guard let m = doApp(itemId: x.itemId, chave: x.chave) else { return false }
        return library.isPlayed(m)
    }

    /// Id do filme no acervo de hoje (o arquivo pode ter sido trocado por um melhor).
    func itemAtual(itemId: String, chave: String) -> String {
        doApp(itemId: itemId, chave: chave)?.id ?? itemId
    }

    /// Fundo do cartão e das telas: a cena do episódio ou o fundo do filme.
    func fundo(itemId: String, chave: String, episodio: Bool) -> URL? {
        guard let client = session.client else { return nil }
        if let m = doApp(itemId: itemId, chave: chave) { return client.wideURL(m, maxWidth: 1280) }
        let caminho = "/Items/" + CasaAPI.segment(itemId) + (episodio ? "/Images/Primary" : "/Images/Backdrop/0")
        return client.url(caminho, [
            URLQueryItem(name: "maxWidth", value: episodio ? "900" : "1280"),
            URLQueryItem(name: "quality", value: "88"),
        ])
    }

    func avisarErro(_ e: Error) {
        if let c = e as? CasaAPIError, c == .login || c == .cancelado { return }
        toasts.show(DublagemTexto.erro(e))
    }

    // MARK: Lista e página

    /// Busca a lista; sem `forcar`, no máximo a cada 10 s.
    func carregar(forcar: Bool = false) async {
        guard !isDemo else { return }
        if casa.temAPI == nil { await casa.carregar() }
        guard casa.temAPI == true, let api = casa.api else { return }
        if !forcar, let em = carregadoEm, Date().timeIntervalSince(em) < 10 { return }
        if let t = carga {
            await t.value
            return
        }
        let uid = session.client?.userId
        let t = Task { @MainActor [weak self] in
            var nova: [BolaoResumo]?
            var sem = false
            do {
                nova = try await api.boloes()
            } catch let e as CasaAPIError {
                if case .http(404, _) = e { sem = true }
            } catch {}
            guard let self, !Task.isCancelled, self.session.client?.userId == uid else { return }
            self.carga = nil
            if let nova {
                if self.lista != nova { self.lista = nova }
                self.semRota = false
                self.carregadoEm = Date()
                self.carregou = true
            } else if sem {
                self.lista = []
                self.semRota = true
                self.carregou = true
            }
        }
        carga = t
        await t.value
    }

    /// Bolões de um filme (pela chave) ou de uma série (pelo id).
    func doItem(_ item: BaseItem) -> [BolaoResumo] {
        lista.filter { x in
            item.isSeries ? DublagemConta.mesmo(x.serieId ?? "", item.id) : x.chave == item.movieKey
        }
    }

    func perguntas(_ chave: String) async throws -> [BolaoPergunta] {
        if isDemo { return demo.filter { $0.chave == chave } }
        if casa.temAPI == nil { await casa.carregar() }
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        return try await api.bolao(chave: chave)
    }

    /// Abre os palpites do filme (quem chama já terminou, ou disse que já viu).
    func abrir(_ chave: String) async throws -> BolaoAbertura {
        guard !isDemo, let api = casa.api else { throw CasaAPIError.semAPI }
        let r = try await api.abrirBolao(chave: chave)
        carregadoEm = nil
        return r
    }

    func apagar(_ id: String) async throws {
        guard !isDemo, let api = casa.api else { throw CasaAPIError.semAPI }
        try await api.apagarBolao(id)
        carregadoEm = nil
        filme?.qs.removeAll { $0.id == id }
    }

    // MARK: No player

    /// Um filme abriu no player: busca as perguntas dele. Se o de antes tinha acabado (emendou no
    /// próximo), os palpites dele abrem e um aviso leva até lá.
    func comecou(item: BaseItem, controle novo: BolaoControle) {
        guard !isDemo else { return }
        let antes = filme
        let chave = item.movieKey
        controle = novo
        limparPergunta()
        var f = Filme(item: item, chave: chave)
        if let antes {
            // O mesmo filme de novo: o que já apareceu não volta a aparecer.
            if antes.chave == chave { f.vistas = antes.vistas } else { emendou(antes) }
        }
        filme = f
        Task {
            guard let l = try? await self.perguntas(chave), self.filme?.chave == chave else { return }
            self.filme?.qs = l
        }
    }

    /// A cada tique do player, só com o filme carregado e sem busca em andamento.
    func tique(t: Double, dur: Double) {
        guard var f = filme else { return }
        let antes = f.t
        f.t = t
        f.dur = dur
        filme = f
        guard aberta == nil,
              let q = BolaoConta.chegou(f.qs, antes: antes, agora: t, vistas: f.vistas) else { return }
        perguntar(q)
    }

    private func perguntar(_ q: BolaoPergunta) {
        filme?.vistas.insert(q.id)
        escolhida = nil
        lacrado = false
        noCanto = false
        aberta = q
        controle?.parar()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// O filme voltou a tocar com a pergunta aberta: na Sessão a dois a outra pessoa pode
    /// continuar antes.
    func tocou() {
        if aberta != nil && !noCanto { noCanto = true }
    }

    private func limparPergunta() {
        if aberta != nil { aberta = nil }
        if escolhida != nil { escolhida = nil }
        if lacrado { lacrado = false }
        if noCanto { noCanto = false }
    }

    private func guardarNoFilme(_ q: BolaoPergunta) {
        guard let i = filme?.qs.firstIndex(where: { $0.id == q.id }) else { return }
        filme?.qs[i] = q
    }

    /// "Voltar ao filme".
    func voltarAoFilme() {
        limparPergunta()
        controle?.seguir()
    }

    /// "Agora não, só quero ver o filme".
    func pular() {
        guard var q = aberta else { return }
        q.pulei = true
        guardarNoFilme(q)
        voltarAoFilme()
        guard !isDemo, let api = casa.api else { return }
        let id = q.id
        Task { try? await api.pularBolao(id) }
    }

    func escolher(_ o: Int) {
        guard !isDemo, let q = aberta, escolhida == nil, let api = casa.api else { return }
        escolhida = o
        Task {
            do {
                let nova = try await api.palpitar(q.id, opcao: o)
                self.guardarNoFilme(nova)
                self.carregadoEm = nil
                guard self.aberta?.id == q.id else { return }
                self.aberta = nova
                self.lacrado = true
            } catch {
                guard self.aberta?.id == q.id else { return }
                if case .http(let n, _)? = error as? CasaAPIError, n == 404 || n == 409 {
                    self.toasts.show("Essa pergunta não vale mais.")
                    self.voltarAoFilme()
                    return
                }
                self.escolhida = nil
                self.avisarErro(error)
            }
        }
    }

    /// Cria a pergunta em `em`; devolve o que deu errado (nil = guardou).
    func criar(item: BaseItem, em: Double, pergunta: String, respostas: [String], certa: Int) async -> String? {
        if let p = BolaoConta.problema(pergunta: pergunta, respostas: respostas, certa: certa) { return p }
        guard !isDemo, let api = casa.api else { return "Não consegui guardar. Tente de novo." }
        let todas = respostas.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let cheias = todas.filter { !$0.isEmpty }
        // A posição da certa entre as preenchidas.
        let posicao = todas.prefix(certa).filter { !$0.isEmpty }.count
        do {
            let q = try await api.criarBolao(item: item, em: (em * 10).rounded(.down) / 10,
                                             pergunta: pergunta.trimmingCharacters(in: .whitespacesAndNewlines),
                                             opcoes: cheias, certa: posicao)
            if filme?.chave == q.chave { filme?.qs.append(q) }
            carregadoEm = nil
            toasts.show("A pergunta está no filme.")
            return nil
        } catch {
            if case .http(_, let codigo)? = error as? CasaAPIError, codigo == "limite" {
                return "Este filme já tem 12 perguntas, o máximo."
            }
            return "Não consegui guardar. Tente de novo."
        }
    }

    // MARK: Fim do filme

    /// O player fechou. Se o filme acabou e tinha bolão, os palpites abrem antes de `depois`
    /// (o "E aí?"); senão `depois` roda já. `podeMostrar`: nada mais tomou a tela.
    func fimDoFilme(podeMostrar: @escaping () -> Bool, depois: @escaping () -> Void) {
        let f = filme
        filme = nil
        controle = nil
        if !isDemo { limparPergunta() }
        guard !isDemo, let f, !f.qs.isEmpty, BolaoConta.acabou(t: f.t, dur: f.dur) else {
            depois()
            return
        }
        let comeco = Date()
        let uid = session.client?.userId
        Task {
            let r = try? await self.abrir(f.chave)
            // O player sai da tela e o aparelho volta a ficar em pé antes.
            let falta = 0.7 - Date().timeIntervalSince(comeco)
            if falta > 0 { try? await Task.sleep(nanoseconds: UInt64(falta * 1_000_000_000)) }
            guard self.session.client?.userId == uid else { return }
            let novas = r?.novas ?? 0
            let l = (r?.itens ?? []).filter { !($0.palpites ?? []).isEmpty }
            guard novas > 0, !l.isEmpty, self.resultado == nil, podeMostrar() else {
                depois()
                return
            }
            self.itensDoFim = l
            self.fundoDoFim = self.fundo(itemId: f.item.id, chave: f.chave, episodio: f.item.isEpisode)
            self.depoisDoFim = depois
            self.resultado = Resultado(chave: f.chave, titulo: f.item.fullName)
        }
    }

    /// O resultado saiu da tela: segue o "E aí?" que esperava.
    func fechouResultado() {
        let depois = depoisDoFim
        depoisDoFim = nil
        depois?()
    }

    /// Passou para o próximo episódio: não atrapalha, só avisa.
    private func emendou(_ f: Filme) {
        guard !f.qs.isEmpty, BolaoConta.acabou(t: f.t, dur: f.dur) else { return }
        Task {
            guard let r = try? await self.abrir(f.chave), r.novas > 0,
                  r.itens.contains(where: { !($0.palpites ?? []).isEmpty }) else { return }
            self.toasts.show("Os palpites do bolão abriram.", actionLabel: "Ver", duration: 9000) { [weak self] in
                self?.controle?.abrirPagina(f.chave)
            }
        }
    }

    // MARK: Capturas

    /// `-OTADemoCasa <modo>` das capturas: preenche a loja com dados de mentira (sem `/api`).
    func aplicarDemo(_ modo: String, item: BaseItem?) {
        guard isDemo, let item, BolaoDemo.modos.contains(modo) else { return }
        demo = BolaoDemo.perguntas(modo, item: item, eu: eu)
        lista = BolaoDemo.resumos(item: item, filmes: library.movies)
        carregou = true
        if modo == "bolaopergunta" {
            aberta = demo.first
        } else if modo == "bolaofim" {
            itensDoFim = demo
            fundoDoFim = fundo(itemId: item.id, chave: item.movieKey, episodio: false)
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.resultado = Resultado(chave: item.movieKey, titulo: item.fullName)
            }
        }
    }
}
