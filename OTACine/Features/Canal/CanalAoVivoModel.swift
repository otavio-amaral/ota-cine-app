import SwiftUI
import AVFoundation
import Combine
import MediaPlayer
import UIKit

// Motor do canal ao vivo (spec/recursos.md §13): um AVPlayer só dele, sempre no ponto de todo
// mundo pelo relógio do servidor. Nada vai para o Jellyfin como progresso (não mexe em Continue
// assistindo); só a marca de visto, para quem viu mais da metade e ficou até o fim.

@MainActor
final class CanalAoVivoModel: ObservableObject {
    enum Fase: Equatable {
        case filme
        case intervalo
    }

    @Published private(set) var fase: Fase = .filme
    /// O título da grade que está tocando (ou abrindo).
    @Published private(set) var item: CanalItem?
    /// O mesmo título no Jellyfin (faixas de áudio e legenda).
    @Published private(set) var base: BaseItem?
    /// No intervalo: o que começa em seguida.
    @Published private(set) var proximo: CanalItem?
    @Published private(set) var selection = TrackSelection(audio: nil, sub: -1)

    /// Tocando no ponto de todos (senão, ficou para trás).
    @Published private(set) var vivo = true
    /// Segundos para trás, quando ficou (0 = ao vivo).
    @Published private(set) var atras = 0
    @Published private(set) var carregando = true
    @Published private(set) var pausado = false
    @Published private(set) var cortinaAberta = false
    @Published private(set) var controles = true
    @Published private(set) var faixasAbertas = false
    /// Capturas: imagem parada no lugar do vídeo.
    @Published private(set) var quadroDemo: URL?

    let player = AVPlayer()
    let timeline = PlayerTimeline()

    private unowned let canal: CanalStore
    private let client: JellyfinClient
    private let library: LibraryStore
    private let toasts: ToastCenter
    private var tracks: TrackSelectionStore?

    private var comecou = false
    private var encerrado = false
    /// Cada título (ou intervalo) é uma vez nova: resposta atrasada da anterior não entra.
    private var vez = 0
    /// O título atual chegou ao fim aqui (não volta para ele).
    private var acabou = false
    /// Buscando o item ou carregando a fonte: ainda não conta como tocando nem como pausado.
    private var abrindo = true
    /// Saltos no que já baixou, por título.
    private var ajustes = 0
    private var assistido: Double = 0
    private var ultimaAmostra: Double?
    private var alvoBusca: Double?
    private var vezBusca = 0
    private var playSessionId = ""
    private var metodo: PlayMethod = .directPlay
    /// Fonte nova só para trocar o áudio de quem está para trás: volta a este ponto.
    private var pontoFixo: Double?
    private var fontePronta = false
    /// Uma ligação (ou outro app) tomou o áudio.
    private var interrompido = false
    private var tocavaAntes = false
    private var ultimoEstado: AVPlayer.TimeControlStatus?

    private var falas: [PlayerCue] = []
    private var falasBaixadas: [Int: [PlayerCue]] = [:]
    private var grupoAudio: AVMediaSelectionGroup?

    private var cancellables = Set<AnyCancellable>()
    private var daFonte = Set<AnyCancellable>()
    private var abrirTask: Task<Void, Never>?
    private var tiqueTask: Task<Void, Never>?
    private var ocioTask: Task<Void, Never>?
    private var legendaTask: Task<Void, Never>?
    private var faixasTask: Task<Void, Never>?
    private var cortinaTask: Task<Void, Never>?
    private var alvosRemotos: [(MPRemoteCommand, Any)] = []
    private var segundos = 0
    private let isDemo = DemoMode.isActive

    init(canal: CanalStore, client: JellyfinClient, library: LibraryStore, toasts: ToastCenter) {
        self.canal = canal
        self.client = client
        self.library = library
        self.toasts = toasts
    }

    // MARK: Atalhos

    var faixasDeAudio: [MediaStream] { base?.firstMediaSource?.audioStreams ?? [] }
    var legendas: [MediaStream] { base?.firstMediaSource?.subtitleStreams ?? [] }
    var temFaixas: Bool { isDemo || faixasDeAudio.count > 1 || !legendas.isEmpty }
    /// O que vem depois do título na tela.
    var depois: CanalItem? { item.flatMap { canal.depois(de: $0) } }

    private var posicao: Double {
        if let alvoBusca { return alvoBusca }
        let t = player.currentTime().seconds
        return t.isFinite ? max(0, t) : 0
    }

    private var duracao: Double {
        let d = player.currentItem?.duration.seconds ?? 0
        if d.isFinite && d > 0 { return d }
        return item?.dur ?? 0
    }

    /// Quantos segundos o canal está na minha frente.
    private var atraso: Double {
        guard let item else { return 0 }
        return (canal.agora() - item.a) / 1000 - posicao
    }

    private var tocandoDeFato: Bool { player.timeControlStatus == .playing && alvoBusca == nil }

    // MARK: Abrir

    /// A tela apareceu.
    func comecar(tracks: TrackSelectionStore) {
        guard !comecou, !encerrado else { return }
        comecou = true
        self.tracks = tracks
        guard !isDemo else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.appliesMediaSelectionCriteriaAutomatically = false
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        observar()
        comandosRemotos()
        tiqueTask = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                self.tiqueCurto()
                n += 1
                if n % 4 == 0 { self.tique() }
            }
        }
        seguir()
    }

    /// Vai para o que está no ar agora, ou para o intervalo.
    private func seguir() {
        guard !encerrado else { return }
        let s = canal.situacao()
        if let no = s.no, !(acabou && no.s == item?.s), no.b - canal.agora() > 5000 {
            tocar(no)
        } else {
            intervalo(s.prox)
        }
    }

    private func tocar(_ x: CanalItem) {
        vez += 1
        let minha = vez
        soltarFonte()
        fase = .filme
        item = x
        base = nil
        proximo = nil
        vivo = true
        atras = 0
        acabou = false
        abrindo = true
        ajustes = 0
        assistido = 0
        pontoFixo = nil
        falasBaixadas = [:]
        carregando = true
        pausado = false
        faixasAbertas = false
        cortinaAberta = false
        timeline.current = 0
        timeline.duration = x.dur
        acordar()
        // A cortina nunca fica fechada mais que 3,5 s.
        cortinaTask?.cancel()
        cortinaTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if Task.isCancelled { return }
            self?.cortinaAberta = true
        }
        avisar()
        abrirTask = Task { [weak self] in
            guard let client = self?.client else { return }
            do {
                let m = try await client.item(id: x.itemId)
                guard let self, self.vez == minha, !self.encerrado else { return }
                guard m.firstMediaSource != nil else {
                    self.naoAbriu(OTAStrings.noVideoFile)
                    return
                }
                self.base = m
                self.selection = self.tracks?.selection(for: m) ?? TrackSelection.defaults(for: m)
                self.carregar()
            } catch {
                guard let self, self.vez == minha, !self.encerrado else { return }
                let jf = error as? JellyfinError
                let quieto = jf == JellyfinError.unauthorized || jf == JellyfinError.cancelled
                self.naoAbriu(quieto ? nil : OTAStrings.cantOpenMovie)
            }
        }
    }

    private func naoAbriu(_ texto: String?) {
        if let texto { toasts.show(texto) }
        canal.fechar()
    }

    // MARK: Fonte

    private func carregar() {
        guard let base, let source = base.firstMediaSource else { return }
        abrindo = true
        fontePronta = false
        carregando = true
        playSessionId = JellyfinClient.newPlaySessionId()
        guard let stream = client.stream(for: base, source: source, audioIndex: selection.audio,
                                         playSessionId: playSessionId) else {
            naoAbriu(OTAStrings.videoFailed)
            return
        }
        metodo = stream.playMethod
        let novo = AVPlayerItem(asset: AVURLAsset(url: stream.url))
        novo.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak novo] status in
                guard let self, let novo else { return }
                self.mudouFonte(status, novo)
            }
            .store(in: &daFonte)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: novo)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.terminou() }
            .store(in: &daFonte)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: novo)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.falhouVideo() }
            .store(in: &daFonte)
        player.replaceCurrentItem(with: novo)
        aplicarLegenda()
    }

    private func mudouFonte(_ status: AVPlayerItem.Status, _ novo: AVPlayerItem) {
        guard !encerrado, player.currentItem === novo else { return }
        switch status {
        case .readyToPlay:
            guard !fontePronta else { return }
            fontePronta = true
            escolherFaixas(novo)
            let ponto = pontoInicial()
            guard ponto > 0.5 else {
                podeTocar(novo)
                return
            }
            alvoBusca = ponto
            let tempo = CMTime(seconds: ponto, preferredTimescale: 600)
            let folga = CMTime(seconds: 0.5, preferredTimescale: 600)
            Task { [weak self] in
                guard let self else { return }
                _ = await self.player.seek(to: tempo, toleranceBefore: folga, toleranceAfter: folga)
                guard self.player.currentItem === novo else { return }
                self.alvoBusca = nil
                self.podeTocar(novo)
            }
        case .failed:
            falhouVideo()
        default:
            break
        }
    }

    /// Nos primeiros 4 s do título, do começo; senão no ponto de todos (1 s a mais, para abrir).
    private func pontoInicial() -> Double {
        if let pontoFixo { return pontoFixo }
        guard let item else { return 0 }
        let p = (canal.agora() - item.a) / 1000
        return p < 4 ? 0 : min(p + 1, max(0, duracao - 1))
    }

    private func podeTocar(_ novo: AVPlayerItem) {
        guard !encerrado, player.currentItem === novo else { return }
        abrindo = false
        pontoFixo = nil
        ultimaAmostra = nil
        cortinaAberta = true
        // Daqui em diante quem segura a tela acesa é o vídeo.
        UIApplication.shared.isIdleTimerDisabled = false
        let fundo = UIApplication.shared.applicationState == .background && !player.isExternalPlaybackActive
        if fundo || interrompido {
            // Abriu com o app fora da tela (ou numa ligação): espera a pessoa.
            carregando = false
            pausado = true
            vivo = false
            tocavaAntes = tocavaAntes || interrompido
        } else {
            player.play()
        }
        avisar()
        atualizarAgora()
    }

    private func falhouVideo() {
        guard !encerrado, fase == .filme, !acabou else { return }
        naoAbriu(OTAStrings.videoFailed)
    }

    /// Solta o vídeo atual e a conversão dele no servidor.
    private func soltarFonte() {
        abrirTask?.cancel()
        legendaTask?.cancel()
        faixasTask?.cancel()
        daFonte.removeAll()
        grupoAudio = nil
        falas = []
        alvoBusca = nil
        vezBusca += 1
        abrindo = true
        if player.currentItem != nil {
            player.pause()
            player.replaceCurrentItem(with: nil)
            pararConversao()
        }
        if timeline.cueText != nil { timeline.cueText = nil }
    }

    private func pararConversao() {
        guard metodo == .transcode, !playSessionId.isEmpty else { return }
        let id = playSessionId
        let client = self.client
        playSessionId = ""
        Task { await client.stopTranscoding(playSessionId: id) }
    }

    private func terminou() {
        guard !encerrado, fase == .filme, let item, !acabou else { return }
        acabou = true
        marcarVisto(item, assistido)
        seguir()
    }

    /// Só quem viu mais da metade e ficou até o fim.
    private func marcarVisto(_ x: CanalItem, _ visto: Double) {
        guard visto >= x.dur * 0.5 else { return }
        let client = self.client
        let library = self.library
        Task {
            do {
                _ = try await client.setPlayed(true, itemId: x.itemId)
                library.invalidate()
            } catch {
                // Fica sem a marca.
            }
        }
    }

    // MARK: Intervalo

    private func intervalo(_ p: CanalItem?) {
        vez += 1
        soltarFonte()
        guard let p else {
            toasts.show("O canal volta daqui a pouco.")
            canal.fechar()
            return
        }
        cortinaTask?.cancel()
        fase = .intervalo
        proximo = p
        faixasAbertas = false
        carregando = false
        pausado = false
        avisar()
        atualizarAgora()
        // No vermelho não há vídeo segurando a tela acesa.
        UIApplication.shared.isIdleTimerDisabled = true
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    // MARK: A cada segundo

    private func tique() {
        guard !encerrado else { return }
        segundos += 1
        if segundos % 15 == 0 { avisar() }
        if fase == .intervalo {
            guard let p = proximo else { return }
            if p.a <= canal.agora() {
                seguir()
                return
            }
            // Mudaram o próximo título.
            let s = canal.situacao()
            if s.no == nil, let novo = s.prox, novo.s != p.s { intervalo(novo) }
            return
        }
        guard !abrindo, item != nil else {
            // Não abriu até o título acabar: segue o canal.
            if let item, canal.agora() >= item.b { acabou = true; seguir() }
            return
        }
        if tocandoDeFato {
            let at = atraso
            if vivo && at > 25 {
                vivo = false // a internet segurou: mostra quanto ficou para trás
            } else if !vivo && at < 4 {
                vivo = true
            }
            // O que já está baixado dá para alcançar num salto só; o resto vai no ritmo.
            let alvo = posicao + at + 0.1
            if vivo && at > 0.8 && ajustes < 4 && baixado(ate: alvo + 1) {
                ajustes += 1
                buscar(alvo, folga: 0.1)
                velocidade(1)
            } else if at < -4 {
                // Ninguém passa na frente.
                buscar(max(0, posicao + at), folga: 0.1)
            } else {
                velocidade(vivo ? CanalConta.ritmo(at, atual: player.rate) : 1)
            }
        }
        medirAtras()
        atualizarAgora()
    }

    private func medirAtras() {
        let at = atraso
        let novo = !vivo && at >= 3 ? Int(at.rounded()) : 0
        if novo != atras { atras = novo }
    }

    /// Quatro vezes por segundo: barra, legenda e o tanto que se viu.
    private func tiqueCurto() {
        guard !encerrado, fase == .filme, !abrindo else { return }
        let p = posicao
        if abs(timeline.current - p) > 0.04 { timeline.current = p }
        let d = duracao
        if abs(timeline.duration - d) > 0.01 { timeline.duration = d }
        if let tamanho = player.currentItem?.presentationSize, tamanho.width > 0, tamanho.height > 0,
           tamanho != timeline.videoSize {
            timeline.videoSize = tamanho
        }
        if tocandoDeFato {
            if let antes = ultimaAmostra {
                let passo = p - antes
                if passo > 0 && passo <= 2 { assistido += passo }
            }
            ultimaAmostra = p
        } else {
            ultimaAmostra = nil
        }
        pintarFala()
    }

    private func velocidade(_ r: Float) {
        guard player.timeControlStatus == .playing, abs(player.rate - r) > 0.001 else { return }
        player.rate = r
    }

    private func baixado(ate t: Double) -> Bool {
        guard let faixas = player.currentItem?.loadedTimeRanges else { return false }
        let p = posicao
        for v in faixas {
            let r = v.timeRangeValue
            if r.start.seconds <= p + 0.1 && CMTimeRangeGetEnd(r).seconds >= t { return true }
        }
        return false
    }

    private func buscar(_ t: Double, folga: Double) {
        vezBusca += 1
        let minha = vezBusca
        alvoBusca = max(0, t)
        ultimaAmostra = nil
        let tempo = CMTime(seconds: max(0, t), preferredTimescale: 600)
        let f = CMTime(seconds: folga, preferredTimescale: 600)
        Task { [weak self] in
            guard let self else { return }
            _ = await self.player.seek(to: tempo, toleranceBefore: f, toleranceAfter: f)
            if self.vezBusca == minha { self.alvoBusca = nil }
        }
    }

    // MARK: Onde estou (`POST /api/canal/vendo`)

    private func corpo(pausadoAgora: Bool? = nil) -> [String: Any] {
        guard fase == .filme, let item else { return ["intervalo": true] }
        // Abrindo: ainda sem relógio do vídeo, vale o ponto do canal.
        let p = abrindo ? max(0, (canal.agora() - item.a) / 1000) : posicao
        return ["item": item.itemId,
                "pos": Int(p.rounded()),
                "pausado": pausadoAgora ?? (pausado && !abrindo)]
    }

    private func avisar() {
        guard !isDemo, !encerrado else { return }
        let c = corpo()
        let canal = self.canal
        Task { await canal.pulso(c) }
    }

    // MARK: Pausar, continuar e voltar ao vivo

    func alternar() {
        guard !isDemo, fase == .filme, !abrindo else { return }
        if player.timeControlStatus == .paused { continuar() } else { player.pause() }
        acordar()
    }

    private func continuar() {
        interrompido = false
        tocavaAntes = false
        try? AVAudioSession.sharedInstance().setActive(true)
        player.play()
    }

    func voltarAoVivo() {
        guard !isDemo, fase == .filme, let item else { return }
        let s = canal.situacao()
        guard let no = s.no, no.s == item.s else {
            // O canal já está em outro título.
            acabou = true
            seguir()
            return
        }
        guard !abrindo else { return }
        vivo = true
        atras = 0
        ajustes = 0
        buscar(min((canal.agora() - item.a) / 1000 + 0.6, max(0, duracao - 1)), folga: 0.1)
        continuar()
        acordar()
    }

    private func mudouEstado(_ status: AVPlayer.TimeControlStatus) {
        guard !encerrado, fase == .filme else { return }
        let antes = ultimoEstado
        ultimoEstado = status
        switch status {
        case .playing:
            carregando = false
            pausado = false
            cortinaAberta = true
            if !abrindo && atraso < 4 { vivo = true }
            medirAtras()
            if antes != .playing { acordar() }
        case .waitingToPlayAtSpecifiedRate:
            if player.currentItem != nil { carregando = true }
            pausado = false
        case .paused:
            guard !abrindo, let antes, antes != .paused else { return }
            // O fim do título também para o player.
            if duracao > 0 && posicao >= duracao - 0.5 { return }
            // Pausou (o dedo ou o próprio iPhone): o canal segue sem você.
            carregando = false
            pausado = true
            vivo = false
            medirAtras()
            avisar()
            acordar()
        @unknown default:
            break
        }
        atualizarAgora()
    }

    // MARK: Segundo plano e ligação

    private func observar() {
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.mudouEstado(status) }
            .store(in: &cancellables)
        let centro = NotificationCenter.default
        centro.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.foiParaOFundo() }
            .store(in: &cancellables)
        centro.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in self?.voltouParaATela() }
            .store(in: &cancellables)
        centro.publisher(for: UIApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.canal.avisarSaida() }
            .store(in: &cancellables)
        centro.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] aviso in self?.interrupcao(aviso) }
            .store(in: &cancellables)
    }

    /// Como no player: sem AirPlay, o filme pausa ao sair do app e o canal segue sem você.
    private func foiParaOFundo() {
        guard !encerrado, !player.isExternalPlaybackActive else { return }
        if fase == .filme && !abrindo { player.pause() }
        // O aviso termina já em segundo plano.
        let c = corpo(pausadoAgora: true)
        let canal = self.canal
        let tarefa = UIApplication.shared.beginBackgroundTask(withName: "OTACine.CanalVendo", expirationHandler: nil)
        Task {
            await canal.pulso(c)
            if tarefa != .invalid { UIApplication.shared.endBackgroundTask(tarefa) }
        }
    }

    private func voltouParaATela() {
        guard !encerrado else { return }
        // Acerta o relógio, quem está vendo e a grade (se mudou).
        avisar()
        medirAtras()
        acordar()
    }

    private func interrupcao(_ aviso: Notification) {
        guard !encerrado,
              let bruto = aviso.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let tipo = AVAudioSession.InterruptionType(rawValue: bruto) else { return }
        switch tipo {
        case .began:
            interrompido = true
            tocavaAntes = fase == .intervalo || abrindo || !pausado
            // O iOS já pausa; aqui só garante.
            if fase == .filme && !abrindo { player.pause() }
        case .ended:
            interrompido = false
            let opcoes = AVAudioSession.InterruptionOptions(
                rawValue: aviso.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            let volta = tocavaAntes && opcoes.contains(.shouldResume)
            tocavaAntes = false
            // Continua de onde parou; "Voltar ao vivo" leva ao ponto de todos.
            if volta, fase == .filme, !abrindo, UIApplication.shared.applicationState != .background {
                continuar()
            }
        @unknown default:
            break
        }
    }

    // MARK: Áudio e legendas

    func alternarFaixas() {
        faixasAbertas.toggle()
        acordar()
    }

    func fecharFaixas() {
        guard faixasAbertas else { return }
        faixasAbertas = false
        acordar()
    }

    func escolherAudio(_ indice: Int) {
        fecharFaixas()
        guard !isDemo, let base, !abrindo, indice != selection.audio else { return }
        selection = tracks?.setAudio(indice, for: base) ?? selection.changingAudio(to: indice, in: base.firstMediaSource)
        if metodo == .directPlay, let grupoAudio, let atual = player.currentItem,
           ligarAudio(indice, em: grupoAudio, atual) {
            aplicarLegenda()
            return
        }
        // Outra fonte: ao vivo volta no ponto de todos; para trás, no mesmo lugar.
        pontoFixo = vivo ? nil : posicao
        recarregar()
    }

    private func recarregar() {
        let ponto = pontoFixo
        soltarFonte()
        pontoFixo = ponto
        carregar()
    }

    func escolherLegenda(_ indice: Int) {
        fecharFaixas()
        guard !isDemo, let base else { return }
        selection = tracks?.setSubtitle(indice, for: base) ?? TrackSelection(audio: selection.audio, sub: indice)
        aplicarLegenda()
    }

    private func escolherFaixas(_ novo: AVPlayerItem) {
        let asset = novo.asset
        faixasTask?.cancel()
        faixasTask = Task { [weak self] in
            let audio = try? await asset.loadMediaSelectionGroup(for: .audible)
            let texto = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard let self, !Task.isCancelled, !self.encerrado, self.player.currentItem === novo else { return }
            // As legendas embutidas ficam desligadas: as nossas (WebVTT) são desenhadas por cima.
            if let texto, texto.allowsEmptySelection { novo.select(nil, in: texto) }
            self.grupoAudio = audio
            if self.metodo == .directPlay, let audio, let indice = self.selection.audio {
                self.ligarAudio(indice, em: audio, novo)
            }
        }
    }

    /// Liga a opção audível do arquivo na mesma ordem das faixas do Jellyfin.
    @discardableResult
    private func ligarAudio(_ indice: Int, em grupo: AVMediaSelectionGroup, _ atual: AVPlayerItem) -> Bool {
        let audios = faixasDeAudio
        let opcoes = grupo.options
        guard !audios.isEmpty, opcoes.count == audios.count,
              let i = audios.firstIndex(where: { $0.index == indice }) else { return false }
        let codec = (audios[i].codec ?? "").lowercased()
        guard ["aac", "mp3", "ac3", "eac3"].contains(where: { codec.contains($0) }) else { return false }
        if atual.currentMediaSelection.selectedMediaOption(in: grupo) != opcoes[i] {
            atual.select(opcoes[i], in: grupo)
        }
        return true
    }

    private func aplicarLegenda() {
        legendaTask?.cancel()
        falas = []
        let indice = selection.sub
        guard let base, let source = base.firstMediaSource, indice >= 0,
              legendas.contains(where: { $0.index == indice }) else {
            pintarFala()
            return
        }
        if let prontas = falasBaixadas[indice] {
            falas = prontas
            pintarFala()
            return
        }
        pintarFala()
        guard let url = client.subtitleURL(itemId: base.id, mediaSourceId: source.id, streamIndex: indice) else { return }
        let autorizacao = client.authorizationHeader
        let minha = vez
        legendaTask = Task { [weak self] in
            var pedido = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            pedido.setValue(autorizacao, forHTTPHeaderField: "Authorization")
            guard let r = try? await URLSession.shared.data(for: pedido) else { return }
            if let http = r.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return }
            let texto = String(decoding: r.0, as: UTF8.self)
            let lidas = await Task.detached(priority: .userInitiated) { PlayerVTT.parse(texto) }.value
            guard let self, !Task.isCancelled, !self.encerrado, self.vez == minha else { return }
            self.falasBaixadas[indice] = lidas
            if self.selection.sub == indice { self.falas = lidas }
            self.pintarFala()
        }
    }

    private func pintarFala() {
        let t = posicao
        var linhas: [String] = []
        for f in falas {
            if f.start > t { break }
            if t < f.end { linhas.append(f.text) }
        }
        let texto: String? = linhas.isEmpty ? nil : linhas.joined(separator: "\n")
        if timeline.cueText != texto { timeline.cueText = texto }
    }

    // MARK: Controles na tela

    /// Mostra os controles e recomeça os 2,8 s.
    func acordar() {
        if !controles { controles = true }
        ocioTask?.cancel()
        guard !isDemo else { return }
        ocioTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if Task.isCancelled { return }
            guard let self, !self.faixasAbertas, !self.pausado, !self.carregando,
                  !UIAccessibility.isVoiceOverRunning else { return }
            self.controles = false
        }
    }

    func toque() {
        guard fase == .filme else { return }
        if faixasAbertas {
            fecharFaixas()
        } else if controles && !isDemo && !pausado {
            ocioTask?.cancel()
            controles = false
        } else {
            acordar()
        }
    }

    /// Toque duplo: no canal não há como pular.
    func toqueDuplo() {
        guard fase == .filme, !isDemo else { return }
        toasts.show("No canal não dá para pular.", duration: 1800)
    }

    // MARK: Tela bloqueada e fones

    private func comandosRemotos() {
        let c = MPRemoteCommandCenter.shared()
        ligar(c.playCommand) { m in
            if m.player.timeControlStatus == .paused { m.alternar() }
        }
        ligar(c.pauseCommand) { m in
            if m.player.timeControlStatus != .paused { m.alternar() }
        }
        ligar(c.togglePlayPauseCommand) { m in m.alternar() }
        // Sem pular.
        c.skipBackwardCommand.isEnabled = false
        c.skipForwardCommand.isEnabled = false
        c.changePlaybackPositionCommand.isEnabled = false
        c.nextTrackCommand.isEnabled = false
        c.previousTrackCommand.isEnabled = false
    }

    private func ligar(_ comando: MPRemoteCommand, _ acao: @escaping @MainActor (CanalAoVivoModel) -> Void) {
        comando.isEnabled = true
        let alvo = comando.addTarget { [weak self] _ in
            let ok: Bool = MainActor.assumeIsolated {
                guard let m = self, !m.encerrado, m.fase == .filme else { return false }
                acao(m)
                return true
            }
            return ok ? .success : .commandFailed
        }
        alvosRemotos.append((comando, alvo))
    }

    private func atualizarAgora() {
        guard !isDemo, !encerrado else { return }
        let x = fase == .filme ? item : proximo
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: x?.nome ?? "Canal OTA",
            MPMediaItemPropertyArtist: "Canal OTA",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: fase == .filme && !pausado ? 1.0 : 0.0,
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Fechar

    /// Para tudo (idempotente). Quem fecha a tela é o `CanalStore.fechar`.
    func encerrar() {
        guard !encerrado else { return }
        soltarFonte()
        encerrado = true
        vez += 1
        let tarefas: [Task<Void, Never>?] = [abrirTask, tiqueTask, ocioTask, legendaTask, faixasTask, cortinaTask]
        for t in tarefas { t?.cancel() }
        cancellables.removeAll()
        guard !isDemo else { return }
        for (comando, alvo) in alvosRemotos { comando.removeTarget(alvo) }
        alvosRemotos.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        UIApplication.shared.isIdleTimerDisabled = false
        // Outro player abriu por cima: a sessão de áudio é dele.
        if comecou && !canal.outroPlayerAberto {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    // MARK: Capturas

    /// Parado: a imagem do título no lugar do vídeo, controles à vista.
    func demo(base m: BaseItem?) {
        let s = canal.situacao()
        abrindo = false
        carregando = false
        cortinaAberta = true
        controles = true
        if let no = s.no {
            fase = .filme
            item = no
            base = m?.id == no.itemId ? m : library.movie(id: no.itemId)
            timeline.duration = no.dur
            timeline.current = (canal.agora() - no.a) / 1000
            quadroDemo = canal.imagem(no.fundo, 1280)
        } else {
            fase = .intervalo
            proximo = s.prox
        }
    }
}
