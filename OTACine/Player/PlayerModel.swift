import SwiftUI
import AVFoundation
import AVKit
import Combine
import UIKit
import MediaPlayer
import CoreImage

// Motor do player (player.md §1, §9, §10, §12–§16).
// Um AVPlayer desenhado num AVPlayerLayer próprio (PlayerVideoSurface), sem AVPlayerViewController.

/// Uma deixa de legenda WebVTT (segundos).
struct PlayerCue: Sendable, Equatable {
    let start: Double
    let end: Double
    let text: String
}

/// Estado que muda várias vezes por segundo (tempo, buffer, legenda). Fica separado do
/// PlayerModel para que só a barra de baixo e a legenda redesenhem a cada tique.
@MainActor
final class PlayerTimeline: ObservableObject {
    /// Posição mostrada (segundos).
    @Published var current: Double = 0
    /// `video.duration`, senão RunTimeTicks/1e7.
    @Published var duration: Double = 0
    /// Fim do último trecho carregado (segundos).
    @Published var buffered: Double = 0
    /// Fração 0…1 enquanto o dedo arrasta a barra (nil = sem arrastar).
    @Published var scrubFraction: Double?
    /// Texto da(s) deixa(s) ativa(s); nil = nada na tela.
    @Published var cueText: String?
    /// Tamanho natural do vídeo (para posicionar a legenda dentro dele).
    @Published var videoSize: CGSize = .zero
    /// Começo da primeira deixa na tela (o `t` da fala guardada no Caderno, recursos.md §6).
    var cueStart: Double = 0
    /// Cada incremento pisca a legenda em vermelho ("Fala guardada").
    @Published var falaGuardadaTick = 0
}

@MainActor
final class PlayerModel: ObservableObject {
    let request: PlaybackRequest
    let player: AVPlayer
    let timeline: PlayerTimeline

    // MARK: Estado da interface

    /// `is-loading`: o botão play some e o spinner aparece.
    @Published private(set) var isLoading = true
    /// `is-paused`: mostra o triângulo (e "Continuar").
    @Published private(set) var isPaused = false
    /// `is-open`: a cortina preta abriu.
    @Published private(set) var curtainOpen = false
    /// Contrário de `is-idle`.
    @Published private(set) var controlsVisible = true
    /// Menu "Áudio e legendas" aberto.
    @Published private(set) var tracksOpen = false
    /// Faixas atuais (P.audio / P.sub).
    @Published private(set) var selection: TrackSelection
    /// Cada incremento dispara o aviso lateral do toque duplo.
    @Published private(set) var skipLeftTick = 0
    @Published private(set) var skipRightTick = 0
    /// Rótulo de cada aviso lateral: o total da sequência de toques ("10 s", "20 s"…).
    @Published private(set) var skipLeftShown = 10
    @Published private(set) var skipRightShown = 10
    /// Cartão "Próximo" na tela (player.md P1).
    @Published private(set) var nextVisible = false
    /// Passando para o próximo filme (a cortina volta enquanto isso).
    @Published private(set) var advancing = false
    /// `P.next`: o filme seguinte da saga (do pedido) ou, num episódio, o episódio seguinte da
    /// série (passa de temporada), que chega depois de abrir (spec/telas.md T11).
    @Published private(set) var nextItem: BaseItem?
    /// `P.lastEp`: este é o último episódio disponível da série (o "E aí?" pergunta da série).
    private(set) var isLastEpisode = false
    /// Imagem em imagem ativa (ou começando).
    @Published private(set) var pipActive = false
    /// Ligado à Sessão a dois (recursos.md §2.5.4): play/pausa/pulos viram pedidos ao SyncPlay.
    @Published private(set) var emSessao = false

    // MARK: Recursos da casa dentro do player (recursos.md §6 e §7)

    /// "Só quando eu pedir" ligado neste filme: a legenda pt-BR fica escondida.
    @Published private(set) var modoIngles = false
    /// Dedo parado no vídeo (≥ 0,4 s): a legenda aparece enquanto segura.
    @Published private(set) var segurandoLegenda = false
    /// Montando o cartão de "Guardar a cena".
    @Published private(set) var guardandoCena = false
    /// Folha "Elenco" aberta (recursos.md §7.1).
    @Published var elencoAberto = false
    /// Folhas do botão "Esta cena" (recursos.md §14 e §15).
    @Published var folhaCena: FolhaCena?
    /// Bolão (recursos.md §15): a cada tique com o filme andando (posição, duração) e quando ele
    /// volta a tocar.
    var aoTique: ((Double, Double) -> Void)?
    var aoTocar: (() -> Void)?
    /// Modo cama: o timer de "Dormir" (a lua observa direto).
    let sono: SonoTimer
    /// Falas da legenda pt-BR do arquivo, mesmo com ela escondida (Modo inglês, cartão da
    /// cena e Modo cama).
    private var falasPt: [PlayerCue] = []
    private var falasPtTask: Task<Void, Never>?
    /// Índice da legenda pt-BR sendo baixada por `falasPtTask`.
    private var falasPtPedido: Int?
    /// "O que ele disse?" em andamento.
    private var revelacao: InglesRevelacao?
    /// Quando o dedo soltou depois de segurar (o toque que vem junto não conta).
    private var ultimoSegurar: TimeInterval = 0
    /// Saída de quadros do item atual (ligada só no primeiro "Guardar a cena").
    private var saidaQuadros: AVPlayerItemVideoOutput?

    // MARK: Dependências (chegam em start)

    private var client: JellyfinClient?
    private var toasts: ToastCenter?
    private var trackStore: TrackSelectionStore?
    private var onFinished: (() -> Void)?
    private var onAdvance: ((_ previousId: String, _ nextId: String, _ shouldClose: @escaping () -> Bool) -> Void)?

    // MARK: Sessão de reprodução

    private var playSessionId: String
    private(set) var playMethod: PlayMethod = .directPlay
    /// `P.startAt` (corrigido: depois de trocar o áudio vira a posição da troca).
    private var reportStartAt: Double
    /// `resumeAt`: ponto salvo no servidor ao abrir (0 se assistido). Sobrevive à troca de
    /// áudio e ao AirPlay (não é zerado em load/chooseAudio).
    private let resumeAt: Double
    /// `watched`: segundos realmente tocados nesta sessão (só tocando, sem seek, deltas em (0, 2]).
    private var watched: Double = 0
    /// Última posição amostrada para somar `watched` (nil = recomeça a amostra).
    private var lastWatchSample: Double?
    /// Pausado por ter ido para o fundo: o Progress já foi mandado, não repete no evento de pausa.
    private var suppressPauseReport = false
    /// Onde a fonte atual deve começar (o seek do readyToPlay).
    private var pendingStart: Double
    private var started = false
    private var closing = false
    private var tornDown = false
    /// Entre carregar a fonte e o seek inicial terminar: conta como "tocando" (o web chama play() na hora).
    private var awaitingAutoplay = true
    private var handledReady = false
    private var loadIsAudioSwitch = false
    private var errorShownForLoad = false
    private var lastStatus: AVPlayer.TimeControlStatus?
    private var seekTarget: Double?
    private var seekToken = 0
    private var lastTapTime: TimeInterval = 0
    private var lastTapSide = 0
    /// Sequência de toques duplos (`chain`, `chainSide`, `chainAt`): 700 ms entre pulos.
    private var chain = 0
    private var chainSide = 0
    private var chainAt: TimeInterval = 0
    private var chainResetTask: Task<Void, Never>?
    /// `P.nextArmed`: o cartão "Próximo" pode aparecer (desarma ao aparecer).
    private var nextArmed = true
    /// Pediram para fechar no meio do avanço (`P.closeAfter`).
    private var closeAfterAdvance = false
    /// Buscando os episódios da série para achar o próximo (T11).
    private var proximoEpisodioTask: Task<Void, Never>?
    private var announceTask: Task<Void, Never>?
    private var cues: [PlayerCue] = []
    private var subtitleCache: [Int: [PlayerCue]] = [:]
    private var audibleGroup: AVMediaSelectionGroup?

    private var cancellables = Set<AnyCancellable>()
    private var itemCancellables = Set<AnyCancellable>()
    private var tickTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var curtainTask: Task<Void, Never>?
    private var tapTask: Task<Void, Never>?
    private var subtitleTask: Task<Void, Never>?
    private var mediaSelectionTask: Task<Void, Never>?

    private weak var playerLayer: AVPlayerLayer?

    // MARK: Sessão a dois (recursos.md §2.5.4)

    private weak var sessao: SessaoStore?
    /// Esperando 3 s com o player travado antes de mandar `Buffering`.
    private var bufferTask: Task<Void, Never>?
    /// `Buffering` mandado: ao voltar a tocar vai `Ready {IsPlaying: true}`.
    private var bufferReported = false
    /// Sessão a dois: tocar quando o seek do `Unpause` terminar (um `Pause`/`Seek` no meio cancela).
    private var sessaoTocarAoChegar = false
    /// Sessão a dois: até este instante (Date, s) uma espera não é travada: é o nosso próprio pulo da correção fina.
    private var sessaoSemTravadaAte: TimeInterval = 0
    /// Último pulo pedido ao SyncPlay (os toques duplos seguidos somam a partir dele).
    private var requestedSeek: (target: Double, at: TimeInterval)?

    // MARK: Imagem em imagem e Now Playing

    private var pipController: AVPictureInPictureController?
    private var pipDelegate: PlayerPiPDelegate?
    /// Entre pedir o PiP e ele começar (ir para o fundo nesse meio não pausa).
    private var pipStarting = false
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?
    private var lastNowPlayingUpdate: TimeInterval = 0

    // MARK: Modo demo (capturas do simulador, tools/screenshots/CONTRACT.md §3.6)

    /// Ligado só com -OTADemoServer num build Debug. O mock serve um clipe de 60 s para todo
    /// filme, então o player real não pula para `startAt`: a interface mostra `demoTime`
    /// sobre a duração do item (RunTimeTicks), fica pausada e com os controles à vista.
    private let isDemo = DemoMode.isActive
    /// Tempo mostrado no modo demo (OTADemoPlayerTime, senão o ponto salvo).
    private let demoTime: Double
    private var demoReadySent = false
    private var demoFallbackTask: Task<Void, Never>?

    init(request: PlaybackRequest) {
        self.request = request
        self.player = AVPlayer()
        self.timeline = PlayerTimeline()
        self.sono = SonoTimer()
        self.resumeAt = request.resumeAt
        self.selection = request.selection
        self.playSessionId = request.playSessionId
        self.reportStartAt = max(0, request.startAt)
        self.pendingStart = max(0, request.startAt)
        self.demoTime = max(0, request.startAt)
        timeline.current = max(0, request.startAt)
        timeline.duration = request.item.runtimeSec
        if isDemo {
            // Não pula o clipe de teste; a posição mostrada é `demoTime`.
            pendingStart = 0
        }
        nextItem = request.next
    }

    // MARK: Atalhos

    var item: BaseItem { request.item }
    var source: MediaSource { request.mediaSource }
    var audioStreams: [MediaStream] { source.audioStreams }
    var subtitleStreams: [MediaStream] { source.subtitleStreams }
    /// `#pTracksBtn` some com ≤1 áudio e nenhuma legenda de texto.
    var showsTracksButton: Bool { audioStreams.count > 1 || !subtitleStreams.isEmpty }

    private var playerSeconds: Double {
        let t = player.currentTime().seconds
        return t.isFinite ? max(0, t) : 0
    }

    /// Posição que a interface considera atual.
    private var logicalPosition: Double {
        if isDemo { return demoTime }
        if let seekTarget { return seekTarget }
        if awaitingAutoplay { return pendingStart }
        return playerSeconds
    }

    /// `video.paused` do web.
    private var isEffectivelyPaused: Bool {
        if awaitingAutoplay { return false }
        return player.timeControlStatus == .paused
    }

    // MARK: Abrir (play() do web, a partir do passo 5)

    func start(client: JellyfinClient, toasts: ToastCenter, tracks: TrackSelectionStore,
               onFinished: @escaping () -> Void,
               onAdvance: ((_ previousId: String, _ nextId: String, _ shouldClose: @escaping () -> Bool) -> Void)? = nil,
               sessao: SessaoStore? = nil) {
        guard !started, !tornDown else { return }
        started = true
        self.client = client
        self.toasts = toasts
        self.trackStore = tracks
        self.onFinished = onFinished
        self.onAdvance = onAdvance
        // Sessão a dois: liga antes de carregar (o filme abre pausado e espera o SyncPlay).
        if request.isSessao, let sessao, sessao.registrar(self) {
            self.sessao = sessao
            emSessao = true
        }

        try? AVAudioSession.sharedInstance().setActive(true)
        player.appliesMediaSelectionCriteriaAutomatically = false
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true

        observePlayer()
        observeApp()

        if isDemo {
            // Sem cortina, menu de faixas já aberto em player-tracks:, e pausado em até ~4 s
            // mesmo se o vídeo não carregar.
            curtainOpen = true
            tracksOpen = DemoMode.config?.opensTracks ?? false
            demoFallbackTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if Task.isCancelled { return }
                guard let self, self.isLoading else { return }
                DemoMode.log("OTADemo error stream not ready after 4 s; showing the paused state")
                self.showDemoPaused()
            }
        }

        // A cortina nunca fica fechada mais que 3,5 s.
        curtainTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if Task.isCancelled { return }
            self?.openCurtain()
        }

        if isDemo, CasaPlayerDemo.ligado, let pt = indicePt {
            // Capturas dos recursos do player: falas pt-BR de mentira em volta de `demoTime`.
            subtitleCache[pt] = CasaPlayerDemo.falas(perto: demoTime)
        }

        // Episódio: o próximo é o seguinte da lista da série (T11), buscado sem atrasar o vídeo.
        if item.isEpisode, nextItem == nil, let sid = OTAText.nonEmpty(item.seriesId) {
            carregarProximoEpisodio(client: client, seriesId: sid)
        }

        load(at: pendingStart, isAudioSwitch: false)
        sendReport(.playing)
        startProgressLoop()
        startTickLoop()
        setupNowPlaying()
        wake()
    }

    // MARK: Fonte (loadSource)

    private func load(at position: Double, isAudioSwitch: Bool) {
        itemCancellables.removeAll()
        mediaSelectionTask?.cancel()
        audibleGroup = nil
        handledReady = false
        awaitingAutoplay = true
        pendingStart = max(0, position)
        loadIsAudioSwitch = isAudioSwitch
        errorShownForLoad = false
        seekTarget = nil
        isLoading = true
        revelacao = nil
        segurandoLegenda = false
        saidaQuadros = nil
        player.pause()
        timeline.buffered = 0
        timeline.current = pendingStart

        guard let client,
              let stream = client.stream(for: item, source: source, audioIndex: selection.audio,
                                         playSessionId: playSessionId) else {
            player.replaceCurrentItem(with: nil)
            fail()
            return
        }
        playMethod = stream.playMethod

        let asset = AVURLAsset(url: stream.url)
        let newItem = AVPlayerItem(asset: asset)

        newItem.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak newItem] status in
                guard let self, let newItem else { return }
                self.handleItemStatus(status, item: newItem)
            }
            .store(in: &itemCancellables)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: newItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                // Modo demo: o clipe de teste acaba antes do filme; não fecha nem marca assistido.
                if self.isDemo { return }
                // `ended` → closePlayer()
                self.close()
            }
            .store(in: &itemCancellables)

        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: newItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.fail()
            }
            .store(in: &itemCancellables)

        player.replaceCurrentItem(with: newItem)
        applySubtitles()
    }

    private func handleItemStatus(_ status: AVPlayerItem.Status, item: AVPlayerItem) {
        guard !tornDown, player.currentItem === item else { return }
        switch status {
        case .readyToPlay:
            guard !handledReady else { return }
            handledReady = true
            configureMediaSelection(for: item)
            let target = pendingStart
            if target > 0.5 {
                // Retoma em startAt (o `loadedmetadata → currentTime = startAt` do web).
                let time = CMTime(seconds: target, preferredTimescale: 600)
                // Na sessão o ponto precisa ser exato (o servidor aceita só 0,5 s de diferença).
                let tolerance = CMTime(seconds: emSessao ? 0.05 : 0.5, preferredTimescale: 600)
                Task { [weak self] in
                    guard let self else { return }
                    _ = await self.player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance)
                    self.finishInitialLoad(item: item, seekedTo: target)
                }
            } else {
                finishInitialLoad(item: item, seekedTo: target)
            }
        case .failed:
            fail()
        default:
            break
        }
    }

    /// `canplay`: abre a cortina e começa a tocar.
    private func finishInitialLoad(item: AVPlayerItem, seekedTo target: Double) {
        guard !tornDown, !closing, player.currentItem === item else { return }
        if isDemo {
            showDemoPaused()
            return
        }
        let wanted = pendingStart
        awaitingAutoplay = false
        openCurtain()
        if sessaoAtiva != nil {
            // Sessão a dois: fica pausado no ponto e avisa que pode tocar (`Ready`); quem dá
            // o play é o `Unpause` do servidor, nos dois aparelhos ao mesmo tempo.
            player.pause()
            isLoading = false
            isPaused = true
            wake()
            if abs(wanted - target) > 0.5 {
                seek(to: wanted, tolerance: 0.05) { [weak self] in
                    guard let self, let s = self.sessaoAtiva else { return }
                    s.playerCarregou(self, posicao: self.playerSeconds)
                }
            } else {
                sessaoAtiva?.playerCarregou(self, posicao: playerSeconds)
            }
            return
        }
        if UIApplication.shared.applicationState == .background && !player.isExternalPlaybackActive {
            // Terminou de carregar com o app no fundo: fica pausado, como o Safari.
            isLoading = false
            isPaused = true
        } else {
            player.play()
        }
        if abs(wanted - target) > 0.5 {
            // O usuário pulou enquanto carregava.
            seek(to: wanted)
        }
    }

    /// Erro do `<video>`: toast, tira o spinner (a cortina abre nos 3,5 s).
    private func fail() {
        guard !tornDown, !closing else { return }
        if isDemo {
            // Sem toast no modo demo: registra e mostra o estado pausado.
            let reason = player.currentItem?.error?.localizedDescription ?? "unknown"
            DemoMode.log("OTADemo error video failed to load (" + reason + ")")
            showDemoPaused()
            return
        }
        isLoading = false
        isPaused = true
        awaitingAutoplay = false
        guard !errorShownForLoad else { return }
        errorShownForLoad = true
        // No iPhone o web mostra sempre o toast do caminho nativo, também depois de trocar o
        // áudio ("Não consegui carregar o tocador…" é só do HLS.js fora do iOS).
        toasts?.show(OTAStrings.videoFailed)
    }

    private func openCurtain() {
        if !curtainOpen { curtainOpen = true }
    }

    /// Modo demo: pausado em `demoTime`, sem spinner, controles à vista; avisa o diretor uma vez.
    private func showDemoPaused() {
        guard isDemo, !tornDown else { return }
        demoFallbackTask?.cancel()
        awaitingAutoplay = false
        player.pause()
        openCurtain()
        isLoading = false
        isPaused = true
        controlsVisible = true
        timeline.current = demoTime
        refreshCue()
        if let scrub = DemoMode.config?.scrubTime, timeline.duration > 0 {
            // OTADemoScrub: o dedo parado na barra nesse ponto (bolinha maior, balão e tempo ao vivo).
            timeline.scrubFraction = min(1, max(0, scrub / timeline.duration))
        }
        if DemoMode.config?.opensNext == true, nextItem != nil {
            // player-next: o cartão "Próximo" já aberto (mesmo pausado).
            nextArmed = false
            nextVisible = true
        }
        guard !demoReadySent else { return }
        demoReadySent = true
        aplicarDemoCasa()
        Task { @MainActor in
            // Um respiro para o layout dos controles (e do menu de faixas) assentar.
            try? await Task.sleep(nanoseconds: 300_000_000)
            DemoDirector.shared?.playerReady()
        }
    }

    // MARK: Observadores

    private func observePlayer() {
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.handleTimeControl(status)
            }
            .store(in: &cancellables)
    }

    /// Eventos `playing` / `waiting` / `pause` do `<video>`.
    private func handleTimeControl(_ status: AVPlayer.TimeControlStatus) {
        guard !tornDown else { return }
        let previous = lastStatus
        lastStatus = status
        switch status {
        case .playing:
            isLoading = false
            isPaused = false
            openCurtain()
            if !closing { wake() }
            updateNowPlaying(force: true)
            sessaoVoltouATocar()
            if !closing { aoTocar?() }
        case .waitingToPlayAtSpecifiedRate:
            if player.currentItem != nil { isLoading = true }
            isPaused = false
            sessaoTalvezTravou()
        case .paused:
            bufferTask?.cancel()
            bufferTask = nil
            guard let previous, previous != .paused else { return }
            isPaused = true
            if closing { return }
            // Pausou com o "Próximo" na tela: esconde e arma de novo (volta ao continuar).
            if nextVisible {
                hideNext()
                nextArmed = true
            }
            updateNowPlaying(force: true)
            wake()
            if suppressPauseReport {
                suppressPauseReport = false
                return
            }
            sendReport(.progress)
        @unknown default:
            break
        }
    }

    private func observeApp() {
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.didEnterBackground() }
            .store(in: &cancellables)
        center.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in self?.willEnterForeground() }
            .store(in: &cancellables)
        center.publisher(for: UIApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.willTerminate() }
            .store(in: &cancellables)
    }

    /// Fundo (escolha deliberada, player.md §14/§20.11 corrigidos): como o Safari, o filme
    /// pausa quando o app vai para o fundo ou a tela trava, e vai um Progress com IsPaused=true.
    /// Stopped só no encerramento (willTerminate) ou ao fechar. Com AirPlay ativo o filme segue
    /// na TV (Progress normal).
    private func didEnterBackground() {
        // Dedo na barra quando o app saiu: o arrasto termina onde estava.
        scrubCancelled()
        guard started, !closing, !tornDown else { return }
        if player.isExternalPlaybackActive {
            sendBackgroundReport(paused: isEffectivelyPaused)
            return
        }
        if pipActive || pipStarting || pipController?.isPictureInPictureActive == true {
            // Imagem em imagem: o filme segue na janelinha (Progress normal).
            sendBackgroundReport(paused: isEffectivelyPaused)
            return
        }
        if !isEffectivelyPaused || player.rate != 0 {
            suppressPauseReport = true
            player.pause()
        }
        sendBackgroundReport(paused: true)
    }

    /// Progress com tempo extra do sistema para a chamada terminar já em segundo plano.
    private func sendBackgroundReport(paused: Bool) {
        guard let client else { return }
        let report = makeReport(forcePaused: paused)
        let taskId = UIApplication.shared.beginBackgroundTask(withName: "OTACine.Progress", expirationHandler: nil)
        Task {
            await client.report(.progress, report)
            if taskId != .invalid {
                UIApplication.shared.endBackgroundTask(taskId)
            }
        }
    }

    private func willEnterForeground() {
        guard !tornDown else { return }
        suppressPauseReport = false
        if playerLayer?.player == nil {
            playerLayer?.player = player
        }
    }

    private func willTerminate() {
        // Modo demo: o workflow encerra o app a cada tela; não manda Stopped.
        guard !isDemo else { return }
        guard started, !closing, !tornDown, let client else { return }
        let report = makeReport()
        Task { await client.report(.stopped, report) }
    }

    // MARK: Tiques (timeupdate / progress) e relatórios

    private func startTickLoop() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let model = self else { return }
                model.tick()
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func tick() {
        guard !tornDown else { return }
        let position = logicalPosition
        if abs(timeline.current - position) > 0.04 {
            timeline.current = position
        }
        var duration = item.runtimeSec
        if let current = player.currentItem {
            let seconds = current.duration.seconds
            if seconds.isFinite && seconds > 0 && !isDemo { duration = seconds }
            if let last = current.loadedTimeRanges.last {
                var end = CMTimeRangeGetEnd(last.timeRangeValue).seconds
                if isDemo {
                    // O web desenha o buffer como fração do clipe; aqui vira a mesma fração do filme.
                    end = (seconds.isFinite && seconds > 0) ? end / seconds * item.runtimeSec : 0
                }
                if end.isFinite && abs(end - timeline.buffered) > 0.2 {
                    timeline.buffered = end
                }
            }
            let size = current.presentationSize
            if size.width > 0, size.height > 0, size != timeline.videoSize {
                timeline.videoSize = size
            }
        }
        if abs(duration - timeline.duration) > 0.01 {
            timeline.duration = duration
        }
        accumulateWatched()
        refreshCue()
        tickSono()
        updateNextCard(position: position, duration: duration)
        updateNowPlaying(force: false)
        if started, !closing, !isDemo, !awaitingAutoplay, seekTarget == nil {
            aoTique?(position, duration)
        }
    }

    // MARK: Cartão "Próximo" (player.md P1)

    /// Aparece uma vez por filme quando faltam `max(30, min(180, 3% da duração))` s, tocando,
    /// sem o dedo na barra e com o menu de faixas fechado. Voltar para antes do limite
    /// esconde e arma de novo.
    private func updateNextCard(position t: Double, duration d: Double) {
        guard nextItem != nil, d > 0, !advancing, !closing, !isDemo else { return }
        let near = d - t <= max(30, min(180, 0.03 * d))
        if !near {
            if !nextArmed {
                hideNext()
                nextArmed = true
            }
        } else if nextArmed && timeline.scrubFraction == nil && !tracksOpen && !isEffectivelyPaused {
            showNext()
        }
    }

    private func showNext() {
        guard let next = nextItem else { return }
        nextArmed = false
        nextVisible = true
        // O leitor de tela fica sabendo do cartão (o foco não sai de onde está).
        announceTask?.cancel()
        announceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)
            if Task.isCancelled { return }
            guard let self, self.nextVisible else { return }
            UIAccessibility.post(notification: .announcement, argument: "Próximo: \(PlayerModel.nextTitle(next)).")
        }
    }

    private func hideNext() {
        announceTask?.cancel()
        if nextVisible { nextVisible = false }
    }

    /// "Ver créditos": esconde o cartão (não arma de novo; o filme segue e fecha no fim).
    func dismissNext() {
        hideNext()
    }

    /// Miniatura do cartão: Thumb 480, senão a larga 480 (episódio: a cena dele, `epStill`).
    var nextArtURL: URL? {
        guard let next = nextItem, let client else { return nil }
        if next.isEpisode { return client.episodeStillURL(next, maxWidth: 480) }
        return client.thumbURL(next, maxWidth: 480) ?? client.wideURL(next, maxWidth: 480)
    }

    /// Título do cartão "Próximo": episódio → "T1:E3 · Nome"; filme → o nome.
    nonisolated static func nextTitle(_ next: BaseItem) -> String {
        next.isEpisode ? next.episodeTitle : next.name
    }

    /// `P.next`/`P.lastEp` de um episódio: o seguinte na lista da série (a ordem do Jellyfin,
    /// temporada por temporada). Sem resposta, fica sem cartão e sem "último".
    private func carregarProximoEpisodio(client: JellyfinClient, seriesId: String) {
        let atual = item.id
        proximoEpisodioTask?.cancel()
        proximoEpisodioTask = Task { [weak self] in
            guard let eps = try? await client.episodes(seriesId: seriesId) else { return }
            guard let self, !Task.isCancelled, !self.tornDown else { return }
            guard let i = eps.firstIndex(where: { $0.id == atual }) else { return }
            let next: BaseItem? = i + 1 < eps.count ? eps[i + 1] : nil
            self.nextItem = next
            self.isLastEpisode = next == nil
            if next != nil, self.isDemo, DemoMode.config?.opensNext == true {
                // player-next: com episódio o próximo chega depois do estado pausado; abre aqui.
                self.nextArmed = false
                self.nextVisible = true
            }
        }
    }

    /// `watched`: soma o tempo realmente tocado (a cada tique de 100 ms), só com o player
    /// tocando, fora de seek, e só deltas em (0, 2] s, para que pulos nunca contem.
    private func accumulateWatched() {
        guard !awaitingAutoplay, seekTarget == nil, timeline.scrubFraction == nil,
              player.timeControlStatus == .playing, player.currentItem != nil else {
            lastWatchSample = nil
            return
        }
        let position = playerSeconds
        if let last = lastWatchSample {
            let delta = position - last
            if delta > 0 && delta <= 2 { watched += delta }
        }
        lastWatchSample = position
    }

    /// `setInterval(() => { if (!video.paused) report('Progress') }, 10000)`
    private func startProgressLoop() {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled { return }
                guard let model = self else { return }
                if !model.isEffectivelyPaused {
                    model.sendReport(.progress)
                }
            }
        }
    }

    private func makeReport(forcePaused: Bool = false) -> PlaybackReport {
        // Proteção do "continuar" (player.md, ATUALIZAÇÃO 2026-12-02):
        // raw = currentTime > 1 ? currentTime : startAt;
        // at = (watched < 15 && resumeAt > raw) ? resumeAt : raw.
        let t = playerSeconds
        let raw = t > 1 ? t : reportStartAt
        let at = (watched < 15 && resumeAt > raw) ? resumeAt : raw
        return PlaybackReport(itemId: item.id,
                              mediaSourceId: source.id,
                              playSessionId: playSessionId,
                              positionSeconds: at,
                              isPaused: forcePaused || isEffectivelyPaused,
                              playMethod: playMethod,
                              audioStreamIndex: selection.audio,
                              subtitleStreamIndex: selection.sub)
    }

    /// Passar para o Chromecast (`#pCast`): posição atual (`currentTime > 1 ? currentTime :
    /// startAt`), faixas e a proteção do "continuar" (resumeAt e watched seguem para a TV).
    /// Ainda abrindo (antes de tocar): vai o `startAt` do pedido, como o `#pCast` do web.
    /// nil se o player já está fechando.
    func castHandoff() -> CastHandoff? {
        guard !closing, !tornDown, !advancing else { return nil }
        let t = playerSeconds
        return CastHandoff(item: item,
                           position: t > 1 ? t : reportStartAt,
                           resumeAt: resumeAt,
                           watched: watched,
                           selection: selection)
    }

    private func sendReport(_ event: PlaybackEvent) {
        guard let client else { return }
        let report = makeReport()
        Task { await client.report(event, report) }
    }

    // MARK: Controles visíveis (wake / is-idle)

    func wake() {
        if !controlsVisible { controlsVisible = true }
        if isDemo {
            // Modo demo: os controles nunca se escondem sozinhos.
            idleTask?.cancel()
            return
        }
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if Task.isCancelled { return }
            guard let model = self else { return }
            if !model.isEffectivelyPaused && !model.tracksOpen && model.timeline.scrubFraction == nil {
                model.controlsVisible = false
            }
        }
    }

    private func hideControlsNow() {
        idleTask?.cancel()
        controlsVisible = false
    }

    private func toggleControls() {
        if controlsVisible {
            hideControlsNow()
        } else {
            wake()
        }
    }

    /// Toque na superfície do player (§9): laterais < 36% / > 64% aceitam toque duplo (330 ms)
    /// para pular 10 s; um toque só mostra/esconde os controles (280 ms nas laterais, na hora no meio).
    func handleTap(x: CGFloat, width: CGFloat) {
        // Soltar depois de segurar para ver a legenda não vale como toque (recursos.md §6).
        if segurandoLegenda || ProcessInfo.processInfo.systemUptime - ultimoSegurar < 0.7 {
            ultimoSegurar = 0
            return
        }
        acordouSeApagando()
        if tracksOpen {
            closeTracks()
            return
        }
        let w = max(width, 1)
        let side: Int = x < w * 0.36 ? -1 : (x > w * 0.64 ? 1 : 0)
        let now = ProcessInfo.processInfo.systemUptime
        tapTask?.cancel()
        if side != 0 && side == lastTapSide && now - lastTapTime < 0.33 {
            // Toques seguidos somam: "20 s", "30 s"… (volta a "10 s" depois de 0,7 s parado).
            chain = (side == chainSide && now - chainAt < 0.7) ? chain + 10 : 10
            chainSide = side
            chainAt = now
            skip(Double(side) * 10, shown: chain)
            lastTapTime = now
            chainResetTask?.cancel()
            chainResetTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 700_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                self.skipLeftShown = 10
                self.skipRightShown = 10
            }
            return
        }
        lastTapTime = now
        lastTapSide = side
        if side == 0 {
            toggleControls()
            return
        }
        tapTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 280_000_000)
            if Task.isCancelled { return }
            self?.toggleControls()
        }
    }

    // MARK: Botões

    func togglePlay() {
        closeTracks()
        acordouSeApagando()
        if let s = sessaoAtiva {
            // Sessão a dois: vira `Unpause`/`Pause`; o player obedece ao comando que volta.
            s.pedirPlayPausa(pausado: isEffectivelyPaused)
            wake()
            return
        }
        if isEffectivelyPaused {
            player.play()
        } else {
            player.pause()
        }
    }

    /// ±10 da fileira do meio: pula, mostra o aviso e acorda os controles.
    func skipButton(_ seconds: Double) {
        closeTracks()
        acordouSeApagando()
        skip(seconds)
        wake()
    }

    /// `skip(sec, shown)`: limita a [0, duração] e dispara o aviso do lado certo com o
    /// rótulo `shown` (o total da sequência de toques; 10 nos botões).
    func skip(_ seconds: Double, shown: Int = 10) {
        var base = logicalPosition
        if emSessao, let pending = requestedSeek,
           ProcessInfo.processInfo.systemUptime - pending.at < 1.5 {
            // Toques seguidos na sessão: soma a partir do pulo já pedido (o comando ainda vem).
            base = pending.target
        }
        var target = max(0, base + seconds)
        let d = timeline.duration
        if d > 0 { target = min(target, d) }
        userSeek(to: target)
        if seconds < 0 {
            skipLeftShown = shown
            skipLeftTick += 1
        } else {
            skipRightShown = shown
            skipRightTick += 1
        }
    }

    /// Pulo pedido pela pessoa: na Sessão a dois vira `Seek` do SyncPlay; senão pula aqui.
    private func userSeek(to target: Double) {
        if let s = sessaoAtiva {
            requestedSeek = (target, ProcessInfo.processInfo.systemUptime)
            s.pedirSeek(target)
            return
        }
        seek(to: target)
    }

    /// "Pular para a cena" (recursos.md §3): pula para `seconds` (na sessão, vira `Seek`) e
    /// acorda os controles.
    func pularPara(_ seconds: Double) {
        closeTracks()
        var target = max(0, seconds)
        let d = timeline.duration
        if d > 0 { target = min(target, d) }
        userSeek(to: target)
        wake()
    }

    /// Play/pausa da tela de bloqueio e da Central de Controle (na sessão, pedidos ao SyncPlay).
    private func userPlay() {
        if let s = sessaoAtiva { s.pedirPlayPausa(pausado: true) } else { player.play() }
    }

    private func userPause() {
        if let s = sessaoAtiva { s.pedirPlayPausa(pausado: false) } else { player.pause() }
    }

    /// `then`: chamado quando este seek termina (não chama se outro seek veio depois).
    fileprivate func seek(to seconds: Double, tolerance seekTolerance: Double = 0.25, then: (() -> Void)? = nil) {
        let target = max(0, seconds)
        if awaitingAutoplay {
            pendingStart = target
            timeline.current = target
            refreshCue()
            return
        }
        seekTarget = target
        timeline.current = target
        seekToken += 1
        let token = seekToken
        let time = CMTime(seconds: target, preferredTimescale: 600)
        let tolerance = CMTime(seconds: seekTolerance, preferredTimescale: 600)
        Task { [weak self] in
            guard let self else { return }
            _ = await self.player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance)
            if self.seekToken == token {
                self.seekTarget = nil
                self.updateNowPlaying(force: true)
                if !self.tornDown { then?() }
            }
        }
        refreshCue()
    }

    // MARK: Barra de progresso

    func scrubChanged(_ fraction: Double) {
        if timeline.scrubFraction == nil {
            closeTracks()
            acordouSeApagando()
            if segurandoLegenda { segurarLegenda(false) }
        }
        timeline.scrubFraction = min(1, max(0, fraction))
    }

    func scrubEnded(_ fraction: Double) {
        let f = min(1, max(0, fraction))
        timeline.scrubFraction = nil
        let d = timeline.duration
        if d > 0 { userSeek(to: f * d) }
        wake()
    }

    /// Arrasto cancelado sem `onEnded` (app saindo do primeiro plano, gesto do sistema, barra
    /// sem toques no meio do arrasto): faz o seek onde o balão estava e solta a barra, como o
    /// `pointercancel` do web. Sem arrasto em andamento não faz nada.
    func scrubCancelled() {
        guard let f = timeline.scrubFraction else { return }
        if tornDown || closing {
            timeline.scrubFraction = nil
            return
        }
        scrubEnded(f)
    }

    // MARK: Menu de faixas

    func toggleTracks() {
        acordouSeApagando()
        tracksOpen.toggle()
    }

    func closeTracks() {
        if tracksOpen { tracksOpen = false }
    }

    /// Escolha de áudio (§10): direto com várias faixas troca a opção audível sem recarregar;
    /// senão recarrega (HLS com AudioStreamIndex) com um PlaySessionId novo.
    func chooseAudio(_ index: Int) {
        closeTracks()
        guard index != selection.audio else { return }
        let next = trackStore?.setAudio(index, for: item) ?? selection.changingAudio(to: index, in: source)
        selection = next
        applySubtitles()

        if playMethod == .directPlay, let group = audibleGroup, let current = player.currentItem,
           selectAudible(index, in: group, item: current) {
            sendReport(.progress)
            return
        }

        let at = logicalPosition
        if playMethod == .transcode, let client {
            let old = playSessionId
            Task { await client.stopTranscoding(playSessionId: old) }
        }
        playSessionId = JellyfinClient.newPlaySessionId()
        if at > 1 { reportStartAt = at }
        load(at: at, isAudioSwitch: true)
        sendReport(.playing)
    }

    /// Legenda: só troca o que aparece (sem recarregar e sem relatório).
    func chooseSubtitle(_ index: Int) {
        closeTracks()
        if podeModoIngles, let uid = OTAText.nonEmpty(client?.userId) {
            // Escolher uma legenda (ou "Sem legendas") num filme em inglês desliga o "Só quando eu pedir".
            InglesLocal.guardar(false, uid: uid, itemId: item.id)
        }
        let next = trackStore?.setSubtitle(index, for: item) ?? TrackSelection(audio: selection.audio, sub: index)
        selection = next
        applySubtitles()
    }

    private func configureMediaSelection(for item: AVPlayerItem) {
        let asset = item.asset
        let method = playMethod
        mediaSelectionTask?.cancel()
        mediaSelectionTask = Task { [weak self] in
            let audible = try? await asset.loadMediaSelectionGroup(for: .audible)
            let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
            guard let model = self, !Task.isCancelled, !model.tornDown, model.player.currentItem === item else { return }
            // Legendas embutidas desligadas: as nossas (WebVTT) são desenhadas pela PlayerSubtitleOverlay.
            if let legible, legible.allowsEmptySelection {
                item.select(nil, in: legible)
            }
            model.audibleGroup = audible
            if method == .directPlay, let audible, let audio = model.selection.audio {
                model.selectAudible(audio, in: audible, item: item)
            }
        }
    }

    /// Liga a opção audível que corresponde ao MediaStream.index (mesma ordem do contêiner).
    @discardableResult
    private func selectAudible(_ index: Int, in group: AVMediaSelectionGroup, item: AVPlayerItem) -> Bool {
        let audios = audioStreams
        let options = group.options
        guard !audios.isEmpty, options.count == audios.count,
              let position = audios.firstIndex(where: { $0.index == index }) else { return false }
        let codec = (audios[position].codec ?? "").lowercased()
        let playable = ["aac", "mp3", "ac3", "eac3"].contains { codec.contains($0) }
        guard playable else { return false }
        let option = options[position]
        if item.currentMediaSelection.selectedMediaOption(in: group) != option {
            item.select(option, in: group)
        }
        return true
    }

    // MARK: Legendas (WebVTT desenhado por nós)

    private func applySubtitles() {
        // Depois de escolher a faixa: Modo inglês e as falas pt-BR (recursos.md §6).
        defer { aplicarModosCasa() }
        subtitleTask?.cancel()
        let index = selection.sub
        guard index >= 0, subtitleStreams.contains(where: { $0.index == index }) else {
            cues = []
            refreshCue()
            return
        }
        if let cached = subtitleCache[index] {
            cues = cached
            refreshCue()
            return
        }
        cues = []
        refreshCue()
        guard let client,
              let url = client.subtitleURL(itemId: item.id, mediaSourceId: source.id, streamIndex: index) else { return }
        let auth = client.authorizationHeader
        subtitleTask = Task { [weak self] in
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue(auth, forHTTPHeaderField: "Authorization")
            guard let result = try? await URLSession.shared.data(for: request) else { return }
            if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return }
            let text = String(decoding: result.0, as: UTF8.self)
            let parsed = await Task.detached(priority: .userInitiated) { PlayerVTT.parse(text) }.value
            guard let model = self, !Task.isCancelled, !model.tornDown else { return }
            model.subtitleCache[index] = parsed
            if model.indicePt == index {
                model.falasPt = parsed
            }
            if model.selection.sub == index {
                model.cues = parsed
            }
            model.refreshCue()
        }
    }

    /// Deixas ativas na tela. No "Só quando eu pedir" a legenda é a pt-BR e só aparece com o
    /// dedo segurando ou durante o "O que ele disse?" (só da fala pedida em diante).
    private func refreshCue() {
        let t = logicalPosition
        var fonte = cues
        var desde = -Double.infinity
        if modoIngles {
            fonte = falasPt
            if let r = revelacao {
                revelacao = r.atualizada(em: t, agora: ProcessInfo.processInfo.systemUptime)
            }
            let revelando = revelacao?.mostrando(em: t) ?? false
            if segurandoLegenda {
                // Segurando: todas as deixas ativas.
            } else if revelando, let r = revelacao {
                desde = r.desde - 0.05
            } else {
                fonte = []
            }
        }
        var lines: [String] = []
        var inicio: Double = 0
        for cue in fonte {
            if cue.start > t { break }
            if t < cue.end && cue.start >= desde {
                if lines.isEmpty { inicio = cue.start }
                lines.append(cue.text)
            }
        }
        let text: String? = lines.isEmpty ? nil : lines.joined(separator: "\n")
        timeline.cueStart = inicio
        if timeline.cueText != text {
            timeline.cueText = text
        }
    }

    // MARK: Camada de vídeo

    /// Liga a camada e cria o controlador de Imagem em imagem (player.md P6), que só começa
    /// pelo botão (`canStartPictureInPictureAutomaticallyFromInline = false`, como no web).
    func attach(layer: AVPlayerLayer) {
        playerLayer = layer
        guard pipController == nil, !tornDown, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let created: AVPictureInPictureController? = AVPictureInPictureController(playerLayer: layer)
        guard let controller = created else { return }
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        let delegate = PlayerPiPDelegate()
        delegate.onWillStart = { [weak self] in
            self?.pipStarting = true
            self?.pipActive = true
        }
        delegate.onDidStart = { [weak self] in
            self?.pipStarting = false
            self?.pipActive = true
        }
        delegate.onFailed = { [weak self] in
            guard let self else { return }
            self.pipStarting = false
            self.pipActive = false
            if !self.tornDown { self.toasts?.show(OTAStrings.pipFailed) }
        }
        delegate.onDidStop = { [weak self] in
            self?.pipStarting = false
            self?.pipActive = false
        }
        controller.delegate = delegate
        pipDelegate = delegate
        pipController = controller
    }

    /// Botão "Imagem em imagem": alterna start/stop.
    func togglePictureInPicture() {
        closeTracks()
        guard let controller = pipController else {
            toasts?.show(OTAStrings.pipFailed)
            return
        }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            pipStarting = true
            controller.startPictureInPicture()
        } else {
            toasts?.show(OTAStrings.pipFailed)
        }
    }

    /// Sair do player sai do PiP.
    private func stopPictureInPicture() {
        pipStarting = false
        if let controller = pipController, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
    }

    // MARK: Tela de bloqueio e Central de Controle (player.md P7)

    /// Título, "OTA Cine", arte (Primary 420, senão a larga 1280) e os comandos play, pause,
    /// alternar, ±10 s e mudar a posição. Sem próxima/anterior.
    private func setupNowPlaying() {
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { model, _ in
            if model.isEffectivelyPaused { model.userPlay() }
            return true
        }
        add(center.pauseCommand) { model, _ in
            if !model.isEffectivelyPaused { model.userPause() }
            return true
        }
        add(center.togglePlayPauseCommand) { model, _ in
            if model.isEffectivelyPaused { model.userPlay() } else { model.userPause() }
            return true
        }
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.preferredIntervals = [10]
        add(center.skipBackwardCommand) { model, _ in
            model.skip(-10)
            model.wake()
            return true
        }
        add(center.skipForwardCommand) { model, _ in
            model.skip(10)
            model.wake()
            return true
        }
        add(center.changePlaybackPositionCommand) { model, event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent, e.positionTime.isFinite else { return false }
            var target = max(0, e.positionTime)
            let d = model.timeline.duration
            if d > 0 { target = min(target, d) }
            model.userSeek(to: target)
            return true
        }
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false

        updateNowPlaying(force: true)
        loadArtwork()
    }

    /// Liga um comando ao modelo (o sistema chama na fila principal).
    private func add(_ command: MPRemoteCommand,
                     _ action: @escaping @MainActor (PlayerModel, MPRemoteCommandEvent) -> Bool) {
        command.isEnabled = true
        let target = command.addTarget { [weak self] event in
            let ok: Bool = MainActor.assumeIsolated {
                guard let model = self, !model.closing, !model.tornDown else { return false }
                return action(model, event)
            }
            return ok ? .success : .commandFailed
        }
        remoteTargets.append((command, target))
    }

    private func loadArtwork() {
        guard let client else { return }
        let urls = [client.primaryURL(item, maxWidth: 420), client.wideURL(item, maxWidth: 1280)].compactMap { $0 }
        guard !urls.isEmpty else { return }
        artworkTask = Task { [weak self] in
            for url in urls {
                if let image = await ImageLoader.load(url) {
                    guard let self, !Task.isCancelled, !self.tornDown else { return }
                    self.nowPlayingArtwork = PlayerModel.makeArtwork(image)
                    self.updateNowPlaying(force: true)
                    return
                }
                if Task.isCancelled { return }
            }
        }
    }

    /// Fora do ator principal: o sistema pede a imagem em qualquer fila.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    /// Posição, duração e velocidade: no máximo 1 vez por segundo (`force` em play/pausa/seek).
    private func updateNowPlaying(force: Bool) {
        guard started, !tornDown, !closing else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !force && now - lastNowPlayingUpdate < 1 { return }
        lastNowPlayingUpdate = now
        let d = timeline.duration
        let position = d > 0 ? min(d, max(0, logicalPosition)) : max(0, logicalPosition)
        var info: [String: Any] = [
            // Episódio (T11): título "T1:E2 · Nome", artista = a série.
            MPMediaItemPropertyTitle: item.isEpisode ? item.episodeTitle : item.name,
            MPMediaItemPropertyArtist: item.isEpisode ? (OTAText.nonEmpty(item.seriesName) ?? "OTA Cine") : "OTA Cine",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isEffectivelyPaused ? 0.0 : 1.0,
        ]
        if d > 0 { info[MPMediaItemPropertyPlaybackDuration] = d }
        if let art = nowPlayingArtwork { info[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Ao fechar e antes de passar para o próximo: zera a informação e tira os alvos.
    private func clearNowPlaying() {
        artworkTask?.cancel()
        for (command, target) in remoteTargets {
            command.removeTarget(target)
        }
        remoteTargets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: Próximo filme (advance, player.md P2)

    /// "Assistir agora": encerra o filme atual com a mesma ordem de rede do fechar (Stopped
    /// com a proteção do "continuar", depois DELETE ActiveEncodings se transcodificava) e
    /// pede ao núcleo para abrir o próximo como uma reprodução nova (resumeAt e watched dele).
    func advance() {
        guard started, !advancing, !closing, !tornDown, let next = nextItem else { return }
        // Sessão a dois, próximo episódio (T12, `control 'next'` do web): troca a fila do grupo e
        // todos abrem o episódio juntos; este player dá lugar ao novo quando a fila voltar.
        if next.isEpisode, item.isEpisode, let s = sessaoAtiva, s.pedirProximo(next) {
            hideNext()
            nextItem = nil
            return
        }
        // "Próximo" de filme é local (§2.6): passar para o próximo filme sai da Sessão a dois.
        leaveSessao()
        advancing = true
        closeAfterAdvance = false
        sono.desligar()
        hideNext()
        closeTracks()
        curtainOpen = false
        stopPictureInPicture()
        tapTask?.cancel()
        idleTask?.cancel()
        progressTask?.cancel()
        curtainTask?.cancel()
        clearNowPlaying()
        // O relatório sai antes de marcar `closing` (mesma proteção do fechar).
        let report = makeReport()
        closing = true
        let wasTranscode = playMethod == .transcode
        let psid = playSessionId
        let client = self.client
        let previousId = item.id
        player.pause()
        Task {
            if let client {
                await PlayerModel.sendStopped(client: client, report: report)
                if wasTranscode {
                    Task { await client.stopTranscoding(playSessionId: psid) }
                }
            }
            let closeNow = self.closeAfterAdvance || self.onAdvance == nil
            // A sessão de áudio continua ativa quando o próximo começa em seguida.
            self.teardown(keepAudioSession: !closeNow)
            if closeNow {
                self.onFinished?()
                return
            }
            self.onAdvance?(previousId, next.id) { [weak self] in
                self?.closeAfterAdvance ?? true
            }
        }
    }

    /// Stopped esperado, até 3 s (como no fechar).
    private static func sendStopped(client: JellyfinClient, report: PlaybackReport) async {
        let stopped = Task { await client.report(.stopped, report) }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await stopped.value }
            group.addTask { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            _ = await group.next()
            group.cancelAll()
        }
    }

    // MARK: Fechar (closePlayer)

    /// X, fim do filme: Stopped (esperado, até 3 s), DELETE ActiveEncodings se transcodificava,
    /// para o AVPlayer e pede ao núcleo para tirar o player (que recarrega a biblioteca).
    func close() {
        if advancing {
            // Pediram para fechar no meio do avanço: termina o avanço e fecha.
            closeAfterAdvance = true
            return
        }
        guard !closing else { return }
        guard started else {
            teardown()
            onFinished?()
            return
        }
        closing = true
        sono.desligar()
        // Fechar o player = sair da Sessão a dois (§2.5.5).
        leaveSessao()
        hideNext()
        stopPictureInPicture()
        tapTask?.cancel()
        idleTask?.cancel()
        progressTask?.cancel()
        curtainTask?.cancel()
        clearNowPlaying()
        let report = makeReport()
        let wasTranscode = playMethod == .transcode
        let psid = playSessionId
        let client = self.client
        player.pause()
        Task {
            if let client {
                await PlayerModel.sendStopped(client: client, report: report)
                if wasTranscode {
                    Task { await client.stopTranscoding(playSessionId: psid) }
                }
            }
            self.teardown()
            self.onFinished?()
        }
    }

    /// Para tudo (idempotente). Chamado ao fechar, ao passar para o próximo e no onDisappear.
    func teardown(keepAudioSession: Bool = false) {
        guard !tornDown else { return }
        leaveSessao()
        stopPictureInPicture()
        clearNowPlaying()
        tornDown = true
        closing = true
        let tasks: [Task<Void, Never>?] = [tickTask, progressTask, idleTask, curtainTask, tapTask,
                                           subtitleTask, mediaSelectionTask, demoFallbackTask,
                                           chainResetTask, announceTask, artworkTask, bufferTask,
                                           falasPtTask, proximoEpisodioTask]
        for task in tasks { task?.cancel() }
        sono.desligar()
        saidaQuadros = nil
        cancellables.removeAll()
        itemCancellables.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        pipController?.delegate = nil
        pipController = nil
        pipDelegate = nil
        playerLayer?.player = nil
        if !keepAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }
}

// MARK: - Sessão a dois (recursos.md §2.5.4, chamado pela SessaoStore)

extension PlayerModel {
    /// A sessão que manda neste player agora (nil = controle local).
    fileprivate var sessaoAtiva: SessaoStore? { emSessao ? sessao : nil }

    /// Carregou e já pode obedecer a comandos.
    var sessaoCarregado: Bool {
        started && !tornDown && !closing && handledReady && !awaitingAutoplay
    }

    /// Posição atual do vídeo (o alvo, durante um seek).
    var sessaoPosicao: Double {
        if let seekTarget { return seekTarget }
        if awaitingAutoplay { return pendingStart }
        return playerSeconds
    }

    /// Quer tocar (tocando ou esperando carregar para tocar).
    var sessaoQuerTocar: Bool { player.rate != 0 }

    /// Tocando de fato (para a correção fina).
    var sessaoTocandoDeFato: Bool { player.timeControlStatus == .playing }

    var sessaoBuscando: Bool { seekTarget != nil }

    /// Imagem em imagem ou AirPlay: ir para o fundo não encerra a sessão (§2.6).
    var sessaoContinuaNoFundo: Bool {
        player.isExternalPlaybackActive || pipActive || pipStarting
            || pipController?.isPictureInPictureActive == true
    }

    /// `Unpause` com hora marcada no futuro: pausa e já vai para o ponto.
    func sessaoPreparar(em posicao: Double) {
        guard sessaoCarregado else { return }
        sessaoTocarAoChegar = false
        if player.rate != 0 { player.pause() }
        if abs(sessaoPosicao - posicao) > 0.4 {
            sessaoIgnorarEsperaDoPulo()
            seek(to: posicao, tolerance: 0.05) { [weak self] in self?.sessaoPreroll() }
        } else {
            sessaoPreroll()
        }
    }

    /// Enche o buffer de decodificação antes da hora marcada: o `play()` começa sem atraso e os
    /// dois aparelhos saem juntos. Só pausado, pronto e sem AirPlay (o `preroll` exige `readyToPlay`).
    private func sessaoPreroll() {
        guard emSessao, sessaoCarregado, player.rate == 0, seekTarget == nil,
              player.status == .readyToPlay, player.currentItem?.status == .readyToPlay,
              !player.isExternalPlaybackActive else { return }
        player.preroll(atRate: 1, completionHandler: nil)
    }

    /// Velocidade em que o player está de fato (0 = pausado).
    var sessaoVelocidadeAtual: Float { player.rate }

    /// Hora do `Unpause`: toca (pulando antes, se estiver mais longe do ponto que `tolerancia`).
    func sessaoTocarAgora(em posicao: Double, tolerancia: Double = 0.25) {
        guard sessaoCarregado else { return }
        if abs(sessaoPosicao - posicao) > tolerancia {
            sessaoIgnorarEsperaDoPulo()
            sessaoTocarAoChegar = true
            seek(to: posicao, tolerance: 0.05) { [weak self] in
                guard let self, self.emSessao, self.sessaoTocarAoChegar else { return }
                self.sessaoTocarAoChegar = false
                self.player.play()
            }
        } else {
            sessaoTocarAoChegar = false
            player.play()
        }
        wake()
    }

    /// `Pause`: pausa e vai para o ponto do comando.
    func sessaoPausar(em posicao: Double) {
        guard sessaoCarregado else { return }
        sessaoTocarAoChegar = false
        if player.rate != 0 { player.pause() }
        if abs(sessaoPosicao - posicao) > 0.1 {
            sessaoIgnorarEsperaDoPulo()
            seek(to: posicao, tolerance: 0.05)
        }
    }

    /// Quem pediu a pausa para na hora (o comando chega logo depois e acerta o ponto).
    func sessaoPausarLocal() {
        sessaoTocarAoChegar = false
        guard sessaoCarregado, player.rate != 0 else { return }
        player.pause()
    }

    /// `Seek`: pausa, vai ao ponto e, quando terminar, manda `Ready {IsPlaying: false}`.
    func sessaoBuscar(em posicao: Double) {
        guard sessaoCarregado else { return }
        requestedSeek = nil
        sessaoTocarAoChegar = false
        if player.rate != 0 { player.pause() }
        seek(to: posicao, tolerance: 0.05) { [weak self] in
            guard let self, let s = self.sessaoAtiva else { return }
            s.playerBuscou(self, posicao: self.playerSeconds)
        }
    }

    /// Correção fina acima de 4 s: pula tocando.
    func sessaoSaltar(para posicao: Double) {
        guard sessaoCarregado else { return }
        sessaoIgnorarEsperaDoPulo()
        seek(to: posicao, tolerance: 0.05)
    }

    /// A espera logo depois de um pulo nosso (correção fina) não manda `Buffering`: não pausa a outra pessoa.
    func sessaoIgnorarEsperaDoPulo() {
        sessaoSemTravadaAte = Date().timeIntervalSince1970 + 8
    }

    /// Correção fina: 0,90 / 0,95 / 1,0 / 1,05 / 1,10 (só enquanto toca).
    func sessaoVelocidade(_ rate: Float) {
        guard sessaoCarregado, player.rate != 0, player.rate != rate else { return }
        player.rate = rate
    }

    /// `PlayQueue` de novo com o filme já aberto (reconexão): vai ao ponto, pausado, e manda
    /// `Ready`. Ainda carregando: só troca o ponto de começo.
    func sessaoReiniciar(em posicao: Double) {
        if awaitingAutoplay {
            seek(to: posicao)
            return
        }
        sessaoBuscar(em: posicao)
    }

    /// A sessão acabou com o player aberto (a outra pessoa saiu, a conexão caiu): continua
    /// sozinho, pausado, com o controle local (§2.5.5).
    func sessaoEncerrada() {
        guard emSessao else { return }
        emSessao = false
        sessao = nil
        requestedSeek = nil
        bufferTask?.cancel()
        bufferTask = nil
        bufferReported = false
        guard !closing, !tornDown else { return }
        if player.rate != 0 { player.pause() }
        wake()
    }

    /// A fila do grupo mudou para outro item (o próximo episódio, T12): este player sai da
    /// sessão sem avisá-la (ela continua no item novo), manda o Stopped do atual (marca o
    /// episódio como visto) e para tudo; a cortina fica até o player novo tomar o lugar.
    func sessaoDarLugar() {
        guard started, !closing, !tornDown else { return }
        emSessao = false
        sessao = nil
        requestedSeek = nil
        bufferTask?.cancel()
        bufferTask = nil
        bufferReported = false
        advancing = true
        sono.desligar()
        hideNext()
        closeTracks()
        curtainOpen = false
        stopPictureInPicture()
        tapTask?.cancel()
        idleTask?.cancel()
        progressTask?.cancel()
        curtainTask?.cancel()
        clearNowPlaying()
        let report = makeReport(forcePaused: true)
        let wasTranscode = playMethod == .transcode
        let psid = playSessionId
        let client = self.client
        // A sessão de áudio continua ativa: o próximo começa em seguida.
        teardown(keepAudioSession: true)
        if let client {
            Task {
                await PlayerModel.sendStopped(client: client, report: report)
                if wasTranscode {
                    Task { await client.stopTranscoding(playSessionId: psid) }
                }
            }
        }
    }

    /// O player está fechando (ou passando para o próximo): avisa a sessão, que sai do grupo.
    fileprivate func leaveSessao() {
        guard emSessao else { return }
        let s = sessao
        emSessao = false
        sessao = nil
        requestedSeek = nil
        bufferTask?.cancel()
        bufferTask = nil
        bufferReported = false
        s?.playerFechou(self)
    }

    /// Travou carregando: depois de 3 s ainda travado, `Buffering` (e o aviso `carregando`).
    fileprivate func sessaoTalvezTravou() {
        guard emSessao, sessaoCarregado, bufferTask == nil, !bufferReported else { return }
        // Logo depois de um pulo nosso, espera a janela passar antes de chamar de travada (a checagem é a mesma).
        let espera = max(3, sessaoSemTravadaAte - Date().timeIntervalSince1970)
        bufferTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(espera * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.bufferTask = nil
            guard self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                  let s = self.sessaoAtiva else { return }
            self.bufferReported = true
            s.playerTravou(self, posicao: self.playerSeconds)
        }
    }

    /// Voltou a tocar: se tinha mandado `Buffering`, manda `Ready {IsPlaying: true}`.
    fileprivate func sessaoVoltouATocar() {
        bufferTask?.cancel()
        bufferTask = nil
        guard bufferReported else { return }
        bufferReported = false
        sessaoAtiva?.playerDestravou(self, posicao: playerSeconds)
    }
}

// MARK: - Recursos da casa dentro do player (recursos.md §6 e §7)

extension PlayerModel {
    // MARK: Faixas e dados do filme

    /// A legenda pt-BR do arquivo (Modo inglês, cartão da cena e Modo cama).
    var indicePt: Int? { InglesConta.indicePt(subtitleStreams) }

    /// O áudio escolhido é inglês (`eng`).
    var audioEhIngles: Bool {
        InglesConta.ehIngles(audioStreams.first(where: { $0.index == selection.audio })?.language)
    }

    /// "Só quando eu pedir" aparece no menu: áudio em inglês e uma legenda pt-BR no arquivo.
    var podeModoIngles: Bool { audioEhIngles && indicePt != nil }

    /// Começos dos capítulos (`Fields=Chapters` no item único).
    var capitulos: [Double] { CamaConta.capitulos(item.chapters) }

    /// Até 8 atores com nome (sem nenhum, o botão "Elenco" não aparece).
    var atores: [Person] { ElencoConta.atores(item) }

    /// Elenco e Guardar a cena ficam nos controles só com o filme pausado e já carregado.
    var mostraAcoesPausa: Bool {
        isPaused && !isLoading && curtainOpen && !advancing && !closing && !tornDown
    }

    // MARK: Modo inglês (§6)

    /// Depois de cada troca de faixa: liga/desliga o "Só quando eu pedir" e garante as falas pt-BR.
    fileprivate func aplicarModosCasa() {
        let ligado: Bool
        if podeModoIngles, let uid = OTAText.nonEmpty(client?.userId) {
            ligado = InglesLocal.pedir(uid: uid, itemId: item.id)
        } else {
            ligado = false
        }
        if modoIngles != ligado { modoIngles = ligado }
        if !ligado {
            revelacao = nil
            if segurandoLegenda { segurandoLegenda = false }
        }
        carregarFalasPt()
        refreshCue()
    }

    /// A legenda pt-BR sempre carrega (do cache, ou baixada à parte), mesmo escondida.
    private func carregarFalasPt() {
        guard let idx = indicePt else {
            falasPtTask?.cancel()
            falasPtTask = nil
            falasPtPedido = nil
            if !falasPt.isEmpty { falasPt = [] }
            return
        }
        if let cached = subtitleCache[idx] {
            falasPt = cached
            return
        }
        if !falasPt.isEmpty { falasPt = [] }
        // A escolhida já está vindo pelo applySubtitles (o fim dele preenche as falas).
        if idx == selection.sub { return }
        if falasPtPedido == idx, falasPtTask != nil { return }
        falasPtTask?.cancel()
        falasPtTask = nil
        falasPtPedido = nil
        guard let client,
              let url = client.subtitleURL(itemId: item.id, mediaSourceId: source.id, streamIndex: idx) else { return }
        let auth = client.authorizationHeader
        falasPtPedido = idx
        falasPtTask = Task { [weak self] in
            var pedido = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            pedido.setValue(auth, forHTTPHeaderField: "Authorization")
            let result = try? await URLSession.shared.data(for: pedido)
            guard let model = self, !Task.isCancelled, !model.tornDown else { return }
            model.falasPtTask = nil
            model.falasPtPedido = nil
            guard let result else { return }
            if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return }
            let text = String(decoding: result.0, as: UTF8.self)
            let parsed = await Task.detached(priority: .utility) { PlayerVTT.parse(text) }.value
            guard !Task.isCancelled, !model.tornDown else { return }
            model.subtitleCache[idx] = parsed
            if model.indicePt == idx {
                model.falasPt = parsed
                model.refreshCue()
            }
        }
    }

    /// "Só quando eu pedir" no menu de legendas.
    func escolherSoQuandoPedir() {
        closeTracks()
        guard podeModoIngles, let uid = OTAText.nonEmpty(client?.userId) else { return }
        InglesLocal.guardar(true, uid: uid, itemId: item.id)
        aplicarModosCasa()
        toasts?.show(InglesTexto.legendaEscondida, duration: 3200)
    }

    /// "O que ele disse?": volta 0,3 s antes do começo da última fala e mostra a legenda só
    /// até o fim dela. Tocar de novo enquanto ela aparece vai para a fala de antes.
    func oQueEleDisse() {
        closeTracks()
        acordouSeApagando()
        wake()
        guard modoIngles else { return }
        var t = logicalPosition
        if let r = revelacao, r.mostrando(em: t) { t = r.desde - 0.1 }
        guard let r = InglesConta.janela(falasPt, em: t, agora: ProcessInfo.processInfo.systemUptime) else {
            toasts?.show(falasPt.isEmpty ? InglesTexto.carregando : InglesTexto.semFalaAntes, duration: 2200)
            return
        }
        revelacao = r
        userSeek(to: r.pulo)
        refreshCue()
    }

    /// Dedo parado no vídeo (≥ 0,4 s, sem arrastar): mostra a legenda enquanto segura.
    func segurarLegenda(_ on: Bool) {
        if on {
            guard modoIngles, !segurandoLegenda, timeline.scrubFraction == nil, !tracksOpen,
                  !closing, !tornDown else { return }
            segurandoLegenda = true
        } else {
            guard segurandoLegenda else { return }
            segurandoLegenda = false
            ultimoSegurar = ProcessInfo.processInfo.systemUptime
        }
        refreshCue()
    }

    // MARK: Caderno de falas (§6)

    /// Tocar na legenda visível: guarda a fala (`cine.falas.<uid>`).
    func guardarFala() {
        guard let texto = timeline.cueText?.trimmingCharacters(in: .whitespacesAndNewlines), !texto.isEmpty,
              let uid = OTAText.nonEmpty(client?.userId) else { return }
        let fala = Fala(chave: item.movieKey, itemId: item.id, titulo: item.name,
                        t: InglesConta.r1(timeline.cueStart), texto: texto, quando: CasaLocal.iso(Date()))
        FalasLocal.guardar(fala, uid: uid)
        toasts?.show(InglesTexto.falaGuardada, duration: 2000)
        timeline.falaGuardadaTick += 1
        wake()
    }

    // MARK: Elenco (§7.1)

    func abrirElenco() {
        closeTracks()
        guard !atores.isEmpty else { return }
        elencoAberto = true
    }

    // MARK: Guardar a cena (§7.2)

    func guardarCena() {
        guard !guardandoCena, !closing, !tornDown else { return }
        closeTracks()
        wake()
        if !isDemo && (player.currentItem?.status != .readyToPlay || timeline.videoSize == .zero) {
            toasts?.show(CenaTexto.espere, duration: 2200)
            return
        }
        let t = logicalPosition
        let fala = falasPt.filter { $0.start <= t && t < $0.end }.map { $0.text }.joined(separator: "\n")
        let alvo = item
        guardandoCena = true
        Task { [weak self] in
            guard let self else { return }
            let quadro: UIImage?
            if self.isDemo {
                quadro = await self.quadroDemo()
            } else {
                quadro = await self.capturarQuadro()
            }
            guard !self.tornDown, !self.closing else {
                self.guardandoCena = false
                return
            }
            guard let quadro, let cartao = CenaCartao.desenhar(quadro: quadro, item: alvo, t: t, fala: fala) else {
                self.guardandoCena = false
                self.toasts?.show(CenaTexto.falhou)
                return
            }
            self.guardandoCena = false
            CenaCartao.compartilhar(cartao, titulo: alvo.name) { [weak self] in
                self?.toasts?.show(CenaTexto.guardada, duration: 2400)
            }
        }
    }

    /// O quadro na tela, por uma saída de quadros ligada ao item atual.
    private func capturarQuadro() async -> UIImage? {
        guard let atual = player.currentItem else { return nil }
        let saida: AVPlayerItemVideoOutput
        if let s = saidaQuadros, atual.outputs.contains(where: { $0 === s }) {
            saida = s
        } else {
            let s = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            ])
            atual.add(s)
            saidaQuadros = s
            saida = s
        }
        if let img = PlayerModel.imagem(de: saida, em: atual.currentTime()) { return img }
        // Saída recém-ligada com o vídeo pausado: um seek no mesmo ponto faz o quadro chegar.
        let ponto = atual.currentTime()
        _ = await player.seek(to: ponto, toleranceBefore: .zero, toleranceAfter: .zero)
        for _ in 0..<12 {
            if tornDown || player.currentItem !== atual { return nil }
            if let img = PlayerModel.imagem(de: saida, em: atual.currentTime()) { return img }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        return nil
    }

    private static func imagem(de saida: AVPlayerItemVideoOutput, em tempo: CMTime) -> UIImage? {
        guard tempo.isValid,
              let buffer = saida.copyPixelBuffer(forItemTime: tempo, itemTimeForDisplay: nil) else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let cg = CIContext(options: nil).createCGImage(ci, from: ci.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Modo demo: o mock serve o mesmo clipe para todo filme; o cartão usa a imagem larga.
    private func quadroDemo() async -> UIImage? {
        guard let client,
              let url = client.backdropURL(item, maxWidth: 1280) ?? client.wideURL(item, maxWidth: 1280) else { return nil }
        return await ImageLoader.load(url)
    }

    // MARK: Esta cena e bolão (§14 e §15)

    /// Onde o filme está.
    var posicaoCena: Double { logicalPosition }

    /// O quadro na tela, para a prévia da pergunta.
    func quadroDaCena() async -> UIImage? {
        if isDemo { return await quadroDemo() }
        guard player.currentItem?.status == .readyToPlay, timeline.videoSize != .zero else { return nil }
        return await capturarQuadro()
    }

    /// Abre a folha "Esta cena".
    func abrirEstaCena() {
        guard !closing, !tornDown else { return }
        closeTracks()
        wake()
        folhaCena = .menu
    }

    /// Uma pergunta do bolão: o filme para (na sessão, para os dois) e sai da Imagem em imagem.
    func pararParaPergunta() {
        guard !closing, !tornDown else { return }
        closeTracks()
        stopPictureInPicture()
        if !isEffectivelyPaused { userPause() }
    }

    /// A pergunta saiu da tela: o filme segue.
    func seguirDaPergunta() {
        guard !closing, !tornDown else { return }
        if isEffectivelyPaused { userPlay() }
        wake()
    }

    // MARK: Modo cama (§7.3)

    /// Menu "Dormir": liga (`modo`) ou desliga (nil).
    func dormir(_ modo: SonoTimer.Modo?) {
        closeTracks()
        desligarSono()
        guard let modo else {
            toasts?.show(CamaTexto.desligado, duration: 2000)
            return
        }
        sono.ligar(modo, posicao: logicalPosition)
        toasts?.show(CamaTexto.ligado(modo), duration: 2400)
        wake()
    }

    /// Desliga o timer e devolve o volume de antes.
    private func desligarSono() {
        if let v = sono.desligar() { player.volume = v }
    }

    /// Acordou durante o fim do volume: um toque desliga.
    fileprivate func acordouSeApagando() {
        guard sono.apagando else { return }
        desligarSono()
        toasts?.show(CamaTexto.desligado, duration: 2000)
    }

    /// A cada tique do player.
    fileprivate func tickSono() {
        guard sono.ligado, started, !closing, !tornDown, !isDemo else { return }
        let acao = sono.tique(posicao: logicalPosition,
                              tocando: player.timeControlStatus == .playing,
                              buscando: seekTarget != nil,
                              falas: falasPt,
                              capitulos: capitulos,
                              duracao: timeline.duration,
                              volume: player.volume)
        switch acao {
        case .nada:
            break
        case .volume(let v):
            if player.volume != v { player.volume = v }
        case .dormir:
            adormecer()
        }
    }

    /// Volume no zero: pausa, grava `cine.sono.<uid>` e fecha o player.
    private func adormecer() {
        guard !closing, !tornDown else { return }
        player.pause()
        let t = playerSeconds
        let ini = CamaConta.inicioCena(cues: falasPt, capitulos: capitulos, t: t, duracao: timeline.duration)
        if let uid = OTAText.nonEmpty(client?.userId) {
            SonoLocal.gravar(SonoMarca(chave: item.movieKey, t: CamaConta.r1(t),
                                       inicioCena: CamaConta.r1(min(ini, t))), uid: uid)
        }
        close()
    }

    // MARK: Capturas (OTADemoCasa)

    fileprivate func aplicarDemoCasa() {
        guard isDemo, let modo = DemoMode.config?.casaDemo else { return }
        switch modo {
        case "ingles":
            // "O que ele disse?" já pedido: a fala aparece sobre o vídeo.
            if modoIngles, var r = InglesConta.janela(falasPt, em: demoTime, agora: ProcessInfo.processInfo.systemUptime) {
                r.chegou = true
                revelacao = r
                refreshCue()
            }
        case "dormir":
            sono.ligar(.trinta, posicao: demoTime)
        case "elenco":
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.abrirElenco()
            }
        case "guardar":
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.guardarCena()
            }
        case "estacena", "bolaocriar":
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.folhaCena = modo == "estacena" ? .menu : .criar
            }
        default:
            break
        }
    }
}

// MARK: - Delegado da Imagem em imagem

/// AVPictureInPictureControllerDelegate em volta de closures (o PlayerModel não é NSObject).
/// O sistema chama na fila principal.
final class PlayerPiPDelegate: NSObject, AVPictureInPictureControllerDelegate {
    var onWillStart: (@MainActor () -> Void)?
    var onDidStart: (@MainActor () -> Void)?
    var onFailed: (@MainActor () -> Void)?
    var onDidStop: (@MainActor () -> Void)?

    func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        let action = onWillStart
        Task { @MainActor in action?() }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        let action = onDidStart
        Task { @MainActor in action?() }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        let action = onFailed
        Task { @MainActor in action?() }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        let action = onDidStop
        Task { @MainActor in action?() }
    }

    /// Voltar do PiP: o player continua aberto em tela cheia.
    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}
