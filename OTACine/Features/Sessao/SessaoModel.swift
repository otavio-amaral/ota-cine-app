import SwiftUI
import UIKit
import Combine

// Sessão a dois (spec/recursos.md §2): estado da sessão, convites, sala de espera, contagem
// e a ponte entre o SyncPlay e o player. O player nunca mexe sozinho no vídeo durante a
// sessão: play/pausa/pulos viram pedidos ao SyncPlay e só os comandos que chegam (inclusive
// os próprios) mexem no AVPlayer (spec/syncplay-notas.md §5 e §7).

// MARK: - Textos (exatamente como no contrato)

enum SessaoTexto {
    static let assistirCom = "Assistir com…"
    static let titulo = "Sessão a dois"
    static func chamou(_ nome: String, _ titulo: String) -> String { "\(nome) te chamou para ver \(titulo)" }
    /// Convite sem o nome de quem mandou (§2.5.1).
    static func chamouAlguem(_ titulo: String) -> String { chamou("Alguém", titulo) }
    static let entrar = "Entrar"
    static let agoraNao = "Agora não"
    /// "esperando Vi entrar…" / "esperando Vi e Mãe entrarem…" (§2.8, só quem falta), sem artigo
    /// (não dá para saber o gênero do nome). Sem nome: "esperando a outra pessoa entrar…".
    static func esperandoEntrar(_ ns: [String]) -> String {
        let lista = limpos(ns)
        if lista.isEmpty { return "esperando a outra pessoa entrar…" }
        return lista.count > 1 ? "esperando \(nomes(lista)) entrarem…" : "esperando \(nomes(lista)) entrar…"
    }
    static let pronto = "Pronto?"
    static let prontoOk = "Pronto ✓"
    static let sair = "Sair"
    /// "Esperando Vi carregar…" / "Esperando Vi e Mãe carregarem…" (§2.8).
    static func esperandoCarregar(_ ns: [String]) -> String {
        let lista = limpos(ns)
        if lista.isEmpty { return "Esperando a outra pessoa carregar…" }
        return lista.count > 1 ? "Esperando \(nomes(lista)) carregarem…" : "Esperando \(nomes(lista)) carregar…"
    }
    // §2.8 Até 4 pessoas
    /// Nomes em lista (igual ao `juntarNomes` do `casa.js`): "Vi"; "Vi e Mãe"; "Vi, Mãe e Zeca".
    static func nomes(_ ns: [String]) -> String {
        let lista = limpos(ns)
        guard let ultimo = lista.last else { return "" }
        if lista.count == 1 { return ultimo }
        return lista.dropLast().joined(separator: ", ") + " e " + ultimo
    }
    /// Botão da folha: "Chamar Vi" / "Chamar Vi e Mãe"; sem ninguém marcado, "Chamar".
    static func chamar(_ ns: [String]) -> String {
        let n = nomes(ns)
        return n.isEmpty ? "Chamar" : "Chamar \(n)"
    }
    static let ateQuatro = "Até 4 pessoas por sessão."
    static func naoConseguiChamar(_ ns: [String]) -> String {
        let n = nomes(ns)
        return "Não consegui chamar \(n.isEmpty ? "a outra pessoa" : n)."
    }
    /// No lugar de "Entrar" num grupo de "Sessões abertas" com 4 pessoas.
    static let cheia = "Cheia"
    static let sessaoCheia = "Essa sessão já está cheia (até 4 pessoas)."
    private static func limpos(_ ns: [String]) -> [String] { ns.filter { !$0.isEmpty } }
    /// Pílulas de quem pausou: rótulo e o `motivo` mandado em `pausa` (§2.4).
    static let motivos: [(rotulo: String, motivo: String)] = [
        ("Pipoca", "pipoca"), ("Banheiro", "banheiro"), ("Volto já", "volto já"),
    ]
    static func pausou(_ nome: String, motivo: String?) -> String {
        guard let motivo, !motivo.isEmpty else { return "\(nome) pausou" }
        return "\(nome) pausou · \(motivo)"
    }
    /// "Juntos com Vi" / "Juntos com Vi e Mãe" / "Juntos com Vi, Mãe e Zeca" (§2.8).
    /// Sem nome conhecido: "Juntos com a outra pessoa" (como o site).
    static func juntos(_ ns: [String]) -> String {
        let n = nomes(ns)
        return "Juntos com \(n.isEmpty ? "a outra pessoa" : n)"
    }
    /// Sem nome conhecido: "A outra pessoa saiu da sessão" (como o site).
    static func saiu(_ nome: String) -> String { "\(nome.isEmpty ? "A outra pessoa" : nome) saiu da sessão" }
    static let desligada = "Sessão a dois está desligada para você. Peça ao ota para liberar o SyncPlay no seu usuário do Jellyfin."
    static let desconecteTV = "Desconecte a TV para assistir junto."
    static let reconectando = "Reconectando…"
    static let caiu = "A conexão caiu. A sessão terminou."
    static let criadaSemAPI = "Sessão criada. Peça para a outra pessoa tocar em Sessões abertas."
    static let sessoesAbertas = "Sessões abertas"
    // §2.5.1 Erros
    static let naoExiste = "Essa sessão já terminou."
    static let falhou = "Não consegui abrir a Sessão a dois."
    static let naoEntrou = "Não consegui entrar na sessão."
    static let naoComecou = "Não consegui começar o filme."
    static let naoConvidou = "Não consegui mandar o convite."
    static let semAcesso = "Você não tem acesso a este filme."
    static let jaEsta = "Você já está numa Sessão a dois."
    static let ninguem = "Ainda não tem outra pessoa na Cápsula."
    // §2.5.1 Andamento
    static let preparando = "Preparando a sala…"
    static let entrando = "Entrando…"
    static let comecando = "Começando…"
    static let abrindo = "Abrindo o filme…"
    // §2.5.1 Sala
    /// "Começa quando Vi der pronto." / "Começa quando Vi e Mãe derem pronto." (§2.8). Sem nome
    /// conhecido: "a outra pessoa" (§0.3.2, nada de artigo antes de nome).
    static func comecaQuando(_ ns: [String]) -> String {
        let lista = limpos(ns)
        if lista.isEmpty { return "Começa quando a outra pessoa der pronto." }
        return lista.count > 1 ? "Começa quando \(nomes(lista)) derem pronto." : "Começa quando \(nomes(lista)) der pronto."
    }
    /// "Vi já deu pronto." / "Vi e Mãe já deram pronto." (§2.8).
    static func jaDeuPronto(_ ns: [String]) -> String {
        let lista = limpos(ns)
        if lista.isEmpty { return "A outra pessoa já deu pronto." }
        return lista.count > 1 ? "\(nomes(lista)) já deram pronto." : "\(nomes(lista)) já deu pronto."
    }
    /// Botão de fechar mensagens.
    static let entendi = "Entendi"

    /// Nome para mostrar: a primeira letra em maiúscula ("vi" → "Vi").
    static func nome(_ raw: String?) -> String {
        guard let raw, let first = raw.first else { return "" }
        return first.uppercased() + raw.dropFirst()
    }
}

// MARK: - Lotação (§2.8)

enum SessaoLimite {
    /// Quem chamou + 3.
    static let pessoas = 4
    /// Quantas pessoas a folha "Assistir com…" deixa marcar.
    static let convidados = 3

    /// Pessoas diferentes numa lista de nomes do SyncPlay (sem diferenciar maiúsculas).
    static func contar(_ nomes: [String]) -> Int {
        Set(nomes.map { $0.lowercased() }.filter { !$0.isEmpty }).count
    }
}

// MARK: - Loja

@MainActor
final class SessaoStore: ObservableObject {
    enum Fase: Equatable {
        case inativa
        /// Ligando a WebSocket e criando/entrando no grupo (a sala já aparece).
        case conectando
        /// Sala de espera (§2.5.3).
        case sala
        /// Filme aberto no player (§2.5.4).
        case tocando
    }

    /// A folha "Assistir com…" (as pessoas da casa).
    struct Folha: Identifiable, Equatable {
        let id = UUID()
        let item: BaseItem
    }

    struct PausaAviso: Equatable {
        let nome: String
        let motivo: String?
    }

    /// Mensagem com o botão "Entendi" (Sessão desligada, ninguém para chamar).
    struct Mensagem: Identifiable, Equatable {
        let id = UUID()
        let titulo: String
        let texto: String
    }

    /// Uma pessoa na sala de espera, fora o próprio usuário (§2.8).
    struct PessoaSala: Identifiable, Equatable {
        /// Nome em minúsculas (o SyncPlay identifica as pessoas pelo nome de usuário).
        let id: String
        /// Nome do Jellyfin, como veio.
        let nome: String
        let presente: Bool
        let pronto: Bool
    }

    private enum ErroGrupo: Equatable {
        case naoExiste
        case semAcesso
        /// `GroupJoined` com mais de 4 pessoas (§2.8).
        case cheia
    }

    // MARK: Estado publicado

    @Published private(set) var fase: Fase = .inativa
    @Published private(set) var item: BaseItem?
    @Published private(set) var itemId: String?
    /// Título do filme (ou o nome do grupo enquanto o filme não é conhecido, §2.7).
    @Published private(set) var titulo: String = ""
    @Published private(set) var souCriador = false
    /// Nomes (do Jellyfin) das pessoas chamadas, na ordem em que foram escolhidas (§2.8), sem o
    /// próprio. Quem foi chamado guarda aqui quem chamou (ou, por Sessões abertas, quem já estava).
    @Published private(set) var convidados: [String] = []
    /// Nomes no grupo (incluindo o próprio), do `GroupJoined` mais `UserJoined`/`UserLeft`.
    @Published private(set) var participantes: [String] = []
    @Published private(set) var euPronto = false
    /// Quem (das outras pessoas) já deu pronto: nomes em minúsculas.
    @Published private(set) var prontos: Set<String> = []
    /// 3, 2, 1 da contagem (nil = sem contagem na tela).
    @Published private(set) var contagem: Int?
    /// Quem caiu com o filme rolando e ainda está na espera de volta (nomes do Jellyfin).
    @Published private(set) var caidos: [String] = []
    @Published private(set) var reconectando = false
    /// "Ota pausou · pipoca".
    @Published private(set) var pausaAviso: PausaAviso?
    /// "Esperando Vi e Mãe carregarem…": nomes para mostrar, na ordem dos avisos.
    @Published private(set) var carregando: [String] = []
    /// Pessoas marcadas na folha "Assistir com…", na ordem em que foram escolhidas (até 3).
    @Published private(set) var escolhidas: [CasaPessoa] = []
    /// Pílulas Pipoca/Banheiro/Volto já (5 s depois de pausar).
    @Published private(set) var mostraMotivos = false
    /// Convites recebidos ainda válidos (§2.3).
    @Published private(set) var convites: [CasaConvite] = []
    /// Pessoas da casa, sem a própria (§0.6).
    @Published private(set) var pessoas: [CasaPessoa] = []
    /// `GET /SyncPlay/List`, só sem a API (§2.7, faixa "Sessões abertas").
    @Published private(set) var gruposAbertos: [SyncPlayGroup] = []
    /// nil = ainda não sei; false = sem `/api` (§0.2).
    @Published private(set) var temAPI: Bool?
    /// Criando ou entrando numa sessão (botões não repetem).
    @Published private(set) var ocupado = false
    @Published var folha: Folha?
    @Published var mensagem: Mensagem?
    /// Quem criou já chamou `SetNewQueue` ("Abrindo o filme…").
    @Published private(set) var filaEnviada = false
    /// A contagem chegou a zero ("Abrindo o filme…").
    @Published private(set) var contagemFeita = false

    // MARK: Dependências

    private let session: SessionStore
    private let library: LibraryStore
    private let playback: PlaybackLauncher
    private let toasts: ToastCenter
    private weak var cast: CastController?
    /// Pacote inicial (`GET /api/estado`) e Nossa lista (§8).
    private let casa: CasaStore
    private let isDemo = DemoMode.isActive

    // MARK: Estado interno

    private var syncplay: SyncPlayClient?
    /// Incrementa a cada sessão (e ao limpar): respostas atrasadas de outra sessão são ignoradas.
    private var geracao = 0
    private var grupoId: String?
    private var aguardandoGrupo = false
    private var erroGrupo: ErroGrupo?
    /// `GroupJoined.LastUpdatedAt`: comandos emitidos antes disso são ignorados.
    private var joinedAtMs: Double?
    /// `PlayQueue.LastUpdate` já aplicado.
    private var lastUpdateMs: Double = 0
    /// `PlaylistItemId` do filme da vez (vai em Ready/Buffering).
    private var pid: String?
    private var ultimo: SyncPlayCommand?
    private var agendado: Task<Void, Never>?
    private var correcaoTask: Task<Void, Never>?
    /// A correção fina espera até este instante (ms do aparelho) depois de um comando.
    private var correcaoPausadaAte: Double = 0
    private var velocidade: Float = 1
    /// Quanto os pulos estão atrasando (s): mira à frente por isso. Aprende na medida depois de cada pulo.
    private var lead: Double = 0.5
    private var ultimoSaltoMs: Double = -.infinity
    private var depoisDoSalto = false
    private var saltosRuins = 0
    /// Depois de dois pulos ruins, só velocidade até este instante (ms do aparelho): 3 min.
    private var semSaltoAte: Double = 0
    private var salaTask: Task<Void, Never>?
    private var salaDesde = 0
    /// `servidor da casa = aparelho + salaOffsetMs` (medido nas respostas da sala).
    private var salaOffsetMs: Double = 0
    private var contagemTask: Task<Void, Never>?
    private var contagemAlvoLocal: Double?
    private var contagemEnviada = false
    private var motivosTask: Task<Void, Never>?
    /// Ids das pessoas conhecidas pelo nome (minúsculas → id): as chamadas por quem criou e quem
    /// chamou, para quem foi chamado. A Nossa lista guarda o progresso com elas (§8).
    private var idsPorNome: [String: String] = [:]
    /// Quem criou a sala (minúsculas), quando se sabe: decide quem grava cada par ao sair (§2.8).
    private var criadorNome: String?
    /// As outras pessoas que já estiveram no grupo nesta sessão, na ordem de entrada.
    private var jaEstiveram: [String] = []
    /// Quem saiu de vez (aviso `saiu` ou fim da espera de volta), em minúsculas: um toast só.
    private var saidos: Set<String> = []
    /// Quando entrei no grupo (ms do aparelho): avisos da sala de antes disso são histórico.
    private var entradaLocalMs: Double?
    /// Posição do filme quando o player fechou (o progresso conjunto sai com ela, §8).
    private var posicaoAoFechar: Double?
    /// Espera de volta de quem caiu (35 s com a API, 3 s sem), uma por pessoa (minúsculas).
    private var foraTasks: [String: Task<Void, Never>] = [:]
    private var reconnectTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    /// Convites mandados por quem criou: nome da pessoa (minúsculas) → id do convite.
    private var convitesEnviados: [String: String] = [:]
    /// Mostrar ao voltar para a frente (a sessão acabou com o app no fundo).
    private var avisoAoVoltar: String?
    /// `Policy.SyncPlayAccess` do `/Users/Me` (cache por pessoa).
    private var acesso: String?
    private var acessoUserId: String?
    private var cancellables = Set<AnyCancellable>()

    /// Player ligado à sessão (o PlayerModel se registra ao abrir).
    private(set) weak var player: PlayerModel?

    /// Onde o filme começa quando quem criou chama `SetNewQueue` (0, ou o progresso conjunto
    /// da Nossa lista, §8).
    var inicioSegundos: Double = 0

    init(session: SessionStore, library: LibraryStore, playback: PlaybackLauncher,
         toasts: ToastCenter, cast: CastController, casa: CasaStore) {
        self.session = session
        self.library = library
        self.playback = playback
        self.toasts = toasts
        self.cast = cast
        self.casa = casa
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.foiParaFundo() }
            .store(in: &cancellables)
        // Pacote inicial novo (entrar, voltar para a frente, puxar para atualizar): pessoas e convites.
        casa.estadoAplicado
            .sink { [weak self] in self?.copiarDaCasa() }
            .store(in: &cancellables)
    }

    // MARK: Derivados

    /// A sala de espera cobre a tela (§2.5.3).
    var mostraSala: Bool { fase == .conectando || fase == .sala }

    /// Sem repetir (sem diferenciar maiúsculas), sem nomes vazios e sem o próprio usuário, na ordem.
    private func outrosUnicos(_ nomes: [String]) -> [String] {
        let me = session.userName.lowercased()
        var vistos = Set<String>()
        var r: [String] = []
        for n in nomes {
            let k = n.lowercased()
            guard !k.isEmpty, k != me, vistos.insert(k).inserted else { continue }
            r.append(n)
        }
        return r
    }

    /// As outras pessoas no grupo agora (nomes do Jellyfin), na ordem de entrada.
    var outrosPresentes: [String] { outrosUnicos(participantes) }

    /// Pelo menos uma outra pessoa está no grupo.
    var parceiroPresente: Bool { !outrosPresentes.isEmpty }

    /// Ponto verde (true) ou cinza (alguém caiu e está na espera de volta), §2.8.
    var parceiroOnline: Bool { caidos.isEmpty }

    /// Quem foi chamado e ainda não entrou (nomes do Jellyfin, na ordem da escolha).
    private var faltamEntrar: [String] {
        let presentes = Set(participantes.map { $0.lowercased() })
        return convidados.filter { !presentes.contains($0.lowercased()) }
    }

    /// Avatares da sala além do próprio (até 3): as pessoas chamadas, na ordem da escolha, e
    /// depois quem mais está no grupo, na ordem de entrada. Quem não entrou fica apagado.
    var pessoasSala: [PessoaSala] {
        let presentes = Set(participantes.map { $0.lowercased() })
        let nomes = outrosUnicos(convidados + participantes)
        return nomes.prefix(SessaoLimite.pessoas - 1).map { (n: String) -> PessoaSala in
            let k = n.lowercased()
            let presente = presentes.contains(k)
            return PessoaSala(id: k, nome: n, presente: presente, pronto: presente && prontos.contains(k))
        }
    }

    /// Nome da primeira outra pessoa para mostrar ("Vi"), ou nil se ainda não se sabe.
    var parceiroExibicao: String? {
        guard let n = pessoasSala.first?.nome else { return nil }
        return SessaoTexto.nome(n)
    }

    /// "Juntos com …" (§2.8): as outras pessoas do grupo, na ordem de entrada; quem caiu continua
    /// na lista durante a espera de volta. Nomes para mostrar.
    var juntosNomes: [String] {
        let presentes = outrosPresentes
        let chaves = Set(presentes.map { $0.lowercased() } + caidos.map { $0.lowercased() })
        var r = outrosUnicos(jaEstiveram).filter { chaves.contains($0.lowercased()) }
        let ja = Set(r.map { $0.lowercased() })
        r += outrosUnicos(presentes + caidos).filter { !ja.contains($0.lowercased()) }
        return r.map { SessaoTexto.nome($0) }
    }

    /// Linha de andamento da sala (§2.5.1 e §2.8), na mesma ordem do site: reconectando,
    /// conectando, esperando quem falta, contagem, abrindo o filme e os textos do pronto.
    var textoSala: String? {
        if reconectando { return SessaoTexto.reconectando }
        if fase == .conectando { return souCriador ? SessaoTexto.preparando : SessaoTexto.entrando }
        let faltam = faltamEntrar.map { SessaoTexto.nome($0) }
        let presentes = outrosPresentes
        if presentes.isEmpty {
            if temAPI == true || !faltam.isEmpty { return SessaoTexto.esperandoEntrar(faltam) }
            return souCriador ? SessaoTexto.criadaSemAPI : nil
        }
        if contagem != nil { return SessaoTexto.comecando }
        if filaEnviada || contagemFeita || temAPI != true { return SessaoTexto.abrindo }
        let naoProntos = presentes.filter { !prontos.contains($0.lowercased()) }.map { SessaoTexto.nome($0) }
        let jaProntos = presentes.filter { prontos.contains($0.lowercased()) }.map { SessaoTexto.nome($0) }
        if euPronto && !naoProntos.isEmpty { return SessaoTexto.comecaQuando(naoProntos) }
        if !euPronto && !jaProntos.isEmpty { return SessaoTexto.jaDeuPronto(jaProntos) }
        if !faltam.isEmpty { return SessaoTexto.esperandoEntrar(faltam) }
        return nil
    }

    /// Botão "Pronto?" da sala (só com a API, os dois no grupo e antes da contagem).
    var mostraPronto: Bool {
        fase == .sala && temAPI == true && parceiroPresente && contagem == nil
            && !contagemFeita && !filaEnviada && !reconectando
    }

    /// O player do filme `id` está na sessão (chips, pílulas e avisos no player).
    func cobre(itemId id: String) -> Bool {
        fase == .tocando && itemId == id
    }

    private var api: CasaAPI? {
        guard temAPI == true, let client = session.client else { return nil }
        return CasaAPI(client: client)
    }

    // MARK: Conta e ciclo do app

    /// Entrou alguém (ou o app abriu logado): limpa, busca o pacote inicial e começa a
    /// perguntar pelos convites a cada 15 s.
    func entrouConta() {
        encerrarSemRede()
        convites = []
        pessoas = []
        gruposAbertos = []
        temAPI = nil
        acesso = nil
        acessoUserId = nil
        avisoAoVoltar = nil
        guard !isDemo else { return }
        iniciarPolling()
        Task { await self.atualizarEstado() }
    }

    /// Saiu da conta: fecha tudo sem avisar ninguém (o token já não vale).
    func saiuConta() {
        encerrarSemRede()
        pollTask?.cancel()
        pollTask = nil
        convites = []
        pessoas = []
        gruposAbertos = []
        temAPI = nil
        acesso = nil
        acessoUserId = nil
        folha = nil
        escolhidas = []
    }

    /// De volta para a frente: aviso pendente e convites (§2.5.2 "ao voltar para a frente").
    func voltouParaFrente() {
        if let aviso = avisoAoVoltar {
            avisoAoVoltar = nil
            toasts.show(aviso)
        }
        guard !isDemo, session.isLoggedIn else { return }
        acesso = nil
        Task { await self.atualizar() }
    }

    /// §2.6: no iPhone, ir para o fundo sem PiP (nem AirPlay) encerra a sessão.
    private func foiParaFundo() {
        guard fase != .inativa, !isDemo else { return }
        if let p = player, p.sessaoContinuaNoFundo { return }
        encerrar(avisarSaida: true, noFundo: true)
        avisoAoVoltar = SessaoTexto.caiu
    }

    private func iniciarPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                guard UIApplication.shared.applicationState == .active, self.session.isLoggedIn else { continue }
                await self.atualizar()
            }
        }
    }

    /// Convites (com a API) ou o pacote inicial de novo (sem ela ainda, ou sem saber).
    private func atualizar() async {
        if temAPI == true {
            await atualizarConvites()
        } else {
            await atualizarEstado()
        }
    }

    /// `GET /api/estado` (pela `CasaStore`, que guarda o pacote inteiro): decide se há API,
    /// quem são as pessoas e os convites. Sem API, busca as "Sessões abertas" (§2.7).
    func atualizarEstado() async {
        guard !isDemo, session.client != nil else { return }
        let carga = await casa.carregar()
        switch carga {
        case .ok:
            copiarDaCasa()
        case .semAPI:
            copiarDaCasa()
            await atualizarGrupos()
        case .falhou:
            // Erro do servidor: fica com o que já sabia.
            return
        }
    }

    /// Copia da `CasaStore` o que a Sessão a dois usa (pessoas, convites e se há API).
    private func copiarDaCasa() {
        // Capturas: a Sessão a dois monta as próprias pessoas em `aplicarDemo`.
        guard !isDemo, let t = casa.temAPI else { return }
        if temAPI != t { temAPI = t }
        if t {
            if pessoas != casa.pessoas { pessoas = casa.pessoas }
            if convites != casa.convites { convites = casa.convites }
            if !gruposAbertos.isEmpty { gruposAbertos = [] }
        } else {
            if !pessoas.isEmpty { pessoas = [] }
            if !convites.isEmpty { convites = [] }
        }
    }

    private func atualizarConvites() async {
        guard let client = session.client, let api = CasaAPI(client: client) else { return }
        let uid = client.userId
        guard let c = try? await api.convites() else { return }
        guard session.client?.userId == uid else { return }
        if c.recebidos != convites { convites = c.recebidos }
    }

    /// `GET /SyncPlay/List` (só sem a API e sem sessão).
    private func atualizarGrupos() async {
        guard temAPI == false, fase == .inativa, let client = session.client else {
            if !gruposAbertos.isEmpty { gruposAbertos = [] }
            return
        }
        let uid = client.userId
        let list = (try? await SyncPlayClient.list(client: client)) ?? []
        guard session.client?.userId == uid else { return }
        if list != gruposAbertos { gruposAbertos = list }
    }

    /// `Policy.SyncPlayAccess` (§2.6): `None` desliga a Sessão a dois para a pessoa.
    private func temAcessoSyncPlay() async -> Bool {
        guard let client = session.client else { return false }
        if let a = acesso, acessoUserId == client.userId { return a != "None" }
        guard let data = try? await client.send("GET", "/Users/Me", timeout: 10),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let policy = obj["Policy"] as? [String: Any] else { return true }
        let a = (policy["SyncPlayAccess"] as? String) ?? ""
        acesso = a
        acessoUserId = client.userId
        return a != "None"
    }

    // MARK: Chamar (§2.5.1)

    /// Botão "Assistir com…" do Detalhe.
    func assistirCom(_ item: BaseItem) {
        if isDemo {
            escolhidas = []
            folha = Folha(item: item)
            return
        }
        if cast?.isConnected == true {
            toasts.show(SessaoTexto.desconecteTV)
            return
        }
        if fase != .inativa {
            toasts.show(SessaoTexto.jaEsta)
            return
        }
        guard !ocupado else { return }
        ocupado = true
        Task {
            guard await self.temAcessoSyncPlay() else {
                self.ocupado = false
                self.mostrarDesligada()
                return
            }
            if self.temAPI != true { await self.atualizarEstado() }
            if self.temAPI == true && !self.pessoas.isEmpty {
                self.ocupado = false
                self.escolhidas = []
                self.folha = Folha(item: item)
            } else if self.temAPI == true {
                // Com a API e ninguém mais na casa: não há quem chamar.
                self.ocupado = false
                self.mensagem = Mensagem(titulo: SessaoTexto.assistirCom, texto: SessaoTexto.ninguem)
            } else {
                // §2.7: sem API (ou ninguém para chamar), cria o grupo e espera alguém entrar.
                await self.criar(item: item, com: [])
                self.ocupado = false
            }
        }
    }

    /// "Sessão a dois está desligada para você…" com o botão "Entendi" (§2.6).
    private func mostrarDesligada() {
        mensagem = Mensagem(titulo: SessaoTexto.titulo, texto: SessaoTexto.desligada)
    }

    /// Toque numa pessoa da folha: marca/desmarca (até 3, §2.8).
    func alternarEscolha(_ pessoa: CasaPessoa) {
        if let i = escolhidas.firstIndex(where: { $0.id == pessoa.id }) {
            escolhidas.remove(at: i)
        } else if escolhidas.count < SessaoLimite.convidados {
            escolhidas.append(pessoa)
        }
    }

    /// Botão "Chamar …" da folha: chama as pessoas marcadas, na ordem da escolha.
    func chamarEscolhidas(para item: BaseItem) {
        let lista = escolhidas
        guard !lista.isEmpty else { return }
        escolhidas = []
        chamar(lista, para: item)
    }

    /// Chama uma pessoa (Nossa lista, "Sem trapaça"). `inicio` = onde o filme começa; sem ele, o
    /// progresso conjunto dos dois na Nossa lista (§8), ou o começo.
    func chamar(_ pessoa: CasaPessoa, para item: BaseItem, inicio: Double? = nil) {
        chamar([pessoa], para: item, inicio: inicio)
    }

    /// Chama até 3 pessoas para um grupo só (§2.8). Sem `inicio`: com uma pessoa, o progresso
    /// conjunto do par; com mais, o menor entre eu e cada uma (0 se algum par não tem).
    func chamar(_ pessoas: [CasaPessoa], para item: BaseItem, inicio: Double? = nil) {
        folha = nil
        guard !isDemo else { return }
        var vistos = Set<String>()
        let lista = Array(pessoas.filter { vistos.insert($0.id).inserted }.prefix(SessaoLimite.convidados))
        guard !lista.isEmpty else { return }
        if fase != .inativa {
            toasts.show(SessaoTexto.jaEsta)
            return
        }
        guard !ocupado else { return }
        if cast?.isConnected == true {
            toasts.show(SessaoTexto.desconecteTV)
            return
        }
        ocupado = true
        Task {
            let comeco: Double
            if let inicio {
                comeco = inicio
            } else {
                comeco = await self.progressoConjunto(item: item, com: lista)
            }
            await self.criar(item: item, com: lista, inicio: comeco)
            self.ocupado = false
        }
    }

    /// Onde eu e as pessoas paramos neste filme na Nossa lista (0 = do começo), §8 e §2.8: com uma
    /// pessoa, o progresso do par; com mais, o menor dos pares (um par sem progresso vale 0).
    /// Busca a lista na hora (como o site); sem resposta, usa a do pacote inicial.
    private func progressoConjunto(item: BaseItem, com pessoas: [CasaPessoa]) async -> Double {
        let chave = item.movieKey
        if let api = self.api, let listas = try? await api.nossaLista() {
            casa.trocarNossaLista(listas)
        }
        let valores = pessoas.map { casa.progressoConjunto(chave: chave, com: $0.id) }
        return valores.min() ?? 0
    }

    /// Liga a WebSocket, `POST /SyncPlay/New`, espera `GroupJoined`, manda um convite por pessoa
    /// (o mesmo `grupoId`, §2.8) e abre a sala. Sem pessoas: o grupo das Sessões abertas (§2.7).
    private func criar(item pedido: BaseItem, com pessoas: [CasaPessoa], inicio: Double = 0) async {
        guard let client = session.client else { return }
        var item = pedido
        // Série (Nossa lista, listas): a sessão é do episódio da vez (spec/telas.md T12).
        if item.isSeries {
            // Só a lista vazia diz "sem episódios"; erro de rede é o aviso de sempre.
            do {
                guard let escolhido = try await library.nextEpisode(seriesId: item.id) else {
                    if session.isLoggedIn { toasts.show(OTAStrings.seriesNoEpisodes) }
                    return
                }
                item = try await client.item(id: escolhido.episode.id)
            } catch {
                let jf = error as? JellyfinError
                if jf != JellyfinError.unauthorized && jf != JellyfinError.cancelled {
                    toasts.show(SessaoTexto.naoComecou)
                }
                return
            }
        }
        let g = comecar(client: client, criador: true, item: item, itemId: item.id,
                        titulo: item.fullName, convidados: pessoas.map { $0.nome })
        // Depois de `comecar` (que limpa o estado): o `SetNewQueue` sai daqui (§8).
        inicioSegundos = max(0, inicio)
        for p in pessoas {
            if let id = OTAText.nonEmpty(p.id) { idsPorNome[p.nome.lowercased()] = id }
        }
        guard await conectar(g) else { return falhou(g) }
        let eu = SessaoTexto.nome(session.userName)
        // "Ota e Vi · Duna" / "Ota, Vi e Mãe · Duna": eu primeiro, com nome() (§0.3.2), como o site.
        let nome = pessoas.isEmpty
            ? "\(eu) · \(item.fullName)"
            : "\(SessaoTexto.nomes([eu] + pessoas.map { SessaoTexto.nome($0.nome) })) · \(item.fullName)"
        aguardandoGrupo = true
        do {
            try await syncplay?.newGroup(name: nome)
        } catch {
            return falhou(g)
        }
        guard await esperarGrupo(g), let grupo = grupoId else { return falhou(g) }
        if !pessoas.isEmpty, let api = self.api {
            var enviados: [String: String] = [:]
            var falharam: [String] = []
            for p in pessoas {
                let id = try? await api.convidar(para: p.id, itemId: item.id, chave: item.movieKey,
                                                 titulo: String(item.fullName.prefix(200)), grupoId: grupo)
                guard geracao == g else { return }
                if let id {
                    enviados[p.nome.lowercased()] = id
                } else {
                    falharam.append(SessaoTexto.nome(p.nome))
                }
            }
            convitesEnviados = enviados
            // A sala abre do mesmo jeito: as pessoas ainda podem entrar por Sessões abertas.
            if enviados.isEmpty {
                toasts.show(SessaoTexto.naoConvidou)
            } else if !falharam.isEmpty {
                toasts.show(SessaoTexto.naoConseguiChamar(falharam))
            }
        } else {
            toasts.show(SessaoTexto.criadaSemAPI, duration: 7000)
        }
        if fase == .conectando { fase = .sala }
        iniciarSala(g)
    }

    // MARK: Ser chamado (§2.5.2)

    /// "Entrar" na faixa do convite.
    func entrar(_ convite: CasaConvite) {
        guard !isDemo else { return }
        if fase != .inativa {
            toasts.show(SessaoTexto.jaEsta)
            return
        }
        guard !ocupado else { return }
        if cast?.isConnected == true {
            toasts.show(SessaoTexto.desconecteTV)
            return
        }
        ocupado = true
        convites.removeAll { $0.id == convite.id }
        let apiAgora = api
        Task {
            if await self.temAcessoSyncPlay() {
                let known = self.library.movie(id: convite.itemId)
                await self.juntar(grupoId: convite.grupoId, item: known, itemId: convite.itemId,
                                  titulo: convite.titulo, convidados: [convite.de?.nome ?? ""],
                                  criador: convite.de)
            } else {
                self.mostrarDesligada()
            }
            self.ocupado = false
            // O convite já foi usado (ou o grupo não existe mais): apaga.
            if let apiAgora { try? await apiAgora.apagarConvite(convite.id) }
        }
    }

    /// "Agora não": apaga o convite.
    func recusar(_ convite: CasaConvite) {
        convites.removeAll { $0.id == convite.id }
        guard !isDemo, let api = self.api else { return }
        Task { try? await api.apagarConvite(convite.id) }
    }

    /// Tocar num grupo de "Sessões abertas" (§2.7).
    func entrarGrupo(_ grupo: SyncPlayGroup) {
        guard !isDemo else { return }
        if fase != .inativa {
            toasts.show(SessaoTexto.jaEsta)
            return
        }
        guard !ocupado else { return }
        if cast?.isConnected == true {
            toasts.show(SessaoTexto.desconecteTV)
            return
        }
        // §2.8: "Cheia" não deixa tocar; se mesmo assim chegou aqui, não entra.
        if SessaoLimite.contar(grupo.participants) >= SessaoLimite.pessoas {
            toasts.show(SessaoTexto.sessaoCheia)
            return
        }
        ocupado = true
        let me = session.userName.lowercased()
        let other = grupo.participants.first { $0.lowercased() != me }
        Task {
            if await self.temAcessoSyncPlay() {
                await self.juntar(grupoId: grupo.id, item: nil, itemId: nil, titulo: grupo.name,
                                  convidados: [other ?? ""])
            } else {
                self.mostrarDesligada()
            }
            self.ocupado = false
        }
    }

    /// Liga a WebSocket, `POST /SyncPlay/Join {GroupId}`, espera `GroupJoined` e abre a sala.
    private func juntar(grupoId grupo: String, item: BaseItem?, itemId: String?, titulo: String,
                        convidados: [String], criador: CasaPessoa? = nil) async {
        guard let client = session.client else { return }
        let g = comecar(client: client, criador: false, item: item, itemId: itemId, titulo: titulo,
                        convidados: convidados)
        if let criador, let k = OTAText.nonEmpty(criador.nome)?.lowercased() {
            criadorNome = k
            if let id = OTAText.nonEmpty(criador.id) { idsPorNome[k] = id }
        }
        guard await conectar(g) else { return falhou(g, texto: SessaoTexto.naoEntrou) }
        aguardandoGrupo = true
        do {
            try await syncplay?.join(groupId: grupo)
        } catch {
            return falhou(g, texto: SessaoTexto.naoEntrou)
        }
        guard await esperarGrupo(g) else {
            let texto: String
            switch erroGrupo {
            case .naoExiste?: texto = SessaoTexto.naoExiste
            case .semAcesso?: texto = SessaoTexto.semAcesso
            case .cheia?: texto = SessaoTexto.sessaoCheia
            case nil: texto = SessaoTexto.naoEntrou
            }
            return falhou(g, texto: texto)
        }
        if fase == .conectando { fase = .sala }
        iniciarSala(g)
        // Fundo da sala: o item completo (a lista pode não ter o filme ainda).
        if self.item == nil, let itemId, let full = try? await client.item(id: itemId), geracao == g {
            if self.item == nil { self.item = full }
        }
    }

    // MARK: Conexão

    private func comecar(client: JellyfinClient, criador: Bool, item: BaseItem?, itemId: String?,
                         titulo: String, convidados: [String]) -> Int {
        let old = syncplay
        old?.close()
        limparEstado()
        souCriador = criador
        self.item = item
        self.itemId = item?.id ?? itemId
        self.titulo = titulo
        self.convidados = outrosUnicos(convidados)
        if criador { criadorNome = session.userName.lowercased() }
        fase = .conectando
        ligar(SyncPlayClient(client: client))
        return geracao
    }

    /// Liga os eventos de uma WebSocket nova (só os da atual valem).
    private func ligar(_ sp: SyncPlayClient) {
        sp.onEvent = { [weak self, weak sp] event in
            guard let self, let sp, self.syncplay === sp else { return }
            self.receber(event)
        }
        sp.onDisconnect = { [weak self, weak sp] in
            guard let self, let sp, self.syncplay === sp else { return }
            self.conexaoCaiu()
        }
        syncplay = sp
    }

    private func conectar(_ g: Int) async -> Bool {
        guard let sp = syncplay else { return false }
        let ok = await sp.connect()
        return ok && geracao == g && syncplay === sp
    }

    /// Espera o `GroupJoined` (até 10 s). false = erro do grupo, outra sessão ou tempo esgotado.
    private func esperarGrupo(_ g: Int) async -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while aguardandoGrupo && erroGrupo == nil && geracao == g && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return geracao == g && !aguardandoGrupo && erroGrupo == nil && grupoId != nil
    }

    private func falhou(_ g: Int, texto: String = SessaoTexto.falhou) {
        guard geracao == g else { return }
        let sp = syncplay
        limparEstado()
        Task {
            try? await sp?.leave()
            sp?.close()
        }
        toasts.show(texto)
    }

    /// WebSocket caiu: tenta de novo a cada 2 s por 30 s ("Reconectando…") e entra de novo no
    /// grupo; depois desiste com "A conexão caiu. A sessão terminou." (§2.6).
    private func conexaoCaiu() {
        guard fase == .sala || fase == .tocando, let grupo = grupoId, let client = session.client else {
            if fase == .conectando { erroGrupo = .naoExiste }
            return
        }
        guard reconnectTask == nil else { return }
        reconectando = true
        let g = geracao
        reconnectTask = Task { [weak self] in
            let fim = Date().addingTimeInterval(30)
            while Date() < fim {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let store = self, store.geracao == g, !Task.isCancelled else { return }
                let sp = SyncPlayClient(client: client)
                store.ligar(sp)
                if await sp.connect(), store.geracao == g, store.syncplay === sp {
                    // Um PlayQueue igual ao anterior volta depois do Join: precisa valer de novo.
                    store.lastUpdateMs = 0
                    store.erroGrupo = nil
                    store.aguardandoGrupo = true
                    try? await sp.join(groupId: grupo)
                    if await store.esperarGrupo(g) {
                        store.reconectando = false
                        store.reconnectTask = nil
                        return
                    }
                    if store.erroGrupo == .naoExiste { break }
                } else {
                    sp.close()
                }
            }
            guard let store = self, store.geracao == g else { return }
            store.reconnectTask = nil
            store.encerrar(avisarSaida: false)
            store.toasts.show(SessaoTexto.caiu)
        }
    }

    // MARK: Eventos do SyncPlay

    private func receber(_ event: SyncPlayEvent) {
        switch event {
        case .groupJoined(let group, let lastUpdated):
            grupoId = group.id
            joinedAtMs = lastUpdated
            syncplay?.inGroup = true
            // §2.8: quem entra (não quem criou, nem a volta de uma reconexão) numa sessão com mais
            // de 4 pessoas sai na hora.
            if aguardandoGrupo, !souCriador, reconnectTask == nil,
               SessaoLimite.contar(group.participants) > SessaoLimite.pessoas {
                erroGrupo = .cheia
                return
            }
            participantes = group.participants
            if titulo.isEmpty { titulo = group.name }
            if entradaLocalMs == nil { entradaLocalMs = SyncTime.nowMs() }
            aguardandoGrupo = false
            for n in outrosPresentes {
                registrarEntrada(n)
                voltou(n)
            }
            if let sp = syncplay { Task { await sp.sendPing() } }
        case .userJoined(let nome):
            if !participantes.contains(where: { $0.lowercased() == nome.lowercased() }) { participantes.append(nome) }
            if nome.lowercased() != session.userName.lowercased() {
                registrarEntrada(nome)
                voltou(nome)
            }
            // §2.7 e §2.8: sem API não há pronto nem contagem; quem criou começa assim que a
            // primeira outra pessoa entra (as outras entram com o filme rolando).
            if fase == .sala, souCriador, temAPI != true, !filaEnviada { enviarFila() }
        case .userLeft(let nome):
            participantes.removeAll { $0.lowercased() == nome.lowercased() }
            parceiroTalvezSaiu(nome)
        case .groupLeft, .stateUpdate, .notInGroup:
            break
        case .playQueue(let q):
            receberFila(q)
        case .command(let c):
            receberComando(c)
        case .groupDoesNotExist:
            erroGrupo = .naoExiste
        case .libraryAccessDenied:
            erroGrupo = .semAcesso
        }
    }

    /// Mais uma pessoa que esteve no grupo (ordem de entrada do chip, pares do §8 ao sair).
    private func registrarEntrada(_ nome: String) {
        let k = nome.lowercased()
        guard !k.isEmpty, k != session.userName.lowercased() else { return }
        saidos.remove(k)
        if !jaEstiveram.contains(where: { $0.lowercased() == k }) { jaEstiveram.append(nome) }
    }

    /// A pessoa voltou (ou está no grupo): cancela só a espera de volta dela.
    private func voltou(_ nome: String) {
        let k = nome.lowercased()
        foraTasks[k]?.cancel()
        foraTasks[k] = nil
        if caidos.contains(where: { $0.lowercased() == k }) { caidos.removeAll { $0.lowercased() == k } }
    }

    /// `UserLeft`: na sala, o pronto dela some, toast e a sala continua (§2.8); tocando, o ponto
    /// fica cinza e, se a pessoa não voltar (ela tem 30 s para reconectar), saiu de vez.
    private func parceiroTalvezSaiu(_ nome: String) {
        let k = nome.lowercased()
        guard k != session.userName.lowercased() else { return }
        switch fase {
        case .sala:
            prontos.remove(k)
            toasts.show(SessaoTexto.saiu(SessaoTexto.nome(nome)))
            verificarProntos()
        case .tocando:
            // Já saiu de vez (aviso `saiu` antes do `UserLeft`): nada a esperar.
            guard !saidos.contains(k) else { return }
            if !caidos.contains(where: { $0.lowercased() == k }) { caidos.append(nome) }
            foraTasks[k]?.cancel()
            let g = geracao
            let espera: UInt64 = temAPI == true ? 35_000_000_000 : 3_000_000_000
            foraTasks[k] = Task { [weak self] in
                try? await Task.sleep(nanoseconds: espera)
                guard let self, !Task.isCancelled, self.geracao == g,
                      self.caidos.contains(where: { $0.lowercased() == k }) else { return }
                self.foraTasks[k] = nil
                self.parceiroSaiu(nome)
            }
        case .inativa, .conectando:
            break
        }
    }

    /// Alguém saiu de vez (§2.5.5 e §2.8): toast e a sessão continua enquanto houver outra pessoa
    /// (no grupo ou na espera de volta). Sem ninguém, o player volta ao controle local, pausado.
    private func parceiroSaiu(_ nome: String?) {
        guard fase == .tocando else { return }
        let raw = OTAText.nonEmpty(nome) ?? convidados.first ?? ""
        let k = raw.lowercased()
        voltou(raw)
        participantes.removeAll { $0.lowercased() == k && k != session.userName.lowercased() }
        carregando.removeAll { $0.lowercased() == k }
        if pausaAviso?.nome.lowercased() == k { pausaAviso = nil }
        if !saidos.contains(k) {
            saidos.insert(k)
            toasts.show(SessaoTexto.saiu(SessaoTexto.nome(raw)))
        }
        if parceiroPresente || !caidos.isEmpty { return }
        encerrar(avisarSaida: false)
    }

    /// `PlayQueue` (`NewPlaylist`): abre o player no filme e na posição, pausado (§2.5.4).
    private func receberFila(_ q: SyncPlayQueue) {
        guard fase != .inativa else { return }
        if q.lastUpdateMs > 0 && q.lastUpdateMs <= lastUpdateMs { return }
        lastUpdateMs = q.lastUpdateMs
        guard q.playingIndex >= 0, q.playingIndex < q.playlist.count else { return }
        let entry = q.playlist[q.playingIndex]
        pid = entry.playlistItemId
        ultimo = nil
        semSaltoAte = 0
        saltosRuins = 0
        depoisDoSalto = false
        agendado?.cancel()
        agendado = nil
        var start = Double(q.startPositionTicks) / BaseItem.ticksPerSecond
        if q.isPlaying, q.lastUpdateMs > 0, let sp = syncplay {
            start += max(0, (sp.serverNowMs - q.lastUpdateMs) / 1000)
        }
        contagemTask?.cancel()
        contagemTask = nil
        contagem = nil
        fase = .tocando
        iniciarCorrecao()
        if let p = player, p.item.id == entry.itemId {
            // Reconexão com o filme aberto: vai ao ponto, pausado, e manda Ready.
            p.sessaoReiniciar(em: start)
            return
        }
        // A fila trocou de item com o player da sessão aberto (o próximo episódio, T12): ele
        // sai sem encerrar a sessão (manda o Stopped dele) e o novo abre no lugar.
        var substituido: PlayerModel?
        if let p = player {
            player = nil
            p.sessaoDarLugar()
            substituido = p
        }
        abrirPlayer(itemId: entry.itemId, start: start, substituido: substituido)
    }

    private func abrirPlayer(itemId id: String, start: Double, substituido: PlayerModel? = nil) {
        guard let client = session.client else {
            fecharSubstituido(substituido)
            return
        }
        itemId = id
        let g = geracao
        Task {
            do {
                let full = try await client.item(id: id)
                guard self.geracao == g, self.fase == .tocando else {
                    self.fecharSubstituido(substituido)
                    return
                }
                self.item = full
                self.titulo = full.fullName
                self.playback.playSessao(item: full, start: start)
                // Não abriu (sem arquivo de vídeo, saiu da conta): o player que deu lugar já
                // parou e não fecha sozinho; tira-o da tela e encerra a sessão, que ficou sem
                // nada tocando.
                if let substituido, self.playback.request?.item.id != full.id {
                    self.fecharSubstituido(substituido)
                    self.encerrar(avisarSaida: true)
                }
            } catch {
                self.fecharSubstituido(substituido)
                guard self.geracao == g else { return }
                let jf = error as? JellyfinError
                if jf != JellyfinError.unauthorized && jf != JellyfinError.cancelled {
                    self.toasts.show(SessaoTexto.naoComecou)
                }
                self.encerrar(avisarSaida: true)
            }
        }
    }

    /// O player que deu lugar ao item novo já parou: se o novo não abriu, ele sai da tela.
    private func fecharSubstituido(_ p: PlayerModel?) {
        guard let p, playback.request?.id == p.request.id else { return }
        playback.dismiss()
    }

    /// Próximo episódio (spec/telas.md T12, `requestNext` do web): troca a fila do grupo com o
    /// episódio na posição 0; o `PlayQueue` que volta abre o episódio em todo mundo ao mesmo
    /// tempo e a sessão continua. false = não está tocando numa sessão (o player avança sozinho).
    func pedirProximo(_ next: BaseItem) -> Bool {
        guard fase == .tocando, let sp = syncplay else { return false }
        let g = geracao
        Task {
            do {
                try await sp.setNewQueue(itemIds: [next.id], position: 0, startTicks: 0)
            } catch {
                guard self.geracao == g else { return }
                self.toasts.show(OTAStrings.nextEpisodeFailed)
            }
        }
        return true
    }

    // MARK: Player

    /// O PlayerModel aberto pela sessão se registra. false = a sessão já não é deste filme.
    func registrar(_ p: PlayerModel) -> Bool {
        guard fase == .tocando, p.item.id == itemId else { return false }
        player = p
        return true
    }

    /// Carregou pausado no ponto: `Ready {IsPlaying: false}`.
    func playerCarregou(_ p: PlayerModel, posicao: Double) {
        guard player === p else { return }
        enviarReady(posicao: posicao, tocando: false)
    }

    /// Terminou o seek pedido por um `Seek`: `Ready {IsPlaying: false}`.
    func playerBuscou(_ p: PlayerModel, posicao: Double) {
        guard player === p else { return }
        enviarReady(posicao: posicao, tocando: false)
    }

    /// Travou carregando por 3 s: `Buffering` e o aviso `carregando`.
    func playerTravou(_ p: PlayerModel, posicao: Double) {
        guard player === p, fase == .tocando, let sp = syncplay, let pid else { return }
        Task { try? await sp.buffering(positionSeconds: posicao, isPlaying: true, playlistItemId: pid) }
        avisar("carregando")
    }

    /// Voltou a tocar depois de travar: `Ready {IsPlaying: true}`. O Jellyfin alinha a outra pessoa com a
    /// nossa posição (Unpause só para ela) e não manda comando novo para nós: a referência da correção
    /// fina passa a ser onde estamos. Se ele mandar Unpause para todos, esse substitui.
    func playerDestravou(_ p: PlayerModel, posicao: Double) {
        guard player === p else { return }
        enviarReady(posicao: posicao, tocando: true)
        if let u = ultimo, u.command == "Unpause", let sp = syncplay {
            ultimo = CorrecaoFina.rebase(u, posicao: posicao, servidorMs: sp.serverNowMs)
            depoisDoSalto = false
        }
    }

    /// O player fechou (X, fim do filme, próximo filme, logout): sai da sessão (§2.5.5).
    func playerFechou(_ p: PlayerModel) {
        guard player === p else { return }
        // Onde os dois pararam (vai para a Nossa lista ao sair, §8).
        posicaoAoFechar = p.sessaoPosicao
        player = nil
        sair()
    }

    private func enviarReady(posicao: Double, tocando: Bool) {
        guard fase == .tocando, let sp = syncplay, let pid else { return }
        Task { try? await sp.ready(positionSeconds: posicao, isPlaying: tocando, playlistItemId: pid) }
    }

    // MARK: Pedidos do player (não mexem no vídeo)

    /// Play/pausa: `Unpause` ou `Pause` (o player só obedece ao comando que volta). Quem pausa
    /// pausa na hora e vê as pílulas do motivo por 5 s.
    func pedirPlayPausa(pausado: Bool) {
        guard fase == .tocando, let sp = syncplay else { return }
        if pausado {
            Task { try? await sp.unpause() }
        } else {
            player?.sessaoPausarLocal()
            Task { try? await sp.pause() }
            avisar("pausa")
            mostrarMotivos()
        }
    }

    /// ±10, toque duplo, barra, Central de Controle: `Seek`.
    func pedirSeek(_ seconds: Double) {
        guard fase == .tocando, let sp = syncplay else { return }
        let target = max(0, seconds)
        Task { try? await sp.seek(seconds: target) }
    }

    /// Uma pílula: `pausa` com o motivo.
    func escolherMotivo(_ motivo: String) {
        esconderMotivos()
        avisar("pausa", motivo: motivo)
    }

    private func mostrarMotivos() {
        guard api != nil else { return }
        mostraMotivos = true
        motivosTask?.cancel()
        motivosTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.mostraMotivos = false
        }
    }

    private func esconderMotivos() {
        motivosTask?.cancel()
        motivosTask = nil
        if mostraMotivos { mostraMotivos = false }
    }

    // MARK: Comandos (notas §5 e §7)

    private func receberComando(_ c: SyncPlayCommand) {
        guard fase == .tocando || fase == .sala else { return }
        if let joined = joinedAtMs, c.emittedAtMs > 0, c.emittedAtMs < joined { return }
        if c.command == "Stop" {
            // O Stop de quando o grupo está Idle (depois de New/Join) não fecha nada.
            if let p = player, p.sessaoCarregado, p.sessaoQuerTocar { p.sessaoPausar(em: p.sessaoPosicao) }
            return
        }
        guard let pid, SyncPlayClient.sameId(c.playlistItemId, pid) else { return }
        if let last = ultimo, last.isSame(as: c) {
            executar(c, soConferir: true)
            return
        }
        ultimo = c
        depoisDoSalto = false // um comando no meio invalida a medida do pulo
        if c.command == "Seek" { semSaltoAte = 0; saltosRuins = 0 } // todo mundo realinha
        executar(c, soConferir: false)
    }

    /// Aplica um comando no player na hora marcada (`When` convertido para o relógio do aparelho).
    /// `soConferir`: comando repetido; só corrige se o player discorda.
    private func executar(_ c: SyncPlayCommand, soConferir: Bool) {
        if c.command == "Unpause" {
            pausaAviso = nil
            if !carregando.isEmpty { carregando = [] }
            esconderMotivos()
        }
        guard let p = player, p.sessaoCarregado, let sp = syncplay else { return }
        if soConferir {
            switch c.command {
            case "Unpause": if p.sessaoQuerTocar { return }
            case "Pause": if !p.sessaoQuerTocar { return }
            default: return
            }
        }
        agendado?.cancel()
        agendado = nil
        definirVelocidade(1)
        let pos = c.positionSeconds
        let espera = (c.whenMs - sp.serverNowMs) / 1000
        diag(["ev": "sp-cmd", "c": c.command, "espera": Int((espera * 1000).rounded()), "pos": Int(pos.rounded()),
              "local": Int(p.sessaoPosicao.rounded()), "rep": soConferir])
        switch c.command {
        case "Unpause":
            correcaoPausadaAte = SyncTime.nowMs() + max(0, espera) * 1000 + 1500
            if espera > 0.005 {
                p.sessaoPreparar(em: pos)
                agendado = Task { [weak self, weak p] in
                    try? await Task.sleep(nanoseconds: UInt64(espera * 1_000_000_000))
                    guard let self, let p, !Task.isCancelled, self.player === p else { return }
                    p.sessaoTocarAgora(em: pos)
                }
            } else {
                // Já passou da hora. Atrasado por pouco (até 4 s): toca de onde está e a velocidade alcança;
                // pular agora custaria mais (o AVPlayer leva ~1 s para voltar a andar pela rede).
                let alvo = pos - espera
                if abs(p.sessaoPosicao - alvo) > CorrecaoFina.salto {
                    p.sessaoIgnorarEsperaDoPulo()
                    p.sessaoTocarAgora(em: alvo + CorrecaoFina.limitar(lead))
                    ultimoSaltoMs = SyncTime.nowMs()
                    depoisDoSalto = true
                } else {
                    p.sessaoTocarAgora(em: p.sessaoPosicao, tolerancia: .infinity)
                }
            }
        case "Pause":
            if espera > 0.005 {
                agendado = Task { [weak self, weak p] in
                    try? await Task.sleep(nanoseconds: UInt64(espera * 1_000_000_000))
                    guard let self, let p, !Task.isCancelled, self.player === p else { return }
                    p.sessaoPausar(em: pos)
                }
            } else {
                p.sessaoPausar(em: pos)
            }
        case "Seek":
            p.sessaoBuscar(em: pos)
        default:
            break
        }
    }

    // MARK: Correção fina (§2.5.4)

    /// A cada 1 s enquanto toca: posição esperada = `PositionTicks` do último comando + tempo
    /// desde o `When`. Regra revista em 06/12 (recursos.md §2.5): até 4 s corrige só na velocidade;
    /// acima pula, com lead, no máximo uma vez a cada 20 s.
    private func iniciarCorrecao() {
        correcaoTask?.cancel()
        correcaoTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                self.corrigir()
            }
        }
    }

    private func corrigir() {
        guard fase == .tocando, let c = ultimo, c.command == "Unpause", let p = player, let sp = syncplay,
              p.sessaoCarregado, p.sessaoTocandoDeFato, !p.sessaoBuscando else {
            if velocidade != 1, !(player?.sessaoTocandoDeFato ?? false) { definirVelocidade(1) }
            return
        }
        // A velocidade que vale é a do player (um play() volta para 1; um ajuste com o player parado não pegou).
        let real = p.sessaoVelocidadeAtual
        if real > 0, real != velocidade { velocidade = real }
        let agora = SyncTime.nowMs()
        guard agora >= correcaoPausadaAte else { return }
        let decorrido = (sp.serverNowMs - c.whenMs) / 1000
        guard decorrido >= 0 else { return }
        let esperado = c.positionSeconds + decorrido
        if depoisDoSalto {
            // Voltou a tocar depois do pulo: o atraso que sobrou vira lead; pulos que não adiantam param.
            depoisDoSalto = false
            let sobra = esperado - p.sessaoPosicao
            lead = CorrecaoFina.proximoLead(lead, sobra: sobra)
            saltosRuins = CorrecaoFina.saltoRuim(sobra) ? saltosRuins + 1 : 0
            if saltosRuins >= 2 { semSaltoAte = agora + CorrecaoFina.semSaltoMs; saltosRuins = 0 }
        }
        let acao = CorrecaoFina.acao(esperado: esperado, atual: p.sessaoPosicao, velocidade: velocidade,
                                     lead: lead, agoraMs: agora, ultimoSaltoMs: ultimoSaltoMs, semSalto: agora < semSaltoAte)
        if agora - diagUltimoMs >= 10_000 {
            diagUltimoMs = agora
            diag(["ev": "sp-drift", "d": Int(((esperado - p.sessaoPosicao) * 1000).rounded()),
                  "rate": Double(velocidade), "off": Int(sp.offsetMs.rounded()), "ping": Int(sp.pingMs.rounded()),
                  "pos": Int(p.sessaoPosicao.rounded())])
        }
        switch acao {
        case .nada:
            if velocidade != 1 { definirVelocidade(1) }
        case .velocidade(let r):
            if velocidade != r { definirVelocidade(r) }
        case .pular(let alvo):
            definirVelocidade(1)
            p.sessaoSaltar(para: alvo)
            ultimoSaltoMs = agora
            depoisDoSalto = true
            correcaoPausadaAte = agora + 1500
        }
    }

    /// Diagnóstico da Sessão a dois no log do site (`POST /api/log`, o mesmo do `diag()` do site).
    private var diagUltimoMs: Double = 0
    private func diag(_ dados: [String: Any]) {
        guard let client = session.client, let api = CasaAPI(client: client) else { return }
        var corpo = dados
        corpo["app"] = "ios"
        Task { _ = try? await api.send("POST", "/log", json: corpo, timeout: 5) }
    }

    private func definirVelocidade(_ r: Float) {
        velocidade = r
        player?.sessaoVelocidade(r)
    }

    // MARK: Sala de espera (§2.4 e §2.5.3)

    /// "Pronto?" → `pronto`.
    func marcarPronto() {
        guard fase == .sala, parceiroPresente, !euPronto else { return }
        euPronto = true
        avisar("pronto")
        verificarProntos()
    }

    /// Avisos da sala a cada 1,5 s (só com a API).
    private func iniciarSala(_ g: Int) {
        guard let api = self.api, let grupo = grupoId else { return }
        salaTask?.cancel()
        salaTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let desde = self?.salaDesde else { return }
                let t0 = SyncTime.nowMs()
                let resposta = try? await api.sala(grupoId: grupo, desde: desde)
                let t1 = SyncTime.nowMs()
                guard let store = self, store.geracao == g, !Task.isCancelled else { return }
                if let r = resposta {
                    if let agora = r.agora { store.salaOffsetMs = agora - (t0 + t1) / 2 }
                    store.processarSala(r.eventos)
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func processarSala(_ eventos: [CasaSalaEvento]) {
        let uid = session.user?.id
        let me = session.userName.lowercased()
        for e in eventos.sorted(by: { $0.n < $1.n }) where e.n > salaDesde || salaDesde == 0 {
            salaDesde = max(salaDesde, e.n)
            // Quem entra com o filme rolando recebe o histórico da sala (§2.8): `pausa`,
            // `carregando` e `saiu` de antes de entrar não valem.
            if antesDeEntrar(e), e.tipo == "pausa" || e.tipo == "carregando" || (e.tipo == "saiu" && fase == .tocando) {
                continue
            }
            let meu = e.de?.isSame(asUserId: uid) == true || (e.de?.id.isEmpty == true && e.de?.nome.lowercased() == me)
            let nome = OTAText.nonEmpty(e.de?.nome) ?? convidados.first ?? ""
            switch e.tipo {
            case "pronto":
                if meu {
                    euPronto = true
                } else if !nome.isEmpty {
                    prontos.insert(nome.lowercased())
                }
            case "contagem":
                if let q = e.quando { comecarContagem(ateServidorMs: q) }
            case "pausa":
                // Só vale com o filme parado (um aviso atrasado não aparece depois do play).
                if !meu, fase == .tocando, !(player?.sessaoQuerTocar ?? false) {
                    pausaAviso = PausaAviso(nome: SessaoTexto.nome(nome), motivo: e.motivo)
                }
            case "carregando":
                if !meu, fase == .tocando, !(player?.sessaoQuerTocar ?? false) {
                    let n = SessaoTexto.nome(nome)
                    if !n.isEmpty, !carregando.contains(where: { $0.lowercased() == n.lowercased() }) {
                        carregando.append(n)
                    }
                }
            case "saiu":
                if !meu {
                    if fase == .tocando {
                        parceiroSaiu(nome)
                        // Sem mais ninguém a sessão acabou: o resto dos avisos não vale.
                        if fase == .inativa { return }
                        continue
                    }
                    prontos.remove(nome.lowercased())
                }
            default:
                break
            }
        }
        verificarProntos()
    }

    /// O aviso foi mandado antes de eu entrar no grupo (com 1 s de folga).
    private func antesDeEntrar(_ e: CasaSalaEvento) -> Bool {
        guard let t = e.t, let entrada = entradaLocalMs else { return false }
        return t < entrada + salaOffsetMs - 1000
    }

    /// Todas as pessoas presentes (eu incluído) deram pronto e há pelo menos uma outra: quem criou
    /// manda `contagem` para daqui a 3,5 s (relógio do servidor). Quem foi chamado e ainda não
    /// entrou não segura a contagem (§2.8).
    private func verificarProntos() {
        guard fase == .sala, souCriador, euPronto, !contagemEnviada else { return }
        let outros = outrosPresentes
        guard !outros.isEmpty, outros.allSatisfy({ prontos.contains($0.lowercased()) }) else { return }
        contagemEnviada = true
        let quando = SyncTime.nowMs() + salaOffsetMs + 3500
        avisar("contagem", quando: quando)
        comecarContagem(ateServidorMs: quando)
    }

    /// 3, 2, 1 grandes nos dois no mesmo instante; no zero quem criou chama `SetNewQueue`.
    private func comecarContagem(ateServidorMs q: Double) {
        guard fase == .sala else { return }
        let alvo = q - salaOffsetMs
        if let atual = contagemAlvoLocal, abs(atual - alvo) < 80 { return }
        contagemAlvoLocal = alvo
        contagemFeita = false
        contagemTask?.cancel()
        contagemTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let resta = (alvo - SyncTime.nowMs()) / 1000
                if resta <= 0 {
                    self.contagem = nil
                    self.contagemFeita = true
                    self.fimDaContagem()
                    return
                }
                let n = max(1, min(3, Int(resta.rounded(.up))))
                if self.contagem != n {
                    self.contagem = n
                    if UIAccessibility.isVoiceOverRunning {
                        UIAccessibility.post(notification: .announcement, argument: String(n))
                    }
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    private func fimDaContagem() {
        guard fase == .sala, souCriador, !filaEnviada else { return }
        enviarFila()
    }

    /// `SetNewQueue` com o filme e o ponto de começo.
    private func enviarFila() {
        guard let sp = syncplay, let id = itemId else { return }
        filaEnviada = true
        let ticks = JellyfinClient.ticks(seconds: inicioSegundos)
        let g = geracao
        Task {
            do {
                try await sp.setNewQueue(itemId: id, startTicks: ticks)
            } catch {
                guard self.geracao == g, self.fase == .sala else { return }
                // "Não consegui começar o filme.": a sala volta a pedir o pronto dos dois.
                self.toasts.show(SessaoTexto.naoComecou)
                self.filaEnviada = false
                self.contagemFeita = false
                self.contagemEnviada = false
                self.contagemAlvoLocal = nil
                self.euPronto = false
                self.prontos = []
            }
        }
    }

    private func avisar(_ tipo: String, motivo: String? = nil, quando: Double? = nil) {
        guard let api = self.api, let grupo = grupoId else { return }
        Task { try? await api.avisar(grupoId: grupo, tipo: tipo, motivo: motivo, quando: quando) }
    }

    // MARK: Sair (§2.5.5)

    /// Botão Sair da sala, fechar o player: `saiu` + `POST /SyncPlay/Leave` + fecha a WebSocket.
    func sair() {
        guard fase != .inativa else { return }
        encerrar(avisarSaida: true)
    }

    private func encerrar(avisarSaida: Bool, noFundo: Bool = false) {
        let sp = syncplay
        let grupo = grupoId
        let apiAgora = api
        // Quem foi chamado e não está no grupo: cancela o convite mandado.
        let presentes = Set(participantes.map { $0.lowercased() })
        let convitesApagar: [String] = souCriador
            ? convitesEnviados.filter { !presentes.contains($0.key) }.map { $0.value }
            : []
        // §8 e §2.8: onde paramos, para cada par eu + pessoa que esteve no grupo (se o filme está
        // na Nossa lista do par).
        let progresso = progressoAoSair()
        let taskId: UIBackgroundTaskIdentifier = noFundo
            ? UIApplication.shared.beginBackgroundTask(withName: "OTACine.Sessao", expirationHandler: nil)
            : .invalid
        limparEstado()
        Task {
            if avisarSaida, let apiAgora, let grupo {
                try? await apiAgora.avisar(grupoId: grupo, tipo: "saiu")
            }
            if let apiAgora {
                for p in progresso {
                    await self.salvarProgressoConjunto(api: apiAgora, com: p.com, chave: p.chave, seg: p.seg)
                }
                for convite in convitesApagar {
                    try? await apiAgora.apagarConvite(convite)
                }
            }
            if let sp {
                try? await sp.leave()
                sp.close()
            }
            if taskId != .invalid { UIApplication.shared.endBackgroundTask(taskId) }
        }
    }

    /// O que vai para `POST /api/nossa-lista/progresso` ao sair (com o filme aberto): um par por
    /// pessoa que esteve no grupo e é conhecida pelo id. Como o `paresParaSalvar` do site: quem
    /// criou grava com todas; quem foi chamado, com as outras chamadas (o par com quem criou fica
    /// com quem criou), e quem sai por último deixa a posição dele. Com duas pessoas, só quem
    /// criou, como antes.
    private func progressoAoSair() -> [(com: String, chave: String, seg: Double)] {
        guard fase == .tocando else { return [] }
        let filme: BaseItem? = item ?? itemId.flatMap { library.movie(id: $0) }
        guard let filme else { return [] }
        let bruto = posicaoAoFechar ?? player?.sessaoPosicao ?? 0
        let seg = (bruto * 10).rounded() / 10
        guard seg > 0, seg.isFinite else { return [] }
        let me = session.userName.lowercased()
        let criador = souCriador ? me : (criadorNome ?? "")
        var pares: [(com: String, chave: String, seg: Double)] = []
        for nome in outrosUnicos(jaEstiveram) {
            let k = nome.lowercased()
            let grava = souCriador || (!criador.isEmpty && k != criador)
            guard grava else { continue }
            let id = idsPorNome[k] ?? pessoas.first(where: { $0.nome.lowercased() == k }).flatMap { OTAText.nonEmpty($0.id) }
            guard let id else { continue }
            pares.append((com: id, chave: filme.movieKey, seg: seg))
        }
        return pares
    }

    /// `GET /api/nossa-lista` e, se o filme está na lista com essa pessoa,
    /// `POST /api/nossa-lista/progresso {com, chave, seg}` (como o `saveTogether` do site).
    private func salvarProgressoConjunto(api: CasaAPI, com: String, chave: String, seg: Double) async {
        guard let listas = try? await api.nossaLista() else { return }
        guard listas.contains(where: { $0.com?.isSame(asUserId: com) == true && $0.contem(chave) }) else { return }
        do {
            try await api.salvarProgressoConjunto(com: com, chave: chave, seg: seg)
        } catch {
            return
        }
        let agora = CasaLocal.iso(Date())
        let novas = listas.map { l -> CasaNossaLista in
            guard l.com?.isSame(asUserId: com) == true, l.contem(chave) else { return l }
            var p = l.progresso
            p[chave] = CasaProgressoConjunto(seg: seg, em: agora)
            return CasaNossaLista(com: l.com, itens: l.itens, progresso: p)
        }
        casa.trocarNossaLista(novas)
    }

    /// Fecha a WebSocket e limpa sem chamar ninguém (troca de conta).
    private func encerrarSemRede() {
        let sp = syncplay
        limparEstado()
        sp?.close()
    }

    private func limparEstado() {
        geracao += 1
        let tasks: [Task<Void, Never>?] = [agendado, correcaoTask, salaTask, contagemTask, motivosTask,
                                           reconnectTask]
        for t in tasks { t?.cancel() }
        for t in foraTasks.values { t.cancel() }
        agendado = nil
        correcaoTask = nil
        salaTask = nil
        contagemTask = nil
        motivosTask = nil
        foraTasks = [:]
        reconnectTask = nil
        let p = player
        player = nil
        p?.sessaoEncerrada()
        syncplay = nil
        grupoId = nil
        aguardandoGrupo = false
        erroGrupo = nil
        joinedAtMs = nil
        lastUpdateMs = 0
        pid = nil
        ultimo = nil
        velocidade = 1
        correcaoPausadaAte = 0
        lead = 0.5
        ultimoSaltoMs = -.infinity
        depoisDoSalto = false
        saltosRuins = 0
        semSaltoAte = 0
        salaDesde = 0
        contagemAlvoLocal = nil
        contagemEnviada = false
        if filaEnviada { filaEnviada = false }
        if contagemFeita { contagemFeita = false }
        convitesEnviados = [:]
        inicioSegundos = 0
        idsPorNome = [:]
        criadorNome = nil
        jaEstiveram = []
        saidos = []
        entradaLocalMs = nil
        posicaoAoFechar = nil
        if fase != .inativa { fase = .inativa }
        item = nil
        itemId = nil
        titulo = ""
        souCriador = false
        convidados = []
        participantes = []
        euPronto = false
        prontos = []
        contagem = nil
        caidos = []
        reconectando = false
        pausaAviso = nil
        carregando = []
        mostraMotivos = false
    }

    // MARK: Modo demo (tools/screenshots/CONTRACT.md, `-OTADemoSessao`)

    /// `convite` (faixa na Início), `pessoas` (folha "Assistir com…"), `sala`, `contagem`
    /// (sala com o 2 na tela), `player` (chips no player) e `motivos` (pílulas do motivo).
    /// §2.8: `pessoas-grupo` (folha com 2 marcadas), `sala-grupo` (Vi pronta, Mãe sem pronto e
    /// Zeca chamado sem entrar) e `player-grupo` ("Juntos com Vi e Mãe").
    func aplicarDemo(_ modo: String, item: BaseItem?) {
        guard isDemo else { return }
        let vi = CasaPessoa(id: "demo-vi", nome: "vi")
        let mae = CasaPessoa(id: "demo-mae", nome: "mãe")
        temAPI = true
        pessoas = [vi, mae]
        switch modo {
        case "convite":
            guard let item else { return }
            convites = [CasaConvite(id: "demo", de: vi, itemId: item.id, chave: item.movieKey,
                                    titulo: item.name, grupoId: "demo")]
        case "pessoas":
            guard let item else { return }
            escolhidas = []
            folha = Folha(item: item)
        case "pessoas-grupo":
            guard let item else { return }
            // Pelo menos 4 pessoas na folha (a casa de mentira só tem Vi e Mãe).
            pessoas = [vi, mae, CasaPessoa(id: "demo-zeca", nome: "zeca"), CasaPessoa(id: "demo-bia", nome: "bia")]
            escolhidas = [vi, mae]
            folha = Folha(item: item)
        case "sala", "contagem":
            guard let item else { return }
            demoBase(item: item, fase: .sala)
            prontos = ["vi"]
            if modo == "contagem" {
                euPronto = true
                contagem = 2
            }
        case "sala-grupo":
            guard let item else { return }
            pessoas = [vi, mae, CasaPessoa(id: "demo-zeca", nome: "zeca")]
            demoBase(item: item, fase: .sala, convidados: ["vi", "mãe", "zeca"], presentes: ["vi", "mãe"])
            prontos = ["vi"]
        case "player", "motivos":
            guard let item else { return }
            demoBase(item: item, fase: .tocando)
            if modo == "player" {
                pausaAviso = PausaAviso(nome: "Vi", motivo: "pipoca")
            } else {
                mostraMotivos = true
            }
        case "player-grupo":
            guard let item else { return }
            demoBase(item: item, fase: .tocando, convidados: ["vi", "mãe"], presentes: ["vi", "mãe"])
        default:
            break
        }
    }

    private func demoBase(item: BaseItem, fase: Fase, convidados: [String] = ["vi"], presentes: [String] = ["vi"]) {
        self.item = item
        itemId = item.id
        titulo = item.name
        souCriador = true
        criadorNome = session.userName.lowercased()
        self.convidados = outrosUnicos(convidados)
        participantes = [session.userName] + presentes
        for n in presentes { registrarEntrada(n) }
        self.fase = fase
    }
}
