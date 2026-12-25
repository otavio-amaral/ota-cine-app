import SwiftUI
import UIKit

/// Raiz do app: mede a tela (`\.metrics`), escolhe Login × app logado, põe o player
/// por cima de tudo quando há um pedido de reprodução e o toast acima de tudo.
struct RootView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var sessao: SessaoStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var diario: DiarioStore
    @EnvironmentObject private var sono: SonoStore
    @EnvironmentObject private var nossaLista: NossaListaStore
    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var bolao: BolaoStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.breu.ignoresSafeArea()
                    // "Você dormiu em …" do Modo cama (recursos.md §7.3), antes de abrir o filme.
                    .sheet(item: $sono.pergunta, onDismiss: { sono.fechou() }) { pergunta in
                        SonoSheet(pergunta: pergunta)
                            .environmentObject(sono)
                    }
                    // "Esse é da Nossa lista. Assistir sem Vi?" (recursos.md §8), antes de abrir o filme.
                    .sheet(item: $nossaLista.trapaca, onDismiss: { nossaLista.fechouTrapaca() }) { trapaca in
                        NossaListaTrapacaSheet(trapaca: trapaca)
                            .environmentObject(nossaLista)
                    }

                if session.isLoggedIn {
                    MainShell()
                        // Player (ou sala da Sessão a dois) aberto: o resto do app sai do alcance
                        // do VoiceOver (`inert`).
                        .accessibilityHidden(playback.request != nil || sessao.mostraSala)
                } else if session.demoAutoLoginPending {
                    // Modo demo: entrando sozinho; o Login não pisca na tela.
                    Color.breu.ignoresSafeArea()
                } else {
                    LoginView()
                }

                // Sala de espera da Sessão a dois (recursos.md §2.5.3): cobre o app, abaixo do player.
                if session.isLoggedIn && sessao.mostraSala {
                    SessaoSalaView()
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .accessibilityHidden(playback.request != nil)
                        .zIndex(55)
                }

                #if DEBUG
                CartaoTVDemoView().zIndex(90)
                #endif

                if let request = playback.request {
                    PlayerView(request: request)
                        .id(request.id)
                        .ignoresSafeArea()
                        .zIndex(60)
                }

                // Canal OTA ao vivo (recursos.md §13): o filme do momento ou o intervalo vermelho.
                if session.isLoggedIn && canal.aberto {
                    CanalAoVivoView()
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .zIndex(58)
                }

                // Só a pílula recebe toques (o botão "Desfazer"); o resto passa adiante.
                ToastOverlay()
                    .zIndex(80)
            }
            .animation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.otaEase(0.42), value: sessao.mostraSala)
            // Folha "E aí?" do Diário de canhotos (recursos.md §5.3).
            .sheet(item: $diario.folha) { folha in
                DiarioEaiSheet(item: folha.item)
                    .environmentObject(diario)
                    .environmentObject(casa)
                    .environmentObject(comunidade)
            }
            .environment(\.metrics, Self.metrics(for: g))
            // Só o conteúdo ignora a área segura; o GeometryReader fica dentro dela para
            // que `g.safeAreaInsets` traga os valores reais (status bar, Dynamic Island,
            // indicador de início e as laterais deitado).
            .ignoresSafeArea()
        }
        // Folha "Assistir com…" da Sessão a dois (recursos.md §2.5.1).
        .sheet(item: $sessao.folha) { folha in
            SessaoPessoasSheet(item: folha.item)
                .environmentObject(sessao)
        }
        // Folha "Escrever resenha" da Comunidade (recursos.md §11.4): do Detalhe, da Resenha e
        // do "Escrever mais" do "E aí?".
        .sheet(item: $comunidade.escrita) { escrita in
            ComunidadeEscreverSheet(escrita: escrita)
                .environmentObject(comunidade)
                .environmentObject(session)
                .environmentObject(library)
        }
        // Fim do filme com bolão (recursos.md §15): os palpites abrem antes do "E aí?".
        .fullScreenCover(item: $bolao.resultado, onDismiss: { bolao.fechouResultado() }) { r in
            BolaoFimView(resultado: r)
                .environmentObject(bolao)
        }
        // Avisos com "Entendi" da Sessão a dois (recursos.md §2.5.1: desligada, ninguém).
        .alert(Text(sessao.mensagem?.titulo ?? ""),
               isPresented: Binding(get: { sessao.mensagem != nil },
                                    set: { if !$0 { sessao.mensagem = nil } }),
               presenting: sessao.mensagem) { _ in
            Button(SessaoTexto.entendi, role: .cancel) { sessao.mensagem = nil }
        } message: { m in
            Text(m.texto)
        }
        .onChange(of: playback.request?.id) { _, id in
            OrientationController.allowLandscape(id != nil)
        }
        // Toque no cartão da TV da tela de bloqueio: abre o controle da TV.
        .onOpenURL { url in
            if url.scheme == "otacine" { app.cast.abrirPeloCartao() }
        }
        // De volta do segundo plano: atualização silenciosa (home.md H4).
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { app.appBecameActive() }
        }
    }

    /// Tamanho da tela inteira (área do leitor + áreas seguras) e as áreas seguras.
    /// O teclado não entra na conta (com o teclado aberto o inset de baixo vira a altura
    /// dele; aí usamos o da janela).
    private static func metrics(for g: GeometryProxy) -> ScreenMetrics {
        let insets = g.safeAreaInsets
        let size = CGSize(width: g.size.width + insets.leading + insets.trailing,
                          height: g.size.height + insets.top + insets.bottom)
        var safe = insets
        if safe.bottom > 100 {
            safe.bottom = windowSafeBottom() ?? 0
        }
        return ScreenMetrics(size: size, safe: safe)
    }

    private static func windowSafeBottom() -> CGFloat? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
                return window.safeAreaInsets.bottom
            }
        }
        return nil
    }
}

// MARK: - App logado

/// As abas ficam vivas o tempo todo (cada uma com sua pilha e sua rolagem); só a ativa
/// aparece e recebe toques. Por cima: barra do topo, barra de abas e o menu do avatar.
private struct MainShell: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var cast: CastController
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Altura medida da mini barra da transmissão (o `--castbar` do web).
    @State private var castBarHeight: CGFloat = 0

    var body: some View {
        ZStack {
            ZStack {
                TabStack(tab: .inicio, path: $router.homePath) { HomeView() }
                TabStack(tab: .buscar, path: $router.searchPath) { SearchView() }
                TabStack(tab: .lista, path: $router.listPath) { MyListView() }
                TabStack(tab: .canal, path: $router.canalPath) { CanalView() }
                TabStack(tab: .comunidade, path: $router.comunidadePath) { ComunidadeView() }
            }
            .environment(\.metrics, pageMetrics)
            .accessibilityHidden(cast.controllerOpen)
            // Toque fora fecha o menu do avatar sem engolir o toque (o link/cartão tocado
            // abre do mesmo jeito) e a página continua rolando com o menu aberto, como no web.
            .simultaneousGesture(TapGesture().onEnded { closeAvatarMenu() })

            TopBar()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(.container, edges: .top)
                .accessibilityHidden(cast.controllerOpen)
                .zIndex(20)

            // Mini barra da transmissão (Chromecast): logo acima da barra de abas.
            if let info = cast.bar {
                CastMiniBar(info: info)
                    .background(
                        GeometryReader { g in
                            Color.clear
                                .onAppear { castBarHeight = g.size.height }
                                .onChange(of: g.size.height) { _, h in castBarHeight = h }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, metrics.tabBarBottom + 70)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .ignoresSafeArea(.keyboard)
                    .simultaneousGesture(TapGesture().onEnded { closeAvatarMenu() })
                    .accessibilityHidden(cast.controllerOpen)
                    .transition(.opacity)
                    .zIndex(25)
            }

            TabBar()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, metrics.tabBarBottom)
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard)
                .simultaneousGesture(TapGesture().onEnded { closeAvatarMenu() })
                .accessibilityHidden(cast.controllerOpen)
                .zIndex(20)

            if router.isAvatarMenuOpen {
                AvatarMenu()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .ignoresSafeArea(.container, edges: .top)
                    .zIndex(31)
            }

            // Controle da TV em tela cheia (sobe da mini barra). Fica abaixo do toast.
            if cast.controllerOpen, let info = cast.bar {
                CastControllerView(info: info)
                    .ignoresSafeArea()
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(40)
            }
        }
        .animation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.otaEase(0.42), value: cast.controllerOpen)
    }

    /// Métricas das páginas: com a barra da TV à vista, o fim do conteúdo sobe acima dela.
    private var pageMetrics: ScreenMetrics {
        var m = metrics
        m.castBar = cast.bar != nil ? max(castBarHeight, 1) : 0
        return m
    }

    private func closeAvatarMenu() {
        if router.isAvatarMenuOpen {
            router.isAvatarMenuOpen = false
        }
    }
}

/// Uma aba: NavigationStack sem barra do sistema, com Detalhe e Grade como destinos.
private struct TabStack<Root: View>: View {
    let tab: AppTab
    @Binding var path: [Route]
    let root: Root

    @EnvironmentObject private var router: Router
    /// Zoom do cartaz para a página do filme (telas.md §2.15), um por aba.
    @Namespace private var zoomNamespace

    init(tab: AppTab, path: Binding<[Route]>, @ViewBuilder root: () -> Root) {
        self.tab = tab
        self._path = path
        self.root = root()
    }

    var body: some View {
        let active = router.tab == tab
        NavigationStack(path: $path) {
            root
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.breu.ignoresSafeArea())
                .environment(\.pageIsRoot, true)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    destination(route)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.breu.ignoresSafeArea())
                        .environment(\.pageIsRoot, false)
                        .toolbar(.hidden, for: .navigationBar)
                }
        }
        .environment(\.pageTab, tab)
        .environment(\.posterZoomNamespace, zoomNamespace)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(active)
        .accessibilityHidden(!active)
        .zIndex(active ? 1 : 0)
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .movie(let id):
            DetailView(itemId: id)
                .posterZoomDestination(sourceID: router.zoomSource(for: id), in: zoomNamespace)
        case .series(let id):
            SeriesView(seriesId: id)
        case .grid(let kind):
            GridView(kind: kind)
        case .diario:
            DiarioView()
        case .falas:
            FalasView()
        case .pedidos:
            PedidosView()
        case .comunidade:
            ComunidadeView()
        case .pessoa(let uid):
            ComunidadePerfilView(uid: uid)
        case .resenha(let chave, let uid):
            ComunidadeResenhaView(chave: chave, uid: uid)
        case .resenhasFilme(let chave):
            ComunidadeResenhasFilmeView(chave: chave)
        case .lista(let id):
            ComunidadeListaView(listaId: id)
        case .avisos:
            ComunidadeAvisosView()
        case .painel:
            PainelView()
        case .dublagens:
            FeitoEmCasaView()
        case .dublagem(let id, let tela):
            DublagemPagina(id: id, tela: tela)
        case .bolao(let chave):
            BolaoView(chave: chave)
        }
    }
}
