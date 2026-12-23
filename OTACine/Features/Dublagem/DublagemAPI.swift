import Foundation

// Chamadas de `/api/dublagens` (spec/recursos.md §14; servidor em cine-capsula/estudio.js).

extension CasaAPI {
    private static func caminho(_ id: String, _ resto: String = "") -> String {
        "/dublagens/" + CasaAPI.segment(id) + resto
    }

    private static func cena(_ data: Data) throws -> DublagemCena {
        guard let d = try? JSONDecoder().decode(DublagemCena.self, from: data) else { throw CasaAPIError.formato }
        return d
    }

    func dublagens() async throws -> [DublagemCena] {
        let l = try await get([FailableDecodable<DublagemCena>].self, "/dublagens")
        return l.compactMap { $0.value }
    }

    func dublagem(_ id: String) async throws -> DublagemCena {
        try await get(DublagemCena.self, CasaAPI.caminho(id))
    }

    func criarDublagem(itemId: String, ini: Double, dur: Double, audio: Int?) async throws -> DublagemCena {
        var corpo: [String: Any] = ["itemId": itemId, "ini": ini, "dur": dur]
        if let audio { corpo["audio"] = audio }
        return try CasaAPI.cena(try await send("POST", "/dublagens", json: corpo, timeout: 20))
    }

    /// Roteiro inteiro. As falas vão na ordem de `falas`; o servidor dá outro id às que ainda não conhece.
    func editarDublagem(_ id: String, titulo: String, personagens: [DublagemPersonagem],
                        falas: [DublagemFala]) async throws -> DublagemCena {
        let ps: [[String: Any]] = personagens.map { p in
            var de: Any = NSNull()
            if let quem = p.de { de = quem.id }
            return ["id": p.id, "nome": p.nome, "de": de]
        }
        let fs: [[String: Any]] = falas.map { f in
            ["id": f.id, "p": f.p, "a": f.a, "b": f.b, "t": f.t]
        }
        let corpo: [String: Any] = ["titulo": titulo, "personagens": ps, "falas": fs]
        return try CasaAPI.cena(try await send("PUT", CasaAPI.caminho(id), json: corpo))
    }

    func chamarElenco(_ id: String) async throws {
        try await send("POST", CasaAPI.caminho(id, "/chamar"), json: [:])
    }

    func apagarDublagem(_ id: String) async throws {
        try await send("DELETE", CasaAPI.caminho(id))
    }

    func ajustarVoz(cena: String, fala: String, ajuste: Double) async throws {
        try await send("POST", CasaAPI.caminho(cena, "/voz/" + CasaAPI.segment(fala)), json: ["ajuste": ajuste])
    }

    /// A voz gravada (m4a) no corpo cru. `desde`: o instante da cena em que a gravação começou.
    func mandarVoz(cena: String, fala: String, desde: Double, audio: Data) async throws -> DublagemCena {
        let caminho = CasaAPI.caminho(cena, "/voz/" + CasaAPI.segment(fala))
        let query = [URLQueryItem(name: "desde", value: String(format: "%.3f", desde))]
        guard let u = url(caminho, query) else { throw CasaAPIError.semAPI }
        var pedido = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        pedido.httpMethod = "PUT"
        pedido.setValue(authorization, forHTTPHeaderField: "Authorization")
        pedido.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        let r: (Data, URLResponse)
        do {
            r = try await URLSession.shared.upload(for: pedido, from: audio)
        } catch {
            throw CasaAPIError.semAPI
        }
        guard let http = r.1 as? HTTPURLResponse else { throw CasaAPIError.semAPI }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw CasaAPIError.login }
            let corpo = (try? JSONSerialization.jsonObject(with: r.0)) as? [String: Any]
            throw CasaAPIError.http(http.statusCode, corpo?["error"] as? String)
        }
        return try CasaAPI.cena(r.0)
    }

    /// Baixa um arquivo da cena (com o `Authorization`) para `destino`.
    func baixarDublagem(cena: String, nome: String, versao: Int?, para destino: URL) async throws {
        let query = versao.map { [URLQueryItem(name: "v", value: String($0))] } ?? []
        guard let u = url(CasaAPI.caminho(cena, "/arquivo/" + CasaAPI.segment(nome)), query) else {
            throw CasaAPIError.semAPI
        }
        var pedido = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        pedido.setValue(authorization, forHTTPHeaderField: "Authorization")
        let r: (URL, URLResponse)
        do {
            r = try await URLSession.shared.download(for: pedido)
        } catch {
            throw CasaAPIError.semAPI
        }
        guard let http = r.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: r.0)
            throw CasaAPIError.http((r.1 as? HTTPURLResponse)?.statusCode ?? 0, nil)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: destino)
        try fm.moveItem(at: r.0, to: destino)
    }

    /// Capa da cena, com o token na URL como no site (a imagem é pedida sem cabeçalho).
    func capaDublagem(_ id: String, token: String) -> URL? {
        url(CasaAPI.caminho(id, "/arquivo/capa.jpg"), [URLQueryItem(name: "ApiKey", value: token)])
    }
}

/// Vídeos e vozes baixados, na pasta temporária do app.
enum DublagemArquivos {
    static var pasta: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("dublagem", isDirectory: true)
    }

    static func destino(cena: String, nome: String, versao: Int?) -> URL {
        let v = versao.map { "v\($0)-" } ?? ""
        return pasta.appendingPathComponent(limpo(cena), isDirectory: true)
            .appendingPathComponent(v + limpo(nome), isDirectory: false)
    }

    /// O vídeo com o nome da cena, para a folha de compartilhar.
    static func paraMandar(_ origem: URL, nome: String) -> URL? {
        let fm = FileManager.default
        let dir = pasta.appendingPathComponent("mandar", isDirectory: true)
        let u = dir.appendingPathComponent(nome, isDirectory: false)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? fm.removeItem(at: u)
            try fm.copyItem(at: origem, to: u)
            return u
        } catch {
            return nil
        }
    }

    /// Arquivo novo para uma gravação.
    static func gravacao() -> URL? {
        do {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return pasta.appendingPathComponent("gravando-" + UUID().uuidString + ".m4a", isDirectory: false)
    }

    static func existe(_ u: URL) -> Bool {
        FileManager.default.fileExists(atPath: u.path)
    }

    static func apagarTudo() {
        try? FileManager.default.removeItem(at: pasta)
    }

    private static func limpo(_ s: String) -> String {
        String(s.map { c in
            c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "." || c == "_") ? c : Character("_")
        })
    }
}
