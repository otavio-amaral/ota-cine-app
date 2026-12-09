import SwiftUI
import Combine

// Modo cama (spec/recursos.md §7.3): o timer de "Dormir", as contas da pausa de fala e do
// começo da cena, a marca `cine.sono.<uid>` = `{chave, t, inicioCena}` e a pergunta
// "Você dormiu em 1:12:03." na próxima vez que o filme for aberto.

// MARK: - Textos (iguais aos do site)

enum CamaTexto {
    static let dormir = "Dormir"
    static let desligado = "Dormir desligado"
    static let desligar = "Desligar"
    static let fimDaCena = "fim da cena"
    /// Embaixo da lua compacta do player (o rótulo do VoiceOver diz a frase inteira).
    static let fimCurto = "cena"
    static let voltarComeco = "Voltar ao começo da cena"
    static let continuar = "Continuar de onde parei"

    /// Item do menu "Dormir".
    static func opcao(_ modo: SonoTimer.Modo) -> String {
        switch modo {
        case .cena: return "No fim desta cena"
        case .quinze: return "Em 15 min"
        case .trinta: return "Em 30 min"
        case .hora: return "Em 1 hora"
        }
    }

    /// Toast ao ligar.
    static func ligado(_ modo: SonoTimer.Modo) -> String {
        switch modo {
        case .cena: return "Dormir no fim desta cena"
        case .quinze: return "Dormir em 15 min"
        case .trinta: return "Dormir em 30 min"
        case .hora: return "Dormir em 1 hora"
        }
    }

    /// Rótulo da lua: "Dormir: faltam 29 minutos" / "Dormir: falta 1 minuto" / "Dormir no fim desta cena".
    static func luaRotulo(restante: Int?) -> String {
        guard let restante else { return "Dormir no fim desta cena" }
        let min = max(1, Int((Double(restante) / 60).rounded(.up)))
        return min == 1 ? "Dormir: falta 1 minuto" : "Dormir: faltam \(min) minutos"
    }

    static func dormiuEm(_ t: Double) -> String { "Você dormiu em \(OTAFormat.clock(t))." }
}

// MARK: - Contas (puras)

struct CamaPausa: Equatable {
    let start: Double
    let end: Double
}

enum CamaConta {
    static func r1(_ x: Double) -> Double {
        guard x.isFinite else { return 0 }
        return (x * 10).rounded() / 10
    }

    /// Começos dos capítulos (segundos), em ordem.
    static func capitulos(_ chapters: [ItemChapter]?) -> [Double] {
        (chapters ?? []).map { $0.startSeconds }.filter { $0.isFinite && $0 >= 0 }.sorted()
    }

    /// `speechGaps`: pausas de fala de `min` segundos ou mais (antes da 1ª fala e depois da
    /// última também contam).
    static func pausas(_ cues: [PlayerCue], duracao: Double, min: Double = 2.5) -> [CamaPausa] {
        var out: [CamaPausa] = []
        var fim: Double = 0
        for c in cues {
            if c.start - fim >= min { out.append(CamaPausa(start: fim, end: c.start)) }
            fim = max(fim, c.end)
        }
        if duracao > 0 && duracao - fim >= min { out.append(CamaPausa(start: fim, end: duracao)) }
        return out
    }

    /// `sleepPoint`: a partir de quando (tempo do filme) começa a baixar o volume. A próxima
    /// pausa de fala de 2,5 s ou mais (ou já, se agora é uma pausa assim e ainda sobram 2,5 s),
    /// ou o próximo capítulo; no máximo 5 min de espera. Sem legenda nem capítulos: já.
    static func pontoDeDormir(cues: [PlayerCue], capitulos: [Double], desde: Double, duracao: Double,
                              min: Double = 2.5, espera: Double = 300) -> Double {
        if cues.isEmpty && capitulos.count < 2 { return desde }
        var melhor = desde + espera
        for g in pausas(cues, duracao: duracao, min: min) {
            if g.start >= desde {
                melhor = Swift.min(melhor, g.start)
                break
            }
            if g.start <= desde && g.end - desde >= min {
                melhor = desde
                break
            }
        }
        if capitulos.count >= 2, let n = capitulos.first(where: { $0 > desde + 0.5 }) {
            melhor = Swift.min(melhor, n)
        }
        return melhor
    }

    /// `sceneStart`: o capítulo em que `t` está, ou o fim da última pausa de fala de 2,5 s
    /// antes de `t`; sem nada disso, 1 min antes.
    static func inicioCena(cues: [PlayerCue], capitulos: [Double], t: Double, duracao: Double,
                           min: Double = 2.5) -> Double {
        if capitulos.count >= 2, let c = capitulos.last(where: { $0 <= t }) { return c }
        if let g = pausas(cues, duracao: duracao, min: min).last(where: { $0.end <= t + 0.05 }) { return g.end }
        return Swift.max(0, t - 60)
    }
}

// MARK: - Timer de "Dormir" (um por player)

@MainActor
final class SonoTimer: ObservableObject {
    enum Modo: String, CaseIterable, Identifiable {
        case cena
        case quinze = "15"
        case trinta = "30"
        case hora = "60"

        var id: String { rawValue }

        var minutos: Double? {
            switch self {
            case .cena: return nil
            case .quinze: return 15
            case .trinta: return 30
            case .hora: return 60
            }
        }
    }

    enum Fase: Equatable {
        /// Contando os minutos.
        case timer
        /// Esperando a pausa de fala (ou o capítulo).
        case esperando
        /// Baixando o volume em 8 s.
        case apagando
        /// Pausou: o player está fechando.
        case fim
    }

    enum Acao: Equatable {
        case nada
        case volume(Float)
        case dormir
    }

    @Published private(set) var modo: Modo?
    @Published private(set) var fase: Fase?
    /// Segundos que faltam no timer (a lua mostra "29:12").
    @Published private(set) var restante: Int = 0

    private var ate: TimeInterval = 0
    private var desde: Double = 0
    private var apagarEm: TimeInterval = 0
    private var ultimaPosicao: Double?
    private(set) var volumeInicial: Float = 1

    var ligado: Bool { modo != nil }
    var apagando: Bool { fase == .apagando }
    /// Segundos para a lua (nil no "fim desta cena" e depois que o tempo acabou).
    var restanteMostrado: Int? { fase == .timer ? restante : nil }

    private var agora: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func ligar(_ modo: Modo, posicao: Double) {
        self.modo = modo
        ultimaPosicao = posicao
        volumeInicial = 1
        if let m = modo.minutos {
            ate = agora + m * 60
            restante = Int(m * 60)
            fase = .timer
        } else {
            desde = posicao
            restante = 0
            fase = .esperando
        }
    }

    /// Desliga. Devolve o volume a pôr de volta se estava baixando (nil se não mexeu nele).
    @discardableResult
    func desligar() -> Float? {
        let volta: Float? = (fase == .apagando || fase == .fim) ? volumeInicial : nil
        if modo != nil { modo = nil }
        if fase != nil { fase = nil }
        if restante != 0 { restante = 0 }
        ultimaPosicao = nil
        return volta
    }

    /// Um tique do player (a cada 100 ms).
    func tique(posicao t: Double, tocando: Bool, buscando: Bool, falas: [PlayerCue],
               capitulos: [Double], duracao: Double, volume: Float) -> Acao {
        guard modo != nil, var f = fase else { return .nada }
        let now = agora
        if f == .timer {
            let falta = max(0, Int((ate - now).rounded(.up)))
            if restante != falta { restante = falta }
            if now >= ate {
                f = .esperando
                fase = .esperando
                desde = t
            }
        }
        if f == .esperando {
            // Pulou (seek): a espera recomeça de onde parou.
            if let u = ultimaPosicao, abs(t - u) > 2 { desde = t }
            if tocando && !buscando {
                let ponto = CamaConta.pontoDeDormir(cues: falas, capitulos: capitulos, desde: desde, duracao: duracao)
                if t >= ponto {
                    f = .apagando
                    fase = .apagando
                    apagarEm = now
                    volumeInicial = volume
                }
            }
        }
        ultimaPosicao = t
        if f == .apagando {
            let k = min(1, max(0, (now - apagarEm) / 8))
            if k >= 1 {
                fase = .fim
                return .dormir
            }
            return .volume(max(0, volumeInicial * Float(1 - k)))
        }
        return .nada
    }
}

// MARK: - Marca `cine.sono.<uid>`

struct SonoMarca: Codable, Equatable {
    var chave: String
    var t: Double
    var inicioCena: Double

    init(chave: String, t: Double, inicioCena: Double) {
        self.chave = chave
        self.t = t
        self.inicioCena = inicioCena
    }

    enum CodingKeys: String, CodingKey { case chave, t, inicioCena }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chave = c.lenient(String.self, .chave) ?? ""
        t = SonoMarca.numero(c, .t) ?? 0
        inicioCena = SonoMarca.numero(c, .inicioCena) ?? -1
    }

    private static func numero(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Double? {
        if let n = c.lenient(Double.self, k), n.isFinite { return n }
        if let s = c.lenient(String.self, k), let n = Double(s), n.isFinite { return n }
        return nil
    }

    /// Onde volta o "Voltar ao começo da cena".
    var comecoDaCena: Double { inicioCena >= 0 ? inicioCena : t }
}

enum SonoLocal {
    static func key(_ uid: String) -> String { "cine.sono.\(uid)" }

    static func ler(_ uid: String) -> SonoMarca? {
        guard let m = CasaLocal.read(SonoMarca.self, key(uid)), !m.chave.isEmpty, m.t > 0 else { return nil }
        return m
    }

    static func gravar(_ m: SonoMarca, uid: String) {
        guard !uid.isEmpty else { return }
        CasaLocal.write(m, key(uid))
    }

    static func apagar(_ uid: String) {
        guard !uid.isEmpty else { return }
        CasaLocal.remove(key(uid))
    }
}

// MARK: - A pergunta "Você dormiu em …" (antes de abrir o filme)

@MainActor
final class SonoStore: ObservableObject {
    struct Pergunta: Identifiable {
        let id = UUID()
        let item: BaseItem
        let marca: SonoMarca
    }

    enum Escolha: Equatable {
        /// Sem marca para este filme: abre normalmente.
        case semMarca
        /// Fechou a folha sem escolher: não abre.
        case cancelar
        /// Abre neste ponto.
        case comecar(Double)
    }

    @Published var pergunta: Pergunta?

    private let session: SessionStore
    private var continuacao: CheckedContinuation<Escolha, Never>?

    init(session: SessionStore) {
        self.session = session
    }

    private var uid: String? { OTAText.nonEmpty(session.user?.id) }

    /// O `beforePlay` do site: com a marca deste filme, pergunta e espera a escolha.
    func perguntar(item: BaseItem) async -> Escolha {
        guard let uid, let marca = SonoLocal.ler(uid), marca.chave == item.movieKey else { return .semMarca }
        // Uma pergunta por vez: a anterior conta como fechada.
        responder(.cancelar)
        return await withCheckedContinuation { (c: CheckedContinuation<Escolha, Never>) in
            continuacao = c
            pergunta = Pergunta(item: item, marca: marca)
        }
    }

    /// Um dos dois botões: apaga a marca e abre no ponto escolhido.
    func escolher(voltarAoComeco: Bool) {
        guard let p = pergunta else { return }
        if let uid { SonoLocal.apagar(uid) }
        let inicio = voltarAoComeco ? p.marca.comecoDaCena : p.marca.t
        pergunta = nil
        responder(.comecar(max(0, inicio)))
    }

    /// A folha fechou (arrastando para baixo ou depois de escolher).
    func fechou() {
        if pergunta != nil { pergunta = nil }
        responder(.cancelar)
    }

    func saiuConta() {
        pergunta = nil
        responder(.cancelar)
    }

    /// Capturas (OTADemoCasa sono): a folha aberta sobre o Detalhe, sem tocar nada depois.
    func demoPerguntar(_ item: BaseItem) {
        guard let uid, let marca = SonoLocal.ler(uid) else { return }
        pergunta = Pergunta(item: item, marca: marca)
    }

    private func responder(_ e: Escolha) {
        guard let c = continuacao else { return }
        continuacao = nil
        c.resume(returning: e)
    }
}
