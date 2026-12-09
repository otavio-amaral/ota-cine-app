import Foundation

// Modo inglês e Caderno de falas (spec/recursos.md §6): textos, contas puras e o que fica
// guardado só no aparelho, por pessoa:
//
// | Chave               | Conteúdo                                                          |
// |---------------------|-------------------------------------------------------------------|
// | `cine.ingles.<uid>` | `{pref, filmes: {"<itemId>": bool}, ordem}` ("Só quando eu pedir") |
// | `cine.falas.<uid>`  | `[{chave, itemId, titulo, t, texto, quando}]` (no máximo 500)      |

// MARK: - Textos (iguais aos do site)

enum InglesTexto {
    static let soQuandoPedir = "Só quando eu pedir"
    static let oQueEleDisse = "O que ele disse?"
    static let legendaEscondida = "Legenda escondida. Segure o dedo no vídeo para ver."
    static let carregando = "A legenda ainda está carregando."
    static let semFalaAntes = "Ainda não tem fala antes daqui."
    static let falaGuardada = "Fala guardada"
    static let guardarFala = "Guardar a fala"
}

enum FalasTexto {
    static let titulo = "Caderno de falas"
    static func falas(_ n: Int) -> String { OTAFormat.plural(n, "fala", "falas") }
    static let vazio = "Seu caderno ainda está vazio"
    static let vazioTexto = "Toque numa legenda enquanto assiste para guardar a fala aqui."
    static let apagar = "Apagar"
    static func apagarRotulo(_ t: Double) -> String { "Apagar a fala de " + OTAFormat.clock(t) }
    static let apagada = "Fala apagada"
    static let assistirDaqui = "Assistir a partir daqui"
    static let filme = "Filme"
}

// MARK: - Contas

enum InglesConta {
    /// Uma casa decimal (`r1` do site).
    static func r1(_ x: Double) -> Double {
        guard x.isFinite else { return 0 }
        return (x * 10).rounded() / 10
    }

    static func ehIngles(_ lang: String?) -> Bool {
        let l = (lang ?? "").lowercased()
        return l == "eng" || l == "en"
    }

    static func ehPortugues(_ lang: String?) -> Bool {
        let l = (lang ?? "").lowercased()
        return l == "por" || l == "pt" || l == "pt-br"
    }

    /// A legenda pt-BR do arquivo (a que serve ao Modo inglês, ao cartão da cena e ao Modo
    /// cama): a primeira sem "forçada" e sem "para surdos", senão a primeira sem "forçada".
    static func indicePt(_ subs: [MediaStream]) -> Int? {
        let pts = subs.filter { $0.isTextSubtitleStream != false && ehPortugues($0.language) }
        if let s = pts.first(where: { $0.isForced != true && $0.isHearingImpaired != true }) { return s.index }
        return pts.first(where: { $0.isForced != true })?.index
    }

    /// `revealWindow`: a última fala que começa até `t` (+0,05). Mostra só até o fim dela
    /// (ou da seguinte, se ela começa em menos de 0,6 s) e volta para 0,3 s antes do começo.
    static func janela(_ cues: [PlayerCue], em t: Double, agora: TimeInterval) -> InglesRevelacao? {
        var i = -1
        var k = 0
        while k < cues.count && cues[k].start <= t + 0.05 {
            i = k
            k += 1
        }
        guard i >= 0 else { return nil }
        let c = cues[i]
        var ate = c.end
        if i + 1 < cues.count {
            let next = cues[i + 1]
            if next.start - c.end < 0.6 { ate = max(c.end, next.end) }
        }
        return InglesRevelacao(desde: c.start, pulo: max(0, c.start - 0.3), ate: ate, quando: agora, chegou: false)
    }
}

/// O "O que ele disse?" em andamento: a legenda aparece de `desde` até `ate` depois que o
/// pulo para trás chega (na Sessão a dois ele vem pelo SyncPlay).
struct InglesRevelacao: Equatable {
    var desde: Double
    var pulo: Double
    var ate: Double
    /// Quando foi pedido (uptime): sem chegar em 5 s, desiste.
    var quando: TimeInterval
    var chegou: Bool

    /// A janela atualizada para o tempo `t`; nil quando acabou.
    func atualizada(em t: Double, agora: TimeInterval) -> InglesRevelacao? {
        var r = self
        if !r.chegou && t >= r.pulo - 0.5 && t < r.desde + 0.6 { r.chegou = true }
        if r.chegou && (t >= r.ate || t < r.pulo - 1) { return nil }
        if !r.chegou && agora - r.quando > 5 { return nil }
        return r
    }

    func mostrando(em t: Double) -> Bool { chegou && t < ate }
}

// MARK: - "Só quando eu pedir" (por pessoa, por filme e como preferência)

struct InglesEscolhas: Codable, Equatable {
    var pref: Bool
    var filmes: [String: Bool]
    /// Ordem em que os filmes foram escolhidos (os mais antigos saem depois de 100).
    var ordem: [String]

    init(pref: Bool = false, filmes: [String: Bool] = [:], ordem: [String] = []) {
        self.pref = pref
        self.filmes = filmes
        self.ordem = ordem
    }

    enum CodingKeys: String, CodingKey { case pref, filmes, ordem }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pref = c.lenient(Bool.self, .pref) ?? false
        filmes = c.lenient([String: Bool].self, .filmes) ?? [:]
        ordem = c.lenient([String].self, .ordem) ?? []
    }
}

enum InglesLocal {
    static func key(_ uid: String) -> String { "cine.ingles.\(uid)" }

    static func ler(_ uid: String) -> InglesEscolhas {
        CasaLocal.read(InglesEscolhas.self, key(uid)) ?? InglesEscolhas()
    }

    /// Ligado neste filme: a escolha do filme, senão a preferência.
    static func pedir(uid: String, itemId: String) -> Bool {
        let v = ler(uid)
        return v.filmes[itemId] ?? v.pref
    }

    static func guardar(_ on: Bool, uid: String, itemId: String) {
        guard !uid.isEmpty, !itemId.isEmpty else { return }
        var v = ler(uid)
        v.ordem.removeAll { $0 == itemId }
        v.ordem.append(itemId)
        v.filmes[itemId] = on
        v.pref = on
        while v.ordem.count > 100 {
            let velho = v.ordem.removeFirst()
            v.filmes[velho] = nil
        }
        CasaLocal.write(v, key(uid))
    }
}

// MARK: - Caderno de falas

struct Fala: Codable, Hashable, Identifiable {
    var chave: String
    var itemId: String
    var titulo: String
    /// Começo da fala no filme (segundos, uma casa).
    var t: Double
    var texto: String
    /// ISO 8601.
    var quando: String

    var id: String { chave + "|" + String(t) }

    init(chave: String, itemId: String, titulo: String, t: Double, texto: String, quando: String) {
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.t = t
        self.texto = texto
        self.quando = quando
    }

    enum CodingKeys: String, CodingKey { case chave, itemId, titulo, t, texto, quando }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = c.lenient(String.self, .itemId) ?? ""
        titulo = c.lenient(String.self, .titulo) ?? ""
        if let n = c.lenient(Double.self, .t), n.isFinite {
            t = n
        } else if let s = c.lenient(String.self, .t), let n = Double(s), n.isFinite {
            t = n
        } else {
            t = 0
        }
        texto = c.lenient(String.self, .texto) ?? ""
        quando = c.lenient(String.self, .quando) ?? ""
    }
}

/// As falas de um filme no caderno.
struct FalasGrupo: Identifiable, Equatable {
    let chave: String
    var itemId: String
    var titulo: String
    var falas: [Fala]

    var id: String { chave }
}

enum FalasConta {
    /// `addFala`: sem repetir a mesma fala (mesma chave e |Δt| < 0,05); no máximo 500.
    static func juntar(_ lista: [Fala], _ f: Fala) -> [Fala] {
        var all = lista.filter { !($0.chave == f.chave && abs($0.t - f.t) < 0.05) }
        all.append(f)
        return Array(all.suffix(500))
    }

    /// `falasPorFilme`: o filme da fala mais nova primeiro; dentro dele, a fala mais nova primeiro.
    static func porFilme(_ lista: [Fala]) -> [FalasGrupo] {
        var ordem: [String] = []
        var grupos: [String: FalasGrupo] = [:]
        for f in lista where !f.chave.isEmpty {
            if var g = grupos[f.chave] {
                g.falas.append(f)
                if !f.itemId.isEmpty { g.itemId = f.itemId }
                if !f.titulo.isEmpty { g.titulo = f.titulo }
                grupos[f.chave] = g
            } else {
                ordem.append(f.chave)
                grupos[f.chave] = FalasGrupo(chave: f.chave, itemId: f.itemId, titulo: f.titulo, falas: [f])
            }
        }
        func q(_ f: Fala) -> Double { CasaLocal.date(f.quando)?.timeIntervalSince1970 ?? 0 }
        var out: [FalasGrupo] = ordem.compactMap { grupos[$0] }
        for i in out.indices {
            out[i].falas.sort { q($0) > q($1) }
        }
        out.sort { a, b in
            let qa = a.falas.first.map { q($0) } ?? 0
            let qb = b.falas.first.map { q($0) } ?? 0
            return qa > qb
        }
        return out
    }
}

enum FalasLocal {
    /// Mandado a cada mudança (o player guarda, a tela do caderno recarrega).
    static let mudou = Notification.Name("OTACine.falasMudou")

    static func key(_ uid: String) -> String { "cine.falas.\(uid)" }

    static func lista(_ uid: String) -> [Fala] {
        let raw = CasaLocal.read([FailableDecodable<Fala>].self, key(uid)) ?? []
        return raw.compactMap { $0.value }.filter { !$0.chave.isEmpty && !$0.texto.isEmpty }
    }

    static func gravar(_ falas: [Fala], uid: String) {
        guard !uid.isEmpty else { return }
        CasaLocal.write(falas, key(uid))
        NotificationCenter.default.post(name: mudou, object: nil)
    }

    static func guardar(_ f: Fala, uid: String) {
        gravar(FalasConta.juntar(lista(uid), f), uid: uid)
    }

    static func apagar(_ f: Fala, uid: String) {
        gravar(lista(uid).filter { !($0.chave == f.chave && abs($0.t - f.t) < 0.05) }, uid: uid)
    }
}
