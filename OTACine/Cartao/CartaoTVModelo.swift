import ActivityKit
import AppIntents
import Foundation
import Network
import Security

// Cartão da TV na tela de bloqueio (Atividade ao Vivo). Este arquivo entra no app e na extensão
// OTACineCartao: os dados do cartão, os botões e a conversa direta com o Chromecast.
//
// Com o iPhone bloqueado o app dorme e o SDK do Google solta a TV. Por isso os botões não usam o
// SDK: falam o protocolo do Chromecast (CASTV2, TLS na porta 8009) direto com o aparelho.

// MARK: - Dados

struct CartaoTVAtributos: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Fase: String, Codable, Hashable {
            case abrindo = "a"
            case tocando = "t"
            case pausado = "p"
            case semResposta = "s"
            case terminou = "f"
        }

        var fase: Fase
        /// Posição do filme no instante `quando`.
        var posicao: Double
        var quando: Date
        var duracao: Double
        /// 0…100; nil = a TV não deixa mexer no volume.
        var volume: Int?

        enum CodingKeys: String, CodingKey {
            case fase = "f", posicao = "p", quando = "q", duracao = "d", volume = "v"
        }

        /// O filme teria começado aqui se tivesse tocado direto até agora.
        var inicio: Date { quando.addingTimeInterval(-posicao) }
        var fim: Date { inicio.addingTimeInterval(max(1, duracao)) }

        func posicao(em agora: Date) -> Double {
            let p = fase == .tocando ? posicao + agora.timeIntervalSince(quando) : posicao
            return min(max(0, p), max(0, duracao))
        }

        /// Quando o cartão deixa de valer: o filme acabou e ninguém avisou.
        var validade: Date? { fase == .tocando && duracao > 0 ? fim.addingTimeInterval(8) : nil }

        /// Mudou o bastante para redesenhar? (a barra anda sozinha entre um aviso e outro)
        func difere(de outro: ContentState) -> Bool {
            if fase != outro.fase || volume != outro.volume || abs(duracao - outro.duracao) > 1 { return true }
            if fase == .tocando { return abs(inicio.timeIntervalSince(outro.inicio)) > 2.5 }
            return abs(posicao - outro.posicao) > 1
        }
    }

    /// Id do filme ou episódio no Jellyfin (aparece no endereço que a TV toca).
    var item: String
    var titulo: String
    /// "T1:E2" nos episódios.
    var episodio: String?
    var tv: String
    var host: String
    var porta: Int
    /// Logotipo em uma cor só: 2 bits por ponto, comprimido (CartaoTVLogo).
    var logo: Data?
    var logoLargura: Int = 0
    var logoAltura: Int = 0
    /// Cena do filme, bem pequena: o cartão inteiro tem de caber em 4 KB.
    var cena: Data?

    enum CodingKeys: String, CodingKey {
        case item = "i", titulo = "t", episodio = "e", tv = "n", host = "h", porta = "o"
        case logo = "l", logoLargura = "w", logoAltura = "a", cena = "c"
    }
}

// MARK: - Botões

enum CartaoTVAcao: String {
    case tocar, pausar, voltar, avancar, menos, mais, parar, ver
}

/// Botão do cartão. O sistema acorda o app em segundo plano e roda `perform` nele.
struct CartaoTVBotao: LiveActivityIntent {
    static var title: LocalizedStringResource = "Controlar a TV"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Ação")
    var acao: String

    init() { acao = CartaoTVAcao.ver.rawValue }

    init(_ acao: CartaoTVAcao) { self.acao = acao.rawValue }

    func perform() async throws -> some IntentResult {
        if let a = CartaoTVAcao(rawValue: acao) {
            await CartaoTVFila.unica.por { await CartaoTVComando.executar(a) }
        }
        return .result()
    }
}

/// Um toque de cada vez: dois "+10" seguidos somam 20.
actor CartaoTVFila {
    static let unica = CartaoTVFila()
    private var ultima: Task<Void, Never>?

    func por(_ trabalho: @escaping @Sendable () async -> Void) async {
        let antes = ultima
        let t = Task {
            await antes?.value
            await trabalho()
        }
        ultima = t
        await t.value
    }
}

enum CartaoTVComando {
    typealias Estado = CartaoTVAtributos.ContentState

    static var ativos: [Activity<CartaoTVAtributos>] {
        Activity<CartaoTVAtributos>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    static func atualizar(_ cartao: Activity<CartaoTVAtributos>, _ e: Estado) async {
        await cartao.update(ActivityContent(state: e, staleDate: e.validade))
    }

    static func executar(_ acao: CartaoTVAcao) async {
        guard let cartao = ativos.first else { return }
        let antes = cartao.content.state
        // Responde ao toque na hora; a resposta da TV corrige logo depois.
        if let palpite = palpite(acao, antes) { await atualizar(cartao, palpite) }
        do {
            let a = cartao.attributes
            let tv = try await CastDireto.mandar(acao, host: a.host, porta: a.porta, item: a.item)
            guard acao != .parar, let tv else {
                await acabou(cartao, antes, imediato: acao == .parar)
                return
            }
            await atualizar(cartao, tv.estado(duracao: antes.duracao))
        } catch {
            if acao == .parar && antes.fase == .semResposta {
                await acabou(cartao, antes, imediato: true)
                return
            }
            await atualizar(cartao, semResposta(antes))
        }
    }

    /// O app voltou para a frente sem saber da TV: confere e tira o cartão se o filme não está mais lá.
    static func conferir() async {
        for cartao in ativos {
            let a = cartao.attributes
            let antes = cartao.content.state
            do {
                if let tv = try await CastDireto.mandar(.ver, host: a.host, porta: a.porta, item: a.item) {
                    await atualizar(cartao, tv.estado(duracao: antes.duracao))
                } else {
                    await acabou(cartao, antes, imediato: true)
                }
            } catch {
                await atualizar(cartao, semResposta(antes))
            }
        }
    }

    private static func semResposta(_ antes: Estado) -> Estado {
        var e = antes
        e.posicao = antes.posicao(em: Date())
        e.quando = Date()
        e.fase = .semResposta
        return e
    }

    static func encerrarTodos(menos item: String? = nil) async {
        for cartao in Activity<CartaoTVAtributos>.activities where cartao.attributes.item != item {
            await cartao.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static func acabou(_ cartao: Activity<CartaoTVAtributos>, _ antes: Estado, imediato: Bool) async {
        var e = antes
        e.fase = .terminou
        e.quando = Date()
        await cartao.end(ActivityContent(state: e, staleDate: nil),
                         dismissalPolicy: imediato ? .immediate : .after(Date().addingTimeInterval(60)))
    }

    static func palpite(_ acao: CartaoTVAcao, _ e: Estado) -> Estado? {
        var n = e
        let agora = Date()
        n.posicao = e.posicao(em: agora)
        n.quando = agora
        switch acao {
        case .tocar: n.fase = .tocando
        case .pausar: n.fase = .pausado
        case .voltar: n.posicao = max(0, n.posicao - 10)
        case .avancar: n.posicao = min(max(0, n.duracao - 1), n.posicao + 10)
        case .menos: n.volume = e.volume.map { max(0, $0 - 5) }
        case .mais: n.volume = e.volume.map { min(100, $0 + 5) }
        case .parar, .ver: return nil
        }
        return n
    }
}

// MARK: - Conversa direta com o Chromecast

/// O que a TV respondeu.
struct CastDiretoEstado: Equatable {
    var tocando: Bool
    var posicao: Double
    var duracao: Double?
    var volume: Int?

    func estado(duracao antes: Double) -> CartaoTVAtributos.ContentState {
        CartaoTVAtributos.ContentState(fase: tocando ? .tocando : .pausado, posicao: posicao, quando: Date(),
                                       duracao: duracao ?? antes, volume: volume)
    }
}

/// Uma ligação curta: abre, pergunta, manda, lê a resposta e fecha.
final class CastDireto: @unchecked Sendable {
    enum Falha: Error { case fechou, invalida }

    private static let conexao = "urn:x-cast:com.google.cast.tp.connection"
    private static let pulso = "urn:x-cast:com.google.cast.tp.heartbeat"
    private static let receptor = "urn:x-cast:com.google.cast.receiver"
    private static let midia = "urn:x-cast:com.google.cast.media"

    private let ligacao: NWConnection
    private let fila: DispatchQueue
    private var sobra = Data()
    private var numero = 0
    /// A abertura já deu certo ou errado (só mexe nele a `fila`, que é uma de cada vez).
    private var respondeu = false

    private init(host: String, porta: Int) {
        let fila = DispatchQueue(label: "br.ota.cine.cartao.tv")
        self.fila = fila
        let tls = NWProtocolTLS.Options()
        // O certificado do Chromecast é dele mesmo (não há autoridade para conferir).
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, pronto in pronto(true) }, fila)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 5
        tcp.noDelay = true
        let p = NWEndpoint.Port(rawValue: UInt16(clamping: porta)) ?? 8009
        ligacao = NWConnection(host: NWEndpoint.Host(host), port: p, using: NWParameters(tls: tls, tcp: tcp))
    }

    /// Manda `acao` e devolve o estado da TV. nil = a TV não está mais com esse filme.
    static func mandar(_ acao: CartaoTVAcao, host: String, porta: Int, item: String) async throws -> CastDiretoEstado? {
        let c = CastDireto(host: host, porta: porta)
        let limite = Task {
            try await Task.sleep(nanoseconds: 9_000_000_000)
            c.ligacao.cancel()
        }
        defer {
            limite.cancel()
            // Sem mandar CLOSE: a TV podia entender como "ninguém mais usa" e fechar o filme.
            c.ligacao.stateUpdateHandler = nil
            c.ligacao.cancel()
        }
        try await c.abrir()
        return try await c.conversar(acao, item: item)
    }

    private func conversar(_ acao: CartaoTVAcao, item: String) async throws -> CastDiretoEstado? {
        try await enviar(Self.conexao, para: "receiver-0", ["type": "CONNECT", "origin": [String: Any]()])
        var geral = try await pedir(Self.receptor, para: "receiver-0", ["type": "GET_STATUS"])
        let status = geral["status"] as? [String: Any] ?? [:]
        let apps = status["applications"] as? [[String: Any]] ?? []
        guard let app = apps.first(where: { a in
            (a["namespaces"] as? [[String: Any]] ?? []).contains { $0["name"] as? String == Self.midia }
        }), let destino = app["transportId"] as? String else { return nil }

        try await enviar(Self.conexao, para: destino, ["type": "CONNECT", "origin": [String: Any]()])
        var m = Self.primeiro(try await pedir(Self.midia, para: destino, ["type": "GET_STATUS"]))
        guard let atual = m, Self.vivo(atual), let sessao = atual["mediaSessionId"] as? Int else { return nil }
        let info = atual["media"] as? [String: Any]
        let endereco = (info?["contentUrl"] as? String ?? "") + (info?["contentId"] as? String ?? "")
        // Outro aparelho pôs outra coisa na TV: este cartão não manda nela.
        guard item.isEmpty || endereco.localizedCaseInsensitiveContains(item) else { return nil }
        let duracao = Self.numero(info?["duration"])
        let agora = Self.numero(atual["currentTime"]) ?? 0

        func comando(_ tipo: String, _ mais: [String: Any] = [:]) async throws {
            var corpo: [String: Any] = ["type": tipo, "mediaSessionId": sessao]
            corpo.merge(mais) { $1 }
            if let r = Self.primeiro(try await pedir(Self.midia, para: destino, corpo)) { m = r }
        }

        switch acao {
        case .ver:
            break
        case .tocar:
            if atual["playerState"] as? String == "PAUSED" { try await comando("PLAY") }
        case .pausar:
            if atual["playerState"] as? String != "PAUSED" { try await comando("PAUSE") }
        case .voltar, .avancar:
            var alvo = max(0, agora + (acao == .voltar ? -10 : 10))
            if let duracao, duracao > 1 { alvo = min(alvo, duracao - 1) }
            try await comando("SEEK", ["currentTime": alvo])
            // A TV leva um instante para voltar a tocar depois do pulo.
            for _ in 0..<4 where m?["playerState"] as? String == "BUFFERING" {
                try await Task.sleep(nanoseconds: 700_000_000)
                m = Self.primeiro(try await pedir(Self.midia, para: destino, ["type": "GET_STATUS"])) ?? m
            }
        case .menos, .mais:
            if let v = Self.volume(geral) {
                let nivel = Double(min(100, max(0, v + (acao == .menos ? -5 : 5)))) / 100
                let r = try await pedir(Self.receptor, para: "receiver-0",
                                        ["type": "SET_VOLUME", "volume": ["level": nivel]])
                if r["status"] != nil { geral = r }
                if acao == .mais, Self.mudo(geral) {
                    geral = try await pedir(Self.receptor, para: "receiver-0",
                                            ["type": "SET_VOLUME", "volume": ["muted": false]])
                }
            }
        case .parar:
            try await comando("STOP")
            return nil
        }

        guard let fim = m, Self.vivo(fim) else { return nil }
        return CastDiretoEstado(tocando: fim["playerState"] as? String != "PAUSED",
                                posicao: Self.numero(fim["currentTime"]) ?? agora,
                                duracao: Self.numero((fim["media"] as? [String: Any])?["duration"]) ?? duracao,
                                volume: Self.volume(geral))
    }

    // MARK: Respostas

    private static func primeiro(_ r: [String: Any]) -> [String: Any]? {
        (r["status"] as? [[String: Any]])?.first
    }

    private static func vivo(_ m: [String: Any]) -> Bool { m["playerState"] as? String != "IDLE" }

    private static func numero(_ v: Any?) -> Double? {
        guard let d = (v as? NSNumber)?.doubleValue, d.isFinite else { return nil }
        return d
    }

    private static func volume(_ r: [String: Any]) -> Int? {
        guard let v = (r["status"] as? [String: Any])?["volume"] as? [String: Any],
              (v["controlType"] as? String)?.lowercased() != "fixed", let n = numero(v["level"]) else { return nil }
        return Int((n * 100).rounded())
    }

    private static func mudo(_ r: [String: Any]) -> Bool {
        ((r["status"] as? [String: Any])?["volume"] as? [String: Any])?["muted"] as? Bool ?? false
    }

    // MARK: Ligação

    private func abrir() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            ligacao.stateUpdateHandler = { [self] estado in
                guard !respondeu else { return }
                switch estado {
                case .ready:
                    respondeu = true
                    c.resume()
                case .failed(let erro):
                    respondeu = true
                    c.resume(throwing: erro)
                case .cancelled:
                    respondeu = true
                    c.resume(throwing: Falha.fechou)
                default:
                    break // .waiting: o Wi-Fi pode estar acordando; quem desiste é o limite de tempo
                }
            }
            ligacao.start(queue: fila)
        }
    }

    private func pedir(_ canal: String, para destino: String, _ corpo: [String: Any]) async throws -> [String: Any] {
        numero += 1
        let meu = numero
        var c = corpo
        c["requestId"] = meu
        try await enviar(canal, para: destino, c)
        while true {
            let (de, resposta) = try await receber()
            switch resposta["type"] as? String ?? "" {
            case "PING":
                try await enviar(Self.pulso, para: de, ["type": "PONG"])
            case "CLOSE":
                throw Falha.fechou
            default:
                if (resposta["requestId"] as? NSNumber)?.intValue == meu { return resposta }
            }
        }
    }

    private func enviar(_ canal: String, para destino: String, _ corpo: [String: Any]) async throws {
        let json = try JSONSerialization.data(withJSONObject: corpo)
        // CastMessage (protobuf): versão 0, origem, destino, canal, tipo texto, corpo.
        var m = Data([0x08, 0x00])
        for (campo, texto) in [(2, Data("sender-otacine-cartao".utf8)), (3, Data(destino.utf8)), (4, Data(canal.utf8))] {
            m.append(UInt8(campo << 3 | 2))
            m.append(Self.varint(texto.count))
            m.append(texto)
        }
        m.append(contentsOf: [0x28, 0x00, 0x32])
        m.append(Self.varint(json.count))
        m.append(json)
        let n = UInt32(m.count)
        var quadro = Data([UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)])
        quadro.append(m)
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            ligacao.send(content: quadro, completion: .contentProcessed { erro in
                if let erro { c.resume(throwing: erro) } else { c.resume() }
            })
        }
    }

    /// Próxima mensagem: quem mandou e o corpo.
    private func receber() async throws -> (String, [String: Any]) {
        while true {
            if sobra.count >= 4 {
                let n = sobra.prefix(4).reduce(0) { $0 << 8 | Int($1) }
                guard n <= 1 << 20 else { throw Falha.invalida }
                if sobra.count >= 4 + n {
                    let m = [UInt8](sobra.dropFirst(4).prefix(n))
                    sobra = Data(sobra.dropFirst(4 + n))
                    return try Self.abrirMensagem(m)
                }
            }
            sobra.append(try await ler())
        }
    }

    private func ler() async throws -> Data {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data, Error>) in
            ligacao.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { dados, _, _, erro in
                if let dados, !dados.isEmpty {
                    c.resume(returning: dados)
                } else {
                    c.resume(throwing: erro ?? Falha.fechou)
                }
            }
        }
    }

    private static func varint(_ valor: Int) -> Data {
        var v = valor
        var d = Data()
        while v > 127 {
            d.append(UInt8(v & 127 | 128))
            v >>= 7
        }
        d.append(UInt8(v))
        return d
    }

    private static func abrirMensagem(_ b: [UInt8]) throws -> (String, [String: Any]) {
        var i = 0
        var de = ""
        var corpo: [String: Any] = [:]
        func ler() throws -> Int {
            var v = 0, passo = 0
            while i < b.count, passo < 63 {
                let x = Int(b[i])
                i += 1
                v |= (x & 127) << passo
                if x & 128 == 0 { return v }
                passo += 7
            }
            throw Falha.invalida
        }
        while i < b.count {
            let chave = try ler()
            switch chave & 7 {
            case 0:
                _ = try ler()
            case 2:
                let n = try ler()
                guard n >= 0, n <= b.count - i else { throw Falha.invalida }
                let pedaco = Data(b[i..<(i + n)])
                i += n
                if chave >> 3 == 2 { de = String(decoding: pedaco, as: UTF8.self) }
                if chave >> 3 == 6 {
                    corpo = (try? JSONSerialization.jsonObject(with: pedaco)) as? [String: Any] ?? [:]
                }
            default:
                throw Falha.invalida
            }
        }
        return (de, corpo)
    }
}
