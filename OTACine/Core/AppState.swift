import SwiftUI
import UIKit
import Combine
import AVFoundation

// MARK: - Textos fixos (exatamente como no web)

enum OTAStrings {
    static let addedToList = "Adicionado à Minha lista"
    static let removedFromList = "Removido da Minha lista"
    static let favoriteFailed = "Não consegui atualizar a Minha lista."
    static let sessionExpired = "Sua sessão expirou. Entre de novo."
    static let refreshStarted = "Procurando filmes novos no Time Capsule…"
    static let refreshAdminOnly = "Só a conta de administrador pode procurar filmes novos."
    static let cantOpenMovie = "Não consegui abrir este filme."
    static let noVideoFile = "Este filme não tem arquivo de vídeo."
    static let playerAudioFailed = "Não consegui carregar o tocador para esse áudio."
    static let videoFailed = "O vídeo não carregou. Veja se o Time Capsule está ligado."
    static let pipFailed = "Não consegui ativar a imagem em imagem."
    static let loginWrong = "Usuário ou senha incorretos."
    static let loginOffline = "O Jellyfin não respondeu. Confira se ele está aberto neste PC."
    static let markedSeen = "Marcado como visto"
    static let markedUnseen = "Marcado como não visto"
    static let removedFromContinue = "Removido de Continue assistindo"
    static let updateFailed = "Não consegui atualizar."
    static let closeMovieFirst = "Feche o filme antes."
    static let undo = "Desfazer"
    /// Série sem episódio (tocar a série, chamar para a série; spec/telas.md T12).
    static let seriesNoEpisodes = "Esta série ainda não tem episódios."
    /// Sessão a dois: a troca da fila para o próximo episódio falhou (sessao.js `requestNext`).
    static let nextEpisodeFailed = "Não consegui passar para o próximo episódio."
}

/// Valores padrão (sem isolamento de ator, podem ser usados em qualquer lugar).
enum OTADefaults {
    /// Endereço do servidor sugerido no primeiro login.
    static let server = "https://otavio.tail8b52f8.ts.net:7443/jf"
}

/// Durações dos toasts em milissegundos (telas.md §8 e home.md H2).
enum ToastDuration {
    static let standard = 3600
    static let favorite = 2200
    /// Toast com ação ("Desfazer") no toque.
    static let action = 6000
    /// A saída (fade com 6 pt para cima) começa este tanto antes do fim.
    static let exit = 250
    /// Depois de soltar o dedo, o tempo recomeça com max(isto, duração / 2).
    static let resumeMinimum = 2500
}

// MARK: - Toasts

/// Um toast global; um novo substitui o atual (sem fila). Pode ter um botão de ação
/// ("Desfazer", home.md H2): dura 6 s, pausa enquanto o dedo (ou o VoiceOver) está em cima
/// e recomeça com max(2,5 s, duração/2) ao soltar. A saída começa 250 ms antes do fim
/// (`leaving`: fade com 6 pt para cima; instantânea com Reduzir Movimento).
@MainActor
final class ToastCenter: ObservableObject {
    struct Toast: Identifiable, Equatable {
        let id: UUID
        let text: String
        let duration: Int
        /// Rótulo do botão ("Desfazer"); nil = toast só de texto.
        let actionLabel: String?

        var hasAction: Bool { actionLabel != nil }
    }

    /// Toast visível (nil = nenhum).
    @Published private(set) var current: Toast?
    /// Incrementa só quando um toast aparece sem outro na tela: a animação de entrada
    /// (`toast-in .4s spring`) roda nessa hora; trocar o texto de um toast visível não anima.
    @Published private(set) var entrance: Int = 0
    /// Fase de saída (`.is-out`): os últimos 250 ms antes de sumir.
    @Published private(set) var leaving = false

    /// Pedido de foco do VoiceOver depois do "Desfazer" (home.md H2): o botão que mostrou o
    /// toast (olho, ＋, "Tirar de Continue assistindo"), senão o play do filme. As views
    /// marcadas com `.toastFocusTarget(_:)` atendem quando a chave é a delas.
    struct FocusRequest: Equatable {
        let id: UUID
        let key: String
    }

    @Published private(set) var focusRequest: FocusRequest?

    private var hideTask: Task<Void, Never>?
    private var exitTask: Task<Void, Never>?
    private var action: (() -> Void)?
    private var paused = false
    /// Chaves de foco do toast atual: a origem e a reserva (o play do filme).
    private var focusOrigin: String?
    private var focusFallback: String?
    /// Alvos de foco na tela agora (contagem por chave).
    private var focusTargets: [String: Int] = [:]

    /// Há um toast com ação na tela (a atualização silenciosa espera).
    var showsAction: Bool { current?.hasAction == true }

    /// Mostra um toast por `duration` ms (padrão 3600; favoritos 2200).
    func show(_ text: String, duration: Int = ToastDuration.standard) {
        present(text, duration: duration, label: nil, action: nil, origin: nil, fallback: nil)
    }

    /// Toast com botão de ação (padrão "Desfazer", 6000 ms). Tocar no botão esconde o toast
    /// na hora e roda `action`; depois o foco do VoiceOver volta para `origin` (ou `fallback`).
    func show(_ text: String, actionLabel: String = OTAStrings.undo,
              duration: Int = ToastDuration.action,
              origin: String? = nil, fallback: String? = nil,
              action: @escaping () -> Void) {
        present(text, duration: duration, label: actionLabel, action: action, origin: origin, fallback: fallback)
    }

    private func present(_ text: String, duration: Int, label: String?, action: (() -> Void)?,
                         origin: String?, fallback: String?) {
        if current == nil { entrance += 1 }
        self.action = action
        focusOrigin = origin
        focusFallback = fallback
        paused = false
        current = Toast(id: UUID(), text: text, duration: duration, actionLabel: label)
        schedule(duration)
    }

    /// Uma view com `.toastFocusTarget(key)` apareceu.
    func registerFocusTarget(_ key: String) {
        focusTargets[key, default: 0] += 1
    }

    /// Uma view com `.toastFocusTarget(key)` sumiu.
    func unregisterFocusTarget(_ key: String) {
        let n = (focusTargets[key] ?? 0) - 1
        focusTargets[key] = n > 0 ? n : nil
    }

    private func schedule(_ duration: Int) {
        cancelTimers()
        if leaving { leaving = false }
        let total = max(0, duration)
        let outAt = UInt64(max(0, total - ToastDuration.exit)) * 1_000_000
        let hideAt = UInt64(total) * 1_000_000
        exitTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: outAt)
            if Task.isCancelled { return }
            self?.leaving = true
        }
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: hideAt)
            if Task.isCancelled { return }
            self?.finish()
        }
    }

    private func cancelTimers() {
        hideTask?.cancel()
        exitTask?.cancel()
        hideTask = nil
        exitTask = nil
    }

    private func finish() {
        cancelTimers()
        current = nil
        action = nil
        focusOrigin = nil
        focusFallback = nil
        leaving = false
        paused = false
    }

    /// Dedo (ou foco do VoiceOver) em cima do toast: o tempo para e a saída é desfeita.
    func pause() {
        guard current != nil, !paused else { return }
        paused = true
        cancelTimers()
        if leaving { leaving = false }
    }

    /// Soltou: recomeça com max(2500, duração/2) ms.
    func resume() {
        guard let toast = current, paused else { return }
        paused = false
        schedule(max(ToastDuration.resumeMinimum, toast.duration / 2))
    }

    /// Botão "Desfazer": some na hora (sem a saída), roda a ação e devolve o foco do VoiceOver
    /// ao botão que mostrou o toast (senão ao play do filme).
    func performAction() {
        guard current != nil, let fn = action else { return }
        let target = [focusOrigin, focusFallback].compactMap { $0 }
            .first { (focusTargets[$0] ?? 0) > 0 }
        finish()
        fn()
        if let target {
            focusRequest = FocusRequest(id: UUID(), key: target)
        }
    }

    func hide() {
        finish()
    }

    /// Foco do VoiceOver fora do toast (o player fechou: volta ao botão que o abriu). Usa o
    /// primeiro alvo da lista que está na tela; sem nenhum, o VoiceOver decide sozinho.
    func requestFocus(_ keys: [String]) {
        guard let key = keys.first(where: { (focusTargets[$0] ?? 0) > 0 }) else { return }
        focusRequest = FocusRequest(id: UUID(), key: key)
    }
}

/// Chaves de foco para depois do "Desfazer" (`ToastCenter.FocusRequest`).
enum ToastFocus {
    static func seen(_ id: String) -> String { "seen:\(id)" }
    static func favorite(_ id: String) -> String { "fav:\(id)" }
    static func unresume(_ id: String) -> String { "unresume:\(id)" }
    /// Reserva: o botão Assistir/Continuar do filme.
    static func play(_ id: String) -> String { "play:\(id)" }
    /// Botões que abrem o player (o foco volta para eles quando o player fecha).
    static func fromStart(_ id: String) -> String { "fromstart:\(id)" }
    static func hero(_ id: String) -> String { "hero:\(id)" }
    static func upNext(_ id: String) -> String { "upnext:\(id)" }
    static func collection(_ key: String) -> String { "colcta:\(key)" }
}

// MARK: - Sessão

@MainActor
final class SessionStore: ObservableObject {
    struct User: Equatable, Sendable {
        let id: String
        let name: String
        /// nil = desconhecido (sessão antiga, sem o dado salvo): mantém o comportamento de
        /// administrador; false = convidada (home.md H6).
        let isAdmin: Bool?
    }

    /// Endereço do servidor (o campo do login pode editar). Já vem com o salvo ou o padrão.
    @Published var serverURL: String
    @Published private(set) var user: User?
    /// Cliente com token. nil = deslogado.
    @Published private(set) var client: JellyfinClient?

    let deviceId: String

    /// Modo demo (capturas): o login automático ainda está em andamento (o RootView mostra
    /// só o fundo em vez do Login).
    @Published var demoAutoLoginPending = false
    /// Modo demo: erro do login automático, para o Login mostrar na linha de erro.
    @Published var pendingLoginError: String?
    /// Modo demo: usuário e senha do login automático que falhou, para o formulário mostrar
    /// os campos preenchidos como no web depois de um erro.
    var pendingLoginUser: String?
    var pendingLoginPassword: String?

    /// Modo demo: nada de Keychain nem UserDefaults (sessão só em memória).
    private let isDemo: Bool

    var isLoggedIn: Bool { client != nil && user != nil }
    var userName: String { user?.name ?? "" }
    /// nil = desconhecido. Para esconder algo da convidada, use `isGuest`.
    var isAdmin: Bool? { user?.isAdmin }
    /// `isAdmin === false` do web: só aí "Procurar filmes novos" some.
    var isGuest: Bool { user?.isAdmin == false }

    /// Ligados pelo AppState.
    var onSignIn: (() -> Void)?
    var onSignOut: ((_ expired: Bool) -> Void)?

    private enum Keys {
        static let server = "server"
        static let userId = "userId"
        static let userName = "userName"
        static let legacyUser = "user"
        static let isAdmin = "isAdmin"
    }

    init() {
        let d = UserDefaults.standard
        if let demo = DemoMode.config {
            // Sessão limpa e não persistente, DeviceId fixo (CONTRACT.md §3.1).
            isDemo = true
            deviceId = "ota-demo-device"
            serverURL = demo.server
            user = nil
            client = nil
            return
        }
        isDemo = false
        deviceId = DeviceIdentity.current
        serverURL = d.string(forKey: Keys.server) ?? OTADefaults.server
        user = nil
        client = nil
        if let token = TokenStore.get(), !token.isEmpty,
           let uid = d.string(forKey: Keys.userId), !uid.isEmpty,
           let base = JellyfinClient.normalizeServer(serverURL) {
            let name = d.string(forKey: Keys.userName) ?? d.string(forKey: Keys.legacyUser) ?? ""
            // `object(forKey:)`: chave ausente → nil (desconhecido), não false.
            user = User(id: uid, name: name, isAdmin: d.object(forKey: Keys.isAdmin) as? Bool)
            client = makeClient(base: base, token: token, userId: uid)
        }
    }

    private func makeClient(base: URL, token: String, userId: String) -> JellyfinClient {
        JellyfinClient(baseURL: base, deviceId: deviceId, token: token, userId: userId, onUnauthorized: { [self] in
            Task { @MainActor in self.expire() }
        })
    }

    /// Entra no Jellyfin. Devolve a mensagem de erro (para a linha de erro do formulário)
    /// ou nil se entrou. Usa `serverURL`.
    func login(username: String, password: String) async -> String? {
        guard let base = JellyfinClient.normalizeServer(serverURL) else { return OTAStrings.loginOffline }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let anonymous = JellyfinClient(baseURL: base, deviceId: deviceId)
        do {
            let auth = try await anonymous.authenticate(username: name, password: password)
            let isAdmin = auth.user.policy?.isAdministrator ?? false
            if !isDemo {
                TokenStore.set(auth.accessToken)
                let d = UserDefaults.standard
                d.set(base.absoluteString, forKey: Keys.server)
                d.set(auth.user.id, forKey: Keys.userId)
                d.set(auth.user.name, forKey: Keys.userName)
                d.set(isAdmin, forKey: Keys.isAdmin)
            }
            serverURL = base.absoluteString
            user = User(id: auth.user.id, name: auth.user.name, isAdmin: isAdmin)
            client = makeClient(base: base, token: auth.accessToken, userId: auth.user.id)
            onSignIn?()
            return nil
        } catch let error as JellyfinError {
            if error == .unauthorized || error.statusCode == 400 { return OTAStrings.loginWrong }
            return OTAStrings.loginOffline
        } catch {
            return OTAStrings.loginOffline
        }
    }

    /// "Sair": POST /Sessions/Logout (sem esperar), limpa tudo e volta ao Login.
    func logout() {
        guard isLoggedIn else { return }
        let old = client?.withoutUnauthorizedHandler()
        Task { await old?.logout() }
        clear()
        onSignOut?(false)
    }

    /// 401 com sessão aberta: limpa e volta ao Login com o toast "Sua sessão expirou…".
    func expire() {
        guard isLoggedIn else { return }
        clear()
        onSignOut?(true)
    }

    private func clear() {
        if !isDemo {
            TokenStore.set(nil)
            UserDefaults.standard.removeObject(forKey: Keys.userId)
            UserDefaults.standard.removeObject(forKey: Keys.isAdmin)
        }
        user = nil
        client = nil
    }
}

// MARK: - Biblioteca

/// O que as telas que dependem da lista de filmes devem mostrar.
enum LibraryState: Equatable {
    /// Carregando pela primeira vez: esqueleto.
    case loading
    /// Falhou sem nada em cache: cartão "O servidor está dormindo".
    case failed
    /// Carregou e não há filmes (Início mostra "Sessão em breve").
    case empty
    /// Há filmes.
    case ready
}

/// Lista de filmes em memória (a mesma chamada alimenta Início, Buscar, Minha lista e grades)
/// e tudo que deriva dela. Recarregar mantém o conteúdo antigo na tela até chegar o novo.
@MainActor
final class LibraryStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, failed }

    /// Filmes na ordem do servidor (DateCreated decrescente). O UserData de visto/posição é
    /// atualizado no lugar depois de "Marcar como visto", "Tirar de Continue assistindo" e
    /// "Desfazer"; o favorito otimista fica à parte (use `isFavorite`).
    @Published private(set) var movies: [BaseItem] = []
    @Published private(set) var phase: Phase = .idle
    /// Incrementa a cada carga bem-sucedida (após fechar o player, após "Procurar filmes novos"…)
    /// e a cada mudança de visto/posição feita aqui. O Detalhe recarrega o item quando isso muda.
    @Published private(set) var revision: Int = 0
    /// Favoritos trocados neste app desde a última carga (otimistas e confirmados).
    @Published private(set) var favoriteOverrides: [String: Bool] = [:]
    /// UserData aplicado neste app desde a última carga (visto, tirar de Continue, desfazer),
    /// para quem guarda uma cópia própria do filme (o Detalhe) usar `patched(_:)`.
    @Published private(set) var userDataOverrides: [String: UserItemData] = [:]
    /// Pintura otimista do botão de visto enquanto a chamada não volta.
    @Published private(set) var seenOverrides: [String: Bool] = [:]
    /// "Todos os filmes": A–Z/Recentes e "Não vistos" (`cine.todos`).
    @Published private(set) var todosOptions: TodosOptions = LocalPrefs.todos

    // Derivados (home.md §4.1 e §5.3)
    @Published private(set) var featured: [BaseItem] = []
    /// Só os filmes em andamento (a fileira completa, com o "Próximo filme", é `continueEntries`).
    @Published private(set) var continueWatching: [BaseItem] = []
    /// "Continue assistindo" com o "Próximo filme" das sagas (home.md H10).
    @Published private(set) var continueEntries: [ContinueEntry] = []
    @Published private(set) var myList: [BaseItem] = []
    @Published private(set) var collections: [MovieCollection] = []
    @Published private(set) var recentlyAdded: [BaseItem] = []
    @Published private(set) var genreRows: [GenreGroup] = []
    /// Todos os gêneros (para "Navegar por gênero" na Buscar).
    @Published private(set) var allGenres: [GenreGroup] = []

    // Séries (spec/telas.md T10): carregadas na mesma carga dos filmes. Nada aqui mexe nas
    // prateleiras de filmes; as telas juntam o que precisarem.
    /// Séries na ordem de chegada (DateCreated decrescente), fileira "Séries" da Início.
    @Published private(set) var series: [BaseItem] = []
    /// "Continue assistindo" das séries: um episódio por série (o começado, senão o próximo do
    /// `/Shows/NextUp`), sem as séries escondidas neste aparelho (`cine.tvHide.<userId>`). Para
    /// a ordem junto dos filmes use `continueDate(episode:)`.
    @Published private(set) var tvUpNext: [BaseItem] = []
    /// Minha lista com séries (T10: filmes, depois séries). `myList` continua só com filmes.
    @Published private(set) var myListWithSeries: [BaseItem] = []

    /// Hora da última carga bem-sucedida (a atualização silenciosa espera 5 min).
    private(set) var lastLoadedAt: Date?

    private var indexById: [String: Int] = [:]
    private var haystacks: [String] = []
    private var loadTask: Task<Void, Never>?
    private var silentBusy = false
    /// Lista nova da atualização silenciosa que chegou com a tela já mexida (o `cache.movies =
    /// fresh` do web sem o `route()`): entra na próxima navegação ou quando a tela sossegar.
    /// Visto/tirar/desfazer/favorito feitos depois também são aplicados nela.
    private var pendingFresh: [BaseItem]?
    private var pendingUserId: String?
    /// Séries e "Continue assistindo" das séries que chegaram junto com `pendingFresh`.
    private var pendingSeries: [BaseItem]?
    private var pendingTV: [BaseItem]?
    private var seriesIndexById: [String: Int] = [:]
    private var seriesHaystacks: [String] = []
    private var tvTask: Task<Void, Never>?

    private let session: SessionStore
    private let toasts: ToastCenter

    /// Id do filme aberto no player (o AppState liga). Com o filme tocando, visto/tirar de
    /// Continue/desfazer recusam: o próximo relatório gravaria a posição antiga de volta.
    var playingItemId: () -> String? = { nil }
    /// Filme que este app está transmitindo na TV (o `Cast.cur` do web).
    var castingItemId: () -> String? = { nil }

    /// Atualização silenciosa: só depois de 5 min da última carga.
    static let silentInterval: TimeInterval = 5 * 60

    init(session: SessionStore, toasts: ToastCenter) {
        self.session = session
        self.toasts = toasts
    }

    /// T10: a biblioteca só está vazia quando não há filme **nem** série.
    var state: LibraryState {
        if !movies.isEmpty || !series.isEmpty { return .ready }
        switch phase {
        case .loaded: return .empty
        case .failed: return .failed
        case .idle, .loading: return .loading
        }
    }

    func movie(id: String) -> BaseItem? {
        guard let i = indexById[id], i < movies.count else { return nil }
        return movies[i]
    }

    /// Favorito considerando a troca otimista: override → filme da biblioteca → o próprio item.
    func isFavorite(_ item: BaseItem) -> Bool {
        if let v = favoriteOverrides[item.id] { return v }
        if let m = movie(id: item.id) ?? seriesItem(id: item.id) { return m.isFavorite }
        return item.isFavorite
    }

    func isFavorite(id: String) -> Bool {
        if let v = favoriteOverrides[id] { return v }
        return (movie(id: id) ?? seriesItem(id: id))?.isFavorite ?? false
    }

    /// Uma série da lista pelo Id.
    func seriesItem(id: String) -> BaseItem? {
        guard let i = seriesIndexById[id], i < series.count else { return nil }
        return series[i]
    }

    /// Filme ou série da biblioteca pelo Id (episódios não ficam em memória aqui, só em `tvUpNext`).
    func libraryItem(id: String) -> BaseItem? {
        movie(id: id) ?? seriesItem(id: id) ?? tvUpNext.first(where: { $0.id == id })
    }

    /// Filmes e depois séries (o `C.movies()` do web v35: Nossa lista, listas da Comunidade…).
    var moviesAndSeries: [BaseItem] { movies + series }

    /// UserData mais novo que este app conhece para o filme (ou série/episódio).
    func userData(for item: BaseItem) -> UserItemData? {
        if let ud = userDataOverrides[item.id] { return (item.userData ?? UserItemData()).merging(ud) }
        if let m = movie(id: item.id) ?? seriesItem(id: item.id) { return m.userData ?? item.userData }
        return item.userData
    }

    /// Visto, com a pintura otimista do botão (`aria-pressed` do olho).
    func isPlayed(_ item: BaseItem) -> Bool {
        if let v = seenOverrides[item.id] { return v }
        return userData(for: item)?.played == true
    }

    /// O filme com o UserData mais novo aplicado (para o Detalhe, que guarda a própria cópia).
    func patched(_ item: BaseItem) -> BaseItem {
        guard let ud = userDataOverrides[item.id] else { return item }
        return item.withUserData((item.userData ?? UserItemData()).merging(ud))
    }

    // MARK: Carga

    /// Carrega se ainda não há lista (ou se a última tentativa falhou). Chame no `.task` das telas.
    func ensureLoaded() async {
        if !movies.isEmpty { return }
        if phase == .loaded { return }
        await refresh()
    }

    /// Recarrega do servidor (uma carga por vez; quem chamar junto espera a mesma).
    func refresh() async {
        if let running = loadTask {
            await running.value
            return
        }
        let task = Task { await self.performLoad() }
        loadTask = task
        await task.value
        loadTask = nil
    }

    /// "Invalida o cache e re-renderiza": recarrega em segundo plano mantendo o que está na tela.
    func invalidate() {
        Task { await self.refresh() }
    }

    /// Limpa tudo (logout / troca de usuário).
    func reset() {
        loadTask?.cancel()
        loadTask = nil
        tvTask?.cancel()
        tvTask = nil
        movies = []
        series = []
        tvUpNext = []
        phase = .idle
        favoriteOverrides = [:]
        userDataOverrides = [:]
        seenOverrides = [:]
        lastLoadedAt = nil
        pendingFresh = nil
        pendingUserId = nil
        pendingSeries = nil
        pendingTV = nil
        recompute()
        recomputeSeries()
        revision += 1
    }

    private func performLoad() async {
        guard let client = session.client else { return }
        let userId = client.userId
        if movies.isEmpty && series.isEmpty { phase = .loading }
        do {
            // Séries e o "Continue assistindo" delas vêm na mesma carga (o web pede junto ao
            // desenhar a Início); se falharem, ficam as que já estavam.
            async let seriesList = try? client.series()
            async let tvList = client.tvUpNext()
            let list = try await client.movies()
            let newSeries = await seriesList
            let newTV = await tvList
            guard session.isLoggedIn, session.client?.userId == userId else { return }
            replaceMovies(list, series: newSeries, tv: newTV)
            phase = .loaded
        } catch let error as JellyfinError {
            switch error {
            case .cancelled, .unauthorized, .notLoggedIn:
                if movies.isEmpty { phase = .idle }
            default:
                if movies.isEmpty { phase = .failed }
            }
        } catch {
            if movies.isEmpty { phase = .failed }
        }
    }

    /// `series`/`tv` nil = ficam as que já estavam (a chamada falhou).
    private func replaceMovies(_ list: [BaseItem], series newSeries: [BaseItem]? = nil, tv newTV: [BaseItem]? = nil) {
        movies = list
        if let newSeries { series = newSeries }
        if let newTV { tvUpNext = filterHiddenTV(newTV) }
        favoriteOverrides = [:]
        userDataOverrides = [:]
        seenOverrides = [:]
        lastLoadedAt = Date()
        pendingFresh = nil
        pendingUserId = nil
        pendingSeries = nil
        pendingTV = nil
        recompute()
        recomputeSeries()
        revision += 1
    }

    // MARK: Séries (spec/telas.md T10/T12)

    private func recomputeSeries() {
        var index: [String: Int] = [:]
        for (i, s) in series.enumerated() where index[s.id] == nil {
            index[s.id] = i
        }
        seriesIndexById = index
        seriesHaystacks = series.map { $0.searchHaystack }
        recomputeMyList()
        refreshFeatured()
    }

    private func filterHiddenTV(_ list: [BaseItem]) -> [BaseItem] {
        let hidden = LocalPrefs.tvHidden(userId: session.client?.userId)
        guard !hidden.isEmpty else { return list }
        return list.filter { hidden[$0.seriesId ?? ""] == nil }
    }

    /// Busca de novo só o "Continue assistindo" das séries (depois de visto/tirar/desfazer num
    /// episódio, ou de esconder/mostrar uma série). Uma por vez; a mais nova vale.
    func reloadTVUpNext() {
        guard let client = session.client else { return }
        let userId = client.userId
        tvTask?.cancel()
        tvTask = Task {
            let list = await client.tvUpNext()
            guard !Task.isCancelled, self.isCurrentUser(userId) else { return }
            let filtered = self.filterHiddenTV(list)
            if filtered != self.tvUpNext {
                self.tvUpNext = filtered
                self.refreshFeatured()
            }
        }
    }

    /// A série está escondida do Continue assistindo neste aparelho (`tvHidden(sid)`).
    func isTVHidden(seriesId: String) -> Bool {
        LocalPrefs.isTVHidden(seriesId: seriesId, userId: session.client?.userId)
    }

    /// `tvHide(sid, on)`: esconde/mostra a série no Continue assistindo e busca a fileira de novo.
    /// Esconder tira o cartão na hora. O player chama `setTVHidden(false, …)` ao tocar um episódio
    /// de uma série escondida ("volta sozinha", T12).
    func setTVHidden(_ hidden: Bool, seriesId: String) {
        guard !seriesId.isEmpty else { return }
        LocalPrefs.setTVHidden(hidden, seriesId: seriesId, userId: session.client?.userId)
        if hidden { tvUpNext.removeAll { $0.seriesId == seriesId } }
        refreshFeatured()
        reloadTVUpNext()
    }

    /// Data para ordenar o cartão do episódio junto dos filmes no Continue assistindo (T10,
    /// `seriesAt(e)` do web): a maior entre a última vez do episódio e a da série.
    func continueDate(episode: BaseItem) -> Date? {
        let own = userData(for: episode).flatMap { JellyfinDate.parse($0.lastPlayedDate) }
        let parent = episode.seriesId.flatMap { self.seriesItem(id: $0) }.flatMap { $0.lastPlayedValue }
        switch (own, parent) {
        case let (a?, b?): return max(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }

    /// Episódios de uma série (T9), com o UserData mais novo deste app aplicado.
    func episodes(seriesId: String) async throws -> [BaseItem] {
        guard let client = session.client else { throw JellyfinError.notLoggedIn }
        let list = try await client.episodes(seriesId: seriesId)
        return list.map { patched($0) }
    }

    /// Temporadas de uma série (T9).
    func seasons(seriesId: String) async throws -> [BaseItem] {
        guard let client = session.client else { throw JellyfinError.notLoggedIn }
        return try await client.seasons(seriesId: seriesId)
    }

    /// O episódio da vez de uma série (`Cine.playable(m)` do web): nil se não houver episódio.
    func nextEpisode(seriesId: String) async throws -> NextEpisode? {
        let eps = try await episodes(seriesId: seriesId)
        return NextEpisode.pick(eps) { self.userData(for: $0) }
    }

    /// "Continue assistindo" da Início com as séries (T10): os cartões dos filmes
    /// (`continueEntries`, com o "Próximo filme" das sagas) mais um cartão por série
    /// (`tvUpNext`), todos pela data mais recente (`continueDate(episode:)` para os episódios),
    /// estável como o `upNext.sort` do web.
    var continueEntriesWithSeries: [ContinueEntry] {
        guard !tvUpNext.isEmpty else { return continueEntries }
        let epoch = Date(timeIntervalSince1970: 0)
        let episodes = tvUpNext.map { e in
            ContinueEntry(item: patched(e), at: continueDate(episode: e) ?? epoch, sagaName: nil)
        }
        let all = continueEntries + episodes
        return all.enumerated().sorted { a, b in
            if a.element.at != b.element.at { return a.element.at > b.element.at }
            return a.offset < b.offset
        }.map { $0.element }
    }

    /// Busca do web com séries (T10): filmes e depois séries, mesmos campos e regra de `search`.
    func searchWithSeries(_ query: String) -> [BaseItem] {
        let words = Catalog.searchWords(query)
        guard !words.isEmpty else { return [] }
        var out = search(query)
        for (i, s) in series.enumerated() where i < seriesHaystacks.count {
            let hay = seriesHaystacks[i]
            if words.allSatisfy({ hay.contains($0) }) { out.append(s) }
        }
        return out
    }

    /// "Tirar de Continue assistindo" de uma série (T12, `unresumeSeries` do web): zera a posição
    /// do episódio pela metade (se houver) e esconde a série neste aparelho. Toast
    /// "Removido de Continue assistindo" com Desfazer (mostra de novo e devolve a posição).
    func unresumeSeries(_ show: BaseItem, episodes knownEpisodes: [BaseItem]? = nil) {
        guard let client = session.client else { return }
        let userId = client.userId
        let sid = show.id
        Task {
            var eps = knownEpisodes ?? []
            if knownEpisodes == nil {
                eps = ((try? await client.episodes(seriesId: sid)) ?? []).map { self.patched($0) }
            }
            guard self.isCurrentUser(userId) else { return }
            let nx = NextEpisode.pick(eps) { self.userData(for: $0) }
            var undo: (id: String, old: Int64)?
            if let nx, nx.kind == .resume {
                let ep = nx.episode
                if self.refuseIfPlaying(ep.id) { return }
                let old = self.userData(for: ep)?.playbackPositionTicks ?? 0
                do {
                    let ud = try await client.setPlaybackPosition(itemId: ep.id, ticks: 0)
                    guard self.isCurrentUser(userId) else { return }
                    self.apply(ud ?? UserItemData(playbackPositionTicks: 0), to: ep.id, tv: false)
                    undo = (ep.id, old)
                } catch {
                    // Falhou: a série fica só escondida (como no web).
                }
            }
            guard self.isCurrentUser(userId) else { return }
            self.setTVHidden(true, seriesId: sid)
            let undoPos = undo
            self.toasts.show(OTAStrings.removedFromContinue,
                             origin: ToastFocus.unresume(sid),
                             fallback: ToastFocus.play(sid)) { [weak self] in
                guard let self, self.isCurrentUser(userId) else { return }
                self.setTVHidden(false, seriesId: sid)
                if let undoPos {
                    self.restoreUserData(id: undoPos.id,
                                         snapshot: UserDataPatch(playbackPositionTicks: undoPos.old),
                                         userId: userId, tv: true)
                }
            }
        }
    }

    // MARK: Atualização silenciosa (home.md H4)

    /// `sigOf(list)`: `Id:Played(0/1):PlaybackPositionTicks:IsFavorite(0/1)` juntados com `|`.
    static func signature(_ list: [BaseItem], favorite: (BaseItem) -> Bool) -> String {
        list.map { m in
            let u = m.userData
            return "\(m.id):\(u?.played == true ? 1 : 0):\(u?.playbackPositionTicks ?? 0):\(favorite(m) ? 1 : 0)"
        }.joined(separator: "|")
    }

    /// A lista passou de 5 min desde a última carga (e já foi carregada).
    var isStale: Bool {
        guard !movies.isEmpty, phase == .loaded, let last = lastLoadedAt else { return false }
        return Date().timeIntervalSince(last) > Self.silentInterval
    }

    /// De volta do segundo plano: busca `/Items` de novo sem esqueleto. Assinatura igual: nada
    /// muda. Mudou: troca a lista na hora se `stillQuiet()` ainda vale (mesma tela, nada aberto);
    /// senão guarda a lista nova (`pendingFresh`) para a próxima navegação ou quando a tela
    /// sossegar (`applyPendingIfAny`), como o web, que guarda no cache e só pula o redesenho.
    /// Erro: fica com o que já tinha, sem toast. Quem chama confere as outras condições antes.
    func silentRefresh(stillQuiet: @escaping () -> Bool) async {
        guard !silentBusy, loadTask == nil, isStale, let client = session.client else { return }
        silentBusy = true
        defer { silentBusy = false }
        let userId = client.userId
        // Séries e o "Continue assistindo" delas vêm junto (contam na assinatura).
        async let seriesList = try? client.series()
        async let tvList = client.tvUpNext()
        guard let fresh = try? await client.movies() else { return }
        let freshSeries = await seriesList
        let rawTV = await tvList
        let freshTV = filterHiddenTV(rawTV)
        guard session.isLoggedIn, session.client?.userId == userId, loadTask == nil else { return }
        lastLoadedAt = Date()
        let old = [Self.signature(movies, favorite: { self.isFavorite($0) }),
                   Self.signature(series, favorite: { self.isFavorite($0) }),
                   Self.signature(tvUpNext, favorite: { _ in false })].joined(separator: "#")
        let new = [Self.signature(fresh, favorite: { $0.isFavorite }),
                   Self.signature(freshSeries ?? series, favorite: { $0.isFavorite }),
                   Self.signature(freshTV, favorite: { _ in false })].joined(separator: "#")
        if old == new {
            pendingFresh = nil
            pendingUserId = nil
            pendingSeries = nil
            pendingTV = nil
            return
        }
        if stillQuiet() {
            replaceMovies(fresh, series: freshSeries, tv: freshTV)
        } else {
            pendingFresh = fresh
            pendingUserId = userId
            pendingSeries = freshSeries
            pendingTV = freshTV
        }
    }

    /// Há uma lista nova esperando (atualização silenciosa que chegou com a tela mexida).
    var hasPendingFresh: Bool { pendingFresh != nil }

    /// Aplica a lista guardada pela atualização silenciosa (navegou, ou a tela sossegou).
    func applyPendingIfAny() {
        guard let fresh = pendingFresh else { return }
        guard loadTask == nil, session.isLoggedIn, session.client?.userId == pendingUserId else {
            if session.client?.userId != pendingUserId {
                pendingFresh = nil
                pendingUserId = nil
                pendingSeries = nil
                pendingTV = nil
            }
            return
        }
        replaceMovies(fresh, series: pendingSeries, tv: pendingTV)
    }

    /// Mudança feita aqui depois da lista guardada: vale também para ela.
    private func patchPending(_ ud: UserItemData, id: String) {
        pendingFresh = Self.patching(pendingFresh, ud, id: id)
        pendingSeries = Self.patching(pendingSeries, ud, id: id)
        pendingTV = Self.patching(pendingTV, ud, id: id)
    }

    private static func patching(_ list: [BaseItem]?, _ ud: UserItemData, id: String) -> [BaseItem]? {
        guard var list else { return nil }
        for i in list.indices where list[i].id == id {
            list[i] = list[i].withUserData((list[i].userData ?? UserItemData()).merging(ud))
        }
        return list
    }

    /// "Próximo filme" vale 30 dias desde o último visto da saga (home.md H10): o web refaz a
    /// conta a cada desenho da Início; aqui ela é refeita ao voltar ao primeiro plano e ao
    /// navegar, e só publica se mudou.
    func refreshTimeWindows() {
        let entries = Catalog.continueEntries(movies, collections: collections)
        if entries != continueEntries { continueEntries = entries }
        // Virou o dia com o app aberto: os destaques trocam.
        refreshFeatured()
    }

    /// Destaques do dia (`dailyPicks` do web v40), com a memória da pessoa em `cine.destaque`.
    /// Só publica se mudou. Biblioteca vazia ou sem pessoa: não grava nada.
    private func refreshFeatured() {
        guard !movies.isEmpty || !series.isEmpty else {
            if !featured.isEmpty { featured = [] }
            return
        }
        let userId = session.client?.userId
        let day = DailyPicks.today()
        let old = LocalPrefs.dailyPicks(userId: userId)
        let list = DailyPicks.pick(movies: movies, series: series, collections: collections,
                                   upNext: continueEntriesWithSeries.map { $0.item }, day: day, old: old)
        let saved = SavedDailyPicks(day: day, ids: list.map { $0.id })
        if saved != old { LocalPrefs.setDailyPicks(saved, userId: userId) }
        if list != featured { featured = list }
    }

    private func recompute() {
        var index: [String: Int] = [:]
        for (i, m) in movies.enumerated() where index[m.id] == nil {
            index[m.id] = i
        }
        indexById = index
        haystacks = movies.map { $0.searchHaystack }
        let sagas = Catalog.collections(movies)
        continueWatching = Catalog.continueWatching(movies)
        continueEntries = Catalog.continueEntries(movies, collections: sagas)
        collections = sagas
        recentlyAdded = Catalog.recentlyAdded(movies)
        genreRows = Catalog.homeGenreRows(movies)
        allGenres = Catalog.genres(movies)
        recomputeMyList()
        refreshFeatured()
    }

    private func recomputeMyList() {
        myList = movies.filter { isFavorite($0) }
        myListWithSeries = myList + series.filter { isFavorite($0) }
    }

    // MARK: Favoritos (home.md §4.5 / telas.md §5.2 / H2)

    /// Liga/desliga o favorito: troca na hora (todas as telas), chama a API e mostra o toast
    /// ("Adicionado…" 2200 ms; "Removido…" com Desfazer, 6000 ms, que liga de novo). Em falha
    /// desfaz e mostra "Não consegui atualizar a Minha lista." (em 401 não).
    func toggleFavorite(_ item: BaseItem) {
        guard let client = session.client else { return }
        let userId = client.userId
        let id = item.id
        let previous = favoriteOverrides[id]
        let on = !isFavorite(item)
        favoriteOverrides[id] = on
        recomputeMyList()
        Task {
            do {
                try await client.setFavorite(on, itemId: id)
                // Outra pessoa entrou enquanto isso: a resposta não é dela.
                guard self.isCurrentUser(userId) else { return }
                self.favoriteOverrides[id] = on
                self.patchPending(UserItemData(isFavorite: on), id: id)
                self.recomputeMyList()
                if on {
                    self.toasts.show(OTAStrings.addedToList, duration: ToastDuration.favorite)
                } else {
                    self.toasts.show(OTAStrings.removedFromList,
                                     origin: ToastFocus.favorite(id),
                                     fallback: ToastFocus.play(id)) { [weak self] in
                        guard let self, self.isCurrentUser(userId), !self.isFavorite(item) else { return }
                        self.toggleFavorite(item)
                    }
                }
            } catch {
                guard self.isCurrentUser(userId) else { return }
                self.favoriteOverrides[id] = previous
                self.recomputeMyList()
                if Self.shouldReport(error) {
                    self.toasts.show(OTAStrings.favoriteFailed)
                }
            }
        }
    }

    // MARK: Visto / Tirar de Continue assistindo / Desfazer (home.md H8)

    /// 401 (vai para o login) e cancelado não mostram toast de erro.
    private static func shouldReport(_ error: Error) -> Bool {
        let jf = error as? JellyfinError
        return jf != JellyfinError.unauthorized && jf != JellyfinError.cancelled
    }

    /// A mesma pessoa que fez o pedido continua logada (os ids dos filmes são iguais para
    /// todo mundo no Jellyfin: a resposta, o toast e o "Desfazer" de outra pessoa ficam de fora).
    private func isCurrentUser(_ userId: String?) -> Bool {
        session.isLoggedIn && session.client?.userId == userId
    }

    /// Com o filme aberto no player, recusa com "Feche o filme antes.".
    private func refuseIfPlaying(_ id: String) -> Bool {
        if castingItemId() == id {
            toasts.show(CastStrings.stopFirst)
            return true
        }
        guard playingItemId() == id else { return false }
        toasts.show(OTAStrings.closeMovieFirst)
        return true
    }

    /// Aplica um UserData no cache da lista (no lugar) e no override do filme aberto,
    /// recalcula as prateleiras e avisa as telas (`revision`).
    /// `tv`: o item é série/temporada/episódio; o "próximo episódio" de cada série muda e o
    /// Continue assistindo das séries é buscado de novo (o `cache.tv = null` do web).
    private func apply(_ ud: UserItemData, to id: String, tv: Bool = false) {
        userDataOverrides[id] = (userDataOverrides[id] ?? UserItemData()).merging(ud)
        if let i = indexById[id], i < movies.count {
            var list = movies
            list[i] = list[i].withUserData((list[i].userData ?? UserItemData()).merging(ud))
            movies = list
        }
        if let i = seriesIndexById[id], i < series.count {
            var list = series
            list[i] = list[i].withUserData((list[i].userData ?? UserItemData()).merging(ud))
            series = list
        }
        if let i = tvUpNext.firstIndex(where: { $0.id == id }) {
            var list = tvUpNext
            list[i] = list[i].withUserData((list[i].userData ?? UserItemData()).merging(ud))
            tvUpNext = list
        }
        patchPending(ud, id: id)
        seenOverrides[id] = nil
        recompute()
        if tv || tvUpNext.contains(where: { $0.id == id }) { reloadTVUpNext() }
        revision += 1
    }

    /// Botão do olho: marca como visto ou como não visto (otimista). Toast com Desfazer, que
    /// regrava o retrato salvo antes (`snapUD`).
    func setSeen(_ item: BaseItem) {
        guard let client = session.client else { return }
        let userId = client.userId
        let id = item.id
        if refuseIfPlaying(id) { return }
        let current = userData(for: item)
        let on = !isPlayed(item)
        let tv = item.isTV
        let snapshot = UserDataPatch.snapshot(of: current)
        seenOverrides[id] = on
        Task {
            do {
                let ud = try await client.setPlayed(on, itemId: id)
                guard self.isCurrentUser(userId) else { return }
                self.apply(ud ?? UserItemData(played: on, playbackPositionTicks: 0), to: id, tv: tv)
                self.toasts.show(on ? OTAStrings.markedSeen : OTAStrings.markedUnseen,
                                 origin: ToastFocus.seen(id),
                                 fallback: ToastFocus.play(id)) { [weak self] in
                    self?.restoreUserData(id: id, snapshot: snapshot, userId: userId, tv: tv)
                }
            } catch {
                guard self.isCurrentUser(userId) else { return }
                self.seenOverrides[id] = nil
                if Self.shouldReport(error) { self.toasts.show(OTAStrings.updateFailed) }
            }
        }
    }

    /// "Tirar de Continue assistindo": zera a posição sem marcar como visto. Toast com
    /// Desfazer, que regrava só a posição antiga.
    func unresume(_ item: BaseItem) {
        guard let client = session.client else { return }
        let userId = client.userId
        let id = item.id
        if refuseIfPlaying(id) { return }
        let current = userData(for: item)
        let old = current?.playbackPositionTicks ?? 0
        let tv = item.isTV
        let patch = UserDataPatch(playbackPositionTicks: 0)
        Task {
            do {
                let ud = try await client.postUserData(itemId: id, patch: patch)
                guard self.isCurrentUser(userId) else { return }
                self.apply(ud ?? patch.asUserData, to: id, tv: tv)
                self.toasts.show(OTAStrings.removedFromContinue,
                                 origin: ToastFocus.unresume(id),
                                 fallback: ToastFocus.play(id)) { [weak self] in
                    self?.restoreUserData(id: id, snapshot: UserDataPatch(playbackPositionTicks: old),
                                          userId: userId, tv: tv)
                }
            } catch {
                guard self.isCurrentUser(userId) else { return }
                if Self.shouldReport(error) { self.toasts.show(OTAStrings.updateFailed) }
            }
        }
    }

    /// "Desfazer": o mesmo POST de UserData com o retrato salvo antes da ação, só para a
    /// pessoa que fez a ação (`userId`).
    func restoreUserData(id: String, snapshot: UserDataPatch, userId: String?, tv: Bool = false) {
        guard isCurrentUser(userId), let client = session.client else { return }
        if refuseIfPlaying(id) { return }
        Task {
            do {
                let ud = try await client.postUserData(itemId: id, patch: snapshot)
                guard self.isCurrentUser(userId) else { return }
                self.apply(ud ?? snapshot.asUserData, to: id, tv: tv)
            } catch {
                guard self.isCurrentUser(userId) else { return }
                if Self.shouldReport(error) { self.toasts.show(OTAStrings.updateFailed) }
            }
        }
    }

    // MARK: Consultas

    /// Busca do web: todas as palavras (sem acento) precisam aparecer, em qualquer ordem, em
    /// nome, título original, ano, gêneros e pessoas, na ordem da biblioteca. Consulta vazia → [].
    func search(_ query: String) -> [BaseItem] {
        let words = Catalog.searchWords(query)
        guard !words.isEmpty else { return [] }
        var out: [BaseItem] = []
        for (i, m) in movies.enumerated() where i < haystacks.count {
            let hay = haystacks[i]
            if words.allSatisfy({ hay.contains($0) }) { out.append(m) }
        }
        return out
    }

    /// Conteúdo de uma página em grade (título, itens, coleção). "Todos os filmes" segue
    /// `todosOptions`.
    func grid(_ kind: GridKind) -> GridContent {
        Catalog.grid(kind, movies: movies, todos: todosOptions)
    }

    /// Troca A–Z/Recentes ou "Não vistos" e grava em `cine.todos`.
    func setTodosOptions(_ options: TodosOptions) {
        guard options != todosOptions else { return }
        todosOptions = options
        LocalPrefs.todos = options
    }

    /// "Sortear um filme": só entre os não vistos, e numa saga o próximo da ordem.
    func randomPick() -> BaseItem? {
        Catalog.randomPick(movies, collections: collections)
    }
}

// MARK: - Áudio e legenda por filme

/// Escolha de faixas por filme. Em memória fica o que foi escolhido nesta sessão (limpo ao
/// sair e ao entrar, `forget()`); no aparelho, por pessoa, `cine.sel.<userId>` (por filme) e
/// `cine.tracks.<userId>` (preferência). O Detalhe e o player escrevem aqui e o player começa
/// com o que estiver escolhido.
@MainActor
final class TrackSelectionStore: ObservableObject {
    @Published private(set) var selections: [String: TrackSelection] = [:]

    private let session: SessionStore

    init(session: SessionStore) {
        self.session = session
    }

    private var userId: String? { session.user?.id }

    /// Escolha atual: a desta sessão, senão `getSel` (salva → preferência → padrão).
    /// Não altera estado: pode ser chamada no body.
    func selection(for item: BaseItem) -> TrackSelection {
        if let sel = selections[item.id] { return sel }
        let uid = userId
        return TrackSelection.resolve(for: item,
                                      saved: LocalPrefs.savedSelection(itemId: item.id, userId: uid),
                                      prefs: LocalPrefs.trackPrefs(userId: uid))
    }

    /// Troca o áudio aplicando a regra da legenda forçada (`setAudio`) e grava a escolha.
    @discardableResult
    func setAudio(_ index: Int, for item: BaseItem) -> TrackSelection {
        let next = selection(for: item).changingAudio(to: index, in: item.firstMediaSource)
        store(next, for: item)
        return next
    }

    /// Troca a legenda (-1 = sem legendas) e grava a escolha.
    @discardableResult
    func setSubtitle(_ index: Int, for item: BaseItem) -> TrackSelection {
        var next = selection(for: item)
        next.sub = index
        store(next, for: item)
        return next
    }

    private func store(_ sel: TrackSelection, for item: BaseItem) {
        selections[item.id] = sel
        LocalPrefs.rememberSelection(sel, itemId: item.id, source: item.firstMediaSource, userId: userId)
    }

    /// `forgetPerson()`: limpa o que está em memória (ao sair e ao entrar).
    func forget() {
        if !selections.isEmpty { selections = [:] }
    }
}

// MARK: - Abrir o player

/// Pedido de reprodução que o PlayerView recebe.
struct PlaybackRequest: Identifiable, Equatable {
    let id: UUID
    /// Item completo (GET /Items/{id}).
    let item: BaseItem
    /// `MediaSources[0]`.
    let mediaSource: MediaSource
    /// Onde começar, em segundos (`start ?? resumeSec`).
    let startAt: Double
    /// Faixas escolhidas (`getSel`/Detalhe).
    let selection: TrackSelection
    /// PlaySessionId inicial (o player cria outro a cada troca de áudio).
    let playSessionId: String
    /// `P.next`: o filme seguinte da mesma saga (`collectionsOf`, ordem por ano), para o
    /// cartão "Próximo" nos créditos. nil = não é saga ou é o último.
    var next: BaseItem? = nil
    /// Aberto pelo "Assistir agora" do cartão "Próximo" (o player não gira a tela de novo).
    var isAdvance = false
    /// Aberto pela Sessão a dois (recursos.md §2.5.4): começa pausado e só obedece ao SyncPlay.
    var isSessao = false

    /// `resumeAt`: o ponto salvo no servidor ao abrir (0 se já assistido), mantido mesmo
    /// quando o usuário escolheu "Do começo" (player.md "proteção do continuar").
    var resumeAt: Double { max(0, item.resumeSec) }
}

/// `play(id, {start})` do web: busca o item, trata os dois toasts de erro e publica o pedido.
/// O RootView mostra `PlayerView(request:)` em tela cheia enquanto `request != nil`.
@MainActor
final class PlaybackLauncher: ObservableObject {
    @Published private(set) var request: PlaybackRequest?
    /// Buscando o item (nada aparece na tela enquanto isso, como no web).
    @Published private(set) var isOpening = false

    private let session: SessionStore
    private let library: LibraryStore
    private let tracks: TrackSelectionStore
    private let toasts: ToastCenter
    /// Com a TV conectada, Assistir/Continuar transmite em vez de abrir o player (o web faz
    /// `if (Cast.connected()) return castItem(m, { start })`).
    weak var cast: CastController?
    /// Modo cama (recursos.md §7.3): "Você dormiu em …" antes de abrir do ponto salvo.
    weak var sono: SonoStore?
    /// Nossa lista (recursos.md §8): "Esse é da Nossa lista. Assistir sem Vi?" antes de tocar.
    weak var nossaLista: NossaListaStore?

    init(session: SessionStore, library: LibraryStore, tracks: TrackSelectionStore, toasts: ToastCenter) {
        self.session = session
        self.library = library
        self.tracks = tracks
        self.toasts = toasts
    }

    var isPlaying: Bool { request != nil }

    /// Chave (`ToastFocus.*`) do botão que abriu o player: ao fechar, o foco do VoiceOver
    /// volta para ele (senão para o Assistir/Continuar do filme), como o `opener` do web.
    private var focusOrigin: String?

    /// Assistir/Continuar/upnext: `start` nil = do ponto salvo; "Do começo" = 0.
    /// `origin`: a chave de foco do botão tocado (`.toastFocusTarget`).
    func play(itemId: String, start: Double? = nil, origin: String? = nil) {
        guard !isOpening, request == nil, let client = session.client else { return }
        isOpening = true
        focusOrigin = origin
        Task {
            defer { self.isOpening = false }
            var item: BaseItem
            do {
                item = try await client.item(id: itemId)
                // Série (cartão da Nossa lista, de uma lista): toca o episódio da vez (T12,
                // `Cine.playable` do web).
                if item.isSeries {
                    // Erro de rede vai para o `catch` de fora; só a lista vazia diz "sem episódios".
                    let picked = try await self.library.nextEpisode(seriesId: item.id)
                    guard let picked else {
                        if self.session.isLoggedIn { self.toasts.show(OTAStrings.seriesNoEpisodes) }
                        return
                    }
                    item = try await client.item(id: picked.episode.id)
                }
            } catch {
                let jf = error as? JellyfinError
                if jf != JellyfinError.unauthorized && jf != JellyfinError.cancelled {
                    self.toasts.show(OTAStrings.cantOpenMovie)
                }
                return
            }
            guard self.session.isLoggedIn else { return }
            // Nossa lista (recursos.md §8, "sem trapaça"): sozinho, pergunta antes de tocar.
            // Só para filmes (spec/telas.md T12).
            if let nossa = self.nossaLista, item.isMovie {
                guard await nossa.semTrapaca(item: item) else { return }
                guard self.session.isLoggedIn, self.request == nil else { return }
            }
            var inicio = start
            if inicio == nil, let sono = self.sono {
                // Dormiu neste filme: pergunta de onde voltar (fechar a folha não abre nada).
                switch await sono.perguntar(item: item) {
                case .semMarca:
                    break
                case .cancelar:
                    return
                case .comecar(let t):
                    inicio = t
                }
                guard self.session.isLoggedIn, self.request == nil else { return }
            }
            if let cast = self.cast, cast.isConnected {
                self.focusOrigin = nil
                cast.play(item: item, start: inicio)
                return
            }
            // Voltou a ver: a série escondida volta para o Continue assistindo (T12).
            if item.isEpisode, let sid = item.seriesId, self.library.isTVHidden(seriesId: sid) {
                self.library.setTVHidden(false, seriesId: sid)
            }
            guard let source = item.firstMediaSource else {
                self.toasts.show(OTAStrings.noVideoFile)
                return
            }
            self.request = self.makeRequest(item: item, source: source, start: inicio, isAdvance: false)
        }
    }

    /// Sessão a dois (recursos.md §2.5.4): o `PlayQueue` chegou. Abre o player no filme e na
    /// posição, sem passar pela TV (com a TV conectada a sessão nem começa, §2.6). Se outro
    /// filme estava aberto, ele dá lugar a este.
    func playSessao(item: BaseItem, start: Double) {
        guard session.isLoggedIn else { return }
        if let current = request, current.isSessao, current.item.id == item.id { return }
        guard let source = item.firstMediaSource else {
            toasts.show(OTAStrings.noVideoFile)
            return
        }
        focusOrigin = nil
        // O grupo trocou de item com o player da sessão aberto (o próximo episódio, T12): o
        // player novo fica na orientação em que a pessoa estava.
        let trocando = request?.isSessao == true
        var next = makeRequest(item: item, source: source, start: max(0, start), isAdvance: trocando)
        next.isSessao = true
        request = next
    }

    /// Pedido novo (PlaySessionId novo, faixas por `getSel`, próximo da saga calculado de novo).
    private func makeRequest(item: BaseItem, source: MediaSource, start: Double?, isAdvance: Bool) -> PlaybackRequest {
        var request = PlaybackRequest(
            id: UUID(),
            item: item,
            mediaSource: source,
            startAt: max(0, start ?? item.resumeSec),
            selection: tracks.selection(for: item),
            playSessionId: JellyfinClient.newPlaySessionId()
        )
        request.next = nextInSaga(after: item.id)
        request.isAdvance = isAdvance
        return request
    }

    /// `P.next`: o item seguinte ao atual na saga dele (`collectionsOf`, ordem por ano).
    private func nextInSaga(after id: String) -> BaseItem? {
        guard let saga = library.collections.first(where: { c in c.items.contains { $0.id == id } }),
              let i = saga.items.firstIndex(where: { $0.id == id }),
              i + 1 < saga.items.count else { return nil }
        return saga.items[i + 1]
    }

    /// O app liga: troca `.movie(anterior)` por `.movie(próximo)` no topo da pilha (o
    /// `history.replaceState` do web), sem empilhar.
    var onAdvanced: ((_ previousId: String, _ nextId: String) -> Void)?

    /// `advance()` (player.md P2), depois que o player já mandou o Stopped do filme atual
    /// (e o DELETE de ActiveEncodings): invalida a lista e abre o próximo como uma reprodução
    /// nova, mantendo o player na tela (a cortina volta). `shouldClose` diz se a pessoa pediu
    /// para fechar no meio; se o próximo não abrir, fecha como sempre (com o toast de sempre).
    func advance(from previousId: String, to nextId: String, shouldClose: @escaping () -> Bool) {
        guard request != nil, let client = session.client else {
            dismiss()
            return
        }
        if shouldClose() {
            dismiss()
            return
        }
        library.invalidate()
        Task {
            let item: BaseItem
            do {
                item = try await client.item(id: nextId)
            } catch {
                let jf = error as? JellyfinError
                if jf != JellyfinError.unauthorized && jf != JellyfinError.cancelled {
                    self.toasts.show(OTAStrings.cantOpenMovie)
                }
                self.dismiss()
                return
            }
            guard self.session.isLoggedIn, self.request != nil else { return }
            if shouldClose() {
                self.dismiss()
                return
            }
            guard let source = item.firstMediaSource else {
                self.toasts.show(OTAStrings.noVideoFile)
                self.dismiss()
                return
            }
            self.request = self.makeRequest(item: item, source: source, start: nil, isAdvance: true)
            // Episódio: a página por baixo já é a da série (só a de um filme troca).
            if !item.isEpisode { self.onAdvanced?(previousId, nextId) }
        }
    }

    /// O player chama ao terminar de fechar (depois de mandar o Stopped): some o player e a
    /// biblioteca recarrega (barras de progresso e "Continue assistindo" atualizam).
    func dismiss() {
        guard let closing = request else { return }
        request = nil
        restoreFocus(itemId: closing.item.id)
        // O avanço desmonta o player mantendo a sessão de áudio para o próximo; se ele não
        // abriu (erro, sem arquivo, fechou no meio), devolve o áudio aos outros apps aqui.
        // No fechar normal o player já desativou e isto não faz nada.
        Self.releaseAudioSession()
        library.invalidate()
    }

    /// Fecha sem recarregar (logout).
    func cancel() {
        let hadRequest = request != nil
        request = nil
        focusOrigin = nil
        if hadRequest { Self.releaseAudioSession() }
    }

    /// Player fechou: com o VoiceOver ligado, o foco volta ao botão que abriu o player (depois
    /// de um "Assistir agora" ele já não existe, e vai para o Assistir do filme que tocava).
    /// Espera o app sair do `accessibilityHidden` antes de pedir.
    private func restoreFocus(itemId: String) {
        let keys = [focusOrigin, ToastFocus.play(itemId)].compactMap { $0 }
        focusOrigin = nil
        guard UIAccessibility.isVoiceOverRunning else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard let self, self.request == nil else { return }
            self.toasts.requestFocus(keys)
        }
    }

    private static func releaseAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}

// MARK: - Estado do app (junta tudo)

/// Cria e liga as lojas. O OTACineApp injeta o AppState e cada loja como EnvironmentObject.
@MainActor
final class AppState: ObservableObject {
    let toasts: ToastCenter
    let session: SessionStore
    let library: LibraryStore
    let tracks: TrackSelectionStore
    let playback: PlaybackLauncher
    let router: Router
    let chrome: ChromeState
    /// Chromecast (spec/cast.md).
    let cast: CastController
    /// Sessão a dois (spec/recursos.md §2).
    let sessao: SessaoStore
    /// Pacote inicial da casa, `GET /api/estado` (spec/recursos.md §0.6).
    let casa: CasaStore
    /// Chegou na Cápsula (spec/recursos.md §4).
    let chegou: ChegouStore
    /// Diário de canhotos (spec/recursos.md §5).
    let diario: DiarioStore
    /// Modo cama: a pergunta "Você dormiu em …" (spec/recursos.md §7.3).
    let sono: SonoStore
    /// Nossa lista (spec/recursos.md §8).
    let nossaLista: NossaListaStore
    /// Pedidos e lombadas (spec/recursos.md §9).
    let pedidos: PedidosStore
    /// Comunidade, o "Letterboxd da casa" (spec/recursos.md §11).
    let comunidade: ComunidadeStore
    /// Canal OTA (spec/recursos.md §13).
    let canal: CanalStore
    /// Dublagem da casa (spec/recursos.md §14).
    let dublagem: DublagemStore
    /// Bolão do filme (spec/recursos.md §15).
    let bolao: BolaoStore
    /// Painel do admin (spec/recursos.md §12).
    let painel: PainelStore

    private var cancellables = Set<AnyCancellable>()

    init() {
        let toasts = ToastCenter()
        let session = SessionStore()
        let library = LibraryStore(session: session, toasts: toasts)
        let tracks = TrackSelectionStore(session: session)
        let playback = PlaybackLauncher(session: session, library: library, tracks: tracks, toasts: toasts)
        let chrome = ChromeState()
        let router = Router()
        let cast = CastController(session: session, tracks: tracks, toasts: toasts, library: library)
        let casa = CasaStore(session: session)
        let sessao = SessaoStore(session: session, library: library, playback: playback, toasts: toasts,
                                 cast: cast, casa: casa)
        let chegou = ChegouStore(session: session, library: library)
        let diario = DiarioStore(session: session, library: library, casa: casa, playback: playback)
        let sono = SonoStore(session: session)
        let nossaLista = NossaListaStore(session: session, casa: casa, toasts: toasts, sessao: sessao)
        let pedidos = PedidosStore(session: session, casa: casa, library: library, toasts: toasts)
        let comunidade = ComunidadeStore(session: session, casa: casa, library: library, toasts: toasts)
        let canal = CanalStore(session: session, casa: casa, library: library, playback: playback, sessao: sessao, cast: cast, toasts: toasts)
        let dublagem = DublagemStore(session: session, casa: casa, library: library, toasts: toasts)
        let bolao = BolaoStore(session: session, casa: casa, library: library, toasts: toasts)
        let painel = PainelStore(session: session, casa: casa)
        self.canal = canal
        self.dublagem = dublagem
        self.bolao = bolao
        self.painel = painel
        router.chrome = chrome
        playback.cast = cast
        playback.sono = sono
        playback.nossaLista = nossaLista
        self.sono = sono
        self.nossaLista = nossaLista
        self.pedidos = pedidos
        self.comunidade = comunidade
        self.cast = cast
        self.sessao = sessao
        self.casa = casa
        self.chegou = chegou
        self.diario = diario
        self.toasts = toasts
        self.session = session
        self.library = library
        self.tracks = tracks
        self.playback = playback
        self.router = router
        self.chrome = chrome

        // Visto/tirar de Continue/desfazer recusam o filme que está no player.
        library.playingItemId = { [weak playback] in playback?.request?.item.id }
        // O filme que este app está transmitindo também ("Pare a transmissão antes.").
        library.castingItemId = { [weak cast] in cast?.castingItemId }
        // Série/episódio já em memória abre a página da série (spec/telas.md T9).
        router.seriesPageFor = { [weak library] id in library?.libraryItem(id: id)?.seriesPageId }
        // "Assistir agora" do cartão "Próximo": a página por baixo vira a do novo filme.
        playback.onAdvanced = { [weak router] _, nextId in
            router?.replaceTopMovie(with: nextId)
        }
        // Parou de transmitir depois de 90%: o "E aí?" do Diário (recursos.md §5.3).
        cast.onOwnedStopped = { [weak diario] item, posicao, duracao in
            // Só filmes (o `isMovie(c.m)` do web na TV).
            guard item.isMovie else { return }
            diario?.talvezPerguntar(item: item, posicao: posicao, duracao: duracao)
        }

        // Navegou (o `route()` do web): a lista guardada pela atualização silenciosa entra e a
        // janela de 30 dias do "Próximo filme" é conferida de novo. `@Published` avisa antes de
        // mudar, então a conta roda na volta seguinte da fila principal.
        Publishers.Merge6(router.$tab.map { _ in () },
                          router.$homePath.map { _ in () },
                          router.$searchPath.map { _ in () },
                          router.$listPath.map { _ in () },
                          router.$canalPath.map { _ in () },
                          router.$comunidadePath.map { _ in () })
            .dropFirst(6)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.didNavigate() }
            .store(in: &cancellables)
        // A tela sossegou (menu do avatar fechou, o toast com Desfazer sumiu).
        Publishers.Merge(router.$isAvatarMenuOpen.map { _ in () },
                         toasts.$current.map { _ in () })
            .dropFirst(2)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.applyPendingIfQuiet() }
            .store(in: &cancellables)

        session.onSignIn = { [weak self] in self?.didSignIn() }
        session.onSignOut = { [weak self] expired in self?.didSignOut(expired: expired) }

        if session.isLoggedIn {
            library.invalidate()
            pedidos.entrouConta()
            nossaLista.entrouConta()
            comunidade.entrouConta()
            canal.entrouConta()
            dublagem.entrouConta()
            bolao.entrouConta()
            painel.entrouConta()
            casa.entrouConta()
            chegou.entrouConta()
            diario.entrouConta()
            sessao.entrouConta()
        }

        // Capturas do simulador (tools/screenshots/CONTRACT.md): só com -OTADemoServer, só no Debug.
        if let demo = DemoMode.config {
            let director = DemoDirector(config: demo, session: session, library: library,
                                        router: router, playback: playback, cast: cast)
            director.sessao = sessao
            director.casa = casa
            director.chegou = chegou
            director.diario = diario
            director.sono = sono
            director.nossaLista = nossaLista
            director.pedidos = pedidos
            director.comunidade = comunidade
            director.canal = canal
            director.dublagem = dublagem
            director.bolao = bolao
            director.painel = painel
            DemoDirector.shared = director
            director.start()
        }
    }

    private func didSignIn() {
        forgetPerson()
        router.reset()
        library.reset()
        library.invalidate()
        pedidos.entrouConta()
        nossaLista.entrouConta()
        comunidade.entrouConta()
        canal.entrouConta()
        dublagem.entrouConta()
        bolao.entrouConta()
        painel.entrouConta()
        casa.entrouConta()
        chegou.entrouConta()
        diario.entrouConta()
        sessao.entrouConta()
    }

    private func didSignOut(expired: Bool) {
        canal.saiuConta()
        dublagem.saiuConta()
        bolao.saiuConta()
        painel.saiuConta()
        sono.saiuConta()
        nossaLista.saiuConta()
        pedidos.saiuConta()
        comunidade.saiuConta()
        sessao.saiuConta()
        diario.saiuConta()
        chegou.saiuConta()
        casa.saiuConta()
        playback.cancel()
        cast.signedOut()
        forgetPerson()
        library.reset()
        router.reset()
        if expired { toasts.show(OTAStrings.sessionExpired) }
    }

    /// `forgetPerson()` (home.md H7): o que fica só em memória é de quem estava logado:
    /// escolhas de faixa, a última busca (o Router.reset limpa) e um "Desfazer" pendente.
    private func forgetPerson() {
        tracks.forget()
        if toasts.showsAction { toasts.hide() }
    }

    // MARK: Atualização silenciosa (home.md H4)

    /// A tela atual aceita a atualização silenciosa: raiz da Início, raiz da Minha lista ou
    /// "Todos os filmes" no topo da pilha; nada aberto por cima.
    private var isQuietNow: Bool {
        guard session.isLoggedIn, !library.movies.isEmpty, library.phase == .loaded else { return false }
        guard playback.request == nil, !playback.isOpening else { return false }
        guard !router.isAvatarMenuOpen, !toasts.showsAction, !router.isSearchFocused else { return false }
        switch router.tab {
        case .inicio:
            return router.homePath.isEmpty || router.homePath.last == .grid(.todos)
        case .lista:
            return router.listPath.isEmpty || router.listPath.last == .grid(.todos)
        case .buscar:
            return router.searchPath.last == .grid(.todos)
        case .canal, .comunidade:
            return false
        }
    }

    /// O app voltou para o primeiro plano (`scenePhase == .active`): se a lista tem mais de
    /// 5 min e a tela está quieta, confere `/Items` em segundo plano e só redesenha se algo
    /// mudou (assinatura), sem esqueleto e sem piscar.
    func appBecameActive() {
        // O "Próximo filme" pode ter passado dos 30 dias com o app suspenso.
        library.refreshTimeWindows()
        // Convites da Sessão a dois (recursos.md §2.5.2: "ao voltar para a frente").
        sessao.voltouParaFrente()
        // Pacote inicial da casa de novo (recursos.md §0.6: "ao voltar para a frente").
        let casa = self.casa
        Task { await casa.atualizar() }
        applyPendingIfQuiet()
        guard library.isStale, isQuietNow else { return }
        let tab = router.tab
        let path = router.currentPath
        Task {
            await self.library.silentRefresh { [weak self] in
                guard let self else { return false }
                return self.isQuietNow && self.router.tab == tab && self.router.currentPath == path
            }
            // Chegou com a tela mexida: se ela já sossegou (outra tela quieta), entra agora.
            self.applyPendingIfQuiet()
        }
    }

    private func didNavigate() {
        library.applyPendingIfAny()
        library.refreshTimeWindows()
    }

    private func applyPendingIfQuiet() {
        guard library.hasPendingFresh, isQuietNow else { return }
        library.applyPendingIfAny()
    }

    /// "Procurar filmes novos" (menu do avatar e cartão da biblioteca vazia).
    func refreshLibrary() {
        router.isAvatarMenuOpen = false
        guard let client = session.client else {
            toasts.show(OTAStrings.refreshAdminOnly)
            return
        }
        Task {
            do {
                try await client.refreshLibrary()
                self.toasts.show(OTAStrings.refreshStarted)
                try? await Task.sleep(nanoseconds: 9_000_000_000)
                self.library.invalidate()
            } catch {
                self.toasts.show(OTAStrings.refreshAdminOnly)
            }
        }
    }

    /// "Sair".
    func logout() {
        router.isAvatarMenuOpen = false
        session.logout()
    }
}
