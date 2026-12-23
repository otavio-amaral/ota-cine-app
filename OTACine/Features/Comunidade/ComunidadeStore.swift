import SwiftUI
import Combine

// Comunidade, o "Letterboxd da casa" (spec/recursos.md §11): feed, pessoas, perfis, resenhas,
// curtidas, comentários, listas e avisos. Tudo vem da API da casa; sem a API (§0.2), com o
// servidor antigo (404) ou para quem está em PESSOAS_OCULTAS (403 `oculta`) a Comunidade some.
// No modo demo nada vai à rede: os dados vêm de `aplicarDemo` (OTADemoCasa).

@MainActor
final class ComunidadeStore: ObservableObject {
    enum Carga: Equatable, Sendable {
        case nada
        case carregando
        case pronto
        case falhou
        /// A coisa pedida não existe mais (resenha ou lista apagada).
        case sumiu
    }

    /// Folha "Escrever resenha" (§11.4).
    struct Escrita: Identifiable, Equatable {
        let id = UUID()
        let chave: String
        let itemId: String?
        let titulo: String
        let ano: Int?
    }

    /// Abas do perfil.
    enum AbaPerfil: String, CaseIterable, Sendable {
        case diario
        case resenhas
        case listas
        case numeros

        var titulo: String {
            switch self {
            case .diario: return ComunidadeTexto.diario
            case .resenhas: return ComunidadeTexto.resenhas
            case .listas: return ComunidadeTexto.listas
            case .numeros: return ComunidadeTexto.numeros
            }
        }
    }

    // MARK: Estado publicado

    /// A Comunidade aparece (entradas na barra e no menu, "Da comunidade" no Detalhe).
    @Published private(set) var disponivel = false
    /// 403 `oculta` (§11.0): a pessoa está fora da Comunidade. O Detalhe também não mostra o
    /// "Na casa" antigo (o site não mostra nada); servidor sem §11 continua com o "Na casa".
    @Published private(set) var oculta = false
    /// Avisos não lidos (o ponto vermelho e o número do sino).
    @Published private(set) var naoLidos = 0 {
        // O ponto da aba lê `casa.avisos`: os dois andam juntos.
        didSet { if naoLidos != oldValue { casa.trocarAvisos(naoLidos) } }
    }

    /// "Assistindo agora" (§11.3), uma linha por pessoa, na ordem do servidor.
    @Published private(set) var vivos: [ComunidadeVivo] = []
    /// Resenhas recentes da seção "Na casa" da Início (o último desenho fica guardado).
    @Published private(set) var naCasaResenhas: [ComunidadeFeedItem] = []

    @Published private(set) var pessoas: [ComunidadePessoaResumo] = []
    @Published private(set) var feed: [ComunidadeFeedItem] = []
    @Published private(set) var feedMais = false
    @Published private(set) var feedCarga: Carga = .nada
    @Published private(set) var feedCarregandoMais = false

    @Published private(set) var listas: [ComunidadeLista] = []
    @Published private(set) var listasCarga: Carga = .nada

    /// Por id normalizado (`CasaPessoa.normalize`).
    @Published private(set) var perfis: [String: ComunidadePerfil] = [:]
    @Published private(set) var perfilCarga: [String: Carga] = [:]
    @Published private(set) var perfilCarregandoMais: Set<String> = []
    @Published private(set) var resenhasDe: [String: ComunidadeResenhasPagina] = [:]
    @Published private(set) var listasDe: [String: [ComunidadeLista]] = [:]

    /// `GET /api/comunidade/filme/:chave` por chave.
    @Published private(set) var filmes: [String: ComunidadeFilme] = [:]
    /// A própria avaliação por chave (`minha` de `GET /api/diario/:chave`).
    @Published private(set) var minhas: [String: ComunidadeMinha] = [:]
    /// Toda resenha já vista, por alvo (`r:<chave>:<uid>`).
    @Published private(set) var resenhas: [String: ComunidadeResenha] = [:]
    @Published private(set) var resenhaCarga: [String: Carga] = [:]
    /// Comentários por alvo, em ordem de data.
    @Published private(set) var comentarios: [String: [ComunidadeComentario]] = [:]
    /// Listas completas (com `filmes`) por id.
    @Published private(set) var listasCompletas: [String: ComunidadeLista] = [:]
    @Published private(set) var listaCarga: [String: Carga] = [:]
    @Published private(set) var avisos: [ComunidadeAviso] = []
    @Published private(set) var avisosCarga: Carga = .nada

    /// Curtidas mexidas aqui (valem sobre o que veio em qualquer resposta).
    @Published private(set) var curtidas: [String: ComunidadeCurtida] = [:]
    /// Número de comentários conhecido depois de ler/mexer na lista de um alvo.
    @Published private(set) var contagemComentarios: [String: Int] = [:]
    /// Spoilers que a pessoa mandou mostrar.
    @Published private(set) var spoilersAbertos: Set<String> = []
    /// Folha "Escrever resenha" aberta (o RootView apresenta).
    @Published var escrita: Escrita?
    /// Capturas: aba inicial do perfil (`-OTADemoCasa numeros`).
    @Published private(set) var demoAba: AbaPerfil?
    /// Capturas: a aba "Listas" da Comunidade abre direto.
    @Published private(set) var demoAbaListas = false
    /// Capturas: a folha "Adicionar a uma lista" abre sozinha no Detalhe.
    @Published private(set) var demoAdicionarLista = false
    /// Capturas: o editor da lista abre sozinho na tela da lista.
    @Published private(set) var demoEditarLista = false
    /// Capturas: a folha "Editar perfil" abre sozinha.
    @Published private(set) var demoEditarPerfil = false

    // MARK: Dependências

    private let session: SessionStore
    private let casa: CasaStore
    private let library: LibraryStore
    private let toasts: ToastCenter
    private let isDemo = DemoMode.isActive
    private var cancellables = Set<AnyCancellable>()
    /// Muda a cada troca de conta: respostas atrasadas de outra pessoa são jogadas fora.
    private var geracao = 0
    /// `GET /api/avisos` já respondeu nesta conta (a Comunidade existe para a pessoa).
    private var conferida = false
    private var conferindo = false
    /// Fora da Comunidade: 403 `oculta` ou servidor sem §11 (404).
    private var fora = false
    /// Capturas: a Comunidade de mentira foi ligada.
    private var demoLigada = false
    /// chave do filme → itemId da biblioteca (refeito quando a lista muda).
    private var indicePorChave: [String: String] = [:]
    private var indiceRevisao = -1
    /// Quando a primeira página do feed chegou (vale 60 s, como no site).
    private var feedEm: Date?
    /// Última leitura da seção "Na casa" (no máximo uma a cada 15 s).
    private var naCasaEm: Date?
    private var naCasaLendo = false

    init(session: SessionStore, casa: CasaStore, library: LibraryStore, toasts: ToastCenter) {
        self.session = session
        self.casa = casa
        self.library = library
        self.toasts = toasts
        casa.estadoAplicado
            .sink { [weak self] in self?.estadoMudou() }
            .store(in: &cancellables)
    }

    // MARK: Conta

    func entrouConta() { limpar() }
    func saiuConta() { limpar() }

    private func limpar() {
        geracao += 1
        conferida = false
        conferindo = false
        fora = false
        oculta = false
        disponivel = false
        naoLidos = 0
        vivos = []
        naCasaResenhas = []
        naCasaEm = nil
        naCasaLendo = false
        feedEm = nil
        pessoas = []
        feed = []
        feedMais = false
        feedCarga = .nada
        feedCarregandoMais = false
        listas = []
        listasCarga = .nada
        perfis = [:]
        perfilCarga = [:]
        perfilCarregandoMais = []
        resenhasDe = [:]
        listasDe = [:]
        filmes = [:]
        minhas = [:]
        resenhas = [:]
        resenhaCarga = [:]
        comentarios = [:]
        listasCompletas = [:]
        listaCarga = [:]
        avisos = []
        avisosCarga = .nada
        curtidas = [:]
        contagemComentarios = [:]
        spoilersAbertos = []
        escrita = nil
        if !isDemo { demoLigada = false }
    }

    /// Pacote inicial novo (`/api/estado`): número de avisos e, na primeira vez, a checagem de
    /// que a pessoa está na Comunidade (`GET /api/avisos`, 403 `oculta` = fora).
    private func estadoMudou() {
        if isDemo {
            disponivel = demoLigada
            return
        }
        guard casa.temAPI == true else {
            disponivel = false
            naoLidos = 0
            return
        }
        if !fora { naoLidos = casa.avisos }
        if conferida {
            disponivel = !fora
        } else if !conferindo {
            conferindo = true
            Task { @MainActor in await self.conferir() }
        }
    }

    private func conferir() async {
        let g = geracao
        guard let api = casa.api else {
            conferindo = false
            return
        }
        do {
            let r = try await api.comunidadeAvisos()
            guard g == geracao else { return }
            avisos = r.itens
            avisosCarga = .pronto
            naoLidos = r.naoLidos
            conferida = true
        } catch let e as CasaAPIError {
            guard g == geracao else { return }
            switch e {
            case .cancelado, .login:
                conferindo = false
                return
            case .http(let code, _) where code == 403 || code == 404:
                // 403 `oculta` (§11.0) ou servidor sem as rotas da Comunidade.
                if code == 404 || e.comunidadeOculta { fora = true }
                if e.comunidadeOculta { oculta = true }
                conferida = true
            default:
                // Erro de rede ou do servidor: a Comunidade aparece e mostra o erro na tela.
                conferida = true
            }
        } catch {
            guard g == geracao else { return }
            conferida = true
        }
        conferindo = false
        disponivel = conferida && !fora && casa.temAPI == true
        if fora { naoLidos = 0 }
    }

    /// 403 `oculta` em qualquer rota esconde a Comunidade.
    private func tratar(_ error: Error) {
        guard let e = error as? CasaAPIError, e.comunidadeOculta else { return }
        fora = true
        oculta = true
        disponivel = false
        naoLidos = 0
        vivos = []
        naCasaResenhas = []
    }

    private static func relatar(_ error: Error) -> Bool {
        guard let e = error as? CasaAPIError else { return true }
        return e != .login && e != .cancelado
    }

    /// Cliente da API, só quando a Comunidade pode ser usada.
    private var api: CasaAPI? {
        guard !isDemo, !fora, casa.temAPI == true else { return nil }
        return casa.api
    }

    // MARK: Quem sou eu

    var meuId: String? {
        if let eu = casa.eu, !eu.id.isEmpty { return eu.id }
        return OTAText.nonEmpty(session.client?.userId)
    }

    func ehEu(_ id: String?) -> Bool {
        guard let id, !id.isEmpty else { return false }
        if let eu = casa.eu, eu.isSame(asUserId: id) { return true }
        return CasaPessoa(id: session.client?.userId ?? "", nome: "").isSame(asUserId: id)
    }

    var eu: CasaPessoa {
        if let e = casa.eu, !e.id.isEmpty { return CasaPessoa(id: e.id, nome: e.nome) }
        return CasaPessoa(id: session.client?.userId ?? "", nome: session.userName)
    }

    private func k(_ uid: String) -> String { CasaPessoa.normalize(uid) }

    // MARK: Filmes da biblioteca

    /// O filme na biblioteca pelo `itemId` ou, se o arquivo foi trocado, pela chave (§0.1).
    func item(itemId: String?, chave: String?) -> BaseItem? {
        // Filmes e séries (o `C.movies()` do web v35: listas e resenhas de séries, spec/telas.md T12).
        if let itemId, let m = library.movie(id: itemId) ?? library.seriesItem(id: itemId) { return m }
        guard let chave, !chave.isEmpty else { return nil }
        if indiceRevisao != library.revision || (indicePorChave.isEmpty && !library.moviesAndSeries.isEmpty) {
            var idx: [String: String] = [:]
            for m in library.movies { idx[m.movieKey] = m.id }
            for s in library.series where idx[s.movieKey] == nil { idx[s.movieKey] = s.id }
            indicePorChave = idx
            indiceRevisao = library.revision
        }
        return indicePorChave[chave].flatMap { library.movie(id: $0) ?? library.seriesItem(id: $0) }
    }

    /// Nome para mostrar (`tituloDe` do site): o da biblioteca vence o guardado.
    func nomeDoFilme(itemId: String?, chave: String?, titulo: String?, serie: Bool = false) -> String {
        if let m = item(itemId: itemId, chave: chave) { return m.name }
        return titulo ?? (serie ? ComunidadeTexto.umaSerie : ComunidadeTexto.umFilme)
    }

    /// Já vi o filme (o spoiler aparece direto): visto no Jellyfin ou a própria resenha existe.
    func jaVi(chave: String, itemId: String?) -> Bool {
        if minhas[chave] != nil { return true }
        guard let m = item(itemId: itemId, chave: chave) else { return false }
        return library.isPlayed(m)
    }

    /// O texto da resenha aparece desfocado com "Tem spoiler · Mostrar".
    func escondeSpoiler(_ r: ComunidadeResenha) -> Bool {
        guard r.spoiler, r.corpo != nil else { return false }
        if ehEu(r.de.id) || spoilersAbertos.contains(r.alvo) { return false }
        return !jaVi(chave: r.chave, itemId: r.itemId)
    }

    func mostrarSpoiler(_ alvo: String) {
        spoilersAbertos.insert(alvo)
    }

    // MARK: Curtidas e contagens

    func curtida(_ alvo: String, euCurti: Bool, total: Int) -> ComunidadeCurtida {
        curtidas[alvo] ?? ComunidadeCurtida(curtido: euCurti, total: total)
    }

    func numeroComentarios(_ alvo: String, base: Int) -> Int {
        contagemComentarios[alvo] ?? base
    }

    /// Liga/desliga a curtida (`POST /api/curtir`), já pintando o novo estado.
    func curtir(alvo: String, euCurti: Bool, total: Int) {
        let atual = curtida(alvo, euCurti: euCurti, total: total)
        let novo = ComunidadeCurtida(curtido: !atual.curtido, total: max(0, atual.total + (atual.curtido ? -1 : 1)))
        curtidas[alvo] = novo
        if isDemo { return }
        guard let api else {
            curtidas[alvo] = atual
            return
        }
        let g = geracao
        Task { @MainActor in
            do {
                let r = try await api.comunidadeCurtir(alvo: alvo)
                guard g == self.geracao else { return }
                self.curtidas[alvo] = r
            } catch {
                guard g == self.geracao else { return }
                self.curtidas[alvo] = atual
                self.tratar(error)
                if Self.relatar(error) { self.toasts.show(ComunidadeTexto.naoSalvou) }
            }
        }
    }

    // MARK: Guardar o que chega

    private func guardar(_ lista: [ComunidadeResenha]) {
        guard !lista.isEmpty else { return }
        var novo = resenhas
        for r in lista where !r.chave.isEmpty && !r.de.id.isEmpty {
            novo[r.alvo] = r
        }
        if novo != resenhas { resenhas = novo }
    }

    private func guardarFeed(_ itens: [ComunidadeFeedItem]) {
        guardar(itens.compactMap { $0.avaliacao })
    }

    /// Resenha conhecida pelo alvo.
    func resenha(_ alvo: String) -> ComunidadeResenha? { resenhas[alvo] }

    // MARK: Assistindo agora e "Na casa"

    /// `GET /api/comunidade/agora`. Erro (ou servidor sem a rota): fica o que já havia.
    func carregarVivos() async {
        guard !isDemo, let api else { return }
        let g = geracao
        do {
            let r = try await api.comunidadeAgora()
            guard g == geracao else { return }
            if vivos != r { vivos = r }
        } catch {
            guard g == geracao else { return }
            tratar(error)
            if case .http(404, _)? = error as? CasaAPIError, !vivos.isEmpty { vivos = [] }
        }
    }

    /// A Comunidade ficou à vista: feed com mais de 60 s é lido de novo, e o sino é conferido.
    func abriuComunidade() async {
        guard !isDemo else {
            if feedCarga != .pronto { feedCarga = .pronto }
            return
        }
        let velho = feedEm.map { Date().timeIntervalSince($0) >= 60 } ?? true
        if velho || feed.isEmpty || pessoas.isEmpty { await carregarFeed() }
        await carregarAvisos()
    }

    /// Os outros que estão vendo algo agora (até 2), para a seção "Na casa".
    var naCasaVivos: [ComunidadeVivo] {
        Array(vivos.filter { !ehEu($0.de.id) }.prefix(2))
    }

    /// Resenhas com texto que cabem na seção "Na casa" (4 cartões ao todo).
    var naCasaCartoes: [ComunidadeFeedItem] {
        Array(naCasaResenhas.prefix(max(0, 4 - naCasaVivos.count)))
    }

    /// Lê a seção "Na casa" (`homeCasa` do site), no máximo a cada 15 s.
    func atualizarNaCasa() async {
        guard !isDemo, disponivel, !naCasaLendo, let api else { return }
        if let em = naCasaEm, Date().timeIntervalSince(em) < 15 { return }
        naCasaLendo = true
        let g = geracao
        await carregarVivos()
        guard g == geracao else { return }
        do {
            let r = try await api.comunidadeFeed()
            guard g == geracao else { return }
            guardarFeed(r.itens)
            let novas = Array(r.itens.filter { $0.tipo == .avaliou && $0.ehConversa }.prefix(4))
            if naCasaResenhas != novas { naCasaResenhas = novas }
            naCasaEm = Date()
        } catch {
            guard g == geracao else { return }
            tratar(error)
        }
        naCasaLendo = false
    }

    // MARK: Feed e pessoas

    /// `GET /api/comunidade/feed` (primeira página) e `GET /api/comunidade/pessoas`.
    func carregarFeed() async {
        if isDemo {
            if feedCarga != .pronto { feedCarga = .pronto }
            return
        }
        guard let api else {
            if feed.isEmpty { feedCarga = .falhou }
            return
        }
        if feedCarga == .carregando { return }
        if feed.isEmpty { feedCarga = .carregando }
        let g = geracao
        async let pessoasR: [ComunidadePessoaResumo]? = try? await api.comunidadePessoas()
        do {
            let r = try await api.comunidadeFeed()
            let ps = await pessoasR
            guard g == geracao else { return }
            guardarFeed(r.itens)
            if feed != r.itens { feed = r.itens }
            feedMais = r.mais
            if let ps, pessoas != ps { pessoas = ps }
            feedEm = Date()
            feedCarga = .pronto
        } catch {
            _ = await pessoasR
            guard g == geracao else { return }
            tratar(error)
            feedCarga = feed.isEmpty ? .falhou : .pronto
        }
    }

    /// Mais itens do feed ao chegar perto do fim (`antes` = o `t` do último).
    func carregarMaisFeed() async {
        guard !isDemo, feedMais, !feedCarregandoMais, let antes = feed.last?.t, let api else { return }
        feedCarregandoMais = true
        let g = geracao
        defer { if g == geracao { feedCarregandoMais = false } }
        guard let r = try? await api.comunidadeFeed(antes: antes) else { return }
        guard g == geracao else { return }
        guardarFeed(r.itens)
        let ids = Set(feed.map { $0.id })
        feed.append(contentsOf: r.itens.filter { !ids.contains($0.id) })
        feedMais = r.mais && !r.itens.isEmpty
    }

    /// Pessoa da fileira de avatares (ou do feed) pelo id.
    func pessoa(_ uid: String) -> CasaPessoa? {
        if let p = pessoas.first(where: { $0.pessoa.isSame(asUserId: uid) }) { return p.pessoa }
        if let p = perfis[k(uid)]?.pessoa, !p.id.isEmpty { return p }
        if ehEu(uid) { return eu }
        if let n = casa.nome(deId: uid) { return CasaPessoa(id: uid, nome: n) }
        return nil
    }

    // MARK: Listas (resumos)

    /// `GET /api/listas` (todas, mais novas primeiro).
    func carregarListas() async {
        if isDemo {
            listasCarga = .pronto
            return
        }
        guard let api else {
            if listas.isEmpty { listasCarga = .falhou }
            return
        }
        if listas.isEmpty { listasCarga = .carregando }
        let g = geracao
        do {
            let r = try await api.comunidadeListas()
            guard g == geracao else { return }
            if listas != r { listas = r }
            listasCarga = .pronto
        } catch {
            guard g == geracao else { return }
            tratar(error)
            listasCarga = listas.isEmpty ? .falhou : .pronto
        }
    }

    /// `GET /api/listas/:id` (a lista completa).
    func carregarLista(id: String) async {
        if isDemo {
            listaCarga[id] = listasCompletas[id] == nil ? .sumiu : .pronto
            return
        }
        guard let api else {
            if listasCompletas[id] == nil { listaCarga[id] = .falhou }
            return
        }
        if listasCompletas[id] == nil { listaCarga[id] = .carregando }
        let g = geracao
        do {
            let l = try await api.comunidadeLista(id: id)
            guard g == geracao else { return }
            listasCompletas[id] = l
            listaCarga[id] = .pronto
        } catch {
            guard g == geracao else { return }
            tratar(error)
            if case .http(404, _)? = error as? CasaAPIError {
                listasCompletas[id] = nil
                listaCarga[id] = .sumiu
            } else {
                listaCarga[id] = listasCompletas[id] == nil ? .falhou : .pronto
            }
        }
    }

    /// Resumo de uma lista que já passou por alguma resposta.
    func resumoLista(_ id: String) -> ComunidadeLista? {
        if let l = listasCompletas[id] { return l }
        if let l = listas.first(where: { $0.id == id }) { return l }
        for item in feed { if let l = item.lista, l.id == id { return l } }
        for (_, ls) in listasDe { if let l = ls.first(where: { $0.id == id }) { return l } }
        for (_, f) in filmes { if let l = f.listas.first(where: { $0.id == id }) { return l } }
        return nil
    }

    /// `POST /api/listas`. Devolve a lista criada (nil = erro, já avisado).
    func criarLista(titulo: String, descricao: String?, numerada: Bool,
                    filmes: [ComunidadeListaFilme]) async -> ComunidadeLista? {
        let t = String(titulo.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !t.isEmpty else { return nil }
        let desc = Self.descricaoLimpa(descricao)
        let fs = Self.filmesLimpos(filmes)
        if isDemo {
            let agora = CasaLocal.iso(Date())
            let l = ComunidadeLista(id: UUID().uuidString.lowercased(), de: eu, titulo: t, descricao: desc,
                                    numerada: numerada, criada: agora, atualizada: agora, filmes: fs)
            listasCompletas[l.id] = l
            trocarResumo(l, nova: true)
            toasts.show(ComunidadeTexto.listaSalva)
            return l
        }
        guard let api else {
            toasts.show(ComunidadeTexto.naoSalvou)
            return nil
        }
        let g = geracao
        do {
            let l = try await api.comunidadeCriarLista(titulo: t, descricao: desc, numerada: numerada, filmes: fs)
            guard g == geracao else { return nil }
            listasCompletas[l.id] = l
            trocarResumo(l, nova: true)
            toasts.show(ComunidadeTexto.listaSalva)
            return l
        } catch {
            guard g == geracao else { return nil }
            tratar(error)
            if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
            return nil
        }
    }

    /// `PUT /api/listas/:id` com os campos dados (só o dono). `toast` = o texto de sucesso.
    func salvarLista(id: String, campos: [String: Any], toast: String? = ComunidadeTexto.listaSalva) async -> ComunidadeLista? {
        guard let api else {
            if isDemo { return listasCompletas[id] }
            toasts.show(ComunidadeTexto.naoSalvou)
            return nil
        }
        let g = geracao
        do {
            let l = try await api.comunidadeSalvarLista(id: id, campos: campos)
            guard g == geracao else { return nil }
            listasCompletas[id] = l
            trocarResumo(l, nova: false)
            if let toast { toasts.show(toast) }
            return l
        } catch {
            guard g == geracao else { return nil }
            tratar(error)
            if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
            return nil
        }
    }

    /// Editor da lista: título, descrição, "Numerada" e os filmes na ordem (`PUT` com tudo).
    func editarLista(id: String, titulo: String, descricao: String?, numerada: Bool,
                     filmes: [ComunidadeListaFilme]) async -> ComunidadeLista? {
        let t = String(titulo.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !t.isEmpty else { return nil }
        let desc = Self.descricaoLimpa(descricao)
        let fs = Self.filmesLimpos(filmes)
        if isDemo {
            guard var l = listasCompletas[id] ?? resumoLista(id) else { return nil }
            l.titulo = t
            l.descricao = desc
            l.numerada = numerada
            l.filmes = fs
            l.qtd = fs.count
            l.capas = Array(fs.compactMap { $0.itemId }.prefix(4))
            l.atualizada = CasaLocal.iso(Date())
            listasCompletas[id] = l
            trocarResumo(l, nova: false)
            toasts.show(ComunidadeTexto.listaSalva)
            return l
        }
        return await salvarLista(id: id, campos: [
            "titulo": t,
            "descricao": Self.ou(desc),
            "numerada": numerada,
            "filmes": fs.map { $0.json },
        ])
    }

    /// Descrição até 500, nil quando vazia.
    private static func descricaoLimpa(_ d: String?) -> String? {
        guard let d else { return nil }
        let limpa = String(d.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        return limpa.isEmpty ? nil : limpa
    }

    /// Sem filmes repetidos, até 300, nota até 140 (só espaços = sem nota).
    private static func filmesLimpos(_ fs: [ComunidadeListaFilme]) -> [ComunidadeListaFilme] {
        var vistos = Set<String>()
        var out: [ComunidadeListaFilme] = []
        for f in fs where !f.chave.isEmpty && vistos.insert(f.chave).inserted {
            var novo = f
            let nota = (f.nota ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            novo.nota = nota.isEmpty ? nil : String(nota.prefix(140))
            out.append(novo)
        }
        return Array(out.prefix(300))
    }

    /// Um resumo de lista novo ou mudado em todo lugar onde ele aparece (grade, listas da pessoa,
    /// "Está em N listas" do filme, cartões do feed). `nova` = entra no topo da grade e das
    /// listas do dono (se já carregadas).
    private func trocarResumo(_ l: ComunidadeLista, nova: Bool) {
        var resumo = l
        resumo.filmes = []
        if let i = listas.firstIndex(where: { $0.id == l.id }) {
            listas[i] = resumo
        } else if nova {
            listas.insert(resumo, at: 0)
        }
        let dono = k(l.de.id)
        if var ls = listasDe[dono] {
            if let i = ls.firstIndex(where: { $0.id == l.id }) {
                ls[i] = resumo
            } else if nova {
                ls.insert(resumo, at: 0)
            }
            listasDe[dono] = ls
        } else if nova && isDemo {
            listasDe[dono] = [resumo]
        }
        // `l.filmes` vazio = só o resumo (não dá para saber quais filmes estão nela).
        for (chave, f) in filmes {
            var novo = f
            if let i = f.listas.firstIndex(where: { $0.id == l.id }) {
                if l.filmes.isEmpty || l.contem(chave) {
                    novo.listas[i] = resumo
                } else {
                    novo.listas.remove(at: i)
                }
            } else if !l.filmes.isEmpty && l.contem(chave) {
                // O filme entrou na lista: "Está em N listas" do Detalhe já conta com ela.
                novo.listas.insert(resumo, at: 0)
            } else {
                continue
            }
            filmes[chave] = novo
        }
        for i in feed.indices where feed[i].lista?.id == l.id {
            feed[i].lista = resumo
        }
    }

    /// Põe um filme no fim de uma lista minha: lê a lista e manda `filmes` inteiro (§11.3).
    func adicionar(_ filme: ComunidadeListaFilme, aLista id: String) async -> Bool {
        if isDemo {
            guard var l = listasCompletas[id] ?? resumoLista(id) else { return false }
            if !l.contem(filme.chave) { l.filmes.append(filme) }
            l.qtd = l.filmes.count
            l.capas = Array(l.filmes.compactMap { $0.itemId }.prefix(4))
            listasCompletas[id] = l
            trocarResumo(l, nova: false)
            toasts.show(ComunidadeTexto.adicionado(l.titulo))
            return true
        }
        guard let api else {
            toasts.show(ComunidadeTexto.naoSalvou)
            return false
        }
        let g = geracao
        do {
            let atual = try await api.comunidadeLista(id: id)
            guard g == geracao else { return false }
            if atual.contem(filme.chave) {
                listasCompletas[id] = atual
                toasts.show(ComunidadeTexto.adicionado(atual.titulo))
                return true
            }
            let filmes = (atual.filmes + [filme]).map { $0.json }
            let l = try await api.comunidadeSalvarLista(id: id, campos: ["filmes": filmes])
            guard g == geracao else { return false }
            listasCompletas[id] = l
            trocarResumo(l, nova: false)
            toasts.show(ComunidadeTexto.adicionado(l.titulo))
            return true
        } catch {
            guard g == geracao else { return false }
            tratar(error)
            if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
            return false
        }
    }

    /// `DELETE /api/listas/:id` (dono ou admin).
    func apagarLista(id: String) async -> Bool {
        if !isDemo {
            guard let api else { return false }
            let g = geracao
            do {
                try await api.comunidadeApagarLista(id: id)
                guard g == geracao else { return false }
            } catch {
                guard g == geracao else { return false }
                tratar(error)
                if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
                return false
            }
        }
        listasCompletas[id] = nil
        listaCarga[id] = .sumiu
        listas.removeAll { $0.id == id }
        feed.removeAll { $0.lista?.id == id }
        for (uid, ls) in listasDe { listasDe[uid] = ls.filter { $0.id != id } }
        for (chave, f) in filmes {
            var novo = f
            novo.listas.removeAll { $0.id == id }
            filmes[chave] = novo
        }
        comentarios[ComunidadeAlvo.lista(id)] = nil
        toasts.show(ComunidadeTexto.listaApagada)
        return true
    }

    // MARK: Perfil

    func perfil(_ uid: String) -> ComunidadePerfil? { perfis[k(uid)] }
    func cargaPerfil(_ uid: String) -> Carga { perfilCarga[k(uid)] ?? .nada }

    /// `GET /api/comunidade/perfil/:uid` (primeira página do diário).
    func carregarPerfil(_ uid: String) async {
        let key = k(uid)
        if isDemo {
            perfilCarga[key] = perfis[key] == nil ? .sumiu : .pronto
            return
        }
        guard let api else {
            if perfis[key] == nil { perfilCarga[key] = .falhou }
            return
        }
        if perfis[key] == nil { perfilCarga[key] = .carregando }
        let g = geracao
        do {
            let p = try await api.comunidadePerfil(uid: uid)
            guard g == geracao else { return }
            guardar(p.diario.compactMap { $0.avaliacao })
            if perfis[key] != p { perfis[key] = p }
            perfilCarga[key] = .pronto
        } catch {
            guard g == geracao else { return }
            tratar(error)
            if case .http(404, _)? = error as? CasaAPIError, perfis[key] == nil {
                perfilCarga[key] = .sumiu
            } else {
                perfilCarga[key] = perfis[key] == nil ? .falhou : .pronto
            }
        }
    }

    /// Mais sessões do diário do perfil.
    func carregarMaisDiario(_ uid: String) async {
        let key = k(uid)
        guard !isDemo, let atual = perfis[key], atual.mais, !perfilCarregandoMais.contains(key),
              let antes = atual.diario.last?.t, let api else { return }
        perfilCarregandoMais.insert(key)
        let g = geracao
        defer { if g == geracao { perfilCarregandoMais.remove(key) } }
        guard let p = try? await api.comunidadePerfil(uid: uid, antes: antes) else { return }
        guard g == geracao, var novo = perfis[key] else { return }
        guardar(p.diario.compactMap { $0.avaliacao })
        let ids = Set(novo.diario.map { $0.id })
        novo.diario.append(contentsOf: p.diario.filter { !ids.contains($0.id) })
        novo.mais = p.mais && !p.diario.isEmpty
        perfis[key] = novo
    }

    func resenhasDaPessoa(_ uid: String) -> ComunidadeResenhasPagina? { resenhasDe[k(uid)] }

    /// `GET /api/comunidade/perfil/:uid/avaliacoes` (`mais` = a próxima página).
    func carregarResenhasDe(_ uid: String, mais: Bool = false) async {
        let key = k(uid)
        guard !isDemo, let api else { return }
        let antes: String?
        if mais {
            guard let atual = resenhasDe[key], atual.mais, !perfilCarregandoMais.contains("r|" + key) else { return }
            antes = atual.itens.last?.atualizada
            guard antes != nil else { return }
            perfilCarregandoMais.insert("r|" + key)
        } else {
            antes = nil
        }
        let g = geracao
        defer { if mais, g == geracao { perfilCarregandoMais.remove("r|" + key) } }
        do {
            let r = try await api.comunidadeResenhasDe(uid: uid, antes: antes)
            guard g == geracao else { return }
            guardar(r.itens)
            if mais, let atual = resenhasDe[key] {
                let ids = Set(atual.itens.map { $0.alvo })
                resenhasDe[key] = ComunidadeResenhasPagina(itens: atual.itens + r.itens.filter { !ids.contains($0.alvo) },
                                                           mais: r.mais && !r.itens.isEmpty)
            } else {
                resenhasDe[key] = r
            }
        } catch {
            guard g == geracao else { return }
            tratar(error)
        }
    }

    func listasDaPessoa(_ uid: String) -> [ComunidadeLista]? { listasDe[k(uid)] }

    /// `GET /api/listas?de=<uid>`.
    func carregarListasDe(_ uid: String) async {
        let key = k(uid)
        guard !isDemo, let api else { return }
        let g = geracao
        do {
            let r = try await api.comunidadeListas(de: uid)
            guard g == geracao else { return }
            if listasDe[key] != r { listasDe[key] = r }
        } catch {
            guard g == geracao else { return }
            tratar(error)
        }
    }

    /// `PUT /api/comunidade/perfil {bio, favoritos}`. false = erro (já avisado).
    func salvarPerfil(bio: String, favoritos: [ComunidadeFilmeRef]) async -> Bool {
        let b = String(bio.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        let favs = Array(favoritos.prefix(4))
        guard let meu = meuId else { return false }
        let key = k(meu)
        if isDemo {
            var p = perfis[key] ?? ComunidadePerfil(pessoa: eu)
            p.bio = b.isEmpty ? nil : b
            p.favoritos = favs
            perfis[key] = p
            return true
        }
        guard let api else { return false }
        let g = geracao
        do {
            let p = try await api.comunidadeSalvarPerfil(bio: b.isEmpty ? nil : b, favoritos: favs)
            guard g == geracao else { return false }
            guardar(p.diario.compactMap { $0.avaliacao })
            perfis[key] = p
            return true
        } catch {
            guard g == geracao else { return false }
            tratar(error)
            if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
            return false
        }
    }

    // MARK: Filme (Detalhe "Da comunidade")

    func filme(_ chave: String) -> ComunidadeFilme? { filmes[chave] }
    func minha(_ chave: String) -> ComunidadeMinha? { minhas[chave] }

    /// O Detalhe abriu: `GET /api/comunidade/filme/:chave` e a própria avaliação.
    func abriuDetalhe(_ item: BaseItem) async {
        guard !isDemo else { return }
        if casa.temAPI == nil { await casa.carregar() }
        await carregarFilme(item.movieKey)
    }

    func carregarFilme(_ chave: String) async {
        guard let api else { return }
        let g = geracao
        async let d: ComunidadeDiarioFilme? = try? await api.comunidadeDiario(chave: chave)
        do {
            let f = try await api.comunidadeFilme(chave: chave)
            let r = await d
            guard g == geracao else { return }
            guardar(f.avaliacoes)
            if filmes[chave] != f { filmes[chave] = f }
            if let r {
                if minhas[chave] != r.minha { minhas[chave] = r.minha }
            }
        } catch {
            _ = await d
            guard g == geracao else { return }
            tratar(error)
        }
    }

    // MARK: Resenha

    func cargaResenha(_ alvo: String) -> Carga { resenhaCarga[alvo] ?? .nada }

    /// A resenha (pelo filme, que traz todas com as contagens) e os comentários dela.
    func carregarResenha(chave: String, uid: String) async {
        let alvo = ComunidadeAlvo.resenha(chave: chave, uid: uid)
        if isDemo {
            resenhaCarga[alvo] = resenhas[alvo] == nil ? .sumiu : .pronto
            return
        }
        guard let api else {
            if resenhas[alvo] == nil { resenhaCarga[alvo] = .falhou }
            return
        }
        if resenhas[alvo] == nil { resenhaCarga[alvo] = .carregando }
        let g = geracao
        let souEu = ehEu(uid)
        async let cs: [ComunidadeComentario]? = try? await api.comunidadeComentarios(alvo: alvo)
        async let d: ComunidadeDiarioFilme? = Self.diarioSe(souEu, api: api, chave: chave)
        do {
            let f = try await api.comunidadeFilme(chave: chave)
            let lista = await cs
            let minha = await d
            guard g == geracao else { return }
            guardar(f.avaliacoes)
            filmes[chave] = f
            if let minha { minhas[chave] = minha.minha }
            if let r = f.avaliacoes.first(where: { $0.de.isSame(asUserId: uid) }) {
                if r.alvo != alvo { resenhas[alvo] = r }
                resenhaCarga[alvo] = .pronto
            } else {
                resenhas[alvo] = nil
                resenhaCarga[alvo] = .sumiu
            }
            if let lista {
                comentarios[alvo] = lista
                contagemComentarios[alvo] = lista.count
            }
        } catch {
            _ = await cs
            _ = await d
            guard g == geracao else { return }
            tratar(error)
            resenhaCarga[alvo] = resenhas[alvo] == nil ? .falhou : .pronto
        }
    }

    /// `GET /api/diario/:chave` só quando a resenha é minha (fora do MainActor, sem erro).
    nonisolated private static func diarioSe(_ souEu: Bool, api: CasaAPI, chave: String) async -> ComunidadeDiarioFilme? {
        guard souEu else { return nil }
        return try? await api.comunidadeDiario(chave: chave)
    }

    // MARK: Comentários

    /// `GET /api/comentarios?alvo=…`.
    func carregarComentarios(_ alvo: String) async {
        guard !isDemo, let api else { return }
        let g = geracao
        do {
            let lista = try await api.comunidadeComentarios(alvo: alvo)
            guard g == geracao else { return }
            if comentarios[alvo] != lista { comentarios[alvo] = lista }
            contagemComentarios[alvo] = lista.count
        } catch {
            guard g == geracao else { return }
            tratar(error)
        }
    }

    /// `POST /api/comentarios {alvo, texto}` (1–1000). false = erro (já avisado).
    func comentar(_ alvo: String, texto: String) async -> Bool {
        let t = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        guard !t.isEmpty else { return false }
        if isDemo {
            let c = ComunidadeComentario(id: UUID().uuidString.lowercased(), alvo: alvo, de: eu, texto: t,
                                         t: CasaLocal.iso(Date()))
            var lista = comentarios[alvo] ?? []
            lista.append(c)
            comentarios[alvo] = lista
            contagemComentarios[alvo] = lista.count
            return true
        }
        guard let api else { return false }
        let g = geracao
        do {
            let c = try await api.comunidadeComentar(alvo: alvo, texto: t)
            guard g == geracao else { return false }
            var lista = comentarios[alvo] ?? []
            if !lista.contains(where: { $0.id == c.id }) { lista.append(c) }
            comentarios[alvo] = lista
            contagemComentarios[alvo] = lista.count
            return true
        } catch {
            guard g == geracao else { return false }
            tratar(error)
            if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
            return false
        }
    }

    /// Pode apagar: o próprio comentário ou qualquer um numa coisa minha (§11.4).
    func podeApagar(_ c: ComunidadeComentario, donoDoAlvo: String?) -> Bool {
        ehEu(c.de.id) || ehEu(donoDoAlvo)
    }

    /// `DELETE /api/comentarios/:id`.
    func apagarComentario(_ c: ComunidadeComentario) async {
        if !isDemo {
            guard let api else { return }
            let g = geracao
            do {
                try await api.comunidadeApagarComentario(id: c.id)
                guard g == geracao else { return }
            } catch {
                guard g == geracao else { return }
                tratar(error)
                if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
                return
            }
        }
        var lista = comentarios[c.alvo] ?? []
        lista.removeAll { $0.id == c.id }
        comentarios[c.alvo] = lista
        contagemComentarios[c.alvo] = lista.count
        toasts.show(ComunidadeTexto.comentarioApagado)
    }

    // MARK: Escrever resenha (§11.2)

    func abrirEscrita(_ item: BaseItem) {
        escrita = Escrita(chave: item.movieKey, itemId: item.id, titulo: item.name, ano: item.productionYear)
    }

    func abrirEscrita(chave: String, itemId: String?, titulo: String?) {
        let m = item(itemId: itemId, chave: chave)
        escrita = Escrita(chave: chave, itemId: m?.id ?? itemId, titulo: m?.name ?? titulo ?? "",
                          ano: m?.productionYear)
    }

    /// A própria avaliação para preencher a folha (busca se ainda não tem).
    func carregarMinha(_ chave: String) async {
        guard let api else { return }
        let g = geracao
        guard let r = try? await api.comunidadeDiario(chave: chave), g == geracao else { return }
        if minhas[chave] != r.minha { minhas[chave] = r.minha }
    }

    /// `POST /api/diario` com os campos da resenha (a `frase` e o `com` do "E aí?" ficam).
    func salvarResenha(_ e: Escrita, estrelas: Int?, curtiu: Bool, texto: String, spoiler: Bool,
                       vistoEm: Date, revisto: Bool) async -> Bool {
        let t = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        let n = CasaAvaliacao.estrelas(estrelas)
        let quando = CasaLocal.iso(min(vistoEm, Date()))
        if isDemo {
            let agora = CasaLocal.iso(Date())
            let antes = minhas[e.chave]
            minhas[e.chave] = ComunidadeMinha(chave: e.chave, itemId: e.itemId, titulo: e.titulo, estrelas: n,
                                              frase: antes?.frase, com: antes?.com ?? [], texto: t.isEmpty ? nil : t,
                                              spoiler: spoiler, curtiu: curtiu, vistoEm: quando, revisto: revisto,
                                              criada: antes?.criada ?? agora, atualizada: agora)
            let r = ComunidadeResenha(de: eu, chave: e.chave, itemId: e.itemId, titulo: e.titulo, estrelas: n,
                                      curtiu: curtiu, frase: antes?.frase, texto: t.isEmpty ? nil : t,
                                      spoiler: spoiler, vistoEm: quando, revisto: revisto,
                                      criada: antes?.criada ?? agora, atualizada: agora)
            resenhas[r.alvo] = r
            if var f = filmes[e.chave] {
                f.avaliacoes.removeAll { ehEu($0.de.id) }
                f.avaliacoes.append(r)
                filmes[e.chave] = f
            }
            toasts.show(ComunidadeTexto.resenhaSalva)
            return true
        }
        guard let api else {
            toasts.show(ComunidadeTexto.naoSalvou)
            return false
        }
        var campos: [String: Any] = [
            "chave": e.chave,
            "titulo": e.titulo,
            "estrelas": Self.ou(n),
            "curtiu": curtiu,
            "texto": Self.ou(t.isEmpty ? nil : t),
            "spoiler": spoiler,
            "vistoEm": quando,
            "revisto": revisto,
        ]
        if let id = e.itemId { campos["itemId"] = id }
        let g = geracao
        do {
            let m = try await api.comunidadeSalvarResenha(campos)
            guard g == geracao else { return false }
            if let m, !m.chave.isEmpty { minhas[e.chave] = m }
            toasts.show(ComunidadeTexto.resenhaSalva)
            await atualizouResenha(e.chave)
            return true
        } catch {
            guard g == geracao else { return false }
            tratar(error)
            if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
            return false
        }
    }

    /// `DELETE /api/diario/:chave` (a própria; leva junto curtidas e comentários).
    func apagarResenha(_ chave: String) async -> Bool {
        if !isDemo {
            guard let api else { return false }
            let g = geracao
            do {
                try await api.comunidadeApagarResenha(chave: chave)
                guard g == geracao else { return false }
            } catch {
                guard g == geracao else { return false }
                tratar(error)
                if Self.relatar(error) { toasts.show(ComunidadeTexto.naoSalvou) }
                return false
            }
        }
        minhas[chave] = nil
        if let meu = meuId {
            let alvo = ComunidadeAlvo.resenha(chave: chave, uid: meu)
            resenhas[alvo] = nil
            resenhaCarga[alvo] = .sumiu
            comentarios[alvo] = nil
            feed.removeAll { $0.avaliacao?.alvo == alvo }
            if let p = resenhasDe[k(meu)] {
                resenhasDe[k(meu)] = ComunidadeResenhasPagina(itens: p.itens.filter { $0.chave != chave }, mais: p.mais)
            }
        }
        if var f = filmes[chave] {
            f.avaliacoes.removeAll { ehEu($0.de.id) }
            filmes[chave] = f
        }
        toasts.show(ComunidadeTexto.resenhaApagada)
        if !isDemo { await atualizouResenha(chave) }
        return true
    }

    /// Uma avaliação minha mudou (aqui ou no "E aí?"): o filme, o feed e o meu perfil de novo.
    func atualizouResenha(_ chave: String) async {
        guard !isDemo else { return }
        await carregarFilme(chave)
        if let meu = meuId {
            if resenhasDe[k(meu)] != nil { await carregarResenhasDe(meu) }
            if perfis[k(meu)] != nil { await carregarPerfil(meu) }
        }
        if feedCarga == .pronto { await carregarFeed() }
    }

    private static func ou(_ v: Any?) -> Any { v ?? NSNull() }

    // MARK: Avisos

    /// `GET /api/avisos`.
    func carregarAvisos() async {
        if isDemo {
            avisosCarga = .pronto
            return
        }
        guard let api else {
            if avisos.isEmpty { avisosCarga = .falhou }
            return
        }
        if avisos.isEmpty { avisosCarga = .carregando }
        let g = geracao
        do {
            let r = try await api.comunidadeAvisos()
            guard g == geracao else { return }
            if avisos != r.itens { avisos = r.itens }
            naoLidos = r.naoLidos
            avisosCarga = .pronto
        } catch {
            guard g == geracao else { return }
            tratar(error)
            avisosCarga = avisos.isEmpty ? .falhou : .pronto
        }
    }

    /// Abrir a tela de avisos marca como lidos (`POST /api/avisos/lidos`).
    func marcarAvisosLidos() async {
        if isDemo {
            naoLidos = 0
            return
        }
        guard naoLidos > 0, let api else { return }
        let g = geracao
        do {
            try await api.comunidadeAvisosLidos()
            guard g == geracao else { return }
            naoLidos = 0
        } catch {
            guard g == geracao else { return }
            tratar(error)
        }
    }

    // MARK: Modo demo (OTADemoCasa)

    /// Dados de mentira para as capturas (sem rede).
    func aplicarDemo(pessoas: [ComunidadePessoaResumo], feed: [ComunidadeFeedItem], listas: [ComunidadeLista],
                     perfis: [ComunidadePerfil], resenhasDe: [String: [ComunidadeResenha]],
                     filmes: [String: ComunidadeFilme], minhas: [String: ComunidadeMinha],
                     comentarios: [String: [ComunidadeComentario]], avisos: [ComunidadeAviso], naoLidos: Int,
                     aba: AbaPerfil? = nil, editarPerfil: Bool = false, abaListas: Bool = false,
                     adicionarLista: Bool = false, editarLista: Bool = false,
                     vivos: [ComunidadeVivo] = []) {
        guard isDemo else { return }
        demoLigada = true
        disponivel = true
        self.pessoas = pessoas
        self.feed = feed
        feedCarga = .pronto
        feedMais = false
        self.vivos = vivos
        naCasaResenhas = Array(feed.filter { $0.tipo == .avaliou && $0.ehConversa }.prefix(4))
        self.listas = listas
        listasCarga = .pronto
        var ps: [String: ComunidadePerfil] = [:]
        var cargas: [String: Carga] = [:]
        for p in perfis {
            ps[k(p.pessoa.id)] = p
            cargas[k(p.pessoa.id)] = .pronto
        }
        self.perfis = ps
        perfilCarga = cargas
        var rs: [String: ComunidadeResenhasPagina] = [:]
        for (uid, lista) in resenhasDe { rs[k(uid)] = ComunidadeResenhasPagina(itens: lista, mais: false) }
        self.resenhasDe = rs
        var ld: [String: [ComunidadeLista]] = [:]
        for l in listas { ld[k(l.de.id), default: []].append(l) }
        listasDe = ld
        var completas: [String: ComunidadeLista] = [:]
        for l in listas { completas[l.id] = l }
        listasCompletas = completas
        self.filmes = filmes
        self.minhas = minhas
        self.comentarios = comentarios
        var contagem: [String: Int] = [:]
        for (alvo, lista) in comentarios { contagem[alvo] = lista.count }
        contagemComentarios = contagem
        self.avisos = avisos
        avisosCarga = .pronto
        self.naoLidos = naoLidos
        var todas: [ComunidadeResenha] = feed.compactMap { $0.avaliacao }
        for (_, f) in filmes { todas.append(contentsOf: f.avaliacoes) }
        for (_, lista) in resenhasDe { todas.append(contentsOf: lista) }
        for p in perfis { todas.append(contentsOf: p.diario.compactMap { $0.avaliacao }) }
        guardar(todas)
        demoAba = aba
        demoEditarPerfil = editarPerfil
        demoAbaListas = abaListas
        demoAdicionarLista = adicionarLista
        demoEditarLista = editarLista
    }

    /// Abre a folha "Escrever resenha" (capturas).
    func demoAbrirEscrita(_ item: BaseItem) {
        guard isDemo else { return }
        abrirEscrita(item)
    }
}
