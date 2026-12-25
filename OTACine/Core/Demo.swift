import SwiftUI
import UIKit

// Modo de demonstração para as capturas do simulador (tools/screenshots/CONTRACT.md).
//
// Liga só quando o app é aberto com `-OTADemoServer <url>` nos argumentos (NSArgumentDomain,
// que nunca vai para o disco) e só em builds Debug: no Release `DemoMode.config` é sempre nil,
// então nada aqui muda o uso normal.

/// Argumentos `-OTADemo*` já interpretados.
struct DemoConfig: Sendable {
    enum Orientation: String, Sendable {
        case portrait
        case landscape
    }

    let server: String
    let user: String
    let password: String
    let loggedOut: Bool
    let route: String
    let scroll: Double
    let playerTime: Double?
    let orientation: Orientation
    /// `OTADemoScrub`: segundos do filme com o dedo na barra (balão à vista) nas rotas `player:`.
    let scrubTime: Double?
    /// `OTADemoTodosSort` / `OTADemoTodosUnseen`: o que estaria gravado em `cine.todos`.
    let todosSort: TodosOptions.Sort?
    let todosUnseen: Bool?
    /// `OTADemoRecent`: buscas recentes (separadas por `|`, a mais nova primeiro).
    let recentSearches: [String]
    /// `OTADemoShowPiP`: mostra o botão de imagem em imagem mesmo sem suporte (simulador).
    let forcePiP: Bool
    /// `OTADemoCast`: transmissão de mentira (`mini`, `expanded`, `audio`, `subtitle`).
    let castDemo: String?
    /// `OTADemoSessao`: Sessão a dois de mentira (`convite`, `pessoas`, `sala`, `contagem`,
    /// `player`, `motivos`; recursos.md §2).
    var sessaoDemo: String? = nil
    /// `OTADemoCasa`: recursos da casa de mentira (`nota`, `admin`, `editor`, `cena`, `chegou`,
    /// `copia`, `diario`, `eai`, `nacasa`; recursos.md §3–§5). Sem `/api`.
    var casaDemo: String? = nil
    /// `OTADemoSeason`: número da temporada já escolhida na página da série (rota `serie:`).
    var seasonDemo: Int? = nil
    /// `OTADemoMenu`: abre sozinho o ⋯ da página (filme ou série) com os itens do menu.
    var menuDemo: Bool = false
    /// `OTADemoCartao`: cartão da TV na tela de bloqueio (`estados`, `real`, `teste`).
    var cartaoDemo: String? = nil

    /// Máscara (e pedido) de orientação forçados nesta abertura (§3.7).
    var orientationMask: UIInterfaceOrientationMask {
        orientation == .landscape ? .landscapeRight : .portrait
    }

    /// `player-tracks:` abre o menu "Áudio e legendas".
    var opensTracks: Bool { route.hasPrefix("player-tracks:") }

    /// `player-next:` mostra o cartão "Próximo" (filme de saga com um seguinte, ou o episódio
    /// seguinte da série).
    var opensNext: Bool { route.hasPrefix("player-next:") }
}

enum DemoMode {
    /// nil = uso normal.
    static let config: DemoConfig? = {
        #if DEBUG
        let args = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        guard let rawServer = string(args["OTADemoServer"]),
              !rawServer.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        var server = rawServer.trimmingCharacters(in: .whitespaces)
        while server.hasSuffix("/") { server.removeLast() }
        let route = string(args["OTADemoRoute"])?.trimmingCharacters(in: .whitespaces) ?? ""
        let orientation = DemoConfig.Orientation(
            rawValue: (string(args["OTADemoOrientation"]) ?? "").lowercased()) ?? .portrait
        return DemoConfig(
            server: server,
            user: string(args["OTADemoUser"]) ?? "demo",
            // O shoot.py manda a senha padrão e, numa tela, outra depois ("errada"): vale a última.
            password: lastArgument("OTADemoPassword") ?? string(args["OTADemoPassword"]) ?? "demo",
            loggedOut: bool(args["OTADemoLoggedOut"]),
            route: route.isEmpty ? "home" : route,
            scroll: max(0, number(args["OTADemoScroll"]) ?? 0),
            playerTime: number(args["OTADemoPlayerTime"]).map { max(0, $0) },
            orientation: orientation,
            scrubTime: number(args["OTADemoScrub"]).map { max(0, $0) },
            todosSort: string(args["OTADemoTodosSort"]).flatMap {
                TodosOptions.Sort(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased())
            },
            todosUnseen: args["OTADemoTodosUnseen"] == nil ? nil : bool(args["OTADemoTodosUnseen"]),
            recentSearches: (string(args["OTADemoRecent"]) ?? "")
                .split(separator: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty },
            forcePiP: bool(args["OTADemoShowPiP"]),
            castDemo: string(args["OTADemoCast"]).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .flatMap { $0.isEmpty ? nil : $0 },
            sessaoDemo: string(args["OTADemoSessao"]).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .flatMap { $0.isEmpty ? nil : $0 },
            casaDemo: string(args["OTADemoCasa"]).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .flatMap { $0.isEmpty ? nil : $0 },
            seasonDemo: number(args["OTADemoSeason"]).flatMap { n -> Int? in n.isFinite ? Int(n) : nil },
            menuDemo: bool(args["OTADemoMenu"]),
            cartaoDemo: string(args["OTADemoCartao"]).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .flatMap { $0.isEmpty ? nil : $0 }
        )
        #else
        return nil
        #endif
    }()

    static var isActive: Bool { config != nil }

    /// Uma linha no stdout (o workflow grava em shots/logs/<tela>.out). Sem buffer.
    static func log(_ line: String) {
        print(line)
        fflush(stdout)
    }

    /// Valor da última ocorrência de `-<key> valor` na linha de comando.
    private static func lastArgument(_ key: String) -> String? {
        let argv = ProcessInfo.processInfo.arguments
        var found: String?
        var i = 0
        while i < argv.count - 1 {
            if argv[i] == "-" + key { found = argv[i + 1]; i += 2 } else { i += 1 }
        }
        return found
    }

    private static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    private static func bool(_ value: Any?) -> Bool {
        switch value {
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["yes", "true", "1"].contains(s.trimmingCharacters(in: .whitespaces).lowercased())
        default: return false
        }
    }
}

// MARK: - Diretor: login automático, rota, rolagem e a linha "ready"

@MainActor
final class DemoDirector {
    static var shared: DemoDirector?

    let config: DemoConfig
    private let session: SessionStore
    private let library: LibraryStore
    private let router: Router
    private let playback: PlaybackLauncher
    private let cast: CastController
    /// Sessão a dois (o AppState liga depois do init): recebe `OTADemoSessao`.
    var sessao: SessaoStore?
    /// Recursos da casa (o AppState liga depois do init): recebem `OTADemoCasa`.
    var casa: CasaStore?
    var chegou: ChegouStore?
    var diario: DiarioStore?
    /// Modo cama (o AppState liga depois do init): a folha "Você dormiu em …".
    var sono: SonoStore?
    /// Nossa lista e Pedidos (o AppState liga depois do init): recebem `OTADemoCasa`.
    var nossaLista: NossaListaStore?
    var pedidos: PedidosStore?
    /// Comunidade (o AppState liga depois do init): recebe os modos `comunidade…` de `OTADemoCasa`.
    var comunidade: ComunidadeStore?
    /// Canal, Dublagem, Bolão e Painel (recursos.md §12–§15): recebem `OTADemoCasa`.
    var canal: CanalStore?
    var dublagem: DublagemStore?
    var bolao: BolaoStore?
    var painel: PainelStore?

    /// Página cuja rolagem recebe `OTADemoScroll` (aba + raiz/empilhada).
    private var scrollTarget: (tab: AppTab, isRoot: Bool)?
    private var probes: [WeakProbe] = []
    private var readyPrinted = false

    private struct WeakProbe {
        weak var view: DemoScrollProbeView?
    }

    init(config: DemoConfig, session: SessionStore, library: LibraryStore,
         router: Router, playback: PlaybackLauncher, cast: CastController) {
        self.config = config
        self.cast = cast
        self.session = session
        self.library = library
        self.router = router
        self.playback = playback
    }

    func start() {
        DemoMode.log("OTADemo start server=\(config.server) route=\(config.route) loggedOut=\(config.loggedOut ? "YES" : "NO") orientation=\(config.orientation.rawValue)")
        // A cena ainda não existe aqui: pede a orientação algumas vezes nos primeiros segundos.
        Task { @MainActor in
            for ms in [150, 600, 1500, 3000] as [UInt64] {
                try? await Task.sleep(nanoseconds: ms * 1_000_000)
                OrientationController.applyDemoOrientation()
            }
        }
        // "Todos os filmes": A–Z/Recentes e "Não vistos" como se estivessem gravados (só na memória).
        if config.todosSort != nil || config.todosUnseen != nil {
            let now = library.todosOptions
            library.setTodosOptions(TodosOptions(sort: config.todosSort ?? now.sort,
                                                 unseen: config.todosUnseen ?? now.unseen))
        }
        if config.loggedOut {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.printReady(route: "login", scroll: 0)
            }
            return
        }
        session.demoAutoLoginPending = true
        Task { @MainActor in await self.run() }
    }

    private func run() async {
        let error = await session.login(username: config.user, password: config.password)
        session.demoAutoLoginPending = false
        if let error {
            DemoMode.log("OTADemo error login failed: \(error)")
            session.pendingLoginUser = config.user
            session.pendingLoginPassword = config.password
            session.pendingLoginError = error
            return
        }
        // Buscas recentes da pessoa (`cine.recent.<userId>`, só na memória): grava da mais velha
        // para a mais nova, então a primeira da lista fica na frente.
        if !config.recentSearches.isEmpty {
            for s in config.recentSearches.reversed() {
                LocalPrefs.addRecentSearch(s, userId: session.user?.id)
            }
        }
        // Espera a lista de filmes (a mesma chamada do Início).
        let deadline = Date().addingTimeInterval(25)
        while library.phase != .loaded && library.phase != .failed && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if library.phase != .loaded {
            DemoMode.log("OTADemo error library did not load (phase=\(library.phase))")
        }
        await applyRoute()
    }

    // MARK: Rota (§3.4)

    private func applyRoute() async {
        let raw = config.route
        let name: String
        let arg: String
        if let colon = raw.firstIndex(of: ":") {
            name = String(raw[..<colon]).lowercased()
            arg = String(raw[raw.index(after: colon)...])
        } else {
            name = raw.lowercased()
            arg = ""
        }

        func knownMovie(_ id: String) -> Bool {
            let ok = library.movie(id: id) != nil
            if !ok { DemoMode.log("OTADemo error unknown id '\(id)' in route '\(raw)', falling back to home") }
            return ok
        }

        if let mode = config.sessaoDemo {
            // Sessão a dois de mentira: o filme da rota (ou o Prisioneiro de Azkaban).
            let azkaban = library.movies.first { $0.name.localizedCaseInsensitiveContains("Azkaban") }
            let routeItem = arg.isEmpty ? nil : library.movie(id: arg)
            sessao?.aplicarDemo(mode, item: routeItem ?? azkaban ?? library.movies.first)
        }
        let casaItem: BaseItem? = config.casaDemo.flatMap { aplicarCasaDemo($0, arg: arg) }
        if let mode = config.casaDemo {
            // Recursos de spec/recursos.md §12–§15: cada loja conhece os seus modos e ignora os outros.
            canal?.aplicarDemo(mode, item: casaItem)
            dublagem?.aplicarDemo(mode, item: casaItem)
            bolao?.aplicarDemo(mode, item: casaItem)
            painel?.aplicarDemo(mode, item: casaItem)
        }

        var resolved = raw
        switch name {
        case "home":
            go(tab: .inicio, path: [])
        case "detail" where knownMovie(arg):
            go(tab: .inicio, path: [.movie(id: arg)])
        case "serie" where library.seriesItem(id: arg) != nil:
            // Página da série (spec/telas.md T9). `OTADemoSeason N`: a temporada N já escolhida.
            if let n = config.seasonDemo {
                let seasons = (try? await library.seasons(seriesId: arg)) ?? []
                if let season = seasons.first(where: { $0.indexNumber == n }) {
                    SeriesSeasonMemory.picks[arg] = season.id
                } else {
                    DemoMode.log("OTADemo error unknown season \(n) in route '\(raw)'")
                }
            }
            go(tab: .inicio, path: [.series(id: arg)])
        case "search":
            router.searchQuery = arg
            go(tab: .buscar, path: [])
        case "lista":
            go(tab: .lista, path: [])
        case "diario":
            // "Meu diário" (recursos.md §5.2), empilhado na Início.
            go(tab: .inicio, path: [.diario])
        case "falas":
            // "Caderno de falas" (recursos.md §6), empilhado na Início.
            go(tab: .inicio, path: [.falas])
        case "pedidos":
            // "Pedir um filme" / "Pedidos (N)" (recursos.md §9.1), empilhado na Início.
            go(tab: .inicio, path: [.pedidos])
        case "comunidade":
            // Comunidade (recursos.md §11.4): a aba dela.
            go(tab: .comunidade, path: [])
        case "canal":
            go(tab: .canal, path: [])
        case "painel":
            go(tab: .inicio, path: [.painel])
        case "dublagens":
            go(tab: .inicio, path: [.dublagens])
        case "dublagem", "dublagem-falas", "dublagem-gravar":
            let tela: DublagemTela = name == "dublagem" ? .cena : (name == "dublagem-falas" ? .falas : .gravar)
            go(tab: .inicio, path: [.dublagem(id: arg.isEmpty ? "demo-d1" : arg, tela: tela)])
        case "bolao" where knownMovie(arg):
            go(tab: .inicio, path: [.bolao(chave: library.movie(id: arg)?.movieKey ?? arg)])
        case "avisos":
            go(tab: .inicio, path: [.avisos])
        case "pessoa":
            // `pessoa:eu` = o próprio perfil; `pessoa:<id>` (padrão demo-vi).
            let meu = session.client?.userId ?? "demo"
            let uid = arg.isEmpty ? ComunidadeDemo.vi.id : (arg.lowercased() == "eu" ? meu : arg)
            go(tab: .inicio, path: [.pessoa(uid: uid)])
        case "resenha" where knownMovie(arg):
            // A resenha de Vi para o filme da rota.
            let chave = library.movie(id: arg)?.movieKey ?? arg
            go(tab: .inicio, path: [.resenha(chave: chave, uid: ComunidadeDemo.vi.id)])
        case "listacomunidade":
            // Uma lista da Comunidade (padrão: a de Vi; `demo-l3` é a minha).
            go(tab: .inicio, path: [.lista(id: arg.isEmpty ? ComunidadeDemo.listaVi : arg)])
        case "todos":
            go(tab: .inicio, path: [.grid(.todos)])
        case "genero":
            if !library.grid(.genero(arg)).items.isEmpty {
                go(tab: .inicio, path: [.grid(.genero(arg))])
            } else {
                DemoMode.log("OTADemo error unknown genre '\(arg)', falling back to home")
                resolved = "home"
                go(tab: .inicio, path: [])
            }
        case "colecao":
            let key = OTAText.norm(arg)
            if !library.grid(.colecao(key)).items.isEmpty {
                go(tab: .inicio, path: [.grid(.colecao(key))])
            } else {
                DemoMode.log("OTADemo error unknown collection '\(arg)', falling back to home")
                resolved = "home"
                go(tab: .inicio, path: [])
            }
        case "player", "player-tracks", "player-next":
            // Episódio (T11): a página da série embaixo, o player do episódio por cima.
            var episodeSeries: String?
            if library.movie(id: arg) == nil, let client = session.client,
               let episode = try? await client.item(id: arg), episode.isEpisode {
                episodeSeries = episode.seriesPageId
            }
            if let sid = episodeSeries {
                go(tab: .inicio, path: [.series(id: sid)])
                try? await Task.sleep(nanoseconds: 400_000_000)
                playback.play(itemId: arg, start: config.playerTime)
                return
            }
            if knownMovie(arg) {
                go(tab: .inicio, path: [.movie(id: arg)])
                try? await Task.sleep(nanoseconds: 400_000_000)
                // O player avisa quando ficou pronto (PlayerModel → playerReady()).
                playback.play(itemId: arg, start: config.playerTime)
                return
            }
            resolved = "home"
            go(tab: .inicio, path: [])
        default:
            if name == "serie" {
                DemoMode.log("OTADemo error unknown series '\(arg)' in route '\(raw)', falling back to home")
            }
            if !["detail", "resenha", "serie", "bolao"].contains(name) {
                DemoMode.log("OTADemo error unknown route '\(raw)', falling back to home")
            }
            resolved = "home"
            go(tab: .inicio, path: [])
        }

        await applyScroll()
        if config.menuDemo {
            // O ⋯ abre sozinho (DemoMenuReplica): deixa o balão subir.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        if let item = casaItem {
            switch config.casaDemo {
            case "eai"?:
                // Folha "E aí?" sobre o Detalhe.
                diario?.demoAbrirFolha(item)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            case "editor"?:
                // O editor da nota abre sozinho (NotaCuradorBloco); deixa a folha subir.
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            case "sono"?:
                // Folha "Você dormiu em 1:12:03." sobre o Detalhe (recursos.md §7.3).
                sono?.demoPerguntar(item)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            case "trapaca"?:
                // "Esse é da Nossa lista. Assistir sem Vi?" sobre o Detalhe (recursos.md §8).
                nossaLista?.demoTrapaca(item)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            case "escrever"?:
                // Folha "Escrever resenha" sobre o Detalhe (recursos.md §11.4).
                comunidade?.demoAbrirEscrita(item)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            case "adicionarlista"?, "editarperfil"?, "editorlista"?:
                // A folha abre sozinha (ComunidadeDaComunidade / perfil / lista); deixa ela subir.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            case "comquem"?, "pedir"?:
                // A folha abre sozinha (NossaListaBotao / LombadasGrade); deixa ela subir.
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            default:
                break
            }
        }
        #if DEBUG
        if let mode = config.castDemo {
            // Mini barra / controle da TV com uma transmissão de mentira; o fundo é o da Pedra Filosofal.
            let pedra = library.movies.first { $0.name.localizedCaseInsensitiveContains("Pedra Filosofal") }
            cast.demoShow(mode: mode, item: pedra)
            // Deixa o controle subir e o fundo carregar.
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
        if let modo = config.cartaoDemo, let client = session.client {
            await CartaoTVDemo.unico.rodar(modo, filmes: library.movies, client: client)
        }
        #endif
        printReady(route: resolved, scroll: config.scroll)
    }

    // MARK: Recursos da casa (OTADemoCasa)

    /// Pessoas, notas, chegados, canhotos e avaliações de mentira, só na memória (sem `/api`).
    /// Devolve o filme usado (o da rota, senão o Prisioneiro de Azkaban).
    private func aplicarCasaDemo(_ mode: String, arg: String) -> BaseItem? {
        let filmes = library.movies
        func achar(_ nome: String) -> BaseItem? {
            filmes.first { $0.name.localizedCaseInsensitiveContains(nome) }
        }
        let routeItem = arg.isEmpty ? nil : library.movie(id: arg)
        guard let alvo = routeItem ?? achar("Azkaban") ?? filmes.first else {
            DemoMode.log("OTADemo error OTADemoCasa without films")
            return nil
        }
        let uid = session.client?.userId ?? "demo"
        let admin = mode == "admin" || mode == "editor" || mode == "cena" || mode == "pedidosadmin"
        let ota = CasaPessoa(id: admin ? uid : "demo-ota", nome: "ota", admin: true)
        let vi = CasaPessoa(id: "demo-vi", nome: "vi")
        let mae = CasaPessoa(id: "demo-mae", nome: "mãe")
        let eu = admin ? ota : CasaPessoa(id: uid, nome: session.userName, admin: false)

        // Nota do curador (§3) no filme da rota, com a cena pós-créditos 1 min antes do fim.
        var notas: [String: CasaNota] = [:]
        if ["nota", "admin", "editor", "cena", "chegou", "copia"].contains(mode) {
            let dur = alvo.runtimeSec
            notas[alvo.movieKey] = CasaNota(
                texto: "O melhor da saga. Repare no Salgueiro Lutador mudando com as estações.",
                posCreditos: dur > 120 ? dur - 60 : nil,
                autor: ota, itemId: alvo.id, titulo: alvo.name)
        }

        // Chegou na Cápsula (§4): três chegados na Início e uma cópia nova.
        var chegados: [BaseItem] = []
        var copiaNova: BaseItem?
        if mode == "chegou" {
            chegados = ["Cantiga", "Incêndios", "Devoradores"].compactMap { achar($0) }
            copiaNova = achar("Pedra Filosofal")
            if let c = chegados.first {
                notas[c.movieKey] = CasaNota(chegada: "chegou a pedido da Vi", autor: ota, itemId: c.id, titulo: c.name)
            }
            if chegados.count > 1 {
                let c = chegados[1]
                notas[c.movieKey] = CasaNota(chegada: "chegou a pedido da mãe", autor: ota, itemId: c.id, titulo: c.name)
            }
        } else if mode == "copia" {
            copiaNova = alvo
        }

        // Nossa lista (§8) com Vi: o filme da rota (paramos em 1:12), La La Land e Aranhaverso.
        var nossa: [CasaNossaLista] = []
        if ["nossa", "comquem", "trapaca"].contains(mode) {
            var chaves = Set<String>()
            var itensNossa: [CasaNossaListaItem] = []
            let candidatos: [BaseItem] = [alvo] + ["La La Land", "No Aranhaverso"].compactMap { achar($0) }
            for m in candidatos where !chaves.contains(m.movieKey) {
                chaves.insert(m.movieKey)
                itensNossa.append(CasaNossaListaItem(chave: m.movieKey, itemId: m.id, titulo: m.name,
                                                     por: vi, em: CasaLocal.iso(Date())))
            }
            nossa = [CasaNossaLista(com: vi, itens: itensNossa,
                                    progresso: [alvo.movieKey: CasaProgressoConjunto(seg: 4320)])]
        }

        casa?.aplicarDemo(eu: eu, pessoas: [vi, mae], notas: notas, nossaLista: nossa)
        aplicarPedidosDemo(mode, eu: eu, vi: vi, mae: mae, achar: achar)
        // Comunidade (§11.5): feed, perfis, resenhas, listas e avisos de mentira.
        if let comunidade {
            ComunidadeDemo.aplicar(mode, alvo: alvo, achar: achar, eu: CasaPessoa(id: eu.id, nome: eu.nome),
                                   store: comunidade)
        }
        if !chegados.isEmpty || copiaNova != nil {
            chegou?.aplicarDemo(chegados: chegados, copiaNova: copiaNova)
        }

        // Diário de canhotos (§5): 13 sessões, uma a cada 3 dias, às 21:40.
        var vistos: [BaseItem] = []
        var avaliacoes: [CasaAvaliacao] = []
        var porChave: [String: CasaDiarioFilme] = [:]
        if mode == "diario" {
            let nomes = ["Pedra Filosofal", "Câmara Secreta", "Azkaban", "Cálice de Fogo", "Esperança",
                         "No Aranhaverso", "La La Land", "Ordem da Fênix", "Cantiga", "Incêndios",
                         "Através do Aranhaverso", "Devoradores", "Enigma do Príncipe"]
            let lista: [BaseItem] = nomes.compactMap { achar($0) }
            let hoje = Calendar.current.startOfDay(for: Date())
            let frases: [String?] = ["chorei no final", nil, "o vira-tempo!", nil, "ainda arrepia"]
            let primeiraAvaliada = lista.count - frases.count
            for (i, m) in lista.enumerated() {
                let dias = Double((lista.count - i) * 3)
                let quando = hoje.addingTimeInterval(-dias * 86_400 + 21 * 3600 + 40 * 60)
                var ud = m.userData ?? UserItemData()
                ud.played = true
                ud.lastPlayedDate = CasaLocal.iso(quando)
                vistos.append(m.withUserData(ud))
                if i >= primeiraAvaliada {
                    let k = i - primeiraAvaliada
                    let com: [String] = k % 2 == 0 ? [vi.id] : []
                    avaliacoes.append(CasaAvaliacao(chave: m.movieKey, itemId: m.id, titulo: m.name,
                                                    estrelas: 5 - (k % 2), frase: frases[k], com: com,
                                                    em: CasaLocal.iso(quando.addingTimeInterval(9000))))
                }
            }
        }
        if mode == "nacasa" {
            // Já avaliou: as avaliações de Vi e da mãe aparecem abaixo da sinopse.
            let minha = CasaAvaliacao(chave: alvo.movieKey, itemId: alvo.id, titulo: alvo.name,
                                      estrelas: 4, frase: nil, com: [vi.id])
            porChave[alvo.movieKey] = CasaDiarioFilme(
                minha: minha,
                outras: [CasaAvaliacaoOutra(de: vi, estrelas: 5, frase: "o vira-tempo!"),
                         CasaAvaliacaoOutra(de: mae, estrelas: 4, frase: "chorei com o Bicuço")],
                contagem: 2)
        } else if mode == "eai" {
            porChave[alvo.movieKey] = CasaDiarioFilme(minha: nil, outras: [], contagem: 2)
        }
        diario?.aplicarDemo(vistos: vistos, avaliacoes: avaliacoes, filmes: porChave)

        // Modo inglês (§6): áudio em inglês e "Só quando eu pedir" ligado no filme da rota.
        if mode == "ingles", let eng = alvo.audioStreams.first(where: { InglesConta.ehIngles($0.language) }) {
            LocalPrefs.rememberSelection(TrackSelection(audio: eng.index, sub: -1), itemId: alvo.id,
                                         source: alvo.firstMediaSource, userId: session.user?.id)
            InglesLocal.guardar(true, uid: uid, itemId: alvo.id)
        }
        // Caderno de falas (§6): falas guardadas em três filmes, só na memória.
        if mode == "falas" {
            let agora = Date()
            var falas: [Fala] = []
            let exemplos: [(String, [(Double, String)])] = [
                ("Azkaban", [(1712.4, "Fica perto de mim e não olha para trás."),
                             (3901.0, "— Você está bem?\n— Nunca estive melhor.")]),
                ("La La Land", [(2310.6, "A gente sempre volta para a música que ama.")]),
                ("Aranhaverso", [(845.2, "Ninguém nasce sabendo pular de prédio."),
                                 (5120.8, "Eu ainda estou aprendendo a ser eu.")]),
            ]
            var minutos = 0.0
            for (nome, linhas) in exemplos {
                guard let m = achar(nome) else { continue }
                for (t, texto) in linhas {
                    minutos += 1
                    falas.append(Fala(chave: m.movieKey, itemId: m.id, titulo: m.name, t: t, texto: texto,
                                      quando: CasaLocal.iso(agora.addingTimeInterval(-minutos * 3600))))
                }
            }
            FalasLocal.gravar(falas, uid: uid)
        }
        // Modo cama (§7.3): dormiu no filme da rota em 1:12:03 (a cena começou em 1:11:30).
        if mode == "sono" {
            SonoLocal.gravar(SonoMarca(chave: alvo.movieKey, t: 4323, inicioCena: 4290), uid: uid)
        }
        DemoMode.log("OTADemo casa mode=" + mode + " item=" + alvo.id)
        return alvo
    }

    /// Pedidos e lombadas (§9), só na memória: `pedidos` (os meus), `pedidosadmin` (todos, admin),
    /// `pedidochegou` (a faixa da Início), `lombadas` / `pedir` (a saga de Jogos Vorazes com três
    /// partes faltando; `pedir` abre o "Pedir este filme?").
    private func aplicarPedidosDemo(_ mode: String, eu: CasaPessoa, vi: CasaPessoa, mae: CasaPessoa,
                                    achar: (String) -> BaseItem?) {
        guard ["pedidos", "pedidosadmin", "pedidochegou", "lombadas", "pedir"].contains(mode) else { return }
        func dias(_ n: Double) -> String { CasaLocal.iso(Date().addingTimeInterval(-n * 86_400)) }
        let pedra = achar("Pedra Filosofal")
        let chegou = CasaPedido(id: "demo-p-chegou", de: eu, titulo: pedra?.name ?? "Harry Potter e a Pedra Filosofal",
                                ano: pedra?.productionYear ?? 2001, status: "chegou",
                                resposta: "já está na Cápsula", criado: dias(9), atualizado: dias(1))
        var lista: [CasaPedido] = []
        var faixas: [CasaPedido] = []
        switch mode {
        case "pedidos":
            lista = [
                CasaPedido(id: "demo-p1", de: eu, titulo: "Aftersun", ano: 2022,
                           recado: "a Vi disse que é lindo", criado: dias(0.2)),
                CasaPedido(id: "demo-p2", de: eu, titulo: "Duna: Parte Dois", ano: 2024, status: "vou_buscar",
                           resposta: "chega no fim de semana", criado: dias(2)),
                chegou,
                CasaPedido(id: "demo-p3", de: eu, titulo: "Retrato de uma Jovem em Chamas", ano: 2019,
                           status: "nao_achei", resposta: "não achei em boa qualidade", criado: dias(20)),
            ]
        case "pedidosadmin":
            lista = [
                CasaPedido(id: "demo-a1", de: vi, titulo: "Aftersun", ano: 2022,
                           recado: "dizem que é lindo", criado: dias(0.2)),
                CasaPedido(id: "demo-a2", de: mae, titulo: "Central do Brasil", ano: 1998, criado: dias(1)),
                CasaPedido(id: "demo-a3", de: vi, titulo: "Duna: Parte Dois", ano: 2024, status: "vou_buscar",
                           resposta: "chega no fim de semana", criado: dias(3)),
                CasaPedido(id: "demo-a4", de: mae, titulo: pedra?.name ?? "Harry Potter e a Pedra Filosofal",
                           ano: pedra?.productionYear ?? 2001, status: "chegou", criado: dias(9)),
                CasaPedido(id: "demo-a5", de: vi, titulo: "Retrato de uma Jovem em Chamas", ano: 2019,
                           status: "nao_achei", resposta: "não achei em boa qualidade", criado: dias(20)),
            ]
        case "pedidochegou":
            lista = [chegou]
            faixas = [chegou]
        default:
            break
        }
        // A saga de Jogos Vorazes no TMDB: O Final (2015) e A Cantiga (2023) estão no acervo.
        let saga = CasaSaga(nome: "Jogos Vorazes", partes: [
            CasaSagaParte(tmdbId: 70160, titulo: "Jogos Vorazes", ano: 2012),
            CasaSagaParte(tmdbId: 101299, titulo: "Jogos Vorazes: Em Chamas", ano: 2013),
            CasaSagaParte(tmdbId: 131631, titulo: "Jogos Vorazes: A Esperança – Parte 1", ano: 2014),
            CasaSagaParte(tmdbId: 131634, titulo: "Jogos Vorazes: A Esperança - O Final", ano: 2015),
            CasaSagaParte(tmdbId: 695721, titulo: "Jogos Vorazes: A Cantiga dos Pássaros e das Serpentes", ano: 2023),
        ])
        let lombadas = mode == "lombadas" || mode == "pedir"
        casa?.aplicarDemoPedidos(lista, tmdb: lombadas)
        pedidos?.aplicarDemo(faixas: faixas, sagas: lombadas ? ["jogos vorazes": saga] : [:])
    }

    private func go(tab: AppTab, path: [Route]) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            router.isAvatarMenuOpen = false
            router.tab = tab
            switch tab {
            case .inicio: router.homePath = path
            case .buscar: router.searchPath = path
            case .lista: router.listPath = path
            case .canal: router.canalPath = path
            case .comunidade: router.comunidadePath = path
            }
        }
        scrollTarget = (tab, path.isEmpty)
    }

    // MARK: Rolagem (§3.5)

    func register(_ probe: DemoScrollProbeView) {
        probes.removeAll { $0.view == nil }
        probes.append(WeakProbe(view: probe))
    }

    private func applyScroll() async {
        // Deixa a página renderizar (as prateleiras aparecem com o fade de 0,45 s).
        try? await Task.sleep(nanoseconds: 900_000_000)
        guard config.scroll > 0, let target = scrollTarget else { return }
        for _ in 0..<24 {
            let candidates = probes.compactMap(\.view).filter {
                $0.window != nil && $0.tab == target.tab && $0.isRoot == target.isRoot
            }
            if let probe = candidates.last, let sv = probe.enclosingScrollView {
                sv.layoutIfNeeded()
                let inset = sv.adjustedContentInset
                let maxY = max(0, sv.contentSize.height + inset.top + inset.bottom - sv.bounds.height)
                if sv.contentSize.height > sv.bounds.height || maxY > 0 {
                    let y = min(config.scroll, maxY)
                    sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: y - inset.top), animated: false)
                    // Deixa a barra do topo trocar para o estado sólido.
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    return
                }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        DemoMode.log("OTADemo error could not apply scroll \(config.scroll)")
    }

    // MARK: Pronto (§3.8)

    func playerReady() {
        printReady(route: config.route, scroll: 0)
    }

    private func printReady(route: String, scroll: Double) {
        guard !readyPrinted else { return }
        readyPrinted = true
        let n = scroll.rounded() == scroll ? String(Int(scroll)) : String(scroll)
        DemoMode.log("OTADemo ready route=\(route) scroll=\(n) orientation=\(config.orientation.rawValue)")
    }
}

// MARK: - Sonda de rolagem (acha a UIScrollView da OTAScrollView)

/// Vai no fundo do conteúdo da OTAScrollView (só no modo demo) e se registra no diretor.
struct DemoScrollProbe: UIViewRepresentable {
    let tab: AppTab
    let isRoot: Bool

    func makeUIView(context: Context) -> DemoScrollProbeView {
        let v = DemoScrollProbeView()
        v.tab = tab
        v.isRoot = isRoot
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ uiView: DemoScrollProbeView, context: Context) {
        uiView.tab = tab
        uiView.isRoot = isRoot
    }
}

final class DemoScrollProbeView: UIView {
    var tab: AppTab = .inicio
    var isRoot = true

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DemoDirector.shared?.register(self)
    }

    var enclosingScrollView: UIScrollView? {
        var v = superview
        while let current = v {
            if let sv = current as? UIScrollView { return sv }
            v = current.superview
        }
        return nil
    }
}

// MARK: - ⋯ aberto nas capturas (OTADemoMenu)

/// Um item do menu ⋯ como o sistema desenha (texto à esquerda, símbolo à direita).
struct DemoMenuEntry: Hashable {
    let title: String
    let systemImage: String
}

/// O menu do sistema não abre por código: nas capturas, um balão com os mesmos itens, na
/// mesma ordem, preso ao botão ⋯. Fora do modo demo com `OTADemoMenu`, não muda nada.
struct DemoMenuReplicaModifier: ViewModifier {
    let entries: [DemoMenuEntry]
    @State private var shown = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if DemoMode.config?.menuDemo == true {
            content
                .popover(isPresented: $shown) {
                    DemoMenuReplica(entries: entries)
                        .presentationCompactAdaptation(.popover)
                }
                .task {
                    // Depois da página (e da rolagem) assentar.
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    shown = true
                }
        } else {
            content
        }
    }
}

struct DemoMenuReplica: View {
    let entries: [DemoMenuEntry]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { pair in
                if pair.offset > 0 {
                    Divider()
                }
                HStack(spacing: 12) {
                    Text(pair.element.title)
                        .font(.body)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Image(systemName: pair.element.systemImage)
                        .font(.body)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }
        .frame(width: 270)
    }
}

extension View {
    /// `OTADemoMenu`: o ⋯ aparece aberto (só nas capturas).
    func demoMenuReplica(_ entries: [DemoMenuEntry]) -> some View {
        modifier(DemoMenuReplicaModifier(entries: entries))
    }
}
