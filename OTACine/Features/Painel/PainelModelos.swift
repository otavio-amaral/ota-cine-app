import Foundation

// Painel do admin (spec/recursos.md §12): `GET /api/admin/agora` e `GET /api/admin/resumo`,
// lidos de forma tolerante como os outros recursos da casa, e as contas de texto do site
// (`painel.js`). Só a conta de administrador recebe estas respostas (403 para as outras).

// MARK: - Agora

/// O vídeo de uma sessão: convertendo ou na qualidade original.
struct PainelVideo: Decodable, Hashable, Sendable {
    var convertendo: Bool
    var altura: Int?
    var largura: Int?
    var mbps: Double?

    enum CodingKeys: String, CodingKey {
        case convertendo, altura, largura, mbps
    }

    init(convertendo: Bool = false, altura: Int? = nil, largura: Int? = nil, mbps: Double? = nil) {
        self.convertendo = convertendo
        self.altura = altura
        self.largura = largura
        self.mbps = mbps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        convertendo = ComunidadeJSON.bool(c, .convertendo)
        altura = ComunidadeJSON.int(c, .altura)
        largura = ComunidadeJSON.int(c, .largura)
        mbps = ComunidadeJSON.double(c, .mbps)
    }
}

/// Uma sessão rodando agora.
struct PainelVivo: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var de: CasaPessoa
    var titulo: PainelTitulo
    var pos: Double
    var dur: Double?
    var pausado: Bool
    /// Segundos sem notícia do player (0 = em dia).
    var semSinal: Double
    var aparelho: String?
    var rede: String?
    /// Está vendo pelo Canal OTA (§13).
    var canal: Bool
    var video: PainelVideo

    enum CodingKeys: String, CodingKey {
        case id, de, pos, dur, pausado, semSinal, aparelho, rede, canal, video
    }

    init(id: String, de: CasaPessoa, titulo: PainelTitulo, pos: Double, dur: Double?, pausado: Bool = false,
         semSinal: Double = 0, aparelho: String? = nil, rede: String? = nil, canal: Bool = false,
         video: PainelVideo = PainelVideo()) {
        self.id = id
        self.de = de
        self.titulo = titulo
        self.pos = pos
        self.dur = dur
        self.pausado = pausado
        self.semSinal = semSinal
        self.aparelho = aparelho
        self.rede = rede
        self.canal = canal
        self.video = video
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        titulo = try PainelTitulo(from: decoder)
        id = c.lenientString(.id) ?? ""
        pos = max(0, ComunidadeJSON.double(c, .pos) ?? 0)
        let d = ComunidadeJSON.double(c, .dur) ?? 0
        dur = d > 0 ? d : nil
        pausado = ComunidadeJSON.bool(c, .pausado)
        semSinal = max(0, ComunidadeJSON.double(c, .semSinal) ?? 0)
        aparelho = OTAText.nonEmpty(c.lenient(String.self, .aparelho))
        rede = c.lenient(String.self, .rede)
        canal = ComunidadeJSON.bool(c, .canal)
        video = c.lenient(PainelVideo.self, .video) ?? PainelVideo()
        if id.isEmpty { id = de.id + "|" + (titulo.itemId ?? "") }
    }

    var parado: Bool { pausado || semSinal > 0 }

    /// A posição anda sozinha entre uma leitura e outra.
    func posicao(lidoEm: Date, agora: Date) -> Double {
        let x = parado ? pos : pos + max(0, agora.timeIntervalSince(lidoEm))
        if let dur { return min(x, dur) }
        return x
    }
}

/// O que está sendo (ou foi) visto: filme, episódio ou série.
struct PainelTitulo: Decodable, Hashable, Sendable {
    var itemId: String?
    var chave: String?
    /// "filme", "ep" ou "serie".
    var tipo: String?
    var titulo: String?
    var serieId: String?
    var serie: String?
    var ep: String?
    var ano: Int?

    enum CodingKeys: String, CodingKey {
        case itemId, chave, tipo, titulo, serieId, serie, ep, ano
    }

    init(itemId: String?, chave: String? = nil, tipo: String? = "filme", titulo: String?, serieId: String? = nil,
         serie: String? = nil, ep: String? = nil, ano: Int? = nil) {
        self.itemId = itemId
        self.chave = chave
        self.tipo = tipo
        self.titulo = titulo
        self.serieId = serieId
        self.serie = serie
        self.ep = ep
        self.ano = ano
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = OTAText.nonEmpty(c.lenientString(.itemId))
        chave = OTAText.nonEmpty(c.lenient(String.self, .chave))
        tipo = c.lenient(String.self, .tipo)
        titulo = OTAText.nonEmpty(c.lenient(String.self, .titulo))
        serieId = OTAText.nonEmpty(c.lenientString(.serieId))
        serie = OTAText.nonEmpty(c.lenient(String.self, .serie))
        ep = OTAText.nonEmpty(c.lenient(String.self, .ep))
        ano = ComunidadeJSON.int(c, .ano)
    }

    var ehEpisodio: Bool { tipo == "ep" }
    /// O nome grande: a série, no episódio; senão o título.
    var nome: String {
        if ehEpisodio, let serie { return serie }
        return titulo ?? "Um título"
    }
    /// "T1:E2 · Piloto" ou o ano.
    var sub: String {
        if ehEpisodio, serie != nil {
            return [ep, titulo].compactMap { $0 }.joined(separator: " · ")
        }
        if let ano, ano > 0 { return String(ano) }
        return ""
    }
    /// Id do pôster: o da série, no episódio.
    var idDoPoster: String? { ehEpisodio ? (serieId ?? itemId) : itemId }
    /// A página que o título abre.
    var rota: Route? {
        if ehEpisodio, let serieId { return .series(id: serieId) }
        guard let itemId else { return nil }
        return tipo == "serie" ? .series(id: itemId) : .movie(id: itemId)
    }
}

/// Quem está com o site ou o app aberto sem assistir nada.
struct PainelOnline: Decodable, Hashable, Identifiable, Sendable {
    var de: CasaPessoa
    var aparelho: String?
    var rede: String?

    enum CodingKeys: String, CodingKey {
        case de, aparelho, rede
    }

    init(de: CasaPessoa, aparelho: String? = nil, rede: String? = nil) {
        self.de = de
        self.aparelho = aparelho
        self.rede = rede
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        aparelho = OTAText.nonEmpty(c.lenient(String.self, .aparelho))
        rede = c.lenient(String.self, .rede)
    }

    var id: String { de.id }
}

/// `GET /api/admin/agora`.
struct PainelAgora: Decodable, Hashable, Sendable {
    var assistindo: [PainelVivo]
    var online: [PainelOnline]

    enum CodingKeys: String, CodingKey {
        case assistindo, online
    }

    init(assistindo: [PainelVivo], online: [PainelOnline]) {
        self.assistindo = assistindo
        self.online = online
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        assistindo = ComunidadeJSON.lista(c, .assistindo, PainelVivo.self)
        online = ComunidadeJSON.lista(c, .online, PainelOnline.self).filter { !$0.de.id.isEmpty }
    }
}

// MARK: - Resumo

/// `{dia: "2026-12-22", seg}`.
struct PainelDia: Decodable, Hashable, Sendable {
    var dia: String
    var seg: Double

    enum CodingKeys: String, CodingKey {
        case dia, seg
    }

    init(dia: String, seg: Double) {
        self.dia = dia
        self.seg = seg
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dia = c.lenient(String.self, .dia) ?? ""
        seg = max(0, ComunidadeJSON.double(c, .seg) ?? 0)
    }
}

/// `{id, nome, seg}`.
struct PainelPessoa: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var nome: String
    var seg: Double

    enum CodingKeys: String, CodingKey {
        case id, nome, seg
    }

    init(id: String, nome: String, seg: Double) {
        self.id = id
        self.nome = nome
        self.seg = seg
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? ""
        nome = c.lenient(String.self, .nome) ?? ""
        seg = max(0, ComunidadeJSON.double(c, .seg) ?? 0)
    }

    var pessoa: CasaPessoa { CasaPessoa(id: id, nome: nome) }
}

/// Uma sessão que já acabou.
struct PainelRecente: Decodable, Hashable, Identifiable, Sendable {
    var t: String
    var de: CasaPessoa
    var titulo: PainelTitulo
    var pos: Double
    var dur: Double?
    var seg: Double
    var terminou: Bool
    var aparelho: String?

    enum CodingKeys: String, CodingKey {
        case t, de, pos, dur, seg, terminou, aparelho
    }

    init(t: String, de: CasaPessoa, titulo: PainelTitulo, pos: Double, dur: Double?, seg: Double,
         terminou: Bool = false, aparelho: String? = nil) {
        self.t = t
        self.de = de
        self.titulo = titulo
        self.pos = pos
        self.dur = dur
        self.seg = seg
        self.terminou = terminou
        self.aparelho = aparelho
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = c.lenient(String.self, .t) ?? ""
        de = c.lenient(CasaPessoa.self, .de) ?? CasaPessoa(id: "", nome: "")
        titulo = try PainelTitulo(from: decoder)
        pos = max(0, ComunidadeJSON.double(c, .pos) ?? 0)
        let d = ComunidadeJSON.double(c, .dur) ?? 0
        dur = d > 0 ? d : nil
        seg = max(0, ComunidadeJSON.double(c, .seg) ?? 0)
        terminou = ComunidadeJSON.bool(c, .terminou)
        aparelho = OTAText.nonEmpty(c.lenient(String.self, .aparelho))
    }

    var id: String { t + "|" + de.id + "|" + (titulo.itemId ?? "") }
}

/// `{nome, livre, total}` (nil = o disco não respondeu).
struct PainelDisco: Decodable, Hashable, Sendable {
    var nome: String
    var livre: Double?
    var total: Double?

    enum CodingKeys: String, CodingKey {
        case nome, livre, total
    }

    init(nome: String, livre: Double?, total: Double?) {
        self.nome = nome
        self.livre = livre
        self.total = total
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nome = c.lenient(String.self, .nome) ?? ""
        livre = ComunidadeJSON.double(c, .livre)
        total = ComunidadeJSON.double(c, .total)
    }
}

struct PainelServidor: Decodable, Hashable, Sendable {
    /// Versão do Jellyfin (nil = não respondeu).
    var jellyfin: String?
    var ligadoDesde: String?
    var filmes: Int?
    var series: Int?
    var episodios: Int?
    var discos: [PainelDisco]

    enum CodingKeys: String, CodingKey {
        case jellyfin, ligadoDesde, filmes, series, episodios, discos
    }

    init(jellyfin: String? = nil, ligadoDesde: String? = nil, filmes: Int? = nil, series: Int? = nil,
         episodios: Int? = nil, discos: [PainelDisco] = []) {
        self.jellyfin = jellyfin
        self.ligadoDesde = ligadoDesde
        self.filmes = filmes
        self.series = series
        self.episodios = episodios
        self.discos = discos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jellyfin = OTAText.nonEmpty(c.lenient(String.self, .jellyfin))
        ligadoDesde = c.lenient(String.self, .ligadoDesde)
        filmes = ComunidadeJSON.int(c, .filmes)
        series = ComunidadeJSON.int(c, .series)
        episodios = ComunidadeJSON.int(c, .episodios)
        discos = ComunidadeJSON.lista(c, .discos, PainelDisco.self)
    }
}

/// `GET /api/admin/resumo`.
struct PainelResumo: Decodable, Hashable, Sendable {
    var dias: [PainelDia]
    var pessoas: [PainelPessoa]
    var recentes: [PainelRecente]
    var servidor: PainelServidor
    var pedidos: Int

    enum CodingKeys: String, CodingKey {
        case dias, pessoas, recentes, servidor, pedidos
    }

    init(dias: [PainelDia], pessoas: [PainelPessoa], recentes: [PainelRecente], servidor: PainelServidor,
         pedidos: Int) {
        self.dias = dias
        self.pessoas = pessoas
        self.recentes = recentes
        self.servidor = servidor
        self.pedidos = pedidos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dias = ComunidadeJSON.lista(c, .dias, PainelDia.self)
        pessoas = ComunidadeJSON.lista(c, .pessoas, PainelPessoa.self).filter { !$0.id.isEmpty }
        recentes = ComunidadeJSON.lista(c, .recentes, PainelRecente.self)
        servidor = c.lenient(PainelServidor.self, .servidor) ?? PainelServidor()
        pedidos = max(0, ComunidadeJSON.int(c, .pedidos) ?? 0)
    }
}

extension CasaAPI {
    /// `GET /api/admin/agora` (só admin).
    func painelAgora() async throws -> PainelAgora {
        try await get(PainelAgora.self, "/admin/agora")
    }

    /// `GET /api/admin/resumo` (só admin; os discos podem demorar a responder).
    func painelResumo() async throws -> PainelResumo {
        let data = try await send("GET", "/admin/resumo", timeout: 30)
        do {
            return try JSONDecoder().decode(PainelResumo.self, from: data)
        } catch {
            throw CasaAPIError.formato
        }
    }
}

// MARK: - Textos e contas (`painel.js`)

enum PainelTexto {
    static let titulo = "Painel"
    static let assistindoAgora = "Assistindo agora"
    static let semContato = "Sem contato com o Jellyfin, tentando de novo"
    static let procurando = "Procurando…"
    static let naoRespondeu = "O Jellyfin não respondeu. Tentando de novo sozinho."
    static let ninguem = "Ninguém está assistindo. Quando alguém der play, aparece aqui na hora."
    static let siteAberto = "Com o site aberto"
    static let noCanal = "No Canal OTA"
    static let verPedidos = "Ver pedidos"
    static let ultimasSessoes = "Últimas sessões"
    static let nenhumaSessao = "Nenhuma sessão nos últimos 30 dias."
    static let ultimos7Dias = "Últimos 7 dias"
    static let nadaAinda = "Nada ainda"
    static let servidor = "Servidor"
    static let semHistorico = "Não consegui ler o histórico. Tentando de novo sozinho."

    /// "1 pessoa assistindo · 2 com o site aberto".
    static func resumo(_ a: PainelAgora) -> String {
        let n = a.assistindo.count, o = a.online.count
        if n == 0 && o == 0 { return "Ninguém por aqui agora" }
        var partes = [n > 0 ? OTAFormat.plural(n, "pessoa assistindo", "pessoas assistindo") : "Ninguém assistindo"]
        if o > 0 { partes.append("\(o) com o site aberto") }
        return partes.joined(separator: " · ")
    }

    /// "1 h 20", "45 min", "menos de 1 min".
    static func duracao(_ seg: Double) -> String {
        let m = seg.isFinite ? Int((max(0, seg) / 60).rounded()) : 0
        if m < 1 { return "menos de 1 min" }
        let h = m / 60, r = m % 60
        if h == 0 { return "\(m) min" }
        return r == 0 ? "\(h) h" : "\(h) h " + String(format: "%02d", r)
    }

    /// "2 dias", "5 horas", "menos de 1 hora".
    static func duracaoLonga(_ seg: Double) -> String {
        let h = Int(max(0, seg) / 3600)
        if h >= 48 { return OTAFormat.plural(h / 24, "dia", "dias") }
        return h >= 1 ? OTAFormat.plural(h, "hora", "horas") : "menos de 1 hora"
    }

    /// "812 GB", "1,8 TB".
    static func tamanho(_ bytes: Double) -> String {
        let gb = max(0, bytes) / 1e9
        if gb >= 1000 {
            return String(format: "%.1f", gb / 1000).replacingOccurrences(of: ".", with: ",") + " TB"
        }
        return "\(Int(gb.rounded())) GB"
    }

    /// Pela largura: um filme em cinemascope 1920x808 é 1080p.
    static func qualidade(_ v: PainelVideo) -> String {
        let w = v.largura ?? 0, h = v.altura ?? 0
        if w <= 0 && h <= 0 { return "" }
        if w >= 3800 || h >= 2100 { return "4K" }
        if w >= 2500 || h >= 1400 { return "1440p" }
        if w >= 1900 || h >= 1060 { return "1080p" }
        if w >= 1260 || h >= 700 { return "720p" }
        return "\(h > 0 ? h : w * 9 / 16)p"
    }

    /// "Convertendo · 720p · 4,2 Mb/s" ou "1080p · qualidade original".
    static func video(_ v: PainelVideo) -> String {
        let q = qualidade(v)
        var partes: [String] = []
        if v.convertendo { partes.append("Convertendo") }
        if !q.isEmpty { partes.append(q) }
        if v.convertendo {
            if let m = v.mbps, m > 0 { partes.append(mbps(m) + " Mb/s") }
        } else {
            partes.append("qualidade original")
        }
        return partes.joined(separator: " · ")
    }

    private static func mbps(_ m: Double) -> String {
        if m == m.rounded() { return "\(Int(m))" }
        return String(format: "%.1f", m).replacingOccurrences(of: ".", with: ",")
    }

    /// "iPhone · Safari · em casa".
    static func lugar(_ aparelho: String?, _ rede: String?) -> String {
        var partes: [String] = []
        if let aparelho { partes.append(aparelho) }
        switch rede ?? "" {
        case "casa": partes.append("em casa")
        case "pc": partes.append("neste PC")
        case "fora": partes.append("fora de casa")
        default: break
        }
        return partes.joined(separator: " · ")
    }

    static func estado(_ s: PainelVivo) -> String {
        if s.pausado { return "Pausado" }
        if s.semSinal > 0 { return "Sem sinal há " + duracao(s.semSinal) }
        return "Assistindo"
    }

    /// "25:10 de 45:00".
    static func posicao(_ pos: Double, dur: Double?) -> String {
        guard let dur else { return OTAFormat.clock(pos) }
        return OTAFormat.clock(pos) + " de " + OTAFormat.clock(dur)
    }

    /// "termina às 22:41"; parado, "faltam 20 min"; sem duração, nada.
    static func falta(_ s: PainelVivo, pos: Double, agora: Date) -> String {
        guard let dur = s.dur else { return "" }
        let falta = max(0, dur - pos)
        if s.parado { return "faltam " + duracao(falta) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: agora.addingTimeInterval(falta))
        return "termina às " + String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "1 h 20 · até o fim · iPhone · Safari" / "12 min · parou em 40%".
    static func recente(_ s: PainelRecente) -> String {
        var partes = [duracao(s.seg)]
        if s.terminou {
            partes.append("até o fim")
        } else if let dur = s.dur {
            partes.append("parou em \(Int((min(1, s.pos / dur) * 100).rounded()))%")
        }
        if let a = s.aparelho { partes.append(a) }
        return partes.joined(separator: " · ")
    }

    private static let dias = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"]

    /// "2026-12-22" → "ter".
    static func diaDaSemana(_ dia: String) -> String {
        let p = dia.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return "" }
        var c = DateComponents()
        c.year = p[0]
        c.month = p[1]
        c.day = p[2]
        c.hour = 12
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        guard let d = cal.date(from: c) else { return "" }
        return dias[max(0, min(6, cal.component(.weekday, from: d) - 1))]
    }

    /// O número em cima da barra do dia ("2h", "<1h"; nada abaixo de meia hora).
    static func horasDoDia(_ seg: Double) -> String {
        guard seg >= 1800 else { return "" }
        let h = Int((seg / 3600).rounded())
        return h > 0 ? "\(h)h" : "<1h"
    }

    static func noAr(_ s: PainelServidor) -> String {
        if let v = s.jellyfin { return "no ar, versão " + v }
        return "não respondeu"
    }

    static func biblioteca(_ s: PainelServidor) -> String? {
        guard let filmes = s.filmes else { return nil }
        return [OTAFormat.plural(filmes, "filme", "filmes"),
                OTAFormat.plural(s.series ?? 0, "série", "séries"),
                OTAFormat.plural(s.episodios ?? 0, "episódio", "episódios")].joined(separator: ", ")
    }

    static func pedidos(_ n: Int) -> String {
        OTAFormat.plural(n, "pedido esperando", "pedidos esperando")
    }
}
