import SwiftUI
import UIKit
import Combine

// Chegou na Cápsula (spec/recursos.md §4): só neste aparelho, por pessoa, a mesma conta do
// site (`arrivals` em `cine-capsula/public/casa.js`).
//
// - `cine.conhecidos.<uid>`: chaves já vistas na lista. Na primeira vez guarda todas sem marcar.
// - Chave nova = chegou: `cine.chegou.<uid>[chave] = {quando}` (ms). Faixa "NOVO" por 14 dias
//   ou até abrir o Detalhe.
// - `cine.copia.<uid>[chave] = {bytes, altura, canais, mudou?, aberto?}`: assinatura do primeiro
//   MediaSource. Mudou numa chave já conhecida: "Cópia nova: agora em …" no Detalhe por 7 dias
//   e a faixa "CÓPIA NOVA" até abrir o Detalhe.

@MainActor
final class ChegouStore: ObservableObject {
    struct Chegada: Codable, Hashable, Sendable {
        /// Milissegundos desde 1970 (como o `Date.now()` do site).
        var quando: Double
    }

    struct Copia: Codable, Hashable, Sendable {
        var bytes: Int64?
        var altura: Int?
        var canais: Int?
        /// Quando a assinatura mudou (ms); nil = cópia de sempre.
        var mudou: Double?
        /// O Detalhe já foi aberto depois da troca (a faixa sai, a linha fica).
        var aberto: Bool?

        init(bytes: Int64?, altura: Int?, canais: Int?, mudou: Double? = nil, aberto: Bool? = nil) {
            self.bytes = bytes
            self.altura = altura
            self.canais = canais
            self.mudou = mudou
            self.aberto = aberto
        }

        func mesmaCopia(que outra: Copia) -> Bool {
            bytes == outra.bytes && altura == outra.altura && canais == outra.canais
        }
    }

    /// Faixa no canto do cartaz.
    enum Faixa: Equatable, Sendable {
        case novo
        case copiaNova

        var texto: String { self == .novo ? CasaTexto.novo : CasaTexto.copiaNova }
        /// Vai no fim do rótulo do cartaz (", novo na Cápsula").
        var rotulo: String { self == .novo ? CasaTexto.novoRotulo : CasaTexto.copiaRotulo }
    }

    static let novoMs: Double = 14 * 86_400_000
    static let copiaMs: Double = 7 * 86_400_000

    @Published private(set) var chegou: [String: Chegada] = [:]
    @Published private(set) var copia: [String: Copia] = [:]

    private let session: SessionStore
    private var uid: String?
    private var demoFixo = false
    private var cancellables = Set<AnyCancellable>()

    init(session: SessionStore, library: LibraryStore) {
        self.session = session
        library.$movies
            .receive(on: DispatchQueue.main)
            .sink { [weak self] lista in self?.listaMudou(lista) }
            .store(in: &cancellables)
    }

    static func agoraMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    // MARK: Conta

    func entrouConta() { limpar() }
    func saiuConta() { limpar() }

    private func limpar() {
        uid = nil
        if !chegou.isEmpty { chegou = [:] }
        if !copia.isEmpty { copia = [:] }
    }

    // MARK: Lista nova (`arrivals`)

    private func listaMudou(_ lista: [BaseItem]) {
        // Capturas: o que `aplicarDemo` marcou fica (a lista recarregada não apaga).
        if demoFixo { return }
        guard let uid = OTAText.nonEmpty(session.client?.userId), !lista.isEmpty else { return }
        let agora = Self.agoraMs()
        let salvos = CasaLocal.read([String].self, CasaLocal.conhecidosKey(uid))
        let primeiraVez = salvos == nil
        var conhecidos = Set(salvos ?? [])
        var novosChegados = CasaLocal.read([String: Chegada].self, CasaLocal.chegouKey(uid)) ?? [:]
        var copias = CasaLocal.read([String: Copia].self, CasaLocal.copiaKey(uid)) ?? [:]

        for m in lista {
            let chave = m.movieKey
            let jaEra = conhecidos.contains(chave)
            if !jaEra {
                conhecidos.insert(chave)
                if !primeiraVez { novosChegados[chave] = Chegada(quando: agora) }
            }
            guard let sig = Self.assinatura(m) else { continue }
            if let antiga = copias[chave] {
                if !antiga.mesmaCopia(que: sig) {
                    copias[chave] = jaEra
                        ? Copia(bytes: sig.bytes, altura: sig.altura, canais: sig.canais, mudou: agora)
                        : sig
                }
            } else {
                copias[chave] = sig
            }
        }
        novosChegados = novosChegados.filter { agora - $0.value.quando < Self.novoMs }
        for (chave, c) in copias {
            if let mudou = c.mudou, !(agora - mudou < Self.copiaMs) {
                copias[chave] = Copia(bytes: c.bytes, altura: c.altura, canais: c.canais)
            }
        }

        CasaLocal.write(Array(conhecidos).sorted(), CasaLocal.conhecidosKey(uid))
        CasaLocal.write(novosChegados, CasaLocal.chegouKey(uid))
        CasaLocal.write(copias, CasaLocal.copiaKey(uid))
        self.uid = uid
        if chegou != novosChegados { chegou = novosChegados }
        if copia != copias { copia = copias }
    }

    // MARK: Leitura

    /// "NOVO" (chegou há menos de 14 dias) ou "CÓPIA NOVA" (trocada há menos de 7 dias e o
    /// Detalhe ainda não foi aberto).
    func faixa(_ item: BaseItem) -> Faixa? {
        guard uid != nil else { return nil }
        let chave = item.movieKey
        let agora = Self.agoraMs()
        if let c = chegou[chave], agora - c.quando < Self.novoMs { return .novo }
        if let c = copia[chave], let mudou = c.mudou, agora - mudou < Self.copiaMs, c.aberto != true {
            return .copiaNova
        }
        return nil
    }

    /// A cópia trocou há menos de 7 dias (linha "Cópia nova: …" no Detalhe).
    func copiaNova(_ item: BaseItem) -> Copia? {
        guard uid != nil, let c = copia[item.movieKey], let mudou = c.mudou,
              Self.agoraMs() - mudou < Self.copiaMs else { return nil }
        return c
    }

    /// Os chegados ainda marcados, do mais novo para o mais velho (desempate: `DateCreated`).
    func chegados(_ filmes: [BaseItem]) -> [BaseItem] {
        guard uid != nil, !chegou.isEmpty else { return [] }
        let agora = Self.agoraMs()
        let marcados = filmes.filter { m in
            guard let c = chegou[m.movieKey] else { return false }
            return agora - c.quando < Self.novoMs
        }
        return marcados.sorted { a, b in
            let qa = chegou[a.movieKey]?.quando ?? 0
            let qb = chegou[b.movieKey]?.quando ?? 0
            if qa != qb { return qa > qb }
            return (a.dateCreated ?? "") > (b.dateCreated ?? "")
        }
    }

    /// Abriu o Detalhe: tira a faixa "NOVO" (e a "CÓPIA NOVA").
    func abriuDetalhe(_ item: BaseItem) {
        guard let uid else { return }
        let chave = item.movieKey
        if chegou[chave] != nil {
            var c = chegou
            c[chave] = nil
            chegou = c
            CasaLocal.write(c, CasaLocal.chegouKey(uid))
        }
        if var cp = copia[chave], cp.mudou != nil, cp.aberto != true {
            cp.aberto = true
            var todas = copia
            todas[chave] = cp
            copia = todas
            CasaLocal.write(todas, CasaLocal.copiaKey(uid))
        }
    }

    // MARK: Assinatura, resolução, canais e selos

    /// `{bytes, altura, canais}` do primeiro MediaSource (`Size`, `Height` do vídeo, `Channels`
    /// do primeiro áudio). nil = nada para comparar.
    static func assinatura(_ m: BaseItem) -> Copia? {
        guard let ms = m.firstMediaSource else { return nil }
        let video = ms.streams.first { $0.isVideo }
        let audio = ms.streams.first { $0.isAudio }
        let bytes: Int64? = (ms.size ?? 0) > 0 ? ms.size : nil
        let altura: Int? = (video?.height ?? 0) > 0 ? video?.height : nil
        let canais: Int? = (audio?.channels ?? 0) > 0 ? audio?.channels : nil
        if bytes == nil && altura == nil && canais == nil { return nil }
        return Copia(bytes: bytes, altura: altura, canais: canais)
    }

    /// 2160 = 4K, 1080, 720 (a largura cobre os filmes em scope, ex. 1920×800).
    static func resolucao(altura: Int?, largura: Int? = nil) -> String? {
        let h = altura ?? 0, w = largura ?? 0
        if h >= 2000 || w >= 3200 { return "4K" }
        if h >= 1000 || w >= 1800 { return "1080p" }
        if h >= 700 || w >= 1200 { return "720p" }
        return nil
    }

    /// 8 = 7.1, 6 = 5.1, 2 = estéreo.
    static func canais(_ n: Int?) -> String? {
        let c = n ?? 0
        if c >= 8 { return "7.1" }
        if c >= 6 { return "5.1" }
        if c == 2 { return "estéreo" }
        return nil
    }

    /// Partes da linha "Cópia nova: agora em 1080p · 5.1" (a cópia que está aqui agora). Os canais
    /// são os da melhor faixa de áudio, como nos selos (a assinatura usa a primeira faixa só para
    /// perceber a troca, igual ao site); a resolução também olha a largura, como nos selos.
    static func linhaCopia(item: BaseItem, guardada: Copia) -> (chave: String, resto: String?) {
        let sig = assinatura(item) ?? guardada
        let video = item.firstMediaSource?.streams.first { $0.isVideo }
        let res = resolucao(altura: video?.height ?? sig.altura, largura: video?.width)
        let ch = melhoresCanais(item) ?? sig.canais
        return CasaTexto.copiaLinha(resolucao: res, canais: canais(ch))
    }

    /// Canais da faixa de áudio com mais canais (nil sem áudio com canais).
    static func melhoresCanais(_ m: BaseItem) -> Int? {
        let n = (m.firstMediaSource?.streams ?? []).filter { $0.isAudio }.map { $0.channels ?? 0 }.max() ?? 0
        return n > 0 ? n : nil
    }

    private static func ehPortugues(_ s: MediaStream) -> Bool {
        let l = (s.language ?? "").lowercased()
        return l == "por" || l == "pt" || l == "pt-br"
    }

    /// Selos de Informações: 4K/1080p/720p, 5.1/7.1, Dublado (áudio `por`), Legenda pt-BR
    /// (legenda `por` que não é forçada).
    static func selos(_ m: BaseItem) -> [String] {
        let streams = m.firstMediaSource?.streams ?? []
        var out: [String] = []
        if let v = streams.first(where: { $0.isVideo }), let r = resolucao(altura: v.height, largura: v.width) {
            out.append(r)
        }
        let audios = streams.filter { $0.isAudio }
        if let ch = canais(melhoresCanais(m)), ch != "estéreo" { out.append(ch) }
        if audios.contains(where: ehPortugues) { out.append(CasaTexto.dublado) }
        if streams.contains(where: { $0.type == "Subtitle" && ehPortugues($0) && $0.isForced != true }) {
            out.append(CasaTexto.legendaPt)
        }
        return out
    }

    // MARK: Modo demo (OTADemoCasa)

    /// Marca filmes como chegados (e um com cópia nova) só na memória, para as capturas.
    func aplicarDemo(chegados: [BaseItem], copiaNova: BaseItem?) {
        guard DemoMode.isActive, let uid = OTAText.nonEmpty(session.client?.userId) else { return }
        self.uid = uid
        demoFixo = true
        let agora = Self.agoraMs()
        var c = chegou
        for (i, m) in chegados.enumerated() {
            c[m.movieKey] = Chegada(quando: agora - Double(i) * 3_600_000)
        }
        chegou = c
        if let m = copiaNova {
            var todas = copia
            let sig = Self.assinatura(m) ?? Copia(bytes: nil, altura: 1080, canais: 6)
            todas[m.movieKey] = Copia(bytes: sig.bytes, altura: sig.altura ?? 1080, canais: sig.canais ?? 6,
                                      mudou: agora - 3_600_000)
            copia = todas
        }
    }
}
