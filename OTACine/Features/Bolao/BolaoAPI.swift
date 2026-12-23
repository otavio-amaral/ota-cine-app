import Foundation

// Chamadas de `/api/bolao` (spec/recursos.md §15; servidor em cine-capsula/bolao.js).

extension CasaAPI {
    /// Todos os filmes com bolão.
    func boloes() async throws -> [BolaoResumo] {
        let l = try await get([FailableDecodable<BolaoResumo>].self, "/bolao")
        return l.compactMap { $0.value }
    }

    /// As perguntas de um filme (a resposta certa só vem depois de abrir).
    func bolao(chave: String) async throws -> [BolaoPergunta] {
        let l = try await get([FailableDecodable<BolaoPergunta>].self, "/bolao",
                              query: [URLQueryItem(name: "chave", value: chave)])
        return l.compactMap { $0.value }
    }

    func criarBolao(item: BaseItem, em: Double, pergunta: String, opcoes: [String], certa: Int) async throws -> BolaoPergunta {
        var serie: Any = NSNull()
        if let s = OTAText.nonEmpty(item.seriesId) { serie = s }
        let corpo: [String: Any] = [
            "chave": item.movieKey, "itemId": item.id, "serieId": serie, "titulo": item.fullName,
            "em": em, "pergunta": pergunta, "opcoes": opcoes, "certa": certa,
        ]
        return try CasaAPI.pergunta(try await send("POST", "/bolao", json: corpo))
    }

    func palpitar(_ id: String, opcao: Int) async throws -> BolaoPergunta {
        try CasaAPI.pergunta(try await send("POST", "/bolao/" + CasaAPI.segment(id) + "/palpite", json: ["o": opcao]))
    }

    func pularBolao(_ id: String) async throws {
        try await send("POST", "/bolao/" + CasaAPI.segment(id) + "/palpite", json: ["pular": true])
    }

    func abrirBolao(chave: String) async throws -> BolaoAbertura {
        let data = try await send("POST", "/bolao/abrir", json: ["chave": chave])
        guard let r = try? JSONDecoder().decode(BolaoAbertura.self, from: data) else { throw CasaAPIError.formato }
        return r
    }

    func apagarBolao(_ id: String) async throws {
        try await send("DELETE", "/bolao/" + CasaAPI.segment(id))
    }

    private static func pergunta(_ data: Data) throws -> BolaoPergunta {
        guard let q = try? JSONDecoder().decode(BolaoPergunta.self, from: data) else { throw CasaAPIError.formato }
        return q
    }
}
