import Foundation

// Bolão do filme (spec/recursos.md §15): tipos que voltam de `/api/bolao` e as contas, separadas
// das telas, iguais às do site (cine-capsula/public/bolao.js).

// MARK: - Tipos

/// Um palpite aberto: de quem é e a opção escolhida.
struct BolaoPalpite: Equatable, Sendable {
    let de: CasaPessoa
    let o: Int
}

struct BolaoPergunta: Identifiable, Equatable, Sendable {
    let id: String
    var chave: String
    var itemId: String
    var serieId: String?
    var titulo: String
    var de: CasaPessoa?
    var minha: Bool
    /// Segundo do filme em que ela aparece.
    var em: Double
    var pergunta: String
    var opcoes: [String]
    /// O meu palpite (nil = ainda não dei).
    var meu: Int?
    var pulei: Bool
    var aberta: Bool
    /// Quem já palpitou (sem dizer o quê).
    var palpitaram: [CasaPessoa]
    /// Só vêm depois de abrir.
    var certa: Int?
    var palpites: [BolaoPalpite]?

    func opcao(_ i: Int?) -> String {
        guard let i, opcoes.indices.contains(i) else { return "" }
        return opcoes[i]
    }
}

/// Um filme com bolão (`GET /api/bolao`), do jeito que o cartão mostra.
struct BolaoResumo: Identifiable, Equatable, Sendable {
    let chave: String
    var itemId: String
    var serieId: String?
    var titulo: String
    var perguntas: Int
    var palpites: Int
    /// Perguntas que ainda esperam por mim.
    var faltam: Int
    var abertas: Int
    var quem: [CasaPessoa]

    var id: String { chave }
}

// MARK: - Leitura tolerante do JSON

extension BolaoPalpite: Decodable {
    private enum CodingKeys: String, CodingKey {
        case de, o
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = try c.decode(CasaPessoa.self, forKey: .de)
        o = try c.decode(Int.self, forKey: .o)
    }
}

extension BolaoPergunta: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, chave, itemId, serieId, titulo, de, minha, em, pergunta, opcoes
        case meu, pulei, aberta, palpitaram, certa, palpites
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        chave = c.lenientString(.chave) ?? ""
        itemId = c.lenientString(.itemId) ?? ""
        serieId = OTAText.nonEmpty(c.lenientString(.serieId))
        titulo = c.lenient(String.self, .titulo) ?? ""
        de = c.lenient(CasaPessoa.self, .de)
        minha = c.lenient(Bool.self, .minha) ?? false
        em = c.lenient(Double.self, .em) ?? 0
        pergunta = c.lenient(String.self, .pergunta) ?? ""
        opcoes = c.lenient([String].self, .opcoes) ?? []
        meu = c.lenient(Int.self, .meu)
        pulei = c.lenient(Bool.self, .pulei) ?? false
        aberta = c.lenient(Bool.self, .aberta) ?? false
        let quem = c.lenient([FailableDecodable<CasaPessoa>].self, .palpitaram) ?? []
        palpitaram = quem.compactMap { $0.value }
        certa = c.lenient(Int.self, .certa)
        let ps = c.lenient([FailableDecodable<BolaoPalpite>].self, .palpites)
        palpites = ps.map { l in l.compactMap { $0.value } }
    }
}

extension BolaoResumo: Decodable {
    private enum CodingKeys: String, CodingKey {
        case chave, itemId, serieId, titulo, perguntas, palpites, faltam, abertas, quem
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = try c.decode(String.self, forKey: .chave)
        itemId = c.lenientString(.itemId) ?? ""
        serieId = OTAText.nonEmpty(c.lenientString(.serieId))
        titulo = c.lenient(String.self, .titulo) ?? ""
        perguntas = c.lenient(Int.self, .perguntas) ?? 0
        palpites = c.lenient(Int.self, .palpites) ?? 0
        faltam = c.lenient(Int.self, .faltam) ?? 0
        abertas = c.lenient(Int.self, .abertas) ?? 0
        let l = c.lenient([FailableDecodable<CasaPessoa>].self, .quem) ?? []
        quem = l.compactMap { $0.value }
    }
}

/// `POST /api/bolao/abrir`: quantas abriram agora e as perguntas do filme.
struct BolaoAbertura: Decodable, Sendable {
    let novas: Int
    let itens: [BolaoPergunta]

    private enum CodingKeys: String, CodingKey {
        case novas, itens
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        novas = c.lenient(Int.self, .novas) ?? 0
        let l = c.lenient([FailableDecodable<BolaoPergunta>].self, .itens) ?? []
        itens = l.compactMap { $0.value }
    }
}

// MARK: - Contas

enum BolaoConta {
    static let maxPergunta = 90
    static let maxOpcao = 40

    /// A primeira pergunta que o filme acabou de alcançar tocando (ou pulando 10 s); busca longa
    /// não pergunta.
    static func chegou(_ qs: [BolaoPergunta], antes: Double?, agora: Double, vistas: Set<String>) -> BolaoPergunta? {
        guard let antes, agora > antes, agora - antes <= 15 else { return nil }
        let l = qs.filter { q in
            !q.minha && !q.aberta && q.meu == nil && !q.pulei && !vistas.contains(q.id)
                && antes < q.em && agora >= q.em
        }
        return l.min { $0.em < $1.em }
    }

    /// Chegou a 90% do filme.
    static func acabou(t: Double?, dur: Double) -> Bool {
        guard let t, dur > 0 else { return false }
        return t >= 0.9 * dur
    }

    /// "Só Bia acertou." / "Você e Bia acertaram." / "Todo mundo acertou."
    static func frase(_ q: BolaoPergunta, eu: String?) -> String {
        let p = q.palpites ?? []
        if p.isEmpty { return "Ninguém palpitou." }
        let certos = p.filter { $0.o == q.certa }
        let souEu = certos.contains { DublagemConta.mesmo($0.de.id, eu) }
        var nomes = certos.filter { !DublagemConta.mesmo($0.de.id, eu) }.map { CasaTexto.nome($0.de.nome) }
        if souEu { nomes.insert("Você", at: 0) }
        guard let primeiro = nomes.first else {
            return p.count == 1 && DublagemConta.mesmo(p[0].de.id, eu) ? "Você errou." : "Ninguém acertou."
        }
        if nomes.count == p.count && p.count > 2 { return "Todo mundo acertou." }
        if nomes.count == 1 {
            return p.count > 1 ? "Só " + (souEu ? "você" : primeiro) + " acertou." : primeiro + " acertou."
        }
        return DublagemConta.juntar(nomes) + " acertaram."
    }

    private static let numeros = ["Nenhum", "Um", "Dois", "Três", "Quatro", "Cinco", "Seis", "Sete", "Oito", "Nove"]

    private static func numero(_ n: Int) -> String {
        numeros.indices.contains(n) ? numeros[n] : String(n)
    }

    static func lacrados(_ n: Int) -> String {
        n == 1 ? "Um palpite lacrado." : numero(n) + " palpites lacrados."
    }

    /// "Uma pergunta fechada" / "Duas perguntas fechadas".
    static func fechadas(_ n: Int) -> String {
        if n == 1 { return "Uma pergunta fechada" }
        return (n == 2 ? "Duas" : numero(n)) + " perguntas fechadas"
    }

    /// O que o cartão diz.
    static func resumo(_ x: BolaoResumo, visto: Bool) -> String {
        let ja = x.palpites > 0 ? lacrados(x.palpites) : ""
        if x.abertas > 0 && x.faltam == 0 { return "Os palpites já abriram." }
        if x.faltam > 0 {
            if visto { return "Você já viu o filme. Dá para abrir os palpites." }
            if !ja.isEmpty { return ja + " Falta o seu." }
            return x.perguntas == 1 ? "Tem uma pergunta no meio do filme." : "Tem perguntas no meio do filme."
        }
        if x.palpites == 0 { return "Ninguém palpitou ainda." }
        return ja + (x.palpites == 1 ? " Abre" : " Abrem") + " no fim do filme."
    }

    /// "Você respondeu X. Abre no fim do filme, junto com o palpite de Vi."
    static func lacrado(_ q: BolaoPergunta, opcao: Int, eu: String?) -> String {
        let outros = q.palpitaram.filter { !DublagemConta.mesmo($0.id, eu) }.map { CasaTexto.nome($0.nome) }
        var s = "Você respondeu " + q.opcao(opcao) + ". Abre no fim do filme"
        if !outros.isEmpty {
            s += ", junto com " + (outros.count > 1 ? "os palpites" : "o palpite") + " de " + DublagemConta.juntar(outros)
        }
        return s + "."
    }

    /// Os meus primeiro.
    static func palpitesEmOrdem(_ q: BolaoPergunta, eu: String?) -> [BolaoPalpite] {
        let l = q.palpites ?? []
        return l.filter { DublagemConta.mesmo($0.de.id, eu) } + l.filter { !DublagemConta.mesmo($0.de.id, eu) }
    }

    /// Quem palpitou nas perguntas fechadas, cada pessoa uma vez.
    static func quemPalpitou(_ qs: [BolaoPergunta]) -> [CasaPessoa] {
        var out: [CasaPessoa] = []
        for p in qs.flatMap({ $0.palpitaram }) where !out.contains(where: { DublagemConta.mesmo($0.id, p.id) }) {
            out.append(p)
        }
        return out
    }

    /// O que impede de criar (nil = pode).
    static func problema(pergunta: String, respostas: [String], certa: Int) -> String? {
        let todas = respostas.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let cheias = todas.filter { !$0.isEmpty }
        if pergunta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Escreva a pergunta." }
        if cheias.count < 2 { return "Coloque pelo menos duas respostas." }
        if !todas.indices.contains(certa) || todas[certa].isEmpty { return "A resposta marcada como certa está vazia." }
        if Set(cheias.map { $0.lowercased() }).count < cheias.count { return "Tem duas respostas iguais." }
        return nil
    }
}
