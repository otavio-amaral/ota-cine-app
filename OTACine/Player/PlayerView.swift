import SwiftUI
import AVFoundation

/// Player em tela cheia (player.md). Overlay SwiftUI por cima de tudo (o RootView o põe com
/// zIndex 60, abaixo só do toast), com AVPlayer desenhado num AVPlayerLayer próprio.
///
/// Ordem das camadas (§2): vídeo → legenda → sombra → cortina → avisos do toque duplo →
/// fileira do meio → spinner → barra de baixo → barra do topo (com o menu de faixas).
struct PlayerView: View {
    let request: PlaybackRequest

    @StateObject private var model: PlayerModel
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var toasts: ToastCenter
    @EnvironmentObject private var tracks: TrackSelectionStore
    @EnvironmentObject private var sessao: SessaoStore
    /// Diário de canhotos (recursos.md §5.3): "E aí?" ao fechar depois de 90%.
    @EnvironmentObject private var diario: DiarioStore
    /// Elenco (recursos.md §7.1): tocar num filme fecha o player e abre o Detalhe dele.
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    /// Bolão do filme (recursos.md §15): a pergunta que para o filme e os palpites do fim.
    @EnvironmentObject private var bolao: BolaoStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A cortina sai da árvore depois de sumir (o web a deixa com opacidade 0).
    @State private var curtainRemoved = DemoMode.isActive
    /// Modo inglês (recursos.md §6): dedo parado no vídeo ≥ 0,4 s, sem arrastar.
    @GestureState private var segurando = false

    init(request: PlaybackRequest) {
        self.request = request
        _model = StateObject(wrappedValue: PlayerModel(request: request))
    }

    var body: some View {
        let layout = PlayerLayout(metrics: metrics)
        // Com uma pergunta do bolão na tela, os controles do player somem.
        let perguntando = bolao.aberta != nil
        ZStack {
            Color.black

            PlayerVideoSurface(model: model)
                .allowsHitTesting(false)

            // Tocar na legenda guarda a fala no Caderno de falas (recursos.md §6).
            PlayerSubtitleOverlay(timeline: model.timeline, fontSize: layout.cueFontSize, onTap: {
                model.guardarFala()
            })

            PlayerShade()
                .opacity(model.controlsVisible && !perguntando ? 1 : 0)
                .animation(reduceMotion ? nil : .cssEase(0.35), value: model.controlsVisible)
                .allowsHitTesting(false)

            // A cortina volta ao passar para o próximo filme (advance, player.md P2).
            if !reduceMotion && (!curtainRemoved || model.advancing) {
                PlayerCurtain(logoHeight: layout.curtainLogoHeight)
                    .opacity(model.curtainOpen ? 0 : 1)
                    .animation(.otaEase(0.7).delay(0.1), value: model.curtainOpen)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            PlayerSkipRipple(isLeft: true, trigger: model.skipLeftTick, seconds: model.skipLeftShown,
                             panelWidth: layout.rippleWidth, reduceMotion: reduceMotion)
            PlayerSkipRipple(isLeft: false, trigger: model.skipRightTick, seconds: model.skipRightShown,
                             panelWidth: layout.rippleWidth, reduceMotion: reduceMotion)

            PlayerCenterControls(model: model, layout: layout)
                .modifier(PlayerSomeNaPergunta(some: perguntando))

            if model.isLoading {
                PlayerSpinner(reduceMotion: reduceMotion)
            }

            if model.nextVisible, let next = model.nextItem {
                PlayerNextCard(model: model, next: next, layout: layout)
                    .modifier(PlayerSomeNaPergunta(some: perguntando))
            }

            // Nota do curador (recursos.md §3): "Pular para a cena" no canto do "Próximo".
            CenaPosCreditosPilula(model: model, timeline: model.timeline, layout: layout)
                .modifier(PlayerSomeNaPergunta(some: perguntando))

            PlayerBottomBar(model: model, timeline: model.timeline, layout: layout)
                .modifier(PlayerSomeNaPergunta(some: perguntando))

            // Sessão a dois (recursos.md §2.5.4): "Juntos com Vi", avisos e pílulas do motivo.
            if sessao.cobre(itemId: model.item.id) {
                SessaoPlayerOverlay(model: model, layout: layout)
                    .modifier(PlayerSomeNaPergunta(some: perguntando))
            }

            PlayerTopBar(model: model, layout: layout, onFullscreen: {
                toggleOrientation()
            })
            .modifier(PlayerSomeNaPergunta(some: perguntando))

            // Bolão (recursos.md §15): a pergunta por cima de tudo.
            if let pergunta = bolao.aberta {
                BolaoPerguntaView(pergunta: pergunta, layout: layout)
                    .id(pergunta.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { location in
            model.handleTap(x: location.x, width: metrics.width)
        }
        // Segurar para ver a legenda: junto do toque (o soltar não conta como toque) e dos
        // botões; fora do Modo inglês o gesto fica desligado.
        .simultaneousGesture(segurarLegenda, including: model.modoIngles ? .all : .subviews)
        .onChange(of: segurando) { _, on in
            model.segurarLegenda(on)
        }
        .sheet(isPresented: $model.elencoAberto) {
            ElencoSheet(item: model.item) { filme in
                model.elencoAberto = false
                model.close()
                router.openMovie(filme.id)
            }
            .environmentObject(library)
            .environmentObject(session)
        }
        .modifier(EstaCenaFolhas(model: model))
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reprodutor")
        // `role=dialog` + `aria-modal`: o VoiceOver fica dentro do player.
        .accessibilityAddTraits(.isModal)
        .onChange(of: model.curtainOpen) { _, open in
            guard open, !curtainRemoved else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 900_000_000)
                curtainRemoved = true
            }
        }
        .onAppear {
            begin()
        }
        .onDisappear {
            // Garante que nada continua tocando se o player sair da tela por outro caminho (logout).
            model.teardown()
        }
    }

    /// `LongPressGesture` de 0,4 s (até 12 pt de folga) seguido de um arrasto que só acompanha
    /// o dedo até soltar: `segurando` fica true do fim da espera até o dedo sair.
    private var segurarLegenda: some Gesture {
        LongPressGesture(minimumDuration: 0.4, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .updating($segurando) { value, state, _ in
                if case .second(true, _) = value { state = true }
            }
    }

    private func begin() {
        guard let client = session.client else {
            playback.dismiss()
            return
        }
        let launcher = playback
        let player = model
        let diarioStore = diario
        let biblioteca = library
        let bolaoStore = bolao
        let rotas = router
        model.start(client: client, toasts: toasts, tracks: tracks, onFinished: {
            // Onde parou (antes de sumir): o "E aí?" sobe depois de 90% do filme.
            let item = player.item
            let posicao = player.timeline.current
            let duracao = player.timeline.duration
            // Episódio (T11/T12): o "E aí?" só depois do último disponível, sobre a série.
            let alvo: BaseItem? = item.isEpisode
                ? (player.isLastEpisode ? PlayerView.seriesOf(item, library: biblioteca) : nil)
                : item
            // Some com o player, volta para retrato e recarrega a biblioteca (barras de progresso).
            launcher.dismiss()
            // Bolão (recursos.md §15): os palpites abrem antes do "E aí?".
            bolaoStore.fimDoFilme(podeMostrar: { launcher.request == nil }, depois: {
                if let alvo {
                    diarioStore.talvezPerguntar(item: alvo, posicao: posicao, duracao: duracao)
                }
            })
        }, onAdvance: { previousId, nextId, shouldClose in
            // "Assistir agora": o próximo filme abre no mesmo player (nova reprodução).
            launcher.advance(from: previousId, to: nextId, shouldClose: shouldClose)
        }, sessao: request.isSessao ? sessao : nil)
        bolaoStore.comecou(item: player.item, controle: BolaoControle(
            parar: { [weak player] in player?.pararParaPergunta() },
            seguir: { [weak player] in player?.seguirDaPergunta() },
            abrirPagina: { [weak player] chave in
                player?.close()
                rotas.push(.bolao(chave: chave))
            }))
        player.aoTique = { [weak bolaoStore] t, dur in bolaoStore?.tique(t: t, dur: dur) }
        player.aoTocar = { [weak bolaoStore] in bolaoStore?.tocou() }
        // Abre deitado; a rotação continua livre enquanto o player estiver aberto.
        OrientationController.allowLandscape(true)
        if DemoMode.isActive || request.isAdvance {
            // Capturas: a orientação vem de -OTADemoOrientation (OrientationController já força).
            // Próximo filme: fica na orientação em que a pessoa estava.
            return
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            OrientationController.rotate(to: .landscape)
        }
    }

    /// `seriesOf(e)` do web: a série do episódio (a da memória, ou o mínimo para a chave e o nome).
    @MainActor
    private static func seriesOf(_ episode: BaseItem, library: LibraryStore) -> BaseItem? {
        guard let sid = OTAText.nonEmpty(episode.seriesId) else { return nil }
        return library.seriesItem(id: sid)
            ?? BaseItem(id: sid, name: episode.seriesName ?? "", type: "Series")
    }

    /// "Tela cheia": alterna entre deitado e em pé.
    private func toggleOrientation() {
        let landscape = metrics.width > metrics.height
        OrientationController.rotate(to: landscape ? .portrait : .landscape)
    }
}
