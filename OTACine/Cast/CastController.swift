import Foundation
import SwiftUI
import UIKit
import Network
import GoogleCast

// Chromecast (spec/cast.md): o mesmo fluxo do web (app.js: castItem, castReport, castTick,
// castbar), com o SDK oficial do Google Cast para iOS e o Default Media Receiver (CC1AD845).
// A TV não alcança o endereço do Tailscale: os links de vídeo e legenda usam o `lanBase`
// de GET /api/config do Cine Cápsula (http://<ip-do-pc>:8096).

// MARK: - Textos (iguais ao web; os três últimos só existem no app)

enum CastStrings {
    static let tvFailed = "A TV não conseguiu abrir o filme. Confira se o Chromecast está na mesma rede deste PC."
    static let tvAudioFailed = "A TV não conseguiu abrir esse áudio. Volte para o português estéreo."
    static let switchingAudio = "Trocando o áudio na TV…"
    static let subtitleRefused = "A TV não aceitou essa legenda."
    static let stopFirst = "Pare a transmissão antes."
    static let noWifi = "Conecte o iPhone ao Wi-Fi de casa para transmitir na TV."
    static let noDevice = "Não achei nenhum Chromecast. Confira se a TV está ligada e no mesmo Wi-Fi do iPhone."
    static let noLanBase = "Não achei o endereço do servidor na rede de casa. Confira se o Cine Cápsula está aberto no PC."
    static let connectFailed = "Não consegui conectar ao Chromecast."
}

// MARK: - Tipos da barra

/// Uma opção da lista "Áudio" ou "Legendas" do controle da TV.
struct CastTrackOption: Identifiable, Equatable {
    let id: Int
    let name: String
}

/// Qual lista de faixas está aberta no controle da TV.
enum CastTrackKind: Equatable {
    case audio
    case subtitle
}

/// Volume do Chromecast (0…1). nil no controlador = volume fixo ou sem controle.
struct CastVolume: Equatable {
    var level: Double
    var muted: Bool
}

/// O que a barra de transmissão mostra (nil = barra escondida).
struct CastBarInfo: Equatable {
    var title: String
    var device: String
    /// Filme carregado por este app (relata ao Jellyfin). false = sessão de outro aparelho
    /// (ex.: a aba do Chrome do PC), que relata o próprio progresso.
    var owned: Bool
    var audios: [CastTrackOption]
    var subtitles: [CastTrackOption]
    var audioSelected: Int?
    var subSelected: Int
    /// Fundo do filme pelo endereço normal do servidor (o iPhone não usa o `lanBase`).
    var backdrop: URL?
    /// "2001 · 2h 32min".
    var meta: String?

    /// Dá para trocar o áudio (mais de uma faixa).
    var canChooseAudio: Bool { audios.count > 1 }

    var audioName: String? {
        audios.first { $0.id == audioSelected }?.name ?? (audios.count == 1 ? audios[0].name : nil)
    }

    var subtitleName: String {
        subtitles.first { $0.id == subSelected }?.name ?? "Desligada"
    }
}

/// Tempo da TV (muda a cada segundo): separado para só a linha da barra redesenhar.
@MainActor
final class CastTimeline: ObservableObject {
    @Published var current: Double = 0
    @Published var duration: Double = 0
    @Published var isPaused = false
    /// Fração 0…1 enquanto o dedo arrasta a barra (nil = sem arrastar).
    @Published var scrubFraction: Double?
}

/// O que o player entrega ao passar para a TV (posição atual e a proteção do "continuar").
struct CastHandoff {
    let item: BaseItem
    let position: Double
    let resumeAt: Double
    let watched: Double
    let selection: TrackSelection
}

/// Filme que este app carregou na TV (o `Cast.cur` do web).
private struct CastOwned {
    let item: BaseItem
    let source: MediaSource
    var selection: TrackSelection
    let playSessionId: String
    let playMethod: PlayMethod
    let contentURL: String
    let startAt: Double
    let resumeAt: Double
    var watched: Double
    var lastT: Double?
    /// Relógio do último tique (o app pode ficar suspenso com o iPhone bloqueado).
    var lastWall: Date?
    let client: JellyfinClient
}

// MARK: - Configuração do SDK

enum CastSDK {
    @MainActor private static var configured = false

    /// Liga o contexto do Cast uma vez (no lançamento). Nada nas capturas do simulador.
    @MainActor
    static func configureIfNeeded() {
        guard !configured, !DemoMode.isActive else { return }
        configured = true
        let criteria = GCKDiscoveryCriteria(applicationID: kGCKDefaultMediaReceiverApplicationID)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        options.physicalVolumeButtonsWillControlDeviceVolume = true
        // O botão é nosso (não o GCKUICastButton): a busca começa sozinha.
        options.startDiscoveryAfterFirstTapOnCastButton = false
        options.disableAnalyticsLogging = true
        GCKCastContext.setSharedInstanceWith(options)
    }
}

// MARK: - Controlador

@MainActor
final class CastController: ObservableObject {
    static var isEnabled: Bool { !DemoMode.isActive }

    /// Botões de transmitir à vista: há Chromecast na rede (ou já houve neste aparelho; aí o
    /// toque explica o que falta: Wi-Fi ou TV ligada).
    @Published private(set) var showsButton = false
    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var bar: CastBarInfo?
    /// Controle da TV em tela cheia (abre ao tocar ou puxar para cima a mini barra).
    @Published var controllerOpen = false
    /// Lista "Áudio" ou "Legendas" aberta no controle da TV.
    @Published var trackSheet: CastTrackKind?
    /// Volume da TV (nil = fixo ou indisponível).
    @Published private(set) var volume: CastVolume?
    let timeline = CastTimeline()
    /// O filme deste app parou na TV (Parar, fim, sessão encerrada): filme, posição e duração.
    /// O Diário de canhotos usa para o "E aí?" (recursos.md §5.3).
    var onOwnedStopped: ((BaseItem, Double, Double) -> Void)?

    private let session: SessionStore
    private let tracks: TrackSelectionStore
    private let toasts: ToastCenter
    private let library: LibraryStore

    private var bridge: CastBridge?
    private var owned: CastOwned?
    /// Filme do Jellyfin que outro aparelho está transmitindo (para trocar o áudio).
    private var foreignItem: BaseItem?
    private var foreignItemId: String?
    /// Carregando um filme novo na TV: ignora estados velhos e o "parou" do meio.
    private var reloading = false
    private var reloadToken = 0
    private var pending: (@MainActor () -> Void)?
    private var pendingAt = Date.distantPast
    private var tickTask: Task<Void, Never>?
    private var lastPosition: Double = 0
    private var seekHoldUntil = Date.distantPast
    private var onWifi = true
    private var pathMonitor: NWPathMonitor?
    private var lanBase: URL?
    private var lanBaseFor: URL?
    private var waiters: [ObjectIdentifier: CastRequestWaiter] = [:]
    private var observers: [NSObjectProtocol] = []
    private weak var attachedClient: GCKRemoteMediaClient?
    /// Depois de mexer no volume, a leitura da TV espera um pouco (a bolinha não pula).
    private var volumeHoldUntil = Date.distantPast
    private var lastVolumeSend = Date.distantPast
    private static let seenKey = "cast.seenDevice"
    /// Cartão da TV na tela de bloqueio.
    private let cartao: CartaoTVControle?
    /// Tocou no cartão antes de o SDK achar a TV de novo: abre o controle quando a barra voltar.
    private var abrirControleAte = Date.distantPast

    init(session: SessionStore, tracks: TrackSelectionStore, toasts: ToastCenter, library: LibraryStore) {
        self.session = session
        self.tracks = tracks
        self.toasts = toasts
        self.library = library
        cartao = CastController.isEnabled ? CartaoTVControle() : nil
        guard Self.isEnabled else { return }
        CastSDK.configureIfNeeded()
        let bridge = CastBridge()
        bridge.owner = self
        self.bridge = bridge
        let context = GCKCastContext.sharedInstance()
        context.sessionManager.add(bridge)
        context.discoveryManager.startDiscovery()

        observers.append(NotificationCenter.default.addObserver(
            forName: NSNotification.Name.gckCastStateDidChange, object: context, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshState() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didEnterBackground() }
        })

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onWifi = wifi }
            }
        }
        monitor.start(queue: DispatchQueue(label: "br.ota.cine.cast.path"))
        pathMonitor = monitor

        if let current = context.sessionManager.currentCastSession {
            attach(current.remoteMediaClient)
            startTicking()
        }
        refreshState()
    }

    // MARK: Estado

    /// Filme deste app na TV (Visto/Tirar de Continue recusam com "Pare a transmissão antes.").
    var castingItemId: String? { owned?.item.id }

    fileprivate func refreshState() {
        guard Self.isEnabled else { return }
        let state = GCKCastContext.sharedInstance().castState
        let d = UserDefaults.standard
        if state != .noDevicesAvailable && !d.bool(forKey: Self.seenKey) {
            d.set(true, forKey: Self.seenKey)
        }
        let shows = state != .noDevicesAvailable || d.bool(forKey: Self.seenKey)
        if showsButton != shows { showsButton = shows }
        let connected = state == .connected
        if isConnected != connected { isConnected = connected }
        let connecting = state == .connecting
        if isConnecting != connecting { isConnecting = connecting }
    }

    // MARK: Escolher a TV

    /// `#castBtn`: abre a lista de aparelhos (ou o controle da TV já conectada).
    func openPicker() {
        if isConnected, bar != nil {
            openController()
            return
        }
        requestSession(then: nil)
    }

    /// Lista de aparelhos do SDK (trocar de TV, desconectar), pelo botão do controle da TV.
    func openDeviceDialog() {
        guard Self.isEnabled else { return }
        GCKCastContext.sharedInstance().presentCastDialog()
    }

    // MARK: Controle da TV

    func openController() {
        guard bar != nil else { return }
        refreshVolume()
        controllerOpen = true
    }

    /// Toque no cartão da tela de bloqueio.
    func abrirPeloCartao() {
        guard Self.isEnabled else { return }
        if bar != nil {
            openController()
        } else {
            abrirControleAte = Date().addingTimeInterval(12)
        }
    }

    func closeController() {
        trackSheet = nil
        controllerOpen = false
    }

    /// Volume da sessão atual (some com volume fixo).
    fileprivate func refreshVolume() {
        guard Self.isEnabled, Date() >= volumeHoldUntil else { return }
        var next: CastVolume?
        if let s = GCKCastContext.sharedInstance().sessionManager.currentCastSession,
           !(s.traits?.isFixedVolume() ?? false) {
            next = CastVolume(level: Double(min(1, max(0, s.currentDeviceVolume))), muted: s.currentDeviceMuted)
        }
        if volume != next { volume = next }
    }

    fileprivate func volumeChanged(_ level: Float, muted: Bool) {
        guard Date() >= volumeHoldUntil, volume != nil else {
            refreshVolume()
            return
        }
        let next = CastVolume(level: Double(min(1, max(0, level))), muted: muted)
        if volume != next { volume = next }
    }

    /// Barra de volume: manda à TV no máximo a cada 0,12 s enquanto arrasta, e sempre ao soltar.
    func setVolume(_ level: Double, final: Bool) {
        guard var v = volume else { return }
        v.level = min(1, max(0, level))
        if v.muted && v.level > 0 { v.muted = false }
        volume = v
        volumeHoldUntil = Date().addingTimeInterval(1.2)
        guard Self.isEnabled, let s = GCKCastContext.sharedInstance().sessionManager.currentCastSession else { return }
        let now = Date()
        guard final || now.timeIntervalSince(lastVolumeSend) >= 0.12 else { return }
        lastVolumeSend = now
        track(s.setDeviceVolume(Float(v.level)), nil)
        if !v.muted && s.currentDeviceMuted { track(s.setDeviceMuted(false), nil) }
    }

    func toggleMute() {
        guard var v = volume else { return }
        v.muted.toggle()
        volume = v
        volumeHoldUntil = Date().addingTimeInterval(1.2)
        guard Self.isEnabled, let s = GCKCastContext.sharedInstance().sessionManager.currentCastSession else { return }
        track(s.setDeviceMuted(v.muted), nil)
    }

    /// `Cast.ensureSession()`: com sessão, roda `action` na hora; senão abre a lista e roda
    /// quando a sessão começar (até 90 s depois).
    private func requestSession(then action: (@MainActor () -> Void)?) {
        guard Self.isEnabled else { return }
        let context = GCKCastContext.sharedInstance()
        switch context.castState {
        case .connected:
            if let action { action() } else { context.presentCastDialog() }
            return
        case .connecting:
            if let action {
                pending = action
                pendingAt = Date()
            } else {
                context.presentCastDialog()
            }
            return
        default:
            break
        }
        guard onWifi else {
            toasts.show(CastStrings.noWifi, duration: 6000)
            return
        }
        guard context.castState != .noDevicesAvailable else {
            toasts.show(CastStrings.noDevice, duration: 6000)
            return
        }
        pending = action
        pendingAt = Date()
        context.presentCastDialog()
    }

    /// Endereço na rede de casa conferido + TV escolhida; então `then(lanBase)`.
    private func prepare(_ then: @escaping @MainActor (URL) -> Void) {
        guard Self.isEnabled, let client = session.client else { return }
        let context = GCKCastContext.sharedInstance()
        if context.castState != .connected && context.castState != .connecting {
            guard onWifi else {
                toasts.show(CastStrings.noWifi, duration: 6000)
                return
            }
            guard context.castState != .noDevicesAvailable else {
                toasts.show(CastStrings.noDevice, duration: 6000)
                return
            }
        }
        Task {
            guard let lan = await self.resolveLanBase(client) else {
                self.toasts.show(CastStrings.noLanBase, duration: 6000)
                return
            }
            self.requestSession { then(lan) }
        }
    }

    private func runPending() {
        guard let action = pending else { return }
        pending = nil
        if Date().timeIntervalSince(pendingAt) < 90 { action() }
    }

    // MARK: Entradas

    /// Assistir/Continuar com a TV conectada: transmite em vez de tocar no iPhone.
    func play(item: BaseItem, start: Double?) {
        prepare { [weak self] lan in
            guard let self else { return }
            self.load(item: item, lan: lan, start: start ?? item.resumeSec,
                      selection: self.tracks.selection(for: item), keep: nil)
        }
    }

    /// `#pCast` do player: fecha o player (Stopped como sempre) e continua na TV na mesma
    /// posição, levando o `resumeAt` e o `watched` (proteção do "continuar").
    func handoff(from model: PlayerModel) {
        prepare { [weak self, weak model] lan in
            guard let self, let model, let h = model.castHandoff() else { return }
            model.close()
            self.load(item: h.item, lan: lan, start: h.position, selection: h.selection,
                      keep: (h.resumeAt, h.watched))
        }
    }

    // MARK: Carregar na TV (castItem)

    /// `previous`: filme deste app que a troca de áudio substitui. Só recebe o Stopped quando
    /// o pedido novo sai de fato; se o carregamento desiste antes, ele segue como estava
    /// (relatando Progress e Stopped).
    private func load(item: BaseItem, lan: URL, start: Double, selection sel: TrackSelection,
                      keep: (resumeAt: Double, watched: Double)?, replacing previous: CastOwned? = nil) {
        guard let client = session.client else {
            endReload()
            return
        }
        guard let source = item.firstMediaSource else {
            endReload()
            toasts.show(OTAStrings.noVideoFile)
            return
        }
        guard let remote = GCKCastContext.sharedInstance().sessionManager.currentCastSession?.remoteMediaClient else {
            endReload()
            toasts.show(CastStrings.connectFailed)
            return
        }
        attach(remote)
        let lanClient = JellyfinClient(baseURL: lan, deviceId: client.deviceId, token: client.token, userId: client.userId)
        let psid = JellyfinClient.newPlaySessionId()
        guard let stream = lanClient.stream(for: item, source: source, audioIndex: sel.audio, playSessionId: psid) else {
            endReload()
            toasts.show(CastStrings.tvFailed, duration: 6000)
            return
        }
        var keep = keep
        if let p = previous, let cur = owned, cur.playSessionId == p.playSessionId {
            // Troca de áudio: Stopped do filme de antes (com o watched de agora) e fim da
            // transcodificação dele, como no web.
            keep = (cur.resumeAt, cur.watched)
            owned = nil
            report(.stopped, cur)
            if cur.playMethod == .transcode {
                let c = cur.client, oldPsid = cur.playSessionId
                Task { await c.stopTranscoding(playSessionId: oldPsid) }
            }
        }
        let direct = stream.playMethod == .directPlay

        let builder = GCKMediaInformationBuilder(contentURL: stream.url)
        builder.streamType = .buffered
        builder.contentType = direct ? "video/mp4" : "application/x-mpegurl"
        if !direct {
            // HlsSegmentFormat.TS (4) e HlsVideoSegmentFormat.MPEG2_TS (1), como no web.
            if let f = GCKHLSSegmentFormat(rawValue: 4) { builder.hlsSegmentFormat = f }
            if let v = GCKHLSVideoSegmentFormat(rawValue: 1) { builder.hlsVideoSegmentFormat = v }
        }
        let metadata = GCKMediaMetadata(metadataType: .movie)
        metadata.setString(item.fullName, forKey: kGCKMetadataKeyTitle)
        var line: [String] = []
        if let year = item.productionYear { line.append(String(year)) }
        if item.runtimeSec > 0 { line.append(OTAFormat.runtime(item.runtimeSec)) }
        if !line.isEmpty { metadata.setString(line.joined(separator: " · "), forKey: kGCKMetadataKeySubtitle) }
        if item.backdropTag != nil,
           let image = lanClient.url("/Items/\(item.id)/Images/Backdrop/0", [
               URLQueryItem(name: "maxWidth", value: "1280"),
               URLQueryItem(name: "quality", value: "85"),
           ]) {
            metadata.addImage(GCKImage(url: image, width: 1280, height: 720))
        }
        builder.metadata = metadata

        var mediaTracks: [GCKMediaTrack] = []
        for s in source.subtitleStreams {
            guard let vtt = lanClient.subtitleURL(itemId: item.id, mediaSourceId: source.id, streamIndex: s.index) else { continue }
            let track: GCKMediaTrack? = GCKMediaTrack(identifier: s.index, contentIdentifier: vtt.absoluteString,
                                                      contentType: "text/vtt", type: .text, textSubtype: .subtitles,
                                                      name: s.trackName, languageCode: s.subtitleLanguageTag,
                                                      customData: nil)
            if let track { mediaTracks.append(track) }
        }
        if !mediaTracks.isEmpty { builder.mediaTracks = mediaTracks }
        let style = GCKMediaTextTrackStyle.createDefault()
        style.backgroundColor = GCKColor(red: 0, green: 0, blue: 0, alpha: 0.6)
        style.foregroundColor = GCKColor(red: 1, green: 1, blue: 1, alpha: 1)
        style.fontScale = 1.05
        builder.textTrackStyle = style

        let requestBuilder = GCKMediaLoadRequestDataBuilder()
        requestBuilder.mediaInformation = builder.build()
        requestBuilder.autoplay = NSNumber(value: true)
        requestBuilder.startTime = max(0, start)
        if sel.sub >= 0 { requestBuilder.activeTrackIDs = [NSNumber(value: sel.sub)] }

        let startAt = max(0, start)
        owned = CastOwned(item: item, source: source, selection: sel, playSessionId: psid,
                          playMethod: stream.playMethod, contentURL: stream.url.absoluteString,
                          startAt: startAt, resumeAt: keep?.resumeAt ?? max(0, item.resumeSec),
                          watched: keep?.watched ?? 0, lastT: nil, lastWall: nil, client: client)
        foreignItem = nil
        foreignItemId = nil
        reloading = true
        reloadToken += 1
        let token = reloadToken
        trackSheet = nil
        lastPosition = startAt
        timeline.current = startAt
        timeline.duration = item.runtimeSec
        timeline.isPaused = false
        refreshBar()

        let request = remote.loadMedia(with: requestBuilder.build())
        track(request) { [weak self] ok in
            guard let self else { return }
            guard token == self.reloadToken else { return }
            if !ok {
                self.reloading = false
                self.owned = nil
                // O IP do PC pode ter mudado: confere de novo na próxima vez.
                self.lanBase = nil
                self.toasts.show(direct ? CastStrings.tvFailed : CastStrings.tvAudioFailed, duration: 6000)
                self.mediaStatusChanged()
                return
            }
            if let o = self.owned { self.report(.playing, o) }
            self.startTicking()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self, token == self.reloadToken else { return }
                self.reloading = false
                self.mediaStatusChanged()
            }
        }
    }

    // MARK: Controles da barra

    func togglePlay() {
        guard let client = attachedClient else { return }
        if timeline.isPaused {
            track(client.play(), nil)
        } else {
            track(client.pause(), nil)
        }
        timeline.isPaused.toggle()
    }

    func skip(_ seconds: Double) {
        seek(to: max(0, timeline.current + seconds))
    }

    func seek(to seconds: Double) {
        guard let client = attachedClient else { return }
        var target = max(0, seconds)
        if timeline.duration > 0 { target = min(target, timeline.duration) }
        let options = GCKMediaSeekOptions()
        options.interval = target
        track(client.seek(with: options), nil)
        timeline.current = target
        lastPosition = target
        seekHoldUntil = Date().addingTimeInterval(1.5)
        if var o = owned {
            o.lastT = nil
            owned = o
        }
    }

    func scrubChanged(_ fraction: Double) {
        timeline.scrubFraction = min(1, max(0, fraction))
    }

    func scrubEnded(_ fraction: Double) {
        timeline.scrubFraction = nil
        seek(to: min(1, max(0, fraction)) * timeline.duration)
    }

    /// "Parar": Stopped (se o filme é deste app), para a TV e esconde a barra.
    func stop() {
        trackSheet = nil
        if let o = owned {
            owned = nil
            report(.stopped, o)
            avisarParou(o)
            if o.playMethod == .transcode {
                let c = o.client, psid = o.playSessionId
                Task { await c.stopTranscoding(playSessionId: psid) }
            }
        }
        if let client = attachedClient { track(client.stop(), nil) }
        hideBar()
        cartao?.encerrar()
    }

    func chooseSubtitle(_ index: Int) {
        trackSheet = nil
        guard let client = attachedClient else { return }
        let ids: [NSNumber] = index >= 0 ? [NSNumber(value: index)] : []
        track(client.setActiveTrackIDs(ids)) { [weak self] ok in
            if !ok { self?.toasts.show(CastStrings.subtitleRefused) }
        }
        if var o = owned {
            o.selection.sub = index
            owned = o
            tracks.setSubtitle(index, for: o.item)
            report(.progress, o)
        }
        if var b = bar {
            b.subSelected = index
            bar = b
        }
    }

    /// Troca de áudio na TV (como no web): Stopped, encerra a transcodificação, toast e
    /// recarrega na posição atual com outro PlaySessionId, mantendo resumeAt e watched.
    func chooseAudio(_ index: Int) {
        trackSheet = nil
        guard let client = session.client else { return }
        let at = positionNow()
        if let o = owned {
            guard index != o.selection.audio else { return }
            // O Stopped e o fim da transcodificação saem no load(), quando o pedido novo sai.
            let sel = o.selection.changingAudio(to: index, in: o.source)
            tracks.setAudio(index, for: o.item)
            toasts.show(CastStrings.switchingAudio, duration: 2500)
            reload(item: o.item, client: client, at: at, selection: sel, keep: (o.resumeAt, o.watched), replacing: o)
        } else if let item = foreignItem, let b = bar {
            // Sessão aberta no PC: a partir daqui o filme passa a ser deste app.
            guard index != b.audioSelected else { return }
            var sel = tracks.selection(for: item)
            sel.sub = b.subSelected
            sel = sel.changingAudio(to: index, in: item.firstMediaSource)
            tracks.setAudio(index, for: item)
            toasts.show(CastStrings.switchingAudio, duration: 2500)
            reload(item: item, client: client, at: at, selection: sel, keep: (max(0, item.resumeSec), 0))
        }
    }

    private func reload(item: BaseItem, client: JellyfinClient, at: Double, selection: TrackSelection,
                        keep: (resumeAt: Double, watched: Double), replacing previous: CastOwned? = nil) {
        reloading = true
        reloadToken += 1
        let token = reloadToken
        Task {
            let lan = await self.resolveLanBase(client)
            // Saiu da conta (ou começou outro carregamento) durante a espera: desiste.
            guard token == self.reloadToken else { return }
            guard let lan else {
                self.endReload()
                self.toasts.show(CastStrings.noLanBase, duration: 6000)
                return
            }
            self.load(item: item, lan: lan, start: at, selection: selection, keep: keep, replacing: previous)
        }
    }

    /// Carregamento desistiu antes de pedir à TV: solta o `reloading` (senão a barra não some
    /// quando a TV para e o watched/Progress ficam parados) e volta ao estado da TV.
    private func endReload() {
        guard reloading else { return }
        reloading = false
        mediaStatusChanged()
    }

    /// Saiu da conta: Stopped do filme deste app (com uma cópia do cliente que não derruba a
    /// próxima sessão num 401, já que o token vai ser revogado), para a TV e esquece o resto.
    func signedOut() {
        pending = nil
        reloadToken += 1
        reloading = false
        trackSheet = nil
        controllerOpen = false
        lanBase = nil
        lanBaseFor = nil
        cartao?.encerrar()
        guard let o = owned else { return }
        owned = nil
        let quiet = o.client.withoutUnauthorizedHandler()
        report(.stopped, o, via: quiet)
        if o.playMethod == .transcode {
            let psid = o.playSessionId
            Task { await quiet.stopTranscoding(playSessionId: psid) }
        }
        if let client = attachedClient { track(client.stop(), nil) }
        hideBar()
    }

    // MARK: SDK → estado

    fileprivate func sessionStarted(_ s: GCKSession) {
        attach(s.remoteMediaClient)
        refreshState()
        startTicking()
        mediaStatusChanged()
        runPending()
    }

    fileprivate func sessionResumed(_ s: GCKSession) {
        attach(s.remoteMediaClient)
        refreshState()
        startTicking()
        mediaStatusChanged()
    }

    fileprivate func sessionEnded() {
        pending = nil
        if let o = owned {
            owned = nil
            report(.stopped, o)
            avisarParou(o)
        }
        if let client = attachedClient, let bridge { client.remove(bridge) }
        attachedClient = nil
        tickTask?.cancel()
        tickTask = nil
        hideBar()
        refreshState()
    }

    fileprivate func sessionFailed() {
        pending = nil
        toasts.show(CastStrings.connectFailed)
        refreshState()
    }

    private func attach(_ client: GCKRemoteMediaClient?) {
        guard let client, let bridge else { return }
        if attachedClient === client { return }
        if let old = attachedClient { old.remove(bridge) }
        attachedClient = client
        client.add(bridge)
    }

    /// Estado novo da TV (play/pausa, outro filme, parou).
    fileprivate func mediaStatusChanged() {
        guard let client = attachedClient else { return }
        guard let status = client.mediaStatus, let info = status.mediaInformation,
              status.playerState != .idle else {
            if reloading { return }
            noMedia(status: client.mediaStatus)
            return
        }
        let url = Self.contentKey(info)
        if let o = owned, url != o.contentURL {
            // Estado de antes da troca, ou outro aparelho pôs outro filme na TV.
            if reloading { return }
            owned = nil
            report(.stopped, o)
        }
        timeline.isPaused = status.playerState == .paused
        let d = info.streamDuration
        if d.isFinite && d > 0 {
            timeline.duration = d
        } else if let o = owned {
            timeline.duration = o.item.runtimeSec
        }
        if owned == nil { resolveForeignItem(url: url) }
        refreshBar()
        tick()
    }

    /// A TV parou (fim do filme, "Parar" em outro aparelho, erro): Stopped se o filme era
    /// deste app, esconde a barra e recarrega a biblioteca.
    private func noMedia(status: GCKMediaStatus? = nil) {
        if var o = owned {
            owned = nil
            // Fim do filme (às vezes visto só na volta do iPhone bloqueado, com a posição
            // de antes de bloquear): o Stopped vai com a duração, e o trecho até o fim conta
            // como assistido se coube no tempo que passou.
            if let status, status.playerState == .idle, status.idleReason == .finished,
               status.mediaInformation.map({ Self.contentKey($0) == o.contentURL }) ?? true {
                let d = timeline.duration > 0 ? timeline.duration : o.item.runtimeSec
                if d > 0 {
                    if !timeline.isPaused, let last = o.lastT, d > last {
                        let gap = o.lastWall.map { Date().timeIntervalSince($0) } ?? 0
                        if d - last <= gap + 2.5 { o.watched += d - last }
                    }
                    lastPosition = d
                }
            }
            report(.stopped, o)
            avisarParou(o)
        }
        hideBar()
    }

    /// `onOwnedStopped` com a posição e a duração de agora (o Stopped já foi).
    private func avisarParou(_ o: CastOwned) {
        guard let aviso = onOwnedStopped else { return }
        let d = timeline.duration > 0 ? timeline.duration : o.item.runtimeSec
        aviso(o.item, positionNow(for: o), d)
    }

    private func hideBar() {
        let had = bar != nil
        foreignItem = nil
        foreignItemId = nil
        trackSheet = nil
        if controllerOpen { controllerOpen = false }
        timeline.scrubFraction = nil
        if bar != nil { bar = nil }
        if had {
            library.invalidate()
            cartao?.sumiu()
        }
    }

    private func refreshBar() {
        let device = GCKCastContext.sharedInstance().sessionManager.currentCastSession?.device.friendlyName ?? "TV"
        var info: CastBarInfo
        let client = session.client
        if let o = owned {
            info = CastBarInfo(title: o.item.fullName, device: device, owned: true,
                               audios: o.source.audioStreams.map { CastTrackOption(id: $0.index, name: $0.trackName) },
                               subtitles: o.source.subtitleStreams.map { CastTrackOption(id: $0.index, name: $0.trackName) },
                               audioSelected: o.selection.audio, subSelected: o.selection.sub,
                               backdrop: client?.wideURL(o.item, maxWidth: 1280),
                               meta: Self.metaLine(o.item))
        } else {
            guard let status = attachedClient?.mediaStatus, let media = status.mediaInformation,
                  status.playerState != .idle else {
                if bar != nil { bar = nil }
                return
            }
            let title = media.metadata?.string(forKey: kGCKMetadataKeyTitle) ?? foreignItem?.name ?? "TV"
            let textTracks = (media.mediaTracks ?? []).filter { $0.type == .text }
            let textIds = Set(textTracks.map { $0.identifier })
            let active = (status.activeTrackIDs ?? []).map { $0.intValue }.first { textIds.contains($0) } ?? -1
            let audios = foreignItem?.audioStreams ?? []
            let url = Self.contentKey(media)
            let audioSel = Self.queryInt(url, "AudioStreamIndex") ?? audios.first?.index
            let castImage = (media.metadata?.images() as? [GCKImage])?.first?.url
            let foreignBackdrop = foreignItem.flatMap { client?.wideURL($0, maxWidth: 1280) }
            info = CastBarInfo(title: title, device: device, owned: false,
                               audios: audios.map { CastTrackOption(id: $0.index, name: $0.trackName) },
                               subtitles: textTracks.map {
                                   CastTrackOption(id: $0.identifier, name: OTAText.nonEmpty($0.name) ?? ($0.languageCode ?? "Legenda"))
                               },
                               audioSelected: audioSel, subSelected: active,
                               backdrop: foreignBackdrop ?? castImage,
                               meta: foreignItem.flatMap { Self.metaLine($0) }
                                   ?? media.metadata?.string(forKey: kGCKMetadataKeySubtitle))
        }
        if bar != info { bar = info }
        if Date() < abrirControleAte {
            abrirControleAte = .distantPast
            openController()
        }
    }

    /// Manda o filme e o estado de agora para o cartão da tela de bloqueio.
    private func avisarCartao() {
        guard let cartao, bar != nil, let item = owned?.item ?? foreignItem,
              let device = GCKCastContext.sharedInstance().sessionManager.currentCastSession?.device,
              let host = device.networkAddress.ipAddress else { return }
        if volume == nil { refreshVolume() }
        let client = session.client
        // Episódio: o logotipo e o nome são os da série.
        let logo: URL? = item.isEpisode
            ? item.seriesId.flatMap { client?.url("/Items/\($0)/Images/Logo", [URLQueryItem(name: "maxWidth", value: "600")]) }
            : client?.logoURL(item, maxWidth: 600)
        let filme = CartaoTVControle.Filme(
            item: item.id, titulo: item.isEpisode ? (item.seriesName ?? item.name) : item.name,
            episodio: item.isEpisode ? item.episodeLabel : nil, tv: device.friendlyName ?? "TV",
            host: host, porta: Int(device.servicePort), logo: logo, cena: client?.wideURL(item, maxWidth: 640))
        cartao.mostrar(filme, CartaoTVAtributos.ContentState(
            fase: reloading ? .abrindo : (timeline.isPaused ? .pausado : .tocando),
            posicao: timeline.current, quando: Date(), duracao: timeline.duration,
            volume: volume.map { Int(($0.level * 100).rounded()) }))
    }

    /// Sessão de outro aparelho com um filme do Jellyfin: busca o item (para o menu de áudio).
    private func resolveForeignItem(url: String) {
        guard let id = Self.itemId(from: url) else {
            foreignItemId = nil
            foreignItem = nil
            return
        }
        guard id != foreignItemId, let client = session.client else { return }
        foreignItemId = id
        foreignItem = nil
        Task {
            guard let item = try? await client.item(id: id) else { return }
            guard self.foreignItemId == id, self.owned == nil else { return }
            self.foreignItem = item
            self.refreshBar()
        }
    }

    // MARK: Tempo, watched e relatórios

    private func startTicking() {
        guard tickTask == nil else { return }
        tickTask = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                self.tick()
                n += 1
                // setInterval(() => castReport('Progress'), 10000)
                if n % 10 == 0, let o = self.owned, !self.reloading {
                    self.report(.progress, o)
                }
            }
        }
    }

    /// Posição na TV. Com um filme deste app, só lê a TV quando ela mostra esse mesmo filme
    /// (enquanto carrega, ou depois que outro aparelho trocou o filme, fica a última posição
    /// dele, para nenhum relatório levar a posição de outro filme).
    private func positionNow(for o: CastOwned? = nil) -> Double {
        let mine = o ?? owned
        if let client = attachedClient, let status = client.mediaStatus,
           let info = status.mediaInformation, status.playerState != .idle,
           mine.map({ Self.contentKey(info) == $0.contentURL }) ?? true {
            let p = client.approximateStreamPosition()
            if p.isFinite && p > 0 { lastPosition = p }
        }
        return lastPosition
    }

    /// `castTick()` + `paintCastbar()`: posição na barra e o tempo realmente assistido
    /// (só tocando, deltas em (0, 2,5) s, como no web).
    private func tick() {
        guard bar != nil else { return }
        if controllerOpen { refreshVolume() }
        let p = positionNow()
        if timeline.scrubFraction == nil && Date() >= seekHoldUntil && abs(timeline.current - p) > 0.01 {
            timeline.current = p
        }
        avisarCartao()
        guard var o = owned, !reloading else { return }
        let now = Date()
        if !timeline.isPaused, let last = o.lastT {
            let dt = p - last
            let gap = o.lastWall.map { now.timeIntervalSince($0) } ?? 0
            // Tique normal: deltas em (0, 2,5) s. Volta do segundo plano (iPhone bloqueado,
            // app suspenso, o filme seguiu na TV): conta o avanço se coube no tempo que
            // passou (um pulo de posição sem tempo passando é seek e não conta).
            if dt > 0 && (dt < 2.5 || (gap > 2.5 && dt <= gap + 1)) { o.watched += dt }
        }
        o.lastT = p
        o.lastWall = now
        owned = o
    }

    /// `castReport(kind)`: mesmo corpo do player, com a proteção do "continuar"
    /// (watched < 15 e resumeAt > posição → manda o resumeAt).
    private func report(_ event: PlaybackEvent, _ o: CastOwned, via quiet: JellyfinClient? = nil) {
        let cur = positionNow(for: o)
        let raw = cur > 1 ? cur : o.startAt
        let at = (o.watched < 15 && o.resumeAt > raw) ? o.resumeAt : raw
        let body = PlaybackReport(itemId: o.item.id, mediaSourceId: o.source.id, playSessionId: o.playSessionId,
                                  positionSeconds: at, isPaused: timeline.isPaused, playMethod: o.playMethod,
                                  audioStreamIndex: o.selection.audio, subtitleStreamIndex: o.selection.sub)
        let client = quiet ?? o.client
        Task { await client.report(event, body) }
    }

    private func didEnterBackground() {
        if let o = owned, !reloading { report(.progress, o) }
    }

    // MARK: Pedidos ao SDK

    private func track(_ request: GCKRequest?, _ done: (@MainActor (Bool) -> Void)?) {
        guard let request else {
            done?(false)
            return
        }
        let waiter = CastRequestWaiter()
        let key = ObjectIdentifier(waiter)
        waiter.done = { [weak self] ok in
            CastBridge.onMain {
                self?.waiters[key] = nil
                done?(ok)
            }
        }
        waiters[key] = waiter
        request.delegate = waiter
    }

    // MARK: lanBase

    /// GET {origem}/api/config do Cine Cápsula → {lanBase:"http://<ip-do-pc>:8096"}. Se o
    /// servidor digitado já é um endereço da rede de casa, ele mesmo serve.
    private func resolveLanBase(_ client: JellyfinClient) async -> URL? {
        if let lanBase, lanBaseFor == client.baseURL { return lanBase }
        var found: URL?
        var origin = client.baseURL.absoluteString
        while origin.hasSuffix("/") { origin.removeLast() }
        if origin.lowercased().hasSuffix("/jf") { origin.removeLast(3) }
        if let url = URL(string: origin + "/api/config") {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            if let result = try? await URLSession.shared.data(for: request),
               (result.1 as? HTTPURLResponse)?.statusCode == 200,
               let object = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
               let text = object["lanBase"] as? String,
               let base = JellyfinClient.normalizeServer(text) {
                found = base
            }
        }
        if found == nil, Self.isLanHost(client.baseURL.host) {
            found = client.baseURL
        }
        if let found {
            lanBase = found
            lanBaseFor = client.baseURL
        }
        return found
    }

    // MARK: Utilidades

    /// "2001 · 2h 32min" (o mesmo subtítulo que vai para a TV).
    static func metaLine(_ item: BaseItem) -> String? {
        var line: [String] = []
        if let year = item.productionYear { line.append(String(year)) }
        if item.runtimeSec > 0 { line.append(OTAFormat.runtime(item.runtimeSec)) }
        return line.isEmpty ? nil : line.joined(separator: " · ")
    }

    #if DEBUG
    /// Capturas (`-OTADemoCast mini|expanded|audio|subtitle`, CONTRACT.md): uma transmissão de
    /// mentira, pausada em 0:14 de 2:32:21, com o fundo de `item` vindo do mock.
    func demoShow(mode: String, item: BaseItem?) {
        let info = CastBarInfo(title: "Harry Potter e a Pedra Filosofal", device: "Sala", owned: true,
                               audios: [CastTrackOption(id: 1, name: "Português · Estéreo"),
                                        CastTrackOption(id: 2, name: "Português · 5.1")],
                               subtitles: [CastTrackOption(id: 3, name: "Português (forçada)")],
                               audioSelected: 2, subSelected: -1,
                               backdrop: item.flatMap { session.client?.wideURL($0, maxWidth: 1280) },
                               meta: "2001 · 2h 32min")
        timeline.current = 14
        timeline.duration = 2 * 3600 + 32 * 60 + 21
        timeline.isPaused = true
        volume = CastVolume(level: 0.45, muted: false)
        bar = info
        let m = mode.lowercased()
        controllerOpen = m == "expanded" || m == "audio" || m == "subtitle"
        trackSheet = m == "audio" ? .audio : (m == "subtitle" ? .subtitle : nil)
    }
    #endif

    private static func contentKey(_ info: GCKMediaInformation) -> String {
        if let url = info.contentURL { return url.absoluteString }
        return info.contentID ?? ""
    }

    /// "/Videos/{id}/stream.mp4" ou "/Videos/{id}/master.m3u8" → id (32 hex).
    private static func itemId(from url: String) -> String? {
        guard let path = URLComponents(string: url)?.path else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        guard let i = parts.firstIndex(where: { $0.lowercased() == "videos" }), i + 1 < parts.count else { return nil }
        let id = parts[i + 1]
        return id.count == 32 && id.allSatisfy({ $0.isHexDigit }) ? id : nil
    }

    private static func queryInt(_ url: String, _ name: String) -> Int? {
        let items = URLComponents(string: url)?.queryItems ?? []
        guard let value = items.first(where: { $0.name.lowercased() == name.lowercased() })?.value else { return nil }
        return Int(value)
    }

    private static func isLanHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        if host.hasSuffix(".local") || host.hasPrefix("10.") || host.hasPrefix("192.168.") { return true }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count > 1, let second = Int(parts[1]), (16...31).contains(second) { return true }
        }
        return false
    }
}

// MARK: - Ponte com o SDK (delegados Objective-C)

/// Recebe os avisos do SDK (na fila principal) e repassa ao CastController.
final class CastBridge: NSObject, GCKSessionManagerListener, GCKRemoteMediaClientListener {
    weak var owner: CastController?

    static func onMain(_ body: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { body() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
        }
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didStart session: GCKSession) {
        Self.onMain { [weak self] in self?.owner?.sessionStarted(session) }
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didResumeSession session: GCKSession) {
        Self.onMain { [weak self] in self?.owner?.sessionResumed(session) }
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didEnd session: GCKSession, withError error: Error?) {
        Self.onMain { [weak self] in self?.owner?.sessionEnded() }
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didFailToStart session: GCKSession, withError error: Error) {
        Self.onMain { [weak self] in self?.owner?.sessionFailed() }
    }

    func sessionManager(_ sessionManager: GCKSessionManager, session: GCKSession,
                        didReceiveDeviceVolume volume: Float, muted: Bool) {
        Self.onMain { [weak self] in self?.owner?.volumeChanged(volume, muted: muted) }
    }

    func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
        Self.onMain { [weak self] in self?.owner?.mediaStatusChanged() }
    }
}

/// Delegado de um pedido (o GCKRequest guarda o delegado fraco).
final class CastRequestWaiter: NSObject, GCKRequestDelegate {
    var done: ((Bool) -> Void)?
    private var finished = false

    private func finish(_ ok: Bool) {
        guard !finished else { return }
        finished = true
        done?(ok)
    }

    func requestDidComplete(_ request: GCKRequest) {
        finish(true)
    }

    func request(_ request: GCKRequest, didFailWithError error: GCKError) {
        finish(false)
    }

    func request(_ request: GCKRequest, didAbortWith abortReason: GCKRequestAbortReason) {
        finish(false)
    }
}
