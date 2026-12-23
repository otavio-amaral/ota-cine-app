import Foundation

// Tipos da Comunidade (spec/recursos.md §11.2 e §11.3), lidos de forma tolerante como os outros
// recursos da casa: campo ausente ou de outro tipo vira vazio, chave desconhecida é ignorada.
// Pessoa é sempre `{id, nome}` (§0.3.1). Datas em ISO 8601 UTC (com ou sem milissegundos).

// MARK: - Leitura

enum ComunidadeJSON {
    /// Inteiro vindo como número inteiro, número com casas ou texto.
    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        if let i = c.lenient(Int.self, key) { return i }
        if let d = c.lenient(Double.self, key), d.isFinite { return Int(d.rounded()) }
        if let s = c.lenient(String.self, key) { return Int(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    static func double<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double? {
        if let d = c.lenient(Double.self, key), d.isFinite { return d }
        if let s = c.lenient(String.self, key) { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    static func bool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Bool {
        if let b = c.lenient(Bool.self, key) { return b }
        if let i = c.lenient(Int.self, key) { return i != 0 }
        return false
    }

    /// Texto de pessoa: nil quando vazio ou só espaços (as quebras de linha ficam, §11.0).
    static func texto<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        guard let s = c.lenient(String.self, key) else { return nil }
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
    }

    /// Lista de números com o tamanho certo (porEstrela = 5, porMes = 12).
    static func numeros<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, tamanho: Int) -> [Int] {
        let lista = (c.lenient([FailableDecodable<Double>].self, key) ?? []).map { v -> Int in
            guard let d = v.value, d.isFinite else { return 0 }
            return max(0, Int(d.rounded()))
        }
        var out = Array(lista.prefix(tamanho))
        while out.count < tamanho { out.append(0) }
        return out
    }

    static func lista<T: Decodable, K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ type: T.Type) -> [T] {
        (c.lenient([FailableDecodable<T>].self, key) ?? []).compactMap { $0.value }
    }
}

// MARK: - Avaliação (forma pública, §11.2)

/// `{de, chave, itemId, titulo, estrelas, curtiu, frase, texto, spoiler, vistoEm, revisto,
/// criada, atualizada, curtidas, comentarios, euCurti}`.
struct ComunidadeResenha: Decodable, Hashable, Identifiable, Sendable {
    var de: CasaPessoa
    var chave: String
    var itemId: String?
    var titulo: String?
    /// 1–5 ou nil (só coração ou só texto).
    var estrelas: Int?
    var curtiu: Bool
    var frase: String?
    var texto: String?
    var spoiler: Bool
    var vistoEm: String?
    var revisto: Bool
    var criada: String?
    var atualizada: String?
    var curtidas: Int
    var comentarios: Int
    var euCurti: Bool

    enum CodingKeys: String, CodingKey {
        case de, chave, itemId, titulo, estrelas, curtiu, frase, texto, spoiler, vistoEm, revisto
        case criada, atualizada, curtidas, comentarios, euCurti
    }

    init(de: CasaPessoa, chave: String, itemId: String? = nil, titulo: String? = nil, estrelas: Int? = nil,
         curtiu: Bool = false, frase: String? = nil, texto: String? = nil, spoiler: Bool = false,
         vistoEm: String? = nil, revisto: Bool = false, criada: String? = nil, atualizada: String? = nil,
         curtidas: Int = 0, comentarios: Int = 0, euCurti: Bool = false) {
        self.de = de
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.estrelas = CasaAvaliacao.estrelas(estrelas)
        self.curtiu = curtiu
        self.frase = frase
        self.texto = texto
        self.spoiler = spoiler
        self.vistoEm = vistoEm
        self.revisto = revisto
        self.criada = criada
        self.atualizada = atualizada
        self.curtidas = curtidas
        self.comentarios = comentarios
        self.euCurti = euCurti
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        estrelas = CasaAvaliacao.estrelas(ComunidadeJSON.int(c, .estrelas))
        curtiu = ComunidadeJSON.bool(c, .curtiu)
        frase = ComunidadeJSON.texto(c, .frase)
        texto = ComunidadeJSON.texto(c, .texto)
        spoiler = ComunidadeJSON.bool(c, .spoiler)
        vistoEm = c.lenient(String.self, .vistoEm)
        revisto = ComunidadeJSON.bool(c, .revisto)
        criada = c.lenient(String.self, .criada)
        atualizada = c.lenient(String.self, .atualizada)
        curtidas = max(0, ComunidadeJSON.int(c, .curtidas) ?? 0)
        comentarios = max(0, ComunidadeJSON.int(c, .comentarios) ?? 0)
        euCurti = ComunidadeJSON.bool(c, .euCurti)
    }

    /// Alvo de curtidas e comentários: `r:<chave>:<uid>`.
    var alvo: String { ComunidadeAlvo.resenha(chave: chave, uid: de.id) }
    var id: String { alvo }

    /// Na tela a resenha mostra `texto` se houver, senão `frase` (§11.2).
    var corpo: String? { texto ?? frase }

    /// Estrelas, coração ou texto: aparece na Comunidade.
    var temConteudo: Bool { estrelas != nil || curtiu || texto != nil || frase != nil }

    var dataVisto: Date? { CasaLocal.date(vistoEm) ?? CasaLocal.date(criada) }
    var dataAtualizada: Date? { CasaLocal.date(atualizada) ?? CasaLocal.date(criada) }
}

/// Alvos de curtidas e comentários (§11.3).
enum ComunidadeAlvo {
    static func resenha(chave: String, uid: String) -> String { "r:" + chave + ":" + uid }
    static func lista(_ id: String) -> String { "l:" + id }

    /// `r:<chave>:<uid>` → (chave, uid). A chave tem um ":" dentro (`tmdb:123`).
    static func partesResenha(_ alvo: String) -> (chave: String, uid: String)? {
        guard alvo.hasPrefix("r:") else { return nil }
        let resto = String(alvo.dropFirst(2))
        guard let ultimo = resto.lastIndex(of: ":") else { return nil }
        let chave = String(resto[..<ultimo])
        let uid = String(resto[resto.index(after: ultimo)...])
        guard !chave.isEmpty, !uid.isEmpty else { return nil }
        return (chave, uid)
    }

    static func idLista(_ alvo: String) -> String? {
        guard alvo.hasPrefix("l:") else { return nil }
        let id = String(alvo.dropFirst(2))
        return id.isEmpty ? nil : id
    }

    /// `d:<id>` (avisos `dublar` e `dublou`, §14): a cena da Dublagem da casa.
    static func dublagem(_ id: String) -> String { "d:" + id }
    static func idDublagem(_ alvo: String) -> String? {
        guard alvo.hasPrefix("d:") else { return nil }
        let id = String(alvo.dropFirst(2))
        return id.isEmpty ? nil : id
    }
}

/// A própria avaliação, como `GET /api/diario/:chave` manda em `minha` (forma privada, com `com`).
struct ComunidadeMinha: Decodable, Hashable, Sendable {
    var chave: String
    var itemId: String?
    var titulo: String?
    var estrelas: Int?
    var frase: String?
    var com: [String]
    var texto: String?
    var spoiler: Bool
    var curtiu: Bool
    var vistoEm: String?
    var revisto: Bool
    var criada: String?
    var atualizada: String?

    enum CodingKeys: String, CodingKey {
        case chave, itemId, titulo, estrelas, frase, com, texto, spoiler, curtiu, vistoEm, revisto, criada, atualizada, em
    }

    init(chave: String, itemId: String? = nil, titulo: String? = nil, estrelas: Int? = nil, frase: String? = nil,
         com: [String] = [], texto: String? = nil, spoiler: Bool = false, curtiu: Bool = false,
         vistoEm: String? = nil, revisto: Bool = false, criada: String? = nil, atualizada: String? = nil) {
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.estrelas = CasaAvaliacao.estrelas(estrelas)
        self.frase = frase
        self.com = com
        self.texto = texto
        self.spoiler = spoiler
        self.curtiu = curtiu
        self.vistoEm = vistoEm
        self.revisto = revisto
        self.criada = criada
        self.atualizada = atualizada
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        estrelas = CasaAvaliacao.estrelas(ComunidadeJSON.int(c, .estrelas))
        frase = ComunidadeJSON.texto(c, .frase)
        com = (c.lenient([FailableDecodable<String>].self, .com) ?? []).compactMap { $0.value }.filter { !$0.isEmpty }
        texto = ComunidadeJSON.texto(c, .texto)
        spoiler = ComunidadeJSON.bool(c, .spoiler)
        curtiu = ComunidadeJSON.bool(c, .curtiu)
        let em = c.lenient(String.self, .em)
        vistoEm = c.lenient(String.self, .vistoEm) ?? em
        revisto = ComunidadeJSON.bool(c, .revisto)
        criada = c.lenient(String.self, .criada) ?? em
        atualizada = c.lenient(String.self, .atualizada) ?? em
    }

    /// Estrelas, coração ou texto: há resenha para editar (senão o botão é "Avaliar").
    var temConteudo: Bool { estrelas != nil || curtiu || texto != nil || frase != nil }
}

/// `GET /api/diario/:chave` → `{minha, outras, contagem}`; desde §11.0 `outras` vem sempre,
/// na forma pública.
struct ComunidadeDiarioFilme: Decodable, Sendable {
    let minha: ComunidadeMinha?
    let outras: [ComunidadeResenha]

    enum CodingKeys: String, CodingKey {
        case minha, outras
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let m = c.lenient(ComunidadeMinha.self, .minha)
        minha = (m?.chave.isEmpty ?? true) ? nil : m
        outras = ComunidadeJSON.lista(c, .outras, ComunidadeResenha.self).filter { !$0.chave.isEmpty }
    }
}

// MARK: - Filmes e sessões

/// `{chave, itemId, titulo}` (favoritos; `ultimo` traz também `t`).
struct ComunidadeFilmeRef: Decodable, Hashable, Identifiable, Sendable {
    var chave: String
    var itemId: String?
    var titulo: String?
    var t: String?

    enum CodingKeys: String, CodingKey {
        case chave, itemId, titulo, t
    }

    init(chave: String, itemId: String?, titulo: String?, t: String? = nil) {
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.t = t
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        t = c.lenient(String.self, .t)
    }

    var id: String { chave }

    /// Corpo de `PUT /api/comunidade/perfil` (`favoritos`).
    var json: [String: Any] {
        var o: [String: Any] = ["chave": chave]
        o["itemId"] = itemId.map { $0 as Any } ?? (NSNull() as Any)
        o["titulo"] = titulo.map { $0 as Any } ?? (NSNull() as Any)
        return o
    }
}

/// Sessão (§11.1) no diário do perfil: `{t, uid, chave, itemId, titulo, revisto, avaliacao}`.
/// Dia de série: `{serie: true, episodios: 3, ep: "T1:E2"}` (`ep` só quando foi um episódio).
struct ComunidadeSessao: Decodable, Hashable, Identifiable, Sendable {
    var t: String
    var uid: String?
    var chave: String
    var itemId: String?
    var titulo: String?
    var revisto: Bool
    var avaliacao: ComunidadeResenha?
    var serie: Bool
    var episodios: Int
    var ep: String?

    enum CodingKeys: String, CodingKey {
        case t, uid, chave, itemId, titulo, revisto, avaliacao, serie, episodios, ep
    }

    init(t: String, uid: String?, chave: String, itemId: String?, titulo: String?, revisto: Bool = false,
         avaliacao: ComunidadeResenha? = nil, serie: Bool = false, episodios: Int = 0, ep: String? = nil) {
        self.t = t
        self.uid = uid
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.revisto = revisto
        self.avaliacao = avaliacao
        self.serie = serie
        self.episodios = episodios
        self.ep = ep
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = c.lenient(String.self, .t) ?? ""
        uid = c.lenientString(.uid)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        revisto = ComunidadeJSON.bool(c, .revisto)
        let r = c.lenient(ComunidadeResenha.self, .avaliacao)
        avaliacao = (r?.chave.isEmpty ?? true) ? nil : r
        serie = ComunidadeJSON.bool(c, .serie)
        episodios = max(0, ComunidadeJSON.int(c, .episodios) ?? 0)
        ep = OTAText.nonEmpty(c.lenient(String.self, .ep))
    }

    var id: String { chave + "|" + t }
    var data: Date? { CasaLocal.date(t) }
}

// MARK: - Listas (§11.3)

/// Um filme da lista: `{chave, itemId, titulo, nota}`.
struct ComunidadeListaFilme: Decodable, Hashable, Identifiable, Sendable {
    var chave: String
    var itemId: String?
    var titulo: String?
    var nota: String?

    enum CodingKeys: String, CodingKey {
        case chave, itemId, titulo, nota
    }

    init(chave: String, itemId: String?, titulo: String?, nota: String? = nil) {
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.nota = nota
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        nota = ComunidadeJSON.texto(c, .nota)
    }

    var id: String { chave }

    /// Um item de `filmes` em `POST`/`PUT /api/listas`.
    var json: [String: Any] {
        var o: [String: Any] = ["chave": chave]
        o["itemId"] = itemId.map { $0 as Any } ?? (NSNull() as Any)
        o["titulo"] = titulo.map { $0 as Any } ?? (NSNull() as Any)
        o["nota"] = nota.map { $0 as Any } ?? (NSNull() as Any)
        return o
    }
}

/// Resumo de uma lista (`GET /api/listas`); `GET /api/listas/:id` traz também `filmes`.
struct ComunidadeLista: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var de: CasaPessoa
    var titulo: String
    var descricao: String?
    var numerada: Bool
    var qtd: Int
    /// Até 4 `itemId` (as capas do cartão).
    var capas: [String]
    var curtidas: Int
    var comentarios: Int
    var euCurti: Bool
    var criada: String?
    var atualizada: String?
    /// Só na lista completa (vazio no resumo).
    var filmes: [ComunidadeListaFilme]

    enum CodingKeys: String, CodingKey {
        case id, de, titulo, descricao, numerada, qtd, capas, curtidas, comentarios, euCurti, criada, atualizada, filmes
    }

    init(id: String, de: CasaPessoa, titulo: String, descricao: String? = nil, numerada: Bool = false, qtd: Int = 0,
         capas: [String] = [], curtidas: Int = 0, comentarios: Int = 0, euCurti: Bool = false,
         criada: String? = nil, atualizada: String? = nil, filmes: [ComunidadeListaFilme] = []) {
        self.id = id
        self.de = de
        self.titulo = titulo
        self.descricao = descricao
        self.numerada = numerada
        self.qtd = max(qtd, filmes.count)
        self.capas = capas.isEmpty ? Array(filmes.compactMap { $0.itemId }.prefix(4)) : capas
        self.curtidas = curtidas
        self.comentarios = comentarios
        self.euCurti = euCurti
        self.criada = criada
        self.atualizada = atualizada
        self.filmes = filmes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        titulo = c.lenient(String.self, .titulo) ?? ""
        descricao = ComunidadeJSON.texto(c, .descricao)
        numerada = ComunidadeJSON.bool(c, .numerada)
        let filmes = ComunidadeJSON.lista(c, .filmes, ComunidadeListaFilme.self).filter { !$0.chave.isEmpty }
        self.filmes = filmes
        qtd = max(ComunidadeJSON.int(c, .qtd) ?? 0, filmes.count)
        let capas = (c.lenient([FailableDecodable<String>].self, .capas) ?? []).compactMap { $0.value }
            .filter { !$0.isEmpty }
        self.capas = capas.isEmpty ? Array(filmes.compactMap { $0.itemId }.prefix(4)) : Array(capas.prefix(4))
        curtidas = max(0, ComunidadeJSON.int(c, .curtidas) ?? 0)
        comentarios = max(0, ComunidadeJSON.int(c, .comentarios) ?? 0)
        euCurti = ComunidadeJSON.bool(c, .euCurti)
        criada = c.lenient(String.self, .criada)
        atualizada = c.lenient(String.self, .atualizada)
    }

    var alvo: String { ComunidadeAlvo.lista(id) }
    func contem(_ chave: String) -> Bool { filmes.contains { $0.chave == chave } }
}

// MARK: - Feed (§11.3)

/// Um item do feed: `viu` (uma sessão sem avaliação no dia), `avaliou` ou `lista` (criada).
struct ComunidadeFeedItem: Decodable, Hashable, Identifiable, Sendable {
    enum Tipo: String, Sendable {
        case viu
        case avaliou
        case lista
    }

    var tipo: Tipo
    var t: String
    var de: CasaPessoa
    // viu
    var chave: String?
    var itemId: String?
    var titulo: String?
    var revisto: Bool
    /// Dia de série: quantos episódios e, quando foi um só, o código ("T1:E2").
    var serie: Bool
    var episodios: Int
    var ep: String?
    // avaliou
    var avaliacao: ComunidadeResenha?
    // lista
    var lista: ComunidadeLista?

    enum CodingKeys: String, CodingKey {
        case tipo, t, de, chave, itemId, titulo, revisto, avaliacao, lista, serie, episodios, ep
    }

    init(tipo: Tipo, t: String, de: CasaPessoa, chave: String? = nil, itemId: String? = nil, titulo: String? = nil,
         revisto: Bool = false, avaliacao: ComunidadeResenha? = nil, lista: ComunidadeLista? = nil,
         serie: Bool = false, episodios: Int = 0, ep: String? = nil) {
        self.tipo = tipo
        self.t = t
        self.de = de
        self.chave = chave
        self.itemId = itemId
        self.titulo = titulo
        self.revisto = revisto
        self.avaliacao = avaliacao
        self.lista = lista
        self.serie = serie
        self.episodios = episodios
        self.ep = ep
    }

    struct Invalido: Error {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Tipo desconhecido (servidor mais novo): o item é pulado (FailableDecodable).
        guard let tipo = Tipo(rawValue: c.lenient(String.self, .tipo) ?? "") else { throw Invalido() }
        self.tipo = tipo
        t = c.lenient(String.self, .t) ?? ""
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        chave = OTAText.nonEmpty(c.lenient(String.self, .chave))
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        revisto = ComunidadeJSON.bool(c, .revisto)
        let r = c.lenient(ComunidadeResenha.self, .avaliacao)
        avaliacao = (r?.chave.isEmpty ?? true) ? nil : r
        let l = c.lenient(ComunidadeLista.self, .lista)
        lista = (l?.id.isEmpty ?? true) ? nil : l
        serie = ComunidadeJSON.bool(c, .serie)
        episodios = max(0, ComunidadeJSON.int(c, .episodios) ?? 0)
        ep = OTAText.nonEmpty(c.lenient(String.self, .ep))
        switch tipo {
        case .viu: if chave == nil { throw Invalido() }
        case .avaliou: if avaliacao == nil { throw Invalido() }
        case .lista: if lista == nil { throw Invalido() }
        }
    }

    var id: String {
        switch tipo {
        case .viu: return "v|" + de.id + "|" + (chave ?? "") + "|" + t
        case .avaliou: return "a|" + (avaliacao?.alvo ?? t)
        case .lista: return "l|" + (lista?.id ?? t)
        }
    }

    var data: Date? { CasaLocal.date(t) }

    /// `ehConversa(x)` do site: resenha com texto ou lista. O resto vai para "Vistos na casa".
    var ehConversa: Bool {
        switch tipo {
        case .lista: return true
        case .avaliou: return avaliacao?.corpo != nil
        case .viu: return false
        }
    }
    /// Filme (ou série) do item, venha ele da sessão ou da avaliação.
    var chaveFilme: String? { chave ?? avaliacao?.chave }
    var itemFilme: String? { itemId ?? avaliacao?.itemId }
    var tituloFilme: String? { titulo ?? avaliacao?.titulo }
}

/// `{itens, mais}`.
struct ComunidadeFeed: Decodable, Sendable {
    let itens: [ComunidadeFeedItem]
    let mais: Bool

    enum CodingKeys: String, CodingKey {
        case itens, mais
    }

    init(itens: [ComunidadeFeedItem], mais: Bool) {
        self.itens = itens
        self.mais = mais
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itens = ComunidadeJSON.lista(c, .itens, ComunidadeFeedItem.self)
        mais = ComunidadeJSON.bool(c, .mais)
    }
}

/// `{itens, mais}` de avaliações (`/api/comunidade/perfil/:uid/avaliacoes`).
struct ComunidadeResenhasPagina: Decodable, Sendable {
    let itens: [ComunidadeResenha]
    let mais: Bool

    enum CodingKeys: String, CodingKey {
        case itens, mais
    }

    init(itens: [ComunidadeResenha], mais: Bool) {
        self.itens = itens
        self.mais = mais
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itens = ComunidadeJSON.lista(c, .itens, ComunidadeResenha.self).filter { !$0.chave.isEmpty && !$0.de.id.isEmpty }
        mais = ComunidadeJSON.bool(c, .mais)
    }
}

// MARK: - Pessoas e perfil

/// `{id, nome, vistos, noAno, avaliacoes, listas, ultimo}` (`GET /api/comunidade/pessoas`).
struct ComunidadePessoaResumo: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var nome: String
    var vistos: Int
    var noAno: Int
    var avaliacoes: Int
    var listas: Int
    var ultimo: ComunidadeFilmeRef?

    enum CodingKeys: String, CodingKey {
        case id, nome, vistos, noAno, avaliacoes, listas, ultimo
    }

    init(id: String, nome: String, vistos: Int = 0, noAno: Int = 0, avaliacoes: Int = 0, listas: Int = 0,
         ultimo: ComunidadeFilmeRef? = nil) {
        self.id = id
        self.nome = nome
        self.vistos = vistos
        self.noAno = noAno
        self.avaliacoes = avaliacoes
        self.listas = listas
        self.ultimo = ultimo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        nome = c.lenient(String.self, .nome) ?? ""
        vistos = max(0, ComunidadeJSON.int(c, .vistos) ?? 0)
        noAno = max(0, ComunidadeJSON.int(c, .noAno) ?? 0)
        avaliacoes = max(0, ComunidadeJSON.int(c, .avaliacoes) ?? 0)
        listas = max(0, ComunidadeJSON.int(c, .listas) ?? 0)
        let u = c.lenient(ComunidadeFilmeRef.self, .ultimo)
        ultimo = (u?.chave.isEmpty ?? true) ? nil : u
    }

    var pessoa: CasaPessoa { CasaPessoa(id: id, nome: nome) }
}

/// Séries do perfil: `{vistas, noAno, episodiosNoAno, horasNoAno}`.
struct ComunidadeStatsSeries: Decodable, Hashable, Sendable {
    var vistas: Int
    var noAno: Int
    var episodiosNoAno: Int
    var horasNoAno: Int

    enum CodingKeys: String, CodingKey {
        case vistas, noAno, episodiosNoAno, horasNoAno
    }

    init(vistas: Int = 0, noAno: Int = 0, episodiosNoAno: Int = 0, horasNoAno: Int = 0) {
        self.vistas = vistas
        self.noAno = noAno
        self.episodiosNoAno = episodiosNoAno
        self.horasNoAno = horasNoAno
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vistas = max(0, ComunidadeJSON.int(c, .vistas) ?? 0)
        noAno = max(0, ComunidadeJSON.int(c, .noAno) ?? 0)
        episodiosNoAno = max(0, ComunidadeJSON.int(c, .episodiosNoAno) ?? 0)
        horasNoAno = max(0, ComunidadeJSON.int(c, .horasNoAno) ?? 0)
    }
}

/// `{vistos, noAno, horasNoAno, media, porEstrela:[5], porMes:[12], series}`.
struct ComunidadeStats: Decodable, Hashable, Sendable {
    var vistos: Int
    var noAno: Int
    var horasNoAno: Int
    /// Uma casa ou nil.
    var media: Double?
    var porEstrela: [Int]
    var porMes: [Int]
    var series: ComunidadeStatsSeries

    enum CodingKeys: String, CodingKey {
        case vistos, noAno, horasNoAno, media, porEstrela, porMes, series
    }

    init(vistos: Int = 0, noAno: Int = 0, horasNoAno: Int = 0, media: Double? = nil,
         porEstrela: [Int] = [0, 0, 0, 0, 0], porMes: [Int] = Array(repeating: 0, count: 12),
         series: ComunidadeStatsSeries = ComunidadeStatsSeries()) {
        self.vistos = vistos
        self.noAno = noAno
        self.horasNoAno = horasNoAno
        self.media = media
        self.porEstrela = porEstrela
        self.porMes = porMes
        self.series = series
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vistos = max(0, ComunidadeJSON.int(c, .vistos) ?? 0)
        noAno = max(0, ComunidadeJSON.int(c, .noAno) ?? 0)
        horasNoAno = max(0, ComunidadeJSON.int(c, .horasNoAno) ?? 0)
        let m = ComunidadeJSON.double(c, .media)
        media = (m ?? 0) > 0 ? m : nil
        porEstrela = ComunidadeJSON.numeros(c, .porEstrela, tamanho: 5)
        porMes = ComunidadeJSON.numeros(c, .porMes, tamanho: 12)
        series = c.lenient(ComunidadeStatsSeries.self, .series) ?? ComunidadeStatsSeries()
    }

    static let vazio = ComunidadeStats()
}

/// `{pessoa, bio, favoritos, stats, diario, mais}`.
struct ComunidadePerfil: Decodable, Hashable, Sendable {
    var pessoa: CasaPessoa
    var bio: String?
    var favoritos: [ComunidadeFilmeRef]
    var stats: ComunidadeStats
    var diario: [ComunidadeSessao]
    var mais: Bool

    enum CodingKeys: String, CodingKey {
        case pessoa, bio, favoritos, stats, diario, mais
    }

    init(pessoa: CasaPessoa, bio: String? = nil, favoritos: [ComunidadeFilmeRef] = [], stats: ComunidadeStats = .vazio,
         diario: [ComunidadeSessao] = [], mais: Bool = false) {
        self.pessoa = pessoa
        self.bio = bio
        self.favoritos = favoritos
        self.stats = stats
        self.diario = diario
        self.mais = mais
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pessoa = c.lenient(CasaPessoa.self, .pessoa) ?? CasaPessoa(id: "", nome: "")
        bio = ComunidadeJSON.texto(c, .bio)
        favoritos = Array(ComunidadeJSON.lista(c, .favoritos, ComunidadeFilmeRef.self).filter { !$0.chave.isEmpty }.prefix(4))
        stats = c.lenient(ComunidadeStats.self, .stats) ?? .vazio
        diario = ComunidadeJSON.lista(c, .diario, ComunidadeSessao.self).filter { !$0.chave.isEmpty && !$0.t.isEmpty }
        mais = ComunidadeJSON.bool(c, .mais)
    }
}

// MARK: - Filme (Detalhe "Da comunidade")

/// `{de, vezes, ultimo}`.
struct ComunidadeViu: Decodable, Hashable, Identifiable, Sendable {
    var de: CasaPessoa
    var vezes: Int
    var ultimo: String?

    enum CodingKeys: String, CodingKey {
        case de, vezes, ultimo
    }

    init(de: CasaPessoa, vezes: Int, ultimo: String? = nil) {
        self.de = de
        self.vezes = vezes
        self.ultimo = ultimo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        vezes = max(1, ComunidadeJSON.int(c, .vezes) ?? 1)
        ultimo = c.lenient(String.self, .ultimo)
    }

    var id: String { de.id }
}

/// `GET /api/comunidade/filme/:chave` → `{media, total, porEstrela, avaliacoes, viram, listas}`.
struct ComunidadeFilme: Decodable, Hashable, Sendable {
    var media: Double?
    var total: Int
    var porEstrela: [Int]
    /// Mais curtidas primeiro, depois mais novas.
    var avaliacoes: [ComunidadeResenha]
    var viram: [ComunidadeViu]
    var listas: [ComunidadeLista]

    enum CodingKeys: String, CodingKey {
        case media, total, porEstrela, avaliacoes, viram, listas
    }

    init(media: Double? = nil, total: Int = 0, porEstrela: [Int] = [0, 0, 0, 0, 0],
         avaliacoes: [ComunidadeResenha] = [], viram: [ComunidadeViu] = [], listas: [ComunidadeLista] = []) {
        self.media = media
        self.total = total
        self.porEstrela = porEstrela
        self.avaliacoes = avaliacoes
        self.viram = viram
        self.listas = listas
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let m = ComunidadeJSON.double(c, .media)
        media = (m ?? 0) > 0 ? m : nil
        porEstrela = ComunidadeJSON.numeros(c, .porEstrela, tamanho: 5)
        total = max(ComunidadeJSON.int(c, .total) ?? 0, 0)
        avaliacoes = ComunidadeJSON.lista(c, .avaliacoes, ComunidadeResenha.self).filter { !$0.chave.isEmpty && !$0.de.id.isEmpty }
        viram = ComunidadeJSON.lista(c, .viram, ComunidadeViu.self).filter { !$0.de.id.isEmpty }
        listas = ComunidadeJSON.lista(c, .listas, ComunidadeLista.self).filter { !$0.id.isEmpty }
    }

    var vazio: Bool { avaliacoes.isEmpty && viram.isEmpty && listas.isEmpty }
}

// MARK: - Curtidas, comentários e avisos

/// `POST /api/curtir` → `{curtido, total}`.
struct ComunidadeCurtida: Decodable, Hashable, Sendable {
    var curtido: Bool
    var total: Int

    enum CodingKeys: String, CodingKey {
        case curtido, total
    }

    init(curtido: Bool, total: Int) {
        self.curtido = curtido
        self.total = total
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        curtido = ComunidadeJSON.bool(c, .curtido)
        total = max(0, ComunidadeJSON.int(c, .total) ?? 0)
    }
}

/// `{id, alvo, de, texto, t}`.
struct ComunidadeComentario: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var alvo: String
    var de: CasaPessoa
    var texto: String
    var t: String

    enum CodingKeys: String, CodingKey {
        case id, alvo, de, texto, t
    }

    init(id: String, alvo: String, de: CasaPessoa, texto: String, t: String) {
        self.id = id
        self.alvo = alvo
        self.de = de
        self.texto = texto
        self.t = t
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        alvo = c.lenient(String.self, .alvo) ?? ""
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        texto = c.lenient(String.self, .texto) ?? ""
        t = c.lenient(String.self, .t) ?? ""
    }

    var data: Date? { CasaLocal.date(t) }
}

/// `{tipo:"curtiu"|"comentou"|"respondeu"|"dublar"|"dublou", t, de, alvo, titulo, trecho}`.
struct ComunidadeAviso: Decodable, Hashable, Identifiable, Sendable {
    enum Tipo: String, Sendable {
        case curtiu
        case comentou
        case respondeu
        /// Chamou você para dublar uma cena (§14; só vem com `?cenas=1`).
        case dublar
        /// Gravou a última voz de uma cena sua ou em que você está.
        case dublou
    }

    var tipo: Tipo
    var t: String
    var de: CasaPessoa
    var alvo: String
    var titulo: String?
    var trecho: String?

    enum CodingKeys: String, CodingKey {
        case tipo, t, de, alvo, titulo, trecho
    }

    init(tipo: Tipo, t: String, de: CasaPessoa, alvo: String, titulo: String?, trecho: String? = nil) {
        self.tipo = tipo
        self.t = t
        self.de = de
        self.alvo = alvo
        self.titulo = titulo
        self.trecho = trecho
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let tipo = Tipo(rawValue: c.lenient(String.self, .tipo) ?? "") else {
            throw ComunidadeFeedItem.Invalido()
        }
        self.tipo = tipo
        t = c.lenient(String.self, .t) ?? ""
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        alvo = c.lenient(String.self, .alvo) ?? ""
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        trecho = ComunidadeJSON.texto(c, .trecho)
    }

    var id: String { tipo.rawValue + "|" + alvo + "|" + de.id + "|" + t }
    var data: Date? { CasaLocal.date(t) }
}

/// `GET /api/avisos` → `{naoLidos, itens}`.
struct ComunidadeAvisos: Decodable, Sendable {
    let naoLidos: Int
    let itens: [ComunidadeAviso]

    enum CodingKeys: String, CodingKey {
        case naoLidos, itens
    }

    init(naoLidos: Int, itens: [ComunidadeAviso]) {
        self.naoLidos = naoLidos
        self.itens = itens
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        naoLidos = max(0, ComunidadeJSON.int(c, .naoLidos) ?? 0)
        itens = ComunidadeJSON.lista(c, .itens, ComunidadeAviso.self)
    }
}

// MARK: - Assistindo agora (§11.3)

/// Quem está vendo o quê neste momento (`GET /api/comunidade/agora`).
struct ComunidadeVivo: Decodable, Hashable, Identifiable, Sendable {
    var de: CasaPessoa
    var itemId: String?
    var chave: String?
    /// "ep" ou "filme".
    var tipo: String?
    var titulo: String?
    var serieId: String?
    var serie: String?
    var ep: String?
    var pos: Double
    var dur: Double?
    var pausado: Bool

    enum CodingKeys: String, CodingKey {
        case de, itemId, chave, tipo, titulo, serieId, serie, ep, pos, dur, pausado
    }

    init(de: CasaPessoa, itemId: String?, chave: String? = nil, tipo: String? = nil, titulo: String?,
         serieId: String? = nil, serie: String? = nil, ep: String? = nil, pos: Double, dur: Double?,
         pausado: Bool = false) {
        self.de = de
        self.itemId = itemId
        self.chave = chave
        self.tipo = tipo
        self.titulo = titulo
        self.serieId = serieId
        self.serie = serie
        self.ep = ep
        self.pos = pos
        self.dur = dur
        self.pausado = pausado
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        chave = OTAText.nonEmpty(c.lenient(String.self, .chave))
        tipo = c.lenient(String.self, .tipo)
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        serieId = OTAText.nonEmpty(c.lenientString(.serieId))
        serie = OTAText.nonEmpty(c.lenient(String.self, .serie))
        ep = OTAText.nonEmpty(c.lenient(String.self, .ep))
        pos = max(0, ComunidadeJSON.double(c, .pos) ?? 0)
        let d = ComunidadeJSON.double(c, .dur) ?? 0
        dur = d > 0 ? d : nil
        pausado = ComunidadeJSON.bool(c, .pausado)
    }

    /// Uma linha por pessoa (o servidor já escolhe a sessão que vale).
    var id: String { de.id }
    var ehEpisodio: Bool { tipo == "ep" && serie != nil }
    /// O nome grande do cartão: a série, no episódio; senão o filme.
    var nomeGrande: String { (ehEpisodio ? serie : titulo) ?? titulo ?? "" }
    /// A página que o cartão abre (e a arte dele).
    var idDaPagina: String? { ehEpisodio ? (serieId ?? itemId) : itemId }
    /// 0…1 (0 sem duração).
    var fracao: Double {
        guard let dur, dur > 0 else { return 0 }
        return min(1, max(0, pos / dur))
    }
}

/// `{assistindo: [...]}`.
struct ComunidadeAgora: Decodable, Sendable {
    let assistindo: [ComunidadeVivo]

    enum CodingKeys: String, CodingKey {
        case assistindo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        assistindo = ComunidadeJSON.lista(c, .assistindo, ComunidadeVivo.self).filter { !$0.de.id.isEmpty }
    }
}
