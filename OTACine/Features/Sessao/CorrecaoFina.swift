import Foundation

/// Correção fina da Sessão a dois (recursos.md §2.5, revista em 06/12). Igual à `driftAction` do site.
///
/// No iPhone, depois de pular, o vídeo leva 1 s ou mais para voltar a andar (busca o trecho pela rede).
/// A regra antiga pulava acima de 1 s e entrava num laço: pula, volta a tocar já atrasado, pula de novo.
/// Agora até 4 s corrige só na velocidade; acima pula para a posição esperada mais o lead, no máximo uma
/// vez a cada 20 s, e para de pular se dois pulos seguidos não resolvem.
enum CorrecaoFina {
    enum Acao: Equatable {
        case nada
        case velocidade(Float)
        case pular(Double)
    }

    /// No app nativo o relógio do AVPlayer é preciso: corrige a partir de 80 ms e só para abaixo de 30 ms.
    /// (O site fica com 0,15 / 0,05: o currentTime do navegador é grosso.) Dois iPhones lado a lado
    /// soam como eco já com ~0,1 s de diferença.
    static let nada = 0.08
    static let parar = 0.03
    static let leve = 1.0
    static let salto = 4.0
    static let intervaloSaltoMs = 20_000.0
    static let leadMaximo = 3.0
    /// Dois pulos ruins seguidos: só velocidade por 3 min (ou até um Seek / novo filme).
    static let semSaltoMs = 180_000.0

    static func limitar(_ lead: Double) -> Double {
        guard lead.isFinite else { return 0 }
        return min(leadMaximo, max(0, lead))
    }

    /// O atraso que sobrou na primeira medida depois de um pulo soma no lead.
    static func proximoLead(_ lead: Double, sobra: Double) -> Double {
        sobra.isFinite ? limitar(limitar(lead) + sobra) : limitar(lead)
    }

    /// Pulo que deixou mais de 1 s de diferença não adiantou (dois seguidos: para de pular até o próximo filme).
    static func saltoRuim(_ sobra: Double) -> Bool { !sobra.isFinite || abs(sobra) > leve }

    /// Depois do nosso Buffering + Ready tocando, a referência passa a ser a posição atual.
    static func rebase(_ c: SyncPlayCommand, posicao: Double, servidorMs: Double) -> SyncPlayCommand {
        guard c.command == "Unpause", posicao.isFinite, servidorMs.isFinite else { return c }
        return SyncPlayCommand(groupId: c.groupId, playlistItemId: c.playlistItemId, whenMs: servidorMs,
                               positionTicks: Int64((posicao * BaseItem.ticksPerSecond).rounded()),
                               command: c.command, emittedAtMs: c.emittedAtMs)
    }

    static func acao(esperado: Double, atual: Double, velocidade: Float, lead: Double,
                     agoraMs: Double, ultimoSaltoMs: Double, semSalto: Bool) -> Acao {
        let diff = esperado - atual
        let distancia = abs(diff)
        guard distancia.isFinite else { return .nada }
        let corrigindo = velocidade != 1
        if distancia <= (corrigindo ? parar : nada) { return .nada }
        let podePular = !semSalto && !(agoraMs - ultimoSaltoMs < intervaloSaltoMs)
        if distancia > salto && podePular { return .pular(esperado + limitar(lead)) }
        let passo: Float = distancia > leve ? 0.10 : 0.05
        return .velocidade(diff > 0 ? 1 + passo : 1 - passo)
    }
}
