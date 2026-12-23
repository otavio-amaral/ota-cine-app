import SwiftUI
import Combine

// Dublagem da casa (spec/recursos.md §14).

@MainActor
final class DublagemStore: ObservableObject {
    private let session: SessionStore
    private let casa: CasaStore
    private let library: LibraryStore
    private let toasts: ToastCenter
    private let isDemo = DemoMode.isActive

    /// `GET /api/dublagens`: as cenas que esta pessoa vê, na ordem do servidor.
    @Published private(set) var cenas: [DublagemCena] = []
    /// A lista já veio pelo menos uma vez.
    @Published private(set) var carregou = false
    /// Servidor sem este recurso (404): some sem erro.
    @Published private(set) var semRota = false

    private var carregadoEm: Date?
    private var carga: Task<Void, Never>?
    /// A última carga falhou (a tela "Feito em casa" mostra o cartão de sem conexão).
    private(set) var falhou = false

    init(session: SessionStore, casa: CasaStore, library: LibraryStore, toasts: ToastCenter) {
        self.session = session
        self.casa = casa
        self.library = library
        self.toasts = toasts
    }

    func entrouConta() { limpar() }

    func saiuConta() {
        limpar()
        DublagemArquivos.apagarTudo()
    }

    private func limpar() {
        carga?.cancel()
        carga = nil
        cenas = []
        carregou = false
        semRota = false
        falhou = false
        carregadoEm = nil
    }

    // MARK: Atalhos

    var emDemo: Bool { isDemo }
    /// Id de quem está logado.
    var meuId: String? { isDemo ? casa.eu?.id : session.client?.userId }
    /// O recurso existe neste servidor.
    var disponivel: Bool { casa.temAPI == true && !semRota }
    var souAdmin: Bool { casa.souAdmin }

    /// Quem pode fazer uma voz: eu primeiro, depois a casa.
    var gente: [CasaPessoa] {
        var l: [CasaPessoa] = []
        if let id = meuId { l.append(CasaPessoa(id: id, nome: casa.eu?.nome ?? session.userName)) }
        l.append(contentsOf: casa.pessoas.filter { !$0.isSame(asUserId: meuId) })
        return l
    }

    /// Capa da cena (nas capturas, a imagem larga do filme).
    func capa(_ d: DublagemCena, largura: Int = 1280) -> URL? {
        guard let client = session.client else { return nil }
        if isDemo {
            guard let m = library.movie(id: d.itemId) else { return nil }
            return client.wideURL(m, maxWidth: largura)
        }
        guard d.estado == .roteiro, let token = client.token else { return nil }
        return casa.api?.capaDublagem(d.id, token: token)
    }

    func avisar(_ texto: String) { toasts.show(texto) }

    /// Mostra o erro num toast (sem login o app já cuida).
    func avisarErro(_ e: Error) {
        if let c = e as? CasaAPIError, c == .login || c == .cancelado { return }
        toasts.show(DublagemTexto.erro(e))
    }

    // MARK: Lista

    /// Busca a lista; sem `forcar`, no máximo a cada 15 s.
    func carregar(forcar: Bool = false) async {
        guard !isDemo else { return }
        if casa.temAPI == nil { await casa.carregar() }
        guard casa.temAPI == true, let api = casa.api else { return }
        if !forcar, let em = carregadoEm, Date().timeIntervalSince(em) < 15 { return }
        if let t = carga {
            await t.value
            return
        }
        let uid = session.client?.userId
        let t = Task { @MainActor [weak self] in
            var lista: [DublagemCena]?
            var sem = false
            do {
                lista = try await api.dublagens()
            } catch let e as CasaAPIError {
                if case .http(404, _) = e { sem = true }
            } catch {}
            guard let self, !Task.isCancelled, self.session.client?.userId == uid else { return }
            self.carga = nil
            if let lista {
                if self.cenas != lista { self.cenas = lista }
                self.semRota = false
                self.falhou = false
                self.carregadoEm = Date()
                self.carregou = true
            } else if sem {
                self.cenas = []
                self.semRota = true
                self.falhou = false
                self.carregou = true
            } else {
                self.falhou = true
            }
        }
        carga = t
        await t.value
    }

    /// Algo mudou no servidor: a próxima tela busca a lista de novo.
    func invalidar() { carregadoEm = nil }

    /// Cenas de um filme (pela chave) ou de uma série (pelo id).
    func doItem(_ item: BaseItem) -> [DublagemCena] {
        let l = cenas.filter { d in
            item.isSeries ? DublagemConta.mesmo(d.serieId ?? "", item.id) : d.chave == item.movieKey
        }
        return DublagemConta.ordem(l, meuId)
    }

    // MARK: Uma cena

    func cena(_ id: String) async throws -> DublagemCena {
        if isDemo {
            guard let d = cenas.first(where: { $0.id == id }) else { throw CasaAPIError.http(404, nil) }
            return d
        }
        if casa.temAPI == nil { await casa.carregar() }
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        let d = try await api.dublagem(id)
        guardar(d)
        return d
    }

    /// Troca a cena na lista em memória.
    func guardar(_ d: DublagemCena) {
        guard let i = cenas.firstIndex(where: { $0.id == d.id }) else {
            invalidar()
            return
        }
        if cenas[i] != d { cenas[i] = d }
    }

    func editar(_ id: String, titulo: String, personagens: [DublagemPersonagem],
                falas: [DublagemFala]) async throws -> DublagemCena {
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        let d = try await api.editarDublagem(id, titulo: titulo, personagens: personagens, falas: falas)
        guardar(d)
        return d
    }

    func chamar(_ id: String) async throws {
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        try await api.chamarElenco(id)
        invalidar()
    }

    /// Apaga e avisa; false = não deu.
    func apagar(_ id: String) async -> Bool {
        guard let api = casa.api else { return false }
        do {
            try await api.apagarDublagem(id)
            cenas.removeAll { $0.id == id }
            invalidar()
            toasts.show("Cena apagada.")
            return true
        } catch {
            avisarErro(error)
            return false
        }
    }

    func mandarVoz(cena: String, fala: String, desde: Double, audio: Data) async throws -> DublagemCena {
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        let d = try await api.mandarVoz(cena: cena, fala: fala, desde: desde, audio: audio)
        guardar(d)
        return d
    }

    func ajustarVoz(cena: String, fala: String, ajuste: Double) async throws {
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        try await api.ajustarVoz(cena: cena, fala: fala, ajuste: ajuste)
        invalidar()
    }

    /// Um arquivo da cena no aparelho (baixa na primeira vez).
    func arquivo(cena: String, nome: String, versao: Int? = nil) async throws -> URL {
        let u = DublagemArquivos.destino(cena: cena, nome: nome, versao: versao)
        if DublagemArquivos.existe(u) { return u }
        guard let api = casa.api else { throw CasaAPIError.semAPI }
        try await api.baixarDublagem(cena: cena, nome: nome, versao: versao, para: u)
        return u
    }

    // MARK: Separar a cena (menu "Esta cena" do player)

    /// Os últimos 24 segundos antes de `t`. `abrir` roda no "Abrir agora" do toast.
    func separar(item: BaseItem, t: Double, audio: Int?, abrir: @escaping (String) -> Void) {
        guard !isDemo else { return }
        guard t >= 6 else {
            toasts.show("Assista a um pedaço antes: a cena é o que acabou de passar.")
            return
        }
        guard let api = casa.api else { return }
        let ini = max(0, t - DublagemConta.trecho)
        let dur = min(DublagemConta.trecho, t - ini)
        Task {
            do {
                let d = try await api.criarDublagem(itemId: item.id, ini: ini, dur: dur, audio: audio)
                self.invalidar()
                self.toasts.show("Cena separada. Ela espera por você em Feito em casa, no início.",
                                 actionLabel: "Abrir agora", duration: 9000) { abrir(d.id) }
            } catch let e as CasaAPIError {
                if case .http(_, let codigo) = e, codigo == "ocupado" {
                    self.toasts.show("Já tem cenas sendo separadas. Tente daqui a pouco.")
                } else if case .http(_, let codigo) = e, codigo == "limite" {
                    self.toasts.show("Você já tem 60 cenas. Apague uma para fazer outra.")
                } else {
                    self.avisarErro(e)
                }
            } catch {
                self.avisarErro(error)
            }
        }
    }

    // MARK: Capturas

    /// `-OTADemoCasa <modo>` das capturas: preenche a loja com dados de mentira (sem `/api`).
    func aplicarDemo(_ modo: String, item: BaseItem?) {
        guard isDemo, let item, DublagemDemo.modos.contains(modo) else { return }
        let eu = CasaPessoa(id: casa.eu?.id ?? "demo", nome: casa.eu?.nome ?? session.userName)
        cenas = DublagemDemo.cenas(modo, item: item, eu: eu, filmes: library.movies)
        carregou = true
    }
}
