import Foundation

// Dublagem da casa (spec/recursos.md §14): tipos que voltam de `/api/dublagens` e as contas,
// separadas das telas, iguais às do site (cine-capsula/public/dublagem.js).

// MARK: - Tipos

struct DublagemPersonagem: Identifiable, Equatable, Sendable {
    let id: String
    var nome: String
    /// Quem faz a voz (nil = quem quiser).
    var de: CasaPessoa?
}

struct DublagemFala: Identifiable, Equatable, Sendable {
    let id: String
    /// Id do personagem.
    var p: String
    /// Começo e fim, em segundos da cena.
    var a: Double
    var b: Double
    var t: String
    var gravada: Bool = false
    /// Nome do arquivo da voz (muda a cada gravação).
    var voz: String? = nil
    /// Acerto de tempo, em segundos (−2 a 2).
    var ajuste: Double = 0
    /// Instante da cena em que a gravação começa.
    var desde: Double = 0
}

struct DublagemCena: Identifiable, Equatable, Sendable {
    enum Estado: String, Sendable {
        case preparando
        case roteiro
        case erro
    }

    let id: String
    var titulo: String
    var de: CasaPessoa?
    var minha: Bool
    var itemId: String
    var chave: String
    var serieId: String?
    var filme: String
    /// Onde a cena começa no filme e quanto dura (segundos).
    var ini: Double
    var dur: Double
    var estado: Estado
    var chamada: Bool
    var pronta: Bool
    var prontaEm: String?
    var personagens: [DublagemPersonagem]
    var falas: [DublagemFala]
    /// Número da mistura pronta (nil = ainda não há).
    var mix: Int?
    var misturando: Bool
    var mixErro: Bool

    func personagem(_ id: String) -> DublagemPersonagem? {
        personagens.first { $0.id == id }
    }
}

// MARK: - Leitura tolerante do JSON

extension DublagemPersonagem: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, nome, de
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nome = c.lenient(String.self, .nome) ?? ""
        de = c.lenient(CasaPessoa.self, .de)
    }
}

extension DublagemFala: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, p, a, b, t, gravada, voz, ajuste, desde
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        p = c.lenient(String.self, .p) ?? ""
        a = c.lenient(Double.self, .a) ?? 0
        b = c.lenient(Double.self, .b) ?? 0
        t = c.lenient(String.self, .t) ?? ""
        gravada = c.lenient(Bool.self, .gravada) ?? false
        voz = c.lenient(String.self, .voz)
        ajuste = c.lenient(Double.self, .ajuste) ?? 0
        desde = c.lenient(Double.self, .desde) ?? 0
    }
}

extension DublagemCena: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, titulo, de, minha, itemId, chave, serieId, filme, ini, dur, estado
        case chamada, pronta, prontaEm, personagens, falas, mix, misturando, mixErro
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        titulo = c.lenient(String.self, .titulo) ?? DublagemTexto.semNome
        de = c.lenient(CasaPessoa.self, .de)
        minha = c.lenient(Bool.self, .minha) ?? false
        itemId = c.lenientString(.itemId) ?? ""
        chave = c.lenientString(.chave) ?? ""
        serieId = OTAText.nonEmpty(c.lenientString(.serieId))
        filme = c.lenient(String.self, .filme) ?? ""
        ini = c.lenient(Double.self, .ini) ?? 0
        dur = c.lenient(Double.self, .dur) ?? 0
        estado = Estado(rawValue: c.lenient(String.self, .estado) ?? "") ?? .erro
        chamada = c.lenient(Bool.self, .chamada) ?? false
        pronta = c.lenient(Bool.self, .pronta) ?? false
        prontaEm = c.lenient(String.self, .prontaEm)
        let ps = c.lenient([FailableDecodable<DublagemPersonagem>].self, .personagens) ?? []
        personagens = ps.compactMap { $0.value }
        let fs = c.lenient([FailableDecodable<DublagemFala>].self, .falas) ?? []
        falas = fs.compactMap { $0.value }
        mix = c.lenient(Int.self, .mix)
        misturando = c.lenient(Bool.self, .misturando) ?? false
        mixErro = c.lenient(Bool.self, .mixErro) ?? false
    }
}

// MARK: - Contas

enum DublagemConta {
    /// Quanto do filme vira cena, e os limites do servidor.
    static let trecho: Double = 24
    static let maxFalas = 16
    static let maxPersonagens = 6

    /// "A, B e C".
    static func juntar(_ l: [String]) -> String {
        guard l.count > 1, let ultimo = l.last else { return l.first ?? "" }
        return l.dropLast().joined(separator: ", ") + " e " + ultimo
    }

    /// `Math.round` do site com duas casas.
    static func r2(_ x: Double) -> Double {
        (x * 100 + 0.5).rounded(.down) / 100
    }

    /// 1.25 → "1,3 s".
    static func seg(_ n: Double) -> String {
        let d = (n * 10 + 0.5).rounded(.down) / 10
        return String(format: "%.1f", d).replacingOccurrences(of: ".", with: ",") + " s"
    }

    /// A mesma pessoa? (ids com ou sem hífens; nil só é igual a nil)
    static func mesmo(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return CasaPessoa.normalize(a) == CasaPessoa.normalize(b)
    }

    /// De quem ainda falta a voz (cada pessoa uma vez; nil = qualquer um).
    static func faltaVoz(_ d: DublagemCena) -> [CasaPessoa?] {
        var out: [CasaPessoa?] = []
        for f in d.falas where !f.gravada {
            let de = d.personagem(f.p)?.de
            if !out.contains(where: { mesmo($0?.id, de?.id) }) { out.append(de) }
        }
        return out
    }

    /// Falas que esta pessoa pode gravar.
    static func minhasFalas(_ d: DublagemCena, _ eu: String?) -> [DublagemFala] {
        d.falas.filter { f in
            guard let p = d.personagem(f.p) else { return false }
            return podeFazer(p, eu)
        }
    }

    static func podeFazer(_ p: DublagemPersonagem, _ eu: String?) -> Bool {
        guard let de = p.de else { return true }
        return mesmo(de.id, eu)
    }

    static func faltaMinha(_ d: DublagemCena, _ eu: String?) -> Bool {
        minhasFalas(d, eu).contains { !$0.gravada }
    }

    enum Ponta {
        case comeco
        case fim
    }

    /// Mexe no começo ou no fim de uma fala sem sair da cena nem ficar curta demais.
    static func esticar(_ f: DublagemFala, _ ponta: Ponta, _ passo: Double, _ dur: Double) -> DublagemFala {
        var n = f
        switch ponta {
        case .comeco: n.a = r2(max(0, min(f.b - 0.4, f.a + passo)))
        case .fim: n.b = r2(min(dur, max(f.a + 0.4, f.b + passo)))
        }
        return n
    }

    /// Onde cabe uma fala nova a partir de `t` (até 2,5 s, sem passar por cima da seguinte).
    static func vaga(_ falas: [DublagemFala], _ t: Double, _ dur: Double) -> (a: Double, b: Double)? {
        let a = max(0, min(dur - 0.6, t))
        if falas.contains(where: { a >= $0.a - 0.05 && a < $0.b }) { return nil }
        let prox = falas.map { $0.a }.filter { $0 > a }.min()
        let b = min(dur, a + 2.5, prox ?? .infinity)
        guard b - a >= 0.5 else { return nil }
        return (r2(a), r2(b))
    }

    /// Largura do texto na tira: acompanha a duração da fala, sem esticar a ponto de deformar.
    static func largura(_ t: String, _ w: Double) -> Double {
        max(20, min(w - 14, Double(t.utf16.count) * 28))
    }

    /// Mais de 24 letras por segundo ninguém consegue dizer.
    static func corrido(_ f: DublagemFala) -> Bool {
        let n = Double(f.t.utf16.count)
        return n > 12 && n / (f.b - f.a) > 24
    }

    /// Espaços repetidos viram um e o começo fica sem espaço (o campo do roteiro).
    static func limpar(_ s: String) -> String {
        var out = ""
        var espaco = false
        for c in s {
            if c.isWhitespace {
                espaco = !out.isEmpty
            } else {
                if espaco { out.append(" ") }
                espaco = false
                out.append(c)
            }
        }
        if espaco { out.append(" ") }
        return out
    }

    /// 12 letras hexadecimais, como o servidor faz.
    static func novoId() -> String {
        (0..<6).map { _ in String(format: "%02x", Int(UInt8.random(in: 0...255))) }.joined()
    }

    /// Primeiro o que espera por mim, depois as prontas, depois o resto.
    static func ordem(_ l: [DublagemCena], _ eu: String?) -> [DublagemCena] {
        func peso(_ d: DublagemCena) -> Int {
            if d.pronta { return 1 }
            return d.estado == .roteiro && faltaMinha(d, eu) ? 0 : 2
        }
        let pares = l.enumerated().map { (i: $0.offset, peso: peso($0.element), d: $0.element) }
        return pares.sorted { $0.peso != $1.peso ? $0.peso < $1.peso : $0.i < $1.i }.map { $0.d }
    }

    /// Cena pronta há menos de uma semana: cartão grande, uma por vez.
    static func estreia(_ l: [DublagemCena], agora: Date = Date()) -> DublagemCena? {
        l.filter { d in
            guard d.pronta, let em = JellyfinDate.parse(d.prontaEm) else { return false }
            return agora.timeIntervalSince(em) < 7 * 86_400
        }
        .max { ($0.prontaEm ?? "") < ($1.prontaEm ?? "") }
    }

    /// Nome do arquivo do "Mandar no grupo" (sem acento, com traços).
    static func nomeArquivo(_ titulo: String) -> String {
        var s = ""
        for u in OTAText.norm(titulo).unicodeScalars {
            if u.isASCII, CharacterSet.alphanumerics.contains(u) || u == "_" {
                s.unicodeScalars.append(u)
            } else if CharacterSet.whitespaces.contains(u) {
                s.append(" ")
            }
        }
        let partes = s.split(separator: " ").map { String($0) }
        return (partes.isEmpty ? "cena" : partes.joined(separator: "-")) + ".mp4"
    }

    /// Mediana (o começo da gravação medido em vários quadros).
    static func mediana(_ l: [Double]) -> Double? {
        guard !l.isEmpty else { return nil }
        let s = l.sorted()
        let m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }
}

// MARK: - Textos

enum DublagemTexto {
    static let semNome = "Cena sem nome"
    static let feitoEmCasa = "Feito em casa"
    static let semConexao = "Sem conexão com o OTA Cine."
    static let naoDeuCerto = "Não deu certo. Tente de novo."

    static func erro(_ e: Error) -> String {
        if let c = e as? CasaAPIError, c == .semAPI { return semConexao }
        return naoDeuCerto
    }

    /// "Você", "Vi" ou "Quem quiser".
    static func nome(_ p: CasaPessoa?, eu: String?) -> String {
        guard let p else { return "Quem quiser" }
        return DublagemConta.mesmo(p.id, eu) ? "Você" : CasaTexto.nome(p.nome)
    }

    /// "Falta a voz de você, Vi e mais alguém"
    static func faltaVoz(_ d: DublagemCena, eu: String?, contaEu: Bool) -> String {
        let nomes = DublagemConta.faltaVoz(d).map { p -> String in
            guard let p else { return "mais alguém" }
            if contaEu && DublagemConta.mesmo(p.id, eu) { return "você" }
            return CasaTexto.nome(p.nome)
        }
        return "Falta a voz de " + DublagemConta.juntar(nomes)
    }

    /// Linha pequena do cartão.
    static func estado(_ d: DublagemCena, eu: String?) -> String {
        if d.estado == .preparando { return "Separando a cena…" }
        if d.estado == .erro { return "Não deu certo. Toque para ver." }
        if !d.chamada && d.minha && !d.pronta {
            return d.falas.contains { $0.gravada } ? "Falta gravar o resto" : "Escreva as falas"
        }
        if d.pronta {
            let nomes = elenco(d).map { DublagemConta.mesmo($0.id, eu) ? "você" : CasaTexto.nome($0.nome) }
            return "Com " + DublagemConta.juntar(nomes)
        }
        if DublagemConta.faltaMinha(d, eu) { return "Falta a sua voz" }
        return faltaVoz(d, eu: eu, contaEu: false)
    }

    /// Quem tem personagem com fala, cada pessoa uma vez.
    static func elenco(_ d: DublagemCena) -> [CasaPessoa] {
        var out: [CasaPessoa] = []
        for p in d.personagens {
            guard let de = p.de, d.falas.contains(where: { $0.p == p.id }) else { continue }
            if !out.contains(where: { DublagemConta.mesmo($0.id, de.id) }) { out.append(de) }
        }
        return out
    }

    static func tempo(_ f: DublagemFala) -> String {
        DublagemConta.seg(f.b - f.a) + (DublagemConta.corrido(f) ? ", é texto demais para esse tempo" : "")
    }

    /// "0,2 s antes" / "0,2 s depois" / "No tempo".
    static func ajuste(_ n: Double) -> String {
        if n == 0 { return "No tempo" }
        return DublagemConta.seg(abs(n)) + (n < 0 ? " antes" : " depois")
    }
}
