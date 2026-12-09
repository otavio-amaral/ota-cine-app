import SwiftUI
import Combine

// Pedidos e lombadas (spec/recursos.md §9): a tela "Pedir um filme" (admin: "Pedidos (3)"), a
// faixa "Chegou o filme que você pediu: …" da Início (uma vez por pedido, `cine.pedidosvistos.<uid>`)
// e as partes da saga que faltam no acervo, na grade da coleção (só com `tmdb: true`).
// Os textos são os do site (`cine-capsula/public/casa.js`).

// MARK: - Textos

enum PedidosTexto {
    static let pedirUmFilme = "Pedir um filme"
    static let pedidos = "Pedidos"
    /// Item do menu do avatar: admin "Pedidos (3)" (os que ainda não terminaram), senão "Pedir um filme".
    static func menu(admin: Bool, abertos: Int) -> String {
        guard admin else { return pedirUmFilme }
        return abertos > 0 ? "Pedidos (\(abertos))" : pedidos
    }
    static func subtitulo(admin: Bool, abertos: Int) -> String {
        guard admin else { return "Não achou na Cápsula? Peça aqui." }
        return abertos > 0 ? OTAFormat.plural(abertos, "pedido aberto", "pedidos abertos") : "Tudo em dia"
    }
    // Formulário
    static let titulo = "Título"
    static let ano = "Ano (opcional)"
    static let anoCurto = "Ano"
    static let recado = "Recado (opcional)"
    static let pedir = "Pedir"
    static let semTitulo = "Escreva o título do filme."
    static let anoInvalido = "Escreva o ano com 4 números, como 2021."
    static let muitos = "Você já tem muitos pedidos abertos."
    static let naoMandou = "Não consegui mandar o pedido. Tente de novo."
    static func feito(_ titulo: String) -> String { "Pedido feito: \(titulo)." }
    // Lista
    static let meus = "Meus pedidos"
    static let vazio = "Você ainda não pediu nenhum filme."
    static let abertosTitulo = "Abertos"
    static let resolvidos = "Resolvidos"
    static let nenhum = "Nenhum pedido por enquanto"
    static let nenhumTexto = "Quando alguém pedir um filme, ele aparece aqui."
    static let naoAbriram = "Os pedidos não abriram"
    static let naoAbriramTexto = "O servidor da Cápsula não respondeu. Tente de novo daqui a pouco."
    static let tentar = "Tentar de novo"
    static func pedidoEm(_ data: String) -> String { "pedido em " + data }
    static let resposta = "Resposta:"
    static let respostaCampo = "Resposta (opcional)"
    static let respostaExemplo = "Ex.: chega no fim de semana"
    static let verFilme = "Ver o filme"
    static let cancelarPedido = "Cancelar pedido"
    static let cancelado = "Pedido cancelado."
    static let naoRefez = "Não consegui refazer o pedido."
    static let naoCancelou = "Não consegui cancelar o pedido."
    static let voltouPedido = "Voltou para Pedido."
    static func marcado(_ status: String) -> String { "Marcado: \(PedidosTexto.status(status))." }
    static let respostaGuardada = "Resposta guardada."
    static let naoGuardouResposta = "Não consegui guardar a resposta."
    static let naoMudou = "Não consegui mudar o pedido."
    static func statusDe(_ titulo: String) -> String { "Status de " + titulo }
    /// Os botões do admin.
    static let statusAdmin = ["vou_buscar", "chegou", "nao_achei"]
    /// "Pedido", "Vou buscar", "Chegou", "Não achei".
    static func status(_ s: String) -> String {
        switch s {
        case "vou_buscar": return "Vou buscar"
        case "chegou": return "Chegou"
        case "nao_achei": return "Não achei"
        default: return "Pedido"
        }
    }
    // Faixa da Início
    static let chegouFaixa = "Chegou o filme que você pediu:"
    static func chegouRotulo(_ titulo: String) -> String { chegouFaixa + " " + titulo }
    static let entendi = "Entendi"
    // Lombadas (§9.2)
    static let falta = "Falta"
    static let pedirEste = "Pedir este filme?"
    static let cancelar = "Cancelar"
    static func faltaRotulo(_ titulo: String, _ ano: Int?) -> String {
        let a = ano.map { ", \($0)" } ?? ""
        return titulo + a + ", falta na Cápsula. Pedir este filme?"
    }
    static func jaPediu(_ status: String) -> String {
        "Você já pediu este filme. Status: \(PedidosTexto.status(status))."
    }

    private static let meses = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]

    /// "5 dez" (hora local), como o `dataCurta` do site.
    static func dataCurta(_ iso: String?) -> String? {
        guard let d = CasaLocal.date(iso) else { return nil }
        let c = Calendar.current.dateComponents([.day, .month], from: d)
        let mes = meses[max(0, min(11, (c.month ?? 1) - 1))]
        return "\(c.day ?? 1) \(mes)"
    }
}

// MARK: - Saga (§9.2)

/// Uma parte da saga no TMDB: `{tmdbId, titulo, ano, poster}`.
struct CasaSagaParte: Decodable, Hashable, Identifiable, Sendable {
    let tmdbId: Int
    let titulo: String
    let ano: Int?
    /// Arquivo do pôster no TMDB (sem a barra), para `/api/tmdb-img/<tamanho>/<arquivo>`.
    let poster: String?

    var id: Int { tmdbId }

    init(tmdbId: Int, titulo: String, ano: Int?, poster: String? = nil) {
        self.tmdbId = tmdbId
        self.titulo = titulo
        self.ano = ano
        self.poster = poster
    }

    enum CodingKeys: String, CodingKey {
        case tmdbId, titulo, ano, poster
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tmdbId = c.lenient(Int.self, .tmdbId) ?? Int(c.lenient(String.self, .tmdbId) ?? "") ?? 0
        titulo = c.lenient(String.self, .titulo) ?? ""
        ano = c.lenient(Int.self, .ano) ?? Int(c.lenient(String.self, .ano) ?? "")
        poster = OTAText.nonEmpty(c.lenient(String.self, .poster))
    }
}

/// `GET /api/saga?tmdb=<id>` → `{nome, partes}`.
struct CasaSaga: Decodable, Hashable, Sendable {
    let nome: String
    let partes: [CasaSagaParte]

    init(nome: String, partes: [CasaSagaParte]) {
        self.nome = nome
        self.partes = partes
    }

    enum CodingKeys: String, CodingKey {
        case nome, partes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nome = c.lenient(String.self, .nome) ?? ""
        partes = (c.lenient([FailableDecodable<CasaSagaParte>].self, .partes) ?? []).compactMap { $0.value }
    }
}

extension CasaPedido {
    /// Pedido montado no aparelho (capturas e o pedido refeito pelo "Desfazer").
    init(id: String, de: CasaPessoa?, titulo: String, ano: Int? = nil, recado: String? = nil,
         tmdbId: Int? = nil, status: String = "pedido", resposta: String? = nil,
         criado: String? = nil, atualizado: String? = nil) {
        self.id = id
        self.de = de
        self.titulo = titulo
        self.ano = ano
        self.recado = recado
        self.tmdbId = tmdbId
        self.status = status
        self.resposta = resposta
        self.criado = criado
        self.atualizado = atualizado
    }

    /// Ainda não terminou (`pedido` ou `vou_buscar`).
    var aberto: Bool { status == "pedido" || status == "vou_buscar" }
}

// MARK: - API (§9)

extension CasaAPI {
    /// `GET /api/pedidos` (admin vê todos; as outras pessoas, só os seus).
    func pedidos() async throws -> [CasaPedido] {
        let lista = try await get([FailableDecodable<CasaPedido>].self, "/pedidos")
        return lista.compactMap { $0.value }.filter { !$0.id.isEmpty }
    }

    /// `POST /api/pedidos {titulo, ano?, recado?, tmdbId?}` → `{id}`.
    @discardableResult
    func pedir(titulo: String, ano: Int?, recado: String?, tmdbId: Int?) async throws -> String? {
        var body: [String: Any] = ["titulo": titulo]
        if let ano { body["ano"] = ano } else { body["ano"] = NSNull() }
        if let recado, !recado.isEmpty { body["recado"] = recado } else { body["recado"] = NSNull() }
        if let tmdbId { body["tmdbId"] = tmdbId }
        let data = try await send("POST", "/pedidos", json: body)
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return CasaJSON.string(obj?["id"])
    }

    /// `PATCH /api/pedidos/:id {status, resposta?}` (só admin) → o pedido como ficou.
    /// `resposta` nil não mexe nela; vazia apaga.
    func mudarPedido(id: String, status: String, resposta: String?) async throws -> CasaPedido? {
        var body: [String: Any] = ["status": status]
        if let resposta {
            if resposta.isEmpty { body["resposta"] = NSNull() } else { body["resposta"] = resposta }
        }
        let data = try await send("PATCH", "/pedidos/" + CasaAPI.segment(id), json: body)
        guard let p = try? JSONDecoder().decode(CasaPedido.self, from: data), !p.id.isEmpty else { return nil }
        return p
    }

    /// `DELETE /api/pedidos/:id` (quem pediu, só enquanto `pedido`, ou admin).
    func apagarPedido(id: String) async throws {
        try await send("DELETE", "/pedidos/" + CasaAPI.segment(id))
    }

    /// `GET /api/saga?tmdb=<id>` (404 = sem saga ou sem `TMDB_KEY`).
    func saga(tmdb: Int) async throws -> CasaSaga {
        try await get(CasaSaga.self, "/saga", query: [URLQueryItem(name: "tmdb", value: String(tmdb))])
    }

    /// `<api>/tmdb-img/<tamanho>/<arquivo>` (pública: a imagem não leva o token).
    func tmdbImagem(_ arquivo: String, tamanho: String = "w342") -> URL? {
        var f = arquivo
        while f.hasPrefix("/") { f.removeFirst() }
        guard !f.isEmpty else { return nil }
        return url("/tmdb-img/" + tamanho + "/" + CasaAPI.segment(f))
    }
}

// MARK: - Loja

@MainActor
final class PedidosStore: ObservableObject {
    enum Carga: Equatable, Sendable {
        case nada
        case carregando
        case ok
        case falhou
    }

    /// `GET /api/pedidos` da tela de pedidos.
    @Published private(set) var carga: Carga = .nada
    /// Faixas "Chegou o filme que você pediu: …" ainda na Início.
    @Published private(set) var faixas: [CasaPedido] = []
    /// Pedidos com uma mudança em andamento (botões não repetem).
    @Published private(set) var ocupados: Set<String> = []

    private let session: SessionStore
    private let casa: CasaStore
    private let library: LibraryStore
    private let toasts: ToastCenter
    private let isDemo = DemoMode.isActive
    private var faixasUid: String?
    /// `GET /api/saga` por tmdbId (e os que não têm saga), enquanto a pessoa está logada.
    private var sagas: [Int: CasaSaga] = [:]
    private var semSaga: Set<Int> = []
    /// Capturas: a saga de mentira pela chave da coleção.
    private var demoSagas: [String: CasaSaga] = [:]
    private var cancellables = Set<AnyCancellable>()

    init(session: SessionStore, casa: CasaStore, library: LibraryStore, toasts: ToastCenter) {
        self.session = session
        self.casa = casa
        self.library = library
        self.toasts = toasts
        // Pacote novo (entrar, voltar para a frente): procura pedidos que chegaram.
        casa.estadoAplicado
            .sink { [weak self] in self?.checarChegou() }
            .store(in: &cancellables)
    }

    private var uid: String? { OTAText.nonEmpty(session.client?.userId) }

    /// Pedidos que ainda não terminaram (o número do "Pedidos (3)").
    static func abertos(_ lista: [CasaPedido]) -> Int {
        lista.filter { $0.aberto }.count
    }

    // MARK: Conta

    func entrouConta() { limpar() }
    func saiuConta() { limpar() }

    private func limpar() {
        carga = .nada
        if !faixas.isEmpty { faixas = [] }
        if !ocupados.isEmpty { ocupados = [] }
        faixasUid = nil
        sagas = [:]
        semSaga = []
    }

    /// 401 (vai para o login) e cancelado não mostram erro.
    private static func relatar(_ error: Error) -> Bool {
        guard let e = error as? CasaAPIError else { return true }
        return e != .login && e != .cancelado
    }

    // MARK: Tela de pedidos

    /// `GET /api/pedidos` (sem resposta, fica o que veio no pacote inicial).
    func carregar() async {
        if isDemo {
            carga = .ok
            return
        }
        guard let api = casa.api, let uid else {
            carga = .falhou
            return
        }
        if carga != .ok { carga = .carregando }
        do {
            let lista = try await api.pedidos()
            guard session.client?.userId == uid else { return }
            casa.trocarPedidos(lista)
            carga = .ok
        } catch {
            guard session.client?.userId == uid else { return }
            if carga != .ok { carga = .falhou }
        }
    }

    /// Valida e manda o pedido (formulário e "Pedir este filme?"). Devolve o erro para a linha do
    /// formulário; nil = foi (o toast "Pedido feito: …" já apareceu).
    func pedir(titulo: String, anoTexto: String, recado: String, tmdbId: Int? = nil) async -> String? {
        let t = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = anoTexto.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = recado.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return PedidosTexto.semTitulo }
        var ano: Int?
        if !a.isEmpty {
            guard a.count == 4, a.allSatisfy({ ch in ch.isASCII && ch.isNumber }),
                  let n = Int(a), n >= 1880, n <= 2100 else { return PedidosTexto.anoInvalido }
            ano = n
        }
        let tt = String(t.prefix(200))
        let rr: String? = r.isEmpty ? nil : String(r.prefix(280))
        if isDemo {
            let agora = CasaLocal.iso(Date())
            let p = CasaPedido(id: UUID().uuidString, de: casa.eu, titulo: tt, ano: ano, recado: rr,
                               tmdbId: tmdbId, criado: agora, atualizado: agora)
            casa.trocarPedidos([p] + casa.pedidos)
            toasts.show(PedidosTexto.feito(tt), duration: 3000)
            return nil
        }
        guard let api = casa.api, let uid else { return PedidosTexto.naoMandou }
        do {
            try await api.pedir(titulo: tt, ano: ano, recado: rr, tmdbId: tmdbId)
            guard session.client?.userId == uid else { return nil }
            await carregar()
            toasts.show(PedidosTexto.feito(tt), duration: 3000)
            return nil
        } catch let e as CasaAPIError {
            switch e {
            case .login, .cancelado:
                return nil
            case .http(let code, _) where code == 409 || code == 429:
                return PedidosTexto.muitos
            default:
                return PedidosTexto.naoMandou
            }
        } catch {
            return PedidosTexto.naoMandou
        }
    }

    /// Admin: Vou buscar / Chegou / Não achei. Tocar no que já está marcado volta para "Pedido".
    /// A resposta escrita vai junto.
    func mudarStatus(_ pedido: CasaPedido, para status: String, resposta: String?) {
        guard !ocupados.contains(pedido.id) else { return }
        let novo = pedido.status == status ? "pedido" : status
        let resp = resposta.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(280)) }
        if isDemo {
            trocarLocal(pedido, status: novo, resposta: resp)
            toasts.show(novo == "pedido" ? PedidosTexto.voltouPedido : PedidosTexto.marcado(novo), duration: 2200)
            return
        }
        guard let api = casa.api, let uid else { return }
        ocupados.insert(pedido.id)
        Task { @MainActor in
            defer { self.ocupados.remove(pedido.id) }
            do {
                let p = try await api.mudarPedido(id: pedido.id, status: novo, resposta: resp)
                guard self.session.client?.userId == uid else { return }
                if let p {
                    self.casa.trocarPedidos(self.casa.pedidos.map { $0.id == p.id ? p : $0 })
                } else {
                    await self.carregar()
                }
                self.toasts.show(novo == "pedido" ? PedidosTexto.voltouPedido : PedidosTexto.marcado(novo),
                                 duration: 2200)
            } catch {
                guard self.session.client?.userId == uid else { return }
                if PedidosStore.relatar(error) { self.toasts.show(PedidosTexto.naoMudou) }
            }
        }
    }

    /// Admin: a resposta mudou (o campo perdeu o foco ou "OK" no teclado).
    func guardarResposta(_ pedido: CasaPedido, texto: String) {
        let t = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(280))
        guard (pedido.resposta ?? "") != t, !ocupados.contains(pedido.id) else { return }
        if isDemo {
            trocarLocal(pedido, status: pedido.status, resposta: t)
            toasts.show(PedidosTexto.respostaGuardada, duration: 2200)
            return
        }
        guard let api = casa.api, let uid else { return }
        ocupados.insert(pedido.id)
        Task { @MainActor in
            defer { self.ocupados.remove(pedido.id) }
            do {
                let p = try await api.mudarPedido(id: pedido.id, status: pedido.status, resposta: t)
                guard self.session.client?.userId == uid else { return }
                if let p {
                    self.casa.trocarPedidos(self.casa.pedidos.map { $0.id == p.id ? p : $0 })
                }
                self.toasts.show(PedidosTexto.respostaGuardada, duration: 2200)
            } catch {
                guard self.session.client?.userId == uid else { return }
                if PedidosStore.relatar(error) { self.toasts.show(PedidosTexto.naoGuardouResposta) }
            }
        }
    }

    /// "Cancelar pedido" (só enquanto `pedido`), com Desfazer, que pede de novo.
    func cancelar(_ pedido: CasaPedido) {
        guard !ocupados.contains(pedido.id) else { return }
        if isDemo {
            casa.trocarPedidos(casa.pedidos.filter { $0.id != pedido.id })
            toasts.show(PedidosTexto.cancelado)
            return
        }
        guard let api = casa.api, let uid else { return }
        ocupados.insert(pedido.id)
        Task { @MainActor in
            defer { self.ocupados.remove(pedido.id) }
            do {
                try await api.apagarPedido(id: pedido.id)
                guard self.session.client?.userId == uid else { return }
                self.casa.trocarPedidos(self.casa.pedidos.filter { $0.id != pedido.id })
                await self.carregar()
                self.toasts.show(PedidosTexto.cancelado) { [weak self] in
                    self?.refazer(pedido, uid: uid)
                }
            } catch {
                guard self.session.client?.userId == uid else { return }
                if PedidosStore.relatar(error) { self.toasts.show(PedidosTexto.naoCancelou) }
            }
        }
    }

    /// "Desfazer" do cancelamento: o mesmo pedido de novo.
    private func refazer(_ pedido: CasaPedido, uid: String) {
        guard session.client?.userId == uid, let api = casa.api else { return }
        Task { @MainActor in
            do {
                try await api.pedir(titulo: pedido.titulo, ano: pedido.ano, recado: pedido.recado,
                                    tmdbId: pedido.tmdbId)
                guard self.session.client?.userId == uid else { return }
                await self.carregar()
            } catch {
                guard self.session.client?.userId == uid else { return }
                if PedidosStore.relatar(error) { self.toasts.show(PedidosTexto.naoRefez) }
            }
        }
    }

    /// Capturas: muda só na memória.
    private func trocarLocal(_ pedido: CasaPedido, status: String, resposta: String?) {
        let p = CasaPedido(id: pedido.id, de: pedido.de, titulo: pedido.titulo, ano: pedido.ano,
                           recado: pedido.recado, tmdbId: pedido.tmdbId, status: status,
                           resposta: resposta.flatMap { OTAText.nonEmpty($0) } ?? (resposta == nil ? pedido.resposta : nil),
                           criado: pedido.criado, atualizado: CasaLocal.iso(Date()))
        casa.trocarPedidos(casa.pedidos.map { $0.id == p.id ? p : $0 })
    }

    // MARK: O filme pedido no acervo

    /// `normTitulo` do site: sem acento, minúsculas, só letras e números separados por espaço.
    static func normTitulo(_ s: String) -> String {
        var out = ""
        var separar = false
        for u in OTAText.norm(s).unicodeScalars {
            let ok = (u.value >= 0x61 && u.value <= 0x7A) || (u.value >= 0x30 && u.value <= 0x39)
            if ok {
                if separar && !out.isEmpty { out.append(" ") }
                separar = false
                out.unicodeScalars.append(u)
            } else {
                separar = true
            }
        }
        return out
    }

    /// Pelo `tmdbId`; senão pelo título normalizado (com o ano, se houver, para desempatar).
    func acharFilme(_ pedido: CasaPedido, em movies: [BaseItem]) -> BaseItem? {
        if let t = pedido.tmdbId, let m = movies.first(where: { $0.providerIds?.tmdb == String(t) }) {
            return m
        }
        let alvo = PedidosStore.normTitulo(pedido.titulo)
        guard !alvo.isEmpty else { return nil }
        let mesmos = movies.filter { m in
            if PedidosStore.normTitulo(m.name) == alvo { return true }
            if let o = m.originalTitle, PedidosStore.normTitulo(o) == alvo { return true }
            return false
        }
        guard let primeiro = mesmos.first else { return nil }
        guard let ano = pedido.ano, ano > 0 else { return primeiro }
        // Refilmagens têm o mesmo título: com o ano, só vale o mesmo ano (ou um de diferença).
        if let m = mesmos.first(where: { ($0.productionYear ?? 0) == ano }) { return m }
        return mesmos.first { abs(($0.productionYear ?? 0) - ano) <= 1 }
    }

    /// O próprio pedido deste filme da saga (menos os "Não achei").
    func meuPedido(tmdbId: Int) -> CasaPedido? {
        guard let uid else { return nil }
        return casa.pedidos.first { p in
            p.de?.isSame(asUserId: uid) == true && p.tmdbId == tmdbId && p.status != "nao_achei"
        }
    }

    // MARK: Faixa "Chegou o filme que você pediu" (uma vez por pedido)

    private static func vistosKey(_ uid: String) -> String { "cine.pedidosvistos.\(uid)" }

    /// Pedidos da própria pessoa que chegaram e ainda não viraram faixa.
    func checarChegou() {
        guard let uid else { return }
        if faixasUid != uid {
            faixasUid = uid
            if !faixas.isEmpty { faixas = [] }
        }
        // Capturas: a faixa vem de `aplicarDemo`.
        if isDemo { return }
        let vistos = Set(CasaLocal.read([String].self, PedidosStore.vistosKey(uid)) ?? [])
        let jaNaTela = Set(faixas.map { $0.id })
        let novos = casa.pedidos.filter { p in
            p.status == "chegou" && p.de?.isSame(asUserId: uid) == true
                && !vistos.contains(p.id) && !jaNaTela.contains(p.id)
        }
        if !novos.isEmpty { faixas.append(contentsOf: novos) }
    }

    /// A faixa apareceu na Início: conta como vista (não volta na próxima abertura).
    func marcarVistas(_ lista: [CasaPedido]) {
        guard let uid, !isDemo else { return }
        let key = PedidosStore.vistosKey(uid)
        var vistos = CasaLocal.read([String].self, key) ?? []
        let novos = lista.map { $0.id }.filter { id in !vistos.contains(id) }
        guard !novos.isEmpty else { return }
        vistos.append(contentsOf: novos)
        CasaLocal.write(Array(vistos.suffix(500)), key)
    }

    /// "Ver o filme" ou "Entendi".
    func fecharFaixa(_ id: String) {
        faixas.removeAll { $0.id == id }
    }

    // MARK: Lombadas que faltam (§9.2)

    /// Imagem do TMDB pelo servidor da casa (nil no modo demo, sem rede).
    func imagem(_ arquivo: String?, tamanho: String = "w342") -> URL? {
        guard !isDemo, let arquivo, let client = session.client, let api = CasaAPI(client: client) else { return nil }
        return api.tmdbImagem(arquivo, tamanho: tamanho)
    }

    /// As partes da saga da coleção que não estão no acervo (já lançadas), na ordem do TMDB.
    /// nil = nada a mostrar (sem `tmdb`, sem saga ou sem faltas).
    func faltando(colecao chave: String, itens: [BaseItem]) async -> (nome: String, partes: [CasaSagaParte])? {
        guard casa.tmdb else { return nil }
        var saga: CasaSaga?
        if isDemo {
            saga = demoSagas[chave]
        } else {
            var ids: [Int] = []
            for m in itens {
                guard let t = m.providerIds?.tmdb, let n = Int(t), n > 0, !ids.contains(n) else { continue }
                ids.append(n)
                if ids.count == 3 { break }
            }
            for id in ids {
                if let s = await sagaDe(id), !s.partes.isEmpty {
                    saga = s
                    break
                }
            }
        }
        guard let s = saga else { return nil }
        let acervo = library.movies.isEmpty ? itens : library.movies
        let falta = PedidosStore.faltando(s.partes, acervo: acervo)
        guard !falta.isEmpty else { return nil }
        return (s.nome, falta)
    }

    private func sagaDe(_ id: Int) async -> CasaSaga? {
        if let s = sagas[id] { return s }
        if semSaga.contains(id) { return nil }
        guard let api = casa.api, let uid else { return nil }
        do {
            let s = try await api.saga(tmdb: id)
            guard session.client?.userId == uid else { return nil }
            sagas[id] = s
            return s
        } catch {
            // 404 (sem saga): não pergunta de novo; outro erro tenta na próxima vez.
            if let e = error as? CasaAPIError, case .http(let code, _) = e, code == 404 { semSaga.insert(id) }
            return nil
        }
    }

    /// `faltando` do site: partes já lançadas que não estão no acervo, nem pelo tmdbId nem pelo
    /// título e ano.
    static func faltando(_ partes: [CasaSagaParte], acervo: [BaseItem]) -> [CasaSagaParte] {
        let anoAtual = Calendar.current.component(.year, from: Date())
        let ids = Set(acervo.compactMap { $0.providerIds?.tmdb })
        let titulos = Set(acervo.map { m in
            normTitulo(m.name) + "|" + (m.productionYear.map { String($0) } ?? "")
        })
        return partes.filter { p in
            guard p.tmdbId > 0, !p.titulo.isEmpty, let ano = p.ano, ano > 0, ano <= anoAtual else { return false }
            return !ids.contains(String(p.tmdbId)) && !titulos.contains(normTitulo(p.titulo) + "|" + String(ano))
        }
    }

    // MARK: Modo demo (OTADemoCasa)

    /// Faixas e sagas de mentira para as capturas (sem rede).
    func aplicarDemo(faixas: [CasaPedido], sagas: [String: CasaSaga]) {
        guard isDemo else { return }
        faixasUid = uid
        self.faixas = faixas
        demoSagas = sagas
    }
}
