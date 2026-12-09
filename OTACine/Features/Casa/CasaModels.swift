import Foundation

// Tipos que voltam da API da casa (spec/recursos.md §0.3.1, §1, §3, §5, §8 e §9), lidos de
// forma tolerante: campo ausente ou de outro tipo vira vazio, chave desconhecida é ignorada.
// O JSON vem em camelCase português (o decodificador padrão, sem a troca do Jellyfin).

// MARK: - Nota do curador (§3)

/// `{texto, posCreditos, chegada, autor, atualizado}` (mais `itemId` e `titulo`).
struct CasaNota: Decodable, Hashable, Sendable {
    var texto: String?
    /// Segundos do filme onde começa a cena depois dos créditos.
    var posCreditos: Double?
    /// Linha de chegada (§4): "chegou a pedido da Vi".
    var chegada: String?
    var autor: CasaPessoa?
    var atualizado: String?
    var itemId: String?
    var titulo: String?

    init(texto: String? = nil, posCreditos: Double? = nil, chegada: String? = nil, autor: CasaPessoa? = nil,
         atualizado: String? = nil, itemId: String? = nil, titulo: String? = nil) {
        self.texto = texto
        self.posCreditos = posCreditos
        self.chegada = chegada
        self.autor = autor
        self.atualizado = atualizado
        self.itemId = itemId
        self.titulo = titulo
    }

    enum CodingKeys: String, CodingKey {
        case texto, posCreditos, chegada, autor, atualizado, itemId, titulo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        texto = CasaNota.limpo(c.lenient(String.self, .texto))
        var pos: Double? = c.lenient(Double.self, .posCreditos)
        if pos == nil, let s = c.lenient(String.self, .posCreditos) { pos = Double(s) }
        if let p = pos, !(p.isFinite && p > 0) { pos = nil }
        posCreditos = pos
        chegada = CasaNota.limpo(c.lenient(String.self, .chegada))
        // `autor` é `{id, nome}`; aceita também só o nome (versão antiga).
        if let p = c.lenient(CasaPessoa.self, .autor) {
            autor = p
        } else if let nome = c.lenient(String.self, .autor), !nome.isEmpty {
            autor = CasaPessoa(id: "", nome: nome)
        } else {
            autor = nil
        }
        atualizado = c.lenient(String.self, .atualizado)
        itemId = c.lenientString(.itemId)
        titulo = c.lenient(String.self, .titulo)
    }

    /// Nada para mostrar nem guardar.
    var vazia: Bool { texto == nil && posCreditos == nil && chegada == nil }

    private static func limpo(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
}

// MARK: - Nossa lista (§8)

struct CasaNossaListaItem: Decodable, Hashable, Sendable {
    let chave: String
    let itemId: String?
    let titulo: String?
    let por: CasaPessoa?
    let em: String?

    enum CodingKeys: String, CodingKey {
        case chave, itemId, titulo, por, em
    }

    init(chave: String, itemId: String? = nil, titulo: String? = nil, por: CasaPessoa? = nil, em: String? = nil) {
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.por = por
        self.em = em
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = c.lenientString(.itemId)
        titulo = c.lenient(String.self, .titulo)
        por = c.lenient(CasaPessoa.self, .por)
        em = c.lenient(String.self, .em)
    }
}

/// Onde os dois pararam (`progresso[chave] = {seg, em}`).
struct CasaProgressoConjunto: Decodable, Hashable, Sendable {
    let seg: Double
    let em: String?

    enum CodingKeys: String, CodingKey {
        case seg, em
    }

    init(seg: Double, em: String? = nil) {
        self.seg = seg
        self.em = em
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seg = c.lenient(Double.self, .seg) ?? Double(c.lenient(String.self, .seg) ?? "") ?? 0
        em = c.lenient(String.self, .em)
    }
}

/// `{com:{id,nome}, itens:[…], progresso:{"<chave>":{seg, em}}}`.
struct CasaNossaLista: Decodable, Hashable, Sendable {
    let com: CasaPessoa?
    let itens: [CasaNossaListaItem]
    let progresso: [String: CasaProgressoConjunto]

    enum CodingKeys: String, CodingKey {
        case com, itens, progresso
    }

    init(com: CasaPessoa?, itens: [CasaNossaListaItem], progresso: [String: CasaProgressoConjunto] = [:]) {
        self.com = com
        self.itens = itens
        self.progresso = progresso
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        com = c.lenient(CasaPessoa.self, .com)
        itens = (c.lenient([FailableDecodable<CasaNossaListaItem>].self, .itens) ?? []).compactMap { $0.value }
            .filter { !$0.chave.isEmpty }
        let raw = c.lenient([String: FailableDecodable<CasaProgressoConjunto>].self, .progresso) ?? [:]
        var out: [String: CasaProgressoConjunto] = [:]
        for (chave, p) in raw {
            if let v = p.value, v.seg > 0 { out[chave] = v }
        }
        progresso = out
    }

    func contem(_ chave: String) -> Bool { itens.contains { $0.chave == chave } }
}

// MARK: - Pedidos (§9.1)

/// `{id, de:{id,nome}, titulo, ano, recado, tmdbId, status, resposta, criado, atualizado}`.
struct CasaPedido: Decodable, Hashable, Identifiable, Sendable {
    let id: String
    let de: CasaPessoa?
    let titulo: String
    let ano: Int?
    let recado: String?
    let tmdbId: Int?
    /// `pedido` | `vou_buscar` | `chegou` | `nao_achei`.
    let status: String
    let resposta: String?
    let criado: String?
    let atualizado: String?

    enum CodingKeys: String, CodingKey {
        case id, de, titulo, ano, recado, tmdbId, status, resposta, criado, atualizado
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        de = c.lenient(CasaPessoa.self, .de)
        titulo = c.lenient(String.self, .titulo) ?? ""
        ano = c.lenient(Int.self, .ano) ?? Int(c.lenient(String.self, .ano) ?? "")
        recado = c.lenient(String.self, .recado)
        tmdbId = c.lenient(Int.self, .tmdbId) ?? Int(c.lenient(String.self, .tmdbId) ?? "")
        status = c.lenient(String.self, .status) ?? "pedido"
        resposta = c.lenient(String.self, .resposta)
        criado = c.lenient(String.self, .criado)
        atualizado = c.lenient(String.self, .atualizado)
    }
}

// MARK: - Diário (§5.1)

/// Uma avaliação (a própria, em `GET /api/diario` e `minha`).
struct CasaAvaliacao: Decodable, Hashable, Sendable {
    let chave: String
    let itemId: String?
    let titulo: String?
    /// 1–5 ou nil.
    let estrelas: Int?
    let frase: String?
    /// Ids de quem assistiu junto.
    let com: [String]
    let em: String?

    enum CodingKeys: String, CodingKey {
        case chave, itemId, titulo, estrelas, frase, com, em
    }

    init(chave: String, itemId: String? = nil, titulo: String? = nil, estrelas: Int?, frase: String?,
         com: [String] = [], em: String? = nil) {
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.estrelas = estrelas
        self.frase = frase
        self.com = com
        self.em = em
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = c.lenientString(.itemId)
        titulo = c.lenient(String.self, .titulo)
        estrelas = CasaAvaliacao.estrelas(c.lenient(Int.self, .estrelas) ?? c.lenient(Double.self, .estrelas).map { Int($0.rounded()) })
        frase = OTAText.nonEmpty(c.lenient(String.self, .frase)?.trimmingCharacters(in: .whitespacesAndNewlines))
        com = (c.lenient([FailableDecodable<String>].self, .com) ?? []).compactMap { $0.value }.filter { !$0.isEmpty }
        em = c.lenient(String.self, .em)
    }

    static func estrelas(_ n: Int?) -> Int? {
        guard let n, n >= 1 else { return nil }
        return min(5, n)
    }
}

/// Avaliação de outra pessoa (`outras`).
struct CasaAvaliacaoOutra: Decodable, Hashable, Sendable {
    let de: CasaPessoa?
    let estrelas: Int?
    let frase: String?

    enum CodingKeys: String, CodingKey {
        case de, estrelas, frase
    }

    init(de: CasaPessoa?, estrelas: Int?, frase: String?) {
        self.de = de
        self.estrelas = estrelas
        self.frase = frase
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = c.lenient(CasaPessoa.self, .de)
        estrelas = CasaAvaliacao.estrelas(c.lenient(Int.self, .estrelas) ?? c.lenient(Double.self, .estrelas).map { Int($0.rounded()) })
        frase = OTAText.nonEmpty(c.lenient(String.self, .frase)?.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// `GET /api/diario/:chave` → `{minha, outras, contagem}` (revelação às cegas).
struct CasaDiarioFilme: Decodable, Hashable, Sendable {
    let minha: CasaAvaliacao?
    let outras: [CasaAvaliacaoOutra]
    /// Quantas outras pessoas avaliaram (vem mesmo quando `outras` vem vazio).
    let contagem: Int

    enum CodingKeys: String, CodingKey {
        case minha, outras, contagem
    }

    init(minha: CasaAvaliacao?, outras: [CasaAvaliacaoOutra], contagem: Int) {
        self.minha = minha
        self.outras = outras
        self.contagem = contagem
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minha = c.lenient(CasaAvaliacao.self, .minha)
        let lista = (c.lenient([FailableDecodable<CasaAvaliacaoOutra>].self, .outras) ?? []).compactMap { $0.value }
        outras = lista
        contagem = max(c.lenient(Int.self, .contagem) ?? 0, lista.count)
    }

    /// Já avaliou com estrelas: as avaliações das outras pessoas aparecem.
    var revelado: Bool { minha?.estrelas != nil }
}

// MARK: - Histórico (§1)

/// Uma linha de `GET /api/historico`: `{t, uid, nome, ev, item, pos, dev}`.
struct CasaHistoricoLinha: Decodable, Hashable, Sendable {
    let t: String
    /// `inicio` | `fim` | `visto` | `naoVisto`.
    let ev: String
    let item: String
    /// Segundos do filme (só quando o pedido trazia `PositionTicks`).
    let pos: Double?

    enum CodingKeys: String, CodingKey {
        case t, ev, item, pos
    }

    init(t: String, ev: String, item: String, pos: Double? = nil) {
        self.t = t
        self.ev = ev
        self.item = item
        self.pos = pos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = c.lenient(String.self, .t) ?? ""
        ev = c.lenient(String.self, .ev) ?? ""
        item = c.lenientString(.item) ?? ""
        pos = c.lenient(Double.self, .pos) ?? Double(c.lenient(String.self, .pos) ?? "")
    }

    var data: Date? { JellyfinDate.parse(t) }
}
