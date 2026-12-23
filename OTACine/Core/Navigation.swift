import SwiftUI
import UIKit

// MARK: - Abas e rotas

/// As cinco abas da barra (não use o nome `Tab`: conflita com o SwiftUI do iOS 18). Canal e
/// Comunidade só aparecem com a API da casa (`TabBar`).
enum AppTab: String, CaseIterable, Hashable, Sendable {
    case inicio
    case canal
    case buscar
    case lista
    case comunidade

    /// Rótulo da barra de abas.
    var title: String {
        switch self {
        case .inicio: return "Início"
        case .canal: return "Canal"
        case .buscar: return "Buscar"
        case .lista: return "Minha lista"
        case .comunidade: return "Comunidade"
        }
    }

    var glyph: OTAGlyph {
        switch self {
        case .inicio: return .home
        case .canal: return .tv
        case .buscar: return .search
        case .lista: return .bookmark
        case .comunidade: return .peopleTab
        }
    }
}

/// Páginas empilhadas dentro de uma aba (`#/filme/{id}`, `#/todos`, `#/genero/{g}`, `#/colecao/{key}`).
enum Route: Hashable, Sendable {
    case movie(id: String)
    /// Página da série (`#/serie/{id}`, spec/telas.md T9).
    case series(id: String)
    case grid(GridKind)
    /// "Meu diário" (spec/recursos.md §5.2).
    case diario
    /// "Caderno de falas" (spec/recursos.md §6).
    case falas
    /// "Pedir um filme" / "Pedidos (3)" (spec/recursos.md §9.1).
    case pedidos
    /// Comunidade, o feed com "Atividade" e "Listas" (spec/recursos.md §11.4).
    case comunidade
    /// Perfil de uma pessoa da Comunidade.
    case pessoa(uid: String)
    /// Resenha de uma pessoa para um filme (`chave` do filme, §0.1).
    case resenha(chave: String, uid: String)
    /// Todas as resenhas de um filme ("Ver todas" do Detalhe).
    case resenhasFilme(chave: String)
    /// Uma lista da Comunidade.
    case lista(id: String)
    /// Avisos da Comunidade (curtidas, comentários, respostas).
    case avisos
    /// Painel do admin (`#/painel`, spec/recursos.md §12).
    case painel
    /// "Feito em casa": as dublagens e os bolões (`#/dublagens`, spec/recursos.md §14).
    case dublagens
    /// Uma dublagem: a cena, o roteiro ou a gravação (`#/dublagem/<id>[/falas|/gravar]`).
    case dublagem(id: String, tela: DublagemTela)
    /// Bolão de um filme (`#/bolao/<chave>`, spec/recursos.md §15).
    case bolao(chave: String)
}

/// Qual tela de uma dublagem está aberta.
enum DublagemTela: String, Hashable, Sendable {
    case cena
    case falas
    case gravar
}

// MARK: - Router

/// Navegação: aba selecionada, uma pilha por aba, consulta da busca, menu do avatar
/// e o sinal de "voltar ao topo". Troca de página sem a animação de empurrar do iOS
/// (a página nova faz o fade de 0,45 s com `.otaPageFadeIn()`, como no web).
@MainActor
final class Router: ObservableObject {
    @Published var tab: AppTab = .inicio
    @Published var homePath: [Route] = []
    @Published var searchPath: [Route] = []
    @Published var listPath: [Route] = []
    @Published var canalPath: [Route] = []
    @Published var comunidadePath: [Route] = []
    /// Texto da busca (`lastQuery` do web): sobrevive à navegação; some ao sair/entrar.
    @Published var searchQuery: String = ""
    /// Menu do avatar aberto.
    @Published var isAvatarMenuOpen: Bool = false
    /// Incrementa quando o usuário toca de novo na aba ativa já na raiz:
    /// a tela raiz daquela aba deve rolar para o topo (OTAScrollView já faz isso).
    @Published private(set) var scrollToTopTick: [AppTab: Int] = [:]
    /// Incrementa quando o usuário toca de novo em Buscar já na raiz e no topo:
    /// a SearchView foca o campo (abre o teclado).
    @Published private(set) var searchFocusTick: Int = 0
    /// O campo de busca está com foco (a SearchView mantém). Não é publicado: só a
    /// atualização silenciosa lê.
    var isSearchFocused = false
    /// Rolagem das páginas (ligado pelo AppState), para saber se Buscar já está no topo.
    weak var chrome: ChromeState?

    func path(for tab: AppTab) -> [Route] {
        switch tab {
        case .inicio: return homePath
        case .buscar: return searchPath
        case .lista: return listPath
        case .canal: return canalPath
        case .comunidade: return comunidadePath
        }
    }

    /// Pilha da aba atual.
    var currentPath: [Route] { path(for: tab) }
    /// Página no topo da aba atual (nil = raiz da aba).
    var currentRoute: Route? { currentPath.last }
    /// A barra do topo mostra o botão voltar (e esconde a marca) em Detalhe e Grade.
    var showsBackButton: Bool { currentRoute != nil }
    /// Aba destacada na barra: só quando a aba está na raiz (no Detalhe/Grade nenhuma fica acesa).
    var highlightedTab: AppTab? { currentPath.isEmpty ? tab : nil }

    func topTick(for tab: AppTab) -> Int { scrollToTopTick[tab] ?? 0 }

    private func setPath(_ path: [Route], for tab: AppTab) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            switch tab {
            case .inicio: homePath = path
            case .buscar: searchPath = path
            case .lista: listPath = path
            case .canal: canalPath = path
            case .comunidade: comunidadePath = path
            }
        }
    }

    /// Toque numa aba da barra. As abas do web são links para as rotas raiz (`#/`, `#/buscar`,
    /// `#/lista`): outra aba abre sempre a raiz dela (a pilha antiga é descartada; a rolagem
    /// da raiz fica guardada). A mesma aba com páginas empilhadas: volta para a raiz.
    /// A mesma aba já na raiz: rola ao topo; em Buscar já no topo (< 10 pt), foca o campo.
    func select(_ newTab: AppTab) {
        isAvatarMenuOpen = false
        if newTab != tab {
            if !path(for: newTab).isEmpty {
                setPath([], for: newTab)
            }
            tab = newTab
            return
        }
        if !path(for: newTab).isEmpty {
            setPath([], for: newTab)
        } else if newTab == .buscar, chrome?.isNearTop(.buscar) ?? true {
            searchFocusTick += 1
        } else {
            scrollToTopTick[newTab, default: 0] += 1
        }
    }

    /// Vai para a raiz de uma aba (links "#/", "#/lista", "#/buscar").
    func showRoot(_ target: AppTab) {
        isAvatarMenuOpen = false
        tab = target
        setPath([], for: target)
    }

    /// Início na raiz (marca do topo/rodapé fora da Início, "Voltar ao início", "Explorar filmes").
    func goHome() {
        showRoot(.inicio)
    }

    /// Empilha uma página na aba atual.
    func push(_ route: Route) {
        isAvatarMenuOpen = false
        // A Comunidade é uma aba (layout novo): o caminho antigo leva à raiz dela.
        if route == .comunidade {
            showRoot(.comunidade)
            return
        }
        setPath(currentPath + [route], for: tab)
    }

    /// Diz se um Id é de série/episódio/temporada conhecido em memória e qual página de série abrir
    /// (o AppState liga a `LibraryStore.libraryItem(id:)?.seriesPageId`).
    var seriesPageFor: ((String) -> String?)?

    /// Abre o Detalhe de um filme na aba atual. Id de série ou de episódio que já está em memória
    /// abre a página da série; os outros o Detalhe resolve depois de carregar
    /// (`redirectMovieToSeries`, o `location.replace` do web).
    func openMovie(_ id: String) {
        if let sid = seriesPageFor?(id) {
            push(.series(id: sid))
            return
        }
        zoomSources[id] = nil
        push(.movie(id: id))
    }

    /// Origem do zoom do cartaz por filme (telas.md §2.15); só o cartaz tocado grava.
    private var zoomSources: [String: String] = [:]

    /// A origem do zoom da página `.movie(id)` (nil = a página entra sem zoom).
    func zoomSource(for movieId: String) -> String? {
        zoomSources[movieId]
    }

    /// Toque num cartaz de filme com o zoom ligado (iOS 18+, sem Reduzir movimento): empilha
    /// com animação, e a página cresce a partir do cartaz `sourceID`. Série/episódio e os
    /// aparelhos sem o zoom seguem o caminho de sempre (`openItem`, sem animação).
    func openMovieFromPoster(_ item: BaseItem, sourceID: String) {
        guard PosterZoom.isSupported, item.seriesPageId == nil, seriesPageFor?(item.id) == nil else {
            openItem(item)
            return
        }
        isAvatarMenuOpen = false
        zoomSources[item.id] = sourceID
        let p = currentPath + [.movie(id: item.id)]
        switch tab {
        case .inicio: homePath = p
        case .buscar: searchPath = p
        case .lista: listPath = p
        case .canal: canalPath = p
        case .comunidade: comunidadePath = p
        }
    }

    /// Abre a página da série na aba atual (`#/serie/{id}`).
    func openSeries(_ id: String) {
        push(.series(id: id))
    }

    /// Cartaz/resultado de qualquer tipo (`hrefOf(m)` do web): série → a página dela; episódio ou
    /// temporada → a página da série; filme → o Detalhe.
    func openItem(_ item: BaseItem) {
        if let sid = item.seriesPageId {
            push(.series(id: sid))
        } else {
            openMovie(item.id)
        }
    }

    /// `#/serie/{id}` que não era série (filme, ou episódio/temporada de outra série): troca a
    /// página `.series(id)` da pilha de `tab` por `route`, sem empilhar (o
    /// `location.replace(hrefOf(m))` do web na página da série).
    func replaceSeriesRoute(seriesId: String, with route: Route, in tab: AppTab) {
        var p = path(for: tab)
        guard let i = p.lastIndex(of: .series(id: seriesId)) else { return }
        p[i] = route
        setPath(p, for: tab)
    }

    /// `#/filme/{id}` que era série ou episódio: troca a página `.movie(id)` da pilha de `tab` pela
    /// da série, sem empilhar (o `location.replace(hrefOf(m))` do web).
    func redirectMovieToSeries(movieId: String, seriesId: String, in tab: AppTab) {
        var p = path(for: tab)
        guard let i = p.lastIndex(of: .movie(id: movieId)) else { return }
        p[i] = .series(id: seriesId)
        setPath(p, for: tab)
    }

    /// Abre uma página em grade na aba atual.
    func openGrid(_ kind: GridKind) {
        push(.grid(kind))
    }

    /// Botão voltar da barra do topo: desempilha; na raiz vai para a Início.
    func back() {
        isAvatarMenuOpen = false
        var p = currentPath
        if p.isEmpty {
            goHome()
            return
        }
        p.removeLast()
        setPath(p, for: tab)
    }

    /// `advance()` do player: se a página do topo é a de um filme, ela passa a ser a do
    /// próximo, sem empilhar (o `history.replaceState('#/filme/<próximo>')` do web).
    func replaceTopMovie(with id: String) {
        var p = currentPath
        guard let last = p.last, case .movie(let old) = last, old != id else { return }
        p[p.count - 1] = .movie(id: id)
        setPath(p, for: tab)
    }

    /// Toque numa pessoa do elenco: põe o nome na busca e abre Buscar na raiz.
    func searchFor(_ text: String) {
        searchQuery = text
        showRoot(.buscar)
    }

    /// Volta tudo ao estado inicial (ao sair e ao entrar). A consulta da busca é apagada
    /// (`forgetPerson()` do web: a última busca é de quem estava logado).
    func reset() {
        isAvatarMenuOpen = false
        searchQuery = ""
        isSearchFocused = false
        tab = .inicio
        setPath([], for: .inicio)
        setPath([], for: .buscar)
        setPath([], for: .lista)
        setPath([], for: .canal)
        setPath([], for: .comunidade)
    }

    /// Troca a página do topo da aba atual sem empilhar (ex.: do roteiro para a gravação).
    func replaceTop(with route: Route) {
        var p = currentPath
        if p.isEmpty { push(route); return }
        p[p.count - 1] = route
        setPath(p, for: tab)
    }
}

// MARK: - Estado da barra do topo (transparente × sólida)

/// Se a página visível de cada aba já rolou mais de 40 pt. Separado do Router para que
/// rolar a tela não redesenhe quem observa a navegação. A OTAScrollView atualiza sozinha.
@MainActor
final class ChromeState: ObservableObject {
    @Published private(set) var solid: [AppTab: Bool] = [:]

    func isSolid(_ tab: AppTab) -> Bool { solid[tab] ?? false }

    /// Cor ambiente (telas.md §2.15) por página (`AmbientKey`): a raiz da Início e cada filme.
    @Published private(set) var tints: [String: AmbientRGB] = [:]

    func setTint(_ tint: AmbientRGB?, key: String) {
        if tints[key] != tint { tints[key] = tint }
    }

    /// A cor da página no topo da aba (nil = breu).
    func tint(for tab: AppTab, route: Route?) -> AmbientRGB? {
        guard let key = AmbientKey.make(tab: tab, route: route) else { return nil }
        return tints[key]
    }

    func setSolid(_ value: Bool, for tab: AppTab) {
        if (solid[tab] ?? false) != value || solid[tab] == nil {
            solid[tab] = value
        }
    }

    /// Raiz de cada aba rolada menos de 10 pt (não publicado: só o toque na aba lê).
    private var nearTop: [AppTab: Bool] = [:]

    func isNearTop(_ tab: AppTab) -> Bool { nearTop[tab] ?? true }

    func setNearTop(_ value: Bool, for tab: AppTab) {
        nearTop[tab] = value
    }
}

// MARK: - Ambiente da página

private struct PageTabKey: EnvironmentKey {
    static let defaultValue: AppTab = .inicio
}

private struct PageIsRootKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    /// Aba à qual a página pertence (o RootView define).
    var pageTab: AppTab {
        get { self[PageTabKey.self] }
        set { self[PageTabKey.self] = newValue }
    }

    /// A página é a raiz da aba (Início, Buscar, Minha lista) e não um Detalhe/Grade empilhado.
    var pageIsRoot: Bool {
        get { self[PageIsRootKey.self] }
        set { self[PageIsRootKey.self] = newValue }
    }
}

// MARK: - ScrollView padrão das páginas

/// Nome do espaço de coordenadas da rolagem da página (o parallax do topo lê a rolagem nele).
enum OTAPageScroll {
    static let space = "ota.page.scroll"
}

/// ScrollView vertical de página. Use como raiz rolável de TODA tela (Home, Detalhe, Buscar,
/// Minha lista, Grade). Ela:
/// - ignora a área segura (o conteúdo começa no topo da tela, sob a status bar; use
///   `metrics.safeTop` / `metrics.contentBottomPadding` para os paddings do web);
/// - informa a barra do topo quando passou de 40 pt (fica sólida);
/// - na raiz da aba, rola ao topo quando a aba ativa é tocada de novo.
struct OTAScrollView<Content: View>: View {
    private let content: Content
    private let showsIndicators: Bool

    @Environment(\.pageTab) private var tab
    @Environment(\.pageIsRoot) private var isRoot
    @EnvironmentObject private var chrome: ChromeState
    @EnvironmentObject private var router: Router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var solid = false

    private let spaceName = OTAPageScroll.space
    private let topID = "ota.page.top"

    init(showsIndicators: Bool = true, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.showsIndicators = showsIndicators
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id(topID)
                        .background(
                            GeometryReader { g in
                                let offset = -g.frame(in: .named(spaceName)).minY
                                Color.clear
                                    .onChange(of: offset > 40, initial: true) { _, isSolid in
                                        update(isSolid)
                                    }
                                    .onChange(of: offset < 10, initial: true) { _, atTop in
                                        if isRoot { chrome.setNearTop(atTop, for: tab) }
                                    }
                            }
                        )
                    content
                }
                .background {
                    if DemoMode.isActive {
                        // Capturas: deixa o modo demo achar esta rolagem (OTADemoScroll).
                        DemoScrollProbe(tab: tab, isRoot: isRoot)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .coordinateSpace(name: spaceName)
            .ignoresSafeArea(.container, edges: .all)
            .onAppear {
                chrome.setSolid(solid, for: tab)
            }
            .onChange(of: router.topTick(for: tab)) { _, _ in
                guard isRoot else { return }
                // Sem animação com Reduzir Movimento (home.md H5).
                if reduceMotion {
                    proxy.scrollTo(topID, anchor: .top)
                } else {
                    withAnimation(.otaEase(0.5)) {
                        proxy.scrollTo(topID, anchor: .top)
                    }
                }
            }
        }
    }

    private func update(_ isSolid: Bool) {
        if solid != isSolid { solid = isSolid }
        chrome.setSolid(isSolid, for: tab)
    }
}

// MARK: - Orientação (o app fica em retrato; o player libera paisagem)

/// Máscara de orientação lida pelo AppDelegate. Sem isolamento de ator de propósito.
final class OrientationLock: @unchecked Sendable {
    static let shared = OrientationLock()
    var mask: UIInterfaceOrientationMask = DemoMode.config?.orientationMask ?? .portrait
}

@MainActor
enum OrientationController {
    /// Libera retrato + paisagem (player aberto) ou volta a só retrato (forçando a rotação).
    static func allowLandscape(_ allow: Bool) {
        if allow {
            apply(mask: .allButUpsideDown, request: .allButUpsideDown)
        } else {
            apply(mask: .portrait, request: .portrait)
        }
    }

    /// Gira a tela para uma orientação (ex.: o botão "Tela cheia" do player pede `.landscapeRight`).
    /// A máscara continua liberando as outras, então o usuário pode girar de volta.
    static func rotate(to orientation: UIInterfaceOrientationMask) {
        apply(mask: OrientationLock.shared.mask, request: orientation)
    }

    /// Modo demo: pede a orientação de `-OTADemoOrientation` (§3.7). Chamado a cada abertura.
    static func applyDemoOrientation() {
        guard let demo = DemoMode.config else { return }
        apply(mask: demo.orientationMask, request: demo.orientationMask)
    }

    private static func apply(mask: UIInterfaceOrientationMask, request: UIInterfaceOrientationMask) {
        var mask = mask
        var request = request
        if let demo = DemoMode.config {
            // Capturas: a orientação fica presa na pedida pelos argumentos, inclusive no player.
            mask = demo.orientationMask
            request = demo.orientationMask
        }
        OrientationLock.shared.mask = mask
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: request)) { _ in }
    }
}

/// Delegate só para a máscara de orientação.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Google Cast: o contexto precisa existir logo no lançamento (spec/cast.md).
        CastSDK.configureIfNeeded()
        return true
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.shared.mask
    }
}
