import Foundation

// Chamadas da API da casa para os recursos além da Sessão a dois (spec/recursos.md §1, §3,
// §5 e §8). Usam o mesmo `CasaAPI.send`/`get` (base sem o `/jf`, mesmo `Authorization`).

extension CasaAPI {
    // MARK: Nota do curador (§3)

    /// `PUT /api/notas/:chave {texto?, posCreditos?, chegada?, itemId, titulo}` (só admin).
    /// Em `campos`, `NSNull()` apaga o campo e a chave ausente não mexe nele. Devolve a nota,
    /// ou nil quando ela ficou vazia e foi apagada (`null` ou `{"apagada":true}`).
    func salvarNota(chave: String, campos: [String: Any], itemId: String, titulo: String) async throws -> CasaNota? {
        var body = campos
        body["itemId"] = itemId
        body["titulo"] = titulo
        let data = try await send("PUT", "/notas/" + CasaAPI.segment(chave), json: body)
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw CasaAPIError.formato
        }
        if obj is NSNull { return nil }
        if let dict = obj as? [String: Any], dict["apagada"] != nil { return nil }
        guard let nota = try? JSONDecoder().decode(CasaNota.self, from: data) else { throw CasaAPIError.formato }
        return nota.vazia ? nil : nota
    }

    // MARK: Diário (§5.1)

    /// `POST /api/diario {chave, itemId, titulo, estrelas, frase, com}`.
    @discardableResult
    func avaliar(chave: String, itemId: String, titulo: String, estrelas: Int?, frase: String?,
                 com: [String]) async throws -> CasaAvaliacao? {
        var body: [String: Any] = ["chave": chave, "itemId": itemId, "titulo": titulo, "com": com]
        if let estrelas { body["estrelas"] = estrelas } else { body["estrelas"] = NSNull() }
        if let frase, !frase.isEmpty { body["frase"] = frase } else { body["frase"] = NSNull() }
        let data = try await send("POST", "/diario", json: body)
        return try? JSONDecoder().decode(CasaAvaliacao.self, from: data)
    }

    /// `GET /api/diario/:chave` → `{minha, outras, contagem}`.
    func diario(chave: String) async throws -> CasaDiarioFilme {
        try await get(CasaDiarioFilme.self, "/diario/" + CasaAPI.segment(chave))
    }

    /// `GET /api/diario` → todas as avaliações da própria pessoa.
    func diarioTodo() async throws -> [CasaAvaliacao] {
        let lista = try await get([FailableDecodable<CasaAvaliacao>].self, "/diario")
        return lista.compactMap { $0.value }.filter { !$0.chave.isEmpty }
    }

    // MARK: Histórico (§1)

    /// `GET /api/historico` → as linhas da própria pessoa, mais novas primeiro.
    func historico() async throws -> [CasaHistoricoLinha] {
        let lista = try await get([FailableDecodable<CasaHistoricoLinha>].self, "/historico")
        return lista.compactMap { $0.value }.filter { !$0.item.isEmpty }
    }

    // MARK: Nossa lista (§8)

    /// `GET /api/nossa-lista`.
    func nossaLista() async throws -> [CasaNossaLista] {
        let lista = try await get([FailableDecodable<CasaNossaLista>].self, "/nossa-lista")
        return lista.compactMap { $0.value }
    }

    /// `POST /api/nossa-lista/progresso {com, chave, seg}` (quem criou a Sessão a dois, ao sair).
    func salvarProgressoConjunto(com: String, chave: String, seg: Double) async throws {
        let s = (max(0, seg) * 10).rounded() / 10
        try await send("POST", "/nossa-lista/progresso", json: ["com": com, "chave": chave, "seg": s])
    }
}
