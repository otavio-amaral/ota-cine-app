import Foundation

// API da casa (spec/recursos.md §0): o `server.js` do Cine Cápsula, ao lado do Jellyfin.
// Aqui ficam a base da API, a autenticação, os tipos que voltam dela e as chamadas da
// Sessão a dois (convites §2.3 e avisos da sala §2.4). Os outros recursos reutilizam
// `CasaAPI.send` com os próprios caminhos.

// MARK: - Erros

enum CasaAPIError: Error, Equatable {
    /// Sem API: o endereço não termina em `/jf`, 404 ou erro de rede (§0.2). Os recursos que
    /// dependem dela somem sem erro.
    case semAPI
    /// 401 `{"error":"login"}`: o Jellyfin recusou o token.
    case login
    /// Outro status fora de 2xx (400/403/409…), com o `error` do corpo quando veio.
    case http(Int, String?)
    /// Resposta fora do formato.
    case formato
    case cancelado
}

// MARK: - Cliente

/// Cliente da API da casa. Valor imutável, criado a partir do JellyfinClient da sessão.
struct CasaAPI: Sendable {
    /// Raiz da API (sem o `/jf` final), ex. `https://host:7443`.
    let root: URL
    /// O mesmo `Authorization: MediaBrowser …, Token="…"` que vai ao Jellyfin (§0.3).
    let authorization: String

    /// §0.2: a base do Jellyfin termina em `/jf` → a API é a mesma base sem o `/jf`.
    /// Sem `/jf` (o app fala direto com a porta 8096): nil, não há API.
    init?(client: JellyfinClient) {
        guard let token = client.token, !token.isEmpty else { return nil }
        guard let root = CasaAPI.root(fromJellyfinBase: client.baseURL) else { return nil }
        self.root = root
        self.authorization = client.authorizationHeader
    }

    static func root(fromJellyfinBase base: URL) -> URL? {
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }
        guard path.lowercased().hasSuffix("/jf") else { return nil }
        path.removeLast(3)
        comps.path = path
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    /// `root + /api + path`, com a query na ordem dada.
    func url(_ path: String, _ query: [URLQueryItem] = []) -> URL? {
        guard var comps = URLComponents(string: root.absoluteString + "/api" + path) else { return nil }
        if !query.isEmpty { comps.queryItems = query }
        return comps.url
    }

    /// Faz a chamada e devolve o corpo. 404 e erro de rede viram `.semAPI` (§0.2).
    @discardableResult
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [],
              json: [String: Any]? = nil, timeout: TimeInterval = 10) async throws -> Data {
        guard let u = url(path, query) else { throw CasaAPIError.semAPI }
        var request = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let json {
            guard JSONSerialization.isValidJSONObject(json),
                  let body = try? JSONSerialization.data(withJSONObject: json) else { throw CasaAPIError.formato }
            request.httpBody = body
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw CasaAPIError.cancelado
        } catch let error as URLError {
            if error.code == .cancelled { throw CasaAPIError.cancelado }
            throw CasaAPIError.semAPI
        } catch {
            throw CasaAPIError.semAPI
        }
        guard let http = result.1 as? HTTPURLResponse else { throw CasaAPIError.semAPI }
        switch http.statusCode {
        case 200..<300:
            return result.0
        case 401:
            throw CasaAPIError.login
        case 404:
            // Rota que não existe (servidor antigo) ou recurso que sumiu: quem chama decide.
            throw CasaAPIError.http(404, CasaAPI.errorCode(result.0))
        default:
            throw CasaAPIError.http(http.statusCode, CasaAPI.errorCode(result.0))
        }
    }

    /// `{"error":"<código>"}` (§0.4).
    private static func errorCode(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["error"] as? String
    }

    func get<T: Decodable>(_ type: T.Type, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        let data = try await send("GET", path, query: query)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CasaAPIError.formato
        }
    }

    // MARK: Pacote inicial e pessoas (§0.6)

    /// `GET /api/estado`: quem sou eu, as pessoas da casa e os convites recebidos.
    func estado() async throws -> CasaEstado {
        // `cenas=1`: o número de avisos já conta os de dublagem (§14).
        try await get(CasaEstado.self, "/estado", query: [URLQueryItem(name: "cenas", value: "1")])
    }

    // MARK: Convites (§2.3)

    /// `POST /api/convites {para, itemId, chave, titulo, grupoId}` → `{id}`.
    @discardableResult
    func convidar(para: String, itemId: String, chave: String, titulo: String, grupoId: String) async throws -> String? {
        let data = try await send("POST", "/convites", json: [
            "para": para, "itemId": itemId, "chave": chave, "titulo": titulo, "grupoId": grupoId,
        ])
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return CasaJSON.string(obj?["id"])
    }

    /// `GET /api/convites` → `{recebidos, enviados}`.
    func convites() async throws -> CasaConvites {
        try await get(CasaConvites.self, "/convites")
    }

    /// `DELETE /api/convites/:id`: recusar (quem recebeu) ou cancelar (quem mandou).
    func apagarConvite(_ id: String) async throws {
        try await send("DELETE", "/convites/" + CasaAPI.segment(id))
    }

    // MARK: Avisos da sala (§2.4)

    /// `POST /api/sala/:grupoId {tipo, motivo?, quando?}`. `quando` em ms do servidor.
    func avisar(grupoId: String, tipo: String, motivo: String? = nil, quando: Double? = nil) async throws {
        var body: [String: Any] = ["tipo": tipo]
        if let motivo { body["motivo"] = motivo }
        if let quando { body["quando"] = Int64(quando.rounded()) }
        try await send("POST", "/sala/" + CasaAPI.segment(grupoId), json: body, timeout: 6)
    }

    /// `GET /api/sala/:grupoId?desde=<n>` → `{agora, eventos}` (só `n > desde`).
    func sala(grupoId: String, desde: Int) async throws -> CasaSala {
        try await get(CasaSala.self, "/sala/" + CasaAPI.segment(grupoId),
                      query: [URLQueryItem(name: "desde", value: String(desde))])
    }

    /// Um pedaço de caminho com os caracteres especiais escapados.
    static func segment(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }
}

// MARK: - Tipos (JSON em camelCase português, decodificação tolerante)

enum CasaJSON {
    /// Texto ou número como texto.
    static func string(_ value: Any?) -> String? {
        guard let value else { return nil }
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    /// Número (ms, segundos) vindo como número ou texto.
    static func number(_ value: Any?) -> Double? {
        guard let value else { return nil }
        switch value {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }
}

extension KeyedDecodingContainer {
    /// Texto, ou número convertido em texto (ids).
    func lenientString(_ key: Key) -> String? {
        if let s = lenient(String.self, key) { return s }
        if let i = lenient(Int64.self, key) { return String(i) }
        return nil
    }
}

/// `{id, nome}` (§0.6). `admin` só vem em `eu`.
struct CasaPessoa: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let nome: String
    var admin: Bool?

    init(id: String, nome: String, admin: Bool? = nil) {
        self.id = id
        self.nome = nome
        self.admin = admin
    }

    enum CodingKeys: String, CodingKey {
        case id, nome, admin
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        nome = c.lenient(String.self, .nome) ?? ""
        admin = c.lenient(Bool.self, .admin)
    }

    /// Mesmo usuário do Jellyfin (ids com ou sem hífens, qualquer caixa).
    func isSame(asUserId other: String?) -> Bool {
        guard let other, !other.isEmpty, !id.isEmpty else { return false }
        return CasaPessoa.normalize(id) == CasaPessoa.normalize(other)
    }

    static func normalize(_ id: String) -> String {
        id.replacingOccurrences(of: "-", with: "").lowercased()
    }
}

/// Um convite (§2.3).
struct CasaConvite: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let de: CasaPessoa?
    let itemId: String
    let chave: String?
    let titulo: String
    let grupoId: String
    let criado: String?

    init(id: String, de: CasaPessoa?, itemId: String, chave: String?, titulo: String, grupoId: String, criado: String? = nil) {
        self.id = id
        self.de = de
        self.itemId = itemId
        self.chave = chave
        self.titulo = titulo
        self.grupoId = grupoId
        self.criado = criado
    }

    enum CodingKeys: String, CodingKey {
        case id, de, itemId, chave, titulo, grupoId, criado
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        de = c.lenient(CasaPessoa.self, .de)
        itemId = c.lenientString(.itemId) ?? ""
        chave = c.lenient(String.self, .chave)
        titulo = c.lenient(String.self, .titulo) ?? ""
        grupoId = c.lenientString(.grupoId) ?? ""
        criado = c.lenient(String.self, .criado)
    }
}

struct CasaConvites: Decodable, Sendable {
    let recebidos: [CasaConvite]
    let enviados: [CasaConvite]

    enum CodingKeys: String, CodingKey {
        case recebidos, enviados
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recebidos = (c.lenient([FailableDecodable<CasaConvite>].self, .recebidos) ?? []).compactMap { $0.value }
            .filter { !$0.id.isEmpty && !$0.grupoId.isEmpty }
        enviados = (c.lenient([FailableDecodable<CasaConvite>].self, .enviados) ?? []).compactMap { $0.value }
    }
}

/// `GET /api/estado` (§0.6): o pacote inicial inteiro. A `CasaStore` guarda e publica; a
/// Sessão a dois lê pessoas e convites, os outros recursos o resto (tipos em CasaModels.swift).
struct CasaEstado: Decodable, Sendable {
    let eu: CasaPessoa?
    let pessoas: [CasaPessoa]
    let convites: [CasaConvite]
    /// `notas` por chave do filme (§3).
    let notas: [String: CasaNota]
    /// Uma lista por par de pessoas (§8).
    let nossaLista: [CasaNossaLista]
    /// §9.1 (admin vê todos; as outras pessoas, só os seus).
    let pedidos: [CasaPedido]
    /// O servidor tem `TMDB_KEY` (§9.2).
    let tmdb: Bool
    /// Avisos da Comunidade ainda não lidos (§11.3).
    let avisos: Int

    enum CodingKeys: String, CodingKey {
        case eu, pessoas, convites, notas, nossaLista, pedidos, tmdb, avisos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eu = c.lenient(CasaPessoa.self, .eu)
        pessoas = (c.lenient([FailableDecodable<CasaPessoa>].self, .pessoas) ?? []).compactMap { $0.value }
            .filter { !$0.id.isEmpty }
        convites = (c.lenient([FailableDecodable<CasaConvite>].self, .convites) ?? []).compactMap { $0.value }
            .filter { !$0.id.isEmpty && !$0.grupoId.isEmpty }
        let rawNotas = c.lenient([String: FailableDecodable<CasaNota>].self, .notas) ?? [:]
        var notas: [String: CasaNota] = [:]
        for (chave, n) in rawNotas {
            if let nota = n.value, !nota.vazia { notas[chave] = nota }
        }
        self.notas = notas
        nossaLista = (c.lenient([FailableDecodable<CasaNossaLista>].self, .nossaLista) ?? []).compactMap { $0.value }
        pedidos = (c.lenient([FailableDecodable<CasaPedido>].self, .pedidos) ?? []).compactMap { $0.value }
            .filter { !$0.id.isEmpty }
        tmdb = c.lenient(Bool.self, .tmdb) ?? false
        avisos = max(0, c.lenient(Int.self, .avisos) ?? 0)
    }
}

/// Um aviso da sala (§2.4): `pronto` | `contagem` | `pausa` | `carregando` | `saiu`.
struct CasaSalaEvento: Decodable, Sendable {
    let n: Int
    let de: CasaPessoa?
    let tipo: String
    let motivo: String?
    /// `quando` em ms do servidor (aceita número, texto com número ou data ISO).
    let quando: Double?
    /// `t`: quando o aviso foi mandado, em ms do servidor (vem como data ISO).
    let t: Double?

    enum CodingKeys: String, CodingKey {
        case n, de, tipo, motivo, quando, t
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        n = c.lenient(Int.self, .n) ?? Int(c.lenient(String.self, .n) ?? "") ?? 0
        de = c.lenient(CasaPessoa.self, .de)
        tipo = c.lenient(String.self, .tipo) ?? ""
        motivo = OTAText.nonEmpty(c.lenient(String.self, .motivo))
        if let ms = c.lenient(Double.self, .quando) {
            quando = ms
        } else if let s = c.lenient(String.self, .quando) {
            quando = Double(s) ?? SyncTime.parseMs(s)
        } else {
            quando = nil
        }
        if let ms = c.lenient(Double.self, .t) {
            t = ms
        } else if let s = c.lenient(String.self, .t) {
            t = Double(s) ?? SyncTime.parseMs(s)
        } else {
            t = nil
        }
    }
}

struct CasaSala: Decodable, Sendable {
    /// ms do servidor na hora da resposta.
    let agora: Double?
    let eventos: [CasaSalaEvento]

    enum CodingKeys: String, CodingKey {
        case agora, eventos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agora = c.lenient(Double.self, .agora)
        eventos = (c.lenient([FailableDecodable<CasaSalaEvento>].self, .eventos) ?? []).compactMap { $0.value }
    }
}
