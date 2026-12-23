import Foundation

// Canal OTA (spec/recursos.md §13): o que vem de `/api/canal` e as contas da grade
// (as mesmas do `Pure` de public/canal.js e do grade.js). Horários em ms desde 1970.

// MARK: - Dados

/// Um título da grade (ou da biblioteca, na página de programar: aí `s`, `a` e `b` vêm vazios).
struct CanalItem: Hashable, Identifiable, Sendable {
    /// Identidade da vez na grade (o mesmo filme pode passar de novo).
    var s: String = ""
    /// Id do filme ou do episódio no Jellyfin.
    var itemId: String
    /// `filme` ou `ep`.
    var tipo: String = "filme"
    var titulo: String = ""
    var ano: Int? = nil
    /// Duração em segundos.
    var dur: Double = 0
    var serieId: String? = nil
    var serie: String? = nil
    /// "T1:E2".
    var numero: String? = nil
    var fundo: String? = nil
    var quadro: String? = nil
    var logo: String? = nil
    /// Começo e fim (ms).
    var a: Double = 0
    var b: Double = 0
    /// Nome do bloco e dia (preenchidos ao guardar a grade).
    var bloco: String = ""
    var dia: String = ""

    var id: String { s.isEmpty ? itemId : s }
    var ehEpisodio: Bool { tipo == "ep" }

    /// `nomeDe(x)`: "Fleabag T1:E1" ou o título do filme.
    var nome: String {
        if ehEpisodio, let serie = OTAText.nonEmpty(serie) {
            if let numero = OTAText.nonEmpty(numero) { return serie + " " + numero }
            return serie
        }
        return titulo.isEmpty ? "Um título" : titulo
    }
}

extension CanalItem: Decodable {
    enum CodingKeys: String, CodingKey {
        case s, id, tipo, titulo, ano, dur, serieId, serie, ep, fundo, quadro, logo, a, b
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = OTAText.nonEmpty(c.lenientString(.id)) else {
            throw DecodingError.dataCorruptedError(forKey: CodingKeys.id, in: c, debugDescription: "id")
        }
        self.init(itemId: id)
        s = c.lenientString(.s) ?? ""
        tipo = c.lenient(String.self, .tipo) ?? "filme"
        titulo = c.lenient(String.self, .titulo) ?? ""
        ano = c.lenient(Int.self, .ano)
        dur = c.lenient(Double.self, .dur) ?? 0
        serieId = c.lenientString(.serieId)
        serie = c.lenient(String.self, .serie)
        numero = c.lenient(String.self, .ep)
        fundo = c.lenient(String.self, .fundo)
        quadro = c.lenient(String.self, .quadro)
        logo = c.lenient(String.self, .logo)
        a = c.lenient(Double.self, .a) ?? 0
        b = c.lenient(Double.self, .b) ?? 0
    }
}

struct CanalBloco: Decodable, Hashable, Sendable {
    var nome: String
    var itens: [CanalItem]

    init(nome: String, itens: [CanalItem]) {
        self.nome = nome
        self.itens = itens
    }

    enum CodingKeys: String, CodingKey { case nome, itens }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nome = c.lenient(String.self, .nome) ?? ""
        itens = (c.lenient([FailableDecodable<CanalItem>].self, .itens) ?? []).compactMap { $0.value }
    }
}

struct CanalDia: Decodable, Hashable, Identifiable, Sendable {
    /// "2026-12-23".
    var dia: String
    /// 6h desse dia (ms).
    var base: Double
    var blocos: [CanalBloco]

    var id: String { dia }

    init(dia: String, base: Double, blocos: [CanalBloco]) {
        self.dia = dia
        self.base = base
        self.blocos = blocos
    }

    enum CodingKeys: String, CodingKey { case dia, base, blocos }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dia = try c.decode(String.self, forKey: .dia)
        base = try c.decode(Double.self, forKey: .base)
        blocos = (c.lenient([FailableDecodable<CanalBloco>].self, .blocos) ?? []).compactMap { $0.value }
    }
}

/// `GET /api/canal` (também a resposta do PUT e do montar).
struct CanalGrade: Decodable, Sendable {
    var agora: Double
    var versao: String
    var vendo: [CasaPessoa]
    var hoje: String
    var dias: [CanalDia]

    init(agora: Double, versao: String, vendo: [CasaPessoa], hoje: String, dias: [CanalDia]) {
        self.agora = agora
        self.versao = versao
        self.vendo = vendo
        self.hoje = hoje
        self.dias = dias
    }

    enum CodingKeys: String, CodingKey { case agora, versao, vendo, hoje, dias }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agora = try c.decode(Double.self, forKey: .agora)
        versao = c.lenientString(.versao) ?? ""
        vendo = (c.lenient([FailableDecodable<CasaPessoa>].self, .vendo) ?? []).compactMap { $0.value }
        hoje = try c.decode(String.self, forKey: .hoje)
        dias = (c.lenient([FailableDecodable<CanalDia>].self, .dias) ?? []).compactMap { $0.value }
    }

    /// De hoje em diante (ontem só vem quando ainda tem algo no ar).
    var diasVisiveis: [CanalDia] { dias.filter { $0.dia >= hoje } }
}

/// `GET /api/canal/agora` e `POST /api/canal/vendo`.
struct CanalPulso: Decodable, Sendable {
    var agora: Double
    var versao: String
    var vendo: [CasaPessoa]

    enum CodingKeys: String, CodingKey { case agora, versao, vendo }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agora = try c.decode(Double.self, forKey: .agora)
        versao = c.lenientString(.versao) ?? ""
        vendo = (c.lenient([FailableDecodable<CasaPessoa>].self, .vendo) ?? []).compactMap { $0.value }
    }
}

/// Uma série da biblioteca (`GET /api/canal/acervo`, só admin).
struct CanalSerie: Decodable, Identifiable, Sendable {
    var id: String
    var nome: String
    var fundo: String?
    var eps: [CanalItem]

    enum CodingKeys: String, CodingKey { case id, nome, fundo, eps }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        nome = c.lenient(String.self, .nome) ?? ""
        fundo = c.lenient(String.self, .fundo)
        eps = (c.lenient([FailableDecodable<CanalItem>].self, .eps) ?? []).compactMap { $0.value }
    }
}

struct CanalAcervo: Decodable, Sendable {
    var filmes: [CanalItem]
    var series: [CanalSerie]

    init(filmes: [CanalItem], series: [CanalSerie]) {
        self.filmes = filmes
        self.series = series
    }

    enum CodingKeys: String, CodingKey { case filmes, series }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filmes = (c.lenient([FailableDecodable<CanalItem>].self, .filmes) ?? []).compactMap { $0.value }
        series = (c.lenient([FailableDecodable<CanalSerie>].self, .series) ?? []).compactMap { $0.value }
    }
}

/// O que está no ar e o que vem depois. Sem `no`, é intervalo até `prox`.
struct CanalSituacao: Equatable, Sendable {
    var no: CanalItem? = nil
    var prox: CanalItem? = nil

    var vazia: Bool { no == nil && prox == nil }
}

// MARK: - Contas

enum CanalConta {
    static let diaMs: Double = 86_400_000

    /// "21h25", "22h".
    static func hora(_ ms: Double) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: ms / 1000))
        let h = c.hour ?? 0, m = c.minute ?? 0
        return m == 0 ? "\(h)h" : "\(h)h" + String(format: "%02d", m)
    }

    /// "1:43", "1:02:03" (segundos arredondados).
    static func relogio(_ seg: Double) -> String {
        guard seg.isFinite else { return "0:00" }
        return OTAFormat.clock(max(0, seg).rounded())
    }

    /// Primeira letra maiúscula.
    static func cap(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let p = t.first else { return t }
        return String(p).uppercased() + String(t.dropFirst())
    }

    static func situacao(_ itens: [CanalItem], em ms: Double) -> CanalSituacao {
        guard let i = itens.firstIndex(where: { ms < $0.b }) else { return CanalSituacao() }
        if ms >= itens[i].a {
            return CanalSituacao(no: itens[i], prox: i + 1 < itens.count ? itens[i + 1] : nil)
        }
        return CanalSituacao(no: nil, prox: itens[i])
    }

    /// Pelo menos 2 min depois do fim, num múltiplo de 5 min (segundos do dia).
    static func proximoInicio(_ fim: Double) -> Double {
        ((fim + 120) / 300).rounded(.up) * 300
    }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? c.timeZone
        return c
    }()

    private static let semana = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"]
    private static let meses = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                                "agosto", "setembro", "outubro", "novembro", "dezembro"]

    /// Quantos dias `dia` está depois de `hoje`.
    static func distancia(_ dia: String, de hoje: String) -> Int {
        guard let d = JellyfinDate.parse(dia), let h = JellyfinDate.parse(hoje) else { return 0 }
        return Int((d.timeIntervalSince(h) / 86_400).rounded())
    }

    static func semanaDe(_ dia: String) -> String {
        guard let d = JellyfinDate.parse(dia) else { return "" }
        let i = utc.component(.weekday, from: d) - 1
        return semana.indices.contains(i) ? semana[i] : ""
    }

    /// "Hoje", "Amanhã", "Sexta".
    static func rotuloDia(_ dia: String, hoje: String) -> String {
        switch distancia(dia, de: hoje) {
        case 0: return "Hoje"
        case 1: return "Amanhã"
        default: return semanaDe(dia)
        }
    }

    /// "Quarta, 23 de dezembro".
    static func dataLonga(_ dia: String) -> String {
        guard let d = JellyfinDate.parse(dia) else { return "" }
        let c = utc.dateComponents([.day, .month], from: d)
        let m = (c.month ?? 1) - 1
        return "\(semanaDe(dia)), \(c.day ?? 1) de \(meses.indices.contains(m) ? meses[m] : "")"
    }

    /// "às 23h35", "amanhã às 9h".
    static func emBreve(_ x: CanalItem, hoje: String) -> String {
        let h = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: x.a / 1000))
        if distancia(x.dia, de: hoje) > 0 && h >= 6 {
            return rotuloDia(x.dia, hoje: hoje).lowercased() + " às " + hora(x.a)
        }
        return "às " + hora(x.a)
    }

    /// "Lu está vendo", "Lu e Vi estão vendo", "4 pessoas vendo"; no player, "Vi com você".
    static func fraseVendo(_ pessoas: [CasaPessoa], eu: String?, junto: Bool = false) -> String {
        if junto {
            let outros = pessoas.filter { !$0.isSame(asUserId: eu) }.map { cap($0.nome) }
            if outros.isEmpty { return "" }
            return (outros.count > 2 ? "\(outros.count) pessoas" : outros.joined(separator: " e ")) + " com você"
        }
        if pessoas.isEmpty { return "" }
        if pessoas.count > 2 { return "\(pessoas.count) pessoas vendo" }
        let nomes = pessoas.map { $0.isSame(asUserId: eu) ? "Você" : cap($0.nome) }
        return nomes.joined(separator: " e ") + (nomes.count > 1 ? " estão vendo" : " está vendo")
    }

    /// Velocidade para alcançar (ou esperar) o ponto de todo mundo, sem pulo na imagem.
    static func ritmo(_ atraso: Double, atual: Float) -> Float {
        if atraso > 1.5 { return 1.06 }
        if atraso < -1.5 { return 0.94 }
        return abs(atraso) < 0.35 ? 1 : atual
    }
}

// MARK: - Chamadas

extension CasaAPI {
    private func canalLer<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw CasaAPIError.formato
        }
    }

    /// `GET /api/canal` (a primeira do dia pode montar a grade: espera mais).
    func canal() async throws -> CanalGrade {
        try canalLer(CanalGrade.self, try await send("GET", "/canal", timeout: 25))
    }

    func canalAgora() async throws -> CanalPulso {
        try canalLer(CanalPulso.self, try await send("GET", "/canal/agora"))
    }

    /// `{item, pos, pausado}`, `{intervalo: true}` ou `{sair: true}`.
    func canalVendo(_ corpo: [String: Any]) async throws -> CanalPulso {
        try canalLer(CanalPulso.self, try await send("POST", "/canal/vendo", json: corpo))
    }

    func canalAcervo() async throws -> CanalAcervo {
        try canalLer(CanalAcervo.self, try await send("GET", "/canal/acervo", timeout: 25))
    }

    /// `PUT /api/canal/<dia>` (409 `ja_comecou` se mexer no que já começou).
    func canalGravar(dia: String, corpo: [String: Any]) async throws -> CanalGrade {
        try canalLer(CanalGrade.self, try await send("PUT", "/canal/" + CasaAPI.segment(dia), json: corpo, timeout: 25))
    }

    /// `POST /api/canal/<dia>/montar`: refaz sozinho daqui para a frente.
    func canalMontar(dia: String) async throws -> CanalGrade {
        try canalLer(CanalGrade.self, try await send("POST", "/canal/" + CasaAPI.segment(dia) + "/montar", timeout: 25))
    }
}
