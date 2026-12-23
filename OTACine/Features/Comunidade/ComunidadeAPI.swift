import Foundation

// Chamadas da Comunidade (spec/recursos.md §11.2 e §11.3), pelo mesmo `CasaAPI.send` (base sem o
// `/jf`, mesmo `Authorization`). Quem está em PESSOAS_OCULTAS recebe 403 `{"error":"oculta"}`
// (`CasaAPIError.http(403, "oculta")`): a ComunidadeStore esconde a Comunidade.
// As rotas da Comunidade podem esperar a importação do Jellyfin (§11.1) quando quem chama é
// admin, então o tempo-limite é maior que o padrão.

extension CasaAPI {
    static let tempoComunidade: TimeInterval = 30

    /// GET com o tempo-limite da Comunidade e a leitura tolerante.
    func comunidadeGet<T: Decodable>(_ type: T.Type, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        let data = try await send("GET", path, query: query, timeout: CasaAPI.tempoComunidade)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CasaAPIError.formato
        }
    }

    private func comunidadeDecode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CasaAPIError.formato
        }
    }

    /// `antes=<ISO>&limite=<n>` (§11.3).
    private static func pagina(antes: String?, limite: Int) -> [URLQueryItem] {
        var q: [URLQueryItem] = []
        if let antes, !antes.isEmpty { q.append(URLQueryItem(name: "antes", value: antes)) }
        q.append(URLQueryItem(name: "limite", value: String(max(1, min(100, limite)))))
        return q
    }

    // MARK: Feed, pessoas e perfil

    /// `GET /api/comunidade/feed?antes&limite` → `{itens, mais}`.
    func comunidadeFeed(antes: String? = nil, limite: Int = 30) async throws -> ComunidadeFeed {
        try await comunidadeGet(ComunidadeFeed.self, "/comunidade/feed", query: CasaAPI.pagina(antes: antes, limite: limite))
    }

    /// `GET /api/comunidade/pessoas` (eu primeiro, depois por atividade mais recente).
    func comunidadePessoas() async throws -> [ComunidadePessoaResumo] {
        let lista = try await comunidadeGet([FailableDecodable<ComunidadePessoaResumo>].self, "/comunidade/pessoas")
        return lista.compactMap { $0.value }.filter { !$0.id.isEmpty }
    }

    /// `GET /api/comunidade/agora` → quem está assistindo neste momento (§11.3).
    func comunidadeAgora() async throws -> [ComunidadeVivo] {
        try await comunidadeGet(ComunidadeAgora.self, "/comunidade/agora").assistindo
    }

    /// `GET /api/comunidade/perfil/:uid?antes&limite` → `{pessoa, bio, favoritos, stats, diario, mais}`.
    func comunidadePerfil(uid: String, antes: String? = nil, limite: Int = 40) async throws -> ComunidadePerfil {
        try await comunidadeGet(ComunidadePerfil.self, "/comunidade/perfil/" + CasaAPI.segment(uid),
                                query: CasaAPI.pagina(antes: antes, limite: limite))
    }

    /// `GET /api/comunidade/perfil/:uid/avaliacoes?antes&limite` → `{itens, mais}`.
    func comunidadeResenhasDe(uid: String, antes: String? = nil, limite: Int = 30) async throws -> ComunidadeResenhasPagina {
        try await comunidadeGet(ComunidadeResenhasPagina.self,
                                "/comunidade/perfil/" + CasaAPI.segment(uid) + "/avaliacoes",
                                query: CasaAPI.pagina(antes: antes, limite: limite))
    }

    /// `PUT /api/comunidade/perfil {bio, favoritos}` → o próprio perfil (só os campos mandados mudam).
    func comunidadeSalvarPerfil(bio: String?, favoritos: [ComunidadeFilmeRef]) async throws -> ComunidadePerfil {
        let body: [String: Any] = [
            "bio": bio.map { $0 as Any } ?? (NSNull() as Any),
            "favoritos": favoritos.prefix(4).map { $0.json },
        ]
        let data = try await send("PUT", "/comunidade/perfil", json: body, timeout: CasaAPI.tempoComunidade)
        return try comunidadeDecode(ComunidadePerfil.self, data)
    }

    /// `GET /api/comunidade/filme/:chave` → `{media, total, porEstrela, avaliacoes, viram, listas}`.
    func comunidadeFilme(chave: String) async throws -> ComunidadeFilme {
        try await comunidadeGet(ComunidadeFilme.self, "/comunidade/filme/" + CasaAPI.segment(chave))
    }

    // MARK: Avaliação = resenha (§11.2)

    /// `GET /api/diario/:chave` → `{minha, outras, contagem}` (forma da Comunidade).
    func comunidadeDiario(chave: String) async throws -> ComunidadeDiarioFilme {
        try await comunidadeGet(ComunidadeDiarioFilme.self, "/diario/" + CasaAPI.segment(chave))
    }

    /// `POST /api/diario {chave, itemId, titulo, estrelas, curtiu, texto, spoiler, vistoEm, revisto}`.
    /// Campo ausente mantém o valor anterior (a `frase` e o `com` do "E aí?" ficam); `NSNull()` apaga.
    @discardableResult
    func comunidadeSalvarResenha(_ campos: [String: Any]) async throws -> ComunidadeMinha? {
        let data = try await send("POST", "/diario", json: campos)
        return try? JSONDecoder().decode(ComunidadeMinha.self, from: data)
    }

    /// `DELETE /api/diario/:chave` (a própria) → `{ok:true}`.
    func comunidadeApagarResenha(chave: String) async throws {
        try await send("DELETE", "/diario/" + CasaAPI.segment(chave))
    }

    // MARK: Listas

    /// `GET /api/listas[?de=<uid>]` → resumos, mais novas primeiro.
    func comunidadeListas(de uid: String? = nil) async throws -> [ComunidadeLista] {
        var q: [URLQueryItem] = []
        if let uid, !uid.isEmpty { q.append(URLQueryItem(name: "de", value: uid)) }
        let lista = try await comunidadeGet([FailableDecodable<ComunidadeLista>].self, "/listas", query: q)
        return lista.compactMap { $0.value }.filter { !$0.id.isEmpty }
    }

    /// `GET /api/listas/:id` → o resumo mais `filmes`.
    func comunidadeLista(id: String) async throws -> ComunidadeLista {
        try await comunidadeGet(ComunidadeLista.self, "/listas/" + CasaAPI.segment(id))
    }

    /// `POST /api/listas {titulo, descricao, numerada, filmes}` → a lista (dono = eu).
    func comunidadeCriarLista(titulo: String, descricao: String?, numerada: Bool,
                              filmes: [ComunidadeListaFilme]) async throws -> ComunidadeLista {
        let body: [String: Any] = [
            "titulo": titulo,
            "descricao": descricao.map { $0 as Any } ?? (NSNull() as Any),
            "numerada": numerada,
            "filmes": filmes.map { $0.json },
        ]
        let data = try await send("POST", "/listas", json: body, timeout: CasaAPI.tempoComunidade)
        return try comunidadeDecode(ComunidadeLista.self, data)
    }

    /// `PUT /api/listas/:id {…}` (só o dono; só os campos mandados mudam). Para pôr um filme numa
    /// lista, mande `filmes` inteiro.
    func comunidadeSalvarLista(id: String, campos: [String: Any]) async throws -> ComunidadeLista {
        let data = try await send("PUT", "/listas/" + CasaAPI.segment(id), json: campos, timeout: CasaAPI.tempoComunidade)
        return try comunidadeDecode(ComunidadeLista.self, data)
    }

    /// `DELETE /api/listas/:id` (dono ou admin) → `{ok:true}`.
    func comunidadeApagarLista(id: String) async throws {
        try await send("DELETE", "/listas/" + CasaAPI.segment(id))
    }

    // MARK: Curtidas e comentários

    /// `POST /api/curtir {alvo}` liga/desliga → `{curtido, total}`.
    func comunidadeCurtir(alvo: String) async throws -> ComunidadeCurtida {
        let data = try await send("POST", "/curtir", json: ["alvo": alvo])
        return try comunidadeDecode(ComunidadeCurtida.self, data)
    }

    /// `GET /api/comentarios?alvo=…` → em ordem de data (o mais velho primeiro).
    func comunidadeComentarios(alvo: String) async throws -> [ComunidadeComentario] {
        let lista = try await comunidadeGet([FailableDecodable<ComunidadeComentario>].self, "/comentarios",
                                            query: [URLQueryItem(name: "alvo", value: alvo)])
        return lista.compactMap { $0.value }.filter { !$0.id.isEmpty }
    }

    /// `POST /api/comentarios {alvo, texto}` → o comentário.
    func comunidadeComentar(alvo: String, texto: String) async throws -> ComunidadeComentario {
        let data = try await send("POST", "/comentarios", json: ["alvo": alvo, "texto": texto])
        return try comunidadeDecode(ComunidadeComentario.self, data)
    }

    /// `DELETE /api/comentarios/:id` (autor, dono do alvo ou admin) → `{ok:true}`.
    func comunidadeApagarComentario(id: String) async throws {
        try await send("DELETE", "/comentarios/" + CasaAPI.segment(id))
    }

    // MARK: Avisos

    /// `GET /api/avisos?cenas=1` → `{naoLidos, itens}` (últimos 50, mais novos primeiro). O
    /// `cenas=1` diz que este app conhece os avisos de dublagem (§14).
    func comunidadeAvisos() async throws -> ComunidadeAvisos {
        try await comunidadeGet(ComunidadeAvisos.self, "/avisos",
                                query: [URLQueryItem(name: "cenas", value: "1")])
    }

    /// `POST /api/avisos/lidos` → `{ok:true}`.
    func comunidadeAvisosLidos() async throws {
        try await send("POST", "/avisos/lidos", json: [:])
    }
}

extension CasaAPIError {
    /// 403 `{"error":"oculta"}`: a pessoa está fora da Comunidade (§11.0).
    var comunidadeOculta: Bool {
        if case .http(let code, let erro) = self, code == 403, erro == "oculta" { return true }
        return false
    }
}
