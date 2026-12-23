import SwiftUI
import Combine

// Pacote inicial da casa (spec/recursos.md §0.6): `GET /api/estado` ao entrar, ao voltar para
// a frente e ao puxar para atualizar a Início. Os recursos leem daqui (pessoas, notas,
// Nossa lista, pedidos, convites, tmdb); a Sessão a dois copia pessoas e convites.
// Sem a API (§0.2) tudo fica vazio e os recursos que dependem dela somem sem erro.

@MainActor
final class CasaStore: ObservableObject {
    enum Carga: Sendable {
        case ok
        /// Sem `/api` (endereço sem `/jf`, 404 ou erro de rede).
        case semAPI
        /// Erro do servidor, 401, cancelado ou outra pessoa entrou no meio: fica o que já havia.
        case falhou
    }

    /// nil = ainda não sei; false = sem `/api` (§0.2).
    @Published private(set) var temAPI: Bool?
    /// `{id, nome, admin}` de quem está logado.
    @Published private(set) var eu: CasaPessoa?
    /// As outras pessoas da casa (sem a própria).
    @Published private(set) var pessoas: [CasaPessoa] = []
    /// Notas do curador por chave do filme (§3).
    @Published private(set) var notas: [String: CasaNota] = [:]
    /// Uma lista por par de pessoas (§8).
    @Published private(set) var nossaLista: [CasaNossaLista] = []
    /// Pedidos (§9.1).
    @Published private(set) var pedidos: [CasaPedido] = []
    /// Convites recebidos e ainda válidos (§2.3).
    @Published private(set) var convites: [CasaConvite] = []
    /// O servidor tem `TMDB_KEY` (§9.2).
    @Published private(set) var tmdb = false
    /// Avisos da Comunidade não lidos (§11.3); a ComunidadeStore lê depois de cada pacote.
    @Published private(set) var avisos = 0

    /// Avisa depois de aplicar um pacote novo (os valores já estão trocados).
    let estadoAplicado = PassthroughSubject<Void, Never>()

    private let session: SessionStore
    private let isDemo = DemoMode.isActive
    private var cargaTask: Task<Carga, Never>?
    private var cargaUid: String?

    init(session: SessionStore) {
        self.session = session
    }

    // MARK: Derivados

    /// Administrador segundo a API (só ele escreve notas e marca a cena pós-créditos).
    var souAdmin: Bool { temAPI == true && eu?.admin == true }

    /// Cliente da API de quem está logado (nil sem API, no modo demo ou deslogado).
    var api: CasaAPI? {
        guard !isDemo, temAPI != false, let client = session.client else { return nil }
        return CasaAPI(client: client)
    }

    func nota(_ item: BaseItem) -> CasaNota? {
        notas[item.movieKey]
    }

    /// Nome de alguém da casa pelo id (a própria pessoa incluída).
    func nome(deId id: String) -> String? {
        if let eu, eu.isSame(asUserId: id) { return eu.nome }
        return pessoas.first { $0.isSame(asUserId: id) }?.nome
    }

    /// Lista da Nossa lista com uma pessoa.
    func lista(com pessoaId: String) -> CasaNossaLista? {
        nossaLista.first { $0.com?.isSame(asUserId: pessoaId) == true }
    }

    /// Onde os dois pararam neste filme (0 = do começo), §8.
    func progressoConjunto(chave: String, com pessoaId: String) -> Double {
        guard let l = lista(com: pessoaId), let p = l.progresso[chave], p.seg > 0 else { return 0 }
        return p.seg
    }

    // MARK: Conta e ciclo do app

    func entrouConta() {
        limpar()
        guard !isDemo else { return }
        Task { _ = await self.carregar() }
    }

    func saiuConta() {
        limpar()
    }

    /// De volta para a frente (e o puxar para atualizar da Início).
    func atualizar() async {
        guard !isDemo, session.isLoggedIn else { return }
        _ = await carregar()
    }

    private func limpar() {
        cargaTask = nil
        cargaUid = nil
        temAPI = nil
        eu = nil
        pessoas = []
        notas = [:]
        nossaLista = []
        pedidos = []
        convites = []
        tmdb = false
        avisos = 0
    }

    /// `GET /api/estado` (uma chamada por vez; quem chamar junto espera a mesma).
    @discardableResult
    func carregar() async -> Carga {
        guard !isDemo, let client = session.client else { return .falhou }
        let uid = client.userId
        if let running = cargaTask, cargaUid == uid {
            return await running.value
        }
        let task = Task { await self.buscar(client: client) }
        cargaTask = task
        cargaUid = uid
        let r = await task.value
        if cargaUid == uid { cargaTask = nil }
        return r
    }

    private func buscar(client: JellyfinClient) async -> Carga {
        let uid = client.userId
        guard let api = CasaAPI(client: client) else {
            if session.client?.userId == uid { aplicarSemAPI() }
            return .semAPI
        }
        do {
            let e = try await api.estado()
            guard session.client?.userId == uid else { return .falhou }
            aplicar(e, uid: uid)
            return .ok
        } catch let error as CasaAPIError {
            guard session.client?.userId == uid else { return .falhou }
            switch error {
            case .cancelado, .login:
                return .falhou
            case .http(let code, _) where code != 404:
                return .falhou
            default:
                aplicarSemAPI()
                return .semAPI
            }
        } catch {
            return .falhou
        }
    }

    private func aplicar(_ e: CasaEstado, uid: String?) {
        temAPI = true
        if eu != e.eu { eu = e.eu }
        let outras = e.pessoas.filter { !$0.isSame(asUserId: uid) }
        if pessoas != outras { pessoas = outras }
        if notas != e.notas { notas = e.notas }
        if nossaLista != e.nossaLista { nossaLista = e.nossaLista }
        if pedidos != e.pedidos { pedidos = e.pedidos }
        if convites != e.convites { convites = e.convites }
        if tmdb != e.tmdb { tmdb = e.tmdb }
        if avisos != e.avisos { avisos = e.avisos }
        estadoAplicado.send(())
    }

    private func aplicarSemAPI() {
        temAPI = false
        eu = nil
        pessoas = []
        notas = [:]
        nossaLista = []
        pedidos = []
        convites = []
        tmdb = false
        avisos = 0
        estadoAplicado.send(())
    }

    // MARK: Notas (§3)

    /// Resultado de gravar a nota (os textos de erro dependem do motivo).
    enum NotaGravada: Equatable, Sendable {
        /// Gravou; a nota ficou com algo.
        case salva
        /// Gravou; ficou vazia e o servidor apagou.
        case apagada
        /// 403: só o administrador escreve notas.
        case semPermissao
        case falhou
    }

    /// Editor do curador (só admin): texto (até 280), linha de chegada (até 120, como o site) e
    /// a cena pós-créditos em segundos (nil apaga). Campo vazio apaga o campo.
    func salvarNota(item: BaseItem, texto: String, chegada: String, posCreditos: Double?) async -> NotaGravada {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = chegada.trimmingCharacters(in: .whitespacesAndNewlines)
        var campos: [String: Any] = [:]
        campos["texto"] = t.isEmpty ? (NSNull() as Any) : (String(t.prefix(280)) as Any)
        campos["chegada"] = c.isEmpty ? (NSNull() as Any) : (String(c.prefix(120)) as Any)
        if let p = posCreditos, p.isFinite, p > 0 {
            campos["posCreditos"] = ((p * 10).rounded() / 10) as Any
        } else {
            campos["posCreditos"] = NSNull() as Any
        }
        return await gravarNota(item: item, campos: campos)
    }

    /// "Marcar cena pós-créditos aqui": grava `posCreditos` (segundos com uma casa).
    func marcarPosCreditos(item: BaseItem, segundos: Double) async -> NotaGravada {
        let s = (max(0, segundos) * 10).rounded() / 10
        return await gravarNota(item: item, campos: ["posCreditos": s])
    }

    private func gravarNota(item: BaseItem, campos: [String: Any]) async -> NotaGravada {
        let chave = item.movieKey
        if isDemo {
            // Capturas: grava só na memória.
            var n = notas[chave] ?? CasaNota(autor: eu)
            if let t = campos["texto"] { n.texto = t as? String }
            if let c = campos["chegada"] { n.chegada = c as? String }
            if let p = campos["posCreditos"] { n.posCreditos = p as? Double }
            n.autor = eu ?? n.autor
            notas[chave] = n.vazia ? nil : n
            return n.vazia ? .apagada : .salva
        }
        guard let api, let uid = session.client?.userId else { return .falhou }
        do {
            let nota = try await api.salvarNota(chave: chave, campos: campos, itemId: item.id, titulo: item.name)
            guard session.client?.userId == uid else { return .falhou }
            notas[chave] = nota
            return nota == nil ? .apagada : .salva
        } catch let error as CasaAPIError {
            if case .http(let code, _) = error, code == 403 { return .semPermissao }
            return .falhou
        } catch {
            return .falhou
        }
    }

    // MARK: Nossa lista (§8)

    /// Troca a Nossa lista guardada (quem mexe nela devolve a lista nova).
    func trocarNossaLista(_ listas: [CasaNossaLista]) {
        if nossaLista != listas { nossaLista = listas }
    }

    // MARK: Avisos da Comunidade (§11.3)

    /// Troca o número de avisos não lidos (o ponto da aba Comunidade), quando a Comunidade lê
    /// ou marca os avisos fora do pacote inicial.
    func trocarAvisos(_ n: Int) {
        if avisos != n { avisos = max(0, n) }
    }

    // MARK: Pedidos (§9.1)

    /// Troca os pedidos guardados (`GET /api/pedidos` ou o pedido que um PATCH devolveu).
    func trocarPedidos(_ lista: [CasaPedido]) {
        if pedidos != lista { pedidos = lista }
    }

    // MARK: Modo demo (OTADemoCasa)

    /// Pedidos e o `tmdb` de mentira para as capturas (§9), sem rede.
    func aplicarDemoPedidos(_ lista: [CasaPedido], tmdb: Bool) {
        guard isDemo else { return }
        pedidos = lista
        self.tmdb = tmdb
    }

    /// Pessoas e notas de mentira para as capturas (sem rede).
    func aplicarDemo(eu: CasaPessoa, pessoas: [CasaPessoa], notas: [String: CasaNota],
                     nossaLista: [CasaNossaLista] = []) {
        guard isDemo else { return }
        temAPI = true
        self.eu = eu
        self.pessoas = pessoas
        self.notas = notas
        self.nossaLista = nossaLista
        estadoAplicado.send(())
    }
}
